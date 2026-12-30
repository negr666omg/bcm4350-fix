#!/usr/bin/env bash
# Read-only audit of NVRAM selected for Apple MacBookPro14,1 / BCM4350.
set -Eeuo pipefail

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
SYSFS_ROOT="\${SYSFS_ROOT:-/sys}"
BRCM_FW_DIR="\${BRCM_FW_DIR:-}"
FW_PREFIX="\${BRCM_FW_PREFIX:-brcmfmac4350c2-pcie}"

if [[ -z "$BRCM_FW_DIR" ]]; then
    if [[ -d /usr/lib/firmware/brcm ]]; then
        BRCM_FW_DIR=/usr/lib/firmware/brcm
    elif [[ -d /lib/firmware/brcm ]]; then
        BRCM_FW_DIR=/lib/firmware/brcm
    else
        die "Cannot find Broadcom firmware directory"
    fi
fi
[[ -d "$BRCM_FW_DIR" ]] || die "Firmware directory not found: $BRCM_FW_DIR"
DMI="$SYSFS_ROOT/class/dmi/id"
[[ -r "$DMI/product_name" && -r "$DMI/sys_vendor" ]] || die "DMI fields unavailable"
PRODUCT="$(cat "$DMI/product_name")"
SYS_VENDOR="$(cat "$DMI/sys_vendor")"
[[ "$PRODUCT" == "MacBookPro14,1" && "$SYS_VENDOR" == "Apple Inc." ]] ||
    die "Expected Apple MacBookPro14,1; found '$SYS_VENDOR $PRODUCT'"

declare -a pci_matches=()
for devpath in "$SYSFS_ROOT"/bus/pci/devices/*; do
    [[ -r "$devpath/vendor" && -r "$devpath/device" ]] || continue
    vendor="$(tr '[:upper:]' '[:lower:]' < "$devpath/vendor")"
    device="$(tr '[:upper:]' '[:lower:]' < "$devpath/device")"
    vendor="\${vendor#0x}"
    device="\${device#0x}"
    [[ "$vendor" == "14e4" && "$device" == "43a3" ]] && pci_matches+=("$(basename "$devpath")")
done
if (( \${#pci_matches[@]} != 1 )); then
    die "Expected exactly one PCI 14e4:43a3 device; found \${#pci_matches[@]}"
fi

printf '=== DEVICE ===\n'
printf 'Model: %s %s\n' "$SYS_VENDOR" "$PRODUCT"
printf 'PCI: 14e4:43a3 at %s\n' "\${pci_matches[0]}"
printf 'Firmware directory: %s\n' "$BRCM_FW_DIR"

model_file="$BRCM_FW_DIR/$FW_PREFIX.$SYS_VENDOR-$PRODUCT.txt"
generic_file="$BRCM_FW_DIR/$FW_PREFIX.txt"
selected=""
printf '\n=== REQUESTED NVRAM CANDIDATES ===\n'
for candidate in "$model_file" "$generic_file"; do
    printf '\n%s\n' "$candidate"
    [[ -L "$candidate" ]] && printf 'Symlink: %s\n' "$(readlink -- "$candidate")"
    if [[ -f "$candidate" ]]; then
        selected="$candidate"
        printf 'Present: yes\n'
        break
    else
        printf 'Present: no\n'
    fi
done

if [[ -z "$selected" ]]; then
    printf '\nNo matching .txt file is present; brcmfmac may continue without file NVRAM.\n'
    printf 'No files were changed.\n'
    exit 0
fi

resolved="$(realpath -e -- "$selected")" || die "Cannot resolve selected NVRAM: $selected"
printf '\n=== SELECTED FILE ===\n'
printf 'Requested path: %s\nResolved path: %s\n' "$selected" "$resolved"
sha256sum -- "$resolved"
printf 'Bytes: %s\n' "$(wc -c < "$resolved" | tr -d '[:space:]')"

read_nvram_key() {
    local wanted="$1"
    awk -F= -v wanted="$wanted" '
        /^[[:space:]]*#/ { next }
        index($0, "=") == 0 { next }
        {
            key=$1
            gsub(/[[:space:]]/, "", key)
            if (key == wanted) {
                value=substr($0, index($0, "=") + 1)
                sub(/^[[:space:]]+/, "", value)
                sub(/[[:space:]]+$/, "", value)
                sub(/[[:space:]]*#.*/, "", value)
                print value
                exit
            }
        }
    ' "$resolved"
}

printf '\n=== NVRAM IDENTITY / RATE-POWER FIELDS ===\n'
for key in vendid devid boardtype boardrev sromrev boardid ccode regrev mcsbw202gpo mcsbw402gpo; do
    value="$(read_nvram_key "$key")"
    printf '%-14s %s\n' "$key" "\${value:-<absent>}"
done

devid="$(read_nvram_key devid | tr '[:upper:]' '[:lower:]')"
devid="\${devid#0x}"
if [[ -z "$devid" ]]; then
    printf '\nWARNING: NVRAM has no devid field; identity cannot be checked from this key.\n'
elif [[ "$devid" != "43a3" ]]; then
    printf '\nWARNING: NVRAM devid=0x%s does not match PCI device 0x43a3.\n' "$devid"
    printf 'This is a provenance/calibration warning, not proof of the throughput cause.\n'
else
    printf '\nNVRAM devid matches PCI device 0x43a3.\n'
fi
printf '\nRead-only audit complete; no files or settings were changed.\n'
