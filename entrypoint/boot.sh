#!/usr/bin/env bash
#
# boot.sh — Container entrypoint for a Claude Code bot.
#
# 1. Regenerates /workspace/system-prompt.txt by concatenating
#    /personality/SOUL.md + /personality/TOOLS.md. This is what makes
#    "personality as code" work: SOUL/TOOLS live in a ConfigMap (versioned,
#    declarative), and a fresh system prompt is rebuilt on every container
#    start.
# 2. Hands off to whatever the bot's main process is. Override
#    BOT_ENTRYPOINT_CMD via env to change it.

set -euo pipefail

PERSONALITY_DIR="${PERSONALITY_DIR:-/personality}"
WORKSPACE_DIR="${WORKSPACE_DIR:-/home/claude/app/workspace}"
SYSTEM_PROMPT_FILE="${SYSTEM_PROMPT_FILE:-${WORKSPACE_DIR}/system-prompt.txt}"

# --- 1. Regenerate the system prompt ---
mkdir -p "$(dirname "${SYSTEM_PROMPT_FILE}")"

if [[ -f "${PERSONALITY_DIR}/SOUL.md" || -f "${PERSONALITY_DIR}/TOOLS.md" ]]; then
  "$(dirname "$0")/regen-system-prompt.sh" \
    "${PERSONALITY_DIR}" \
    "${SYSTEM_PROMPT_FILE}"
  echo "[boot] system prompt regenerated: ${SYSTEM_PROMPT_FILE} ($(wc -c <"${SYSTEM_PROMPT_FILE}") bytes)"
else
  echo "[boot] WARNING: no SOUL.md or TOOLS.md found under ${PERSONALITY_DIR}"
  echo "[boot] writing minimal fallback system prompt"
  echo "You are an assistant. The personality ConfigMap is empty." >"${SYSTEM_PROMPT_FILE}"
fi

# --- 2. Hand off to the actual bot process ---
# The default assumes your image has a node-based bridge at
# /app/bridge/bridge.js. Override BOT_ENTRYPOINT_CMD to change it.
BOT_ENTRYPOINT_CMD="${BOT_ENTRYPOINT_CMD:-node /app/bridge/bridge.js}"

echo "[boot] starting bot process: ${BOT_ENTRYPOINT_CMD}"
exec ${BOT_ENTRYPOINT_CMD}
