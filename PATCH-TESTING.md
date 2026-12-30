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

Collect and publish the hardware mega-dump once for the initial machine inventory (already done for this laptop). Do not rerun it for routine driver changes. If an exact-ABI module build is needed, publish the separate ABI-only snapshot once:

```bash
./scripts/publish-kernel-abi.sh
```

The root script megadump.sh is only for the one-time hardware baseline. The ABI-only publisher verifies the correct branch and GitHub remote, refuses to run with unrelated uncommitted changes, reads stock core/WCC metadata directly from their package-owned `.ko*` files (not via root-only `modules.dep` indexes), copies only kernel build inputs into a compact archive, then commits and pushes only that archive. It does not call the hardware collector. All temporary and generated content remains inside this repository. The ABI archive contains no DMI inventory, Wi-Fi scan, PCI device dump or hardware report; GitHub Actions reuses it until the installed kernel build ABI changes.

The hardware collector is read-only. It does not build, install, load/unload modules, change networking, run a new Wi-Fi scan, or reboot. It captures the A1708/BCM4350 hardware, driver and firmware baseline. The ABI-only publisher separately copies the current kernel build inputs and module metadata without collecting hardware or Wi-Fi state.

## Patches maintained

1. `patches/0001-brcmfmac-rspec-and-assoc-diagnostics.patch` — report firmware STA_INFO v7 HT/VHT ratespecs and association HT IEs.
2. `patches/0002-brcmfmac-bcm4350-firmware-asset-log.patch` — report selected BCM4350 firmware/NVRAM/CLM/TXCAP assets.
3. `patches/0003-brcmfmac-expose-sta-info-tx-retries.patch` — expose validated firmware TX retry counters.

These patches improve observability. They do not force HT40/MCS, change firmware rate control, increase transmit power, replace firmware or guarantee higher throughput.

## GitHub Actions and module safety

- .github/workflows/patch-compat.yml checks the maintained patches against selected CachyOS, mainline, stable and LTS source refs.
- .github/workflows/brcmfmac-build.yml creates an A1708 test module only when a published reports/kernel-abi-*.tar.gz snapshot contains the exact kernel .config, Module.symvers and generated-header bundle.
- The job runs MODPOST strictly (no KBUILD_MODPOST_WARN=1). Before applying project patches, it builds the unpatched CachyOS source and requires exact stock core srcversion, vermagic, WCC srcversion and `.gnu.linkonce.this_module` size. It then builds the patched driver and requires the same module-structure size as the running stock kernel.
- If the required ABI evidence is missing, the workflow skips packaging. Publish it once with scripts/publish-kernel-abi.sh; do not rerun the hardware mega-dump. The workflow must never fall back to the old compile-only build.

Older artifacts named brcmfmac-cachyos-7.4-build are not installable: the recorded CI run had no Module.symvers, used KBUILD_MODPOST_WARN=1, suppressed more than 225 unresolved-symbol warnings, and produced vermagic 7.4.0-ga91cac057a7b-dirty, not the laptop's 7.4.0-6-cachyos.

The only supported test-install path is scripts/install-brcmfmac-test.sh. It accepts artifact format 2 only, verifies the package-owned stock module and the loaded stock driver's srcversion, compares the stock and candidate `.gnu.linkonce.this_module` section sizes, and checks the artifact checksum/local kernel fingerprints before placing the module in updates/; it never replaces the package-owned stock file. Use scripts/rollback-stock-brcmfmac.sh to remove only the project-managed override and return module selection to the package driver. Reboot is required to activate either selection.

The old artifact from run 52749865615 was rejected by the kernel because its `.gnu.linkonce.this_module` section was 1216 bytes and did not match runtime `sizeof(struct module)`. The exact root cause is not yet known. RANDSTRUCT is not the cause indicated by current evidence (`CONFIG_RANDSTRUCT_NONE=y`). Never reinstall the old format-1 artifact. The section-size parser also handles multi-digit ELF section indexes; CI covers both low- and high-index synthetic objects.

The current driver changes are diagnostic: STA_INFO v7 ratespec decoding, association HT IE logging, firmware-asset logging and retry reporting. They do not force HT40/MCS or promise increased throughput. A successful CI build is not a runtime test.


## What remains unproven

The actual negotiated HT MCS/NSS/bandwidth, TX retries under sustained traffic, and whether PCIe/firmware or crowded 2.4 GHz airtime is the main throughput bottleneck still need runtime evidence. The mega-dump is intended to gather the remaining read-only host-side evidence in one pass.

Do not unload/reload the running module, replace firmware, force reconnection or reboot for an experiment until the evidence is reviewed and a working fallback kernel/rollback path is prepared.


## 2026-12-30 — ABI guard and NVRAM audit CI

- CI run #82 passed both synthetic tests: module-struct-size.sh returns the exact special-section size, and check-a1708-nvram.sh distinguishes matching versus mismatching NVRAM devid.
- The job produced no driver artifact because the repository snapshot is still format 1. It intentionally skipped before source compilation; publish a fresh format-2 ABI-only snapshot with the updated publisher before expecting a build.
- The helper and NVRAM audit are read-only. No system firmware or configuration is modified by either.
