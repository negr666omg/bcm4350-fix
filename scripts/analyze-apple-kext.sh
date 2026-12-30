#!/usr/bin/env bash
set -euo pipefail

KEXT="${1:-AirPortBrcmNIC}"
OUT="${2:-kext-analysis.txt}"

if [[ ! -s "$KEXT" ]]; then
  echo "Missing or empty kext: $KEXT" >&2
  exit 2
fi

: > "$OUT"
exec > >(tee -a "$OUT") 2>&1

echo '=== FILE METADATA ==='
file "$KEXT"
shasum -a 256 "$KEXT"
echo

echo '=== MACH-O LOAD COMMANDS / SECTIONS ==='
llvm-objdump --macho --private-headers "$KEXT" |
  grep -E 'Mach header|cputype|cpusubtype|filetype|ncmds|cmd LC_SEGMENT|segname |sectname |vmsize |filesize |nsects ' || true
echo

echo '=== RELEVANT SYMBOLS ==='
llvm-objdump --macho --syms "$KEXT" > /tmp/AirPortBrcmNIC.symbols
grep -Ei '(_wlc_ol_|_wlc_bmac_.*(channel|chanspec|phy)|_wlc_phy_.*(channel|chanspec|init|reg|radio)|_wlc_ratesel|_wlc_rate|_dlarray_4350pci|_dlimag(e|en).*4350)' /tmp/AirPortBrcmNIC.symbols || true
echo

echo '=== FIRMWARE / RADIO STRINGS ==='
strings -a -t x "$KEXT" |
  grep -Ei '4350pci|chanspec|ratespec|rspec|wlc_scan|wlc_escan|wlc_assoc|wlc_phy|wlc_bmac|txcapload|clmload|phyregaddr|phyregdata|radioregaddr|radioregdata' |
  head -n 250 || true
echo

for sym in _wlc_ol_up _wlc_ol_dpc _wlc_phy_init _wlc_phy_chanspec_set _wlc_phy_chanspec_set_acphy _wlc_phy_chanspec_set_htphy _wlc_phy_chanspec_set_nphy _wlc_phy_chanspec_shm_set _wlc_ratespec2wlrspec _wlc_ratesel_init _wlc_ratesel_pick_rate _wlc_ratesel_gettxrate _wlc_ratesel_upd_txs_ampdu; do
  if grep -Eq "[[:space:]]${sym}$" /tmp/AirPortBrcmNIC.symbols; then
    echo "=== DISASSEMBLY: $sym ==="
    llvm-objdump --macho --disassemble --dis-symname "$sym" "$KEXT" > /tmp/AirPortBrcmNIC.disassembly 2>&1 || true
    sed -n '1,180p' /tmp/AirPortBrcmNIC.disassembly
    echo
  fi
done

echo '=== END ==='
