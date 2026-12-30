# Agent instructions — BCM4350 / MacBookPro14,1

This repository is an ongoing, evidence-driven Linux Wi-Fi investigation. Treat these instructions as project requirements, not optional suggestions.

## Goal and target

Improve and correctly diagnose Wi-Fi on Apple MacBookPro14,1 (A1708, 2017) with Broadcom BCM4350 PCIe:
- PCI ID: `14e4:43a3`, revision `05`
- Apple subsystem: `106b:0170`
- Linux driver: in-tree `brcmfmac`
- Canonical branch: `dev/bcm4350-investigation`

The user wants technically sound progress, not speculative tweaks. The low-throughput root cause is **not yet established**. Separate reporting bugs, regulatory/channel availability, RF conditions, firmware behaviour and actual throughput.

## Read project context before changing anything

At the start of a task, inspect the current branch and read:
1. `README.md`
2. `INVESTIGATION.md` (especially the newest dated entries)
3. `PATCH-TESTING.md`
4. `RESEARCH.md`
5. `EXTERNAL-RESEARCH-2026-12.md`

For Apple firmware/kext work, also read `APPLE-FIRMWARE-ANALYSIS.md` and `APPLE-KEXT-STATIC-ANALYSIS.md`. For setup/build workflow, read `CLEAN-START.md` and the relevant scripts/workflows. Do not rely on an old chat summary when newer repository evidence exists.

## Workspace and preservation requirements

- All project scripts, patches, reports, logs, build outputs, backups and notes belong under `~/bcm4350-fix`.
- The existing local CachyOS source tree is `~/bcm4350-fix/cachyos-7.4.0-5`. **Do not download it again, move it, replace it, clean it, or overwrite it.** It is intentionally Git-ignored and is not an independent Git checkout.
- Keep generated work and backups under `.work/`; keep diagnostic output under `reports/`.
- Preserve the repository-root `AirPortBrcmNIC` binary. It is user-supplied macOS host-kext material for static analysis; never delete, rewrite, or treat it as Linux firmware.
- Never store credentials, passwords, private keys, Wi-Fi profiles or raw unredacted identifiers in the public repository.

## Safety and change-control rules

- Do not use `sudo ./megadump.sh`. Run it as the normal user. Root-owned report files break the workflow.
- `./megadump.sh` collects a read-only snapshot, creates a sanitized archive, commits it and pushes it to the public repository. Inspect the archive before publication when its content changes.
- Do not compile, install, replace, load, unload or blacklist kernel modules; do not alter firmware/NVRAM/regulatory settings; and do not reboot for a driver test without explicit user approval and a documented, practical rollback plan.
- Never install generic CI compile-smoke artifacts. The older brcmfmac-cachyos-7.4-build artifacts are explicitly non-installable.
- The only candidate test artifact is brcmfmac-a1708-<kernel>-exact-abi-test. It may be installed only through scripts/install-brcmfmac-test.sh, which verifies exact local .config, Module.symvers, generated-header hashes, vermagic, and stock WCC srcversion. Any mismatch must cause refusal.
- The current patch set is diagnostic and is not a proven throughput fix. The user must initiate the guarded installation and reboot; do not perform these actions on the user's behalf.
- Do not replace `brcmfmac4350c2-pcie` with the Apple kext's `4350pci-bmac` offload image. That is not Linux main firmware; a previous substitution crashed the driver.
- Do not copy CLM, TXCAP, NVRAM or firmware files from other BCM4350 board variants unless exact board provenance and compatibility are demonstrated.
- Do not add speculative NVRAM options such as `mimo_bw_cap` or `nmode` without source-level evidence.
- Bluetooth-off and power-save-off tests have already been tried without meaningful improvement. Do not repeat without a specific new hypothesis.
- Do not blame VPN/TUN/routing for a radio PHY symptom without evidence.

## Documentation is mandatory

Every meaningful change must be recorded in `INVESTIGATION.md` in a new dated, append-only section. Do not silently rewrite history. Record:
- date/time and the evidence or reason motivating the change;
- exact files, functions and behaviour changed;
- what was deliberately not changed;
- commands/tests run and their full outcome (pass, fail, skipped, not run);
- whether the result is compile-only, runtime-tested or merely a hypothesis;
- risks, rollback instructions and next unresolved questions.

Update `README.md`, `PATCH-TESTING.md` or research notes when their instructions or claims change. Give every nontrivial source/patch/workflow change a focused commit with a meaningful message. Preserve earlier records; correct them with a dated clarification instead of deleting them.

Never describe a hypothesis as a finding. Distinguish:
- **Observed** — directly present in a dump/log/source.
- **Verified** — reproduced or checked independently.
- **Hypothesis** — plausible but not demonstrated.
- **Rejected** — tested or disproven with a stated reason.

## Current baseline from mega-dump 2026-12-30 11:23:38 UTC

Archive: `reports/a1708-megadump-20261230-062338.tar.gz` (509,876 bytes; report.txt 95,235 bytes). It is committed in the public branch. The collector ran from parent commit `dc5e8288c67670c5591d4dbf461a4ac125260fd5`; the archive itself was then published in commit `730093fe099b5a9f92b1cef2684c494631de0101`.

Observed:
- Running kernel: `7.4.0-6-cachyos`; matching headers and full `Module.symvers` exist. Kernel was built with Clang/LLVM 23.1.7; `CONFIG_MODVERSIONS` is disabled.
- Loaded/installed stock core `brcmfmac` srcversion: `099C962907CEF43231D3E4D`.
- Loaded/installed `brcmfmac_wcc` srcversion: `48FEB72B5C763DD2CF59B61`.
- The local source tree contains the ratespec decoder, association HT-IE logging and TX-retry extraction markers. A local `brcmfmac.ko` exists with srcversion `2DA193E264D74A10EA93EF7`, vermagic `7.4.0-6-cachyos SMP preempt mod_unload`; it was **not loaded** in this snapshot. Do not assume its exact provenance or install it without review.
- Current association: 2.4 GHz channel 9 / 2452 MHz, **20 MHz width**, signal about `-42 dBm`. The AP's cached beacon advertises HT20/HT40 and secondary channel above; this does not mean the client negotiated HT40.
- An upstream HT40-announcement patch posted on 2026-12-28 was compared with this source. The laptop already exposes HT20/HT40 in `iw phy`, so that patch's specific capability-stripping failure mode is not observed; see section 15.
- `iw` reports RX 6 Mbit/s / TX 24 Mbit/s, but the currently loaded stock driver has the known legacy STA_INFO reporting limitation. These displayed values do not establish the true negotiated HT MCS/NSS/rate.
- Station counters: `tx failed: 2`; `ip -s link` showed 287 RX drops. These are cumulative snapshots, not a measured retry rate.
- `iw survey dump` returned no data; `ethtool -S` exposes no stats; debugfs ieee80211 was unavailable. Thus this dump does not quantify channel airtime or retries.
- Firmware selected: `brcmfmac4350c2-pcie`, version `7.35.180.133`, FWID `01-c45b39d6`. Optional CLM and TXCAP blobs are absent (`err=-2`); their impact on this 2.4-GHz throughput is unproven.
- The current PHY regulatory view marks 5-GHz channels disabled and reports phy country `99`, while the global domain is `RU`. Investigate separately; do not conflate this with the current 2.4-GHz speed symptom.
- PCIe is 2.5 GT/s x1 (the endpoint's reported maximum and current link); AER status bits are clear. Current-boot logs contain no brcmfmac DMA/AER failure explaining the symptom.
- Bluetooth is currently off. Power save was on at snapshot time, but an earlier power-save-off test did not improve throughput.

Do not infer a root cause from these observations. The stale cached scan/AP-load values are not a fresh RF survey.

## Collector caveat

The latest dump exposed a collector bug: `git -C cachyos-7.4.0-5 ...` walks upward and reports the parent workspace's Git branch/commit because the source directory has no `.git`. The collector must check for `$SOURCE_ROOT/.git` before querying source-tree Git metadata. Do not call the parent repository commit the source-tree revision.

## Preferred investigation order

1. Re-read the latest dump, source and maintained patches; verify each patch is already applied before attempting to apply it.
2. Review the local module's source provenance and compare its symbols/srcversion against the current source and stock module. Keep the stock module running unless the user approves a reversible runtime test.
3. Obtain trustworthy negotiated TX/RX rates, HT association request/response capabilities, actual channel width, and useful retry/airtime counters. The current stock `iw` display is insufficient.
4. Isolate one variable per test; capture before/after counters and throughput under comparable conditions.
5. Change firmware or regulatory state only after exact board-specific evidence.

Useful CI status for archive commit `730093fe099b5a9f92b1cef2684c494631de0101`:
- Patch compatibility: run `52739821186`, success.
- CachyOS 7.4 compile smoke test: run `52739821057`, success.
These results validate the CI workflows, **not** a runtime fix or an installable laptop module.


## Exact-kernel module installation and rollback

- scripts/install-brcmfmac-test.sh is the only supported installation path. It extracts only allowlisted files from a GitHub Actions ZIP, verifies checksums and local kernel build fingerprints, and writes only updates/brcmfmac.ko.
- The package-owned kernel/.../brcmfmac.ko.zst must never be overwritten or deleted. Keep the existing brcmfmac_wcc unchanged; installation requires its srcversion to match the build baseline.
- scripts/rollback-stock-brcmfmac.sh removes only an override carrying the exact managed_by=bcm4350-fix ownership marker, runs depmod, verifies the package module under kernel/ is selected, and asks the user to reboot. Never unload a live driver automatically.
- The hardware mega-dump is a one-time A1708 hardware/firmware/kernel inventory; do not ask the user to repeat it for source or driver changes.
- The exact build ABI is captured separately, once per installed kernel/build configuration, by scripts/publish-kernel-abi.sh. GitHub Actions reuses that archive for later patch builds. Recapture only after kernel/config/Module.symvers/generated-header changes.
- A successful CI build is not a runtime test. Follow DRIVER-TESTING.md, then collect runtime checks and a controlled throughput comparison. Never promise that reporting patches alone improve throughput.


## BCM4350-specific loader ABI gate (2026-12-30)

- A prior exact-vermagic candidate was rejected before device probe because `.gnu.linkonce.this_module` had a different size from the running kernel's `struct module`. The artifact's section was 1216 bytes; the actual stock size is now a required input, not a guess.
- RANDSTRUCT was checked and excluded for this kernel: `CONFIG_RANDSTRUCT_NONE=y`; missing seed/hash files are expected when RANDSTRUCT is disabled.
- Never install artifact format 1 or any artifact built before the stock struct-size gate.
- The current workflow must compile the unpatched CachyOS source first and match stock core `srcversion`, `vermagic`, WCC `srcversion`, and `.gnu.linkonce.this_module` size. After patches, the same struct-section size must still match.
- The ABI publisher captures only stock module fingerprints and temporary decompression output; it must not publish the module binary. It must read package-owned core/WCC `.ko*` files directly with `modinfo <file>`, not depend on `modinfo -k` or module indexes that may be mode 0600 root:root. Do not loosen system index permissions or run `depmod` to work around publisher lookup. The installer repeats the stock/candidate size check before writing an override.
- A successful CI job still does not prove runtime stability or improved throughput. Keep the stock driver active until the new gates pass and use the guarded installer/rollback only.


## BCM4350 driver/performance research updates (2026-12-30)

- Keep `brcmfmac` as the only supported Linux driver path for PCI ID `14e4:43a3`. OpenBSD `bwfm` is a reference only; do not install `brcmsmac` or legacy `broadcom-wl` on this device.
- The user's C2 model-specific NVRAM symlink already exists in the mega-dump. Do not duplicate it or claim it is missing.
- Missing optional CLM/TXCAP is not a proven cause of 2.4 GHz throughput on the user's 2.4 GHz-only AP.
- Never change NVRAM calibration or substitute a different chip's firmware without board-specific evidence.
- The actual next throughput data must include STA_INFO v7 TX/RX ratespec, MCS/NSS, bandwidth/GI and retry/failure counter deltas.
- The ELF section-size helper must locate .gnu.linkonce.this_module by section-name token rather than fixed awk columns, because GNU readelf may print [ 4] or [64]. CI must test both low and multi-digit section indexes before publishing a new ABI snapshot.


## BCM4350 NVRAM provenance rule (2026-12-30)

- The A1708's 14e4:43a3 is BCM4350. The previously used 5155-byte NVRAM hash 3534748e3002b261d9a762e6193151d6d6a96afe3a15e828740af609b5be250e belongs to Apple C-4355__s-C1 and contains devid=0x43dc (BCM4355). Do not describe it as proven A1708 calibration.
- A matching model-specific symlink only proves the filename exists; it does not prove the target data matches the device. Read-only audit via scripts/check-a1708-nvram.sh must precede any NVRAM A/B test.
- Do not copy a full NVRAM, TX power tables, .bin, CLM or TXCAP from BCM4355 or another BCM4350 Mac board. No exact MacBookPro14,1 14e4:43a3 NVRAM has been verified yet.
- Any no-text-NVRAM experiment must be reversible, retain a backup, account for generic fallback files, and record same-condition speed plus actual STA_INFO v7 rates/retries. It is not a permanent fix until measured.
