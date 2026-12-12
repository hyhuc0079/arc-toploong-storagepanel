# TOPLOONG ARC Integration V3.2.0-rc2

## Changes

- Embedded the M.2 layout fix in the generated StoragePanel addon. The script handles existing TOPLOONG plain and gzip variants separately, preserving unrelated differences and the native PCIe card template.
- Corrected the SA6400 25-bay fallback to RACK_60_Bay. Automatic sizing includes NVMe controllers and retains larger saved layouts. Manual layouts support up to 16 slots.
- Added verified RC1 upgrades and chained archive restore. Keep the previous backup and latest pointer.
- Added bounded retries for failed Arc Control injection. Existing browser caches may require a new session.

## Verification and limits

Offline checks used copied Addons with a simulated root identity in a temporary P3 tree. Both clean installation and RC1 upgrade passed check, apply, repeat apply and byte-for-byte restore. A simulated DSM run with archived panel JavaScript expanded 1X1 to 1X3 and retained a manual 2X2 across a second invocation. JavaScript syntax passed Node checks. Run unit tests with `python3 -m unittest discover -s tests`.

The standalone 1X3 preview was verified on hardware. RC2 still needs Build Loader and DSM cold-boot validation, including disk IDs, md membership, UI loading and Arc Control integration. See [installation and rollback](integration-v32.md).
