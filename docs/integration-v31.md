# Integration V3.1 (v3.1.0) — 安装、验证与回滚 / Installation, validation and rollback

2026-11-29: single-disk same-bay and cross-bay automatic remap verified on the maintainer's DSM. V3.1 live hotpatch and subsequent Arc persistent installation, loader rebuild and cold boot verified.

## 适用范围 / Scope

Arc 4.2.11, DSM SA6400 7.4.1-90080-2, StorageManager 1.1.0-2018, X99-CH8, LSI 9207-8i IT, TOPLOONG 24-bay SAS expander LSI 2U24 0500. Exact HBA PCI path `0000:00:03.2,00.0`, onboard SATA `0000:00:11.4` port 3, enclosure `0x500605b0000272bf`. This is site-specific, not a universal addon. SES parser deliberately accepts only the observed page layout and enclosure identity. Stale-slot removal is restricted to bays 1–15; all 24 bays are displayed, not all individually verified.

Back up loader/config and data; do not install during RAID recovery. Use a healthy expendable test disk, not a production member. Stop on any check failure. Do not initialize or restore an old pool merely to test recognition.

## 1. 安装路径 / Upgrade paths

- Already on V3 automatic: proceed directly to V3.1 below.
- V2 or V3 RC1: in Arc Config Mode, use the exact [V3 installer](../toploong_integration_v3.sh), check then apply. V3 requires the matching V2 backup or the exact supported RC1 archive and V2 backup. Build Loader, boot DSM and verify. Then return to Arc for V3.1 or test the runtime hotpatch first.
- V1 or stock: follow [V2 installation](integration-v2.md) including its verified static DTS prerequisite, then V3, then V3.1. There is no validated generic fresh-install path. Keep the V2 StoragePanel configuration TOPLOONG_24_Bay-1X1.
- Do not run V3 RC1 on top of V3 or V3.1.

## 2. 下载 / Download exact validated script

In DSM (runtime) or Arc Config Mode (persistent), as root:

```sh
cd /tmp
curl -4 -fL --connect-timeout 10 --max-time 60 \
  https://raw.githubusercontent.com/hyhuc0079/arc-toploong-storagepanel/b2a716c59b436175a4487204dab7c882b1006e59/toploong_integration_v31.sh \
  -o toploong_integration_v31.sh
F=/tmp/toploong_integration_v31.sh
(printf 'blob %s\000' "$(wc -c < "$F" | tr -d ' ')"; cat "$F") | sha1sum
```

Expected Git blob SHA-1: `82db7e8cf006d340082ccea49d7b436f750e29aa`. This is the Git blob hash, not the plain file SHA-1. Use a trusted HTTPS path; do not bypass failed verification. The tested script is unchanged from commit b2a716c59b436175a4487204dab7c882b1006e59.

## 3. DSM 在线补丁 / Runtime hotpatch (optional)

With storage idle and topology settled:

```sh
sh /tmp/toploong_integration_v31.sh check
# Continue only on CHECK OK, correct SES table and topology.
sh /tmp/toploong_integration_v31.sh apply
```

Check reads SES via sg_raw, validates the exact V3 guard, shell syntax and live endpoint inventory. Apply takes the disks lock, backs up the original script to /tmp/toploong-v31-hotpatch/, and atomically replaces /usr/bin/disks.sh. It does not write DTBs or replay events. It may be overwritten on boot; /tmp backup is temporary. Do not hotplug while applying. This is optional, not a prerequisite for persistent install.

## 4. Arc 持久化 / Persistent installation

Boot Arc Config Mode with the test disk safely removed. Download and verify the script again. Existing V3 must be installed in the Arc archive even if DSM already has the V3.1 runtime patch.

```sh
sh /tmp/toploong_integration_v31.sh arc-check
# Expected ARC CHECK OK; stop on error.
sh /tmp/toploong_integration_v31.sh arc-apply
cat /mnt/p3/toploong-integration-backup-v31/hashes
```

Backup: /mnt/p3/toploong-integration-backup-v31/ (original V3 disks.tgz, path, before/after archive hashes). Arc check validates the installed archive hash and patch, not live hardware. Return to Arc menu, select **Build Loader** then **Boot DSM** (not Update Loader). No changes to StoragePanel, HDDDB, native udev rules, HBA firmware or disk contents are required.

## 5. 启动验收 / Cold boot validation

```sh
grep -nE '_toploong_v31_parse|_toploong_v31_table|SES and SAS endpoints' /usr/bin/disks.sh
sha256sum /etc/model.dtb /etc.defaults/model.dtb /run/model.dtb
synodisk --enum
cat /proc/mdstat
cat /usr/arc/storagepanel.conf
mkdir -p /tmp/toploong-v31-test
cat /proc/mdstat > /tmp/toploong-v31-test/baseline.mdstat
cp /run/model.dtb /tmp/toploong-v31-test/baseline.dtb
synodisk --enum > /tmp/toploong-v31-test/baseline.disks
```

Check three DTB hashes match, actual disk IDs and existing arrays are unchanged, and panel config remains TOPLOONG_24_Bay-1X1. Do not consider unexpected stock numbering a success.

## 6. 热插拔验收 / Hotplug acceptance

Test one disk at a time. Insert into an empty bay; wait for the native ADD and HDDDB refresh. Before removal verify that disk and its partitions are not array members, mounted, swapped or otherwise in use. Remove and let REMOVE settle. Reinsert in same bay, then (after safe removal) another verified empty bay. Do not fake ADD, set RC1 allow, trigger udev or create a pool for this test. Substitute the actual new device name below.

```sh
grep TOPLOONG /var/log/messages | tail -n 30
grep hotswap /var/log/messages | tail -n 10
dtc -I dtb -O dts /run/model.dtb 2>/dev/null | grep -A 8 'internal_slot@'
sha256sum /etc/model.dtb /etc.defaults/model.dtb /run/model.dtb
synodisk --enum
udevadm info --query=property --name=/dev/sata15 | grep SYNO_DEV_DISKPORTTYPE
cat /proc/mdstat
diff -u /tmp/toploong-v31-test/baseline.mdstat /proc/mdstat
```

Expected on cross-bay test: SES and SAS endpoints confirm old bay empty; automatic ADD candidate; old DTB node removed, new physical slot node present; native hotplugd ADD; SATA type and correct DSM Disk ID. Compare array membership (line ordering can differ). No unexpected array changes.

## 7. 回滚 / Rollback

Runtime only: `sh /tmp/toploong_integration_v31.sh restore` while storage and udev are settled. This restores the exact backed-up script, **not** the live DTB or disk state. Persistent: in Arc Config Mode, `sh /tmp/toploong_integration_v31.sh arc-restore`, then Build Loader and Boot DSM. V3.1 rollback restores V3, not V2. Subsequent rollback through V3/V2 must follow their own hash-verified backups; never blindly restore a stale DTB. After rollback verify actual topology and pools.

Emergency disable of guarded remap: create /run/toploong-v3.disable (does not disable legacy add-only path). Remove only after diagnosis; no replay is implied. Refusal means keep existing mapping and inspect logs; don't bypass guards.

## 8. 验收记录 / Evidence and limits

- V3 same-bay ADD/remap: 17:52:28–30, 2026-11-29 (+08:00), native hotplugd ADD and available-pool prompt.
- V3 cross-bay refusal: 17:54:38, empty bay 3 still reported 3.0 Gbit. SES page 02 status 05 and AES page 0a zero addresses distinguish it from present bay 4.
- V3.1 runtime: 18:14:39–44, SES checks passed twice in each guard invocation; candidate bay 4, other live maps unchanged; HDDDB refresh queued, native hotplugd ADD.
- DTB internal_slot@3 removed, internal_slot@4 ata_port 0x11; synodisk Disk id 4 /dev/sata15 ST31000528AS, udev SATA.
- 13 existing data arrays and Optane cache remained [1/1] [U]; md0/md1 retained existing [26/11]; no new rebuild reported. This is observational evidence, not a general guarantee.
- Persistent installation and cold boot PASS (2026-11-29): Arc archive check/apply succeeded; rebuilt loader deployed V3.1 functions automatically. All three DTB files matched SHA-256 `3948a0144941e117f326c1081ab3406199a5e66c7bce79cfe7f6e5877fad969f`, identical to the earlier no-test-disk cold-boot baseline. DSM enumerated Disk IDs 1, 2, 5–15, 25; bays 3 and 4 empty. All 13 data arrays and Optane cache retained [1/1] [U]; md0/md1 retained [26/11] with unchanged membership; no rebuild shown. Panel config remained TOPLOONG_24_Bay-1X1. The hash check is for cold boot, not the earlier live cross-bay transaction.
- Pending: different replacement disk, bays 16–24 removal, concurrent hotplug, unrelated hardware. No claim of general RAID replacement safety or atomic multi-file DTB transaction.
