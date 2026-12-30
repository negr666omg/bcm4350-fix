# BCM4350 Linux investigation

Research and narrowly scoped diagnostics for the Broadcom BCM4350 PCIe adapter in Apple MacBookPro14,1 (13-inch 2017, PCI ID `14e4:43a3`, subsystem `106b:0170`). The target is the existing in-tree Linux `brcmfmac` driver, not a separate replacement driver.

## Current status — 2026-12-30

**No throughput fix is proven yet.** The current diagnostic stack compiles, and its patches pass applicability checks on seven CachyOS/mainline/stable/LTS source refs. Runtime testing on the MacBook has not yet been performed.

Maintained diagnostic patches:
1. `patches/0001-brcmfmac-rspec-and-assoc-diagnostics.patch` — decode firmware STA_INFO v7 HT/VHT ratespecs, preserve legacy fallback, and log association HT Capabilities/HT Operation IEs.
2. `patches/0002-brcmfmac-bcm4350-firmware-asset-log.patch` — log selected BCM4350 main firmware, NVRAM, CLM/TXCAP assets, TCM and board data.
3. `patches/0003-brcmfmac-expose-sta-info-tx-retries.patch` — expose firmware TX retry counters through `iw station dump`, after version/length validation.

These patches improve reporting and diagnosis. They do **not** force HT40/MCS, change firmware rate control, increase transmit power, replace firmware, or guarantee more throughput.

## One-command workflows

Run a single read-only diagnostic capture:

```bash
bash "$HOME/src/bcm4350-fix/scripts/collect-brcmfmac-diagnostics.sh"
```

It collects the PCIe link, driver and firmware provenance, station/rate/retry information (where available), PHY/survey data, ethtool stats, msgbuf flow-ring stats and relevant current-boot kernel messages. It redacts MAC addresses and SSID-bearing lines and does not change module, network or firmware state.

Build the patched driver against the exact currently running CachyOS kernel:

```bash
git -C "$HOME/src/bcm4350-fix" pull --ff-only &&
bash "$HOME/src/bcm4350-fix/scripts/build-local-brcmfmac.sh"
```

The build helper is intentionally restricted to kernel `7.4.0-6-cachyos`, requires the exact local kernel build tree and `Module.symvers`, backs up prior test modules, applies the TX-retry patch idempotently and validates MODPOST/vermagic. It creates local `.ko` files only; **it never installs, loads, unloads, replaces or reboots**.

## CI evidence and limits

- [Compatibility run 52720906919](https://github.com/negr666omg/bcm4350-fix/actions/runs/52720906919): the maintained diagnostic stack applied cleanly to all seven tested source refs.
- [CachyOS build run 52720906736](https://github.com/negr666omg/bcm4350-fix/actions/runs/52720906736): patched `debug.o`, `cfg80211.o`, brcmfmac and WCC compiled and linked.
- GitHub CI uses `modules_prepare`, so its `Module.symvers` is incomplete and MODPOST warnings are allowed for this compile smoke test. Its `vermagic` is not the user's installed `7.4.0-6-cachyos`. **Never install the GitHub artifact.** Use the exact-kernel local build helper for artifacts intended for a future runtime review.

## Research and evidence

- `INVESTIGATION.md` — dated findings, logs, current hypothesis, patch/build results and open issues.
- `RESEARCH.md` — broader source research and completed experiments.
- `EXTERNAL-RESEARCH-2026-12.md` — Linux/OpenBSD/FreeBSD and model-specific project research.
- `APPLE-FIRMWARE-ANALYSIS.md` and `APPLE-KEXT-STATIC-ANALYSIS.md` — Apple driver and firmware analysis, with strict separation of host driver, offload image and Linux firmware.
- `CLEAN-START.md` — safe clean-checkout workflow.
- `PATCH-TESTING.md` — patch application and build notes.
- `.github/workflows/patch-compat.yml` — source compatibility checks.
- `.github/workflows/brcmfmac-build.yml` — Clang build smoke test.

## Firmware safety

The installed `brcmfmac4350c2-pcie.bin` (7.35.180.133) is the only main firmware payload verified for this laptop. No replacement CLM/TXCAP or newer board-matched main firmware has been proven for MacBookPro14,1. Do not copy iPad BCM4350C2 or BCM4355/Hawaii calibration/firmware assets onto this board without exact board provenance and a controlled rollback plan.

The Apple `AirPortBrcmNIC` binary retained in this repository is a host-side macOS kext, not Linux firmware. Its 7.77 `4350pci-bmac` offload image is not the Linux main firmware; a previous substitution crashed the driver and must not be repeated.
