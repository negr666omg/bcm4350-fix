# Clean start — A1708 / BCM4350

The canonical workspace is `~/bcm4350-fix`. Keep all scripts, patches, reports, build outputs, backups and notes inside this directory.

## Expected local layout

```text
~/bcm4350-fix/
├── cachyos-7.4.0-5/       # existing local kernel source tree (Git-ignored)
├── megadump.sh            # one-command collect + GitHub publish
├── scripts/
├── patches/
├── reports/               # generated output (Git-ignored by default)
├── .work/                 # scratch and backups (Git-ignored)
└── *.md
```

The CachyOS source must stay at:

```text
~/bcm4350-fix/cachyos-7.4.0-5/
```

Do not download it again, move it back to `~/Downloads`, or add it to Git. The repository's `.gitignore` intentionally excludes the complete source tree.

## Update the project

Run from the existing checkout:

```bash
cd ~/bcm4350-fix
git switch dev/bcm4350-investigation
git pull --ff-only
git status --short --branch
```

The working tree should be clean before running the publisher. If you have an older untracked root-level `megadump.sh`, preserve it under `.work/` before pulling the Git-managed version:

```bash
mkdir -p .work
[ ! -e megadump.sh ] || git ls-files --error-unmatch megadump.sh >/dev/null 2>&1 || mv megadump.sh .work/megadump.local-backup.sh
git pull --ff-only
```

## One-time hardware inventory: A1708 mega-dump

```bash
./megadump.sh
```

This runs the read-only collector and then commits/pushes only the sanitized hardware archive it generated. It is the one-time hardware inventory for this laptop; do not rerun it for routine driver changes. It checks the branch, GitHub origin and working-tree cleanliness first. The archive is saved under `reports/a1708-megadump-*.tar.gz`.

The collector gathers DMI/hardware inventory, PCIe/IOMMU state, loaded and installed module metadata, Wi-Fi PHY/association/station statistics, available debugfs msgbuf counters, firmware/NVRAM identity and hashes, current-boot kernel errors, kernel config, `Module.symvers`, generated headers and checksums of the existing local driver source.

It does not:
- compile anything;
- install, unload, load or replace a kernel module;
- change Wi-Fi, NetworkManager, power-save, firmware or router settings;
- initiate a fresh Wi-Fi scan;
- reboot;
- copy Wi-Fi passwords, connection profiles, private keys or firmware binaries.

MAC/BSSID, SSID, serial/UUID and home-directory identifiers are redacted from the text report. The resulting archive is pushed to this public repository. Inspect it before publishing if you have unusual private information in kernel log messages.

## Build policy

Use GitHub Actions for patch compatibility and compile smoke tests. CI artifacts built without the matching full kernel `Module.symvers` and exact kernel build inputs are not modules for this laptop and must never be installed.

Local compilation is disabled by default. The old helper requires an explicit `ALLOW_LOCAL_BRCMFMAC_BUILD=1` opt-in; routine investigation should not use it.

## Safety boundary

Do not hot-replace the active `brcmfmac` module, unload it, force a disconnect, replace the installed firmware, or reboot into an unverified module. The previously observed firmware command timeouts make blind runtime testing especially inappropriate. Review source changes, module metadata and a rollback plan before any future runtime test.


## One-time kernel ABI snapshot for GitHub builds

The hardware mega-dump already contains the machine inventory. Exact external-module builds additionally need a reproducible snapshot of the installed kernel build ABI. Capture that separately, once per installed kernel/build configuration:

```bash
./scripts/publish-kernel-abi.sh

Run this command as your normal user, **without sudo**. It creates and commits the archive through your own Git credentials; invoking it through sudo can leave root-owned files in `.git` or cause authentication problems.
```

This publishes only .config, Module.symvers, generated build headers and stock core/WCC module metadata. The publisher reads the stock `.ko*` files directly instead of resolving names through module indexes, which may be root-readable only. Do not change index permissions or run `depmod` for this step. It does not repeat DMI/PCIe/Wi-Fi collection. GitHub Actions reuses the resulting reports/kernel-abi-*.tar.gz for subsequent driver source changes. Repeat only when the running kernel or its build ABI changes.
