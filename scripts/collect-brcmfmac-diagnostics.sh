#!/usr/bin/env bash
# Read-only BCM4350 / brcmfmac diagnostic collector.
# Does not change firmware, module state, network state, or router settings.
set -u
umask 077

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$REPO/reports/bcm4350-diagnostics-$(date +%Y%m%d-%H%M%S).txt}"
mkdir -p "$(dirname "$OUT")" || exit 1

# Use sudo only for read-only hardware, journal and debugfs queries.
if [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1; then
    exec sudo env HOME="$HOME" bash "$0" "$OUT"
fi

redact() {
    sed -E \
        -e 's/([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}/<MAC>/g' \
        -e '/SSID/I s/.*/<SSID-bearing line redacted>/'
}

{
    section() { printf '\n===== %s =====\n' "$*"; }
    run() {
        printf '\n$'
        printf ' %q' "$@"
        printf '\n'
        "$@" 2>&1 || true
    }

    section "SYSTEM"
    run uname -r
    run uname -m
    run cat /etc/os-release
    for f in sys_vendor product_name board_name; do
        p="/sys/class/dmi/id/$f"
        [ -r "$p" ] && { printf '%s: ' "$f"; cat "$p"; }
    done

    section "PCI DEVICE AND LINK"
    run lspci -nnk -d 14e4:43a3
    BDF="$(lspci -D -d 14e4:43a3 2>/dev/null | awk 'NR==1 {print $1}')"
    if [ -n "$BDF" ]; then
        run lspci -vv -s "$BDF"
        for f in current_link_speed current_link_width max_link_speed max_link_width; do
            p="/sys/bus/pci/devices/$BDF/$f"
            [ -r "$p" ] && { printf '%s: ' "$f"; cat "$p"; }
        done
    fi

    section "KERNEL MODULES"
    run modinfo brcmfmac
    run modinfo brcmfmac_wcc
    for m in brcmfmac brcmfmac_wcc; do
        for f in version srcversion taint; do
            p="/sys/module/$m/$f"
            [ -r "$p" ] && { printf '%s/%s: ' "$m" "$f"; cat "$p"; }
        done
    done
    for p in /sys/module/brcmfmac/parameters/*; do
        [ -r "$p" ] || continue
        case "$(basename "$p")" in
            roamoff|fcmode|feature_disable|ignore_probe_fail)
                printf '%s: ' "$(basename "$p")"; cat "$p"
                ;;
        esac
    done

    section "FIRMWARE FILES"
    FW_DIR=/usr/lib/firmware/brcm
    if [ -d "$FW_DIR" ]; then
        find "$FW_DIR" -maxdepth 1 \( -type f -o -type l \) \
            -iname '*4350*' -printf '%f -> %l\n' | sort
        for f in "$FW_DIR"/*4350*; do
            [ -e "$f" ] || [ -L "$f" ] || continue
            printf '\nFILE: %s\n' "$f"
            ls -l "$f"
            target="$(readlink -f "$f" 2>/dev/null || true)"
            [ -n "$target" ] && printf 'TARGET: %s\n' "$target"
            if [ -f "$target" ]; then
                case "$target" in
                    *.zst)
                        if command -v zstd >/dev/null 2>&1; then
                            zstd -q -dc "$target" 2>&1 | sha256sum
                        else
                            sha256sum "$target"
                        fi
                        ;;
                    *) sha256sum "$target" ;;
                esac
            fi
        done
    fi

    section "WIRELESS DEVICE"
    run iw dev
    IFACE="$(iw dev 2>/dev/null | awk '$1 == "Interface" {print $2; exit}')"
    if [ -n "$IFACE" ]; then
        printf 'INTERFACE: %s\n' "$IFACE"
        run iw dev "$IFACE" info
        run iw dev "$IFACE" link
        run iw dev "$IFACE" station dump
        run iw dev "$IFACE" survey dump
        run iw dev "$IFACE" get power_save
        run ip -s link show dev "$IFACE"
        if command -v ethtool >/dev/null 2>&1; then
            run ethtool -i "$IFACE"
            run ethtool -S "$IFACE"
        fi
    fi
    run iw reg get
    run rfkill list

    section "PHY CAPABILITIES"
    run iw phy

    section "BRcmfmac DEBUGFS"
    if [ -d /sys/kernel/debug/ieee80211 ]; then
        while IFS= read -r f; do
            printf '\nDEBUGFS: %s\n' "$f"
            cat "$f" 2>&1 || true
        done < <(find /sys/kernel/debug/ieee80211 -type f -name msgbuf_stats 2>/dev/null)
    else
        echo "debugfs ieee80211 directory not mounted or unavailable"
    fi

    section "KERNEL LOG — WIFI / PCIe / DMA"
    journalctl -b -k --no-pager 2>/dev/null | \
        grep -iE 'brcmfmac|BCM4350|firmware.*brcm|DMAR|IOMMU|PCIe.*(AER|error|link)|aer.*error' | \
        tail -n 250 || true

    section "END"
    echo "Collected read-only diagnostics. No network or driver settings were changed."
} 2>&1 | redact | tee "$OUT"

if [ -n "${SUDO_USER:-}" ]; then
    primary_group="$(id -gn "$SUDO_USER" 2>/dev/null || printf '%s' "$SUDO_USER")"
    chown "$SUDO_USER:$primary_group" "$OUT" 2>/dev/null || true
fi
chmod 600 "$OUT" 2>/dev/null || true
