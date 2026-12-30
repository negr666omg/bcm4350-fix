# Universal Linux integration

## Scope

This project does **not** create a second, distro-specific Wi-Fi driver. Linux already has the correct in-kernel driver for the Broadcom BCM4350 PCIe device: `brcmfmac`. The PCIe driver already maps BCM4350 revisions to the corresponding Linux firmware family and requests board NVRAM through the standard firmware loader.

The deliverable is a small, reviewable patch series for the upstream Linux kernel source tree. CachyOS is one tested build environment, not the target architecture. The patch code must not depend on CachyOS-only symbols, paths, package names, Kconfig options, or runtime services.

The target device in this investigation is Apple MacBookPro14,1 / PCI `14e4:43a3`. Patch 0001 is guarded by STA_INFO version and length, and deliberately leaves legacy fallback behaviour for old firmware and unsupported ratespec encodings. Patch 0002 is diagnostic-only and restricted to BCM4350.

## Why an in-tree patch series, not one universal .ko

A Linux kernel module is tied to the exact kernel build ABI, configuration, symbol versions, compiler/toolchain choices, and sometimes signing policy. A single prebuilt `brcmfmac.ko` is therefore not a universal binary for Fedora, Debian, Arch, CachyOS, Ubuntu, and arbitrary kernel releases.

The portable distribution model is:
1. Keep changes as source patches against the in-tree `drivers/net/wireless/broadcom/brcm80211/brcmfmac/`.
2. Apply them to the kernel source revision used by a distribution.
3. Build the kernel or module using that kernel's own Kbuild configuration and generated symbol metadata.
4. Prefer upstreaming generally useful changes so distributions can include them without carrying a private fork.

A DKMS package can be considered later for supported kernel ranges, but it would still need version-specific compatibility handling and one build per installed kernel ABI. It is not a substitute for upstreaming.

## Patch responsibilities

### Clean upstream candidate — STA_INFO v7 ratespec

`patches/upstream/0001-brcmfmac-report-sta-info-v7-ratespec.patch` is the preferred functional patch to review for upstreaming. It only decodes HT/VHT ratespecs and keeps the original legacy fallback. It does not emit extra logs or depend on the target distribution.

This clean patch has had its source contexts checked against the seven kernel refs in the compatibility matrix. The GitHub Actions `git apply --check` run for it is pending; it has not yet been compiled. Do not treat the diagnostic build result as a compile result for this clean patch.

### Diagnostic patch 0001 — STA_INFO v7 ratespec and association diagnostics

- Reads `tx_rspec` / `rx_rspec` only when `sta_info.ver >= 7` and the returned `sta_info.len` reaches the exact field being read.
- Decodes Broadcom HT MCS 0–31 and VHT MCS 0–11, bandwidth, NSS (VHT), and SGI. Linux cfg80211's VHT bitrate table supports MCS 10 and 11 even though they are not in the original VHT specification.
- Falls back to existing legacy rate fields for older structures, short replies, or unknown encodings.
- Logs only HT Capabilities and HT Operation elements from association request/response IEs; it does not dump SSIDs or security IEs.
- Does not change association, rate control, firmware selection, transmit power, or regulatory settings.

This is a generic brcmfmac correctness improvement, not a BCM4350-only parser. HT MCS 32 (the special 40 MHz duplicate mode) deliberately retains the legacy fallback because cfg80211's HT bitrate calculator only accepts MCS values below 32. Unsupported newer encodings (for example HE/EHT) also retain the legacy fallback until separately implemented and tested.

### Diagnostic patch 0002 — BCM4350 firmware-asset diagnostics

- Runs only for the BCM4350 chip ID.
- Reports firmware/NVRAM/CLM/TXCAP names and sizes, reset vector, TCM range, board/antenna identifiers, and OTP validity.
- Does not alter firmware selection or firmware download.
- Is intended to establish exactly which assets the existing driver loaded before considering firmware/NVRAM changes.

## Compatibility and validation

The branch carries a GitHub Actions patch-apply matrix for the clean upstream candidate and the two diagnostic patches:
- Linux 6.1.196
- Linux 6.6.166
- Linux 6.12.123
- Linux 6.18.71
- Linux 7.3.11
- Linux 7.4
- the CachyOS source ref `cachyos-7.4.0-5` used for the user's installed 7.4.0-6-cachyos headers.

The GitHub Actions workflow has now completed successfully: both diagnostic patches and the clean upstream ratespec patch passed actual `git apply --check` on all seven source snapshots. This is a patch-compatibility check, not a compilation or runtime test for every matrix entry.

Confirmed build so far:
- Both patches applied to a clean copy of CachyOS source `cachyos-7.4.0-5`.
- The user built all brcmfmac objects and linked `brcmfmac.ko` with the installed `7.4.0-6-cachyos` build tree.
- MODPOST and BTF completed.
- The resulting module reported vermagic `7.4.0-6-cachyos SMP preempt mod_unload`.
- No live module replacement or runtime test has been performed.

The standalone command used `M=$MODDIR` to enter the brcmfmac directory directly. That bypasses the parent `brcm80211/Makefile`, which normally adds `-DDEBUG` when `CONFIG_BRCMDBG=y`. Therefore the standalone test needed `KCFLAGS=-DDEBUG`. A normal in-tree kernel build does not need this manual workaround.

## Apple kext and OpenBCM research boundary

The retained `AirPortBrcmNIC` has now been analysed by a successful GitHub Actions job. See [APPLE-KEXT-STATIC-ANALYSIS.md](APPLE-KEXT-STATIC-ANALYSIS.md) for the symbol map and conclusions. The report confirms separate Apple PHY/channel dispatch, AC-PHY/HT-PHY/N-PHY channel implementations, Apple ratespec conversion and host rate-selection routines, as well as a separate Apple offload message transport. This reinforces the FullMAC boundary: do not port Apple PHY register programming or rate-selection internals directly into Linux brcmfmac.

The user-supplied `AirPortBrcmNIC` is retained in this repository as a static-analysis reference. It is not a Linux firmware image.

The independent [OpenBCM](https://github.com/serejaishkin/OpenBCM) project has useful BCM4350 research notes:
- `REVERSE_ENGINEERING.md` and `RE_FINDINGS.md` document the distinction between Apple offload/olmsg and Linux FullMAC/BCDC or PCIe msgbuf paths.
- Its `D11Phy.cpp` explicitly marks the PHY register values as placeholders. Do not copy those constants into a driver.
- Its notes say `brcmfmac` is FullMAC: Linux sends firmware commands; it does not directly implement BCM4350 AC-PHY channel programming through D11 register writes.
- Linux WLC ioctl/iovar numbers are useful references, but their use through Apple's olmsg transport is unverified. A minimal read-only `ver` iovar test would be needed before assuming the command namespace is shared.

Use OpenBCM as a secondary research source, not as the Linux driver implementation. Do not port placeholder register values or assume Apple and Linux firmware protocols are interchangeable.

## Next stages

1. Keep the successful seven-source `git apply --check` matrix green as patch files evolve.
2. Build the clean upstream patch by itself against the user's kernel build tree; the earlier successful build compiled the diagnostic patch set, not this clean patch.
3. Review the clean functional patch for kernel coding style and prepare a conventional upstream submission with a precise commit message and a `Signed-off-by` from the actual author.
4. Use existing `brcmfmac` tracepoints and non-disruptive reads to collect live firmware/association evidence.
4. Compare the Apple kext's BCM4350 paths with equivalent Linux code only where data structures and transport semantics are understood.
5. Keep experimental firmware changes separate from the diagnostic patch series and never replace working stock firmware without offline format validation.
