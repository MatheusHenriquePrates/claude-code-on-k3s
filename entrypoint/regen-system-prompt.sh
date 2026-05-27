#!/usr/bin/env bash
#
# regen-system-prompt.sh — Concatenate SOUL.md + TOOLS.md into one
# system-prompt.txt, with section headers. Idempotent.
#
# Usage:  regen-system-prompt.sh <personality-dir> <output-path>

set -euo pipefail

PERSONALITY_DIR="${1:?usage: regen-system-prompt.sh <personality-dir> <output-path>}"
OUTPUT_PATH="${2:?usage: regen-system-prompt.sh <personality-dir> <output-path>}"

SOUL="${PERSONALITY_DIR}/SOUL.md"
TOOLS="${PERSONALITY_DIR}/TOOLS.md"

TMP="$(mktemp "${OUTPUT_PATH}.tmp.XXXXXX")"

{
  if [[ -f "${SOUL}" ]]; then
    cat "${SOUL}"
    echo
  fi
  if [[ -f "${TOOLS}" ]]; then
    echo
    echo '---'
    echo
    cat "${TOOLS}"
  fi
} >"${TMP}"

# Atomic swap so a concurrent reader never sees a half-written file.
mv "${TMP}" "${OUTPUT_PATH}"
