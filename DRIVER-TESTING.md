# A1708 BCM4350 test-driver procedure

Target: Apple MacBookPro14,1 / A1708, BCM4350 PCIe (14e4:43a3). This is a guarded diagnostic-driver experiment, not a proven throughput fix.

## 1. Publish the kernel ABI snapshot once (no hardware mega-dump)

The full A1708 hardware mega-dump has already been collected. Do not run ./megadump.sh again for this driver build.

Update the existing checkout and publish only the missing kernel build metadata:

```bash
cd ~/bcm4350-fix
git switch dev/bcm4350-investigation
git pull --ff-only origin dev/bcm4350-investigation
./scripts/publish-kernel-abi.sh

Run this command as your normal user, **without sudo**. It creates and commits the archive through your own Git credentials; invoking it through sudo can leave root-owned files in `.git` or cause authentication problems.
```

This script captures only the running kernel .config, Module.symvers, generated Kbuild headers, stock core/WCC module identities, and the stock package module's `.gnu.linkonce.this_module` section size. It verifies that the loaded core module matches the package-owned module on disk. It reads `brcmfmac.ko*` and `brcmfmac-wcc.ko*` directly from `/usr/lib/modules/<kernel>/kernel/` with `modinfo <file>`; it deliberately avoids `modinfo -k`, because some systems restrict the module indexes to root. Do not chmod module indexes or run `depmod` just for this publisher. It does not publish the module binary or repeat hardware collection. It does not repeat DMI/PCIe/hardware inventory, query Wi-Fi, scan networks or collect kernel logs.

The resulting reports/kernel-abi-*.tar.gz is reused by every subsequent GitHub Actions patch build. Run this ABI-only capture again only after installing/updating the kernel or changing its build configuration, headers or symbol table.

## 2. Wait for the exact-ABI Actions artifact

Open [GitHub Actions — brcmfmac exact-ABI build](https://github.com/negr666omg/bcm4350-fix/actions/workflows/brcmfmac-build.yml).

The workflow reads the separate ABI-only archive, not the hardware mega-dump. Once that archive is pushed, the workflow will:
- restore the laptop's .config, Module.symvers, and normalized generated headers;
- compile with strict MODPOST (no unresolved-symbol warning override);
- verify exact vermagic;
- verify the freshly built WCC srcversion matches the laptop's installed WCC module;
- upload only brcmfmac.ko, its manifest and checksums.

Download the artifact ZIP named brcmfmac-a1708-<kernel>-exact-abi-test from a successful run. Do not use any older brcmfmac-cachyos-7.4-build artifact; its log shows missing Module.symvers, 225+ unresolved symbols and the wrong vermagic.

## 3. Install through the guarded installer

Download the ZIP to ~/Downloads, then:

```bash
cd ~/bcm4350-fix
./scripts/install-brcmfmac-test.sh ~/Downloads/<artifact-zip>.zip
```

The script automatically requests sudo. It accepts artifact format 2 only. It checks checksums, exact kernel release/vermagic, local config/symbol/header hashes, WCC srcversion, the package-owned stock core srcversion, the currently loaded stock core, and equality of the stock and candidate `.gnu.linkonce.this_module` section sizes. It aborts before writing anything if any check differs. Old format-1 artifacts are rejected.

It writes only /usr/lib/modules/<kernel>/updates/brcmfmac.ko. The distro's package-owned stock kernel/.../brcmfmac.ko.zst is never overwritten. The currently running driver is not unloaded or replaced.

Then reboot:

```bash
sudo reboot
```

## 4. Verify after reboot

```bash
cd ~/bcm4350-fix
./scripts/check-brcmfmac-runtime.sh
```

Check that modinfo -n brcmfmac selects updates/brcmfmac.ko and /sys/module/brcmfmac/srcversion matches its srcversion. Then repeat the same browser speed test with the same AP, location and test server. Capture iw dev wlan0 station dump while traffic is active.

The current patches improve reporting (HT/VHT ratespec, association IEs, selected firmware assets and retries). They do not force HT40/MCS and do not claim higher throughput.

## 5. Roll back to the stock package driver

```bash
cd ~/bcm4350-fix
./scripts/rollback-stock-brcmfmac.sh
sudo reboot
```

The rollback removes only the updates/brcmfmac.ko carrying the project's ownership marker. It runs depmod, checks that modinfo resolves the package-owned module under kernel/, and saves the removed test module under .work/driver-backups/. It does not modify the stock .ko.zst.

If desktop Wi-Fi fails after reboot, switch to a TTY and run the rollback script. If the running kernel cannot be booted, boot another installed kernel and remove only the marked updates/brcmfmac.ko from the affected kernel's module tree; leave the package-owned kernel/ file untouched.


## Emergency rollback from another installed kernel

If the test kernel itself will not boot, boot any other installed kernel, then pass the affected kernel release explicitly. Example:

```bash
cd ~/bcm4350-fix
./scripts/rollback-stock-brcmfmac.sh 7.4.0-6-cachyos
```

The script operates only on that kernel's module tree, checks the ownership marker, runs depmod for that release, and confirms that the package-owned module is selected. It does not alter the currently running kernel's loaded module.


## ABI failure history

The format-1 artifact from Actions run 52749865615 failed before PCI/firmware probe with:

```text
module brcmfmac: .gnu.linkonce.this_module section size must match the kernel's built struct module size at run time
```

Its section measured 1216 bytes. The exact source/config difference is not yet known. The updated publisher and workflow add a stock-module-size fingerprint and an unpatched-source reproducibility gate. Do not install the old artifact again. After pulling the updated project, publish a new ABI-only snapshot; do not run the hardware mega-dump again.
