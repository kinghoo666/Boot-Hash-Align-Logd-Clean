#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:-$ROOT/env_align_clean_v1.1.zip}"
rm -f "$OUT"
(cd "$ROOT/module" && zip -r9 "$OUT" .)
echo "Built: $OUT"
