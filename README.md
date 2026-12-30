# BCM4350 Linux investigation

Upstream-oriented Linux brcmfmac fixes and reverse-engineering research for the Broadcom BCM4350 PCIe adapter in Apple MacBookPro14,1 (MacBook Pro 13-inch 2017).

## Current status

The branch dev/bcm4350-investigation carries two diagnostic Linux kernel patches for the existing in-tree brcmfmac driver. The goal is distro-independent upstream code, not a CachyOS-only fork or a separate replacement driver:
1. Correctly report HT/VHT PHY rates from Broadcom STA_INFO v7 ratespec fields, and log the negotiated HT IEs and station-info version.
2. Log the BCM4350 firmware/NVRAM/CLM/TXCAP assets selected by the PCIe driver.

Both patches compiled and linked successfully as an external brcmfmac module using the CachyOS 7.4.0-6 build tree, LLVM=1, LLVM_IAS=1 and KCFLAGS=-DDEBUG. MODPOST and BTF completed; vermagic is 7.4.0-6-cachyos. The module has not been installed or runtime-tested. A GitHub Actions matrix now checks patch application against supported upstream stable/mainline source snapshots. See UNIVERSAL_LINUX.md and PATCH-TESTING.md.

## Project notes

- RESEARCH.md — canonical research log: confirmed facts, hypotheses, completed tests, failures, open questions, and next plan.
- APPLE-FIRMWARE-ANALYSIS.md — analysis of the Apple Monterey AirPortBrcmNIC kext and BCM4350 offload firmware.
- PATCH-TESTING.md — source-copy, patch-check, and reproducible local build procedure.
- UNIVERSAL_LINUX.md — cross-distro integration model, kernel compatibility scope, and OpenBCM research boundary.
- .github/workflows/patch-compat.yml — patch-apply checks for multiple upstream Linux LTS/mainline versions.
- patches/ — unified diffs against the in-tree Linux brcmfmac driver; CachyOS is the first fully compiled test environment.

## Important firmware warning

The Apple image named 4350pci-bmac (version 7.77.0.0) is selected by Apple's offload/WoWLAN loader. It is not the main firmware equivalent to Linux brcmfmac4350c2-pcie.bin. A prior attempt to install the extracted image as the Linux main firmware crashed the driver. Do not retry this substitution.

The user-supplied Apple AirPortBrcmNIC kext is intentionally retained at the repository root as a static-analysis reference. It is not a Linux firmware image. The extracted Apple 7.77 offload payload is not interchangeable with brcmfmac4350c2-pcie.bin and must not be used as the Linux main firmware.
