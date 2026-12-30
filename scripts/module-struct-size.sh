#!/usr/bin/env bash
# Print the byte size of the module loader's struct module section.
set -Eeuo pipefail

die() { printf '%s\n' "ERROR: $*" >&2; exit 1; }
[[ $# -eq 1 ]] || die "Usage: $0 /path/to/module.ko"
MODULE="$(realpath -e -- "$1")" || die "Module file not found: $1"
[[ -f "$MODULE" && -r "$MODULE" ]] || die "Not a readable regular file: $MODULE"
command -v readelf >/dev/null 2>&1 || die "readelf is required (binutils)."

# Do not assume a fixed awk field number. GNU readelf may print a section
# number as either "[ 4]" (two whitespace fields) or "[64]" (one field).
# Locate the section name token and read Size, four fields after it:
# Name, Type, Address, Offset, Size.
RAW="$(LC_ALL=C readelf --wide --section-headers "$MODULE" |
    awk '
        {
            for (i = 1; i <= NF; i++) {
                if ($i == ".gnu.linkonce.this_module") {
                    count++
                    value = $(i + 4)
                }
            }
        }
        END {
            if (count == 1)
                print value
            else
                exit 1
        }
    ')" || die "Expected exactly one .gnu.linkonce.this_module section in $MODULE"
[[ "$RAW" =~ ^[[:xdigit:]]+$ ]] || die "Invalid ELF section size: $RAW"
printf '%d\n' "$((16#$RAW))"
