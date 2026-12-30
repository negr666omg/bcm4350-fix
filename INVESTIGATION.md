# BCM4350 Wi-Fi investigation log

Last consolidated: 2026-12-30
Repository branch: `dev/bcm4350-investigation`
Target: Apple MacBookPro14,1 / Broadcom BCM4350 on CachyOS.

> Scope note: this is a consolidated record of the diagnostic output and test results still available in the conversation context. It preserves exact kernel log lines where available and distinguishes observations from hypotheses. It is not a verbatim archive of every earlier terminal paste; older raw outputs that are no longer present in the conversation cannot be reconstructed safely. Append future raw outputs under the dated entries below.

## 1. Hardware and software

- Laptop model: `MacBookPro14,1`.
- Wi-Fi PCI ID: Broadcom `14e4:43a3`; subsystem `106b:0170` (BCM4350).
- Kernel at latest recorded checks: `7.4.0-6-cachyos`.
- Build headers: `/usr/lib/modules/7.4.0-6-cachyos/build`.
- Existing CachyOS source tree (do not redownload): `~/bcm4350-fix/cachyos-7.4.0-5`.
- Driver source: `drivers/net/wireless/broadcom/brcm80211/brcmfmac/cfg80211.c`.
- Firmware selected: `brcm/brcmfmac4350c2-pcie.bin.zst` (WCC path).
- Firmware reported version: `7.35.180.133`; firmware date Nov 26 2015; FWID `01-c45b39d6`.

## 2. Access point and observed radio state

- Router: <REDACTED-SSID>, model KN-1112; only 2.4 GHz is available.
- BSSID/SSID details are intentionally not copied here.
- Recorded channel: 9, center frequency 2452 MHz.
- Recorded signal: approximately -43 dBm (strong signal).
- AP scan showed HT20/HT40, SGI20/SGI40 and WMM; AP advertised MCS 0–15 and 32.
- AP HT Operation element showed secondary-channel offset above.
- Recorded channel utilization: 109/255 (about 43%).
- Local `iw phy` showed 2.4 GHz HT20/HT40, MCS 0–15, two spatial streams.
- Regulatory output included 2402–2482 MHz with 40 MHz allowed.
- These scan/PHY capabilities do **not** prove that this client actually associated at HT40 or with two streams. Association IEs and actual rates are still needed.

## 3. Throughput and rate observations

- Reported speed test: approximately 3.5 Mbit/s download and 7 Mbit/s upload.
- During download, `iw` was seen showing RX 6 Mbit/s / TX 18 Mbit/s. These values came from the stock brcmfmac reporting path and are not yet reliable proof that the PHY negotiated legacy rates.
- RSSI around -43 dBm makes simple weak-signal attenuation an unlikely explanation, but does not rule out interference, retransmissions, coexistence or driver/firmware problems.
- The 2.4 GHz channel is busy enough to warrant checking interference/retries, but channel utilization alone does not establish the root cause.

## 4. Tests already attempted

Recorded as tried, with no meaningful improvement:
- Bluetooth disabled.
- `iw dev wlan0 set power_save off`.
- Firmware/NVRAM roaming setting `roamoff=1` was already present.
- Do not repeat these tests unless a later result gives a specific reason.

No router configuration changes are part of this investigation. Do not spend time on VPN/TUN/routing as an explanation for the Wi-Fi PHY rate.

## 5. NVRAM facts recorded

Firmware NVRAM file:
`/usr/lib/firmware/brcm/brcmfmac4350-pcie.Apple Inc.-MacBookPro14,1.txt`

Relevant values:
- `boardtype=0x0843`
- `boardrev=0x1250`
- `sromrev=17`
- `rxchain=3`
- `txchain=3`
- `aa2g=3`
- `mcsbw202gpo=0xcc654310`
- `mcsbw402gpo=0xcc654310`
- `roamoff=1`

Missing optional keys such as `nmode` do not by themselves prove that 802.11n is disabled. Do not add speculative NVRAM keys (`mimo_bw_cap`, `nmode`, etc.) without evidence.

## 6. Driver reporting issue and source state

### Stock driver limitation

The stock brcmfmac path exports `sta_info_le.tx_rate` and `rx_rate` as legacy rates and does not decode the STA_INFO v7 `tx_rspec` / `rx_rspec` fields. Thus the old `iw` 6/18 Mbit/s readings may be a reporting artifact, not the actual negotiated PHY rates.

### Existing source tree

The current local source already contains:
- `BRCMF_RSPEC_ENCODING_MASK 0x03000000`.
- `brcmf_rspec_to_rate_info()`.
- `brcmf_sta_info_get_rate()`.
- TX/RX calls from `brcmf_cfg80211_get_station()` with fallback to legacy rates.

The user-provided source excerpt confirms these exact symbols and shows the decoder is already wired into `get_station()`.

The following helper is **absent** from the current source:
- `brcmf_log_assoc_ht_ies()`.

The calls that log association request/response HT IEs are also absent.

### Source tree / patch handling

- Source directory: `~/bcm4350-fix/cachyos-7.4.0-5`.
- It is an unpacked source tree, not a Git checkout.
- `git apply --reverse --check` was attempted against both the clean upstream rate patch and the combined diagnostic patch. Both checks failed at `cfg80211.c:3177`; this is consistent with the rate decoder already being present in a different form. Do not reverse or reapply the combined patch.
- The combined patch at commit `e04cd87c3c830d583916f80e9b7ae342a1da3b5f` contains both the decoder and association diagnostics; it is **not** safe to apply wholesale to the present tree.
- A separate association-only patch is stored alongside this log as `patches/0002-brcmfmac-assoc-ht-ies-diagnostics.patch`. It is intended to add only logging to `brcmf_get_assoc_ies()`; it does not modify rates, channel selection, association behavior or firmware state. Validate it with `git apply --check` before applying.

## 7. Module versions and installation status

Latest recorded metadata:

| Module | Location / srcversion | State |
|---|---|---|
| Installed `brcmfmac` | `/lib/modules/7.4.0-6-cachyos/kernel/drivers/net/wireless/broadcom/brcm80211/brcmfmac/brcmfmac.ko.zst`; srcversion `099C962907CEF43231D3E4D` | Stock installed module |
| Installed `brcmfmac_wcc` | `.../brcmfmac/wcc/brcmfmac-wcc.ko.zst`; srcversion `48FEB72B5C763DD2CF59B61` | Matches built WCC module |
| Previously built custom `brcmfmac.ko` | srcversion `70542A08A58122A28025887` | Built, not the installed stock module |
| Previously built custom `brcmfmac-wcc.ko` | srcversion `48FEB72B5C763DD2CF59B61` | Same srcversion as installed WCC |

Both previously built modules had vermagic:
`7.4.0-6-cachyos SMP preempt mod_unload`.

Do not infer the currently loaded module solely from a file on disk. Reconfirm loaded/installed paths and srcversions before any further module experiment.

## 8. Exact kernel errors captured from the earlier custom-driver boot

The following lines were present:

```text
brcmf_msgbuf_query_dcmd: Timeout on response for query command
brcmf_p2p_set_firmware: failed to update device address ret -5
brcmf_p2p_create_p2pdev: set p2p_disc error
brcmf_cfg80211_add_iface: add iface p2p-dev-wlan0 type 10 failed: err=-5
brcmf_vif_set_mgmt_ie ... -5
brcmf_cfg80211_scan: scan error (-5)
```

Interpretation:
- Firmware command timeout and subsequent P2P/scan errors were observed during the custom-driver test.
- No evidence currently proves the rate decoder caused these errors.
- No evidence currently proves WCC module mismatch caused them: the installed WCC and previously built WCC had the same srcversion `48FEB72B5C763DD2CF59B61`.
- These errors are a reason not to blindly reinstall/reboot with another custom module. First validate source changes and identify a low-risk test plan.

## 9. What is known versus not yet known

Known:
- Signal was strong at the time of measurement.
- The AP is 2.4 GHz only and on channel 9.
- Client hardware/PHY advertises HT20/HT40 and two streams.
- Stock driver's legacy rate reporting may be misleading.
- The current source decodes STA_INFO v7 ratespec; association IE logging is missing.
- Bluetooth-off and power-save-off tests did not improve throughput.
- A prior custom-driver boot logged firmware command timeouts.

Not yet known:
- Actual negotiated TX/RX MCS, NSS, bandwidth and GI.
- Whether the station's association request and AP response both contain HT Capabilities and what HT Operation the AP selected for this association.
- Retry/failure counters during sustained traffic.
- Whether low throughput is due to 2.4 GHz airtime/interference, a negotiated low PHY rate, retries, firmware/driver behavior, or a separate bottleneck.

## 10. Next diagnostic sequence (do not skip ahead)

1. Apply only the association-IE diagnostics patch after a successful `git apply --check` against the existing source tree. Do not apply the combined patch.
2. Build the module, but do not install it or reboot automatically.
3. Before any runtime test, record the currently loaded module path/srcversion and the current station state.
4. Obtain from a single association:
   - association request and response HT Capabilities;
   - HT Operation primary channel, secondary offset and width;
   - real `iw dev wlan0 station dump` TX/RX rates after the STA_INFO v7 decoder is actually running;
   - TX retries, TX failed and RX drop counters before and after a controlled throughput test.
5. Only after these data are reviewed should a driver reload/reboot be considered. Do not repeat Bluetooth-off or power-save-off tests.

## 11. Append-only raw log

Add future entries with timestamp, exact command, and complete unedited output. Keep interpretations in a separate paragraph below each raw block.



## 12. New live snapshot — 2026-12-30

Command set: loaded/installed module check, `iw dev wlan0 link`, `iw dev wlan0 station dump`, `iw dev wlan0 survey dump`, nearby BSS scan.

### Driver identity

```text
7.4.0-6-cachyos
loaded brcmfmac srcversion: 099C962907CEF43231D3E4D
installed brcmfmac path:
/lib/modules/7.4.0-6-cachyos/kernel/drivers/net/wireless/broadcom/brcm80211/brcmfmac/brcmfmac.ko.zst
installed brcmfmac srcversion: 099C962907CEF43231D3E4D
```

Conclusion: the running module is the stock installed module, not the rebuilt source containing STA_INFO v7 decoder or association-IE diagnostics.

### Current association

```text
Connected to <REDACTED-BSSID> (on wlan0)
SSID: <REDACTED-SSID>
freq: 2452.0
RX: 135461962 bytes (160108 packets)
TX: 51700798 bytes (64447 packets)
signal: -42 dBm
rx bitrate: 6.0 MBit/s
tx bitrate: 18.0 MBit/s
bss flags: short-slot-time
dtim period: 1
beacon int: 100

Station <REDACTED-BSSID> (on wlan0)
authorized: yes
authenticated: yes
associated: yes
WMM/WME: yes
inactive time: 0 ms
rx bytes: 135461962
rx packets: 160108
tx bytes: 51700798
tx packets: 64447
tx failed: 0
signal: -42 dBm
tx bitrate: 18.0 MBit/s
rx bitrate: 6.0 MBit/s
DTIM period: 1
beacon interval: 100
short slot time: yes
connected time: 4178 seconds
```

Important: these 6/18 Mbit/s figures are still from stock brcmfmac and may be the legacy-only reporting defect documented above. The station dump did not expose TX retries in this snapshot; tx_failed was 0.

### Survey

`iw dev wlan0 survey dump` returned no output. No channel busy/noise counters were supplied by the current driver in this command.

### Nearby BSS snapshot

```text
BSS <REDACTED-BSSID>(on wlan0) -- associated
    freq: 2452.0
    signal: -41.00 dBm
    SSID: <REDACTED-SSID>
    HT operation:
BSS 14:c2:4d:18:41:51(on wlan0)
    freq: 2422.0
    signal: -68.00 dBm
    SSID: MTS_HOME_1CE0
    HT operation:
BSS 38:6b:1c:8d:78:12(on wlan0)
    freq: 2427.0
    signal: -47.00 dBm
    SSID: MERCUSYS_7813
    HT operation:
BSS f8:f0:82:b3:48:fb(on wlan0)
    freq: 2422.0
    signal: -54.00 dBm
    SSID: SNR-CPE-48F9
    HT operation:
BSS 00:eb:d8:50:b3:97(on wlan0)
    freq: 2422.0
    signal: -81.00 dBm
    SSID: MERCUSYS_B397
    HT operation:
BSS b4:ef:30:0d:ea:5f(on wlan0)
    freq: 2432.0
    signal: -53.00 dBm
    SSID: MTS_HOME_3980
BSS b4:ef:30:0d:f3:5e(on wlan0)
    freq: 2432.0
    signal: -53.00 dBm
BSS 70:f8:2b:2a:95:f8(on wlan0)
    freq: 2437.0
    signal: -66.00 dBm
    SSID: oso25
BSS e4:18:6b:1f:d7:04(on wlan0)
    freq: 2447.0
    signal: -63.00 dBm
    SSID: Net
BSS e6:18:6b:1f:d7:04(on wlan0)
    freq: 2447.0
    signal: -62.00 dBm
    SSID: net-cam
BSS 52:ff:20:fb:15:b4(on wlan0)
    freq: 2452.0
    signal: -57.00 dBm
BSS 50:ff:20:fb:15:b4(on wlan0)
    freq: 2452.0
    signal: -61.00 dBm
    SSID: 584
```

Interpretation:
- The client is associated on channel 9 / 2452 MHz, RSSI around -42 dBm.
- At least several neighboring BSSs are strong (about -47 to -57 dBm) on 2427, 2432, and 2452 MHz, with further networks on 2422, 2437, and 2447 MHz.
- This is a crowded, overlapping 2.4 GHz RF environment and makes airtime contention / adjacent-channel interference a leading hypothesis. It is not yet a proven root cause: scan results do not reveal actual airtime use, retry rate, or whether the AP uses 20/40 MHz at the moment.
- The grep-filtered scan output showed the `HT operation:` header but omitted its following detail lines, so negotiated channel width/secondary offset for each BSS are still unknown.

### Next diagnostic checkpoint

- Association-only diagnostics patch `0002-brcmfmac-assoc-ht-ies-diagnostics.patch` was pulled and `git apply --check` plus `git apply` completed without error against the existing source tree. No build/install was performed by this command sequence.
- Before any custom module is loaded, obtain full (not grep-truncated) HT Capabilities/HT Operation details for the associated AP, compile the patched source, and review loaded-module risk. Keep the existing stock module active until a deliberate, reversible test is planned.


## 13. Full associated-AP scan dump — 2026-12-30

Source: user-provided unfiltered output of `sudo iw dev wlan0 scan dump` for the associated BSSID.

```text
BSS <REDACTED-BSSID>(on wlan0) -- associated
    last seen: 4193.110s [boottime]
    TSF: 0 usec (0d, 00:00:00)
    freq: 2452.0
    beacon interval: 100 TUs
    capability: ESS Privacy ShortSlotTime APSD (0x0c11)
    signal: -41.00 dBm
    last seen: 580277 ms ago
    SSID: <REDACTED-SSID>
    Supported rates: 1.0* 2.0* 5.5* 11.0* 9.0 18.0 36.0 54.0
    DS Parameter set: channel 9
    Extended supported rates: 6.0 12.0 24.0 48.0
    Country: RU Environment: Indoor/Outdoor
        Channels [1 - 13] @ 20 dBm
    TIM: DTIM Count 0 DTIM Period 1 Bitmap Control 0x0 Bitmap[0] 0x0
    RSN: Version 1; CCMP group/pairwise; PSK
    WPS: Version 1.0; configured; AP setup locked
    ERP: Barker_Preamble_Mode
    HT capabilities:
        Capabilities: 0x11ee
            HT20/HT40
            SM Power Save disabled
            RX HT20 SGI
            RX HT40 SGI
            TX STBC
            RX STBC 1-stream
            Max AMSDU length: 3839 bytes
            DSSS/CCK HT40
        Maximum RX AMPDU length 65535 bytes (exponent: 0x003)
        Minimum RX AMPDU time spacing: 4 usec (0x05)
        HT RX MCS rate indexes supported: 0-15, 32
        HT TX MCS rate indexes are undefined
    HT operation:
        primary channel: 9
        secondary channel offset: above
        STA channel width: any
        RIFS: 0
        HT protection: no
        non-GF present: 1
        OBSS non-GF present: 0
        dual beacon: 0
        dual CTS protection: 0
        STBC beacon: 0
        L-SIG TXOP Prot: 0
        PCO active: 0
        PCO phase: 0
    WMM: Parameter version 1; u-APSD
        BE: CW 15-1023, AIFSN 3
        BK: CW 15-1023, AIFSN 7
        VI: CW 7-15, AIFSN 2, TXOP 3008 usec
        VO: CW 3-7, AIFSN 2, TXOP 1504 usec
    BSS Load:
        station count: 4
        channel utilisation: 90/255
        available admission capacity: 31250 [*32us]
```

### Interpretation

- AP advertises HT20/HT40 and HT Operation on primary channel 9 with secondary channel above (channel 13). Thus the AP's beacon advertises a 40 MHz-capable HT configuration; it does not prove this client negotiated 40 MHz.
- AP advertises RX MCS 0–15, consistent with two spatial streams being supported by the AP for reception. Client `iw phy` previously showed HT MCS 0–15 too; actual negotiated NSS/MCS remains unknown until reading station v7 ratespec or association frames.
- WMM is present, so the common HT prerequisite of WMM is not visibly missing from this AP beacon.
- BSS Load channel utilization is 90/255 ≈ 35.3%, with 4 associated stations. This is the AP's reported channel-utilization snapshot, not an independent measurement of all neighboring-network airtime.
- The AP's 40 MHz secondary channel overlaps a broad portion of the already crowded 2.4 GHz band. This supports RF contention/overlap as a plausible contributor, but does not yet prove it is the throughput bottleneck.
- The beacon's Supported Rates include legacy rates; that is normal and does not mean an associated client is limited to legacy mode.
- Need still inspect the client's association request and AP association response HT IEs. If request has no HT Capabilities, investigate client driver/firmware association setup. If both contain HT and AP Operation says 40 MHz, the v7 ratespec will distinguish negotiated 20/40 MHz and MCS/NSS.


## 14. External-module build failure — 2026-12-30

The user ran:

```bash
KVER=$(uname -r)
KDIR="/usr/lib/modules/$KVER/build"
SRC="$HOME/bcm4350-fix/cachyos-7.4.0-5/drivers/net/wireless/broadcom/brcm80211/brcmfmac"
make -C "$KDIR" M="$SRC" modules -j"$(nproc)"
```

Patch presence was confirmed:
```text
6583:static void brcmf_log_assoc_ht_ies(const char *frame, const u8 *ies,
6705: brcmf_log_assoc_ht_ies("request", ...)
6707: brcmf_log_assoc_ht_ies("response", ...)
```

Kernel config:
```text
CONFIG_BRCMUTIL=m
CONFIG_BRCMFMAC=m
CONFIG_BRCMFMAC_PROTO_BCDC=y
CONFIG_BRCMFMAC_PROTO_MSGBUF=y
CONFIG_BRCMFMAC_SDIO=y
CONFIG_BRCMFMAC_USB=y
CONFIG_BRCMFMAC_PCIE=y
```

Build output identifies kernel compiler as:
`clang version 23.1.7`

But the external module command selected:
`gcc (GCC) 16.2.1 20261122`

GCC rejected the kernel's Clang-specific flags, including:
`-fms-anonymous-structs`, `-mstack-alignment=8`, `-mretpoline-external-thunk`, `-fexperimental-late-parse-attributes`, `-mllvm`, `-fsplit-lto-unit`, `-fdebug-info-for-profiling`, and `-improved-fs-discriminator=true`.

Exact first errors:
```text
warning: the compiler differs from the one used to build the kernel
the kernel was built by: clang version 23.1.7
You are using: gcc (GCC) 16.2.1 20261122
gcc: error: unrecognized command-line option '-fms-anonymous-structs'
gcc: error: unrecognized command-line option '-mstack-alignment=8'
gcc: error: unrecognized command-line option '-mretpoline-external-thunk'
gcc: error: unrecognized command-line option '-fexperimental-late-parse-attributes'
gcc: error: unrecognized command-line option '-mllvm'
gcc: error: unrecognized command-line option '-fsplit-lto-unit'
gcc: error: unrecognized command-line option '-fdebug-info-for-profiling'
gcc: error: unrecognized command-line option '-improved-fs-discriminator=true'
```

Conclusion:
- This is a toolchain-selection failure, not a C compilation diagnostic and not evidence of a source/patch defect.
- No module was produced by this failed invocation; no install, module replacement, reload or reboot was performed.
- Next: inspect the available Clang/LLVM executable names and versions. Kernel build used Clang 23.1.7. Use Kbuild's documented `LLVM=1` or versioned `LLVM=-23` only after confirming the corresponding Clang and LLVM utilities are present and in PATH. Do not retry with GCC or install any module yet.
- Kernel documentation for external Kbuild LLVM selection: `make LLVM=1`; version suffix supported via `LLVM=-23`. See https://www.kernel.org/doc/html/next/kbuild/llvm.html.


## 15. LLVM toolchain availability — 2026-12-30

User checked the host toolchain. Results:

```text
clang:       /usr/bin/clang
clang-23:    /usr/bin/clang-23
clang++:     /usr/bin/clang++
clang++-23:  not found

ld.lld:      /usr/bin/ld.lld
ld.lld-23:   not found
llvm-ar:     /usr/bin/llvm-ar
llvm-nm:     /usr/bin/llvm-nm
llvm-objcopy: /usr/bin/llvm-objcopy
llvm-objdump: /usr/bin/llvm-objdump
llvm-readelf: /usr/bin/llvm-readelf
llvm-ar-23 / llvm-nm-23 / llvm-objcopy-23 / llvm-objdump-23 / llvm-readelf-23: not found
```

Versions/packages:
```text
clang version 23.1.7
clang 23.1.7-3
llvm 23.1.7-3
lld 23.1.7-3
```

Conclusion:
- The required Clang 23.1.7 and LLVM utilities are installed under unversioned executable names.
- Use Kbuild `LLVM=1` (not `LLVM=-23`, because version-suffixed binutils are not present).
- No module build/install/load/reboot was performed in this check.


## 2026-12-30 — LLVM build attempt: debug symbol redefinitions

- Build command used the installed kernel build tree for `7.4.0-6-cachyos`, with `LLVM=1`.
- Clang 23.1.7 successfully compiled the brcmfmac objects through `acpi.o`, then failed in `debug.c`.
- Errors:
  - `brcmf_debug_create_memdump`: redefinition; previous definition in `debug.h:136`.
  - `brcmf_debugfs_get_devdir`: redefinition; previous inline definition in `debug.h:127`.
  - `brcmf_debugfs_add_entry`: redefinition; previous definition in `debug.h:132`.
- The build did not complete; the subsequent `modinfo` checks for the newly built modules were not reached. No module was installed or loaded.
- Cause is not established yet. Next inspect `debug.c`, `debug.h`, the external-module Makefile/Kconfig and the running kernel build tree's `.config`, especially `CONFIG_BRCMDBG` and `CONFIG_DEBUG_FS`, to determine why inline stubs and implementations are both compiled.


### Follow-up: `-DDEBUG` is present in saved compile command

- The user's inspection of `$SRC/.debug.o.cmd` shows the saved `clang` command for `debug.o` includes `-DDEBUG`.
- Therefore the earlier hypothesis that Kbuild simply omitted the `DEBUG` define is not supported and is withdrawn.
- Despite this, compiler diagnostics indicate `debug.h` selected its non-`DEBUG` inline-stub branch. Need establish whether a header undefines `DEBUG`, whether the saved command is stale/differs from the failed invocation, or whether another preprocessing detail explains the discrepancy.
- No source/header modifications, install, or module load have been performed.


### Follow-up: found an x86 header that undefines DEBUG

- User checked `debug.h` and searched the source/header trees for `#undef DEBUG`.
- The saved compile command for `debug.o` contains `-DDEBUG`.
- The only explicit undef found in the searched trees is `/usr/lib/modules/7.4.0-6-cachyos/build/arch/x86/include/asm/pci_x86.h:13`.
- This is a plausible explanation for why `debug.h` selects its inline stubs despite `-DDEBUG`, but include order in the failing `debug.c` translation unit has not yet been verified. Do not patch source based only on the grep result.
- Next inspect the x86 header around line 13 and the actual preprocessed `debug.c` / inclusion order to verify whether this undef executes before `#include "debug.h"`.


### Kernel header context: x86 PCI deliberately clears DEBUG

- Upstream Linux `arch/x86/include/asm/pci_x86.h` contains an intentional `#undef DEBUG` before defining the PCI-internal `DBG()` macro. This is not a brcmfmac-specific setting and must not be edited.
- Upstream `brcmfmac/bus.h` includes `debug.h`; `debug.c` includes `core.h` before `bus.h`. The order makes a prior `DEBUG` undef plausible, but the exact include path and the actual failing compiler command still need confirmation.
- The observed `.debug.o.cmd` may be stale because Kbuild updates saved command files only after successful compilation. Therefore its `-DDEBUG` alone does not establish that the failed compile actually had the flag.
- Next diagnostic: rebuild serially with `V=1`, capture the actual compiler invocation for `debug.c`, and compare it with the saved command. No source modifications are justified yet.


## Build diagnosis corrected — external subdirectory omitted parent DEBUG flag

The previous investigation over-focused on the x86 `pci_x86.h` `#undef DEBUG`. That was not established as the cause and should not be treated as such.

The actual build invocation used:
`make -C "$KDIR" M="$SRC" LLVM=1 modules`
where `M` points directly to `drivers/net/wireless/broadcom/brcm80211/brcmfmac`. This enters the driver subdirectory without its parent `brcm80211/Makefile`. The parent normally supplies `-DDEBUG` when `CONFIG_BRCMDBG=y`; because that parent flag is bypassed, `debug.c` was compiled while `debug.h` emitted its non-DEBUG inline stubs, causing the three redefinition errors.

For this standalone external-subdirectory build, the documented workaround is:
`KCFLAGS=-DDEBUG`
alongside the LLVM toolchain. This is a build invocation fix, not a source patch. The x86 header search result was a false lead absent evidence it is included in this translation unit.

A GitHub Actions compile workflow was added at `.github/workflows/brcmfmac-build.yml`. It clones CachyOS `cachyos-7.4.0-5`, applies the diagnostic ratespec patch and firmware-asset logging patch, configures brcmfmac as a module with BRCMDBG enabled, and builds using `LLVM=1 LLVM_IAS=1 KCFLAGS=-DDEBUG`. It marks missing Module.symvers symbols as warnings because this CI prepares kernel headers rather than building every kernel module. The produced modules are retained as a short-lived inspection artifact only; they are not validated for installation into the user's running `7.4.0-6-cachyos` kernel.

Workflow run ID: `52707989285`.
Commit: `0f416e9e1e16ec70437d92717bb4eb6e9b4ffc7f`.
At the time of this note, the run had started and was still queued/in progress; no successful compile result had yet been observed.


## GitHub compile result — 2026-12-30

- Workflow: [brcmfmac compile (CachyOS 7.4)](https://github.com/negr666omg/bcm4350-fix/actions/runs/52707989285)
- Result: **success**.
- Source: CachyOS/linux ref `cachyos-7.4.0-5`.
- Applied patches: `0001-brcmfmac-rspec-and-assoc-diagnostics.patch` and `0002-brcmfmac-bcm4350-firmware-asset-log.patch`.
- Build command in CI used `LLVM=1 LLVM_IAS=1 KCFLAGS=-DDEBUG KBUILD_MODPOST_WARN=1`.
- Clang successfully compiled `cfg80211.o`, `debug.o`, the remaining brcmfmac objects and WCC objects; linked `brcmfmac.ko` and `wcc/brcmfmac-wcc.ko`.
- No C compilation or module-link errors occurred.
- **Important limitation:** CI used `modules_prepare` and did not build the full kernel, so `Module.symvers` was absent. MODPOST emitted more than 225 unresolved-symbol warnings (suppressed after the first several) and was allowed to continue via `KBUILD_MODPOST_WARN=1`. The resulting artifact is a compile/link smoke test, not a loadable module.
- CI vermagic: `7.4.0-ga91cac057a7b-dirty SMP preempt mod_unload`, not the user's `7.4.0-6-cachyos`. Do not install the CI artifact.
- Artifact: `brcmfmac-cachyos-7.4-build`, artifact ID `18222153775`, [download from the Actions run](https://github.com/negr666omg/bcm4350-fix/actions/runs/52707989285).
- This patch reads and decodes firmware STA_INFO v7 ratespecs and adds diagnostics; it does **not** change firmware rate control, channel width, transmit power, or packet scheduling. It may correct the rates shown by `iw`, but a real throughput improvement has not been demonstrated. No runtime test has been performed.


## Throughput investigation consolidation — 2026-12-30

### Confirmed source findings

- The matching CachyOS source already uses `DMA_BIDIRECTIONAL` for the PCIe msgbuf RX packet-ID pool. The upstream RX-DMA correction for a separate Ubuntu 7.0.0-48/DMAR regression is therefore already present here; do not reapply it without new DMAR evidence.
- The driver is FullMAC: rate-control decisions live in firmware. The STA_INFO v7 decoder only fixes host-side rate reporting; it does not force MCS, HT40, transmit power, aggregation or firmware rate control.
- The Broadcom ratespec encoding mask is `0x03000000`, HT `0x01000000`, VHT `0x02000000`. The previous `0x07000000` value in the separate upstream patch has been corrected. The follow-on debug patch still contains the old value as a *removed* diff line, not as compiled source.
- The generic `brcmfmac4350c2-pcie.bin` remains the only firmware payload verified as compatible with this MacBookPro14,1. No board-matched replacement CLM/TXCAP or newer main firmware has been proven. Do not copy iPad C-4350, C-4355/Hawaii, or other board-specific files onto this Mac.

### Diagnostic improvements now in the branch

1. `0001-brcmfmac-rspec-and-assoc-diagnostics.patch`: decode STA_INFO v7 HT/VHT ratespecs and log association HT capability/operation IEs.
2. `0003-brcmfmac-expose-sta-info-tx-retries.patch`: expose firmware's host-generated + firmware-generated TX retry counters via `station_info.tx_retries`, guarded by version and returned structure length.
3. `0002-brcmfmac-bcm4350-firmware-asset-log.patch`: record which main firmware/NVRAM/CLM/TXCAP assets the driver actually selected.
4. `scripts/collect-brcmfmac-diagnostics.sh`: one-command, read-only capture of PCIe link, module/firmware provenance, station/PHY/survey/ethtool/msgbuf stats and relevant kernel logs. It redacts MAC and SSID-bearing lines and leaves the active driver/network untouched.
5. `scripts/build-local-brcmfmac.sh`: exact-kernel local build helper for the running `7.4.0-6-cachyos` system. It requires the exact local KDIR and Module.symvers, applies patch 0003 idempotently, backs up old build artefacts, builds with Clang/LLVM and `KCFLAGS=-DDEBUG`, verifies vermagic and refuses MODPOST unresolved-symbol warnings. It does not install, load, unload, replace or reboot.

### CI evidence

- Compatibility workflow [run 52720351566](https://github.com/negr666omg/bcm4350-fix/actions/runs/52720351566): all 7 source refs passed the maintained diagnostic patch stack (CachyOS 7.4, Linux 7.4, 7.3.11, 6.18.71, 6.12.123, 6.6.166, 6.1.196).
- Build workflow [run 52720351603](https://github.com/negr666omg/bcm4350-fix/actions/runs/52720351603): patched `debug.o`, `cfg80211.o`, brcmfmac and WCC compiled and linked; artifact uploaded.
- CI is still a compile/link smoke test only: `modules_prepare` does not generate a complete `Module.symvers`, so MODPOST was allowed to emit 225+ unresolved-symbol warnings. CI vermagic `7.4.0-ga91cac057a7b-dirty` does not match the user's `7.4.0-6-cachyos`. Do not install the CI artifact.
- Exact-kernel build must be performed locally using the helper. It explicitly requires the user's local `Module.symvers`; if the current kernel package does not provide it, stop rather than forcing MODPOST.

### What remains unproven

There is still no measured throughput fix. The likely external constraint is a crowded 2.4 GHz band with overlapping nearby BSSs, but it is not established as the sole cause. The next useful evidence is one consolidated local diagnostic capture, especially negotiated HT IEs, decoded firmware TX/RX rates, retry count, PCIe link width/speed, msgbuf flow-ring state and current-boot DMA/IOMMU/AER errors. Only after these data are reviewed should any runtime module test be planned.


### Final CI verification for the one-command workflow

- Latest maintained patch-stack compatibility run: [52720906919](https://github.com/negr666omg/bcm4350-fix/actions/runs/52720906919) — all seven matrix jobs passed.
- Latest CachyOS 7.4 compile run: [52720906736](https://github.com/negr666omg/bcm4350-fix/actions/runs/52720906736) — successful end-to-end CI job.
- The CI build workflow now applies patch 0003 using the same `patch --dry-run -p7 -d "$MODDIR"` / `patch -p7 -d "$MODDIR"` method used by `scripts/build-local-brcmfmac.sh`; this exact path was exercised successfully before the module compile.
- The helper scripts pass `bash -n` in CI.
- Latest CI artifact: `brcmfmac-cachyos-7.4-build`, artifact ID `18228049213`, [download from run 52720906736](https://github.com/negr666omg/bcm4350-fix/actions/runs/52720906736#artifacts). It remains a smoke-test artifact only: missing full `Module.symvers` means MODPOST warnings are expected, and its vermagic does not match the user's running kernel. Do not install it.

### Matching-model community reports (context only)

- A Linux Mint forum thread from 2025 reports roughly 20 Mbps on another MacBookPro14,1 / BCM4350 (`14e4:43a3`) with Linux 6.8 and the same 2015 firmware `7.35.180.133`; the thread did not establish a driver or firmware fix. This suggests low throughput has been reported on this hardware, but does not identify a cause on this machine: https://forums.linuxmint.com/viewtopic.php?t=439317
- A Fedora discussion from 2025 reports the same model/firmware and inability to see a 5 GHz hotspot; switching that hotspot to 2.4 GHz allowed a slow connection, while using 5 GHz channel 36 resolved that user's channel-availability case. That observation concerns regulatory/channel selection, not this user's 2.4-GHz-only AP or measured 2.4 GHz throughput: https://discussion.fedoraproject.org/t/macbook-pro-14-1-5ghz-wi-fi-broken/145887

Neither report is a proven fix. Do not copy their router/channel settings to the user's AP.


## Unified local workspace — 2026-12-30

The canonical working directory is `~/bcm4350-fix`. The existing CachyOS source tree is stored at `~/bcm4350-fix/cachyos-7.4.0-5`, with the driver under `drivers/net/wireless/broadcom/brcm80211/brcmfmac`.

All new Wi-Fi-fix scripts, patches, investigation notes, generated reports, logs and build scratch files must stay inside this directory:
- source tree: `cachyos-7.4.0-5/` (local only; ignored by Git);
- reports: `reports/` (generated and ignored by default; only the sanitized mega-dump archive is explicitly published);
- build scratch/backups: `.work/` (ignored);
- maintained code: `scripts/`, `patches/`, `.github/workflows/`.

The root `megadump.sh` is the canonical one-command workflow. It runs the read-only collector and publishes only the generated sanitized archive. It does not compile locally or modify the active driver. The previous `run-investigation.sh` name is retained as a safe alias to this flow. Local compilation is disabled by default.



## 14. Mega-dump review — 2026-12-30 11:23:38 UTC

Archive: `reports/a1708-megadump-20261230-062338.tar.gz` (509,876 bytes; `report.txt` 95,235 bytes). The collector ran immediately before publication commit `730093fe099b5a9f92b1cef2684c494631de0101`, so its workspace HEAD field correctly records the prior commit `dc5e8288c67670c5591d4dbf461a4ac125260fd5`.

### Hardware, kernel and loaded modules

- Apple MacBookPro14,1, Broadcom BCM4350 revision 05, PCI `14e4:43a3`, Apple subsystem `106b:0170`, BDF `0000:02:00.0`.
- Kernel `7.4.0-6-cachyos`; matching headers and full `Module.symvers` were readable. Kernel compiler is Clang/LLVM 23.1.7; `CONFIG_MODVERSIONS` is disabled.
- The running/installed stock `brcmfmac` core has srcversion `099C962907CEF43231D3E4D`. The loaded/installed WCC module has srcversion `48FEB72B5C763DD2CF59B61`.
- A separate local `brcmfmac.ko` exists in the source tree: SHA256 `190852a5c679cfd87557b45bd9f3bf73c6ea9a8453da737c7d6fa014b7b73d40`, srcversion `2DA193E264D74A10EA93EF7`, vermagic `7.4.0-6-cachyos SMP preempt mod_unload`. The local WCC KO has srcversion `48FEB72B5C763DD2CF59B61`. These files were only observed; the collector did not build them, and neither proves a runtime test. The stock core remained loaded during this snapshot.

### Current association and reporting limitations

- `wlan0` is associated on 2.4 GHz channel 9 / 2452 MHz with reported signal `-42 dBm`.
- The **current client channel width is 20 MHz** (`iw dev wlan0 info`). The cached AP beacon advertises HT20/HT40 and HT Operation says secondary channel above. AP capability does not prove that the station negotiated HT40.
- `iw` reports RX 6 Mbit/s and TX 24 Mbit/s, but the loaded stock core lacks the local STA_INFO v7 ratespec decoder. Treat these as legacy-field output, not proof of actual PHY mode/MCS.
- Station counters: 226,399,215 RX bytes / 392,474 packets; 76,783,822 TX bytes / 121,753 packets; `tx failed: 2`. Interface counters showed 287 RX drops and zero RX errors. These are cumulative counters, not a rate measurement.
- `iw dev wlan0 survey dump` returned no data; `ethtool -S wlan0` reported no statistics; debugfs ieee80211 was unavailable. The dump therefore cannot quantify airtime contention or actual retry rate.
- The cached associated-BSS record was old (last seen roughly 3.8 hours before collection). Its BSS-load/channel-utilization field is not a live RF measurement.

### Firmware, regulatory and PCIe observations

- Driver selected `brcm/brcmfmac4350c2-pcie`; firmware reports version `7.35.180.133`, FWID `01-c45b39d6`.
- Kernel logs report no optional CLM blob and no optional TXCAP blob (`err=-2`). Their effect on the current 2.4-GHz throughput is **not established**.
- The PHY regulatory view reports country `99` and all listed 5-GHz channels disabled; the global regulatory domain reports `RU`. This is a separate observed channel-availability issue to research. Do not assume it explains the 2.4-GHz throughput symptom.
- PCIe link is 2.5 GT/s x1 (current and maximum as reported). AER status bits are clear; no current-boot brcmfmac DMA/AER error was present in the filtered log.
- Bluetooth was off. Power save was on in this snapshot; an earlier explicit power-save-off test did not materially improve throughput.

### Source and local build evidence

The source hashes in the archive show that the repo-local `cachyos-7.4.0-5` source includes:
- `BRCMF_RSPEC_ENCODING_MASK 0x03000000`, `brcmf_rspec_to_rate_info()` and `brcmf_sta_info_get_rate()`;
- TX retry extraction into `sinfo->tx_retries`;
- `brcmf_log_assoc_ht_ies()` and request/response logging calls.

The module currently running is still stock, so those source changes are not active at runtime. Verify the actual patch content and local KO provenance before planning any module test. Do not reapply patches blindly.

### Collector bug discovered

The collector ran `git -C "$SOURCE_ROOT" status/log` even though `cachyos-7.4.0-5` is not its own Git checkout. Git walked up to `~/bcm4350-fix/.git` and printed the parent workspace's branch/commit as if it described the kernel source. This is misleading. A follow-up change checks for `$SOURCE_ROOT/.git` first and only reports source Git metadata when that marker exists; otherwise it explicitly says the source tree is not an independent Git checkout.

### Interpretation and next steps

Observed facts: strong signal, 20-MHz association, HT capability advertised by both sides, legacy-looking rate display from stock brcmfmac, very limited counters, missing optional CLM/TXCAP, and no current-boot PCIe/DMA failure. Plausible leads include channel width/association negotiation, RF airtime/interference and firmware/regulatory behaviour. None is proven as the throughput root cause.

Next: validate the local module/patch provenance, then design a controlled way to obtain actual HT rates and association IEs plus useful retry/airtime counters. Keep the stock module active until a user-approved, reversible test is fully prepared. Do not change firmware, NVRAM, regulatory country or router configuration based only on this dump.


## 15. Review of newly submitted upstream HT40 patch — 2026-12-30

A Linux wireless patch was posted on 2026-12-28: [wifi: brcmfmac: fix 2.4GHz HT40 capability announcement](https://lore.kernel.org/linux-wireless/20261228124631.1248-1-robin.cohenselmon@protonmail.com/). It addresses a firmware `bw_cap` set returning `-EBADE` / `BCME_NOTDOWN` during `brcmf_enable_bw40_2g()`. The proposal retries the IOVAR after cycling the firmware interface down/up. The author tested on Raspberry Pi 5 / CYW43455 SDIO, not BCM4350 PCIe.

### Exact comparison with this laptop's source and dump

- The CachyOS `cachyos-7.4.0-5` `cfg80211.c` contains the older implementation: after the `bw_cap` set it does not retry on `-EBADE`; if the helper returns an error, `brcmf_cfg80211_attach()` clears `IEEE80211_HT_CAP_SUP_WIDTH_20_40`.
- However, this laptop's current `iw phy` dump explicitly reports `Capabilities: 0x1062` and `HT20/HT40` on the 2.4-GHz band. Therefore the specific failure mode described by that patch — the driver stripping HT40 capability from the wiphy — is **not observed on this machine**. The helper apparently succeeds far enough for the capability to be exposed, or another path provides it.
- `iw dev wlan0 info` still reports a 20-MHz current channel definition. The AP's cached HT Operation says primary channel 9, secondary offset above, width any. Capability advertisement and AP beacon data do not establish the association's negotiated width.
- Consequently, this upstream patch is a useful comparison, but it is not currently a justified fix for this BCM4350. Do not add it to the active patch stack or build/load it solely because the symptom superficially resembles the patch title.

### Remaining question

Determine the *negotiated* station bandwidth from firmware STA_INFO v7 TX/RX ratespecs and association request/response IEs. If those show that the station actually negotiated HT20 despite both sides advertising HT40, then investigate coexistence, AP operation and firmware chanspec; if they show HT40, the `iw dev info` width alone was misleading. The local ratespec/association diagnostic code is not active while the stock module remains loaded.

The patch post and source comparison are research evidence, not proof of cause or a runtime test. No module, firmware, regulatory setting or router configuration was changed for this review.


## 16. Validation after collector metadata fix — 2026-12-30

The collector's source-tree Git guard was committed as `3fd1bcab4d052388f5465e480dff73d16e9cab6e`. GitHub Actions completed successfully for that commit:

- [Patch compatibility run 52741304800](https://github.com/negr666omg/bcm4350-fix/actions/runs/52741304800): all seven apply-check matrix targets passed (CachyOS 7.4.0-5, Linux 7.4, 7.3.11, 6.18.71, 6.12.123, 6.6.166 and 6.1.196); shell syntax checks passed.
- [CachyOS 7.4 compile run 52741304733](https://github.com/negr666omg/bcm4350-fix/actions/runs/52741304733): compile smoke-test job succeeded.

These are code/patch compatibility checks only. They do not prove a runtime throughput fix and do not make CI module artifacts suitable for installation on the laptop. Later commits in this documentation sequence only changed Markdown files.


## 17. Follow-up live association snapshot — 2026-12-30 06:43 local

User-provided output from `iw dev`, `iw dev wlan0 link` and `iw dev wlan0 station dump`:

```text
Interface wlan0
  channel 9 (2452 MHz), width: 20 MHz, center1: 2452 MHz
Connected to <REDACTED-BSSID>
  SSID: <REDACTED-SSID>
  freq: 2452.0
  signal: -33 dBm
  rx bitrate: 6.0 MBit/s
  tx bitrate: 24.0 MBit/s
  RX: 234317448 bytes (414354 packets)
  TX: 82027969 bytes (129487 packets)
Station:
  authorized: yes
  authenticated: yes
  associated: yes
  tx failed: 2
  signal: -33 dBm
  tx bitrate: 24.0 MBit/s
  rx bitrate: 6.0 MBit/s
  connected time: 19088 seconds
```

Interpretation:
- RSSI improved from the previous snapshot's approximately `-42 dBm` to `-33 dBm`; weak received signal is not a plausible explanation for the current association's low reported rates.
- The interface still reports an explicit 20 MHz channel definition on channel 9 / 2452 MHz.
- The 6/24 Mbit/s figures remain from the stock `brcmfmac` module and must not be treated as true HT MCS/NSS/ratespec until the local decoder is active and validated.
- `tx failed: 2` is a cumulative counter, not a retry percentage or sustained-load measurement.
- No throughput test or controlled before/after comparison was included in this snapshot.

No driver, firmware, regulatory or router settings were changed.


## 18. Audit of the previous CI artifact and exact-ABI test path — 2026-12-30

### Previous artifact is not installable

The inspected GitHub Actions run 52743311795 completed as a compile smoke test, but its log proves the uploaded artifact is not suitable for this laptop:
- linux/Module.symvers was missing.
- CI explicitly set KBUILD_MODPOST_WARN=1.
- MODPOST emitted unresolved imports and suppressed more than 225 additional warnings.
- Built module vermagic was 7.4.0-ga91cac057a7b-dirty, not the installed kernel's 7.4.0-6-cachyos.
- The workflow itself labelled the artifact "not for installation".

Do not install any old artifact named brcmfmac-cachyos-7.4-build.

### Changes in this revision

- Extended scripts/collect-a1708-megadump.sh to capture include/config/kernel.release, the selected brcmfmac/WCC srcversions and vermagic, plus a normalized archive of generated Kbuild headers (include/config, include/generated, arch/x86/include/generated). compile.h and .cmd files are excluded. Tar metadata and gzip timestamp are normalized so the local kernel build tree can be fingerprinted again by the installer.
- Reworked .github/workflows/brcmfmac-build.yml to use the newest committed A1708 mega-dump as its ABI input. It will not package anything unless .config, Module.symvers, generated headers, release, vermagic and WCC srcversion are present and validated.
- The external-module build runs MODPOST strictly; KBUILD_MODPOST_WARN=1 is removed. CI rejects unresolved-symbol warnings, a vermagic mismatch, or a WCC srcversion mismatch.
- Added scripts/install-brcmfmac-test.sh, scripts/check-brcmfmac-runtime.sh, scripts/rollback-stock-brcmfmac.sh, and DRIVER-TESTING.md.
- The guarded installer verifies the artifact checksum and local kernel config/symbol table/generated-header fingerprints before writing only updates/brcmfmac.ko. The distro-owned stock kernel/.../brcmfmac.ko.zst is untouched. Rollback removes only the marked project override and verifies that the package module is selected.

### Current state / next action

Existing mega-dumps predate the generated-header bundle, so the revised workflow must skip packaging until a new snapshot is uploaded. After updating the local folder, run ./megadump.sh once without sudo. The push starts the exact-ABI Actions build. Only an artifact from a successful run named brcmfmac-a1708-<kernel>-exact-abi-test is eligible for the guarded installer.

These changes are build/install tooling and diagnostics only. They do not implement a demonstrated Wi-Fi throughput improvement. The actual negotiated MCS/NSS/bandwidth, retry statistics and runtime driver behaviour still need testing.


### Rollback hardening follow-up

The rollback helper now accepts an optional kernel-release argument so a booted fallback kernel can remove the managed override from the failed target kernel's module tree. It verifies the ownership marker, restores the test override if depmod or stock-module selection verification fails, and never modifies the package-owned driver. Actions syntax validation passed on the preceding workflow run; the updated script will be revalidated by CI after this commit.


## 19. Correction: hardware mega-dump is one-time; build ABI snapshot is separate — 2026-12-30

The prior section 18 said to run ./megadump.sh again because the first ABI workflow expected the full generated-header bundle to be embedded in a newer hardware archive. That instruction conflated two distinct data sets and is superseded.

Confirmed:
- The existing reports/a1708-megadump-20261230-062338.tar.gz is the hardware/driver baseline. It already records the A1708 identity, PCIe/BCM4350, firmware/NVRAM identity, station state, kernel logs, .config, Module.symvers and individual generated headers.
- The only reason the first exact-ABI workflow could not use it was packaging/metadata format: the archive did not contain a normalized whole generated-header bundle and the required stock vermagic/WCC metadata in the exact structure the workflow expected.
- Repeating DMI, PCIe, Wi-Fi and firmware collection is unnecessary for that build requirement.

Correction to procedure:
- Keep the original mega-dump as the one-time hardware inventory. Do not rerun it for driver source edits.
- Use scripts/publish-kernel-abi.sh to publish a small ABI-only archive containing the current kernel .config, Module.symvers, generated Kbuild headers and module metadata. This is one-time per installed kernel/build configuration.
- GitHub Actions consumes the latest reports/kernel-abi-*.tar.gz and reuses it for subsequent driver patch builds. Recapture only after kernel/config/header/Module.symvers changes.
- DRIVER-TESTING.md, README.md, PATCH-TESTING.md, CLEAN-START.md and AGENTS.md now distinguish the one-time hardware dump from the separate ABI-only snapshot.

No Wi-Fi settings, firmware, kernel modules or router configuration were changed by this correction.


## 20. Failed exact-ABI artifact: module loader rejected the struct size (2026-12-30)

### User-side failure evidence

- The user installed the Actions artifact from run `52749865615`, rebooted, found Wi-Fi unavailable, then rolled back to the stock driver and rebooted again.
- From the failed boot (`journalctl -k -b -1`), the decisive line was:
  ```text
  [    3.749060] rotten-apple kernel: module brcmfmac: .gnu.linkonce.this_module section size must match the kernel's built struct module size at run time
  ```
- The line appears before any BCM4350 PCI probe, firmware request, or `brcmfmac 0000:...` initialization message. Thus the candidate was rejected by the generic Linux module loader before the driver could probe the PCI device or initialize firmware. This was not a NetworkManager failure and does not establish a Wi-Fi firmware problem.
- The previous-boot NetworkManager excerpt showed its Wi-Fi plugin and radio state but no evidence that a wireless netdev had been registered by the rejected module.

### Artifact and CI audit

- Inspected the exact artifact ZIP `brcmfmac-a1708-7.4.0-6-cachyos-exact-abi-test` from Actions run `52749865615` (head `d7540e5f4bb5c430d2649e08e459970329ba4379`).
- Its ELF section `.gnu.linkonce.this_module` is `0x4c0` = **1216 bytes**.
- Its manifest reported `kernel_release=7.4.0-6-cachyos`, matching vermagic, zero unresolved MODPOST symbols, and the expected WCC srcversion. Those checks did not verify `sizeof(struct module)`.
- Linux `kernel/module/main.c` explicitly rejects a module when the ELF `.gnu.linkonce.this_module` section size differs from the running kernel's `sizeof(struct module)`: https://github.com/torvalds/linux/blob/master/kernel/module/main.c
- Therefore the *failure mechanism* is confirmed: the module's encoded `struct module` size did not equal the running kernel's. The exact upstream/config/build input that caused the size difference is **not yet identified**. Do not claim that a particular Kconfig option or source ref is the root cause until the stock module has been measured.

### RANDSTRUCT hypothesis checked and rejected

- The user inspected the current kernel config and reported `CONFIG_RANDSTRUCT_NONE=y` and `# CONFIG_RANDSTRUCT_FULL is not set`.
- The absent `scripts/basic/randstruct.seed` and `include/generated/randomize_layout_hash.h` are expected with RANDSTRUCT disabled. This evidence does not support RANDSTRUCT as the cause.
- Do not add a generated seed or guess a RANDSTRUCT seed to work around the loader error.

### Build-pipeline correction

- Added `scripts/module-struct-size.sh` to read the byte size of exactly one `.gnu.linkonce.this_module` ELF section.
- Updated `scripts/publish-kernel-abi.sh` to verify that the loaded core `brcmfmac` matches the package-owned module on disk, extract the package module temporarily, record its section size and srcversion, and publish only those fingerprints (not the module binary).
- Updated `.github/workflows/brcmfmac-build.yml` to compile the unpatched CachyOS source first and require its core srcversion, vermagic, WCC srcversion and struct-section size to match the laptop's stock-module evidence. It then applies the diagnostic patches, rebuilds, and requires the patched module's struct-section size to remain identical.
- Updated `scripts/install-brcmfmac-test.sh` to accept only artifact format 2, verify the installed stock core module's srcversion and section size against the manifest, verify the currently loaded stock module's srcversion, and reject a candidate whose struct-section size differs. This check occurs before any write to `updates/`.
- Old artifact format 1, including the already-failed 1216-byte candidate, is now obsolete and must not be reinstalled.
- Code commit: `74ab6821d31dc25d8515858e69530dbf78865ef4` (`Guard brcmfmac builds with stock struct-size baseline`). The existing ABI snapshot predates the new fields; publish a new ABI-only snapshot with the updated script after pulling. Do not rerun `megadump.sh`.

### Current state and unresolved work

- Stock `brcmfmac` is restored and active after rollback/reboot. No current test module is installed.
- The stock package's actual `.gnu.linkonce.this_module` size has not yet been measured in this investigation. The updated ABI-only publisher will collect it and the CI unpatched-baseline compile will show whether the checked source/config reproduces the laptop's stock module.
- The driver patch set is still diagnostic/reporting-only. It does not force HT40/MCS and has not demonstrated a throughput improvement.


## 21. Follow-up driver and performance research (2026-12-30)

- Confirmed again that Linux `brcmfmac` is the supported PCIe driver for `14e4:43a3`; OpenBSD `bwfm(4)` supports BCM4350 independently but is not a Linux module. `brcmsmac` and legacy `wl` are not viable substitutes for this adapter.
- Found same-model community reports of slow Linux Wi-Fi on MacBookPro14,1, plus one counterexample with 270/90 Mbps on 5 GHz despite missing CLM/TXCAP. This confirms recurring reports, not a shared proven root cause.
- The original C2 NVRAM symlink was already recorded in the user's hardware mega-dump. No change to firmware paths or NVRAM was made.
- The currently installed main blob is old firmware 7.35.180.133; no newer board-proven Linux-format image or matching optional blob set was found. A December 25, 2026 mailing-list security report raises a CVE-2017-9417 concern for the current firmware hash; it is treated as an unverified research/security concern, not as the throughput cause.
- The user AP is 2.4 GHz-only; missing CLM/disabled 5 GHz channels should be tracked separately from the active 2.4 GHz throughput issue.
- Next evidence required remains actual STA_INFO v7 TX/RX ratespec, MCS/NSS/bandwidth/GI and retry/failure counters under controlled traffic. Do not force rates or rewrite NVRAM before these readings.


## 22. NVRAM provenance mismatch found during speed research (2026-12-30)

- The A1708 BCM4350 device is PCI 14e4:43a3. The current 5155-byte NVRAM text hash is 3534748e3002b261d9a762e6193151d6d6a96afe3a15e828740af609b5be250e; that exact hash belongs to C-4355__s-C1/P-hawaii_M-YSBC_V-m__m-2.5.txt, and the file contains devid=0x43dc (BCM4355).
- This supersedes any earlier description of those bytes as verified Apple BCM4350/A1708 board NVRAM. The C2 filename symlink exists, but the target's provenance/device ID is wrong or at least unverified for this adapter.
- The kernel does not ignore a found text NVRAM: firmware.c uses it in preference to host fallback sources, and pcie.c copies it to device TCM. If the optional file is absent, the host driver can continue without a text NVRAM buffer. The host PCIe OTP parser does not support BCM4350; whether the running firmware internally reads OTP is still unknown.
- meisync/iyakki reports that no Apple C-4350__s-C2 file set is present in the recovery images checked for MacBookPro14,1; there is still no verified exact A1708 NVRAM replacement.
- Added read-only NVRAM audit script scripts/check-a1708-nvram.sh; it identifies the board-specific/generic candidate, resolves symlinks, hashes the selected bytes, prints key calibration fields and warns on devid mismatch. It never writes to the system.
- Proposed next causal test is a backed-up, reversible no-text-NVRAM A/B test against the current configuration; do not do this until exact candidate/fallback paths are audited. Preserve the generic firmware binary and do not import BCM4355 firmware or arbitrary 4350 board files.
- Keep the conclusion graded correctly: the NVRAM mismatch is a high-priority candidate for the low-rate symptom, not a proven root cause. The actual PHY rates, retries, and measured goodput still decide.


## 23. ABI v2 and NVRAM audit CI status (2026-12-30)

- Actions run #82 (52758396615, commit a44c906) passed the ELF .gnu.linkonce.this_module section-size parser self-test (synthetic section measured exactly 4 bytes).
- The same run passed the A1708 NVRAM audit self-test for both a deliberately mismatched devid=0x43dc and a matching devid=0x43a3.
- The build then correctly stopped before compiling/uploading a driver because the checked-in ABI snapshot is format 1 and has no stock module-structure fingerprint. No artifact was produced. This is the intended fail-closed behavior.
- Next action is a new ABI-only capture with the updated scripts/publish-kernel-abi.sh; do not rerun the large hardware mega-dump. The snapshot will contain only hashes/metadata and the extracted stock module's .gnu.linkonce.this_module size, not the stock binary.
- The read-only NVRAM audit script is now available. Its CI-tested environment overrides (SYSFS_ROOT, BRCM_FW_DIR) are for fixtures; on the real laptop run it without overrides.
- No speed-setting, firmware or NVRAM file has been changed. The NVRAM provenance mismatch remains a hypothesis until a reversible A/B test and actual PHY/retry measurements are done.


## 24. ABI publisher: root-only module index permissions (2026-12-30)

### User-side evidence

- The user ran the ABI publisher as the normal account after updating to commit `6f9fd8c`. The working tree was clean after moving the untracked root-level `FETCH_HEAD` file to a backup outside the repository.
- The publisher stopped at `Cannot verify stock brcmfmac vermagic for 7.4.0-6-cachyos`.
- `modinfo -k 7.4.0-6-cachyos brcmfmac` and the equivalent WCC name lookup both failed with `Module alias ...: No such file or directory`.
- The module indexes `modules.alias*` and `modules.dep*` were observed as `-rw------- root root`. The user account therefore cannot read those indexes to resolve a module name.
- Direct file-based lookups succeeded:
  - Core: `.../kernel/drivers/net/wireless/broadcom/brcm80211/brcmfmac/brcmfmac.ko.zst`; name `brcmfmac`; vermagic `7.4.0-6-cachyos SMP preempt mod_unload`; srcversion `099C962907CEF43231D3E4D`.
  - WCC: `.../kernel/drivers/net/wireless/broadcom/brcm80211/brcmfmac/wcc/brcmfmac-wcc.ko.zst`; internal module name `brcmfmac_wcc`; same vermagic; srcversion `48FEB72B5C763DD2CF59B61`.
- Thus the package-owned module files and their metadata are present and readable. The failure is module-name lookup through restricted indexes, not a missing or mismatched core module. The WCC module filename uses a hyphen (`brcmfmac-wcc.ko.zst`); its internal name uses an underscore.

### Publisher correction

- Updated `scripts/publish-kernel-abi.sh` to locate exact package-owned `brcmfmac.ko*` and `brcmfmac-wcc.ko*` files below `/usr/lib/modules/$KVER/kernel/`, then use `modinfo -F ... <absolute-file-path>`.
- Added checks for the internal module names, exact running-kernel vermagic, valid srcversions, and package-owned path. The existing loaded-core srcversion check remains unchanged.
- The publisher no longer requires access to `modules.dep.bin` or `modules.alias.bin`. No permission change, `depmod`, driver reload, firmware change or system configuration change is needed.

### Validation and state

- Verified by the user: direct `modinfo <file>` returns valid core and WCC metadata; `CONFIG_BRCMFMAC=m`; build tree exists and its kernel release matches the running kernel.
- The script edit is source-level only. Shell syntax/CI validation is to be checked after publishing this commit; the publisher has not yet completed and no ABI archive or driver artifact has been created from this attempt.
- No kernel module was installed, unloaded or reloaded. Stock `brcmfmac` remains the active driver.


## 25. ELF section-size parser fixed for multi-digit section indexes (2026-12-30)

### User-side evidence

- The ABI publisher successfully found and decompressed the package-owned stock module, but scripts/module-struct-size.sh failed with an Expected exactly one .gnu.linkonce.this_module section error.
- The retained ELF .work/kernel-abi-20261230-152527/stock-brcmfmac.ko is a valid ELF64 x86-64 relocatable object, produced from the installed stock brcmfmac.ko.zst.
- GNU Binutils readelf version is 2.47. Its wide section table shows exactly one .gnu.linkonce.this_module section at index [64], with Size 000540 hex. The adjacent relocation section is .rela.gnu.linkonce.this_module, not a duplicate.
- The ELF symbol table independently shows __this_module as a 1344-byte OBJECT in section 64. Thus the package-owned stock section size is directly observed as 0x540 = 1344 bytes.

### Root cause and correction

- The previous parser assumed [Nr] always occupied two whitespace fields and hard-coded awk fields 3 (Name) and 7 (Size). That works for single-digit section indexes printed as [ 4], but not for multi-digit indexes printed as [64] in this Binutils output.
- Updated scripts/module-struct-size.sh to scan each wide section-table row for the exact section-name token and read the Size field four tokens later (Name → Type → Address → Offset → Size). It still rejects zero or multiple matches and non-hexadecimal sizes.
- Expanded the exact-ABI CI self-test: retain the simple low-index object and add an assembler-generated ELF with 12 unique sections before .gnu.linkonce.this_module, forcing a multi-digit section index.
- This is a parser correction only. It does not modify the kernel, driver, firmware, NVRAM or module files. The temporary extracted ELF is retained locally for diagnosis and is ignored by Git.

### ABI significance and current state

- The observed stock .gnu.linkonce.this_module size is 1344 bytes, not the previous failed artifact size of 1216 bytes. Do not infer the old candidate source/config root cause from this alone; the previous artifact was built without this measured stock-size gate.
- The ABI publisher has not yet completed, no ABI archive has been committed, and no new driver artifact exists. The new CI test must pass before publishing a format-2 ABI snapshot.
- Stock brcmfmac remains loaded. No module install/unload/reload, firmware modification or reboot was performed.

## 26. ABI snapshot published; strict source-baseline gate now active (2026-12-30)

### ABI snapshot publication

- The user successfully ran `scripts/publish-kernel-abi.sh` without sudo on the normal account.
- Published archive: `reports/kernel-abi-20261230-153022.tar.gz`.
- Archive commit: `a8473670b4abb761c01c24bce893834e594a9123`.
- Recorded kernel release/vermagic: `7.4.0-6-cachyos` / `7.4.0-6-cachyos SMP preempt mod_unload`.
- Recorded stock core srcversion: `099C962907CEF43231D3E4D`.
- Recorded stock WCC srcversion: `48FEB72B5C763DD2CF59B61`.
- Measured stock `.gnu.linkonce.this_module` section size: **1344 bytes**.
- The archive contains only kernel ABI build evidence and stock fingerprints; the hardware mega-dump was not rerun and no stock module binary was published.

### CI evidence

- Exact-ABI run #87 (commit `cb554bc`) passed both synthetic ELF parser cases (low and multi-digit section indexes) and the A1708 NVRAM audit tests. It ran before the new ABI archive was present and correctly skipped module compilation/package creation.
- Exact-ABI run #88 (commit `a847367`) restored the ABI archive, prepared the CachyOS source, compiled the unpatched `brcmfmac`/WCC baseline, and emitted no MODPOST warnings or unresolved-symbol failures. It then failed the deliberate stock-core `srcversion` equality gate: the newly built source version did not match `099C962907CEF43231D3E4D`. The step stopped before applying the project's diagnostic patches; no artifact was uploaded.
- The baseline build's expected section size is 1344 bytes and vermagic target is 7.4.0-6-cachyos. The previous log did not print the *observed* core/WCC srcversions or the observed section size before stopping, so those values remain unknown until a diagnostic rerun.
- Official CachyOS package metadata for linux-cachyos 7.4.0-6 points to source archive/tag `cachyos-7.4.0-5`; that tag resolves to commit `a91cac057a7b6593b1bc9766df1c0e5426d2819a`, the same source commit printed by exact-ABI run #88. The package's additional `dkms-clang.patch` changes only `scripts/Makefile.clang` and `scripts/Makefile.warn`, not brcmfmac files. Therefore a simple wrong source branch is not currently supported as the explanation.
- Linux `scripts/mod/sumversion.c` calculates srcversion from module object source files and selected same-directory dependencies recorded in Kbuild `.cmd` files. A mismatch can indicate a difference in the source/dependency file set or in the actual set of objects used; it is not explained by vermagic or `struct module` size alone.

### Diagnostic-only workflow change

- Updated `.github/workflows/brcmfmac-build.yml` to print the observed unpatched core/WCC vermagic and srcversions, core `.gnu.linkonce.this_module` size, source commit, and CI Clang version **before** checking any fingerprint.
- Changed the comparison block to report all mismatches in one run instead of exiting on the first failure. It still fails closed if any core/WCC vermagic, srcversion or structure-size fingerprint differs.
- No changes were made to driver patches, firmware, NVRAM or the installed system. No module was installed, loaded, unloaded or reloaded.
- Next: use the diagnostic output to isolate whether the core srcversion, WCC srcversion, object section size, or more than one fingerprint differs. Do not remove the srcversion gate or produce/install an artifact until the stock-source baseline genuinely reproduces the laptop's installed module fingerprints.
