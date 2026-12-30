# BCM4350 external research (reviewed 2026-12-30)

## Scope and conclusion

Target hardware: Apple MacBookPro14,1 (2017), Broadcom BCM4350 PCIe, PCI ID `14e4:43a3`, Apple subsystem `106b:0170`, chip revision 05.

A search across GitHub repositories, Linux upstream/stable sources, OpenBSD, FreeBSD, Apple/macOS projects and user reports found **no independent, production-ready Linux replacement driver** for this adapter. Linux `brcmfmac` remains the native Linux driver and already has long-standing PCIe support for BCM4350. However, the search uncovered several useful projects and one upstream correction that should be tracked.

The most important new result is the OpenBSD `bwfm` driver: it is a separate, actively maintained FullMAC implementation with explicit BCM4350 PCI support. It is not a Linux driver, but it is a valuable independent reference for chip identification, firmware selection, PCIe msgbuf and station-info structures.

## 1. OpenBSD: an independent BCM4350 FullMAC driver

Sources:
- OpenBSD manual: https://man.openbsd.org/bwfm
- PCIe attachment: https://github.com/openbsd/src/blob/master/sys/dev/pci/if_bwfm_pci.c
- Shared FullMAC implementation: https://github.com/openbsd/src/blob/master/sys/dev/ic/bwfm.c
- Firmware / protocol structures: https://github.com/openbsd/src/blob/master/sys/dev/ic/bwfmreg.h
- Chip definitions: https://github.com/openbsd/src/blob/master/sys/dev/ic/bwfmvar.h

Verified in the current OpenBSD source:
- `if_bwfm_pci.c` contains `PCI_PRODUCT_BROADCOM_BCM4350` in its PCI match table.
- The common chip dispatcher identifies `BRCM_CC_4350_CHIP_ID`; revisions up to 7 select firmware base name `4350c2`, later revisions select `4350`.
- OpenBSD's `bwfm(4)` manual lists BCM4350 as 2.4/5 GHz, 802.11ac, 2x2 MIMO, PCI.
- `bwfmreg.h` defines the v7 station-info layout, including `tx_rspec` and `rx_rspec`.
- `bwfm.c` retrieves `sta_info` and reports a transmit rate based on the legacy `tx_rate` field. It does not currently use the v7 `tx_rspec` / `rx_rspec` fields for that display path.

Why this matters:
- This is independent confirmation of the BCM4350 PCIe chip/revision-to-firmware mapping and the station-info v7 layout.
- Its PCIe msgbuf and FullMAC implementation can be compared with Linux to find protocol assumptions or missing diagnostics.
- The fact that it also uses the legacy `tx_rate` for its rate display is a warning: a displayed legacy rate does not prove that the radio negotiated legacy-only operation.

Limits:
- OpenBSD code is not a loadable Linux driver and its bus, DMA, net80211 and kernel APIs are different.
- Do not copy its implementation into Linux mechanically. Compare wire structures and semantics against Linux `brcmfmac` first.
- This is a reference implementation, not evidence that a specific change will improve this machine's throughput.

## 2. Linux upstream: BCM4350 country-code fallback fix

Relevant upstream commit:
https://github.com/torvalds/linux/commit/c56821fb3eeec2a8fbf30086b85fdb836cf4e781

Original report and test:
https://lore-kernel.gnuweeb.org/linux-wireless/CAKuTqBQoU9sSN7AzOQ5kBbBjt0CD%3DN0KBK8GwocBn1dOEVdVNA%40mail.gmail.com/

Stable backport submission:
https://lkml.iu.edu/2612.2/14672.html

The change adds `BRCM_CC_4350_CHIP_ID` to `brmcf_use_iso3166_ccode_fallback()`. For BCM4350 PCIe systems without a platform country-code map, this allows the driver to pass an ISO-3166 country code with revision 0 to firmware.

The original author tested it on the **same MacBookPro14,1 / PCI 14e4:43a3** with Fedora 44, kernel 7.1.12 and an AP on 5 GHz DFS channel 116. Before the change the AP was absent from scans; after the change the AP appeared and the machine connected.

Source verification performed for this repository on 2026-12-30:
- Linux mainline tag `v7.4`: contains `case BRCM_CC_4350_CHIP_ID:`.
- CachyOS ref `cachyos-7.4.0-5`: contains the same case; its `cfg80211.c` blob matches the mainline v7.4 file.
- Stable tag `v7.3.11`: does **not** contain the case.
- Stable tag `v6.18.71`: does **not** contain the case.
- An AUTOSEL backport for stable 7.3–6.6 was posted on 2026-12-21. The posting itself is not proof that every corresponding stable package has received it.

Implications:
- A kernel based on Linux 7.4 or the checked CachyOS source already has this correction; do not install the older DKMS patch on top.
- Older stable kernels need to be checked individually.
- This fixes regulatory country-code propagation and can restore visibility of affected 5 GHz DFS channels. It does **not** directly fix 2.4 GHz PHY rate selection, RSSI, MCS reporting or general throughput.
- Use only the correct legal country code. Do not copy arbitrary country/region values from unrelated machines.

Read-only source check:
```bash
grep -n -A12 'brmcf_use_iso3166_ccode_fallback' \
  drivers/net/wireless/broadcom/brcm80211/brcmfmac/cfg80211.c
```
Look for `case BRCM_CC_4350_CHIP_ID:`.

## 3. Exact-model Linux package: MacBookPro14 DFS channels

Project: https://github.com/vfontanela/macbookpro14-linux-support
Wi-Fi package: https://github.com/vfontanela/macbookpro14-linux-support/tree/main/wifi-bcm4350

This project packages a DKMS copy of the existing `brcmfmac` driver with the one-line BCM4350 ISO-3166 fallback correction. It targets MacBookPro14,1 and DFS channels 100–144; its source was resynchronised to Linux 7.3.3 for its 2.0-2 release.

It is **not a separate driver**. Its original patch is now upstream. Do not install that DKMS package when the running kernel already contains the upstream case.

## 4. Open-source FreeBSD implementation

Project: https://github.com/narqo/freebsd-brcmfmac

This is a native FreeBSD KLD driver with a BCM4350 PCIe path and a separate BCM43455 SDIO path. Its documentation describes EROM enumeration, PCIe BAR windows, ARM CR4 RAM, firmware loading, PCIe msgbuf rings and the firmware station-info interface.

The README explicitly labels the project experimental and says it was largely written by AI agents with limited supervision. The recorded BCM4350 test machine is a 2016 MacBook Pro with subsystem `106b:0159`, not this project's `106b:0170`. The progress log reports basic association and traffic, while stability testing is still listed as TODO.

Use it only as a **secondary reverse-engineering reference**. Verify every register, offset, firmware mapping and protocol detail against Linux source and actual hardware. Do not transplant its FreeBSD code or assume its results apply to MacBookPro14,1.

## 5. Specialized Linux firmware/driver research: AirDrop / AWDL

Project: https://github.com/EazyLee30/bcm4350-airdrop-linux
Architecture notes: https://github.com/EazyLee30/bcm4350-airdrop-linux/blob/main/docs/ARCHITECTURE.md

This is a recent BCM4350C2 project that modifies the 7.35.180.133 firmware image and adds a matching DKMS patch to expose monitor-mode/Radiotap and AWDL support. It reports hardware testing on MacBook9,1 (2016 12-inch MacBook, subsystem `106b:0158`), not this MacBookPro14,1.

Useful as a specialist source for PCIe SplitRX and firmware/host DMA interaction. It is **not** a normal Wi-Fi performance fix or replacement driver. It pins a specific firmware hash and kernel patch layout; its firmware hooks and offsets must not be copied into this project. Keep the known-good Linux firmware untouched.

## 6. Other potentially relevant projects

### MacBook 12-inch BCM4350 NVRAM
https://github.com/WiltonH/macbook12-wifi-driver

This project uses a small NVRAM override with `ccode=US` and `regrev=53` for MacBook 12-inch systems. It is not calibrated or validated for MacBookPro14,1. Do not copy its country code or NVRAM override to this machine.

### MacBookPro14,1 NVRAM repository
https://github.com/vrilutza/MacBookPro14.1

This repository publishes a MacBookPro14,1-specific macOS NVRAM file and says it is calibrated for board ID `0x170`. It is a useful provenance/reference lead for the model-specific NVRAM already examined in this investigation. Its claims about better range/stability are third-party claims, not a controlled result on this exact Wi-Fi card. Preserve the current file/hash as evidence; do not replace it without an A/B test and a recoverable backup.

### Ubuntu PCIe DMA/IOMMU regression investigation
https://github.com/alexander-zerba/zerbai-bcm4350-linux

This repo targets the exact MacBookPro14,1 PCI/subsystem IDs, but investigates a different failure: Ubuntu kernel 7.0.0-48 RX DMA / DMAR faults. It backports an upstream RX DMA direction change. Its own validation report says the first patched boot failed during the WCC vendor-module request and Wi-Fi did not initialise; the follow-up remained experimental. This is not a fix for a machine with working Wi-Fi and no corresponding DMAR faults. Do not run its Ubuntu-specific installer on CachyOS.

### Suspend / D3cold report
https://github.com/fourdollars/MacBook8-1

Contains a report about BCM4350 PCIe D3cold suspend/resume behaviour on MacBook8,1. It is a different Mac model and a suspend-specific investigation, not relevant to the current link-rate symptom unless matching resume failures are observed.

### macOS WPA-supplicant workaround
https://github.com/omacom/omarchy/blob/quattro/install/hardware/apple/fix-brcmfmac-supplicant.sh

This applies a firmware-supplicant/authentication feature mask for specific Apple connection-handshake issues. It does not change PHY rate control or channel width. The `feature_disable=0x82000` experiment was already tried in this investigation without rate improvement; do not repeat it as a bitrate fix.

### Community report with the same model
https://www.reddit.com/r/linux_on_mac/comments/1nd9zay/broadcom_bcm4350_on_macbookpro141_missing/

An Arch user on MacBookPro14,1 reported the same firmware version (7.35.180.133), absent board-specific/CLM/TXCAP files and limited link throughput. The thread did not establish a working solution. Treat it as a symptom comparison only, not proof that missing blobs cause the current issue.

## 7. Current technical map: keep separate problems separate

| Area | Evidence / known status | Relevance to this investigation |
|---|---|---|
| Device support | Linux `brcmfmac` has BCM4350 PCIe support; OpenBSD `bwfm` independently supports BCM4350 PCI | No reason to replace the Linux driver from scratch |
| Firmware selection | Linux selects `brcmfmac4350c2-pcie` for the tested chip revision; OpenBSD uses `4350c2` for chip revisions up to 7 | Mapping looks consistent |
| Regulatory domain | Upstream BCM4350 ISO-3166 fallback fix is in Linux 7.4 and the checked CachyOS source | Relevant to country code / DFS channels, not a direct PHY-rate fix |
| Current/recent rate display | Linux host historically reports legacy STA_INFO rate; v7 includes `tx_rspec` / `rx_rspec` | Clean upstream ratespec patch remains a valid reporting fix candidate |
| PHY/rate control | BCM4350 is FullMAC; firmware owns radio/rate decisions | Do not transplant Apple SoftMAC/PHY register sequences |
| Missing CLM/TXCAP | Firmware reports missing optional files; causal link to the current low 2.4 GHz rate is unproven | Investigate availability/provenance, do not assume replacement fixes speed |
| NVRAM | Model-specific file is present in prior investigation; third-party repo gives a board-ID provenance lead | Preserve and verify, do not overwrite blindly |
| DMA/IOMMU | Separate Ubuntu kernel regression project exists | Only relevant if corresponding DMAR/DMA errors appear |
| Suspend / D3cold | Separate MacBook8,1 report | Only investigate if suspend/resume symptom appears |
| WPA offload | Separate handshake workaround exists and was already tested without bitrate improvement | Not the current lead |

## 8. Recommended research order

1. Start from the clean checkout and collect read-only hardware, kernel, firmware and boot-log evidence using [CLEAN-START.md](CLEAN-START.md).
2. Confirm which country-code fallback code is present in the exact kernel source/package. On the checked CachyOS 7.4 source, it is already fixed.
3. Build the **clean** STA_INFO v7 ratespec patch alone on a fresh worktree, as documented in [CLEAN-START.md](CLEAN-START.md). Do not combine it with diagnostic patch 0001.
4. Compare the OpenBSD `bwfm` STA_INFO v7 structures and PCIe msgbuf handling with Linux's structures. Keep the comparison in notes; don't transplant source.
5. Collect non-disruptive runtime evidence before planning any module install/reboot test. Do not unload or hot-replace the working Wi-Fi driver.

## 9. Source quality / handling rules

- Prefer upstream Linux, official OpenBSD source/manuals and source code with explicit device support over anecdotes.
- Label unverified third-party claims as claims.
- Do not bundle third-party firmware, extracted Apple payloads, compiled kernel modules or external driver sources into this repository.
- The root `AirPortBrcmNIC` file is user-supplied and intentionally retained for analysis. Never delete or overwrite it.
- Do not install a third-party DKMS package or firmware patch merely because it mentions BCM4350.


## 10. Follow-up research — link-rate diagnosis, NVRAM semantics and driver alternatives (2026-12-30)

### Native driver versus supposed alternatives

- The Linux Wireless Broadcom driver matrix explicitly lists BCM4350 PCI ID `14e4:43a3` under **brcmfmac PCIe**, not brcmsmac: https://wireless.docs.kernel.org/en/latest/en/users/drivers/brcm80211.html
- The original Linux BCM4350 PCIe support was added to brcmfmac by Hante Meuleman in commit `e3c92cb2eea395c9fbec7ceb678626565cbac0fe` (2015): https://github.com/torvalds/linux/commit/e3c92cb2eea395c9fbec7ceb678626565cbac0fe
- `brcmsmac` is a SoftMAC implementation for a different set of older devices; it is not an alternate BCM4350 PCIe driver. The proprietary legacy `wl` / Broadcom-STA driver ID lists checked for this review do not include `14e4:43a3`: https://wiki.debian.org/wl and https://www.slackbuilds.org/repository/15.0/network/broadcom-wl/
- A 2026 Omarchy issue records the legacy `wl` driver failing to initialize on a BCM4350 Mac and removal restoring `brcmfmac`. It is one community report, but agrees with the unsupported PCI-ID lists: https://github.com/omacom/omarchy/issues/8810
- Conclusion: do not switch this A1708 to `brcmsmac` or `wl`. There is no verified, production-ready Linux replacement driver for this PCI device. Keep the investigation on upstream `brcmfmac`.

### NVRAM rate-power fields are not an MCS allow-list

- This laptop's recorded NVRAM contains `mcsbw202gpo=0xcc654310` and `mcsbw402gpo=0xcc654310`.
- Broadcom/Cypress/Infineon NVRAM documentation describes `mcsbw202gpo` as per-rate **transmit-power back-off** for HT20 MCS rates 0–7 in 2.4 GHz, with one nibble per rate and 0.5 dB steps. The analogous `mcsbw402gpo` field is for HT40. Reference: Infineon AN214807, “OTP Programming and NVRAM Development in SDIO Mode”, https://www.infineon.com/assets/row/public/documents/30/42/infineon-an214807-otp-programming-and-nvram-development-in-sdio-mode-applicationnotes-en.pdf
- These names do not describe an MCS enable/disable bitmap or a maximum-rate cap. They are calibrated power offsets; they can influence transmit power per rate and may indirectly affect rate adaptation, but they do not themselves define which MCS modes the firmware may use.
- Do not edit these values or copy values from another board. Their exact interpretation and calibration are board/firmware-specific; the generic NVRAM document is semantic guidance, not authority to change this A1708's calibration.

### Why the displayed 6/24 Mbit/s is not yet a diagnosis

- The BCM4350 path is FullMAC: firmware owns association/rate control. Linux reports station information supplied by firmware.
- STA_INFO v7 contains `tx_rspec` and `rx_rspec`, but the checked upstream Linux driver still populates cfg80211's rate display from legacy `tx_rate` / `rx_rate` fields. The diagnostic patch is intended to expose the v7 ratespec rather than force a new rate.
- Therefore `iw` showing 6 Mbit/s RX and 18–24 Mbit/s TX on the unpatched driver is not sufficient proof that the associated PHY is operating in legacy mode. The correct next evidence is decoded v7 ratespec (encoding, MCS, NSS, bandwidth and GI) plus the association request/response HT/VHT IEs.
- The current live association was on channel 9 / 2452 MHz with a 20 MHz channel definition and strong RSSI around -33 dBm. This makes weak signal an unlikely primary explanation, but 2.4 GHz airtime contention and AP/firmware rate control remain possible. A 20 MHz association also has a lower maximum PHY rate than a 40 MHz association; it does not, by itself, explain single-digit application throughput.
- A separate same-model Reddit report records the same 2015 firmware and missing CLM/TXCAP warnings but substantially higher 5 GHz link and test rates than the single-digit values seen here. It is an anecdotal comparison under different conditions, not a controlled benchmark: https://www.reddit.com/r/linux_on_mac/comments/1nd9zay/broadcom_bcm4350_on_macbookpro141_missing/
- The report reinforces that missing optional CLM/TXCAP files are not proven to be the cause of every low-throughput symptom. CLM primarily affects regulatory/channel availability; TXCAP and per-rate power data deserve investigation only with measurements that correlate them to the affected direction/band.

### Research priorities after the loader-ABI fix

1. Obtain valid module loading first; the previous candidate was rejected by the kernel module loader before BCM4350 probe or firmware startup.
2. With the corrected, guarded test build, decode STA_INFO v7 `tx_rspec` / `rx_rspec` and the already established association IEs. Keep this reporting-only until the true PHY mode is known.
3. Collect the firmware's retry and packet counters under a short, controlled transfer, and correlate them with signal, channel width and actual application throughput.
4. Only then decide whether the limiting factor is legacy-rate negotiation, HT MCS/NSS selection, 20 MHz width, interference/airtime, firmware rate control, or a transmit-power/calibration issue.
5. Keep firmware, NVRAM and router settings unchanged during this measurement phase. No replacement firmware or driver has been validated for this exact board.


## 11. Additional source and community research — BCM4350 performance and firmware status (2026-12-30)

### Driver choice and original support history

- Linux Wireless lists PCI ID `14e4:43a3` as BCM4350 PCIe supported by `brcmfmac`; its table does not assign this PCIe part to `brcmsmac`: https://wireless.docs.kernel.org/en/latest/en/users/drivers/brcm80211.html
- The original mainline BCM4350 rev-5 firmware addition is commit `e92017c4d520c36b20f1e51cc894a5c31c6f526f`, authored by Arend van Spriel on 2015-12-15. It records that the driver support patch had been applied and adds the firmware image: https://git.ti.com/cgit/processor-firmware/ti-linux-firmware/commit/?id=e92017c4d520c36b20f1e51cc894a5c31c6f526f
- OpenBSD's independent `bwfm(4)` FullMAC driver lists BCM4350 as 2.4/5 GHz 802.11ac, 2x2, PCI. This is a useful independent protocol/firmware reference, not a Linux replacement module: https://man.openbsd.org/bwfm
- The generic ArchWiki note that some Broadcom cards with speeds around 1 Mbit/s can improve with `broadcom-wl` is not a safe match for PCI ID `14e4:43a3`. A 2026 Omarchy report documents the legacy `broadcom-wl-dkms` module failing on this exact BCM4350 PCI ID; removing it and restoring `brcmfmac` restored networking: https://github.com/omacom/omarchy/issues/8810
- No production-ready alternative Linux driver for this A1708 PCIe BCM4350 was found. Do not switch to `brcmsmac` or `wl`; continue with upstream `brcmfmac`.

### Same-model performance reports

- Linux Mint forum, 2025-01-31: MacBookPro14,1 with `14e4:43a3` and `brcmfmac` reported roughly 20 Mbps where the owner expected 450–500 Mbps. No confirmed fix was provided: https://forums.linuxmint.com/viewtopic.php?t=439317
- Fedora Discussion, 2025-02-24: the same MacBookPro14,1 could not see a 5 GHz phone hotspot, worked on 2.4 GHz but was slow; the report showed the same 2015 firmware path and missing board-specific binary/optional CLM/TXCAP requests: https://discussion.fedoraproject.org/t/macbook-pro-14-1-5ghz-wi-fi-broken/145887
- A 2021 AskUbuntu report on a different MacBook using the same `14e4:43a3 rev 05` describes substantially lower 5 GHz transfer rate on Linux than macOS: https://askubuntu.com/questions/1329378/ubuntu-20-04-macbook-12-bcm4350-14e4-43a3-rev-05-slow-wifi-5ghz
- Counterexample: a 2025 same-model report with the same firmware version and missing optional files measured about 270/90 Mbps application throughput on 5 GHz, with link rates around 150–162 Mbps. Conditions and hardware/AP differ, but this shows that missing CLM/TXCAP alone is not sufficient to explain single-digit 2.4 GHz throughput: https://www.reddit.com/r/linux_on_mac/comments/1nd9zay/broadcom_bcm4350_on_macbookpro141_missing/
- These reports show that performance/regulatory symptoms recur on this Mac model, but do not identify a universal software fix. They are uncontrolled measurements and must not be used as benchmarks for this user's 2.4 GHz-only AP.

### Firmware age and optional blobs

- The rev-5 BCM4350 firmware entered the Linux firmware tree in December 2015. The current checked `brcmfmac4350c2-pcie.bin` remains version `7.35.180.133`; the blob SHA-256 prefix recorded in a December 25, 2026 linux-firmware security discussion is `423c2373faf4`, matching the previously documented image: https://lore-kernel.gnuweeb.org/all/179818036796.811984.17896887359734203029%40subjective.work/
- That December 25, 2026 message reports that the BCM4350C2 Linux firmware blob still appears affected by CVE-2017-9417. The report describes a possible malformed-WMM-element memory overwrite in firmware; it is a mailing-list research report, not a reproduction on this laptop or proof of active exploitation. Treat it as a firmware security concern, not a throughput explanation. Do not try to trigger or reproduce it.
- CLM is primarily regulatory/channel-management data; TXCAP carries transmit-capability information. The user's current router is 2.4 GHz-only, so absent 5 GHz channels/CLM may explain a separate 5 GHz visibility/regulatory issue but do not by themselves prove a cap on current 2.4 GHz PHY throughput.
- No newer, board-verified Linux-format BCM4350C2 main firmware or matching CLM/TXCAP set was found in the checked sources. Do not substitute firmware for another Broadcom chip or an Apple offload array.

### NVRAM provenance and model-specific filename correction

- The public `vrilutza/MacBookPro14.1` repository includes the same 5155-byte NVRAM content as the user's recorded file and creates the C2-prefixed model-specific symlink: https://github.com/vrilutza/MacBookPro14.1
- The user's existing mega-dump already records `brcmfmac4350c2-pcie.Apple Inc.-MacBookPro14,1.txt` as a symlink to `brcmfmac4350-pcie.Apple Inc.-MacBookPro14,1.txt`. Therefore the C2 alias is already present; do not recreate or claim it is missing.
- The community repository describes its NVRAM as macOS-extracted and says it is tuned for `boardid=0x170`, but its README references a source filename containing `C-4355` / `hawaii`. Treat it as plausible board-specific calibration, not factory-proven calibration for this physical BCM4350/5 adapter. Do not alter the user's calibration based on that repository.
- Upstream brcmfmac constructs board-specific firmware request names from board-type metadata; the firmware loader tries those model-specific names and can fall back to the canonical filename. The missing Apple-specific `.bin` request is not proof the main firmware failed when the canonical `brcmfmac4350c2-pcie.bin` loaded successfully. See upstream `pcie.c`, `firmware.c` and Asahi's explanation of Apple ACPI `module-instance`: https://github.com/torvalds/linux/blob/master/drivers/net/wireless/broadcom/brcm80211/brcmfmac/pcie.c ; https://github.com/torvalds/linux/blob/master/drivers/net/wireless/broadcom/brcm80211/brcmfmac/firmware.c ; https://lore-kernel.gnuweeb.org/linux-wireless/61e21977-656c-86b1-9005-a9c792fa824b%40marcan.st/

### Consequences for the investigation

1. Stop looking for a different Linux driver; the correct driver is `brcmfmac`.
2. Don't change firmware or NVRAM based solely on the missing optional blobs or an unverified community file.
3. Because this router is 2.4 GHz-only, prioritize actual 2.4 GHz STA_INFO v7 PHY rate, MCS/NSS, bandwidth/GI, retries and packet failures under a controlled transfer.
4. Keep 5 GHz regulatory/CLM investigation as a separate task, not an explanation for current 2.4 GHz application speed.
5. The previous `iw` 6/18–24 Mbps display is not conclusive until `tx_rspec` and `rx_rspec` are decoded; the v7 structure exposes both fields and retry counters in the upstream `fwil_types.h`: https://github.com/torvalds/linux/blob/master/drivers/net/wireless/broadcom/brcm80211/brcmfmac/fwil_types.h


## 12. Critical NVRAM provenance correction — BCM4355 bundle versus A1708 BCM4350 (2026-12-30)

### Exact identity evidence

- The target PCI device is 14e4:43a3, which Linux names BCM4350 (BRCM_PCIE_4350_DEVICE_ID 0x43a3). BCM4355 is a different PCI device, 14e4:43dc (BRCM_PCIE_4355_DEVICE_ID 0x43dc): https://github.com/torvalds/linux/blob/master/drivers/net/wireless/broadcom/brcm80211/include/brcm_hw_ids.h
- The NVRAM used by the A1708 investigation has SHA-256 3534748e3002b261d9a762e6193151d6d6a96afe3a15e828740af609b5be250e, size 5155 bytes. The exact digest/size is independently indexed as P-hawaii_M-YSBC_V-m__m-2.5.txt under Apple firmware folder C-4355__s-C1: https://github.com/cook0001/T2TahoeFixup/blob/master/wifi/manifests/c-4355-s-c1.json
- The same T2 firmware manifest places that NVRAM in C-4355__s-C1; another source records the matching file path and digest: https://github.com/bridgepatcher/BridgePatcher/blob/master/bridgepatcher/datasets/t2_wifi_data.py
- The file itself contains devid=0x43dc, i.e. BCM4355, not the A1708's 14e4:43a3 BCM4350. This is a concrete device-ID/provenance mismatch. It does not by itself prove that firmware rejects the file or that it causes the throughput limit; a firmware parser may ignore some identity fields. However, the file's board-specific RF calibration must no longer be described as verified A1708/BCM4350 calibration.
- This corrects earlier notes and the third-party vrilutza/MacBookPro14.1 repository's claim that these bytes are Apple-extracted model-specific BCM4350 NVRAM. Its own firmware README names the source as C-4355__s-C1/P-hawaii_M-YSBC_V-m__m-2.5.txt: https://github.com/vrilutza/MacBookPro14.1/blob/master/firmware/README.md

### Is there an Apple BCM4350 board file for MacBookPro14,1?

- A separate project (meisync/iyakki) records a real MacBookPro14,1 board ID Mac-B4831CEBD52A0C4C, a BCM4350/5 PCIe device, and a successful load of the generic linux-firmware .bin; its October 2026 notes say the model-specific .txt and .clm_blob were absent on that machine.
- The same project's recovery-image research reports that it found no wifi/C-4350__s-C2/ directory in the MacBookPro14,1 recovery image or in the other tested macOS recovery images. It therefore keeps the generic linux-firmware BCM4350 binary and does not invent an Apple board file: https://github.com/meisync/iyakki/blob/main/docs/MAC-WIFI-BLUETOOTH-SETUP.md
- This is independent community research, not a statement from Apple. No verified Apple-extracted 14e4:43a3 NVRAM for MacBookPro14,1 has been found in this investigation. The exact correct model calibration remains unknown.

### Why the wrong .txt matters to this driver

- In the checked CachyOS 7.4.0-5 Linux source, brcmf_fw_request_nvram_done() prefers the requested firmware .txt if it exists. Only when it does not exist does the host-side loader try bcm47xx NVRAM and then an EFI variable; this NVRAM request is optional.
- The PCIe download routine brcmf_pcie_download_fw_nvram() copies a supplied NVRAM buffer directly into device TCM. If the optional buffer is absent, it logs "No matching NVRAM file found" and proceeds without downloading a text NVRAM buffer. Source: https://github.com/CachyOS/linux/blob/cachyos-7.4.0-5/drivers/net/wireless/broadcom/brcm80211/brcmfmac/pcie.c and https://github.com/CachyOS/linux/blob/cachyos-7.4.0-5/drivers/net/wireless/broadcom/brcm80211/brcmfmac/firmware.c
- The host driver's brcmf_pcie_read_otp() explicitly returns "OTP not supported on this chip" for chips outside its listed cases, including BCM4350. This means Linux's PCIe host driver does not parse/copy BCM4350 OTP into its own board-type structure. It does not establish whether the Broadcom firmware itself reads on-chip OTP internally.
- A different 12-inch MacBook project (same broad PCI ID family, different board/model) claims its BootCamp driver reads calibration from on-chip OTP and recommends a minimal text override containing only ccode and regrev: https://github.com/WiltonH/macbook12-wifi-driver
- That MacBook12 recipe is not validated on MacBookPro14,1. Do not copy its full NVRAM, minimal country values, or any other model's TX-power tables as an A1708 fix.

### Corrected diagnosis and safe next test

- The board-specific C2 alias really exists, but it points to bytes from the wrong Apple firmware family. Its presence does not establish that the NVRAM is correct.
- Keep the currently installed file backed up. First run the new read-only scripts/check-a1708-nvram.sh; it identifies the exact board-specific file selected before generic fallback, prints its digest and key identity fields, and flags an embedded devid mismatch. It changes nothing.
- The next causal test should compare the same 2.4 GHz AP, channel, position and throughput server with the current text NVRAM versus the optional-file-absent fallback, restoring the original file immediately after the test. Before carrying this out, verify which model-specific and generic files are present so that no fallback copy silently remains.
- A no-file test is an experiment, not a recommended permanent configuration: the host loader allows it, but actual BCM4350 internal OTP/default behaviour on this A1708 has not yet been measured. Record the boot log's NVRAM result, association PHY rate and retry counters as well as application goodput.
- Do not change the generic brcmfmac4350c2-pcie.bin, use the BCM4355 hawaii.trx, or force MCS/HT40 based on this finding.
