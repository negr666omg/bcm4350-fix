# BCM4350 Linux investigation

Research and experimental driver work for the Broadcom BCM4350 PCIe adapter in Apple MacBookPro14,1 (MacBook Pro 13-inch 2017).

## Current status

The current test branch is dev/bcm4350-investigation. It contains two diagnostic Linux driver patches:
1. Correctly report HT/VHT PHY rates from Broadcom STA_INFO v7 ratespec fields, and log the negotiated HT IEs and station-info version.
2. Log the BCM4350 firmware/NVRAM/CLM/TXCAP assets selected by the PCIe driver.

Both patches have now compiled and linked successfully as an external brcmfmac module using the CachyOS 7.4.0-6 build tree, LLVM=1, LLVM_IAS=1 and KCFLAGS=-DDEBUG. MODPOST and BTF completed; the module reports vermagic 7.4.0-6-cachyos. It has not been installed or runtime-tested. See PATCH-TESTING.md for the reproducible build.

## Project notes

- RESEARCH.md — canonical research log: confirmed facts, hypotheses, completed tests, failures, open questions, and next plan.
- APPLE-FIRMWARE-ANALYSIS.md — analysis of the Apple Monterey AirPortBrcmNIC kext and BCM4350 offload firmware.
- PATCH-TESTING.md — safe source-copy, patch-check, and build procedure.
- patches/ — experimental unified diffs for CachyOS source tag cachyos-7.4.0-5.

## Important firmware warning

The Apple image named 4350pci-bmac (version 7.77.0.0) is selected by Apple's offload/WoWLAN loader. It is not the main firmware equivalent to Linux brcmfmac4350c2-pcie.bin. A prior attempt to install the extracted image as the Linux main firmware crashed the driver. Do not retry this substitution.

Proprietary Apple kext and firmware binaries are intentionally not stored in this repository. Only metadata, hashes, source analysis, and patches are kept here.
