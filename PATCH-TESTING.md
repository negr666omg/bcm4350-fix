# Patch testing and build policy

## Canonical workspace

All BCM4350 work is kept under `~/bcm4350-fix`. The existing local CachyOS source tree is:

```text
~/bcm4350-fix/cachyos-7.4.0-5/
```

Do not redownload it or move it elsewhere. The source directory is Git-ignored. Generated reports are under `reports/`; temporary build products and backups are under `.work/`. Both are ignored by default.

## Current recommended workflow

Update the existing checkout:

```bash
cd ~/bcm4350-fix
git switch dev/bcm4350-investigation
git pull --ff-only
```

Collect and publish the single sanitized diagnostic archive:

```bash
./megadump.sh
```

The root script verifies the correct branch and GitHub remote, refuses to run with unrelated uncommitted changes, calls `scripts/collect-a1708-megadump.sh`, then commits and pushes only the archive it just created. All temporary and generated content remains inside this repository.

The collector is read-only. It does not build, install, load/unload modules, change networking, run a new Wi-Fi scan, or reboot. It captures the current state of the A1708, BCM4350, driver, firmware and local kernel build inputs, including `.config`, `Module.symvers` and generated headers where available.

## Patches maintained

1. `patches/0001-brcmfmac-rspec-and-assoc-diagnostics.patch` — report firmware STA_INFO v7 HT/VHT ratespecs and association HT IEs.
2. `patches/0002-brcmfmac-bcm4350-firmware-asset-log.patch` — report selected BCM4350 firmware/NVRAM/CLM/TXCAP assets.
3. `patches/0003-brcmfmac-expose-sta-info-tx-retries.patch` — expose validated firmware TX retry counters.

These patches improve observability. They do not force HT40/MCS, change firmware rate control, increase transmit power, replace firmware or guarantee higher throughput.

## GitHub Actions and module safety

- `.github/workflows/patch-compat.yml` checks whether the maintained patches apply to the selected CachyOS, mainline, stable and LTS source refs.
- `.github/workflows/brcmfmac-build.yml` performs a Clang compile/link smoke test.
- CI uses `modules_prepare` and does not have the full matching `Module.symvers` from the user's installed kernel. Unresolved-symbol warnings may therefore be expected, and the CI `vermagic` does not match the user's running kernel.

**Never install a GitHub Actions module artifact on the MacBook.** A compile smoke test proves that the edited C files compile in that CI source context; it does not prove that the module matches the laptop's exact kernel ABI or works on its PCIe/firmware combination.

The optional `scripts/build-local-brcmfmac.sh` helper is disabled unless `ALLOW_LOCAL_BRCMFMAC_BUILD=1` is explicitly supplied. Routine diagnosis does not use it. If exact-kernel compilation ever becomes necessary, that must be a deliberate separate decision, not an automatic side effect of collecting diagnostics.

## What remains unproven

The actual negotiated HT MCS/NSS/bandwidth, TX retries under sustained traffic, and whether PCIe/firmware or crowded 2.4 GHz airtime is the main throughput bottleneck still need runtime evidence. The mega-dump is intended to gather the remaining read-only host-side evidence in one pass.

Do not unload/reload the running module, replace firmware, force reconnection or reboot for an experiment until the evidence is reviewed and a working fallback kernel/rollback path is prepared.
