#!/usr/bin/env bash
# Inverse of setup.sh — bring everything down and leave the working tree
# in the same state as a fresh `git clone`.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
cd "$PROJECT_ROOT"

if [[ -d terraform/.terraform ]] \
   && docker compose ps --status running floci >/dev/null 2>&1; then
  echo "==> destroying terraform resources..."
  "$SCRIPT_DIR/tf.sh" destroy -auto-approve -input=false >/dev/null || true
fi

echo "==> stopping containers..."
docker compose down -v --remove-orphans

if [[ -d data ]]; then
  echo "==> clearing floci's persisted state (./data)..."
  docker run --rm -v "$PROJECT_ROOT/data:/d" alpine \
    sh -c 'rm -rf /d/* /d/.[!.]* 2>/dev/null || true'
  rmdir data 2>/dev/null || true
fi

rm -rf terraform/.terraform terraform/.terraform.lock.hcl \
       terraform/terraform.tfstate terraform/terraform.tfstate.backup \
       terraform/function.zip 2>/dev/null || true

echo "    done"
