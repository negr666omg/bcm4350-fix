> **Clean workspace:** the old local source/build paths below may no longer exist. For a fresh checkout and updated from-zero build procedure, use [CLEAN-START.md](CLEAN-START.md). Treat the commands below as historical context unless their paths are recreated.

# Patch test procedure

## Preferred current procedure

The one-command, exact-kernel workflow supersedes the older manual commands below:

```bash
git -C "$HOME/src/bcm4350-fix" pull --ff-only &&
bash "$HOME/src/bcm4350-fix/scripts/build-local-brcmfmac.sh"
```

This builds only against the running `7.4.0-6-cachyos` kernel, requires its local `Module.symvers`, backs up previous test modules and rejects MODPOST unresolved symbols or a vermagic mismatch. It does not install or load modules.

To collect the runtime evidence needed to determine the actual throughput bottleneck:

```bash
bash "$HOME/src/bcm4350-fix/scripts/collect-brcmfmac-diagnostics.sh"
```

Both scripts are in CI syntax-checked. The TX retry patch's exact `patch -p7` application path is also exercised by the CachyOS build workflow.

Current branch: `dev/bcm4350-investigation`.

**Current verified status (2026-12-30):**
- GitHub Actions applies the maintained diagnostic stack to seven Linux/CachyOS source refs: all seven compatibility jobs passed in [run 52720351566](https://github.com/negr666omg/bcm4350-fix/actions/runs/52720351566).
- The CachyOS 7.4 CI build compiles and links `brcmfmac.ko` and `wcc/brcmfmac-wcc.ko` in [run 52720351603](https://github.com/negr666omg/bcm4350-fix/actions/runs/52720351603).
- CI is a compile/link smoke test only: `Module.symvers` is missing in the prepared CI tree, MODPOST emits 225+ unresolved-symbol warnings, and CI `vermagic` differs from the user's running kernel. **Never install the CI artifact.**
- For an exact local build, update this repo and run `bash ~/src/bcm4350-fix/scripts/build-local-brcmfmac.sh`. The script requires the running `7.4.0-6-cachyos` kernel's local `Module.symvers`, backs up previous build outputs and verifies MODPOST/vermagic. It never installs or loads modules.
- For a single read-only diagnostic capture, run `bash ~/src/bcm4350-fix/scripts/collect-brcmfmac-diagnostics.sh`. It redacts MAC and SSID-bearing lines and does not alter networking or driver state.
- Runtime test is still **not performed**. Do not install or load the module until local exact-kernel build metadata is reviewed and a reversible test plan is prepared.

The patches target the in-tree Linux brcmfmac driver; they are not universal prebuilt modules. The ratespec and retry-counter patches improve host-side reporting/diagnostics; they do not themselves change firmware rate control or guarantee higher throughput.

## 1. Get the branch

    git clone --single-branch --branch dev/bcm4350-investigation \
      https://github.com/negr666omg/bcm4350-fix.git ~/bcm4350-fix

## 2. Make a disposable copy of the exact CachyOS source

The target source is the one already examined: CachyOS/linux ref cachyos-7.4.0-5, corresponding to the user's 7.4.0-6-cachyos package.

    cp -a ~/Downloads/cachyos-7.4.0-5 \
      ~/Downloads/cachyos-7.4.0-5-bcm4350-test

    cd ~/Downloads/cachyos-7.4.0-5-bcm4350-test

## 3. Check and apply both patches

Run the check first. It must complete without errors:

    git apply --check ~/bcm4350-fix/patches/0001-brcmfmac-rspec-and-assoc-diagnostics.patch
    git apply --check ~/bcm4350-fix/patches/0002-brcmfmac-bcm4350-firmware-asset-log.patch

Only after both checks succeed:

    git apply ~/bcm4350-fix/patches/0001-brcmfmac-rspec-and-assoc-diagnostics.patch
    git apply ~/bcm4350-fix/patches/0002-brcmfmac-bcm4350-firmware-asset-log.patch

If either check fails, stop and send the full error output. Do not use --reject, --3way, or manually force hunks; the source revision must match exactly.

## 4. Build only the brcmfmac module

Use the headers/build tree for the currently running kernel. This CachyOS kernel was built with Clang; use LLVM=1 LLVM_IAS=1 so Kbuild selects the matching LLVM toolchain. Because this test invokes the brcmfmac subdirectory directly with M=..., it bypasses the parent brcm80211/Makefile, which normally adds -DDEBUG when CONFIG_BRCMDBG=y. Pass KCFLAGS=-DDEBUG explicitly for this standalone subdirectory build; otherwise debug.c is compiled while debug.h supplies conflicting inline stubs. This KCFLAGS workaround is not part of the driver patch and is not needed for a normal in-tree kernel build:

    KDIR="/usr/lib/modules/$(uname -r)/build"
    MODDIR="$HOME/Downloads/cachyos-7.4.0-5-bcm4350-test/drivers/net/wireless/broadcom/brcm80211/brcmfmac"

    test -f "$KDIR/Makefile"
    test -f "$KDIR/Module.symvers"
    grep -E '^CONFIG_BRCM(FMAC|DBG)=|^CONFIG_BRCM_TRACING=' "$KDIR/.config"
    make -C "$KDIR" M="$MODDIR" clean
    make -C "$KDIR" M="$MODDIR" LLVM=1 LLVM_IAS=1 KCFLAGS=-DDEBUG modules

Then check the artifact. The successful user-side build produced srcversion 45A29DEC3CEC7FFD0EF1854 and vermagic 7.4.0-6-cachyos SMP preempt mod_unload; the signer field was absent from the reported modinfo output:

    modinfo "$MODDIR/brcmfmac.ko" | grep -E 'filename|version|vermagic|signer'

If the module path or target differs, stop and report the exact output rather than guessing another module path. The current kernel must be 7.4.0-6-cachyos for this test procedure.

## 5. What the patches do

Patch 0001:
- Reads STA_INFO version 7 tx_rspec/rx_rspec only after checking the returned version and structure length.
- Maps Broadcom HT/VHT MCS, bandwidth, NSS (VHT), and SGI to Linux rate_info.
- Retains the old legacy fallback for older versions and unsupported encodings.
- Logs association request/response HT Capabilities and HT Operation elements.
- Logs the station-info version/length once, plus raw tx_rspec/rx_rspec when firmware returns a complete v7 structure.

Patch 0002:
- Logs the main firmware, NVRAM, CLM, and TXCAP base names and sizes, reset vector, TCM base/size, board type, antenna SKU, and OTP-valid state for BCM4350.
- Does not change firmware selection or firmware download.

Patch 0003:
- Exposes firmware's host-generated and firmware-generated TX retry counters through `station_info.tx_retries`, after checking STA_INFO version and returned structure length.
- This is diagnostic only; it does not change retry policy or packet transmission.

Neither patch forces HT40, modifies transmit power, changes regulatory limits, or alters the firmware image. The first test objective is to learn whether the reported 6/18 Mbit/s rates were incorrectly labelled as legacy and to capture actual association HT parameters.

## 6. Do not install yet

No live module replacement is part of this test. Do not unload brcmfmac or disconnect/reconnect NetworkManager to test these patches. Once the apply check and build succeed, review the compiler output and resulting module metadata before planning a reversible reboot-based test.

## 7. Output to send back

Send:
- output of both git apply --check commands;
- complete module build output if it fails, or the final build summary if it succeeds;
- output of the modinfo command.

The AirPortBrcmNIC kext at the repository root is intentionally retained as a user-supplied static-analysis reference. Do not replace it or mistake it for a Linux firmware blob. Do not add extracted Apple firmware payloads as Linux firmware candidates.

## Optional: verify installed firmware payload

The external linux-firmware 20261124 inventory records the raw BCM4350C2 image as 623304 bytes with SHA-256:

`423c2373faf403ce39c822312f8f4810e63f5b67ea62bfd60552af119591b115`

Check the installed compressed firmware after decompression:

    zstd -dc /usr/lib/firmware/brcm/brcmfmac4350c2-pcie.bin.zst | sha256sum

This checksum has not yet been compared with the user's local file. If it differs, do not replace the image automatically; provide the result first.


## 8. Upstream source compatibility matrix

The GitHub Actions workflow `.github/workflows/patch-compat.yml` checks the maintained diagnostic stack (patches 0001, 0003 and firmware-asset patch 0002) against these source refs:

| Kernel source | Ref | Purpose |
|---|---|---|
| CachyOS/linux | `cachyos-7.4.0-5` | Source corresponding to the local 7.4.0-6-cachyos module build |
| torvalds/linux | `v7.4` | Mainline |
| gregkh/linux | `v7.3.11` | Stable/LTS |
| gregkh/linux | `v6.18.71` | LTS |
| gregkh/linux | `v6.12.123` | LTS |
| gregkh/linux | `v6.6.166` | LTS |
| gregkh/linux | `v6.1.196` | LTS |

The patch contexts have been checked against the source files for all listed refs. The Actions result is the authoritative `git apply --check` result. This matrix does not yet compile the module against all seven kernels; compilation is confirmed only for the user's 7.4.0-6-cachyos build tree.

## 9. Apple kext reference

`AirPortBrcmNIC` at the repository root is intentionally retained at the user's request for static analysis. It is an Apple host-driver binary, not a brcmfmac firmware image. The Apple 7.77 dlarray is an offload-core image and is not a drop-in Linux main firmware.


## 10. Clean upstream functional patch

`patches/upstream/0001-brcmfmac-report-sta-info-v7-ratespec.patch` is a separate, smaller functional candidate. It contains only the STA_INFO v7 HT/VHT rate decoder and legacy fallback; it intentionally omits the association logging and firmware asset logging. It accepts VHT MCS 0–11 because cfg80211 supports indices through 11, while HT MCS 32 falls back to legacy because cfg80211's HT bitrate calculator rejects MCS >=32.

Do **not** apply this patch on top of diagnostic patch 0001: both change the same `cfg80211.c` logic. To test it, use a fresh disposable source copy and apply only this upstream patch:

    UPSTREAM_PATCH="$HOME/bcm4350-fix/patches/upstream/0001-brcmfmac-report-sta-info-v7-ratespec.patch"
    git apply --check "$UPSTREAM_PATCH"
    git apply "$UPSTREAM_PATCH"

Then build using the same KDIR/LLVM settings described above. This clean patch has not yet been compiled; the earlier successful `.ko` build used diagnostic patches 0001 and 0002.

The clean upstream candidate is not part of the maintained compatibility workflow. Its last matrix attempt failed at the `cfg80211.c` context on the tested 7.3/7.4 trees, even though the maintained diagnostic stack passed. Treat it as a separate, unvalidated candidate until it is rebased and retested per kernel version. The current supported branch path is the diagnostic stack described above.


## 11. Apple kext static-analysis report

The GitHub Actions workflow `apple-kext-analysis.yml` completed successfully against the retained root `AirPortBrcmNIC` file. It produced the `apple-bcm4350-kext-analysis` artifact and the source-level summary is committed in `APPLE-KEXT-STATIC-ANALYSIS.md`. This is static analysis only; no Apple kext code is executed.
