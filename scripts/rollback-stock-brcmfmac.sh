#!/usr/bin/env bash
# Remove only the brcmfmac override installed by bcm4350-fix.
# Optional argument selects another installed kernel; default is the running kernel.
# The package-owned module under kernel/ is never touched.
set -Eeuo pipefail
umask 077

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
[[ $# -le 1 ]] || die "Usage: $0 [kernel-release]"
SCRIPT="$(realpath -e -- "$0")"
REPO="$(cd "$(dirname "$SCRIPT")/.." && pwd)"
if [[ $EUID -ne 0 ]]; then
    command -v sudo >/dev/null 2>&1 || die "sudo is required"
    exec sudo -- "$SCRIPT" "$@"
fi

KVER="$(uname -r)"
if [[ $# -eq 1 ]]; then KVER="$1"; fi
[[ "$KVER" =~ ^[A-Za-z0-9._+-]+$ ]] || die "Invalid kernel release: $KVER"

MODROOT=""
for candidate in "/usr/lib/modules/$KVER" "/lib/modules/$KVER"; do
    if [[ -d "$candidate" ]]; then MODROOT="$(realpath -e "$candidate")"; break; fi
done
[[ -n "$MODROOT" ]] || die "No module tree found for kernel $KVER"

OVERRIDE="$MODROOT/updates/brcmfmac.ko"
MARKER="$MODROOT/updates/brcmfmac.ko.bcm4350-fix"
if [[ ! -f "$MARKER" ]]; then
    [[ ! -e "$OVERRIDE" ]] ||
        die "An unmarked override exists; refusing to remove a file not owned by bcm4350-fix"
    SELECTED="$(modinfo -k "$KVER" -n brcmfmac 2>/dev/null || true)"
    [[ -n "$SELECTED" ]] || die "No brcmfmac module found for $KVER"
    case "$(realpath -m "$SELECTED")" in
        "$MODROOT"/kernel/*)
            printf 'No project override; package driver already selected for %s.\n' "$KVER"
            exit 0
            ;;
        *)
            die "An unexpected module is selected for $KVER: $SELECTED"
            ;;
    esac
fi
grep -qx 'managed_by=bcm4350-fix' "$MARKER" ||
    die "Override marker is not owned by this project"

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$REPO/.work/driver-backups/$KVER/rollback-$STAMP"
mkdir -p "$BACKUP"
[[ ! -f "$OVERRIDE" ]] || cp -a "$OVERRIDE" "$BACKUP/brcmfmac.ko.removed"
cp -a "$MARKER" "$BACKUP/brcmfmac.ko.marker.removed"

restore_removed_override() {
    if [[ -f "$BACKUP/brcmfmac.ko.removed" ]]; then
        cp -a "$BACKUP/brcmfmac.ko.removed" "$OVERRIDE"
        cp -a "$BACKUP/brcmfmac.ko.marker.removed" "$MARKER"
    fi
    depmod -a "$KVER" || true
}

rm -f -- "$OVERRIDE" "$MARKER"
if ! depmod -a "$KVER"; then
    restore_removed_override
    die "depmod failed; test override was restored"
fi

SELECTED="$(modinfo -k "$KVER" -n brcmfmac 2>/dev/null || true)"
if [[ -z "$SELECTED" ]]; then
    restore_removed_override
    die "brcmfmac not found after removal; test override was restored"
fi
case "$(realpath -m "$SELECTED")" in
    "$MODROOT"/kernel/*) ;;
    *)
        restore_removed_override
        die "Package module was not selected; test override was restored"
        ;;
esac

if [[ -n "${SUDO_UID-}" && -n "${SUDO_GID-}" ]]; then
    chown -R "$SUDO_UID:$SUDO_GID" "$BACKUP" 2>/dev/null || true
fi
printf 'Project override removed for %s.\n' "$KVER"
printf 'Selected stock module: %s\n' "$SELECTED"
printf 'Removed test module backed up to: %s\n' "$BACKUP"
printf 'Package-owned brcmfmac.ko.zst was not modified.\n'
if [[ "$KVER" == "$(uname -r)" ]]; then
    echo "Reboot to activate stock driver: sudo reboot"
else
    printf 'Override removed for the non-running kernel %s. Reboot into that kernel to activate stock driver.\n' "$KVER"
fi
printf 'The currently loaded module was not unloaded or replaced.\n'
