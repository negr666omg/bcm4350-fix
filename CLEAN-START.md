# BCM4350 clean-start procedure

This guide assumes all previous local working directories and downloaded source trees have been deleted. It starts from a fresh clone of this repository and does not rely on old paths.

Target: Apple MacBookPro14,1 (2017), Broadcom BCM4350 PCIe `14e4:43a3`, subsystem `106b:0170`.

**Safety boundary:** these steps collect information and build a test module only. They do not install a driver, unload `brcmfmac`, disconnect Wi-Fi, or change firmware. Keep the currently working Wi-Fi driver and firmware intact.

## 1. Fresh project checkout

```bash
mkdir -p ~/src
git clone --single-branch --branch dev/bcm4350-investigation \
  https://github.com/negr666omg/bcm4350-fix.git \
  ~/src/bcm4350-fix

cd ~/src/bcm4350-fix
git status --short --branch
git log -1 --oneline
```

Check that the Apple kext reference is present and unchanged:

```bash
test -s AirPortBrcmNIC
sha256sum AirPortBrcmNIC
```

Expected SHA-256:
`98c3c8a4d7288bdde60c2c970d4150191b4d9ad6ef798341bb5203363e10f7cb`

Do not remove this file. It is the user's static-analysis reference, not Linux firmware.

Read these files first:
- `README.md`
- `RESEARCH.md`
- `EXTERNAL-RESEARCH-2026-12.md`
- `UNIVERSAL_LINUX.md`
- `PATCH-TESTING.md`
- `APPLE-KEXT-STATIC-ANALYSIS.md`

## 2. Read-only system inventory

For one-command collection, run the repository's read-only collector:

```bash
bash "$HOME/src/bcm4350-fix/scripts/collect-brcmfmac-diagnostics.sh"
```

It requests sudo only to read kernel logs and debugfs, redacts MAC addresses and SSID-bearing lines, and writes a private report under the user's home directory. It does not change module state, firmware, network state, or router settings. Send the resulting `bcm4350-diagnostics-*.txt` file for analysis.

The manual commands below are optional fallback/reference; the collector already gathers the same core data.

Run the following on the MacBook's Linux installation. This does not restart networking:

```bash
uname -a
cat /etc/os-release

lspci -nnk -d 14e4:43a3

iw dev
iw reg get

modinfo brcmfmac | grep -E '^(filename|version|srcversion|vermagic|firmware):'
modinfo -n brcmfmac

KDIR="/usr/lib/modules/$(uname -r)/build"
printf 'KDIR=%s\n' "$KDIR"
test -f "$KDIR/Makefile" && echo "kernel build tree: present"
test -f "$KDIR/Module.symvers" && echo "Module.symvers: present"
grep -E '^(CONFIG_BRCMFMAC|CONFIG_BRCMDBG|CONFIG_BRCM_TRACING|CONFIG_CC_IS_CLANG)=' \
  "$KDIR/.config" 2>/dev/null || true
```

Check firmware filenames, symlinks and hashes without changing them:

```bash
find /usr/lib/firmware/brcm -maxdepth 1 \
  \( -iname '*4350*' -o -iname '*4350c2*' \) \
  -printf '%y %f -> %l\n' 2>/dev/null | sort

if test -f /usr/lib/firmware/brcm/brcmfmac4350c2-pcie.bin.zst; then
  zstd -dc /usr/lib/firmware/brcm/brcmfmac4350c2-pcie.bin.zst | sha256sum
fi
```

Capture the current boot's driver/firmware messages:

```bash
journalctl -b -k --no-pager | \
  grep -iE 'brcmfmac|BCM4350|clm_blob|txcap_blob|firmware' | tail -n 160
```

Before sharing output, redact Wi-Fi MAC addresses, BSSIDs, SSIDs, serial numbers and other identifying details. Do not run `nmcli radio wifi off`, `modprobe -r brcmfmac`, or a forced disconnect/reconnect for this inventory.

## 3. Confirm the regulatory fallback fix

The BCM4350 ISO-3166 fallback correction is already present in Linux mainline `v7.4` and in CachyOS ref `cachyos-7.4.0-5`. It is absent from the source refs `v7.3.11` and `v6.18.71` checked on 2026-12-30. An AUTOSEL stable backport was posted on 2026-12-21; verify each actual package rather than assuming it was included.

From a kernel source tree, run:

```bash
grep -n -A12 'brmcf_use_iso3166_ccode_fallback' \
  drivers/net/wireless/broadcom/brcm80211/brcmfmac/cfg80211.c
```

The function should include:

```c
case BRCM_CC_4350_CHIP_ID:
```

This correction affects country-code propagation and certain 5 GHz DFS channels. It is not a direct fix for the current 2.4 GHz rate-display/throughput symptom. Do not set an arbitrary regulatory country.

## 4. Fetch a fresh CachyOS kernel source snapshot

Only do this if the running kernel is still the previously examined `7.4.0-6-cachyos` and the matching source ref is still `cachyos-7.4.0-5`. If the kernel release differs, stop and identify its exact source package/ref first.

```bash
git clone --filter=blob:none --single-branch --branch cachyos-7.4.0-5 \
  https://github.com/CachyOS/linux.git \
  ~/src/linux-cachyos

git -C ~/src/linux-cachyos rev-parse --short HEAD
```

The checked CachyOS source ref's `brcmfmac/cfg80211.c` matches the mainline `v7.4` file and already includes the BCM4350 ISO-3166 fallback case.

## 5. Apply only the clean STA_INFO v7 patch

Use a separate Git worktree so the clean source checkout remains untouched. Do not apply diagnostic patch 0001 and then apply this patch: both modify the same rate-reporting code.

```bash
git -C ~/src/linux-cachyos worktree add --detach \
  ~/src/linux-cachyos-bcm4350-test cachyos-7.4.0-5

TESTSRC="$HOME/src/linux-cachyos-bcm4350-test"
PATCH="$HOME/src/bcm4350-fix/patches/upstream/0001-brcmfmac-report-sta-info-v7-ratespec.patch"

git -C "$TESTSRC" status --short --branch
git -C "$TESTSRC" apply --check "$PATCH"
git -C "$TESTSRC" apply "$PATCH"
```

Build only the external `brcmfmac` module against the currently installed kernel's exact build tree:

```bash
KDIR="/usr/lib/modules/$(uname -r)/build"
MODDIR="$TESTSRC/drivers/net/wireless/broadcom/brcm80211/brcmfmac"

test -f "$KDIR/Makefile"
test -f "$KDIR/Module.symvers"
grep -E '^CONFIG_BRCM(FMAC|DBG)=|^CONFIG_BRCM_TRACING=' "$KDIR/.config"

make -C "$KDIR" M="$MODDIR" clean
make -C "$KDIR" M="$MODDIR" \
  LLVM=1 LLVM_IAS=1 KCFLAGS=-DDEBUG modules

modinfo "$MODDIR/brcmfmac.ko" | \
  grep -E '^(filename|version|srcversion|vermagic|signer):'
```

The previously tested CachyOS kernel was built with Clang, hence `LLVM=1 LLVM_IAS=1`. The direct `M="$MODDIR"` build enters the `brcmfmac` subdirectory without its parent Makefile; `KCFLAGS=-DDEBUG` reproduces the debug define normally supplied by the parent when `CONFIG_BRCMDBG=y`. If the kernel/compiler config has changed, do not force these flags blindly—inspect the build tree first.

Expected outcome is a successful compile/link and matching `vermagic`. A successful build is not a runtime test.

## 6. Stop before installation

Do not install or load the module in this step. Do not:
- replace the live `brcmfmac.ko`;
- unload/reload `brcmfmac`;
- force a NetworkManager disconnect/reconnect;
- replace `brcmfmac4350c2-pcie.bin`;
- install Apple 7.77 offload payload as Linux firmware;
- install third-party BCM4350 DKMS packages.

Once the clean patch builds, review its diff and module metadata first. A future runtime test should use a reboot with a known-good fallback kernel, a wired/independent recovery path and explicit rollback. Do not test by hot-replacing the live Wi-Fi module.

## 7. Fresh start after finishing

The test worktree can be removed without touching the clean source checkout:

```bash
git -C ~/src/linux-cachyos worktree remove ~/src/linux-cachyos-bcm4350-test
```

Do not remove `~/src/bcm4350-fix` or the root `AirPortBrcmNIC` reference unless intentionally archiving the project.
