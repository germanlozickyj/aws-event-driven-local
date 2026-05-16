#!/usr/bin/env bash
# One command to bring up the whole demo: Floci + the FastAPI UI + the AWS
# resources provisioned by Terraform. Idempotent — rerun it any time.
#
# Prerequisites: Docker. Nothing else.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
cd "$PROJECT_ROOT"

command -v docker >/dev/null || {
  echo "ERROR: 'docker' is required but not installed." >&2
  exit 1
}

[[ -f .env ]] && set -a && . ./.env && set +a
FLOCI_PORT="${FLOCI_HOST_PORT:-4566}"
WEB_PORT="${WEB_HOST_PORT:-8000}"

if [[ ! -d terraform/.terraform && -d data ]]; then
  echo "==> clearing stale floci state (./data) so terraform can start clean..."
  docker run --rm -v "$PROJECT_ROOT/data:/d" alpine \
    sh -c 'rm -rf /d/* /d/.[!.]* 2>/dev/null || true'
  rmdir data 2>/dev/null || true
fi

echo "==> 1/3 building images + starting containers..."
docker compose up -d --build

echo "==> 2/3 waiting for Floci (max 30s)..."

docker run --rm --network floci-net alpine sh -c '
  for i in $(seq 1 60); do
    nc -z floci 4566 2>/dev/null && exit 0
    sleep 0.5
  done
  exit 1
' || { echo "ERROR: Floci did not open :4566 in 30s"; exit 1; }
echo "    ok"

echo "==> 3/3 provisioning AWS resources with terraform..."
"$SCRIPT_DIR/tf.sh" apply -auto-approve -input=false >/dev/null
echo "    ok"

cat <<EOF

============================================================
 ready → http://localhost:${WEB_PORT}
============================================================
 floci    : http://localhost:${FLOCI_PORT}
 web ui   : http://localhost:${WEB_PORT}
 logs     : docker compose logs -f web
 teardown : ./scripts/teardown.sh
============================================================
EOF
