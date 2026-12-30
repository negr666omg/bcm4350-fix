#!/usr/bin/env bash
# Install only a verified exact-kernel brcmfmac test artifact from this project.
# The package-owned stock module is never overwritten.
set -Eeuo pipefail
umask 077

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
[[ $# -eq 1 ]] || die "Usage: $0 /path/to/exact-abi-artifact.zip"
ARTIFACT="$(realpath -e -- "$1")" || die "Artifact file not found: $1"
[[ -f "$ARTIFACT" ]] || die "Not a regular file: $ARTIFACT"

SCRIPT="$(realpath -e -- "${BASH_SOURCE[0]}")"
REPO="$(cd "$(dirname "$SCRIPT")/.." && pwd)"
if [[ $EUID -ne 0 ]]; then
    command -v sudo >/dev/null 2>&1 || die "sudo is required"
    exec sudo -- "$SCRIPT" "$ARTIFACT"
fi

KVER="$(uname -r)"
MODROOT=""
for candidate in "/usr/lib/modules/$KVER" "/lib/modules/$KVER"; do
    if [[ -d "$candidate" ]]; then
        MODROOT="$(realpath -e "$candidate")"
        break
    fi
done
[[ -n "$MODROOT" ]] || die "No module tree found for running kernel $KVER"
KDIR="$MODROOT/build"
[[ -f "$KDIR/Makefile" ]] || die "Kernel build tree missing: $KDIR"

required_files=(
  "$KDIR/.config"
  "$KDIR/Module.symvers"
  "$KDIR/include/config/auto.conf"
  "$KDIR/include/config/kernel.release"
  "$KDIR/include/generated/autoconf.h"
  "$KDIR/include/generated/utsrelease.h"
  "$KDIR/include/generated/bounds.h"
  "$KDIR/include/generated/asm-offsets.h"
  "$KDIR/include/config"
  "$KDIR/include/generated"
  "$KDIR/arch/x86/include/generated"
)
for file in "${required_files[@]}"; do
    [[ -s "$file" || -d "$file" ]] || die "Required kernel ABI input missing: $file"
done

WORK="$REPO/.work"
mkdir -p "$WORK"
TMP="$(mktemp -d "$WORK/install-brcmfmac.XXXXXX")"
cleanup() { rm -rf -- "$TMP"; }
trap cleanup EXIT

# Extract only allowlisted basenames; reject duplicate entries and path traversal.
python3 - "$ARTIFACT" "$TMP" <<'PY'
import pathlib
import sys
import zipfile

archive, outdir = sys.argv[1:3]
wanted = {"brcmfmac.ko", "MANIFEST.txt", "SHA256SUMS"}
try:
    with zipfile.ZipFile(archive) as zf:
        for name in wanted:
            matches = []
            for info in zf.infolist():
                path = pathlib.PurePosixPath(info.filename)
                if path.name == name and not info.is_dir() and ".." not in path.parts:
                    matches.append(info)
            if len(matches) != 1:
                raise SystemExit(f"Expected exactly one {name}; found {len(matches)}")
            pathlib.Path(outdir, name).write_bytes(zf.read(matches[0]))
except (OSError, zipfile.BadZipFile) as exc:
    raise SystemExit(f"Cannot read artifact ZIP: {exc}")
PY

cd "$TMP"
sha256sum -c SHA256SUMS || die "Artifact checksum verification failed"

manifest_value() {
    awk -F= -v key="$1" '$1 == key { sub(/^[^=]*=/, ""); print; exit }' MANIFEST.txt
}
verify_hash() {
    local key="$1" file="$2" expected actual
    expected="$(manifest_value "$key")"
    [[ "$expected" =~ ^[[:xdigit:]]{64}$ ]] || die "Invalid manifest hash: $key"
    actual="$(sha256sum "$file" | awk '{print $1}')"
    [[ "$actual" == "$expected" ]] || die "Local kernel ABI mismatch: $file"
}

[[ "$(manifest_value artifact_format)" == "1" ]] || die "Unsupported artifact format"
[[ "$(manifest_value installable)" == "true" ]] || die "Artifact is not marked installable"
[[ "$(manifest_value build_type)" == "exact-kernel-abi" ]] || die "Not an exact-kernel build"
[[ "$(manifest_value driver_module)" == "brcmfmac" ]] || die "Unexpected module name"
[[ "$(manifest_value kernel_release)" == "$KVER" ]] ||
    die "Kernel mismatch: artifact targets $(manifest_value kernel_release); running $KVER"

EXPECTED_VERMAGIC="$(manifest_value kernel_vermagic)"
ACTUAL_VERMAGIC="$(modinfo -F vermagic brcmfmac.ko)"
[[ -n "$EXPECTED_VERMAGIC" && "$ACTUAL_VERMAGIC" == "$EXPECTED_VERMAGIC" ]] ||
    die "vermagic mismatch: got '$ACTUAL_VERMAGIC', expected '$EXPECTED_VERMAGIC'"
[[ "$(modinfo -F name brcmfmac.ko)" == "brcmfmac" ]] || die "Module name mismatch"
ACTUAL_SRCVERSION="$(modinfo -F srcversion brcmfmac.ko)"
[[ -n "$ACTUAL_SRCVERSION" && "$ACTUAL_SRCVERSION" == "$(manifest_value module_srcversion)" ]] ||
    die "Module srcversion mismatch"

verify_hash kernel_config_sha256 "$KDIR/.config"
verify_hash module_symvers_sha256 "$KDIR/Module.symvers"
verify_hash include_config_auto_sha256 "$KDIR/include/config/auto.conf"
verify_hash include_config_kernel_release_sha256 "$KDIR/include/config/kernel.release"
verify_hash include_generated_autoconf_sha256 "$KDIR/include/generated/autoconf.h"
verify_hash include_generated_utsrelease_sha256 "$KDIR/include/generated/utsrelease.h"
verify_hash include_generated_bounds_sha256 "$KDIR/include/generated/bounds.h"
verify_hash include_generated_asm_offsets_sha256 "$KDIR/include/generated/asm-offsets.h"

tar --format=gnu --sort=name --mtime='@0' --owner=0 --group=0 --numeric-owner \
    --exclude='compile.h' --exclude='*.cmd' \
    -cf - -C "$KDIR" include/config include/generated arch/x86/include/generated |
    gzip -n > "$TMP/local-generated-build-headers.tar.gz"
verify_hash generated_headers_sha256 "$TMP/local-generated-build-headers.tar.gz"

EXPECTED_WCC="$(manifest_value stock_wcc_srcversion)"
ACTUAL_WCC="$(modinfo -k "$KVER" -F srcversion brcmfmac_wcc 2>/dev/null || true)"
[[ -n "$EXPECTED_WCC" && "$ACTUAL_WCC" == "$EXPECTED_WCC" ]] ||
    die "Installed WCC srcversion mismatch; refusing a mixed module pair"

UPDATES="$MODROOT/updates"
OVERRIDE="$UPDATES/brcmfmac.ko"
MARKER="$UPDATES/brcmfmac.ko.bcm4350-fix"
mkdir -p "$UPDATES"
if [[ -e "$OVERRIDE" && ! -f "$MARKER" ]]; then
    die "Unmanaged updates/brcmfmac.ko exists; refusing to overwrite it"
fi
if [[ -f "$MARKER" ]] && ! grep -qx 'managed_by=bcm4350-fix' "$MARKER"; then
    die "Existing override marker is not owned by this project"
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$WORK/driver-backups/$KVER/install-$STAMP"
mkdir -p "$BACKUP"
if [[ -f "$OVERRIDE" ]]; then cp -a "$OVERRIDE" "$BACKUP/brcmfmac.ko.previous"; fi
if [[ -f "$MARKER" ]]; then cp -a "$MARKER" "$BACKUP/brcmfmac.ko.marker.previous"; fi

restore_previous() {
    rm -f -- "$OVERRIDE" "$MARKER"
    if [[ -f "$BACKUP/brcmfmac.ko.previous" ]]; then
        cp -a "$BACKUP/brcmfmac.ko.previous" "$OVERRIDE"
        cp -a "$BACKUP/brcmfmac.ko.marker.previous" "$MARKER"
    fi
    depmod -a "$KVER" || true
}

install -m 0644 brcmfmac.ko "$OVERRIDE"
{
    echo 'managed_by=bcm4350-fix'
    printf 'kernel_release=%s\n' "$KVER"
    printf 'module_srcversion=%s\n' "$ACTUAL_SRCVERSION"
    printf 'artifact_build_commit=%s\n' "$(manifest_value investigation_commit)"
    printf 'installed_at=%s\n' "$STAMP"
} > "$MARKER"
chmod 0644 "$MARKER"

if ! depmod -a "$KVER"; then
    restore_previous
    die "depmod failed; previous override restored"
fi
SELECTED="$(modinfo -k "$KVER" -n brcmfmac 2>/dev/null || true)"
if [[ -z "$SELECTED" || "$(realpath -m "$SELECTED")" != "$(realpath -m "$OVERRIDE")" ]]; then
    restore_previous
    die "modinfo did not select updates/brcmfmac.ko; previous override restored"
fi

if [[ -n "${SUDO_UID:-}" && -n "${SUDO_GID:-}" ]]; then
    chown -R "$SUDO_UID:$SUDO_GID" "$BACKUP" 2>/dev/null || true
fi

printf '\nVerified test driver installed.\n'
printf 'Kernel:     %s\n' "$KVER"
printf 'Module:     %s\n' "$OVERRIDE"
printf 'srcversion: %s\n' "$ACTUAL_SRCVERSION"
printf 'vermagic:   %s\n' "$ACTUAL_VERMAGIC"
printf 'Backup:     %s\n' "$BACKUP"
printf '\nStock package module was not overwritten.\n'
printf 'Currently loaded driver was not unloaded or replaced.\n'
printf 'Reboot to activate. Roll back with:\n%s\n' "$REPO/scripts/rollback-stock-brcmfmac.sh"
