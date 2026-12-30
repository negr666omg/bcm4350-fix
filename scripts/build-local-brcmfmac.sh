#!/usr/bin/env bash
# Build the user's patched brcmfmac against the exact running CachyOS kernel.
# This script only edits the existing source tree and creates .ko files there.
# It never installs, loads, unloads, or replaces a live kernel module.
set -euo pipefail

if [ "${ALLOW_LOCAL_BRCMFMAC_BUILD:-}" != "1" ]; then
    echo "Local compilation is disabled by default. The maintained path is GitHub Actions." >&2
    echo "For an explicitly requested local build only: ALLOW_LOCAL_BRCMFMAC_BUILD=1 bash scripts/build-local-brcmfmac.sh" >&2
    exit 2
fi

KVER="$(uname -r)"
EXPECTED="7.4.0-6-cachyos"
if [ "$KVER" != "$EXPECTED" ]; then
    echo "Refusing: expected kernel $EXPECTED, running $KVER." >&2
    exit 1
fi

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KDIR="/usr/lib/modules/$KVER/build"
SOURCE_ROOT="$REPO/cachyos-7.4.0-5"
SRC="$SOURCE_ROOT/drivers/net/wireless/broadcom/brcm80211/brcmfmac"
PATCH="$REPO/patches/0003-brcmfmac-expose-sta-info-tx-retries.patch"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG="$REPO/reports/builds/bcm4350-local-build-$STAMP.log"
BACKUP="$REPO/.work/build-backups/$STAMP"

fail() { echo "ERROR: $*" >&2; exit 1; }

[ -f "$KDIR/Makefile" ] || fail "kernel build tree missing: $KDIR"
[ -f "$KDIR/Module.symvers" ] || fail "Module.symvers missing: $KDIR/Module.symvers"
[ -f "$KDIR/.config" ] || fail "kernel .config missing"
[ -f "$SRC/Makefile" ] || fail "CachyOS source tree missing: $SRC"
[ -f "$SRC/cfg80211.c" ] || fail "cfg80211.c missing"
[ -f "$PATCH" ] || fail "retry diagnostic patch missing"

grep -q '^CONFIG_BRCMFMAC=m$' "$KDIR/.config" ||
    fail "kernel is not configured with CONFIG_BRCMFMAC=m"
grep -q '^CONFIG_BRCMDBG=y$' "$KDIR/.config" ||
    fail "kernel is not configured with CONFIG_BRCMDBG=y"
grep -q '^CONFIG_DEBUG_FS=y$' "$KDIR/.config" ||
    fail "kernel is not configured with CONFIG_DEBUG_FS=y"

# This source tree must already contain the reviewed STA_INFO v7 decoder and
# association HT-IE diagnostics. Do not silently build an incomplete driver.
grep -q 'brcmf_rspec_to_rate_info' "$SRC/cfg80211.c" ||
    fail "STA_INFO v7 ratespec patch 0001 is not present in cfg80211.c"
grep -q 'brcmf_log_assoc_ht_ies' "$SRC/cfg80211.c" ||
    fail "association HT-IE diagnostics are not present in cfg80211.c"

# Apply retry-reporting patch once; use -p7 because SRC is the brcmfmac
# subdirectory rather than the kernel source root.
if ! grep -q 'sinfo->tx_retries = min_t' "$SRC/cfg80211.c"; then
    echo "Checking TX retry patch..."
    patch --dry-run -p7 -d "$SRC" < "$PATCH"
    patch -p7 -d "$SRC" < "$PATCH"
fi
grep -q 'sinfo->tx_retries = min_t' "$SRC/cfg80211.c" ||
    fail "TX retry patch did not apply"

# Preserve any earlier test modules before cleaning generated build products.
mkdir -p "$BACKUP" "$(dirname "$LOG")"
for f in "$SRC/brcmfmac.ko" "$SRC/wcc/brcmfmac-wcc.ko"; do
    if [ -f "$f" ]; then
        cp -a "$f" "$BACKUP/"
    fi
done

echo "Kernel: $KVER"
echo "Kernel build tree: $KDIR"
echo "Source: $SRC"
echo "Compiler: $(clang --version | head -n 1)"
echo "Build log: $LOG"
echo "Previous .ko files (if any) backed up to: $BACKUP"

make -C "$KDIR" M="$SRC" clean

set +e
make -C "$KDIR" M="$SRC" LLVM=1 LLVM_IAS=1 KCFLAGS=-DDEBUG \
    -j"$(nproc)" modules 2>&1 | tee "$LOG"
BUILD_STATUS="${PIPESTATUS[0]}"
set -e
[ "$BUILD_STATUS" -eq 0 ] || fail "Kbuild failed; see $LOG"

[ -s "$SRC/brcmfmac.ko" ] || fail "brcmfmac.ko was not produced"
[ -s "$SRC/wcc/brcmfmac-wcc.ko" ] || fail "WCC module was not produced"

CORE_VERMAGIC="$(modinfo -F vermagic "$SRC/brcmfmac.ko")"
WCC_VERMAGIC="$(modinfo -F vermagic "$SRC/wcc/brcmfmac-wcc.ko")"
case "$CORE_VERMAGIC" in "$KVER "*) ;; *) fail "core vermagic mismatch: $CORE_VERMAGIC";; esac
case "$WCC_VERMAGIC" in "$KVER "*) ;; *) fail "WCC vermagic mismatch: $WCC_VERMAGIC";; esac

if grep -qE 'WARNING: modpost: .*undefined|ERROR: modpost:' "$LOG"; then
    fail "MODPOST reported unresolved symbols; inspect $LOG"
fi

echo
echo "=== brcmfmac.ko ==="
modinfo "$SRC/brcmfmac.ko" |
    grep -E '^(filename|version|srcversion|vermagic|depends|signer):'
echo
echo "=== brcmfmac-wcc.ko ==="
modinfo "$SRC/wcc/brcmfmac-wcc.ko" |
    grep -E '^(filename|version|srcversion|vermagic|depends|signer):'

STOCK_WCC_SRC="$(modinfo -F srcversion brcmfmac_wcc 2>/dev/null || true)"
BUILT_WCC_SRC="$(modinfo -F srcversion "$SRC/wcc/brcmfmac-wcc.ko")"
if [ -n "$STOCK_WCC_SRC" ]; then
    echo "Installed WCC srcversion: $STOCK_WCC_SRC"
    echo "Built WCC srcversion:     $BUILT_WCC_SRC"
    [ "$STOCK_WCC_SRC" = "$BUILT_WCC_SRC" ] ||
        echo "WARNING: built WCC differs from installed WCC; do not install."
fi

echo
echo "BUILD SUCCESSFUL."
echo "No module was installed, loaded, unloaded, or replaced."
echo "The current Wi-Fi driver and firmware remain untouched."
