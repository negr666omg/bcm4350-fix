#!/usr/bin/env bash
# One-time, ABI-only snapshot for an exact-kernel GitHub Actions module build.
# Does NOT inspect hardware, scan Wi-Fi, or rerun the A1708 mega-dump.
set -Eeuo pipefail
umask 077

REPO="$(cd "$(dirname "$0")/.." && pwd)"
BRANCH="dev/bcm4350-investigation"
KVER="$(uname -r)"
KDIR="/usr/lib/modules/$KVER/build"
STAMP="$(date -u +%Y%m%d-%H%M%S)"
WORK="$REPO/.work/kernel-abi-$STAMP"
DEST="$WORK/kernel-abi-$STAMP"
ARCHIVE="$REPO/reports/kernel-abi-$STAMP.tar.gz"

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
need_file() { [[ -s "$1" ]] || die "Required kernel build file missing or unreadable: $1"; }

[[ -d "$REPO/.git" ]] || die "Run this from ~/bcm4350-fix."
[[ "$(git -C "$REPO" branch --show-current)" == "$BRANCH" ]] ||
    die "Switch to $BRANCH before publishing the ABI snapshot."
REMOTE="$(git -C "$REPO" remote get-url origin 2>/dev/null || true)"
case "$REMOTE" in
  https://github.com/negr666omg/bcm4350-fix.git|git@github.com:negr666omg/bcm4350-fix.git|https://github.com/negr666omg/bcm4350-fix) ;;
  *) die "Unexpected origin remote: $REMOTE" ;;
esac
[[ -z "$(git -C "$REPO" status --porcelain --untracked-files=all)" ]] || {
    git -C "$REPO" status --short
    die "Working tree must be clean. This script publishes only its ABI archive."
}
[[ -f "$KDIR/Makefile" ]] || die "Kernel build tree missing: $KDIR"
[[ "$(make -s -C "$KDIR" kernelrelease)" == "$KVER" ]] ||
    die "Kernel build-tree release does not match uname -r."

need_file "$KDIR/.config"
need_file "$KDIR/Module.symvers"
need_file "$KDIR/include/config/auto.conf"
need_file "$KDIR/include/config/kernel.release"
need_file "$KDIR/include/generated/autoconf.h"
need_file "$KDIR/include/generated/utsrelease.h"
need_file "$KDIR/include/generated/bounds.h"
need_file "$KDIR/include/generated/asm-offsets.h"
mkdir -p "$REPO/reports"
[[ -d "$KDIR/include/config" ]] || die "include/config directory missing"
[[ -d "$KDIR/include/generated" ]] || die "include/generated directory missing"
[[ -d "$KDIR/arch/x86/include/generated" ]] || die "x86 generated headers missing"

grep -q '^CONFIG_BRCMFMAC=m$' "$KDIR/.config" ||
    die "This kernel config does not build brcmfmac as a module."
[[ "$(cat "$KDIR/include/config/kernel.release")" == "$KVER" ]] ||
    die "include/config/kernel.release does not match running kernel."

CORE_VERMAGIC="$(modinfo -k "$KVER" -F vermagic brcmfmac 2>/dev/null || true)"
CORE_SRCVERSION="$(modinfo -k "$KVER" -F srcversion brcmfmac 2>/dev/null || true)"
WCC_VERMAGIC="$(modinfo -k "$KVER" -F vermagic brcmfmac_wcc 2>/dev/null || true)"
WCC_SRCVERSION="$(modinfo -k "$KVER" -F srcversion brcmfmac_wcc 2>/dev/null || true)"
[[ "$CORE_VERMAGIC" == "$KVER "* ]] || die "Cannot verify stock brcmfmac vermagic for $KVER."
[[ "$WCC_VERMAGIC" == "$KVER "* ]] || die "Cannot verify stock brcmfmac_wcc vermagic for $KVER."
[[ "$WCC_SRCVERSION" =~ ^[A-Fa-f0-9]+$ ]] || die "Cannot verify installed brcmfmac_wcc srcversion."

mkdir -p "$DEST/kernel-build-evidence"
ABI="$DEST/kernel-build-evidence"
cp "$KDIR/.config" "$ABI/kernel.config"
cp "$KDIR/Module.symvers" "$ABI/Module.symvers"
cp "$KDIR/include/config/auto.conf" "$ABI/include-config-auto.conf"
cp "$KDIR/include/config/kernel.release" "$ABI/include-config-kernel.release"
cp "$KDIR/include/generated/autoconf.h" "$ABI/include-generated-autoconf.h"
cp "$KDIR/include/generated/utsrelease.h" "$ABI/include-generated-utsrelease.h"
cp "$KDIR/include/generated/bounds.h" "$ABI/include-generated-bounds.h"
cp "$KDIR/include/generated/asm-offsets.h" "$ABI/include-generated-asm-offsets.h"

# Deterministic bundle: exclude compile.h and .cmd files which can expose
# host/user/compiler invocation details. Normalize timestamps and ownership.
tar --format=gnu --sort=name --mtime='@0' --owner=0 --group=0 --numeric-owner \
    --exclude='compile.h' --exclude='*.cmd' \
    -cf - -C "$KDIR" include/config include/generated arch/x86/include/generated |
    gzip -n > "$ABI/generated-build-headers.tar.gz"

cat > "$ABI/metadata.txt" <<EOF
artifact_format=1
snapshot_type=kernel-abi-only
kernel_release=$KVER
kernel_dir=$KDIR
kernel_dir_real=$(readlink -f "$KDIR")
kernel_vermagic=$CORE_VERMAGIC
kernel_core_srcversion=$CORE_SRCVERSION
stock_wcc_vermagic=$WCC_VERMAGIC
stock_wcc_srcversion=$WCC_SRCVERSION
generated_headers_sha256=$(sha256sum "$ABI/generated-build-headers.tar.gz" | awk '{print $1}')
EOF

(
    cd "$DEST"
    find kernel-build-evidence -type f -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS
)
tar --format=gnu --sort=name --mtime='@0' --owner=0 --group=0 --numeric-owner \
    -czf "$ARCHIVE" -C "$WORK" "kernel-abi-$STAMP"
chmod 600 "$ARCHIVE"
rm -rf "$WORK"

printf 'Kernel ABI snapshot ready (no hardware mega-dump was run).\n'
printf 'Kernel: %s\n' "$KVER"
printf 'Core vermagic: %s\n' "$CORE_VERMAGIC"
printf 'WCC srcversion: %s\n' "$WCC_SRCVERSION"
printf 'Archive: %s\n' "$ARCHIVE"
printf '\nPublishing only this ABI archive to GitHub...\n'
git -C "$REPO" add -f -- "$ARCHIVE"
git -C "$REPO" commit -m "Add one-time kernel ABI snapshot $KVER"
git -C "$REPO" push origin "$BRANCH"
printf '\nPublished kernel ABI snapshot: reports/kernel-abi-%s.tar.gz\n' "$STAMP"
printf 'This snapshot is reused for subsequent driver patch builds.\n'
printf 'Repeat only after the installed kernel/build ABI changes.\n'
