#!/usr/bin/env bash
# Run Terraform dockerized against Floci.
#
# Usage:
#   ./scripts/tf.sh init
#   ./scripts/tf.sh apply -auto-approve
#   ./scripts/tf.sh destroy -auto-approve
#   ./scripts/tf.sh plan
#   ./scripts/tf.sh <any terraform subcommand>
#
# Two execution modes:
#   * `init`           : runs on the default bridge with PUBLIC dns, so the
#                        Terraform Registry resolves and downloads work even
#                        on networks where the host resolver is unreliable.
#   * everything else  : runs on floci-net so the AWS provider reaches
#                        http://floci:4566.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

TF_IMAGE="hashicorp/terraform:1.9"
DOCKER_NET="floci-net"

command -v docker >/dev/null || {
  echo "ERROR: 'docker' is required but not installed." >&2
  exit 1
}

IPV4_FLAGS=(
  --sysctl net.ipv6.conf.all.disable_ipv6=1
  --sysctl net.ipv6.conf.default.disable_ipv6=1
  --sysctl net.ipv6.conf.lo.disable_ipv6=1
)

PUBLIC_DNS=(--dns 1.1.1.1 --dns 8.8.8.8)

BASE_FLAGS=(
  -u "$(id -u):$(id -g)" -e HOME=/tmp
  -v "$PROJECT_ROOT:/work" -w /work/terraform
)
[[ -t 0 && -t 1 ]] && BASE_FLAGS+=(-it)

run_init() {
  docker run --rm \
    "${PUBLIC_DNS[@]}" "${IPV4_FLAGS[@]}" "${BASE_FLAGS[@]}" \
    "$TF_IMAGE" init -input=false
}

if [[ ! -d "$PROJECT_ROOT/terraform/.terraform" && "${1:-}" != "init" ]]; then
  echo "==> .terraform/ missing — running 'terraform init' first"
  run_init
fi

if [[ "${1:-}" == "init" ]]; then
  shift
  exec docker run --rm \
    "${PUBLIC_DNS[@]}" "${IPV4_FLAGS[@]}" "${BASE_FLAGS[@]}" \
    "$TF_IMAGE" init "$@"
fi

exec docker run --rm --network "$DOCKER_NET" \
  "${IPV4_FLAGS[@]}" "${BASE_FLAGS[@]}" \
  "$TF_IMAGE" "$@"
