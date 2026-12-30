# BCM4350 Linux investigation

Upstream-oriented Linux brcmfmac fixes and reverse-engineering research for the Broadcom BCM4350 PCIe adapter in Apple MacBookPro14,1 (MacBook Pro 13-inch 2017).

## Current status

The branch dev/bcm4350-investigation contains two diagnostic patches plus a separate clean upstream candidate for the existing in-tree brcmfmac driver. The goal is distro-independent kernel source changes, not a CachyOS-only fork or a separate replacement driver:
1. `patches/upstream/0001-brcmfmac-report-sta-info-v7-ratespec.patch` — functional HT/VHT rate reporting fix without debug logging.
2. `patches/0001-brcmfmac-rspec-and-assoc-diagnostics.patch` — experimental diagnostics for ratespec values and association HT IEs.
3. `patches/0002-brcmfmac-bcm4350-firmware-asset-log.patch` — BCM4350 firmware/NVRAM/CLM/TXCAP asset logging.

Both patches compiled and linked successfully as an external brcmfmac module using the CachyOS 7.4.0-6 build tree, LLVM=1, LLVM_IAS=1 and KCFLAGS=-DDEBUG. MODPOST and BTF completed; vermagic is 7.4.0-6-cachyos. The module has not been installed or runtime-tested. A GitHub Actions matrix now passes real `git apply --check` for the diagnostic patches and clean upstream patch on all seven tested CachyOS/mainline/stable/LTS source snapshots. A separate Actions job successfully analyses the retained Apple kext and uploads a report artifact. See UNIVERSAL_LINUX.md and PATCH-TESTING.md.

## Project notes

- RESEARCH.md — canonical research log: confirmed facts, hypotheses, completed tests, failures, open questions, and next plan.
- APPLE-FIRMWARE-ANALYSIS.md — analysis of the Apple Monterey AirPortBrcmNIC kext and BCM4350 offload firmware.
- APPLE-KEXT-STATIC-ANALYSIS.md — automated symbol/disassembly findings from the retained Apple kext.
- PATCH-TESTING.md — source-copy, patch-check, and reproducible local build procedure.
- EXTERNAL-RESEARCH-2026-12.md — expanded GitHub/upstream/OpenBSD/FreeBSD research and project applicability.
- CLEAN-START.md — clean checkout, read-only inventory, fresh source worktree and safe build-only test procedure.
- UNIVERSAL_LINUX.md — cross-distro integration model, kernel compatibility scope, and OpenBCM research boundary.
- .github/workflows/patch-compat.yml — patch-apply checks for multiple upstream Linux LTS/mainline versions.
- patches/upstream/ — clean, upstream-oriented functional patch candidates.
- patches/ — diagnostic patches used for the initial local build; they are not required for the clean functional candidate.

## Important firmware warning

The Apple image named 4350pci-bmac (version 7.77.0.0) is selected by Apple's offload/WoWLAN loader. It is not the main firmware equivalent to Linux brcmfmac4350c2-pcie.bin. A prior attempt to install the extracted image as the Linux main firmware crashed the driver. Do not retry this substitution.

The user-supplied Apple AirPortBrcmNIC kext is intentionally retained at the repository root as a static-analysis reference. It is not a Linux firmware image. The extracted Apple 7.77 offload payload is not interchangeable with brcmfmac4350c2-pcie.bin and must not be used as the Linux main firmware.
