# BCM4350 on Linux — research log

**Project:** BCM4350 / BCM4350C2 Linux driver and firmware investigation  
**Repository:** https://github.com/negr666omg/bcm4350-fix  
**Last consolidated:** 2026-12-29  
**Status:** unresolved; stock Linux firmware works, but observed link-rate behaviour is still unexplained.

This file is the project source of truth. It records confirmed system facts, experiments, source-code findings, failed approaches, open questions, and next steps. Update it whenever new evidence is collected. Do not silently turn a hypothesis into a fact.

## 1. Goal and constraints

The goal is to diagnose and, if possible, fix poor/unexpected 802.11n link-rate behaviour of the Broadcom BCM4350 PCIe adapter in a 2017 MacBook Pro running Linux.

The work should aim for a reproducible technical fix, not a collection of generic tuning suggestions.

Constraints and preferences:
- The user cannot or does not want to change router settings. Do not make router reconfiguration the proposed solution.
- Do not spend time on TUN, proxy bypass, policy routing, or VPN routing. The user explicitly asked to keep those out of this Wi-Fi investigation.
- Do not suggest repeatedly disconnecting/reconnecting NetworkManager, unloading/reloading brcmfmac, or testing unverified firmware. A previous reconnect attempt left Wi-Fi down until reboot.
- Do not retry the extracted Apple 7.77 firmware image as a raw brcmfmac firmware file; that test crashed the driver.
- The user has deliberately added the Apple AirPortBrcmNIC kext at the repository root as a static-analysis input. Preserve that file; do not delete or overwrite it. It is a host-driver binary, not a Linux firmware blob. Do not treat extracted Apple offload payloads as drop-in brcmfmac firmware.
- Keep commands safe and reversible. Make backups before changing firmware or driver files.
- Distinguish an instantaneous rate shown by iw from the maximum negotiated/advertised PHY capability.

## 2. Hardware and software environment

### Laptop
- Apple MacBook Pro 13-inch 2017, two Thunderbolt ports.
- Model identifier: MacBookPro14,1.
- CPU: Intel Core i5-7360U.
- Wi-Fi: Broadcom BCM4350 PCIe.
- PCI vendor/device: 14e4:43a3.
- PCI subsystem: Apple 106b:0170.
- Linux interface: wlan0.
- Driver: brcmfmac.
- OS: CachyOS / Arch-like Linux, x86_64.
- Kernel observed during this investigation: 7.4.0-6-cachyos.
- Matching source archive available locally: ~/bcm4350-fix/cachyos-7.4.0-5 (the package release 7.4.0-6-cachyos was understood to use that source release/tag).
- Kernel headers are installed. The headers are sufficient for external modules, but the full source checkout is separate.

### Access point and observed radio conditions
- AP name observed: Keenetic-5623.
- Band: 2.4 GHz.
- Channel: 9 (2452 MHz).
- Channel width observed in use: 20 MHz.
- AP advertises HT20/HT40, WMM, two spatial streams, and RX MCS 0–15.
- Client capability output also showed HT20/HT40, SGI, and MCS 0–15.
- Signal observed around -34 to -42 dBm; station dump showed -39 dBm.
- Channel busy/utilization counter observed: 96/255 (approximately 38% when interpreted as a fraction of 255).
- User reports that router configuration is not available for modification.

## 3. Current symptom and measurements

Observed using iw:
- iw dev wlan0 link repeatedly displayed RX bitrate around 6.0 Mbit/s and TX around 18 or 24 Mbit/s.
- iw dev wlan0 station dump showed:
  - authorized: yes
  - authenticated: yes
  - associated: yes
  - WMM/WME: yes
  - tx failed: 0
  - signal: approximately -39 dBm
  - tx bitrate: 18.0 Mbit/s
  - rx bitrate: 6.0 Mbit/s

Important interpretation:
- These are rate values reported for recent/current traffic by the driver/firmware. They do not prove that HT is disabled and do not by themselves establish the maximum negotiated PHY rate.
- The adapter and AP both advertise HT capabilities, so the next diagnostic step should inspect actual association request/response information and firmware/driver state, rather than infer HT negotiation from the instantaneous 6 Mbit/s RX value.
- Strong signal and zero reported TX failures make a simple weak-signal explanation less convincing, but do not rule out interference, AP rate control, firmware behaviour, or other radio conditions.

Other tests:
- iw dev wlan0 set power_save off did not improve the reported rates.
- Bluetooth-off test did not improve the reported rates.
- roamoff=1 is already set in /etc/modprobe.d/brcmfmac-macbook.conf.
- iw reg get showed global country RU while phy#0 showed country 99 (world/fallback). This should be investigated only if evidence ties regulatory state to the actual connection/channel behaviour.
- A previous ping-to-gateway observation is not considered reliable evidence because the user's routing environment was not isolated; do not base this investigation on it.

## 4. Current firmware and NVRAM state

Stock upstream Linux firmware is restored and currently used.

Files under /usr/lib/firmware/brcm/:
- brcmfmac4350c2-pcie.bin.zst — compressed firmware, observed size 368402 bytes.
- brcmfmac4350-pcie.bin.zst — generic alternative, observed size 367906 bytes.
- brcmfmac4350-pcie.Apple Inc.-MacBookPro14,1.txt — model-specific NVRAM, 5155 bytes.
- brcmfmac4350-pcie.txt — generic NVRAM, 5155 bytes.
- Model-specific symlink:
  brcmfmac4350c2-pcie.Apple Inc.-MacBookPro14,1.txt →
  brcmfmac4350-pcie.Apple Inc.-MacBookPro14,1.txt

Current model-specific NVRAM SHA-256:
3534748e3002b261d9a762e6193151d6d6a96afe3a15e828740af609b5be250e

Relevant NVRAM entries:
- boardtype=0x0843
- boardrev=0x1250
- sromrev=17
- vendid=0x14e4
- devid=0x43dc
- rxchain=3
- txchain=3
- aa2g=3
- aa5g=3
- mcsbw202gpo=0xcc654310
- mcsbw402gpo=0xcc654310

Firmware log:
- Driver selects brcm/brcmfmac4350c2-pcie for chip BCM4350/5.
- Firmware reports BCM4350/5 wl0, version 7.35.180.133, dated 2015-11-26, FWID 01-c45b39d6.
- Firmware logs:
  - no clm_blob available (err=-2), device may have limited channels available
  - no txcap_blob available (err=-2)

NVRAM provenance:
- The file appears identical in content/size to the MacBookPro14,1 NVRAM from vrilutza/MacBookPro14.1.
- That project's README attributes its NVRAM to an Apple firmware path named C-4355__s-C1/P-hawaii_M-YSBC_V-m__m-2.5.txt.
- Treat this as a plausible Apple model-specific NVRAM, not proof that it is the exact factory calibration for this particular physical adapter.
- The devid=0x43dc value differs from PCI device ID 0x43a3; do not assume these fields are meant to be identical.

## 5. brcmfmac source-code findings

The local source tree examined is:
~/bcm4350-fix/cachyos-7.4.0-5/drivers/net/wireless/broadcom/brcm80211/brcmfmac/

### Firmware selection
- pcie.c declares both:
  - BRCMF_FW_DEF(4350, "brcmfmac4350-pcie")
  - BRCMF_FW_DEF(4350C, "brcmfmac4350c2-pcie")
- Chip mapping selects brcmfmac4350c2-pcie for this BCM4350 revision.
- The boot log confirms this path is selected. Therefore, the basic firmware-name mapping is not currently an open problem.

### CLM/TXCAP request path
- firmware.h defines BRCMF_FW_DEF and BRCMF_FW_CLM_DEF. The latter adds MODULE_FIRMWARE metadata for .clm_blob.
- The PCIe path explicitly prepares four firmware names: .bin, .txt, .clm_blob, and .txcap_blob.
- NVRAM, CLM, and TXCAP requests are marked optional in that path.
- The generic firmware request code tries board-specific names when board information is available and can fall back to generic names for optional files.
- brcmf_pcie_get_blob() exposes CLM/TXCAP data to the common code.
- common.c handles clmload / txcapload processing and reports missing blobs.
- Therefore, changing the macro from BRCMF_FW_DEF to BRCMF_FW_CLM_DEF alone is not a real fix: the PCIe request path already requests the optional blobs. The warnings indicate that no suitable blob was found at the paths tried.
- Missing CLM explicitly produces a warning that channels may be limited. Missing TXCAP is also reported. Neither observation alone proves the low instantaneous 2.4 GHz RX/TX rates are caused by the missing files.

### Association information path
- In cfg80211.c, brcmf_get_assoc_ies() is around line 6468 in the examined source.
- brcmf_bss_connect_done() is around line 6684.
- The code gets association data using firmware iovars:
  - assoc_info
  - assoc_req_ies
  - assoc_resp_ies
- It then passes the request/response IEs to cfg80211 connect completion.
- The existing path retrieves the IEs but is not, at that point, a direct parser/report of all HT capabilities and negotiated parameters.
- This is a useful candidate for a small diagnostic patch or a safer read-only diagnostic mechanism: capture the actual association IEs and decode them outside the driver before changing rate-control behaviour.

### Debugging configuration
- Kernel config has CONFIG_BRCM_TRACING=y, CONFIG_BRCMDBG=y, CONFIG_DYNAMIC_DEBUG=y, CONFIG_DYNAMIC_DEBUG_CORE=y, and CONFIG_DEBUG_FS=y.
- /sys/kernel/debug/dynamic_debug/control exists.
- /sys/module/brcmfmac/parameters/debug is permission-restricted (mode 0600); read as root.
- BRCMF_CONN_VAL is 0x00008000 (32768).
- The parameter was set to 32768 in an earlier experiment, followed by a NetworkManager disconnect/reconnect attempt. That disrupted connectivity and Wi-Fi did not recover until reboot.
- After reboot, sudo cat /sys/module/brcmfmac/parameters/debug returned 0.
- Previous-boot logs showed brcmf_is_linkdown / brcmf_notify_connect_status Linkdown during the failed reconnect, but no confirmed firmware crash.
- Do not repeat the disconnect/reconnect sequence as a routine diagnostic. If more logging is needed, prefer non-disruptive observation and capture before any state change.

## 6. Apple macOS Monterey firmware investigation

The user mounted a Monterey APFS system volume under /mnt/macos using apfs-fuse.

### Files and kext
- No obvious C-4350 Wi-Fi firmware directory or standalone BCM4350 Wi-Fi firmware was found under /usr/share/firmware/wifi.
- Monterey's Wi-Fi CLM .clmb files found there were for C-4355, C-4364, C-4377, C-4378, and C-4387; no BCM4350-specific CLM file was found in that directory.
- These files were identified:
  - /mnt/macos/root/usr/share/firmware/bluetooth/BCM4350-Updater.hex
  - /mnt/macos/root/usr/share/firmware/bluetooth/BCM4350-MiniDriver-uart.hex
  They are Bluetooth firmware, not Wi-Fi firmware.
- Kext:
  /mnt/macos/root/System/Library/Extensions/IO80211FamilyLegacy.kext/Contents/PlugIns/AirPortBrcmNIC.kext
- Executable:
  .../Contents/MacOS/AirPortBrcmNIC
- Info.plist matches PCI ID pci14e4,43a3, confirming that Apple's kext supports this PCI device.
- version.plist showed bundle version 14.0 / 1400.1.1; Info.plist identified macOS 12.7.

### Apple kext metadata
Strings and symbol inspection found references to:
- CLM DATA
- clmload, clmload_status
- txcapload, txcapload_status
- txcapver, txcapconfig, txcapstate
- ClmImport: 1.40.3

Symbols in the Mach-O included:
- _dlarray_4350pci around 0x5eb640 in __DATA,__data
- _dlimagename_4350pci around 0x5eb5e0
- _dlimagever_4350pci around 0x5eb60d
- _dlimagedate_4350pci around 0x5eb620
- _dlimagetag_4350pci around 0x5eb634
- _active_cons_4350pci around 0x5eb63c
- _clm_data around 0x5737c8 in __DATA,__const

The _dlarray_4350pci metadata was interpreted as:
- image name: 4350pci-bmac/err-assert-ag-nodis-aoe-ndoe-sr
- version: 7.77.0.0
- date: 2019/11/26 14:50:24
- tag: Chdah^

The _clm_data symbol appears to reference a table of pointers/structures inside the Mach-O; it has not been demonstrated to be a standalone CLM container that Linux brcmfmac can directly load.

### Critical failed firmware experiment
- A prior extraction produced a file named Apple_BCM4350_7.77.0.0_dlarray.bin, reportedly by taking bytes from around 0x5eb640 through 0x681da0.
- The exact payload boundary and format were not validated.
- The user installed this extracted file as /usr/lib/firmware/updates/brcm/brcmfmac4350c2-pcie.bin.
- The driver crashed during load.
- The test override was removed and stock firmware restored.
- Never repeat this raw-image substitution. The Mach-O array may be an Apple-specific wrapper/container or may require a loader protocol not implemented by brcmfmac. It is not established as a drop-in Linux firmware binary.
- The kext executable is proprietary but is deliberately retained in this investigation repository at the user's request as a reference input. The extracted 7.77 offload payload remains unsuitable as the Linux main firmware; do not repackage it as a brcmfmac image.

Local filenames previously reported by the user:
- ~/bcm4350-macos/AirPortBrcmNIC
- ~/bcm4350-macos/Info.plist
- ~/bcm4350-macos/version.plist

Reported SHA-256 values:
- AirPortBrcmNIC: 98c3c8a4d7288bdde60c2c970d4150191b4d9ad6ef798341bb5203363e10f7cb
- Info.plist: 20e7c167453a838122dcfd5371a4b39f0df439502309ce70b2e3108afee879ed
- version.plist: 8369e581a4c7624403509924d4f690ce372cc68a7e3f7714c6f8da61fc18636e

Reported generated analysis artifacts (not independently validated as correct):
- Apple_BCM4350_7.77.0.0_dlarray.bin
- Apple_BCM4350_CLM_reference_dump.zip
- Apple_BCM4350_extraction_report.txt

Do not treat these extracted artifacts as verified firmware or a compatible CLM blob.

## 7. Other files and provenance warnings

A file named brcmfmac-bcm4350-assoc-ht-diagnostic.patch appeared among conversation attachments. Its contents and correctness have not yet been inspected. Do not assume it is a valid patch or that it was applied. Inspect the exact file before using it.

A GitHub project that supplied the candidate NVRAM:
- vrilutza/MacBookPro14.1
- NVRAM file path: firmware/wifi/brcmfmac4350-pcie.Apple Inc.-MacBookPro14,1.txt
- Treat it as a lead/provenance reference, not as authoritative proof that every calibration value is correct for this exact device.

## 8. Experiments already performed

| Experiment | Result | Interpretation |
|---|---|---|
| iw dev wlan0 set power_save off | No rate improvement | Power-save toggle did not explain the symptom in this test |
| Bluetooth disabled | No rate improvement | Bluetooth coexistence was not the obvious cause in this test |
| Set brcmfmac debug mask to 32768, then NetworkManager disconnect/reconnect | Connectivity disrupted; restored only after reboot | Do not repeat this disruptive sequence |
| Apple extracted 7.77 image installed as raw .bin override | Driver crashed during load; override removed | Not a compatible drop-in image; do not retry |
| Restore stock Linux firmware | Wi-Fi works again | Current baseline is stock firmware plus Apple model-specific NVRAM |
| Enable/keep roamoff=1 | Already set | Not a new fix and no demonstrated rate improvement |

## 9. Current evidence-based conclusions

1. The Linux driver selects the expected brcmfmac4350c2-pcie firmware filename for this chip.
2. The device associates successfully and advertises HT capability; WMM is active.
3. iw currently reports low recent RX/TX rates, but the readings do not prove that HT negotiation failed.
4. Stock firmware is operational. Apple extracted 7.77 payload is not a verified compatible image and previously crashed the driver.
5. The missing CLM/TXCAP warnings are real, but their causal relationship to low 2.4 GHz link rates is unproven.
6. The most useful next evidence is the actual association request/response IEs plus carefully captured driver/firmware state, without forcing a reconnect.
7. No confirmed source-code fix has been implemented yet. No diagnostic patch has been validated or applied.

## 10. Open questions

- What HT capabilities are actually present in the association request and response IEs for the live connection?
- Does the AP accept the client's HT capabilities as advertised, and what parameters are active after association?
- Does the firmware expose useful rate-control, association, or PHY-status iovars that can be queried safely without disconnecting?
- Which exact Apple loader routine interprets _dlarray_4350pci, and what format does that structure describe?
- Can the Apple kext's BCM4350 payload be parsed into a genuine Broadcom firmware image, or is it tied to Apple's proprietary download protocol?
- Is there an embedded CLM/TXCAP payload for BCM4350 in the kext, and if so, what is its representation and compatibility with Linux brcmfmac?
- Does the missing CLM/TXCAP data affect only regulatory/channel/Tx-power capabilities, or is there a demonstrable relationship to this specific rate symptom?
- Does the PHY country fallback (country 99) matter on the current 2.4 GHz channel? This must be established from evidence, not assumed.

## 11. Next research plan

### Priority 1 — capture association facts without disrupting Wi-Fi
1. Inspect the exact brcmfmac-bcm4350-assoc-ht-diagnostic.patch attachment before use; verify its diff against the matching source tree and ensure it is read-only/diagnostic.
2. Prefer capturing association IEs from an already established connection, using an available kernel/netlink interface or a minimal diagnostic patch that does not require a reconnect.
3. Decode the request and response IEs and record HT capabilities, supported MCS set, channel width capability, SGI, WMM, and any relevant vendor IEs.
4. Record multiple iw rate samples over time with traffic direction and timestamp, rather than treating one sample as a negotiated maximum.

### Priority 2 — inspect firmware control/state
1. Read the matching brcmfmac source around association, firmware iovars, rate reporting, CLM and TXCAP processing.
2. Identify safe read-only iovars for firmware version, association state, chanspec, HT/VHT/HE capability and rate statistics.
3. Capture current state before any experiment. Avoid disconnect/reconnect or module reload for routine collection.

### Priority 3 — reverse-engineer the Apple firmware container
1. Reopen the exact Mach-O and extraction report; confirm architecture, loadable sections, symbols, and file offsets.
2. Find code references to _dlarray_4350pci and follow the code that parses the array and downloads its contents.
3. Determine whether the array contains a Broadcom ROM/ucode image with an Apple wrapper, multiple chunks, or another proprietary structure.
4. Inspect the _clm_data consumer and data structure before attempting any extraction.
5. Compare any derived payload structure against the Linux firmware loader format and a known-good stock brcmfmac4350c2-pcie image.
6. Do not test a candidate image on the live system until its format, boundaries, and compatibility have been validated offline.

### Priority 4 — implement only evidence-backed changes
- A driver patch should be small, reviewable, and based on a demonstrated problem.
- First deliver diagnostics that expose real association/firmware facts.
- Only then change firmware selection, NVRAM, CLM/TXCAP handling, or rate-control behaviour if the collected evidence supports it.
- Keep a known-good stock-firmware recovery path.

## 12. Update protocol for this file

For each new session or significant finding:
1. Read this file before continuing.
2. Add a dated entry to the progress log below.
3. Mark each claim as confirmed, observed, inferred, or unverified where ambiguity matters.
4. Record exact commands/source paths and relevant output, but redact SSIDs, MAC addresses, BSSIDs, serial numbers, IP addresses, and other private identifiers.
5. For each experiment, record what changed, what stayed the same, result, interpretation, and rollback.
6. Keep failed experiments. Do not delete them merely because they did not solve the issue.
7. Update the open questions and next steps when evidence changes.

## 13. Progress log

### 2026-12-29 — initial consolidated state
- Created this research log from the investigation history.
- Confirmed current baseline: Linux brcmfmac, stock brcmfmac4350c2-pcie firmware, Apple model-specific NVRAM, and successful association.
- Consolidated source findings about firmware filename selection, optional CLM/TXCAP requests, and association IE retrieval.
- Recorded the Apple Monterey kext investigation and the failed raw 7.77 image experiment so it is not repeated.
- No confirmed fix yet; next priority is non-disruptive capture and decoding of association IEs.


## 2026-12-29 — second source pass and first driver patches

### Confirmed Linux station-rate reporting gap
- In CachyOS source tag cachyos-7.4.0-5, struct brcmf_sta_info_le includes a version 7 union with tx_rspec and rx_rspec.
- The same tag's brcmf_cfg80211_get_station() ignores those v7 ratespec fields and always exports tx_rate / rx_rate through rate_info.legacy.
- This means the current iw output can label a firmware-reported HT/VHT rate as a legacy rate. It does not prove that the PHY is operating in legacy 802.11a/b/g mode.
- Broadcom RSPEC fields were cross-checked against the public bcmdhd wlioctl_defs.h: encoding mask, HT/VHT encoding values, MCS/NSS fields, bandwidth values, and SGI bit.
- A draft patch now parses HT and VHT ratespecs only when sta_info.ver >= 7 and the returned sta_info.len includes the respective field. Unknown encodings and old/short structures retain the original legacy fallback.
- The patch also logs only the HT Capabilities and HT Operation elements from association request/response; it does not dump SSIDs or security IEs and does not change association behaviour.
- Patch status: stored on branch dev/bcm4350-investigation; not yet applied to a full source checkout, compiled, or runtime-tested. Do not treat it as a tested driver fix.

### Apple kext: corrected firmware interpretation
- The Apple Mach-O contains _dlarray_4350pci plus image metadata naming it 4350pci-bmac/err-assert-ag-nodis-aoe-ndoe-sr, version 7.77.0.0.
- Disassembly of _wlc_ol_up at 0x73380 shows that this routine selects _dlarray_4350pci for the relevant Broadcom core ID path (0x4350, with related 0x4352 / 0x4354 cases), sets the image length to 0x96754, and installs it as an offload image after halting/setting up the offload core.
- Disassembly of _wlc_ucode_download at 0xf9277 separately selects _d11ucode* arrays by PHY/core revision and calls _wlc_ucode_write(). It does not select _dlarray_4350pci as the ordinary D11 microcode.
- This confirms that the extracted 7.77 image is an Apple offload payload, not the Linux main firmware equivalent. It must not be used as brcmfmac4350c2-pcie.bin.
- The Linux PCIe firmware loader copies the main .bin to TCM at the chip RAM base and interprets its first DWORD as a reset vector. The extracted Apple array begins with little-endian 0xb83ef180, which is not a credible BCM4350 TCM reset-vector address. The previous raw substitution crashed; no retry.
- A separate note with the disassembly evidence is in APPLE-FIRMWARE-ANALYSIS.md.

### Firmware and regulatory source findings
- The exact CachyOS source tag already contains upstream commit c56821fb3eeec2a8fbf30086b85fdb836cf4e781 (wifi: brcmfmac: allow ISO3166 fallback for BCM4350). Do not add it again.
- The BCM4350 brcmfmac4350c2-pcie.bin in the checked Linux firmware repository has a single import commit from 2015-12-15. This is evidence that the checked upstream blob is old; it does not prove no vendor or macOS build has a newer compatible Linux-format image.
- Missing CLM/TXCAP files remain a confirmed observation, but their effect on the current 2.4 GHz data rate is unproven.

### Current experimental branch files
Branch: dev/bcm4350-investigation
- patches/0001-brcmfmac-rspec-and-assoc-diagnostics.patch — v7 HT/VHT ratespec reporting plus association HT IE diagnostics.
- patches/0002-brcmfmac-bcm4350-firmware-asset-log.patch — one-time BCM4350 PCIe firmware/NVRAM/CLM/TXCAP/board/OTP asset log during setup.

The unified-diff hunk line counts were checked mechanically. This is not equivalent to git apply --check against the user's full CachyOS source tree, and no kernel build has been performed. Next gate: user-side git apply --check, then compile against the installed 7.4.0-6-cachyos headers. Do not install or live-load the module until compilation and patch review succeed.


## 2026-12-29 — ratespec backport cross-check and patch validation

### Cross-check against existing Apple/Linux driver code
- Searched public Linux Apple / Fedora Asahi driver forks and found an existing helper named brcmf_convert_ratespec_to_rateinfo() in:
  - https://github.com/rougeos/linux-apple/blob/900f007a9e1bf3d7d9ccecf958e67ed7e3f74f80/drivers/net/wireless/broadcom/brcm80211/brcmfmac/cfg80211.c
  - https://github.com/yanghuaxuan/fedora-asahi-kernel/blob/7e868215efa22621d1cbe3bd3fa6673e8f4850e9/drivers/net/wireless/broadcom/brcm80211/brcmfmac/cfg80211.c
- Those forks read sta_info_le.v7.tx_rspec / rx_rspec and map Broadcom ratespec fields to Linux struct rate_info. This independently confirms the driver reporting gap and the direction of the backport.
- The newer implementation has a separate ratespec.h; it defines the full encoding mask as 0x07000000, not 0x03000000. The experimental patch was corrected to use the full mask so unknown encodings cannot alias HT/VHT.
- The current patch intentionally supports only HT and VHT because BCM4350 is an 802.11ac-generation device; HE/EHT decoding from newer forks is not copied into this 7.4 source backport.
- It additionally checks sta_info.ver >= 7 and verifies sta_info.len reaches each individual ratespec field before reading it. Unsupported encodings or short/older structures preserve the existing legacy fallback.

### Exact source-context validation
- Re-fetched exact CachyOS source tag cachyos-7.4.0-5 from CachyOS/linux.
- Checked each unified-diff hunk in patch 0001 against the actual source lines and verified the declared old/new hunk counts. All four hunks matched exact source context.
- Checked patch 0002 the same way. Its single hunk matched exact source context and declared counts.
- This is a source-context validation performed through GitHub content, not a local git apply --check, compiler run, module link, or runtime test.
- No compiled .ko has been produced and neither patch has been loaded.

### Patch refinements
- patches/0001-brcmfmac-rspec-and-assoc-diagnostics.patch now uses the full Broadcom ratespec encoding mask 0x07000000.
- patches/0002-brcmfmac-bcm4350-firmware-asset-log.patch now guards the first-DWORD reset-vector log against a firmware blob shorter than 4 bytes. It remains logging-only.
- PATCH-TESTING.md contains the user-side apply/build procedure. Keep the candidate patches experimental until actual apply and build succeed.

### Current technical status
- The strongest confirmed Linux-side issue is not yet a radio/firmware malfunction: the 7.4 Cachy driver exports station TX/RX rates as legacy even though the firmware's version-7 structure exposes tx_rspec / rx_rspec.
- The first test therefore corrects the kernel's rate reporting and captures the associated HT negotiation IEs. If iw begins showing HT MCS/width/SGI, that will prove a reporting bug existed; it will not by itself prove a throughput improvement.
- The second test reports which assets and board identifiers Linux actually selected. It does not change firmware selection.
- The Apple macOS 7.77 payload analyzed so far is an offload-core image and cannot be substituted for the main Linux firmware. No valid newer Linux-format BCM4350 main firmware has been found yet.
- Next gate: user runs git apply --check and module build exactly as documented. Only after both pass should a separate, reversible runtime test be planned. Do not unload/reload the live Wi-Fi driver.


### Additional one-time firmware station-info diagnostic
- Patch 0001 now uses bphy_info_once() on the first successful station-rate query to log the returned STA_INFO version and length.
- When the returned structure is version 7 and long enough to contain both fields, the log also includes raw tx_rspec and rx_rspec values. Otherwise it explicitly reports that the v7 ratespec fields are unavailable.
- This is needed because the stock firmware is dated 2015 and it is not yet confirmed whether its station-info response actually reaches version 7. The log avoids guessing and does not print MAC addresses or network identifiers.
- The parser still checks the version and individual field boundary before reading either ratespec. The diagnostic log checks the end boundary of both fields before printing them.
- Patch 0001 now has 163 added lines and 4 replaced lines. Its four hunks were rechecked against the exact CachyOS source content after this edit; all hunk contexts and declared line counts match.
- This remains source-context verification only. The actual git apply --check and kernel module build are still pending on the user's machine.


### Linux-firmware 2026-11-24 reference
- An external source census, nullmoth/liberator/docs/brcmfmac-scope.md, records the Linux-firmware tag 20261124 main image brcm/brcmfmac4350c2-pcie.bin as 623304 bytes with SHA-256 423c2373faf403ce39c822312f8f4810e63f5b67ea62bfd60552af119591b115.
- The same census lists brcmfmac4350-pcie.bin as 626140 bytes, SHA-256 5691d1e0ceb70baf18efb7a0ec6cb84feb9edd2d0700c525b42930c4e7e4b845.
- This supports the current finding that the widely distributed BCM4350C2 Linux firmware is still the old 7.35.180.133 image. The report's hashes have not yet been compared against the user's locally installed decompressed blob; do not claim a match until the user runs the checksum command.
- No newer Apple-specific main firmware file was found in the checked Linux-firmware inventory. The Apple 7.77 payload from Monterey remains a separate offload image, not a Linux main firmware candidate.

### Firmware asset logging patch refined
- Patch 0002 now logs the firmware, NVRAM, CLM, and TXCAP base names as well as payload sizes, reset vector, TCM base/size, board type, antenna SKU, and OTP-valid state.
- The base names plus board/antenna metadata allow the attempted board-specific firmware filename to be reconstructed; the firmware API does not expose the original on-disk path after loading.
- This remains read-only logging and does not change firmware selection or radio operation.


## 2026-12-29 — first user-side Clang module build

### Apply and toolchain results
- The user cloned branch dev/bcm4350-investigation, copied ~/bcm4350-fix/cachyos-7.4.0-5 to a disposable cachyos-7.4.0-5-bcm4350-test tree, and successfully ran git apply --check for both candidate patches followed by git apply for both. Both patches therefore apply cleanly to the supplied source copy.
- The first external-module build used the default GCC 16.2.1 while the installed kernel build was produced by Clang 23.1.7. GCC rejected Clang-specific Kbuild flags (including -fms-anonymous-structs, -mllvm, and -fsplit-lto-unit). This was a toolchain-selection failure, not evidence of a source/patch defect.
- Re-running the build with make -C "$KDIR" M="$MODDIR" LLVM=1 LLVM_IAS=1 modules selected LLVM and compiled the preceding brcmfmac objects, including cfg80211.o from patch 0001, before stopping while compiling pcie.o.

### Confirmed patch 0002 compile defect and correction
- The compile error is in the new diagnostic call in patches/0002-brcmfmac-bcm4350-firmware-asset-log.patch, at the brcmf_pcie_setup() insertion near source line 2183: brcmf_info("BCM4350 assets: ...", ...).
- In this CachyOS source, pcie.c defines a local brcmf_err(bus, fmt, ...) macro before including debug.h. With CONFIG_BRCM_TRACING enabled, debug.h aliases brcmf_info to brcmf_err; consequently the first argument must be a struct brcmf_bus *. The string literal was incorrectly passed in that position, producing Clang's char[120] versus struct brcmf_bus * diagnostic.
- brcmf_pcie_setup(struct device *dev, ...) already obtains and initializes struct brcmf_bus *bus = dev_get_drvdata(dev); before this insertion. The correct minimal fix is therefore brcmf_info(bus, "BCM4350 assets: ...", ...). The same log call remains read-only and does not change firmware behaviour.
- The repository patch was corrected by adding bus, as the first argument. PATCH-TESTING.md was also updated to use LLVM=1 LLVM_IAS=1, matching the installed Clang-built kernel. The README now records that patch 0001's object compiled, but the complete module build remains pending.

### Current build status and next gate
- Confirmed: both patches apply to the user's source tree; LLVM Kbuild successfully compiled cfg80211.o; the first failure in pcie.o was caused by the patch 0002 logging macro invocation.
- Not yet confirmed: a complete brcmfmac.ko link, modpost success, vermagic compatibility, module signature status, or runtime behaviour. No module was installed or loaded as part of this test.
- Next step: refresh the repository clone, recreate the disposable source copy from the original unpatched cachyos-7.4.0-5, apply both updated patches, and rerun the documented LLVM build. Do not install the module or unload/reload the live Wi-Fi driver. Record any subsequent compiler/modpost error verbatim before making further changes.


## 2026-12-29 — second user-side Clang module build

### New failure: debug.c redefinition
- After updating the disposable copy and applying the corrected patches, the user reran the LLVM build. Compilation passed cfg80211.o, all PCIe/transport objects, and reached debug.o, then failed with redefinitions of brcmf_debug_create_memdump(), brcmf_debugfs_get_devdir(), and brcmf_debugfs_add_entry().
- Source inspection confirms this is caused by invoking Kbuild with M set directly to the brcmfmac subdirectory. The parent drivers/net/wireless/broadcom/brcm80211/Makefile contains subdir-ccflags-$(CONFIG_BRCMDBG) += -DDEBUG. Bypassing that parent Makefile omits -DDEBUG even though the brcmfmac Makefile still includes debug.o when CONFIG_BRCMDBG=y.
- Without -DDEBUG, brcmfmac/debug.h provides static inline stubs under #ifndef DEBUG, while debug.c also defines the real functions; this produces the observed redefinition errors. This is a standalone external-module invocation issue, not a defect in patch 0001 or patch 0002 and not evidence that the kernel source revisions differ.
- For the direct M=$MODDIR build, reproduce the parent Makefile flag by passing KCFLAGS=-DDEBUG. A clean is recommended first so no objects from the previous failed invocation are reused.

### Updated build command
- PATCH-TESTING.md now checks CONFIG_BRCMDBG and CONFIG_BRCM_TRACING, cleans the disposable external-module build directory, and runs: make -C "$KDIR" M="$MODDIR" LLVM=1 LLVM_IAS=1 KCFLAGS=-DDEBUG modules.
- The complete module link and modpost have still not succeeded; no module has been installed or loaded. The next gate is to run the corrected command and record the full output.


## 2026-12-29 — successful external module build and developer-source review

### User-side build result
- The user rebuilt the clean test copy with: make -C "$KDIR" M="$MODDIR" LLVM=1 LLVM_IAS=1 KCFLAGS=-DDEBUG modules.
- All brcmfmac objects compiled, including cfg80211.o, pcie.o, debug.o and tracepoint.o. The brcmfmac aggregate linked, the WCC/CYW/BCA companion modules compiled and linked, MODPOST completed, and BTF steps completed.
- modinfo reported the expected test-tree filename, srcversion 45A29DEC3CEC7FFD0EF1854 and vermagic 7.4.0-6-cachyos SMP preempt mod_unload. The reported grep output contained no signer field; signature state must be checked separately if module installation is later considered.
- This confirms an external-module compile/link against the currently installed kernel build tree. It does not confirm module loading, firmware operation, or runtime behaviour. The module has not been installed or loaded.

### Apple kext handling
- The user clarified that AirPortBrcmNIC is deliberately included as an analysis input for future Apple-driver reverse engineering. Preserve the root file; do not delete it. Its role is static analysis and behavioural comparison, not direct replacement of Linux brcmfmac firmware.

### Current maintainer and original BCM4350 support
- The current torvalds/linux MAINTAINERS entry for BROADCOM BRCM80211 lists Arend van Spriel as maintainer, status Supported, and directs issues to linux-wireless@vger.kernel.org, brcm80211@lists.linux.dev, and the Broadcom brcm80211 developer list.
- The original upstream BCM4350 PCIe support patch was authored by Hante Meuleman in September 2015. It was reviewed by Arend van Spriel, Franky Lin, and Pieter-Paul Giesberts; Arend and Kalle Valo signed it off. This is useful historical provenance, not evidence that those original developers remain the active day-to-day maintainers.
- The Linux Wireless maintainer guide assigns Johannes Berg to cfg80211/mac80211 and Kalle Valo to wireless drivers at the subsystem level; the driver-specific MAINTAINERS entry still names Arend.

### Useful developer references and recent work
- Linux Wireless Broadcom brcm80211 page: https://wireless.docs.kernel.org/en/latest/en/users/drivers/brcm80211.html. It describes brcmfmac as FullMAC, explains the PCIe msgbuf versus SDIO/USB BCDC protocol split, notes request_firmware() and tracepoint support, and points to the brcm80211-trace-cmd Python plugins. The linked GitHub repository was inaccessible during this review; do not assume the old plugin link is still available.
- Linux Wireless developer process: https://wireless.docs.kernel.org/en/latest/en/developers/process.html; Git guide: https://wireless.docs.kernel.org/en/latest/en/developers/documentation/git-guide.html; patch submission guide: https://wireless.docs.kernel.org/en/latest/en/developers/documentation/submittingpatches.html.
- In the checked 7.4.0-5 source, brcmfmac/tracepoint.h declares TRACE_SYSTEM brcmfmac and events brcmf_err, brcmf_dbg, brcmf_hexdump, brcmf_bcdchdr and brcmf_sdpcm_hdr. This driver has tracepoint support; a limited trace-cmd capture of brcmf_err/brcmf_dbg is a possible non-invasive diagnostic avenue. Avoid broad hexdump tracing unless the data content is understood.
- The older Linux Wireless page's FullMAC TODO list still says debugfs support is to be added, but the current source already contains debug.c and debugfs helpers. Treat that TODO text as historical/stale, not as the state of current code.
- A November 2026 upstream Apple-board quirk disables ARP/ND offload for Apple BCM4355 and BCM4364 because of throughput collapse. It deliberately does not include BCM4350; this is a useful methodology precedent for correlating macOS behaviour with chip/board identity, but not a patch to port blindly to this device.
- A September 2026 upstream change added BCM4350 to the ISO3166 country-code fallback list. This was already included in the researched CachyOS source and must not be duplicated.

### Practical code-reading map
- pcie.c: PCIe startup, chip/board setup and firmware/NVRAM/CLM/TXCAP acquisition.
- firmware.c and firmware.h: firmware request/naming and optional asset handling.
- fwil.c / fwil.h: firmware iovar/ioctl interface; useful starting point for identifying read-only status queries.
- cfg80211.c: association, cfg80211 reporting, station information and exported rates.
- tracepoint.h / tracepoint.c plus debug.h / debug.c: driver tracing and diagnostics.
- core.c: runtime feature setup including ARP/ND offloads.
- Keep new diagnostics read-only and avoid disconnect/reconnect, module reload, or unverified firmware substitution until a specific hypothesis is backed by collected evidence.


## 2026-12-29 — upstream Linux portability review

### Confirmed upstream reporting gap across supported kernel lines
- Reviewed the actual upstream/stable brcmfmac source snapshots: torvalds/linux v7.4; gregkh/linux v7.3.11, v6.18.71, v6.12.123, v6.6.166, and v6.1.196.
- In every checked fwil_types.h, struct brcmf_sta_info_le contains the version-7 tx_rspec and rx_rspec fields.
- In every checked cfg80211.c, brcmf_cfg80211_get_station() still assigns tx_rate/rx_rate to rate_info.legacy rather than decoding the v7 ratespec fields. The reporting gap is therefore present in upstream stable/mainline code, not just the CachyOS source.
- The existing source supports a portable source-patch approach: use the version and returned length before reading the ratespec fields, and retain legacy fallback for older/unsupported station-info responses.

### Patch context matrix and 6.18 compatibility adjustment
- The first hunk of patch 0001 originally anchored itself to the get_station() signature taking struct wireless_dev *wdev. Linux 6.18 uses a different signature (struct net_device *ndev), even though the helper belongs at the same point after get_station_ibss().
- The hunk was narrowed to use the end of get_station_ibss() and the next static s32 declaration as its anchor. This removes the unnecessary function-parameter dependency without changing generated C code.
- After this adjustment, all old-side hunk contexts for patches 0001 and 0002 were found verbatim in the following source snapshots: CachyOS/linux cachyos-7.4.0-5; torvalds/linux v7.4; gregkh/linux v7.3.11, v6.18.71, v6.12.123, v6.6.166, and v6.1.196.
- This was a source-context comparison using the fetched source text. It is not a substitute for git apply --check. A GitHub Actions workflow was added to run the real git apply --check command against all seven source refs.

### Universal Linux integration decision
- Do not fork brcmfmac into a CachyOS-only driver and do not distribute one supposedly universal prebuilt brcmfmac.ko. Kernel modules are built for a specific kernel ABI/configuration and may also depend on symbol versions and signing policy.
- Keep the work as source patches to the in-tree drivers/net/wireless/broadcom/brcm80211/brcmfmac implementation. This lets Arch, Debian, Fedora, Ubuntu, CachyOS and other distributions integrate the same code in their respective kernel packages when patch application and build compatibility are confirmed.
- The local KCFLAGS=-DDEBUG flag is required only because the user's test invokes M= directly on the brcmfmac subdirectory and bypasses the parent brcm80211/Makefile. It is not part of the driver patch and is not required for a normal in-tree kernel build.
- UNIVERSAL_LINUX.md now documents the integration model, compatibility targets, patch responsibilities, and distinction between source compatibility and compile/runtime validation.

### GitHub Actions compatibility matrix
- Added .github/workflows/patch-compat.yml. It checks out the patch repository and sparsely fetches only the brcmfmac directory from seven kernel source refs, then runs git apply --check for both patches.
- Matrix refs: CachyOS cachyos-7.4.0-5; upstream v7.4; stable/LTS v7.3.11, v6.18.71, v6.12.123, v6.6.166, and v6.1.196.
- The workflow is an apply-compatibility check only. It does not claim that the module has been compiled or runtime-tested on every kernel in the matrix. The only complete module compile so far is the user's 7.4.0-6-cachyos build.

### Independent BCM4350 reverse-engineering reference: OpenBCM
- Reviewed serejaishkin/OpenBCM, especially README.md, REVERSE_ENGINEERING.md, RE_FINDINGS.md, docs/FULLMAC_PLAN.md, firmware/fullmac/README.md, and itlwm/hal_bcm/D11Phy.cpp / D11Phy.hpp.
- OpenBCM supports PCI 14e4:43a3 in a macOS host-driven SoftMAC implementation. It also contains experimental FullMAC work based on Linux firmware blobs. This is a separate macOS driver project, not a Linux brcmfmac fork.
- Its reverse-engineering notes explicitly separate Apple offload/olmsg from Linux FullMAC BCDC/msgbuf transport. The notes state that Linux brcmfmac is FullMAC and does not directly program the BCM4350 AC-PHY channel registers from the host.
- OpenBCM's D11Phy.cpp and D11Phy.hpp explicitly label PHY register addresses, initialization values, channel values and RSSI logic as placeholders. Do not copy these values into Linux or treat them as measured hardware facts.
- OpenBCM documents Linux WLC ioctl/iovar constants and an escan flow, but explicitly notes that Linux dcmd/BCDC message IDs may not map to Apple dlimage/olmsg message IDs. Treat this as a possible research direction only; first validate a harmless read-only firmware query before assuming protocol equivalence.
- OpenBCM's useful value for this project is its analysis map and protocol separation, not transplanting its custom macOS driver code.

### User-supplied Apple kext policy
- The user explicitly requested that the root AirPortBrcmNIC binary remain in the repository as an analysis input. It is retained and must not be deleted or replaced. It is a host-driver executable, not a Linux firmware file.
- The Apple 7.77 dlarray finding remains unchanged: it is an offload-core image and not a drop-in brcmfmac4350c2-pcie.bin.

### Next work
1. Inspect the result of the GitHub Actions apply-check matrix and fix any real git-apply incompatibilities it finds.
2. Review the patch code for upstream-quality details and prepare separate, narrowly scoped kernel patches; do not claim upstream acceptance until submitted and reviewed.
3. Use brcmfmac tracepoints and non-disruptive reads to collect live association/ratespec/firmware evidence before any runtime change.
4. Continue comparing Apple kext routines with Linux only where transport, firmware format and data structures can be identified with confidence.


## 2026-12-29 — universal patch matrix and Apple host-driver static analysis

### Cross-version patch compatibility — confirmed
- The GitHub Actions run 52679271710 completed successfully for all seven source refs. The job for each of CachyOS cachyos-7.4.0-5, upstream Linux v7.4, stable v7.3.11, and LTS v6.18.71, v6.12.123, v6.6.166, and v6.1.196 finished with conclusion success.
- The workflow performs actual git apply --check for both original diagnostic patches and the clean upstream candidate patches/upstream/0001-brcmfmac-report-sta-info-v7-ratespec.patch.
- This proves patch application against those source refs. It does not prove a successful build or runtime operation on all of them.

### Clean upstream patch status
- The clean functional patch is separate from the diagnostic series and omits the extra association/ratespec/firmware logging. It reads STA_INFO v7 tx_rspec/rx_rspec with exact length guards and falls back to the existing legacy fields.
- The clean patch passed the seven-kernel apply-check matrix. It has not yet been compiled. The successful user-side module build was for the diagnostic patch set, not the clean upstream patch.
- Next build should use a fresh copy of the original cachyos-7.4.0-5 source and apply only patches/upstream/0001-brcmfmac-report-sta-info-v7-ratespec.patch. Do not apply it on top of diagnostic patch 0001 because they modify the same cfg80211 rate-reporting block.

### Automated Apple kext static analysis — confirmed
- The GitHub Actions workflow apple-kext-analysis.yml completed successfully for the user-supplied AirPortBrcmNIC file. It confirmed the Mach-O x86_64 kext format and SHA-256 98c3c8a4d7288bdde60c2c970d4150191b4d9ad6ef798341bb5203363e10f7cb.
- The job's artifact is apple-bcm4350-kext-analysis (artifact ID 18211495574). The committed condensed findings are in APPLE-KEXT-STATIC-ANALYSIS.md. The analysis is static only; no Apple driver code is executed.
- Symbols identified include _wlc_phy_init, _wlc_phy_chanspec_set, _wlc_phy_chanspec_shm_set, _wlc_phy_chanspec_set_acphy, _wlc_phy_chanspec_set_htphy, _wlc_phy_chanspec_set_nphy, _wlc_ratespec2wlrspec, _wlc_ratesel_init, _wlc_ratesel_pick_rate, and _wlc_ratesel_gettxrate.
- The Apple channel-set dispatcher selects PHY-specific channel routines and also updates shared-memory chanspec state. This confirms Apple implements host-side PHY/channel control for multiple PHY families.
- Apple has its own ratespec conversion and rate-selection routines. This is useful corroboration for the Broadcom ratespec fields, but the Apple rate-selection algorithm is not a direct Linux brcmfmac porting target.
- _wlc_ol_up remains a separate Apple offload path, with _bcm_olmsg_create/_bcm_olmsg_init transport setup and the previously established selection of _dlarray_4350pci. This remains distinct from the ordinary Linux brcmfmac main firmware and transport.
- Therefore the portable Linux work remains within FullMAC semantics: report firmware-supplied station rates correctly, inspect association information, and use existing firmware iovar interfaces. Do not port Apple AC-PHY/HT-PHY register sequences or rate-control routines into brcmfmac without proving a matching Linux firmware ABI and exact chip/PHY/revision applicability.

### Reproducible tooling
- scripts/analyze-apple-kext.sh now uses llvm-objdump --macho --syms (not llvm-nm --macho, which is unsupported by the Ubuntu runner's LLVM package) and stores each targeted disassembly before printing a bounded excerpt (avoiding a broken pipe from head).
- .github/workflows/apple-kext-analysis.yml installs LLVM tools, checks the kext metadata/hash, gathers relevant symbols/strings and disassembles targeted PHY/rate/offload functions, then uploads an analysis artifact with 14-day retention.
- The first run failed on llvm-nm option compatibility; that was corrected, and the rerun completed successfully.

### Universal integration status
- All current patch files pass apply checks against seven CachyOS, upstream mainline, stable and LTS source refs. CachyOS remains the only source tree on which full module compilation has been confirmed so far.
- The clean upstream ratespec patch remains uncompiled/unloaded. Do not describe the project as runtime-fixed or as a universal prebuilt module.
- The user-supplied AirPortBrcmNIC root binary remains intentionally tracked for further reverse engineering; do not delete or replace it.


## 2026-12-29 — ratespec edge-case review and VHT MCS 10/11 correction

- A deeper review of upstream net/wireless/util.c found that cfg80211_calculate_bitrate_vht() accepts VHT MCS values through 11 (the table explicitly notes MCS 9–11 as used by some devices even though they are not in the original specification). All seven compatibility-target kernels v6.1.196, v6.6.166, v6.12.123, v6.18.71, v7.3.11 and v7.4 were checked and have the same `if (rate->mcs > 11)` guard.
- The candidate decoders initially rejected VHT values above 9. That would unnecessarily discard firmware-reported MCS 10/11 and fall back to the legacy field. Both the clean upstream patch and diagnostic patch 0001 were corrected to accept values 0–11 while continuing to validate NSS in the range 1–8.
- The same upstream cfg80211 source confirms its HT bitrate calculator rejects `rate->mcs >= 32`. Therefore HT MCS 32 must not be surfaced as an ordinary RATE_INFO_FLAGS_MCS value; the candidate's `value > 31` rejection and legacy fallback are intentional.
- This correction changes one condition in each patch and does not alter patch hunk counts. The seven-source Actions matrix has been triggered again and must pass before treating the updated patch series as compatibility-verified.
- This review demonstrates why source compatibility alone is insufficient: decoder semantics must agree with the exact cfg80211 rate calculation supported across the target kernel range.


## External research update (2026-12-30)

A broader GitHub and upstream search found no separate production-ready Linux replacement for BCM4350 PCIe. Linux `brcmfmac` remains the native Linux driver. A new, useful independent implementation was found in the current OpenBSD source tree: `bwfm(4)` explicitly supports BCM4350 over PCIe. Its PCI table includes BCM4350, its chip dispatcher selects `4350c2` for chip revisions <=7, and its firmware station-info header includes v7 `tx_rspec`/`rx_rspec`. The OpenBSD rate-display path still consumes legacy `tx_rate`; it is a cross-check/reference, not a Linux patch to transplant.

New research and source conclusions are recorded in:
- [EXTERNAL-RESEARCH-2026-12.md](EXTERNAL-RESEARCH-2026-12.md)
- [CLEAN-START.md](CLEAN-START.md)

Important upstream country-code fix:
- Commit [c56821fb3eeec2a8fbf30086b85fdb836cf4e781](https://github.com/torvalds/linux/commit/c56821fb3eeec2a8fbf30086b85fdb836cf4e781) adds BCM4350 to the ISO-3166 country fallback.
- Verified present in Linux v7.4 and CachyOS ref `cachyos-7.4.0-5`.
- Verified absent in stable refs `v7.3.11` and `v6.18.71` as of 2026-12-30; an AUTOSEL backport was posted for 7.3–6.6 on 2026-12-21, but the posting alone does not establish that every stable package has received it.
- This is a regulatory/DFS visibility fix, not a direct 2.4 GHz PHY-rate or throughput fix. The upstream author's same-model Fedora 44 / Linux 7.1.12 test reported that an AP on DFS channel 116 became visible after the change.

Other leads (FreeBSD native driver, AirDrop/AWDL firmware patch, MacBook12 NVRAM override, Ubuntu-specific DMA/IOMMU regression, suspend/D3cold report, and community reports) were reviewed and classified in the external research document. None should be installed or copied into the active driver as a general speed fix.

The local working directories were deleted by the user. Therefore the next work must start from a fresh repository clone and a fresh kernel-source worktree; do not assume any previously used `~/bcm4350-fix/cachyos-7.4.0-5`, build folder, or temporary extracted macOS files still exist. The repository's root `AirPortBrcmNIC` is intentionally retained and must not be deleted or replaced.


## Workspace migration — 2026-12-30

The canonical local project root is now `~/bcm4350-fix`. The user moved the existing CachyOS source directory to `~/bcm4350-fix/cachyos-7.4.0-5`. All future Wi-Fi-fix scripts, patches, logs, reports, scratch files and backups belong inside this project root. The kernel source directory, generated reports and temporary build outputs are Git-ignored; only reviewed source changes and the sanitized diagnostic archive are published.

Use the root `./megadump.sh` as the routine collection/publish entry point. It does not compile locally. Local compilation is disabled by default.


## 2026-12-30 — correction to workspace status

A later note above said the local working directories had been deleted by the user. That was true only for an earlier point in the chat and is stale for the current workspace. The user subsequently moved the existing CachyOS source tree to ~/bcm4350-fix/cachyos-7.4.0-5. The canonical repository/workspace is ~/bcm4350-fix, and the source tree is present there as a Git-ignored directory. Do not reclone or redownload it; check the user's current filesystem state before assuming otherwise.


## 2026-12-30 — speed diagnosis, NVRAM power tables and module-loader ABI

### NVRAM rate fields

- The A1708 NVRAM snapshot contains `mcsbw202gpo=0xcc654310` and `mcsbw402gpo=0xcc654310`.
- The matching Broadcom/Cypress NVRAM naming convention describes `mcsbw202gpo` as per-rate transmit-power back-off for 2.4 GHz HT20 MCS0–MCS7, one nibble per rate in 0.5 dB steps; `mcsbw402gpo` is the analogous HT40 table. Source: Infineon AN214807, https://www.infineon.com/assets/row/public/documents/30/42/infineon-an214807-otp-programming-and-nvram-development-in-sdio-mode-applicationnotes-en.pdf
- These are transmit-power calibration fields, not an MCS allow-list or rate mask. They may affect transmit power at individual rates and therefore may influence rate adaptation indirectly, but they do not directly cap the set of supported MCS modes. Do not modify the board calibration based on this interpretation.

### FullMAC and rates

- BCM4350 over PCIe is supported by Linux `brcmfmac` FullMAC; the firmware controls association and rate selection. `brcmsmac` is not a BCM4350 PCIe alternative, and legacy Broadcom-STA `wl` support lists do not include PCI ID `14e4:43a3`.
- The current host driver's legacy STA_INFO rate fields are insufficient to establish the actual HT/VHT PHY rate. The firmware STA_INFO v7 `tx_rspec` / `rx_rspec` fields plus association IEs are the evidence target.
- For the observed association, record: band/frequency, actual channel width, MCS, NSS, encoding (legacy/HT/VHT), guard interval, TX retries/failures and application goodput in each direction. The current snapshot is 2.4 GHz channel 9 / 2452 MHz, 20 MHz width, RSSI about -33 dBm; weak signal is not the leading hypothesis, but airtime contention/rate control are not excluded.

### Module-loader rejection and new build gate

- The user's failed candidate was rejected by the Linux module loader because its `.gnu.linkonce.this_module` section size did not equal the running kernel's `sizeof(struct module)`. The rejected artifact's section was 1216 bytes. This check happens before PCI probe/firmware startup.
- `CONFIG_RANDSTRUCT_NONE=y` was observed; missing RANDSTRUCT seed/hash files are expected with randomization disabled and do not explain this error.
- The new build path now fingerprints the package-owned stock module section size, proves that an unpatched source build reproduces stock core srcversion and section size, and requires the patched module to keep the same section size. The installer independently compares candidate and stock module sizes before installing.
- Until a new ABI snapshot and CI baseline pass, do not build/install another candidate. The existing failed artifact is format 1 and must remain retired.


## 2026-12-30 — broader driver/firmware and same-model throughput research

- The correct Linux binding remains `brcmfmac` for PCI ID `14e4:43a3`; Linux Wireless does not list `brcmsmac` for this PCIe part. OpenBSD `bwfm(4)` independently supports BCM4350 2x2/11ac PCI and is a reference implementation, not a Linux driver.
- Legacy `broadcom-wl` is not a supported alternative for this exact device; a 2026 same-PCI-ID Omarchy report describes it failing to initialize and restoring Wi-Fi after removal. Do not install it for this investigation.
- Several MacBookPro14,1 / BCM4350 users independently report unexpectedly low Linux rates, but the reports are uncontrolled. Another same-model 2025 report achieved 270/90 Mbps on 5 GHz despite missing optional CLM/TXCAP and using firmware 7.35.180.133; therefore those missing assets are not a proven direct cause of low 2.4 GHz throughput.
- The user already has the C2-prefixed model-specific NVRAM symlink. This was present in the original mega-dump and confirmed by the upstream path model; do not treat it as a missing-file bug.
- The same NVRAM exists in a community MacBookPro14,1 repository, but its README refers to an Apple source filename containing C-4355/Hawaii. Keep provenance caveated; do not alter factory calibration.
- The main BCM4350 rev-5 image was introduced in 2015 and still appears unchanged as firmware 7.35.180.133 in the checked 2026 linux-firmware snapshot. A 2026-12-25 linux-firmware list message raises a CVE-2017-9417 concern for this blob; it is security context, not a throughput explanation.
- Since the user's AP is 2.4 GHz-only, absent CLM and disabled 5 GHz channels are not the leading explanation for current traffic speed.
- The actionable next measurement is valid STA_INFO v7 `tx_rspec`/`rx_rspec`, MCS/NSS/bandwidth/GI and retry/failure deltas during a controlled transfer. No rate forcing, NVRAM edits, firmware substitutions or router changes are justified yet.


## 2026-12-30 — NVRAM identity mismatch: new priority for the speed investigation

- Corrected an earlier assumption: the existing C2-prefixed model-specific NVRAM symlink is present, but its target is not verified for BCM4350.
- The exact active 5155-byte text NVRAM digest 3534748e3002b261d9a762e6193151d6d6a96afe3a15e828740af609b5be250e matches Apple's C-4355__s-C1/P-hawaii_M-YSBC_V-m__m-2.5.txt in independent T2 firmware manifests. The embedded devid=0x43dc identifies BCM4355, while the actual adapter is PCI 14e4:43a3 BCM4350.
- This establishes a source/device identity mismatch, not a proven throughput cause. Older text that called this “Apple MacBookPro14,1 BCM4350 NVRAM” is superseded.
- Independent MacBookPro14,1 recovery-image research reports no Apple C-4350__s-C2 extra Wi-Fi file set for this non-T2 model. No correct Apple-extracted A1708 BCM4350 NVRAM has yet been located.
- Linux brcmfmac uses a found .txt file and copies the parsed buffer to device TCM; if no file is found, the optional NVRAM request may complete without a text buffer. The checked host PCIe code does not parse BCM4350 OTP; whether firmware itself reads OTP remains unverified.
- A MacBook12 BCM4350 project recommends a minimal country/regrev text based on OTP data, but its board is different; do not copy it to A1708.
- Next experiment: read-only audit first, then a reversible A/B test with no custom .txt file and the exact same 2.4 GHz test conditions. Keep a restorable copy and check that neither model-specific nor generic fallback .txt remains during the no-file phase. Measure actual STA_INFO v7 PHY rate and retries, not only the old iw legacy-rate display.
