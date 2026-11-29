# v3.1.0 — SES-aware automatic hotplug remap

2026-11-29 · Hardware-validated release for the documented single-machine configuration.

## Highlights

- Automatically remap the original block-disk ADD event, without RC1 manual authorization.
- Verify stale empty bays using SES configuration, status and additional element status, correlated by Device Slot Number and cross-checked against SAS endpoints. Fixes false refusal caused by stale PHY negotiated linkrate after hot removal.
- Preserve all other live mappings, non-SATA records, duplicate-port rejection, event identity, idle checks, lock serialization and pre-publish revalidation.
- DSM runtime hotpatch with backup and rollback; Arc persistent installation with archive checksum and rollback.
- Retain V2 StoragePanel and HDDDB integration. No synthetic ADD or changes to native udev rules.

## Hardware acceptance

TOPLOONG 24-bay LSI 2U24 0500 enclosure, X99-CH8, LSI 9207-8i IT, Arc 4.2.11 / SA6400 DSM 7.4.1-90080-2. V3 same-bay reinsertion and V3.1 runtime cross-bay remap from bay 3 to bay 4 verified. At 18:14:39–44 (+08:00), SES verified bay 3 empty, both candidate guards passed, native hotplugd ADD followed. Old slot 3 was removed, slot 4 port 0x11 was created, DSM Disk id 4 and udev SATA confirmed. Existing array membership remained as previously recorded; no new rebuild reported.

## Persistent deployment acceptance

2026-11-29: Arc archive check/apply, loader rebuild and DSM cold boot passed. V3.1 functions were automatically deployed. All three DTB copies matched SHA-256 `3948a0144941e117f326c1081ab3406199a5e66c7bce79cfe7f6e5877fad969f`, identical to the earlier no-test-disk boot baseline. All 14 SATA disk IDs, 13 data arrays, Optane cache, existing md0/md1 membership and TOPLOONG_24_Bay-1X1 configuration were retained. This verifies persistent deployment; the earlier live-remap three-DTB checksum was not collected.

## Installation

Read [installation, validation and rollback](integration-v31.md). Requires exact installed V3 automatic archive for persistent upgrade. V2/RC1 users upgrade to V3 first. Runtime check/apply is optional; persistent arc-check/arc-apply requires Build Loader and Boot DSM.

Frozen script: [toploong_integration_v31.sh](../toploong_integration_v31.sh), commit b2a716c59b436175a4487204dab7c882b1006e59, Git blob SHA-1 82db7e8cf006d340082ccea49d7b436f750e29aa.

## Known limits

This release is site-specific, not a universal addon. Stale-slot removal is limited to bays 1–15 and the observed SES layout. Replacement with a different drive, bays 16–24 removal and concurrent hotplug remain pending. No claim of universal RAID replacement safety. Never remove in-use disks, bypass checks or initialize a disk to fix mapping.
