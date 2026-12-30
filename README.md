# BCM4350 Linux investigation

Research and experimental driver work for the Broadcom BCM4350 PCIe adapter in Apple MacBookPro14,1 (MacBook Pro 13-inch 2017).

## Current status

The current test branch is dev/bcm4350-investigation. It contains two experimental Linux driver patches:
1. Correctly report HT/VHT PHY rates from Broadcom STA_INFO v7 ratespec fields, and log the negotiated HT IEs and station-info version.
2. Log the BCM4350 firmware/NVRAM/CLM/TXCAP assets selected by the PCIe driver.

These patches are diagnostic/backport work. They do not force channel width, transmit power, or rate control. The first Clang-based build compiled patch 0001's cfg80211.c object but exposed a logging-call compile error in patch 0002; that call is corrected in the branch, but the complete module build and runtime test are still pending. See PATCH-TESTING.md before applying them.

## Project notes

- RESEARCH.md — canonical research log: confirmed facts, hypotheses, completed tests, failures, open questions, and next plan.
- APPLE-FIRMWARE-ANALYSIS.md — analysis of the Apple Monterey AirPortBrcmNIC kext and BCM4350 offload firmware.
- PATCH-TESTING.md — safe source-copy, patch-check, and build procedure.
- patches/ — experimental unified diffs for CachyOS source tag cachyos-7.4.0-5.

## Important firmware warning

The Apple image named 4350pci-bmac (version 7.77.0.0) is selected by Apple's offload/WoWLAN loader. It is not the main firmware equivalent to Linux brcmfmac4350c2-pcie.bin. A prior attempt to install the extracted image as the Linux main firmware crashed the driver. Do not retry this substitution.

Proprietary Apple kext and firmware binaries are intentionally not stored in this repository. Only metadata, hashes, source analysis, and patches are kept here.
