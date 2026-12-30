#!/usr/bin/env bash
# Print the byte size of the module loader's struct module section.
set -Eeuo pipefail

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
[[ $# -eq 1 ]] || die "Usage: $0 /path/to/module.ko"
MODULE="$(realpath -e -- "$1")" || die "Module file not found: $1"
[[ -f "$MODULE" && -r "$MODULE" ]] || die "Not a readable regular file: $MODULE"
command -v readelf >/dev/null 2>&1 || die "readelf is required (binutils)."

RAW="$(LC_ALL=C readelf --wide --section-headers "$MODULE" |
    awk '$2 == ".gnu.linkonce.this_module" { count++; value=$6 }
         END { if (count == 1) print value; else exit 1 }')" ||
    die "Expected exactly one .gnu.linkonce.this_module section in $MODULE"
[[ "$RAW" =~ ^[[:xdigit:]]+$ ]] || die "Invalid ELF section size: $RAW"
printf '%d\n' "$((16#$RAW))"
