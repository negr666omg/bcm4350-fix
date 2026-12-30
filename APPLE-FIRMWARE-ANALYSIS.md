# Apple BCM4350 firmware / driver analysis

**Target:** MacBookPro14,1 / PCI device 14e4:43a3  
**Source binary examined:** macOS Monterey AirPortBrcmNIC Mach-O kext  
**Analysis date:** 2026-12-29

## Executive conclusion

The Apple image named 4350pci-bmac/err-assert-ag-nodis-aoe-ndoe-sr (version 7.77.0.0) is selected by Apple's offload startup routine, _wlc_ol_up. It is not the normal firmware image corresponding to Linux brcmfmac4350c2-pcie.bin.

Apple's kext also contains separate D11 microcode arrays selected by _wlc_ucode_download() according to PHY revision and passed to _wlc_ucode_write(). This is a different architecture from Linux brcmfmac, where the firmware binary is an ARM/dongle image downloaded to TCM and started using its reset vector.

Therefore:
- Do not install Apple_BCM4350_7.77.0.0_dlarray.bin as brcmfmac4350c2-pcie.bin.
- Do not use the image as a firmware update candidate without reverse-engineering the Apple offload loader and proving an equivalent Linux interface.
- The previous driver crash is consistent with the image being a different type of executable, not proof that the Apple kext itself is broken.
- Useful Apple-derived information remains the device support table, calibration/NVRAM, regulatory/CLM handling, and possible offload-specific capabilities. Those can be investigated independently.

## 1. Kext and target support

The inspected executable is a 64-bit x86_64 Mach-O kext:
- AirPortBrcmNIC
- SHA-256: 98c3c8a4d7288bdde60c2c970d4150191b4d9ad6ef798341bb5203363e10f7cb
- Info.plist matches PCI ID pci14e4,43a3.
- Bundle metadata observed: version 14.0 / 1400.1.1, macOS 12.7.

The kext contains extensive Broadcom WLAN host-driver code, including D11 microcode loaders, PHY setup, regulatory/CLM code, and low-power/offload support.

## 2. _dlarray_4350pci is selected by the offload loader

Symbol locations reported by llvm-objdump --macho --syms:
- _dlarray_4350pci: 0x5eb640
- _dlimagename_4350pci: 0x5eb5e0
- _dlimagever_4350pci: 0x5eb60d
- _dlimagedate_4350pci: 0x5eb620
- _dlimagetag_4350pci: 0x5eb634
- _active_cons_4350pci: 0x5eb63c

Metadata:
- Image name: 4350pci-bmac/err-assert-ag-nodis-aoe-ndoe-sr
- Version: 7.77.0.0
- Date: 2019/11/26 14:50:24
- Tag: Chdah^

### Disassembly evidence: _wlc_ol_up

_wlc_ol_up starts at 0x73380. It:
1. Checks whether the interface is in AP mode; if so, it does not enable offloads.
2. Sets up the offload message/state structures and halts the offload ARM core.
3. Reads a Broadcom core/chip identifier.
4. For identifier 0x4350 (and related 0x4352 / 0x4354 cases), it selects _dlarray_4350pci.
5. Sets the image length to 0x96754 bytes (616276 decimal).
6. Copies the selected image into the offload image region and proceeds with offload-core setup.

The relevant instructions around 0x735b5–0x736a5 compare the core identifier and load the _dlarray_4350pci pointer/length. The routine containing this selection is explicitly named _wlc_ol_up; its surrounding function family includes wlc_ol_enable, wlc_ol_wowl_enable_start, wlc_ol_wowl_enable_complete, and other wlc_ol_* offload functions.

The extracted symbol span used in the previous experiment was 616288 bytes (0x96760). That span is 12 bytes larger than the transfer length 0x96754 selected by _wlc_ol_up. Treat the symbol-span extraction as an analysis artefact, not as the exact downloadable firmware file.

## 3. Apple's normal D11 microcode path is separate

_wlc_ucode_download starts at 0xf9277. Disassembly shows that it:
- Selects among _d11ucode* arrays based on the PHY revision and core revision.
- Uses separate arrays for normal and P2P microcode variants.
- Calls _wlc_ucode_write() with the chosen D11 microcode buffer and its size.

It does not select _dlarray_4350pci as the ordinary D11 microcode image. The latter is selected in _wlc_ol_up, the offload path.

This distinction matters:
- Apple's macOS kext is a host-side driver with its own D11 microcode assets and code to program the WLAN cores.
- Linux brcmfmac uses a firmware/dongle architecture. Its PCIe loader copies the .bin image into TCM at the chip's RAM base and interprets the first little-endian DWORD as the reset vector.
- A raw Apple kext array is consequently not interchangeable with the Linux .bin format.

## 4. Why the previous raw-image test crashed

Linux brcmfmac PCIe setup in the matching CachyOS source:
- Calls brcmf_chip_get_raminfo().
- Adjusts RAM size from the Linux firmware's RAMS header if present.
- Copies the firmware file to devinfo->ci->rambase.
- Reads its first DWORD with get_unaligned_le32(fw->data) and uses that as the reset vector when leaving download state.

The extracted Apple array begins with bytes 80 f1 3e b8, interpreted as little-endian 0xb83ef180. This is not a plausible BCM4350 TCM reset-vector address. The Apple image is selected for the offload core and has its own download/start protocol.

The user previously placed this array at:
 /usr/lib/firmware/updates/brcm/brcmfmac4350c2-pcie.bin

The driver crashed on load. The override was removed and stock Linux firmware restored. Do not repeat this experiment.

## 5. CLM and TXCAP observations

The kext contains strings and symbols for:
- CLM DATA
- clmload, clmload_status
- txcapload, txcapload_status
- txcapver, txcapconfig, txcapstate
- ClmImport: 1.40.3

Symbols:
- _clm_header at 0x573750, 120 bytes.
- _clm_data at 0x5737c8, a 384-byte table of pointers to multiple tables/structures.

The header begins with CLM DATA; its strings include version 8.6.14.Olympic, database version 1.40.2, and importer ClmImport: 1.40.3.

_clm_data points to structures elsewhere in the Mach-O. It is not demonstrated to be a stand-alone .clm_blob. The previous Apple_BCM4350_CLM_reference_dump.zip contains reference dumps and address maps only. It is not a Linux-compatible CLM file.

Monterey's /usr/share/firmware/wifi directory did not contain a standalone C-4350 Wi-Fi firmware directory or BCM4350 CLM .clmb file. The BCM4350-Updater.hex and BCM4350-MiniDriver-uart.hex files under the Bluetooth firmware directory are Bluetooth firmware, not Wi-Fi firmware.

## 6. What remains useful to port or compare

Potentially useful, separately testable information:
- MacBookPro14,1 NVRAM/calibration values and the exact way Linux chooses the model-specific .txt.
- Board type, antenna SKU, OTP parsing, and Apple-specific firmware lookup paths.
- Country-code/regulatory fallback behaviour.
- HT/VHT capabilities and station rates reported by the firmware.
- Any Apple-only hardware workarounds that can be correlated with the BCM4350 revision.

Not presently a safe porting target:
- _dlarray_4350pci as a replacement for the Linux main firmware.
- Raw _clm_data pointer table as a replacement .clm_blob.
- Apple's complete host-side AirPortBrcmNIC kext as a Linux driver.

## 7. Reproduction commands

With the original macOS kext available locally (do not upload it publicly):

    llvm-objdump --macho --syms AirPortBrcmNIC | grep -Ei '4350|dlarray|wlc_ol_up|wlc_ucode_download'
    llvm-objdump --macho --disassemble --dis-symname _wlc_ol_up AirPortBrcmNIC
    llvm-objdump --macho --disassemble --dis-symname _wlc_ucode_download AirPortBrcmNIC

Do not commit the kext or extracted Apple firmware payloads to this public repository.
