# Apple AirPortBrcmNIC — static-analysis findings

**Input:** user-supplied `AirPortBrcmNIC` at the repository root.
**SHA-256:** `98c3c8a4d7288bdde60c2c970d4150191b4d9ad6ef798341bb5203363e10f7cb`.
**Format:** Mach-O 64-bit x86_64 kext bundle.
**Analysis:** reproducible GitHub Actions job using LLVM Mach-O tools.

## Purpose and limits

This report records symbol discovery and control-flow observations from the Apple host driver. It does not publish the binary's code or reproduce extended disassembly. Names and addresses are navigation aids for further analysis, not a Linux ABI or a firmware specification.

The Apple kext is retained in this repository at the user's request. It is an Apple host-side driver executable, not a Linux brcmfmac firmware file.

## Confirmed symbols

| Symbol | Address | Significance |
|---|---:|---|
| `_wlc_ol_up` | `0x73380` | Starts Apple's offload subsystem |
| `_wlc_ol_msg_receive` | `0x75c60` | Receives messages through Apple's offload transport |
| `_wlc_ol_msg_send` | `0x768a2` | Sends messages through Apple's offload transport |
| `_wlc_phy_init` | `0x22076c` | General PHY initialization dispatcher |
| `_wlc_phy_chanspec_set` | `0x224699` | General channel/chanspec transition dispatcher |
| `_wlc_phy_chanspec_shm_set` | `0x220bcb` | Updates channel information through shared memory |
| `_wlc_phy_chanspec_set_acphy` | `0x1b2dc8` | AC-PHY-specific channel transition implementation |
| `_wlc_phy_chanspec_set_htphy` | `0x9ea07` | HT-PHY-specific channel transition implementation |
| `_wlc_phy_chanspec_set_nphy` | `0x24ab5c` | N-PHY-specific channel transition implementation |
| `_wlc_phy_init_acphy` | `0x21812b` | AC-PHY initialization |
| `_wlc_ratespec2wlrspec` | `0x129904` | Converts Broadcom ratespec representation |
| `_wlc_ratesel_init` | `0x295737` | Initializes Apple's rate-selection state |
| `_wlc_ratesel_pick_rate` | `0x297396` | Selects a transmission rate |
| `_wlc_ratesel_gettxrate` | `0x298cc9` | Retrieves/updates transmit-rate state |
| `_wlc_ratesel_upd_txs_ampdu` | `0x286d0` | Updates rate-selection state from AMPDU TX status |

## What the call paths establish

### Apple PHY/channel path

`_wlc_phy_chanspec_set` is a dispatcher. The symbol table contains separate implementations for AC-PHY, HT-PHY and N-PHY, along with a shared-memory chanspec helper and PHY-specific initialization routines. The AC-PHY implementation performs chip/PHY-specific channel-transition work rather than simply changing a generic Linux netdevice field.

This is evidence that Apple's host driver contains substantial PHY/channel-management logic. It is not evidence that any particular register value is safe to copy. Register tables, offsets and revision-specific sequences must remain tied to their exact PHY/radio revision and board calibration.

### Apple offload path

`_wlc_ol_up` is separate from the ordinary PHY/channel path. The earlier disassembly review showed that it initializes Apple's `olmsg` transport and selects `_dlarray_4350pci` as an offload-core image for the relevant Broadcom core-ID branch. This is not the Linux brcmfmac main firmware download protocol.

Consequently, do not rename or install the Apple 7.77 offload array as `brcmfmac4350c2-pcie.bin`. The prior test crashed the Linux driver and must not be repeated.

### Rate-spec and rate-selection path

The kext contains both `_wlc_ratespec2wlrspec` and a collection of `_wlc_ratesel_*` routines. This confirms that Apple's host driver has its own rate-selection implementation and a conversion path for Broadcom ratespecs.

The conversion routine distinguishes HT and VHT encodings and processes the bandwidth field. This independently supports the broad HT/VHT ratespec interpretation used by the Linux diagnostic work. The Linux decoder must use Broadcom's published `WL_RSPEC_ENCODING_MASK=0x03000000`, with HT `0x01000000` and VHT `0x02000000`. The earlier `0x07000000` mask in the clean upstream candidate was incorrect and has been corrected. The field definitions are also present in Broadcom's public `wlioctl_defs.h`: https://android.googlesource.com/kernel/common/+/bcmdhd-3.10/drivers/net/wireless/bcmdhd/include/devctrl_if/wlioctl_defs.h.

The presence of Apple's host rate-selection routines does **not** mean those algorithms should be transplanted into `brcmfmac`. Linux brcmfmac is FullMAC: its firmware owns the radio's rate-control decisions, while the host driver reports firmware-provided station information.

## Consequences for the Linux project

1. Keep the clean upstream patch limited to accurately translating STA_INFO v7 `tx_rspec` / `rx_rspec` into Linux `rate_info`.
2. Keep association and firmware-asset logging in separate diagnostic patches.
3. Do not copy Apple PHY register tables, channel-switch sequences, offload protocol messages or firmware containers into Linux without proving the target firmware and hardware interface are the same.
4. Use this kext to trace board selection, PHY type/revision dispatch, calibration/NVRAM handling and Apple-specific workarounds. Only port a behaviour when it can be matched to the same BCM4350 revision and Linux's FullMAC firmware interface.

## Reproducibility

The analysis is generated by `.github/workflows/apple-kext-analysis.yml` using `scripts/analyze-apple-kext.sh`. The workflow uploads an `apple-bcm4350-kext-analysis` artifact for 14 days. The report intentionally records function names, addresses and high-level findings, not a copy of the binary's implementation.

**Current limitation:** this is symbol-level and targeted disassembly analysis. The exact BCM4350/5 PHY type and revision-to-function-table mapping still needs to be tied to the MacBookPro14,1 device data and the live Linux chip information before any PHY-specific behaviour is considered for porting.
