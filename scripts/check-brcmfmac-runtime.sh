#!/usr/bin/env bash
# Read-only post-reboot check of the actual brcmfmac module and Wi-Fi link.
set -u
KVER="$(uname -r)"

echo "=== KERNEL ==="
printf '%s\n' "$KVER"

echo
echo "=== MODULE SELECTED FROM DISK ==="
modinfo -n brcmfmac 2>&1
modinfo -F vermagic brcmfmac 2>&1
modinfo -F srcversion brcmfmac 2>&1
modinfo -F depends brcmfmac 2>&1

echo
echo "=== MODULE ACTUALLY LOADED ==="
for f in srcversion version; do
    p="/sys/module/brcmfmac/$f"
    if [[ -r "$p" ]]; then printf '%s: ' "$f"; cat "$p"; fi
done
if [[ -r /sys/module/brcmfmac_wcc/srcversion ]]; then
    printf 'brcmfmac_wcc srcversion: '
    cat /sys/module/brcmfmac_wcc/srcversion
fi

echo
echo "=== WIFI LINK ==="
IFACE="$(iw dev 2>/dev/null | awk '$1 == "Interface" {print $2; exit}')"
if [[ -n "$IFACE" ]]; then
    iw dev "$IFACE" link
    echo
    iw dev "$IFACE" station dump
else
    echo "No wireless interface reported by iw."
fi

echo
echo "=== CURRENT-BOOT BROADCOM ERRORS ==="
journalctl -k -b --no-pager 2>/dev/null |
    grep -iE 'brcmfmac|brcmutil|firmware.*brcm|msgbuf.*timeout|unknown symbol' |
    tail -n 120 || true

echo
echo "Read-only check completed; no module or network settings were changed."
