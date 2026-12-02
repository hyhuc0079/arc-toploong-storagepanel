# TOPLOONG ARC Integration V3.2.0-rc1

## Added
- Structural ARC Addons adapter: inspect current addon archives and patch only when all expected anchors match.
- No fixed upstream archive hash requirement for disks or StoragePanel.
- Runtime discovery of the hashed Arc Control UI bundle via its source map.
- Combined staging of the 24+1 disk mapping, V3 automatic-remap guard, V3.1 SES empty-bay guard, StoragePanel profile, HDDDB refresh timer and Arc Control panel helper.
- Two-addon backup, post-write hash verification and guarded restore.

## Compatibility baseline
- ARC 4.2.16
- Addons 26.12.02
- HUANANZHI X99-CH8 / SA6400 / LSI 9207-8i IT / TOPLOONG 24-bay / LSI 2U24 0500

## Validation status
- The original dynamic disk patch's 10 hunks match the ARC Addons 26.12.02 disks.sh source.
- Installer includes isolated staging checks that execute the existing V3 and V3.1 archive check/apply paths before changing the real Addons archives.
- Hardware acceptance is **PENDING**: no V3.2 Build Loader / DSM cold-boot acceptance is claimed in this RC.
- V3.1 remains the last hardware-accepted stable version.
