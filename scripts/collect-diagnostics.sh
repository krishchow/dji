#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

interval="${1:-1h}"
if [[ $# -gt 1 || ! "$interval" =~ ^[1-9][0-9]*[smhd]$ ]]; then
  echo "Usage: bash scripts/collect-diagnostics.sh [interval, e.g. 30m or 1h]" >&2
  exit 2
fi

mkdir -p build/diagnostics
capture=$(mktemp "build/diagnostics/micbutton-$(date +%Y%m%d-%H%M%S).XXXXXX")
trap 'rm -f "$capture"' EXIT
/usr/bin/log show --last "$interval" --style compact --info --debug \
  --predicate 'subsystem == "com.absurdism.micbutton"' > "$capture"
mv "$capture" "$capture.log"
echo "Saved $PWD/$capture.log"
