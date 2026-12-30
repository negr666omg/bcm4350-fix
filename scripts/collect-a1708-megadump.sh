#!/usr/bin/env bash
# Read-only Apple MacBookPro14,1 / BCM4350 evidence collector.
# No builds, installs, module reloads, network changes, scans, or reboots.
set -Eeuo pipefail
umask 077

REPO="$(cd "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
STAMP="${1:-$(date +%Y%m%d-%H%M%S)}"
DEST="$REPO/reports/a1708-megadump-$STAMP"
KVER="$(uname -r)"
KDIR="/usr/lib/modules/$KVER/build"
SOURCE_ROOT="$REPO/cachyos-7.4.0-5"
SRC="$SOURCE_ROOT/drivers/net/wireless/broadcom/brcm80211/brcmfmac"
RAW="$DEST/report.raw"
REPORT="$DEST/report.txt"
BUILD_EVIDENCE="$DEST/kernel-build-evidence"
ARCHIVE="$REPO/reports/a1708-megadump-$STAMP.tar.gz"

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
[ -d "$REPO/.git" ] || die "Run this from the cloned bcm4350-fix repository."
[ ! -e "$DEST" ] || die "Output already exists: $DEST"
command -v tar >/dev/null 2>&1 || die "tar is required."
command -v sed >/dev/null 2>&1 || die "sed is required."

mkdir -p "$DEST" "$BUILD_EVIDENCE"
if [ "$EUID" -ne 0 ] && command -v sudo >/dev/null 2>&1; then
    printf 'One sudo authentication may be requested for read-only kernel/PCI logs.\n'
    sudo -v || true
fi

section() { printf '\n\n========== %s ==========\n' "$*"; }
run() {
    printf '\n$'
    printf ' %q' "$@"
    printf '\n'
    if command -v "$1" >/dev/null 2>&1; then
        "$@" 2>&1 || printf '[exit status: %s]\n' "$?"
    else
        printf '[not installed: %s]\n' "$1"
    fi
}
run_priv() {
    printf '\n$ sudo'
    printf ' %q' "$@"
    printf '\n'
    if [ "$EUID" -eq 0 ]; then
        "$@" 2>&1 || printf '[exit status: %s]\n' "$?"
    elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        sudo -n "$@" 2>&1 || printf '[exit status: %s]\n' "$?"
    else
        printf '[skipped: sudo authorization unavailable]\n'
    fi
}
copy_if_readable() {
    local src="$1" dst="$2"
    if [ -r "$src" ]; then
        mkdir -p "$(dirname "$dst")"
        cat "$src" > "$dst"
        printf 'Captured: %s\n' "$src"
    else
        printf 'Unavailable: %s\n' "$src"
    fi
}

{
    section "COLLECTION METADATA"
    printf 'Timestamp UTC: '; date -u --iso-8601=seconds
    printf 'Kernel release: %s\n' "$KVER"
    printf 'Architecture: '; uname -m
    printf 'Repository branch/commit:\n'
    git -C "$REPO" branch --show-current 2>&1 || true
    git -C "$REPO" log -1 --format='%H %cs %s' 2>&1 || true
    printf 'Collector: scripts/collect-a1708-megadump.sh\n'
    printf 'This is a read-only snapshot. No local compilation was run.\n'

    section "A1708 / DMI IDENTITY (SERIALS OMITTED)"
    for key in sys_vendor product_name product_version board_vendor board_name bios_vendor bios_version bios_date chassis_type; do
        file="/sys/class/dmi/id/$key"
        if [ -r "$file" ]; then
            printf '%s: ' "$key"
            cat "$file"
        fi
    done
    run lscpu
    run free -h
    run lsblk -o NAME,TYPE,SIZE,ROTA,TRAN,MODEL
    run lspci -nnk
    run lspci -t
    run lsusb
    run lsusb -t
    if command -v lshw >/dev/null 2>&1; then
        run lshw -sanitize -short
    fi

    section "OS / KERNEL / BOOT CONFIG"
    run cat /etc/os-release
    run uname -r
    run uname -v
    run pacman -Q
    printf '\nRelevant installed packages:\n'
    pacman -Q 2>/dev/null | grep -iE '^(linux|cachyos|clang|llvm|lld|broadcom|linux-firmware|iw |wireless_tools|ethtool|pciutils|kmod|dkms)' || true
    printf '\nKernel command-line options relevant to PCIe/IOMMU:\n'
    if [ -r /proc/cmdline ]; then
        tr ' ' '\n' < /proc/cmdline | grep -iE '^(intel_iommu|iommu|pcie_aspm|pcie_port_pm|pci=|acpi_osi|mitigations|nowatchdog)' || true
    fi
    run cat /proc/sys/kernel/tainted
    run cat /proc/sys/kernel/osrelease
    run clang --version
    run clang-23 --version
    run gcc --version
    run ld.lld --version
    run llvm-ar --version

    section "KERNEL BUILD TREE IDENTITY"
    printf 'KDIR: %s\n' "$KDIR"
    printf 'Resolved KDIR: '; readlink -f "$KDIR" 2>&1 || true
    printf 'KDIR Makefile: '; [ -r "$KDIR/Makefile" ] && echo present || echo missing
    printf 'Kernel source/build files:\n'
    for f in Makefile .config Module.symvers include/config/auto.conf include/generated/autoconf.h include/generated/utsrelease.h; do
        p="$KDIR/$f"
        if [ -r "$p" ]; then
            printf '%s: present (%s bytes)\n' "$f" "$(stat -c %s "$p" 2>/dev/null || echo '?')"
        else
            printf '%s: MISSING\n' "$f"
        fi
    done
    if [ -r "$KDIR/Makefile" ]; then
        run make -s -C "$KDIR" kernelrelease
        run make -s -C "$KDIR" kernelversion
    fi
    if [ -r "$KDIR/.config" ]; then
        printf '\nSelected kernel config:\n'
        grep -E '^(CONFIG_(BRCMFMAC|BRCMUTIL|BRCMDBG|DEBUG_FS|CFG80211|MAC80211|MAC80211_DEBUGFS|WLAN_VENDOR_BROADCOM|PCI|PCIEPORTBUS|PCIEAER|IOMMU_SUPPORT|INTEL_IOMMU|INTEL_IOMMU_DEFAULT_ON|DMADEVICES|FW_LOADER|MODULES|MODVERSIONS|LOCALVERSION))=|^# CONFIG_(BRCMFMAC|BRCMUTIL|BRCMDBG|DEBUG_FS|CFG80211|MAC80211|PCIEAER|INTEL_IOMMU|MODVERSIONS) is not set' "$KDIR/.config" || true
    fi
    printf '\nKernel package ownership:\n'
    pacman -Qo "$KDIR/Makefile" 2>&1 || true
    pacman -Qo "/usr/lib/modules/$KVER" 2>&1 || true

    section "KERNEL MODULES / LOADED STATE"
    run lsmod
    run modinfo brcmfmac
    run modinfo brcmfmac_wcc
    for module in brcmfmac brcmfmac_wcc cfg80211 brcmutil; do
        for key in version srcversion taint; do
            p="/sys/module/$module/$key"
            if [ -r "$p" ]; then
                printf '%s/%s: ' "$module" "$key"
                cat "$p"
            fi
        done
    done
    for p in /sys/module/brcmfmac/parameters/*; do
        [ -r "$p" ] || continue
        case "$(basename "$p")" in
            roamoff|fcmode|feature_disable|ignore_probe_fail|txglomsz|rxglomsz)
                printf '%s: ' "$(basename "$p")"; cat "$p"
                ;;
        esac
    done
    printf '\nInstalled BCM4350-related module files:\n'
    find "/usr/lib/modules/$KVER" -type f \( -iname '*brcmfmac*' -o -iname '*brcmutil*' \) -print 2>/dev/null | sort
    printf '\nModule hashes:\n'
    find "/usr/lib/modules/$KVER" -type f \( -iname '*brcmfmac*' -o -iname '*brcmutil*' \) -print0 2>/dev/null | xargs -0 -r sha256sum

    section "BROADCOM PCI FUNCTION / PCIe LINK"
    BDF="$(lspci -D -d 14e4:43a3 2>/dev/null | awk 'NR==1 {print $1}')"
    printf 'BCM4350 PCI BDF: %s\n' "${BDF:-not found}"
    if [ -n "$BDF" ]; then
        run_priv lspci -D -vv -s "$BDF"
        DEV="/sys/bus/pci/devices/$BDF"
        for key in vendor device subsystem_vendor subsystem_device revision class irq numa_node modalias uevent; do
            p="$DEV/$key"
            if [ -r "$p" ]; then
                printf '\n[%s]\n' "$key"
                cat "$p"
            fi
        done
        for key in current_link_speed current_link_width max_link_speed max_link_width; do
            p="$DEV/$key"
            if [ -r "$p" ]; then
                printf '%s: ' "$key"; cat "$p"
            fi
        done
        for key in control runtime_status runtime_active_time runtime_suspended_time; do
            p="$DEV/power/$key"
            if [ -r "$p" ]; then
                printf '%s: ' "$key"; cat "$p"
            fi
        done
        printf '\nPCI parent chain:\n'
        real="$(readlink -f "$DEV" 2>/dev/null || true)"
        printf '%s\n' "$real"
        if [ -n "$real" ]; then
            parent="$real"
            while [[ "$parent" == /sys/devices/* ]]; do
                parent="$(dirname "$parent")"
                [ "$parent" = /sys/devices ] && break
                printf '%s\n' "$parent"
            done
        fi
    fi
    printf '\nRelevant IOMMU groups:\n'
    for dev in /sys/bus/pci/devices/*; do
        [ -e "$dev" ] || continue
        vendor="$(cat "$dev/vendor" 2>/dev/null || true)"
        if [ "$vendor" = "0x14e4" ]; then
            printf '%s -> ' "$(basename "$dev")"
            readlink "$dev/iommu_group" 2>/dev/null || echo none
        fi
    done

    section "WIRELESS DEVICE / PHY / ASSOCIATION"
    run iw dev
    run iw reg get
    run iw phy
    run rfkill list
    IFACE="$(iw dev 2>/dev/null | awk '$1 == "Interface" {print $2; exit}')"
    if [ -n "$IFACE" ]; then
        printf 'Selected interface: %s\n' "$IFACE"
        run iw dev "$IFACE" info
        run iw dev "$IFACE" link
        run iw dev "$IFACE" station dump
        run iw dev "$IFACE" survey dump
        run iw dev "$IFACE" get power_save
        run ip -s link show dev "$IFACE"
        run ethtool -i "$IFACE"
        run ethtool -S "$IFACE"
        printf '\nCached scan results only (no scan is initiated):\n'
        run iw dev "$IFACE" scan dump
    else
        echo 'No wireless interface was discovered with iw.'
    fi
    printf '\nRelevant interrupt counters:\n'
    grep -iE 'brcm|wlan|wifi|pcie|aer' /proc/interrupts 2>/dev/null || true
    printf '\nbrcmfmac debugfs files:\n'
    if [ -d /sys/kernel/debug/ieee80211 ]; then
        find /sys/kernel/debug/ieee80211 -type f \( -iname '*msgbuf*' -o -iname '*console*' -o -iname '*firmware*' \) -print 2>/dev/null
        while IFS= read -r f; do
            printf '\n--- %s ---\n' "$f"
            run_priv cat "$f"
        done < <(find /sys/kernel/debug/ieee80211 -type f -name msgbuf_stats 2>/dev/null)
    else
        echo 'debugfs ieee80211 directory unavailable/not mounted.'
    fi

    section "FIRMWARE / NVRAM / CLM ASSETS"
    FW_DIR="/usr/lib/firmware/brcm"
    if [ -d "$FW_DIR" ]; then
        find "$FW_DIR" -maxdepth 1 \( -type f -o -type l \) -iname '*4350*' -printf '%f -> %l\n' | sort
        while IFS= read -r f; do
            target="$(readlink -f "$f" 2>/dev/null || true)"
            printf '\nFILE: %s\n' "$f"
            ls -l "$f" 2>&1 || true
            [ -n "$target" ] && printf 'TARGET: %s\n' "$target"
            if [ -f "$target" ]; then
                if [[ "$target" == *.zst ]] && command -v zstd >/dev/null 2>&1; then
                    zstd -q -dc "$target" 2>/dev/null | sha256sum
                else
                    sha256sum "$target" 2>/dev/null || true
                fi
            fi
        done < <(find "$FW_DIR" -maxdepth 1 \( -type f -o -type l \) -iname '*4350*' -print | sort)
        printf '\nWhitelisted BCM4350 NVRAM board parameters only:\n'
        while IFS= read -r f; do
            printf '\n--- %s ---\n' "$(basename "$f")"
            grep -E '^(boardtype|boardrev|sromrev|rxchain|txchain|aa2g|mcsbw202gpo|mcsbw402gpo|roamoff|ccode|regrev|vendid|devid)=' "$f" || true
        done < <(find "$FW_DIR" -maxdepth 1 -type f -iname '*4350*' -iname '*.txt' -print)
    fi

    section "BLUETOOTH / COEXISTENCE STATE"
    run rfkill list
    run bluetoothctl show
    run systemctl is-active bluetooth

    section "RELEVANT KERNEL LOGS (CURRENT BOOT)"
    if command -v journalctl >/dev/null 2>&1; then
        printf '$ journalctl -b -k | grep -Ei brcmfmac/BCM4350/firmware/PCIe/AER/IOMMU/DMA\n'
        if [ "$EUID" -eq 0 ]; then
            journalctl -b -k --no-pager -o short-monotonic 2>&1
        elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
            sudo -n journalctl -b -k --no-pager -o short-monotonic 2>&1
        else
            journalctl -b -k --no-pager -o short-monotonic 2>&1
        fi | grep -iE 'brcmfmac|brcmutil|BCM4350|firmware.*brcm|DMAR|IOMMU|PCIe|AER|DMA|msgbuf|pcie.*error|error.*pcie' | tail -n 700 || true
    fi
    printf '\n$ dmesg filtered for BCM4350/PCIe/IOMMU/DMA\n'
    if [ "$EUID" -eq 0 ]; then
        dmesg --color=never 2>&1
    elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        sudo -n dmesg --color=never 2>&1
    else
        dmesg --color=never 2>&1
    fi | grep -iE 'brcmfmac|brcmutil|BCM4350|firmware.*brcm|DMAR|IOMMU|PCIe|AER|DMA|msgbuf|pcie.*error|error.*pcie' | tail -n 700 || true

    section "EXISTING CACHYOS SOURCE TREE (NO DOWNLOAD / NO MODIFICATION)"
    printf 'Expected repo-local source: %s\n' "$SRC"
    printf 'Source root: %s\n' "$SOURCE_ROOT"
    if [ -d "$SRC" ]; then
        if [ -e "$SOURCE_ROOT/.git" ]; then
            run git -C "$SOURCE_ROOT" status --short --branch
            run git -C "$SOURCE_ROOT" log -1 --format='%H %cs %s'
        else
            printf 'Source tree is not an independent Git checkout; parent repository Git metadata was not used.\n'
        fi
        for f in Makefile cfg80211.c debug.c debug.h pcie.c msgbuf.c common.c fwil.c fwil_types.h; do
            [ -r "$SRC/$f" ] && sha256sum "$SRC/$f"
        done
        printf '\nPatch/function markers:\n'
        grep -nE 'BRCMF_RSPEC_ENCODING_MASK|brcmf_rspec_to_rate_info|brcmf_sta_info_get_rate|brcmf_log_assoc_ht_ies|tx_retries = min_t|firmware.*asset|CLM|TXCAP' \
            "$SRC/cfg80211.c" "$SRC/pcie.c" "$SRC/core.c" "$SRC/firmware.c" 2>/dev/null || true
        printf '\nExisting built module metadata (if present):\n'
        for f in "$SRC/brcmfmac.ko" "$SRC/wcc/brcmfmac-wcc.ko"; do
            if [ -s "$f" ]; then
                sha256sum "$f"
                modinfo "$f" 2>&1 | grep -E '^(filename|version|srcversion|vermagic|depends|signer):' || true
            fi
        done
    else
        echo 'Existing source tree not found at the recorded path; it was not downloaded.'
    fi

    section "END / PRIVACY"
    echo 'Collected read-only hardware, driver, firmware and build metadata.'
    echo 'No passwords, Wi-Fi credentials, connection profiles, private keys or firmware binaries were collected.'
    echo 'MAC addresses, SSID values, serial/UUID fields and home-directory usernames are redacted from report.txt.'
    echo 'The repository is PUBLIC: inspect the archive before pushing it.'
} > "$RAW" 2>&1

# Remove common identifiers before creating anything intended for GitHub.
sed -E \
    -e 's/([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}/<MAC-REDACTED>/g' \
    -e 's/.*SSID.*/[SSID-bearing line redacted]/I' \
    -e 's/(BSSID[[:space:]]*[:=][[:space:]]*).*/\1<REDACTED>/I' \
    -e 's/^(Name:[[:space:]]*).*/\1<REDACTED>/I' \
    -e 's/(hostname[[:space:]]*[:=][[:space:]]*).*/\1<REDACTED>/I' \
    -e 's#/home/[^/[:space:]]+#/home/<USER>#g' \
    -e 's/(Serial Number:[[:space:]]*).*/\1<REDACTED>/I' \
    -e 's/(UUID:[[:space:]]*).*/\1<REDACTED>/I' \
    -e 's/(Asset Tag:[[:space:]]*).*/\1<REDACTED>/I' \
    "$RAW" > "$REPORT"
rm -f "$RAW"

# Exact-kernel build evidence for a strict GitHub Actions external-module build.
# Never copy compile.h or Kbuild .cmd files: they may disclose local host/user paths.
copy_if_readable "$KDIR/.config" "$BUILD_EVIDENCE/kernel.config"
copy_if_readable "$KDIR/Module.symvers" "$BUILD_EVIDENCE/Module.symvers"
copy_if_readable "$KDIR/include/config/auto.conf" "$BUILD_EVIDENCE/include-config-auto.conf"
copy_if_readable "$KDIR/include/config/kernel.release" "$BUILD_EVIDENCE/include-config-kernel.release"
copy_if_readable "$KDIR/include/generated/autoconf.h" "$BUILD_EVIDENCE/include-generated-autoconf.h"
copy_if_readable "$KDIR/include/generated/utsrelease.h" "$BUILD_EVIDENCE/include-generated-utsrelease.h"
copy_if_readable "$KDIR/include/generated/bounds.h" "$BUILD_EVIDENCE/include-generated-bounds.h"
copy_if_readable "$KDIR/include/generated/asm-offsets.h" "$BUILD_EVIDENCE/include-generated-asm-offsets.h"

if [ -d "$KDIR/include/config" ] &&
   [ -d "$KDIR/include/generated" ] &&
   [ -d "$KDIR/arch/x86/include/generated" ]; then
    tar --sort=name --mtime='@0' --owner=0 --group=0 --numeric-owner \
        --exclude='compile.h' --exclude='*.cmd' \
        -cf - -C "$KDIR" include/config include/generated arch/x86/include/generated |
        gzip -n > "$BUILD_EVIDENCE/generated-build-headers.tar.gz"
else
    printf 'Missing generated header directories in KDIR.\n' \
        > "$BUILD_EVIDENCE/generated-build-headers.MISSING"
fi

printf 'KVER=%s\nKDIR=%s\nKDIR_REAL=%s\n' \
    "$KVER" "$KDIR" "$(readlink -f "$KDIR" 2>/dev/null || true)" \
    > "$BUILD_EVIDENCE/metadata.txt"
printf 'BRCMFMAC_SRCVERSION=%s\n' \
    "$(cat /sys/module/brcmfmac/srcversion 2>/dev/null || modinfo -F srcversion brcmfmac 2>/dev/null || true)" \
    >> "$BUILD_EVIDENCE/metadata.txt"
printf 'BRCMFMAC_VERMAGIC=%s\n' \
    "$(modinfo -F vermagic brcmfmac 2>/dev/null || true)" \
    >> "$BUILD_EVIDENCE/metadata.txt"
printf 'WCC_SRCVERSION=%s\n' \
    "$(cat /sys/module/brcmfmac_wcc/srcversion 2>/dev/null || modinfo -F srcversion brcmfmac_wcc 2>/dev/null || true)" \
    >> "$BUILD_EVIDENCE/metadata.txt"
printf 'WCC_VERMAGIC=%s\n' \
    "$(modinfo -F vermagic brcmfmac_wcc 2>/dev/null || true)" \
    >> "$BUILD_EVIDENCE/metadata.txt"
if [ -s "$BUILD_EVIDENCE/generated-build-headers.tar.gz" ]; then
    printf 'GENERATED_HEADERS_SHA256=%s\n' \
        "$(sha256sum "$BUILD_EVIDENCE/generated-build-headers.tar.gz" | awk '{print $1}')" \
        >> "$BUILD_EVIDENCE/metadata.txt"
fi
printf 'Source tree: cachyos-7.4.0-5/ (repo-local, ignored by Git)\n' \
    >> "$BUILD_EVIDENCE/metadata.txt"

(
    cd "$DEST"
    find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 -r sha256sum > SHA256SUMS
)
tar -czf "$ARCHIVE" -C "$REPO/reports" "a1708-megadump-$STAMP"
chmod 600 "$ARCHIVE"

printf '\nCollection finished.\n'
printf 'Report directory: %s\n' "$DEST"
printf 'Uploadable archive: %s\n' "$ARCHIVE"
printf 'Archive size: '
du -h "$ARCHIVE" | awk '{print $1}'
printf 'Nothing was compiled, installed, loaded, unloaded, reconfigured or rebooted.\n'
