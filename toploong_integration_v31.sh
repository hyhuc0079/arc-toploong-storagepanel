#!/bin/sh
# V3.1 hotpatch: exact V3 empty guard only. DSM runtime or Arc archive.
set -eu
umask 077
fail() { echo "ERROR: $*" >&2; exit 1; }
hash() { sha256sum "$1" | awk '{print $1}'; }
[ "$(id -u)" = 0 ] || fail 'root required'
A=${1:-check}
case "$A" in check|apply|restore|arc-check|arc-apply|arc-restore) ;; *) fail 'usage: check|apply|restore|arc-check|arc-apply|arc-restore' ;; esac
W=$(mktemp -d /tmp/toploong-v31.XXXXXX)
trap 'rm -rf "$W"' EXIT
cat >"$W/old" <<'OLD'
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
OLD
cat >"$W/new" <<'NEW'
# TOPLOONG V3.1 SES empty-bay guard, LSI 2U24 0500 / exact enclosure.
# Decode only the observed SES layout; unknown data fails closed.
_toploong_v31_parse() {
  LC_ALL=C awk '
    function hex(p,o,n,  j,s) {
      s=""; for(j=0;j<n;j++) s=s sprintf("%02x",b[p,o+j]); return s
    }
    function page(p,code,n, j) {
      if(count[p]!=n || b[p,0]!=code || 4+256*b[p,2]+b[p,3]!=n) return 0
      for(j=4;j<8;j++) if(b[p,j]!=b[1,j]) return 0
      return 1
    }
    { p=(FILENAME==ARGV[1]?1:(FILENAME==ARGV[2]?2:3))
      for(i=1;i<=NF;i++) {
        if($i !~ /^[0-9]+$/ || $i>255) bad=1
        b[p,count[p]++]=$i+0
      }
    }
    END {
      if(bad || !page(1,1,275) || !page(2,2,288) || !page(3,10,960)) exit 1
      # Primary enclosure, exact vendor/product/revision and type headers.
      if(hex(1,8,48)!="1100082c500605b0000272bf4c5349202020202032553234202020202020202020202020303530301122334455000000") exit 1
      if(hex(1,56,32)!="17180018191800160304001a040300171204001a1301001a0e01001c1801000c") exit 1
      # First group is 24 Array Device Slot elements; AES EIP indices
      # exclude the overall status element. Device Slot Number is byte 7.
      for(i=0;i<24;i++) {
        o=8+36*i
        if(hex(3,o,3)!="162200" || b[3,o+3]!=i ||
           hex(3,o+4,3)!="010000") exit 1
        slot=b[3,o+7]
        if(slot<0 || slot>23 || seen[slot]++) exit 1
        st=b[2,12+4*i]%16
        attached=hex(3,o+12,8); own=hex(3,o+20,8)
        zero="0000000000000000"
        # An empty record must independently agree in both SES pages.
        if(st==5) {
          if(b[3,o+11]!=0 || attached!=zero || own!=zero) exit 1
          state[slot]="empty"; addr[slot]="-"
        } else {
          if(b[3,o+11]!=1 || attached!="500605b0000272bf" ||
             own==zero || seenaddr[own]++) exit 1
          state[slot]="present"; addr[slot]="0x" own
        }
      }
      if(hex(3,872,8)!="1656000024400000" ||
         hex(3,880,8)!="500605b0000272bf") exit 1
      for(i=0;i<24;i++) print i+1,state[i],addr[i]
    }
  ' "$1" "$2" "$3"
}
_toploong_v31_table() (
  PATH=/usr/syno/bin:/usr/syno/sbin:/usr/local/bin:/usr/bin:/usr/sbin:/bin:/sbin:$PATH
  command -v sg_raw >/dev/null 2>&1 || exit 1
  t=$(mktemp -d /tmp/toploong-ses.XXXXXX) || exit 1
  trap 'rm -rf "$t"' EXIT
  enc=0x500605b0000272bf
  found=0
  for x in /sys/class/sas_device/expander-*; do
    [ -e "$x" ] || continue
    [ "$(cat "$x/sas_address" 2>/dev/null)" = "$enc" ] || continue
    exp=${x##*/}; found=$((found+1))
  done
  [ "$found" = 1 ] || exit 1
  found=0
  for x in /sys/class/sas_device/end_device-*; do
    [ -e "$x" ] || continue
    [ "$(cat "$x/enclosure_identifier" 2>/dev/null)" = "$enc" ] || continue
    [ "$(cat "$x/bay_identifier" 2>/dev/null):$(cat "$x/phy_identifier" 2>/dev/null)" = 0:36 ] || continue
    endpoint=${x##*/}; found=$((found+1))
  done
  [ "$found" = 1 ] || exit 1
  found=0
  for x in /sys/class/scsi_generic/sg*; do
    [ -e "$x" ] || continue
    [ "$(cat "$x/device/type" 2>/dev/null)" = 13 ] || continue
    real=$(readlink -f "$x/device") || exit 1
    case "$real" in */"$exp"/*/"$endpoint"/*) ;; *) continue ;; esac
    sg="/dev/${x##*/}"; sgpath="$x/device"; sg_real="$real"
    found=$((found+1))
  done
  [ "$found" = 1 ] && [ -c "$sg" ] || exit 1
  for page in 01 02 0a; do
    sg_raw -r 4096 -t 5 -o "$t/$page.bin" "$sg" 1c 01 "$page" 10 00 00 >/dev/null 2>&1 || exit 1
    [ -s "$t/$page.bin" ] || exit 1
    od -An -v -tu1 "$t/$page.bin" >"$t/$page" || exit 1
  done
  [ "$(readlink -f "$sgpath")" = "$sg_real" ] || exit 1
  _toploong_v31_parse "$t/01" "$t/02" "$t/0a" >"$t/table" || exit 1
  # Cross-check every registered endpoint and every SES-present record.
  # Unknown or unregistered present disks anywhere are conservatively rejected.
  : >"$t/live"
  for x in /sys/class/sas_device/end_device-*; do
    [ -e "$x" ] || continue
    e=$(cat "$x/enclosure_identifier" 2>/dev/null) || exit 1
    [ "$e" = "$enc" ] || continue
    bay=$(cat "$x/bay_identifier" 2>/dev/null) || exit 1
    phy=$(cat "$x/phy_identifier" 2>/dev/null) || exit 1
    [ "$bay:$phy" != 0:36 ] || continue
    case "$bay" in [0-9]|1[0-9]|2[0-3]) ;; *) exit 1 ;; esac
    [ "$phy" = "$((bay+4))" ] || exit 1
    addr=$(cat "$x/sas_address" 2>/dev/null) || exit 1
    printf '%s present %s\n' "$((bay+1))" "$addr" >>"$t/live" || exit 1
  done
  LC_ALL=C sort "$t/live" >"$t/live.sorted" || exit 1
  awk '$2=="present"' "$t/table" >"$t/present" || exit 1
  LC_ALL=C sort "$t/present" >"$t/present.sorted" || exit 1
  cmp -s "$t/live.sorted" "$t/present.sorted" || exit 1
  cat "$t/table"
)
_toploong_v3_empty() (
  # Preserve the previously validated 1..15 physical PHY range.
  case "$1" in [1-9]|1[0-5]) ;; *) exit 1 ;; esac
  slot=$1; phy=$((slot+3)); found=0
  for x in /sys/class/sas_device/expander-*; do
    [ -e "$x" ] || continue
    [ "$(cat "$x/sas_address" 2>/dev/null)" = 0x500605b0000272bf ] || continue
    found=$((found+1))
    e=${x##*/}; p="/sys/class/sas_phy/phy-${e#expander-}:$phy"
    [ "$(cat "$p/phy_identifier" 2>/dev/null)" = "$phy" ] || exit 1
    [ "$(cat "$p/sas_address" 2>/dev/null)" = 0x500605b0000272bf ] || exit 1
    [ "$(cat "$p/enable" 2>/dev/null)" = 1 ] || exit 1
  done
  [ "$found" = 1 ] || exit 1
  # Never trust negotiated_linkrate alone (stale after hot removal).
  table=$(_toploong_v31_table) || exit 1
  printf '%s\n' "$table" | awk -v s="$slot" '$1==s && $2=="empty" && $3=="-" {ok++} END{exit(ok!=1)}' || exit 1
  _log "TOPLOONG V3.1: SES and SAS endpoints confirm bay $slot empty"
  exit 0
)
NEW
patch_source() {
  S=$1
  [ -f "$S" ] && [ ! -L "$S" ] || fail 'not a regular disks.sh'
  grep -Fq 'TOPLOONG V3: automatic ADD candidate' "$S" || fail 'V3 automatic source required'
  [ "$(grep -Fc '/proc/$$/fd/3' "$S")" = 1 ] || fail 'V3 lock check mismatch'
  [ "$(grep -Fc '_toploong_v3_empty() (' "$S")" = 1 ] || fail 'empty guard anchor mismatch'
  [ "$(grep -Fc '_toploong_v3_empty "$slot"' "$S")" = 2 ] || fail 'expected both empty guard calls'
  sed -n '/^_toploong_v3_empty() ($/,/^)/p' "$S" >"$W/current"
  cmp -s "$W/current" "$W/old" || fail 'old function differs from exact V3'
  awk -v g="$W/new" '
    /^_toploong_v3_empty\(\) \($/ {
      while((getline l < g)>0) print l
      close(g); skip=1; next
    }
    skip {if($0==")") skip=0; next}
    {print}
    END{if(skip) exit 1}
  ' "$S" >"$W/patched" || fail 'patch generation failed'
  sh -n "$W/patched" || fail 'patched shell syntax failed'
  [ "$(grep -Fc '_toploong_v31_parse() {' "$W/patched")" = 1 ] || fail 'patch verification failed'
  [ "$(grep -Fc '_toploong_v3_empty "$slot"' "$W/patched")" = 2 ] || fail 'guard call verification failed'
}
# Live probe uses the same function text as the installed patch.
probe() {
  (
    _log() { printf '%s\n' "$*" >&2; }
    . "$W/new"
    _toploong_v31_table
  ) || fail 'SES probe failed (no write performed)'
}
case "$A" in
  arc-*)
    P3=${TOPLOONG_P3:-/mnt/p3}
    [ ! -e /usr/syno/bin/syno_slot_mapping ] || fail 'Arc mode only'
    [ -d "$P3/addons" ] && [ -d "$P3/users" ] || fail 'Arc partition missing'
    B="$P3/toploong-integration-backup-v31"
    V3="$P3/toploong-integration-backup-v3"
    D=$(find "$P3/addons" -type f -path '*/disks/all.tgz' -print)
    [ -f "$D" ] && [ ! -L "$D" ] || fail 'expected one disks archive'
    [ -f "$V3/hashes" ] && [ "$(cat "$V3/disks.path")" = "$D" ] || fail 'V3 backup missing'
    read before v3hash <"$V3/hashes"
    [ ! -e "$D.toploong-v31-new" ] || fail 'staging archive exists'
    if [ "$A" = arc-restore ]; then
      [ -f "$B/hashes" ] && [ -f "$B/disks.tgz" ] && [ "$(cat "$B/disks.path")" = "$D" ] || fail 'V3.1 backup missing'
      read prev after <"$B/hashes"
      [ "$prev" = "$v3hash" ] && [ "$(hash "$B/disks.tgz")" = "$prev" ] && [ "$(hash "$D")" = "$after" ] || fail 'archive hash mismatch'
      cp -p "$B/disks.tgz" "$D.toploong-v31-new"
      mv -f "$D.toploong-v31-new" "$D"
      sync; echo 'RESTORE OK: V3 archive restored; Build Loader'; exit 0
    fi
    [ "$(hash "$D")" = "$v3hash" ] || fail 'not exact installed V3 archive'
    [ ! -e "$B" ] || fail 'V3.1 backup already exists'
    mkdir "$W/disks"; tar -xzf "$D" -C "$W/disks"
    patch_source "$W/disks/root/usr/bin/disks.sh"
    echo 'ARC CHECK OK: V3 archive and patch verified (hardware probe requires DSM)'
    [ "$A" = arc-apply ] || exit 0
    cat "$W/patched" >"$S"
    tar -czf "$W/disks.tgz" -C "$W/disks" .
    mkdir "$B"
    cp -p "$D" "$B/disks.tgz"
    printf '%s\n' "$D" >"$B/disks.path"
    printf '%s %s\n' "$v3hash" "$(hash "$W/disks.tgz")" >"$B/hashes"
    [ "$(hash "$D")" = "$v3hash" ] || fail 'archive changed'
    cp -p "$W/disks.tgz" "$D.toploong-v31-new"
    mv -f "$D.toploong-v31-new" "$D"
    sync; echo 'ARC APPLY OK: Build Loader, then Boot DSM'; exit 0
    ;;
esac
[ -x /usr/syno/bin/syno_slot_mapping ] && [ -f /run/model.dtb ] || fail 'DSM runtime required'
S=/usr/bin/disks.sh
B=/tmp/toploong-v31-hotpatch
if [ "$A" = check ]; then
  patch_source "$S"
  echo 'BAY SES_STATE SAS_ADDRESS'
  probe
  echo 'CHECK OK: exact V3 guard, syntax and live SES/endpoints verified; no patch applied'
  exit 0
fi
# No udev replay; acquire the persistent V3 disks lock before swapping scripts.
[ -f /var/run/disks.lock ] && [ ! -L /var/run/disks.lock ] || fail 'V3 lock file missing'
udevadm settle --timeout=30 || fail 'udev not settled'
(
  flock -n 9 || fail 'disks.sh is busy'
  [ -f "$S" ] && [ ! -L "$S" ] || fail 'unexpected runtime script'
  [ ! -e "$S.toploong-v31-new" ] || fail 'staging file exists'
  if [ "$A" = restore ]; then
    [ -f "$B/disks.sh" ] && [ -f "$B/hashes" ] || fail 'runtime backup missing'
    read prev after <"$B/hashes"
    [ "$(hash "$B/disks.sh")" = "$prev" ] && [ "$(hash "$S")" = "$after" ] || fail 'runtime hash mismatch'
    cp -p "$B/disks.sh" "$S.toploong-v31-new"
    mv -f "$S.toploong-v31-new" "$S"
    echo 'RESTORE OK: V3 runtime script restored (DTB not rolled back)'
    exit 0
  fi
  [ ! -e "$B" ] || fail 'runtime backup already exists'
  prev=$(hash "$S")
  patch_source "$S"
  echo 'BAY SES_STATE SAS_ADDRESS'
  probe
  mkdir "$B"
  cp -p "$S" "$B/disks.sh"
  printf '%s %s\n' "$prev" "$(hash "$W/patched")" >"$B/hashes"
  [ "$(hash "$S")" = "$prev" ] || fail 'runtime script changed'
  cp -p "$S" "$S.toploong-v31-new"
  cat "$W/patched" >"$S.toploong-v31-new"
  sh -n "$S.toploong-v31-new" || fail 'staging syntax check failed'
  mv -f "$S.toploong-v31-new" "$S"
  echo 'APPLY OK: V3.1 runtime guard installed; no DTB or disk state changed'
  echo 'No event replay. Reboot may revert this runtime patch; use arc-apply for persistence.'
) 9</var/run/disks.lock
