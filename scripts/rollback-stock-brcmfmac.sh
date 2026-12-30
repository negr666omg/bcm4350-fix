#!/usr/bin/env bash
# Remove only the brcmfmac override installed by bcm4350-fix.
# The package-owned module under kernel/ is never touched.
set -Eeuo pipefail
umask 077

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
SCRIPT="$(realpath -e -- "\${BASH_SOURCE[0]}")"
REPO="$(cd "$(dirname "$SCRIPT")/.." && pwd)"
if [[ $EUID -ne 0 ]]; then
    command -v sudo >/dev/null 2>&1 || die "sudo is required"
    exec sudo -- "$SCRIPT" "$@"
fi

KVER="$(uname -r)"
MODROOT=""
for candidate in "/usr/lib/modules/$KVER" "/lib/modules/$KVER"; do
    if [[ -d "$candidate" ]]; then MODROOT="$(realpath -e "$candidate")"; break; fi
done
[[ -n "$MODROOT" ]] || die "No module tree found for $KVER"

OVERRIDE="$MODROOT/updates/brcmfmac.ko"
MARKER="$MODROOT/updates/brcmfmac.ko.bcm4350-fix"
if [[ ! -f "$MARKER" ]]; then
    [[ ! -e "$OVERRIDE" ]] ||
        die "An unmarked override exists; refusing to remove a file not owned by bcm4350-fix"
    echo "No project override found; stock driver is already selected."
    exit 0
fi
grep -qx 'managed_by=bcm4350-fix' "$MARKER" ||
    die "Override marker is not owned by this project"

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$REPO/.work/driver-backups/$KVER/rollback-$STAMP"
mkdir -p "$BACKUP"
[[ ! -f "$OVERRIDE" ]] || cp -a "$OVERRIDE" "$BACKUP/brcmfmac.ko.removed"
cp -a "$MARKER" "$BACKUP/brcmfmac.ko.marker.removed"

rm -f -- "$OVERRIDE" "$MARKER"
depmod -a "$KVER"

SELECTED="$(modinfo -k "$KVER" -n brcmfmac 2>/dev/null || true)"
[[ -n "$SELECTED" ]] || die "brcmfmac not found after rollback"
case "$(realpath -m "$SELECTED")" in
    "$MODROOT"/kernel/*) ;;
    *) die "Rollback did not select package-owned kernel module: $SELECTED" ;;
esac

if [[ -n "\${SUDO_UID:-}" && -n "\${SUDO_GID:-}" ]]; then
    chown -R "$SUDO_UID:$SUDO_GID" "$BACKUP" 2>/dev/null || true
fi
printf 'Project override removed for %s.\n' "$KVER"
printf 'Selected stock module: %s\n' "$SELECTED"
printf 'Removed test module backed up to: %s\n' "$BACKUP"
printf 'Package-owned brcmfmac.ko.zst was not modified.\n'
printf 'The currently loaded module remains in memory until reboot.\n'
printf 'Reboot to activate stock driver: sudo reboot\n'
