#!/bin/sh
# TOPLOONG V3 automatic-remap validation candidate, Arc Config Mode only.
# No changes to StoragePanel, HDDDB, HBA firmware or disk contents.
set -eu
P3=${TOPLOONG_P3:-/mnt/p3}
B2="$P3/toploong-integration-backup-v2"
BRC="$P3/toploong-integration-backup-v3rc1"
B3="$P3/toploong-integration-backup-v3"
fail() { echo "ERROR: $*" >&2; exit 1; }
hash() { sha256sum "$1" | awk '{print $1}'; }
[ "$(id -u)" = 0 ] || fail 'root required'
[ -d "$P3/addons" ] && [ -d "$P3/users" ] || fail 'Arc Config Mode required'
[ ! -e /usr/syno/bin/syno_slot_mapping ] || fail 'Do not run in DSM'
[ ! -e "$P3/users/model.dts" ] && [ ! -e "$P3/users/SA6400.dts" ] || fail 'Static DTS present'
A=${1:-check}
case "$A" in check|apply|restore) ;; *) fail 'usage: sh toploong_integration_v3.sh check|apply|restore' ;; esac
D=$(find "$P3/addons" -type f -path '*/disks/all.tgz' -print)
[ -f "$D" ] && [ ! -L "$D" ] || fail 'Expected exactly one disks addon archive'
[ -f "$B2/hashes" ] && [ -f "$B2/disks.path" ] || fail 'V2 integration backup missing'
[ "$(cat "$B2/disks.path")" = "$D" ] || fail 'V2 archive path mismatch'
read old_d old_p new_d new_p < "$B2/hashes"
[ ! -e "$D.toploong-v3-auto-new" ] || fail 'Stale staging archive'
if [ "$A" = restore ]; then
  [ -f "$B3/hashes" ] && [ -f "$B3/disks.tgz" ] && [ -f "$B3/disks.path" ] || fail 'V3 backup missing'
  [ "$(cat "$B3/disks.path")" = "$D" ] || fail 'V3 archive path mismatch'
  read before after < "$B3/hashes"
  [ "$(hash "$B3/disks.tgz")" = "$before" ] || fail 'Previous archive backup hash mismatch'
  [ "$(hash "$D")" = "$after" ] || fail 'Archive changed since V3 install'
  cp -p "$B3/disks.tgz" "$D.toploong-v3-auto-new"
  mv -f "$D.toploong-v3-auto-new" "$D"
  sync
  echo 'RESTORE OK: exact preceding disks archive restored. Build Loader again.'
  exit 0
fi
current=$(hash "$D")
BASE="$D"
if [ "$current" != "$new_d" ]; then
  [ -f "$BRC/hashes" ] && [ -f "$BRC/disks.path" ] && [ -f "$BRC/disks.tgz" ] || fail 'RC1 backup incomplete'
  [ "$(cat "$BRC/disks.path")" = "$D" ] || fail 'RC1 archive path mismatch'
  read rc_before rc_after < "$BRC/hashes"
  [ "$rc_before" = "$new_d" ] && [ "$current" = "$rc_after" ] &&
    [ "$(hash "$BRC/disks.tgz")" = "$new_d" ] || fail 'Current archive is neither exact V2 nor exact RC1'
  BASE="$BRC/disks.tgz"
fi
[ ! -e "$B3" ] || fail 'V3 backup already exists; inspect before retry'
W=$(mktemp -d /tmp/toploong-v3-auto.XXXXXX)
trap 'rm -rf "$W"' EXIT
mkdir "$W/disks"
tar -xzf "$BASE" -C "$W/disks"
S="$W/disks/root/usr/bin/disks.sh"
[ -f "$S" ] && [ ! -L "$S" ] || fail 'Unexpected disks source layout'
[ "$(grep -Fc '_toploong_live_add_only "${_TL_CANDIDATE}"' "$S")" = 1 ] || fail 'V2 guard anchor mismatch'
[ "$(grep -Fc '# The normal lookup also needs to confirm the physical slot, not just port.' "$S")" = 1 ] || fail 'V2 function anchor mismatch'
[ "$(grep -Fc 'cat "${_DTB_TMP}" >/etc/model.dtb' "$S")" = 1 ] || fail 'V2 commit anchor mismatch'
[ "$(grep -Fc 'checking add-only rebuild' "$S")" = 1 ] || fail 'V2 update anchor mismatch'
cat > "$W/guard" <<'TOPLOONG_V3_GUARD'
# TOPLOONG V3 automatic-remap validation candidate.
# Only a matching original block disk ADD context may change a live HBA mapping.
# No synthetic ADD, storage assembly, or hotplugd emulation.
# /run/toploong-v3.disable disables automatic remap (not legacy add-only).
_toploong_v3_context() {
  [ "$1" = add ] && [ "$2" = block ] && [ "$3" = disk ] &&
    [ "$4" = "/dev/$7" ] && [ "$5" = "$8" ] || return 1
  case "$6" in ''|*[!0-9]*) return 1 ;; esac
  case "$7" in sata[0-9]*|sd[a-z]*) ;; *) return 1 ;; esac
  case "$8" in /devices/*/block/"$7") return 0 ;; *) return 1 ;; esac
}
_toploong_v3_event() (
  e=$1
  real=$(readlink -f "/sys/block/$e") || exit 1
  [ -d "$real" ] || exit 1
  _toploong_v3_context "${_TL_V3_ACTION:-}" "${_TL_V3_SUBSYSTEM:-}" "${_TL_V3_DEVTYPE:-}" \
    "${_TL_V3_DEVNAME:-}" "${_TL_V3_DEVPATH:-}" "${_TL_V3_SEQNUM:-}" "$e" "${real#/sys}"
)
_toploong_v3_inventory() (
  for b in /sys/block/sata* /sys/block/sd*; do
    [ -e "$b" ] || continue
    n=${b##*/}
    path=$(readlink -f "$b/device") || exit 1
    pp=$(sed -n 's/^PHYSDEVPATH=//p' "$b/uevent") || exit 1
    _is_loader "$n" "$pp" && continue
    sbi=$(cat "$b/device/syno_block_info") || exit 1
    pci=$(printf '%s\n' "$sbi" | sed -n 's/^pciepath=//p')
    port=$(printf '%s\n' "$sbi" | sed -n 's/^ata_port_no=//p')
    case "$port" in ''|*[!0-9]*) exit 1 ;; esac
    slot=$(_toploong_slot "$b" "$pci" "$port" "$sbi") || exit 1
    dev=$(cat "$b/dev") || exit 1
    size=$(cat "$b/size") || exit 1
    [ "$size" -gt 0 ] || exit 1
    printf '%s %s %s %s %s %s %s\n' "$slot" "${pci#0000:}" "$port" "$n" "$path" "$dev" "$size"
  done
)
# Decode only exact, tested AHCI SATA record shape; refuse unfamiliar variants.
# Output slot, normalized PCI, decimal port. Other records remain protected
# by byte-for-byte normalized comparison.
_toploong_v3_maps() {
  awk '
    $1 ~ /^internal_slot@/ && $0 ~ /protocol_type = "sata";/ {
      if (NF!=16 || $2!="{" || $3!="protocol_type" || $4!="=" ||
          $5!="\"sata\";" || $6!="ahci" || $7!="{" ||
          $8!="pcie_root" || $9!="=" || $11!="ata_port" || $12!="=" ||
          $14!="internal_mode;" || $15!="};" || $16!="};") exit 1
      s=$1; sub(/^internal_slot@/,"",s)
      if (s !~ /^([1-9]|1[0-9]|2[0-5])$/) exit 1
      pci=$10; sub(/^"/,"",pci); sub(/";$/,"",pci); sub(/^0000:/,"",pci)
      if (pci!="00:03.2,00.0" && pci!="00:11.4") exit 1
      h=$13
      if (h !~ /^<0x[0-9a-fA-F]+>;$/) exit 1
      sub(/^<0x/,"",h); sub(/>;$/,"",h)
      p=0; h=tolower(h)
      for(i=1;i<=length(h);i++) p=p*16+index("0123456789abcdef",substr(h,i,1))-1
      if (p>255 || (s==25 && (pci!="00:11.4" || p!=3)) ||
          (s!=25 && pci!="00:03.2,00.0") || slot[s]++ || port[pci SUBSEP p]++) exit 1
      print s,pci,p
      if(s==25) ssd=1
    }
    END {if(!ssd) exit 1}
  ' "$1"
}
_toploong_v3_idle() (
  b="/sys/block/$1"
  [ -d "$b" ] || exit 1
  # This is a conservative check, not proof that no raw/namespace user exists.
  for p in "$b" "$b"/*; do
    [ "$p" = "$b" ] || [ -f "$p/partition" ] || continue
    [ -d "$p/holders" ] && [ -r "$p/dev" ] || exit 1
    for h in "$p"/holders/*; do [ ! -e "$h" ] || exit 1; done
    mm=$(cat "$p/dev") || exit 1
    awk -v d="$mm" '$3==d {found=1} END{exit found}' /proc/self/mountinfo || exit 1
    n=${p##*/}
    grep -Eq "(^|[[:space:]])$n\\[" /proc/mdstat && exit 1
    awk -v d="/dev/$n" 'NR>1 && $1==d {found=1} END{exit found}' /proc/swaps || exit 1
  done
  exit 0
)
_toploong_v3_empty() (
  # Only bays 1..15 have the bay+4 PHY relation verified on this enclosure.
  # No negotiated link AND no SAS endpoint: unknown rate alone is insufficient.
  case "$1" in [1-9]|1[0-5]) ;; *) exit 1 ;; esac
  bay=$(($1 - 1)); phy=$((bay + 4))
  found=0
  for x in /sys/class/sas_device/expander-*; do
    [ -e "$x" ] || continue
    [ "$(cat "$x/sas_address" 2>/dev/null)" = 0x500605b0000272bf ] || continue
    found=$((found+1))
    e=${x##*/}; p="/sys/class/sas_phy/phy-${e#expander-}:$phy"
    [ "$(cat "$p/phy_identifier" 2>/dev/null)" = "$phy" ] || exit 1
    [ "$(cat "$p/sas_address" 2>/dev/null)" = 0x500605b0000272bf ] || exit 1
    [ "$(cat "$p/enable" 2>/dev/null)" = 1 ] || exit 1
    case "$(cat "$p/negotiated_linkrate" 2>/dev/null)" in
      Unknown|'Phy enabled; unknown link rate') ;;
      *) exit 1 ;;
    esac
  done
  [ "$found" = 1 ] || exit 1
  for x in /sys/class/sas_device/end_device-*; do
    [ -e "$x" ] || continue
    enc=$(cat "$x/enclosure_identifier" 2>/dev/null) || exit 1
    [ "$enc" = 0x500605b0000272bf ] || continue
    ep=$(cat "$x/phy_identifier" 2>/dev/null) || exit 1
    eb=$(cat "$x/bay_identifier" 2>/dev/null) || exit 1
    [ "$ep" != "$phy" ] || exit 1
    # SES endpoint bay 0, PHY 36 is not a drive.
    [ "$eb" != "$bay" ] || [ "$eb:$ep" = 0:36 ] || exit 1
  done
  exit 0
)
_toploong_live_v3() (
  _toploong_live_add_only "$1" && exit 0
  deny() { _log "TOPLOONG V3: refusing: $*"; exit 1; }
  command -v flock >/dev/null 2>&1 && [ -e /proc/$$/fd/3 ] || deny 'no disks lock'
  [ ! -e /run/toploong-v3.disable ] && [ ! -L /run/toploong-v3.disable ] || deny 'automatic remap disabled'
  event=${_UPD:-}
  _toploong_v3_event "$event" || deny 'not matching original disk ADD context'
  _toploong_v3_idle "$event" || deny 'event disk in use or not ready'
  [ -s /run/model.dtb ] && cmp -s /run/model.dtb /etc/model.dtb &&
    cmp -s /run/model.dtb /etc.defaults/model.dtb || deny 'runtime DTB copies differ'
  t=$(mktemp -d /tmp/toploong-v3.XXXXXX) || exit 1
  trap 'rm -rf "$t"' EXIT
  cp /run/model.dtb "$t/baseline" || exit 1
  : >"$t/empty.bays" || exit 1
  for side in old new; do
    src="$1"; [ "$side" != old ] || src="$t/baseline"
    dtc -I dtb -O dts "$src" >"$t/$side.dts" 2>/dev/null || deny 'DTB decode failed'
    _toploong_tree_records "$t/$side.dts" >"$t/$side.records" || deny 'unrecognized tree'
    _toploong_v3_maps "$t/$side.records" >"$t/$side.maps" || deny 'unexpected SATA mapping format or duplicate'
    awk '!($1 ~ /^internal_slot@/ && $0 ~ /protocol_type = "sata";/)' "$t/$side.records" |
      LC_ALL=C sort >"$t/$side.other"
  done
  cmp -s "$t/old.other" "$t/new.other" || deny 'non-SATA records changed'
  _toploong_v3_inventory >"$t/live.raw" || deny 'unknown or incomplete live topology'
  LC_ALL=C sort "$t/live.raw" >"$t/live"
  awk 'NF!=7 || slots[$1]++ || ports[$2 SUBSEP $3]++ {bad=1} END{exit (bad || NR==0)}' "$t/live" || deny 'duplicate live slot/port'
  awk '{print $1,$2,$3}' "$t/live" | LC_ALL=C sort >"$t/live.maps"
  LC_ALL=C sort "$t/new.maps" >"$t/new.sorted"
  cmp -s "$t/live.maps" "$t/new.sorted" || deny 'candidate differs from live topology'
  eventslot=$(awk -v d="$event" '$4==d{print $1}' "$t/live")
  case "$eventslot" in [1-9]|1[0-9]|2[0-4]) ;; *) deny 'event is not a verified HBA bay' ;; esac
  # Only this ADD disk may change its mapping; other live disks are immutable.
  # A stale record may disappear only if its physical bay is verified empty.
  while IFS= read -r line; do
    grep -Fxq -- "$line" "$t/new.records" && continue
    slot=$(printf '%s\n' "$line" | awk '{s=$1;sub(/^internal_slot@/,"",s);print s}')
    old=$(awk -v s="$slot" '$1==s{print $2,$3}' "$t/old.maps")
    [ -n "$old" ] || deny 'unexpected old record'
    case "$old" in '00:03.2,00.0 '*) ;; *) deny 'non-HBA slot changed' ;; esac
    live=$(awk -v s="$slot" '$1==s{print $4}' "$t/live")
    if [ -n "$live" ]; then
      [ "$live" = "$event" ] || deny "another live disk in bay $slot"
    else
      _toploong_v3_empty "$slot" || deny "bay $slot not verified empty"
      printf '%s\n' "$slot" >>"$t/empty.bays" || exit 1
    fi
    owner=$(awk -v k="$old" '$2" "$3==k{print $4}' "$t/live")
    [ -z "$owner" ] || [ "$owner" = "$event" ] || deny 'old port owned by another live disk'
  done <"$t/old.records"
  while IFS= read -r line; do
    grep -Fxq -- "$line" "$t/old.records" && continue
    slot=$(printf '%s\n' "$line" | awk '{s=$1;sub(/^internal_slot@/,"",s);print s}')
    [ "$slot" = "$eventslot" ] || deny 'candidate modifies/adds another live bay'
  done <"$t/new.records"
  # Recheck empty PHYs and the full inventory, all DTBs and event usage.
  while IFS= read -r slot; do
    _toploong_v3_empty "$slot" || deny "bay $slot no longer verified empty"
  done <"$t/empty.bays"
  _toploong_v3_inventory >"$t/again.raw" || deny 'topology changed'
  LC_ALL=C sort "$t/again.raw" >"$t/again"
  cmp -s "$t/live" "$t/again" &&
    cmp -s "$t/baseline" /run/model.dtb &&
    cmp -s "$t/baseline" /etc/model.dtb &&
    cmp -s "$t/baseline" /etc.defaults/model.dtb &&
    [ ! -e /run/toploong-v3.disable ] && [ ! -L /run/toploong-v3.disable ] &&
    _toploong_v3_event "$event" && _toploong_v3_idle "$event" || deny 'state changed'
  _log "TOPLOONG V3: automatic ADD candidate for $event bay $eventslot; other live maps unchanged"
  exit 0
)
TOPLOONG_V3_GUARD
# Patch the exact installed V2 without altering other addon files.
awk -v g="$W/guard" '
  /^# The normal lookup also needs to confirm the physical slot, not just port\.$/ {
    while ((getline l < g)>0) print l
    close(g)
  }
  {print}
  NR==1 {
    print "_TL_V3_ACTION=${ACTION:-}; _TL_V3_SUBSYSTEM=${SUBSYSTEM:-}; _TL_V3_DEVTYPE=${DEVTYPE:-}"
    print "_TL_V3_DEVNAME=${DEVNAME:-}; _TL_V3_DEVPATH=${DEVPATH:-}; _TL_V3_SEQNUM=${SEQNUM:-}"
  }
' "$S" > "$W/with-guard"
sed 's/! _toploong_live_add_only "${_TL_CANDIDATE}"/! _toploong_live_v3 "${_TL_CANDIDATE}"/;
     s/checking add-only rebuild/checking V3 guarded rebuild/;
     s/TOPLOONG: refusing live remap; existing tree retained; inspect and reboot/TOPLOONG V3: refusing live remap; existing tree retained; inspect and reboot/' "$W/with-guard" > "$W/with-calls"
# Repeat guard against the actual binary immediately before existing V2 publish.
awk '
  /cat "\$\{_DTB_TMP\}" >\/etc\/model.dtb/ {
    print "    if [ \"${_TL_MODE}\" = 1 ] && [ \"${_TL_ACTION}\" = \"--update\" ]; then"
    print "      if ! _toploong_live_v3 \"${_DTB_TMP}\"; then"
    print "        _log \"TOPLOONG V3: final check failed; DTB unchanged\""
    print "        rm -f \"${DEST}\" \"${_DTB_TMP}\""
    print "        return 1"
    print "      fi"
    print "    fi"
  }
  {print}
' "$W/with-calls" > "$W/patched"
[ "$(grep -Fc '! _toploong_live_v3 "${_TL_CANDIDATE}"' "$W/patched")" = 1 ] || fail 'Guard patch failed'
[ "$(grep -Fc '! _toploong_live_v3 "${_DTB_TMP}"' "$W/patched")" = 1 ] || fail 'Final guard patch failed'
# The stock EXIT trap unlinks the flock inode while waiters may still hold
# it open. Keep the lock file persistent so later ADD events share one inode.
[ "$(grep -Fc 'trap '\''flock -u 3; rm -f "$LOCKFILE"'\''' "$W/patched")" = 1 ] || fail 'flock trap anchor mismatch'
[ "$(grep -Fc 'trap '\''exec 3>&-; rm -f "$LOCKFILE"'\''' "$W/patched")" = 1 ] || fail 'busybox lock trap anchor mismatch'
sed 's/flock -u 3; rm -f "$LOCKFILE"/flock -u 3/; s/exec 3>\&-; rm -f "$LOCKFILE"/exec 3>\&-/' "$W/patched" > "$W/locked"
mv "$W/locked" "$W/patched"
sh -n "$W/patched" || fail 'Patched shell syntax failed'
[ "$(grep -Fc '/proc/$$/fd/3' "$W/patched")" = 1 ] || fail 'Lock PID literal lost'
[ "$(grep -Fc '_TL_V3_ACTION=${ACTION:-}' "$W/patched")" = 1 ] || fail 'ADD context capture missing'
# Pure context tests, no live disks or sysfs writes.
sed -n '/^_toploong_v3_context() {$/,/^}$/p' "$W/guard" > "$W/context"
cat >>"$W/context" <<'CONTEXT_TEST'
p=/devices/mock/block/sata15
_toploong_v3_context add block disk /dev/sata15 "$p" 123 sata15 "$p" || exit 1
if _toploong_v3_context change block disk /dev/sata15 "$p" 123 sata15 "$p"; then exit 1; fi
if _toploong_v3_context add block partition /dev/sata15 "$p" 123 sata15 "$p"; then exit 1; fi
if _toploong_v3_context add block disk /dev/sata14 "$p" 123 sata15 "$p"; then exit 1; fi
if _toploong_v3_context add block disk /dev/sata15 "$p" "" sata15 "$p"; then exit 1; fi
if _toploong_v3_context add block disk /dev/sata15 "$p" 123 sata15 /devices/other/block/sata15; then exit 1; fi
exit 0
CONTEXT_TEST
sh "$W/context" || fail 'ADD context self-test failed'
# Test the strict record parser on the known decompiled node format.
sed -n '/^_toploong_v3_maps() {$/,/^}$/p' "$W/guard" > "$W/parser"
cat >>"$W/parser" <<'PARSER_TEST'
_toploong_v3_maps "$1"
PARSER_TEST
cat > "$W/records" <<'RECORDS'
internal_slot@25 { protocol_type = "sata"; ahci { pcie_root = "0000:00:11.4"; ata_port = <0x03>; internal_mode; }; };
internal_slot@3 { protocol_type = "sata"; ahci { pcie_root = "0000:00:03.2,00.0"; ata_port = <0x0f>; internal_mode; }; };
RECORDS
printf '%s\n' '25 00:11.4 3' '3 00:03.2,00.0 15' > "$W/expected"
sh "$W/parser" "$W/records" > "$W/result" && cmp -s "$W/expected" "$W/result" || fail 'Parser self-test failed'
cat "$W/records" "$W/records" > "$W/duplicate"
if sh "$W/parser" "$W/duplicate" >/dev/null; then fail 'Duplicate rejection test failed'; fi
cat "$W/patched" > "$S"
tar -czf "$W/disks.tgz" -C "$W/disks" .
echo 'CHECK OK: source/archive hashes, patch anchors, shell syntax, parser and ADD context self-tests passed.'
[ "$A" = apply ] || exit 0
mkdir "$B3"
cp -p "$D" "$B3/disks.tgz"
printf '%s\n' "$D" > "$B3/disks.path"
printf '%s %s\n' "$current" "$(hash "$W/disks.tgz")" > "$B3/hashes"
[ "$(hash "$D")" = "$current" ] || fail 'Archive changed before commit'
cp -p "$W/disks.tgz" "$D.toploong-v3-auto-new"
mv -f "$D.toploong-v3-auto-new" "$D"
sync
echo 'APPLY OK: V3 automatic-remap candidate installed. Build Loader, then Boot DSM.'
echo 'Automatic remap is limited to matching ADD context and one changed live disk. Native udev rules remain untouched. Validate on hardware before production use.'
