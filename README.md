# BCM4350 Linux investigation

Research and targeted diagnostics for the Broadcom BCM4350 PCIe adapter in Apple MacBookPro14,1 / A1708 (2017, PCI ID `14e4:43a3`, subsystem `106b:0170`). The target is Linux's in-tree `brcmfmac` driver.

## Single workspace

The user's complete working directory is:

```text
~/bcm4350-fix/
├── cachyos-7.4.0-5/       # local CachyOS kernel source; ignored by Git
├── megadump.sh            # collect sanitized dump and publish it
├── scripts/               # collectors and build helpers
├── patches/               # maintained patch series
├── reports/               # generated output; ignored except published dump
├── .work/                 # local temporary/build backups; ignored
└── *.md                   # investigation notes and research
```

**All future BCM4350 work belongs under `~/bcm4350-fix`.** Do not put reports, builds, backups, logs, downloaded references, or scripts elsewhere. The local CachyOS tree must remain named `cachyos-7.4.0-5` at the repository root. It is intentionally excluded from Git so a multi-gigabyte source tree cannot be committed accidentally.

## One command: collect and publish the A1708 mega-dump

From the repository directory:

```bash
./megadump.sh
```

The script verifies the Git branch, origin remote and clean working tree; collects the read-only A1708 hardware/driver/kernel baseline; creates a sanitized archive under `reports/`; commits only that archive; and pushes it to the current investigation branch. This is a one-time hardware inventory, not a routine command for every driver iteration.

The collector captures:
- A1708 identity and hardware inventory (DMI, CPU, memory, PCIe, USB);
- BCM4350 PCI identity, link parameters, IOMMU association and loaded/installed module versions;
- wireless PHY capabilities, current association, station counters, cached scan output, interface statistics and available debugfs msgbuf counters;
- selected BCM4350 firmware/NVRAM/CLM/TXCAP filenames and hashes, plus a whitelist of relevant NVRAM board parameters;
- current-boot Broadcom, firmware, PCIe/AER, DMA and IOMMU kernel messages;
- the running kernel's config, `Module.symvers` and generated build headers where readable;
- hashes of relevant brcmfmac source files, plus source-tree Git metadata only when the source tree is an independent Git checkout.

The dump does **not** copy firmware payloads, Wi-Fi passwords, NetworkManager connection profiles, private keys or the whole kernel source tree. MAC/BSSID, SSID, serial/UUID and home-directory identifiers are redacted from the text report. The resulting archive is committed to this **public** GitHub repository, so review the generated report before publishing if your machine contains unusual identifying log messages.

The collector does not compile, install, load, unload or replace any module. It does not change networking, run a new Wi-Fi scan, alter firmware, or reboot.

## Local CachyOS source

Expected source path:

```text
~/bcm4350-fix/cachyos-7.4.0-5/
  drivers/net/wireless/broadcom/brcm80211/brcmfmac/
```

The mega-dump checks this tree without downloading or modifying it. Git ignores the entire directory. Keep it in place; do not move it back to `~/Downloads`.

## Driver patches

1. `patches/0001-brcmfmac-rspec-and-assoc-diagnostics.patch` — decode firmware STA_INFO v7 HT/VHT ratespecs while preserving legacy fallback; log association HT Capabilities/HT Operation IEs.
2. `patches/0002-brcmfmac-bcm4350-firmware-asset-log.patch` — log selected BCM4350 firmware, NVRAM, CLM/TXCAP assets, TCM and board data.
3. `patches/0003-brcmfmac-expose-sta-info-tx-retries.patch` — expose firmware TX retry counters after version/length validation.

These are diagnostic/reporting changes. They do **not** force HT40/MCS, change firmware rate control, increase transmit power, replace firmware, or guarantee more throughput.

## Build and test policy

The previous GitHub Actions artifacts named brcmfmac-cachyos-7.4-build are compile-only smoke tests. Their recorded logs show missing Module.symvers, more than 225 unresolved-symbol warnings and a vermagic that does not match the laptop. Do not install them.

The initial mega-dump already provides the hardware and driver baseline. A separate one-time scripts/publish-kernel-abi.sh captures only the current kernel's .config, Module.symvers and normalized generated Kbuild headers, without repeating hardware collection. It reads stock core/WCC fingerprints directly from the package-owned module files, so it does not depend on unprivileged access to root-only `modules.dep` indexes. GitHub Actions reuses this ABI snapshot for subsequent source builds. The job fails closed if the bundle is missing or MODPOST reports unresolved symbols. It first compiles the **unpatched** CachyOS source and requires the stock core srcversion, vermagic, WCC srcversion, and `.gnu.linkonce.this_module` size to match the installed stock module; it then checks that the patched module preserves that exact runtime struct size. The installer repeats the stock/candidate section-size check before writing an override. The ELF helper locates .gnu.linkonce.this_module by name and handles both split and single-token readelf section indexes. The ABI snapshot contains module fingerprints only, never the stock binary.

After the ABI-only snapshot is pushed and the exact-ABI job succeeds, download its artifact ZIP and follow DRIVER-TESTING.md. The only supported install/rollback paths are:

- scripts/install-brcmfmac-test.sh — verifies the artifact against the local kernel build tree and installs only updates/brcmfmac.ko.
- scripts/check-brcmfmac-runtime.sh — read-only post-reboot module, station and kernel-log check.
- scripts/rollback-stock-brcmfmac.sh — removes only this project's marked override; the stock package module remains untouched.

The previously failed artifact format 1 is retired and must not be installed. New test artifacts require format 2 and the stock struct-size baseline. No CI artifact proves runtime stability or guarantees higher throughput. The maintained driver patches currently improve observability rather than force a faster PHY mode.


## Test-driver procedure

See DRIVER-TESTING.md for the one-time ABI-only capture, reusable GitHub build, guarded installation, post-reboot verification and stock-driver rollback.

## AI-agent instructions

- `AGENTS.md` is the canonical project context and mandatory safety/documentation policy for coding agents (not every AI tool auto-loads it).
- Agents must append findings and test results to `INVESTIGATION.md` for every meaningful change.

## Investigation notes

- `INVESTIGATION.md` — dated findings, logs, hypotheses and open questions.
- `RESEARCH.md` — kernel/driver source research and experiments.
- `EXTERNAL-RESEARCH-2026-12.md` — Linux/BSD and matching-model research.
- `APPLE-FIRMWARE-ANALYSIS.md` / `APPLE-KEXT-STATIC-ANALYSIS.md` — Apple driver and firmware analysis.
- `CLEAN-START.md` — clean-workspace setup.
- `PATCH-TESTING.md` — patch application and build notes.
- `.github/workflows/patch-compat.yml` — source compatibility checks.
- `.github/workflows/brcmfmac-build.yml` — exact-kernel-ABI brcmfmac test build; it waits for the separate one-time ABI snapshot.

## Firmware safety

The installed `brcmfmac4350c2-pcie.bin` (reported firmware version 7.35.180.133) is the only main firmware payload verified for this laptop. No replacement CLM/TXCAP or newer board-matched main firmware has been proven for MacBookPro14,1. Do not copy iPad BCM4350C2 or BCM4355/Hawaii calibration/firmware assets onto this board without exact board provenance and a controlled rollback plan.

The Apple `AirPortBrcmNIC` binary retained in this repository is a host-side macOS kext, not Linux firmware. Its 7.77 `4350pci-bmac` offload image is not the Linux main firmware; a previous substitution crashed the driver and must not be repeated.


## Research notes — December 30, 2026

No verified alternative Linux driver was found for BCM4350 PCIe `14e4:43a3`; use upstream `brcmfmac`. The C2 model-specific NVRAM symlink already exists on the target system. Missing CLM/TXCAP does not currently explain the 2.4 GHz throughput symptom. See [EXTERNAL-RESEARCH-2026-12.md](EXTERNAL-RESEARCH-2026-12.md) and [RESEARCH.md](RESEARCH.md) for cited community reports, firmware provenance, security notes and the next required STA_INFO v7 rate/retry measurements.


## NVRAM provenance warning — December 30, 2026

The existing C2 model-specific filename on the A1708 does not prove its contents are correct. The 5155-byte file currently documented in this investigation hashes to an Apple C-4355__s-C1 NVRAM and contains devid=0x43dc (BCM4355), while this Mac's card is 14e4:43a3 (BCM4350). This is a high-priority speed hypothesis, not a proven cause. Do not reuse BCM4355 data as an A1708 fix. Run the read-only audit script first; see EXTERNAL-RESEARCH-2026-12.md for sources and the reversible A/B plan.
