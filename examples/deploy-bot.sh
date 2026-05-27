#!/usr/bin/env bash
#
# deploy-bot.sh — Render manifests/*.yaml.tmpl into manifests/generated/
# for one bot, then kubectl apply them.
#
# Usage:
#   ./deploy-bot.sh demo-bot
#   ./deploy-bot.sh demo-bot --apply
#
# Without --apply, manifests are only rendered (good for review / diff).

set -euo pipefail

BOT_NAME="${1:?usage: deploy-bot.sh <bot-name> [--apply]}"
APPLY="${2:-}"

# --- Defaults (override via env to customize) ---
export BOT_NAME
export NODE_NAME="${NODE_NAME:-k3s-node-1}"
export HOST_WORKSPACE_PATH="${HOST_WORKSPACE_PATH:-/opt/claude-code-bots}"
export WORKSPACE_SIZE="${WORKSPACE_SIZE:-5Gi}"
export BOT_IMAGE="${BOT_IMAGE:-claude-code-bot:latest}"
export IMAGE_PULL_POLICY="${IMAGE_PULL_POLICY:-IfNotPresent}"
export MEMORY_LIMIT="${MEMORY_LIMIT:-4Gi}"
export CPU_LIMIT="${CPU_LIMIT:-1000m}"
export LIVENESS_PROCESS_PATTERN="${LIVENESS_PROCESS_PATTERN:-node.*bridge.js}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "${SCRIPT_DIR}")"
MANIFESTS="${REPO_ROOT}/manifests"
OUT="${REPO_ROOT}/manifests/generated/${BOT_NAME}"

mkdir -p "${OUT}"

# Render each .tmpl with envsubst, preserving order via filename prefix
for tmpl in "${MANIFESTS}"/[0-9]*.yaml.tmpl; do
  base="$(basename "${tmpl}" .tmpl)"
  envsubst < "${tmpl}" > "${OUT}/${base}"
done

echo "[render] wrote ${OUT}/*.yaml"

if [[ "${APPLY}" == "--apply" ]]; then
  for f in "${OUT}"/[0-9]*.yaml; do
    echo "[apply] ${f}"
    kubectl apply -f "${f}"
  done

  echo ""
  echo "Don't forget the secret: cp manifests/40-secret.example.yaml \\"
  echo "  ${OUT}/secret.${BOT_NAME}.yaml && edit && kubectl apply -f ..."
else
  echo "[skip] not applying. Re-run with --apply when ready."
fi
