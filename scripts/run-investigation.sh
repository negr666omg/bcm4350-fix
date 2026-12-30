#!/usr/bin/env bash
# One-shot BCM4350 baseline + exact-kernel compile.
# It collects a read-only snapshot, builds local .ko files, and bundles reports.
# It never installs, loads, unloads, replaces a live module, or reboots.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COLLECTOR="$REPO/scripts/collect-brcmfmac-diagnostics.sh"
BUILDER="$REPO/scripts/build-local-brcmfmac.sh"
STAMP="$(date +%Y%m%d-%H%M%S)"
DIAG="$HOME/bcm4350-diagnostics-$STAMP.txt"
BUILD_LOG="$HOME/bcm4350-build-script-$STAMP.log"
ARCHIVE="$HOME/bcm4350-investigation-$STAMP.tar.gz"

for f in "$COLLECTOR" "$BUILDER"; do
    if [ ! -f "$f" ]; then
        echo "Missing helper: $f" >&2
        exit 2
    fi
done

echo "=== 1/2: Read-only runtime snapshot ==="
bash "$COLLECTOR" "$DIAG"
DIAG_STATUS=$?

echo
echo "=== 2/2: Exact running-kernel build (no install/load) ==="
bash "$BUILDER" 2>&1 | tee "$BUILD_LOG"
BUILD_STATUS="${PIPESTATUS[0]}"

echo
echo "=== Bundle reports ==="
FILES=()
[ -s "$DIAG" ] && FILES+=("$(basename "$DIAG")")
[ -s "$BUILD_LOG" ] && FILES+=("$(basename "$BUILD_LOG")")
if [ "${#FILES[@]}" -gt 0 ]; then
    tar -czf "$ARCHIVE" -C "$HOME" "${FILES[@]}"
    chmod 600 "$ARCHIVE"
    echo "Report archive: $ARCHIVE"
else
    echo "No report files were produced." >&2
fi

echo "Diagnostic collector exit: $DIAG_STATUS"
echo "Local build exit: $BUILD_STATUS"
echo "No module was installed, loaded, unloaded or replaced."

[ "$DIAG_STATUS" -eq 0 ] && [ "$BUILD_STATUS" -eq 0 ]
