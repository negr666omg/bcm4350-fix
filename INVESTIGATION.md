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
- Existing CachyOS source tree (do not redownload): `~/Downloads/cachyos-7.4.0-5`.
- Driver source: `drivers/net/wireless/broadcom/brcm80211/brcmfmac/cfg80211.c`.
- Firmware selected: `brcm/brcmfmac4350c2-pcie.bin.zst` (WCC path).
- Firmware reported version: `7.35.180.133`; firmware date Nov 26 2015; FWID `01-c45b39d6`.

## 2. Access point and observed radio state

- Router: Keenetic-5623, model KN-1112; only 2.4 GHz is available.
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

- Source directory: `~/Downloads/cachyos-7.4.0-5`.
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
Connected to 50:ff:20:bd:e5:67 (on wlan0)
SSID: Keenetic-5623
freq: 2452.0
RX: 135461962 bytes (160108 packets)
TX: 51700798 bytes (64447 packets)
signal: -42 dBm
rx bitrate: 6.0 MBit/s
tx bitrate: 18.0 MBit/s
bss flags: short-slot-time
dtim period: 1
beacon int: 100

Station 50:ff:20:bd:e5:67 (on wlan0)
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
BSS 50:ff:20:bd:e5:67(on wlan0) -- associated
    freq: 2452.0
    signal: -41.00 dBm
    SSID: Keenetic-5623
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
