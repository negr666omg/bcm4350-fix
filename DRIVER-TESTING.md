# A1708 BCM4350 test-driver procedure

Target: Apple MacBookPro14,1 / A1708, BCM4350 PCIe (14e4:43a3). This is a guarded diagnostic-driver experiment, not a proven throughput fix.

## 1. Update and publish one fresh ABI mega-dump

Run as the normal user (never sudo ./megadump.sh):

```bash
cd ~/bcm4350-fix
git switch dev/bcm4350-investigation
git pull --ff-only origin dev/bcm4350-investigation
./megadump.sh
```

The new collector adds a normalized archive of the exact kernel's generated Kbuild headers, as well as .config, Module.symvers, the kernel release and the installed WCC srcversion. The root script commits and pushes the new report.

## 2. Wait for the exact-ABI Actions artifact

Open [GitHub Actions — brcmfmac exact-ABI build](https://github.com/negr666omg/bcm4350-fix/actions/workflows/brcmfmac-build.yml).

The workflow intentionally produces no installable artifact from the old mega-dump, because it lacks the full generated-header bundle. After the new mega-dump is pushed, the workflow will:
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

The script automatically requests sudo. It extracts only the expected files and checks artifact checksums, the installable manifest, exact running kernel release and full vermagic, local .config/Module.symvers/generated-header hashes, and the installed brcmfmac_wcc srcversion.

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
