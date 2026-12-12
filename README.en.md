# Arc TOPLOONG StoragePanel

**Dynamic physical bay mapping, automatic hotplug remap, SES presence validation, drive compatibility refresh and persistent DSM StoragePanel for the TOPLOONG 4U 24-bay chassis.**

[中文](README.md) · [V3.1 installation & rollback](docs/integration-v31.md) · [Release notes](docs/release-v3.1.0.md)

## V3.2.0-rc2 — integrated M.2 layout

The [installer](toploong_integration_v32.sh) now embeds the native M.2 fix. With three controllers and a saved 1X1 layout, the TOPLOONG profile grows to 1X3 on startup. Larger saved layouts persist. No separate hotfix is needed. Keep the RC1 backup for an in-place upgrade. See the [procedure](docs/integration-v32.md) and [release notes](docs/release-v3.2.0-rc2.md). The standalone preview was observed on hardware. Integrated cold-boot validation is pending.

## V3.1 / v3.1.0 — hardware-validated on 2026-11-29

The recommended version for the exact tested setup is [V3.1](toploong_integration_v31.sh). It retains V3's guarded automatic ADD remap and replaces stale negotiated-linkrate checks with SES configuration/status/AES slot mapping and endpoint cross-checks. No manual RC1 authorization, synthetic udev ADD or native rule changes.

Verified: V3 same-bay remap, V3.1 runtime hotpatch and cross-bay remap from bay 3 to bay 4, stale node removal, native hotplugd ADD, correct DSM Disk ID and SATA classification, no observed changes to existing array membership. Persistent Arc installation, loader rebuild and DSM cold boot also passed: V3.1 deployed automatically, all three DTB hashes matched the earlier no-test-disk cold-boot baseline, and the 14 SATA disk mappings, array membership and panel configuration remained unchanged.

Upgrade from exact V3: DSM runtime `check/apply/restore` or Arc persistent `arc-check/arc-apply/arc-restore` followed by Build Loader and Boot DSM. V2/RC1 must first upgrade to V3. Stock/V1 requires the historical V2 prerequisite path. See the [complete guide](docs/integration-v31.md).

This is site-specific, not a general-purpose addon. Stale-slot removal is limited to bays 1–15 and the observed SES layout. Distinct replacement drive, bays 16–24 and concurrent hotplug remain unverified. Never remove an in-use disk or assume general RAID replacement safety.

Frozen script commit: `b2a716c59b436175a4487204dab7c882b1006e59`; Git blob SHA-1: `82db7e8cf006d340082ccea49d7b436f750e29aa`.

## Historical V2 baseline
![Real 24+1 layout screenshot from the earlier V2 panel validation](docs/storagepanel.webp)

## Integration V2 — hardware acceptance completed on 2026-11-27

- 24 horizontal front bays (6 × 4), physical IDs 1–24, internal SATA SSD at Disk 25, native M.2 area.
- Dynamic DTS generated from SAS bay_identifier and the current ATA port.
- Bounded sysfs readiness retries (up to 15 seconds) on hotplug; live additions are allowed only when existing mappings remain unchanged.
- Delayed systemd timer reuses Arc hdddb.service and diskcompat.sh to refresh compatibility without disabling DSM's compatibility checks.
- New Arc Control option TOPLOONG_24_Bay with preview, native configuration persistence and panel regeneration on boot.
- No kernel, LKM or HBA driver modifications.

### Tested environment

TOPLOONG 4U 24-bay SAS expander, HUANANZHI X99 CH8, Xeon E5-2650 v4, LSI 9207-8i (SAS2308 IT mode), Arc 4.2.11, DSM SA6400 / epyc7002 7.4.1-90080 (Linux 5.10.55+), StorageManager 1.1.0-2018, Intel Optane 16 GB.

Cold boot correctly mapped disks 1, 2, 5 and 25. An HGST disk was added as Disk 6 via an online DTS update and udev refresh; restarting hdddb.service resolved the unverified status. After deploying Integration V2, the maintainer confirmed the final reboot and fully automatic hotplug/compatibility acceptance using a 1.5 TB disk. Raw logs for that last run were not supplied; other hardware and all 24 individual slots have not been verified.

## Historical V2 installation

This is a **site-specific, version-locked hardware-tested integration**, not a universal one-click addon. The exact tested installer embeds PCIe paths, enclosure identity and an onboard SATA port. Do not bypass hash or topology checks.

Read the complete [installation and rollback guide](docs/integration-v2.md). The tested upgrade path is:

1. From the verified static DTS setup, install [Dynamic Disks V1](toploong_dynamic_install.sh).
2. In Arc Config Mode, run check then apply with [Integration V2](toploong_integration_v2.sh). V1 must already be installed, and no static DTS may remain.
3. Build Loader, boot DSM, enable the Arc Control patch service if necessary, select TOPLOONG_24_Bay and 1X1, then Apply.
4. Validate disks, existing pools and panel, then reboot and test a new noncritical disk.

Check [SHA256SUMS](SHA256SUMS). Do not reinstall V2 over a successful installation. A fresh-install path without the verified static DTS prerequisite has not been validated.

## Repository contents

The two installers and V1 source diff are in the repository root. Earlier standalone panel and static DTS files are retained for reference; see [legacy documentation](docs/legacy-static-en.md). The old DTS generator has not been independently hardware-tested.

## Historical V2 safety and limitations

Back up your data and loader image/configuration. Do not install during rebuilds or recovery. Do not initialize old disks while attempting migration. Live disk relocation/removal is intentionally not handled by the add-only guard. Unrecognized boot topology may fall back to stock numbering; inspect logs and actual Disk IDs. Arc or DSM updates may overwrite patches or fail version checks. Never bypass these checks.

Thanks to [Arc Loader](https://github.com/AuxXxilium/arc), Arc Control and AuxXxilium. The installer includes modified MIT-licensed Arc scripts with original notices preserved; see [third-party notices](THIRD_PARTY_NOTICES.md). No original DSM JavaScript or full system logs are distributed. This is an independent community project.
