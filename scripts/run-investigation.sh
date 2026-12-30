#!/usr/bin/env bash
# Compatibility entry point. Collects the A1708 mega-dump and pushes it to GitHub.
# Does not compile, install, load/unload modules, change networking, or reboot.
set -Eeuo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec "$REPO/megadump.sh" "$@"
