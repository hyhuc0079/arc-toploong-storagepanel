#!/bin/sh
# TOPLOONG ARC Integration V3.2.0-rc2
# ARC Config Mode only. Structural adapter for compatible ARC Addons releases.
# Offline archive checks only; hardware acceptance is still required.
set -eu
umask 077

VERSION='3.2.0-rc2'
P3=${TOPLOONG_P3:-/mnt/p3}
ACTION=${1:-check}
case "$ACTION" in check|apply|restore) ;; *) echo "usage: $0 check|apply|restore" >&2; exit 2 ;; esac

fail() { echo "ERROR: $*" >&2; exit 1; }
hash_file() { sha256sum "$1" | awk '{print $1}'; }
git_blob_sha1() {
  n=$(wc -c < "$1" | awk '{print $1}')
  { printf 'blob %s\000' "$n"; cat "$1"; } | sha1sum | awk '{print $1}'
}
find_one() {
  root=$1; pattern=$2; label=$3
  set -- $(find "$root" -type f -path "$pattern" -print)
  [ "$#" -eq 1 ] || fail "$label: expected one file, found $#"
  printf '%s\n' "$1"
}
find_named() {
  root=$1; name=$2
  set -- $(find "$root" -type f -name "$name" -print)
  [ "$#" -eq 1 ] || fail "$name: expected one payload file, found $#"
  printf '%s\n' "$1"
}

[ "$(id -u)" = 0 ] || fail 'root required'
[ ! -e /usr/syno/bin/syno_slot_mapping ] || fail 'run only in Arc Config Mode, not DSM'
[ -d "$P3/addons" ] && [ -d "$P3/users" ] || fail "Arc partition not found at $P3"
[ ! -e "$P3/users/model.dts" ] && [ ! -e "$P3/users/SA6400.dts" ] || fail 'static DTS exists in users; inspect/remove it before proceeding'

D=$(find_one "$P3/addons" '*/disks/all.tgz' 'disks addon')
P=$(find_one "$P3/addons" '*/storagepanel/all.tgz' 'storagepanel addon')
[ -f "$D" ] && [ ! -L "$D" ] || fail 'disks archive is not a regular file'
[ -f "$P" ] && [ ! -L "$P" ] || fail 'storagepanel archive is not a regular file'
LATEST="$P3/toploong-integration-backup-v32.latest"

if [ "$ACTION" = restore ]; then
  [ -f "$LATEST" ] || fail 'V3.2 backup pointer not found'
  BNAME=$(cat "$LATEST")
  case "$BNAME" in toploong-integration-backup-v32-*) ;; *) fail 'invalid V3.2 backup pointer' ;; esac
  case "$BNAME" in */*|*..*) fail 'unsafe V3.2 backup pointer' ;; esac
  B="$P3/$BNAME"
  [ -f "$B/hashes" ] && [ -f "$B/disks.tgz" ] && [ -f "$B/storagepanel.tgz" ] || fail 'V3.2 backup incomplete'
  [ "$(cat "$B/disks.path")" = "$D" ] && [ "$(cat "$B/storagepanel.path")" = "$P" ] || fail 'addon archive path changed'
  read old_d old_p new_d new_p < "$B/hashes"
  [ "$(hash_file "$B/disks.tgz")" = "$old_d" ] && [ "$(hash_file "$B/storagepanel.tgz")" = "$old_p" ] || fail 'saved original archive hash mismatch'
  [ "$(hash_file "$D")" = "$new_d" ] && [ "$(hash_file "$P")" = "$new_p" ] || fail 'installed archives changed; refusing rollback'
  if [ -f "$B/previous" ]; then
    PREV=$(cat "$B/previous")
    case "$PREV" in */*|*..*) fail 'unsafe backup chain' ;; toploong-integration-backup-v32-*) ;; *) fail 'invalid previous backup' ;; esac
    read prev_d prev_p prev_new_d prev_new_p < "$P3/$PREV/hashes"
    [ "$prev_new_d" = "$old_d" ] && [ "$prev_new_p" = "$old_p" ] || fail 'previous backup does not match RC1'
    printf '%s\n' "$PREV" > "$LATEST.new"
  fi
  cp -p "$D" "$D.toploong-v32-current"
  cp -p "$P" "$P.toploong-v32-current"
  cp -p "$B/disks.tgz" "$D.toploong-v32-restore"
  cp -p "$B/storagepanel.tgz" "$P.toploong-v32-restore"
  mv -f "$D.toploong-v32-restore" "$D"
  if ! mv -f "$P.toploong-v32-restore" "$P"; then
    mv -f "$D.toploong-v32-current" "$D"
    mv -f "$P.toploong-v32-current" "$P"
    fail 'restore commit failed; current archives reinstated'
  fi
  rm -f "$D.toploong-v32-current" "$P.toploong-v32-current"
  if [ -f "$B/previous" ]; then
    mv -f "$LATEST.new" "$LATEST"
  else
    rm -f "$LATEST"
  fi
  sync
  echo "RESTORE OK: previous ARC disks and storagepanel archives restored from $BNAME"
  echo 'Return to Arc menu, Build Loader, then Boot DSM.'
  exit 0
fi

# Upgrade a verified RC1 pair from its pristine inputs. Never patch patched disks.sh.
INPUT_D=$D
INPUT_P=$P
PREVIOUS=
ORIG_D=$(hash_file "$D")
ORIG_P=$(hash_file "$P")
if [ -f "$LATEST" ]; then
  LAST_NAME=$(cat "$LATEST")
  case "$LAST_NAME" in toploong-integration-backup-v32-*) ;; *) fail 'invalid existing V3.2 backup pointer' ;; esac
  case "$LAST_NAME" in */*|*..*) fail 'unsafe backup pointer' ;; esac
  LAST="$P3/$LAST_NAME"
  if [ -f "$LAST/hashes" ]; then
    read last_old_d last_old_p last_new_d last_new_p < "$LAST/hashes"
    if [ "$ORIG_D" = "$last_new_d" ] && [ "$ORIG_P" = "$last_new_p" ]; then
      [ "$(cat "$LAST/disks.path")" = "$D" ] && [ "$(cat "$LAST/storagepanel.path")" = "$P" ] || fail 'addon paths changed'
      [ "$(hash_file "$LAST/disks.tgz")" = "$last_old_d" ] && [ "$(hash_file "$LAST/storagepanel.tgz")" = "$last_old_p" ] || fail 'backup hash mismatch'
      case "$(head -1 "$LAST/manifest")" in
        "TOPLOONG ARC Integration V$VERSION")
          echo "TOPLOONG Integration V$VERSION already installed (backup $LAST_NAME)"
          exit 0 ;;
        "TOPLOONG ARC Integration V3.2.0-rc1")
          PREVIOUS=$LAST_NAME
          INPUT_D=$LAST/disks.tgz
          INPUT_P=$LAST/storagepanel.tgz
          echo 'Staging RC1 upgrade from verified stock archives' ;;
        *) fail 'unexpected installed version' ;;
      esac
    elif [ "$ORIG_D" = "$last_new_d" ] || [ "$ORIG_P" = "$last_new_p" ]; then
      fail 'only one installed archive matches the last backup'
    fi
  fi
fi

ARC_VERSION=$(cat /mnt/p1/ARC-VERSION 2>/dev/null || echo unknown)
ARC_BUILD=$(cat /mnt/p1/ARC-BUILD 2>/dev/null || echo unknown)
ADDONS_VERSION=$(cat "$P3/addons/VERSION" 2>/dev/null || echo unknown)
SCRIPT_DIR=$(CDPATH= cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d /tmp/toploong-v32.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
DEPS="$WORK/deps"
PAYLOAD="$WORK/payload"
mkdir -p "$DEPS" "$PAYLOAD"

# Pin our own tested transformation logic, not upstream addon hashes.
BASE_URL='https://raw.githubusercontent.com/hyhuc0079/arc-toploong-storagepanel/9ee3786958c6ed9f9bcc5f7a34c653c37dcae173'
fetch_dep() {
  name=$1; expected=$2; out="$DEPS/$1"
  if [ -f "$SCRIPT_DIR/$name" ]; then
    cp "$SCRIPT_DIR/$name" "$out"
  else
    command -v curl >/dev/null 2>&1 || fail "curl missing; place $name beside this installer"
    curl -4 -fL --connect-timeout 10 --max-time 120 "$BASE_URL/$name" -o "$out" || fail "download failed: $name"
  fi
  [ "$(git_blob_sha1 "$out")" = "$expected" ] || fail "pinned project dependency hash mismatch: $name"
}
fetch_dep toploong_dynamic_disks.patch 1c185042740de461ce9f316e6348b16b37c90592
fetch_dep toploong_integration_v2.sh 483853405ebc12a4037ce0c8967897def88830e2
fetch_dep toploong_integration_v3.sh be2a6e34a3e8e188d117e32ec65974a30d011888
fetch_dep toploong_integration_v31.sh 82db7e8cf006d340082ccea49d7b436f750e29aa

# Extract the checksummed helper payload embedded in the signed-off V2 installer.
awk '
  /^base64 -d <<.*TOPLOONG_V2_PAYLOAD/ {copy=1; next}
  /^TOPLOONG_V2_PAYLOAD$/ {exit}
  copy {print}
' "$DEPS/toploong_integration_v2.sh" | base64 -d | tar -xzf - -C "$PAYLOAD" || fail 'cannot extract V2 helper payload'
[ -f "$PAYLOAD/SHA256SUMS" ] || fail 'V2 helper payload checksum manifest missing'
(cd "$PAYLOAD" && sha256sum -c SHA256SUMS) >/dev/null || fail 'V2 helper payload checksum failed'

HDDDB_SCRIPT=$(find_named "$PAYLOAD" 'toploong-hdddb-refresh.sh')
HDDDB_TIMER=$(find_named "$PAYLOAD" 'toploong-hdddb-refresh.timer')
HDDDB_SERVICE=$(find_named "$PAYLOAD" 'toploong-hdddb-refresh.service')
PANEL_HELPER=$(find_named "$PAYLOAD" 'toploong-panel.py')
CONTROL_HELPER=$(find_named "$PAYLOAD" 'toploong-control-panel.py')
CONTROL_SERVICE=$(find_named "$PAYLOAD" 'toploong-control-panel.service')

mkdir -p "$WORK/disks" "$WORK/panel"
tar -xzf "$INPUT_D" -C "$WORK/disks" || fail 'cannot extract current disks addon'
tar -xzf "$INPUT_P" -C "$WORK/panel" || fail 'cannot extract current storagepanel addon'
DS="$WORK/disks/root/usr/bin/disks.sh"
DI="$WORK/disks/install.sh"
PS="$WORK/panel/root/usr/bin/storagepanel.sh"
PI="$WORK/panel/install.sh"
for f in "$DS" "$DI" "$PS" "$PI"; do
  [ -f "$f" ] && [ ! -L "$f" ] || fail "unexpected addon archive layout: $f"
done

# Apply the 24+1 physical map only when every upstream patch hunk matches.
grep -Fq 'TOPLOONG' "$DS" && fail 'disks.sh already contains TOPLOONG code; restore stock Addons or update ARC first'
command -v patch >/dev/null 2>&1 || fail 'patch utility is required in Arc Config Mode'
(cd "$(dirname "$DS")" && patch --batch --forward --fuzz=0 -p0 < "$DEPS/toploong_dynamic_disks.patch") >/dev/null || fail 'dynamic 24+1 patch did not match this disks.sh; no archive changed'
grep -Fq '_toploong_slot() {' "$DS" || fail 'dynamic slot mapper missing after patch'
grep -Fq '_toploong_live_add_only' "$DS" || fail 'V2 add-only guard missing after patch'

# HDDDB refresh payload and persistent timer.
mkdir -p "$WORK/disks/root/usr/bin" "$WORK/disks/root/usr/lib/systemd/system/timers.target.wants"
cp "$HDDDB_SCRIPT" "$WORK/disks/root/usr/bin/toploong-hdddb-refresh.sh"
cp "$HDDDB_TIMER" "$WORK/disks/root/usr/lib/systemd/system/toploong-hdddb-refresh.timer"
cp "$HDDDB_SERVICE" "$WORK/disks/root/usr/lib/systemd/system/toploong-hdddb-refresh.service"
chmod 755 "$WORK/disks/root/usr/bin/toploong-hdddb-refresh.sh"
chmod 644 "$WORK/disks/root/usr/lib/systemd/system/toploong-hdddb-refresh.timer" "$WORK/disks/root/usr/lib/systemd/system/toploong-hdddb-refresh.service"
ln -sfn /usr/lib/systemd/system/toploong-hdddb-refresh.timer "$WORK/disks/root/usr/lib/systemd/system/timers.target.wants/toploong-hdddb-refresh.timer"

[ "$(grep -Fc 'cp -vpf /usr/bin/disks.sh /tmpRoot/usr/bin/disks.sh' "$DI")" = 1 ] || fail 'disks/install.sh late-copy anchor changed'
cat > "$WORK/disks-install.fragment" <<'FRAGMENT'
  mkdir -p /tmpRoot/usr/bin /tmpRoot/usr/lib/systemd/system /tmpRoot/usr/lib/systemd/system/timers.target.wants
  cp -pf /usr/bin/toploong-hdddb-refresh.sh /tmpRoot/usr/bin/
  cp -pf /usr/lib/systemd/system/toploong-hdddb-refresh.service /usr/lib/systemd/system/toploong-hdddb-refresh.timer /tmpRoot/usr/lib/systemd/system/
  ln -sfn /usr/lib/systemd/system/toploong-hdddb-refresh.timer /tmpRoot/usr/lib/systemd/system/timers.target.wants/toploong-hdddb-refresh.timer
FRAGMENT
awk -v frag="$WORK/disks-install.fragment" '
  index($0, "cp -vpf /usr/bin/disks.sh /tmpRoot/usr/bin/disks.sh") {
    print
    while ((getline l < frag)>0) print l
    close(frag)
    next
  }
  {print}
' "$DI" > "$WORK/disks-install.sh"
cat "$WORK/disks-install.sh" > "$DI"

# StoragePanel profile and 25-device count.
[ "$(grep -Ec '^HDD_BAY_LIST=\(' "$PS")" = 1 ] || fail 'StoragePanel HDD_BAY_LIST anchor changed'
awk '
  /^HDD_BAY_LIST=\(.*RACK_60_Bay$/ {
    sub(/RACK_60_Bay$/, "RACK_60_Bay TOPLOONG_24_Bay")
    profile++
  }
  {print}
  END {if(profile!=1) exit 1}
' "$PS" > "$WORK/panel-profile.sh" || fail 'could not add TOPLOONG_24_Bay profile'
cat "$WORK/panel-profile.sh" > "$PS"

[ "$(grep -Ec '^_hdd_bay_to_count\(\) \{$' "$PS")" = 1 ] || fail 'StoragePanel count helper anchor changed'
cat > "$WORK/panel-count.fragment" <<'FRAGMENT'
  [ "$1" = TOPLOONG_24_Bay ] && { echo 25; return; }
FRAGMENT
awk -v frag="$WORK/panel-count.fragment" '
  /^_hdd_bay_to_count\(\) \{$/ {
    print
    while ((getline l < frag)>0) print l
    close(frag)
    next
  }
  /IDX \/ 8 \+ 1/ {
    sub(/IDX \/ 8 \+ 1/, "(IDX + 7) / 8")
    ceiling++
  }
  /^  while .*IDX.*-le 60 .*do$/ {
    print "  if [ \"${_UNIQUE}\" = synology_epyc7002_sa6400 ] && [ \"${IDX:-0}\" = 25 ]; then echo TOPLOONG_24_Bay; return; fi"
    auto++
  }
  {print}
  END {if(auto!=1 || ceiling!=1) exit 1}
' "$PS" > "$WORK/panel-count.sh" || fail 'StoragePanel auto profile anchor changed'
cat "$WORK/panel-count.sh" > "$PS"

[ "$(grep -Fc '/usr/bin/arc-backup.sh take "${FILE_GZ}" || exit 0' "$PS")" = 1 ] || fail 'StoragePanel backup anchor changed'
cat > "$WORK/panel-custom-start.fragment" <<'FRAGMENT'
_TL_CUSTOM=0
_TL_LIVE_JS="${FILE_JS}"
if [ -z "${1:-}" ] && [ "${SAVED_HDD_BAY}" = TOPLOONG_24_Bay ]; then
  HDD_BAY=TOPLOONG_24_Bay
fi
if [ "${HDD_BAY}" = TOPLOONG_24_Bay ]; then
  [ "${_UNIQUE}" = synology_epyc7002_sa6400 ] || { echo 'TOPLOONG requires SA6400'; exit 1; }
  # Preserve Arc's saved/DTB capacity. Detect additional controllers on split PCIe cards.
  _TL_SIZE="${SSD_BAY}"
  if [ -n "${2:-}" ] && [ "${2^^}" != "$_TL_SIZE" ]; then echo 'Invalid manual M.2 layout'; exit 1; fi
  if [ -z "${2:-}" ]; then
    _TL_COUNT=0
    for _TL_NVME in /sys/class/nvme/nvme[0-9]*; do
      [ -d "$_TL_NVME" ] || continue
      _TL_COUNT=$((_TL_COUNT + 1))
    done
    [ "$_TL_SIZE" != 1X0 ] || _TL_SIZE=1X1
    if [ "$_TL_COUNT" -gt "$(_ssd_bay_to_count "$_TL_SIZE")" ]; then
      if [ "$_TL_COUNT" -le 8 ]; then _TL_SIZE="1X$_TL_COUNT"
      else _TL_SIZE="$(( (_TL_COUNT + 7) / 8 ))X8"; fi
    fi
  fi
  [[ "$_TL_SIZE" =~ ^[1-9][0-9]?X[1-9][0-9]?$ ]] && [ "$(_ssd_bay_to_count "$_TL_SIZE")" -le 16 ] || { echo "Invalid M.2 layout: $_TL_SIZE"; exit 1; }
  # Keep upstream sed at the known baseline. Resize only nativeMDot2 afterwards.
  SSD_BAY=1X1
  echo "TOPLOONG 24+1 M.2 target $_TL_SIZE"
  _TL_CUSTOM=1
  HDD_BAY=RACK_24_Bay
  _TL_WORK="$(mktemp -d /tmp/toploong-panel.XXXXXX)" || exit 1
  trap 'rm -rf "$_TL_WORK"' EXIT
  FILE_JS="${_TL_WORK}/stock.js"
fi
FRAGMENT
awk -v frag="$WORK/panel-custom-start.fragment" '
  /^echo "storagepanel set to / {
    print "[ \"$_TL_CUSTOM\" = 1 ] || " $0
    next
  }
  index($0, "arc-backup.sh take") && index($0, "FILE_GZ") && index($0, "|| exit 0") {
    print
    while ((getline l < frag)>0) print l
    close(frag)
    inserted++
    next
  }
  {print}
  END {if(inserted!=1) exit 1}
' "$PS" > "$WORK/panel-backup.sh" || fail 'StoragePanel backup insertion anchor changed'
cat "$WORK/panel-backup.sh" > "$PS"

# Replace only the final gzip publication; earlier calls initialize/wait for DSM files.
cat > "$WORK/panel-custom-final.fragment" <<'FRAGMENT'
if [ "${_TL_CUSTOM}" = 1 ]; then
  python3 /usr/bin/toploong-panel.py install-generated "${FILE_JS}" "${_TL_LIVE_JS}" "$_TL_SIZE" || exit 1
  SSD_BAY="$_TL_SIZE"
  HDD_BAY=TOPLOONG_24_Bay
else
  gzip -c "${FILE_JS}" >"${FILE_GZ}"
fi
FRAGMENT
awk -v frag="$WORK/panel-custom-final.fragment" '
  {line[NR]=$0}
  index($0, "gzip -c") && index($0, "FILE_JS") && index($0, "FILE_GZ") {last=NR; count++}
  END {
    if(count<1) exit 1
    for(i=1;i<=NR;i++) {
      if(i==last) {
        while ((getline l < frag)>0) print l
        close(frag)
      } else print line[i]
    }
  }
' "$PS" > "$WORK/panel-final.sh" || fail 'StoragePanel final gzip anchor changed'
cat "$WORK/panel-final.sh" > "$PS"

# Keep the pinned V2 profile and atomic writer. Replace the fixed publication step.
grep -q '^def install_generated(source, js):' "$PANEL_HELPER" || fail 'panel helper anchor changed'
sed -i "s/if digest(data) != EXPECTED:/if digest(data) not in (EXPECTED, '9224a6777d9e11ece479904a6684fcd2ce979f665713ddcd76265e1a9a98fa76'):/" "$PANEL_HELPER"
sed -i '/^def install_generated(source, js):/,$d' "$PANEL_HELPER"
cat >> "$PANEL_HELPER" <<'PYTHON'
import re
import sys

BACKUP = Path("/root/toploong-panel-rc2")

NATIVE = b'nativeMDot2:{slotClass:"native",slotLocation:"Native M.2",'
PROFILE = b'containerName:"TOPLOONG-24+1"'
GRID = re.compile(rb'(driveShape:"Mdot2-shape",major:"row",rowDir:"UD",colDir:"LR",driveSection:\[\{top:14,left:18,rowCnt:)\d+,colCnt:\d+(?=,xGap:6,yGap:6\}\]\})')


def resize(data, size):
    if not re.fullmatch(r'[1-9][0-9]?X[1-9][0-9]?', size):
        raise ValueError('Invalid M.2 dimensions')
    rows, cols = map(int, size.split('X'))
    if rows * cols > 16:
        raise ValueError('Too many M.2 slots')
    for marker in (PROFILE, NATIVE, b'RACK_25_Bay_1-M2X1'):
        if data.count(marker) != 1:
            raise ValueError('Missing or ambiguous TOPLOONG marker: %r' % marker)
    if MODEL.encode() not in data:
        raise ValueError('SA6400 missing')
    start = data.index(NATIVE)
    end = data.index(b'}', start) + 3
    part = data[start:end]
    match = GRID.search(part)
    if not match or len(part) > 600:
        raise ValueError('Unknown native M.2 layout')
    return data[:start+match.end(1)] + ('%d,colCnt:%d' % (rows, cols)).encode() + data[start+match.end():]


def backup_pair(js, old):
    # Keep both originals, even when DSM has different compressed content.
    key = digest((digest(old[0]) + digest(old[1])).encode())
    folder = BACKUP / key
    folder.mkdir(parents=True, exist_ok=True, mode=0o700)
    for name, data in zip((js.name, js.name + '.gz'), old):
        path = folder / name
        if not path.exists():
            with path.open('xb') as f:
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
        if path.read_bytes() != data:
            raise RuntimeError('Panel backup verification failed')
    print('Panel backup:', folder)


def install_generated(source, js, size):
    gz = Path(str(js) + '.gz')
    if any(p.is_symlink() or not p.is_file() for p in (js, gz)):
        raise ValueError('Expected regular JS and gzip files')
    old = js.read_bytes(), gz.read_bytes()
    plain = old[0], gzip.decompress(old[1])
    if all(PROFILE in data for data in plain):
        # Preserve independent DSM variants, including NVMe-volume changes.
        outputs = tuple(resize(data, size) for data in plain)
    else:
        if plain[0] != plain[1] or any(b'TOPLOONG' in d for d in plain):
            raise ValueError('Inconsistent unpatched StorageManager files')
        raw = source.read_bytes()
        out = resize(patch(raw), size)
        outputs = out, out
    target = outputs[0], (old[1] if outputs[1] == plain[1] else gzip.compress(outputs[1], mtime=0))
    def read():
        return js.read_bytes(), gz.read_bytes()
    if target != old:
        backup_pair(js, old)
    if read() != old:
        raise RuntimeError('Panel changed during staging')
    written = []
    try:
        for i, path in enumerate((js, gz)):
            if old[i] != target[i]:
                atomic_write(path, target[i])
                written.append((path, old[i]))
        if read() != target or gzip.decompress(target[1]) != outputs[1]:
            raise RuntimeError('Panel verification failed')
    except BaseException:
        for path, original in reversed(written):
            atomic_write(path, original)
        raise
    print('TOPLOONG 24+1 native M.2', size, digest(outputs[0]))


if __name__ == '__main__':
    if len(sys.argv) != 5 or sys.argv[1] != 'install-generated':
        raise SystemExit('usage: toploong-panel.py install-generated stock.js live.js ROWSxCOLS')
    install_generated(Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4])
PYTHON

# Discover Arc Control's hashed JS bundle at runtime instead of pinning its hash.
[ "$(grep -Fc "BUNDLE = 'arc-control.82f22778.js'" "$CONTROL_HELPER")" = 1 ] || fail 'Arc Control helper template changed'
[ "$(grep -Fc "    js=APP/'ui'/BUNDLE; gz=Path(str(js)+'.gz'); sm=Path(str(js)+'.map')" "$CONTROL_HELPER")" = 1 ] || fail 'Arc Control bundle discovery anchor changed'
sed -i "/^BUNDLE = 'arc-control.82f22778.js'$/d" "$CONTROL_HELPER"
sed -i "s|    js=APP/'ui'/BUNDLE; gz=Path(str(js)+'.gz'); sm=Path(str(js)+'.map')|__TOPLOONG_DYNAMIC_BUNDLE_DISCOVERY__|" "$CONTROL_HELPER"
cat > "$WORK/control-discovery.fragment" <<'FRAGMENT'
    candidates = sorted(p for p in (APP / 'ui').glob('arc-control.*.js') if Path(str(p) + '.map').is_file())
    if len(candidates) != 1:
        raise RuntimeError('Arc Control UI bundle/map is not unique')
    js = candidates[0]
    BUNDLE = js.name
    gz = Path(str(js) + '.gz')
    sm = Path(str(js) + '.map')
FRAGMENT
awk -v frag="$WORK/control-discovery.fragment" '
  /__TOPLOONG_DYNAMIC_BUNDLE_DISCOVERY__/ {
    while ((getline l < frag)>0) print l
    close(frag)
    next
  }
  {print}
' "$CONTROL_HELPER" > "$WORK/control-helper.py"
cat "$WORK/control-helper.py" > "$CONTROL_HELPER"

mkdir -p "$WORK/panel/root/usr/bin" "$WORK/panel/root/usr/lib/systemd/system/multi-user.target.wants"
cp "$PANEL_HELPER" "$WORK/panel/root/usr/bin/toploong-panel.py"
cp "$CONTROL_HELPER" "$WORK/panel/root/usr/bin/toploong-control-panel.py"
sed '/^Type=oneshot$/a\
Restart=on-failure\
RestartSec=15s
/^\[Unit\]$/a\
StartLimitIntervalSec=180\
StartLimitBurst=5' "$CONTROL_SERVICE" > "$WORK/panel/root/usr/lib/systemd/system/toploong-control-panel.service"
chmod 755 "$WORK/panel/root/usr/bin/toploong-panel.py" "$WORK/panel/root/usr/bin/toploong-control-panel.py"
chmod 644 "$WORK/panel/root/usr/lib/systemd/system/toploong-control-panel.service"
ln -sfn /usr/lib/systemd/system/toploong-control-panel.service "$WORK/panel/root/usr/lib/systemd/system/multi-user.target.wants/toploong-control-panel.service"

[ "$(grep -Fc 'cp -pf /usr/bin/storagepanel.sh /tmpRoot/usr/bin/storagepanel.sh' "$PI")" = 1 ] || fail 'storagepanel/install.sh late-copy anchor changed'
cat > "$WORK/panel-install.fragment" <<'FRAGMENT'
  cp -pf /usr/bin/toploong-panel.py /usr/bin/toploong-control-panel.py /tmpRoot/usr/bin/
  mkdir -p /tmpRoot/usr/lib/systemd/system/multi-user.target.wants
  cp -pf /usr/lib/systemd/system/toploong-control-panel.service /tmpRoot/usr/lib/systemd/system/
  ln -sfn /usr/lib/systemd/system/toploong-control-panel.service /tmpRoot/usr/lib/systemd/system/multi-user.target.wants/toploong-control-panel.service
FRAGMENT
awk -v frag="$WORK/panel-install.fragment" '
  index($0, "cp -pf /usr/bin/storagepanel.sh /tmpRoot/usr/bin/storagepanel.sh") {
    print
    while ((getline l < frag)>0) print l
    close(frag)
    inserted++
    next
  }
  {print}
  END {if(inserted!=1) exit 1}
' "$PI" > "$WORK/storagepanel-install.sh" || fail 'storagepanel/install.sh insertion anchor changed'
cat "$WORK/storagepanel-install.sh" > "$PI"

# Static syntax and payload checks. No DSM disk or array is touched.
sh -n "$DS" || fail 'disks.sh shell syntax failed'
sh -n "$DI" || fail 'disks/install.sh shell syntax failed'
bash -n "$PS" || fail 'storagepanel.sh bash syntax failed'
sh -n "$PI" || fail 'storagepanel/install.sh shell syntax failed'
grep -Fq 'TOPLOONG_24_Bay' "$PS" || fail 'StoragePanel profile missing'
grep -Fq 'toploong-control-panel.service' "$PI" || fail 'Arc Control service copy missing'
grep -Fq 'toploong-hdddb-refresh.timer' "$DI" || fail 'HDDDB timer copy missing'
grep -Fq '__TOPLOONG_DYNAMIC_BUNDLE_DISCOVERY__' "$CONTROL_HELPER" && fail 'Arc Control bundle placeholder was not expanded'
grep -Fq 'candidates = sorted' "$CONTROL_HELPER" || fail 'dynamic Arc Control bundle discovery missing'
command -v python3 >/dev/null 2>&1 || fail 'python3 is required for helper syntax validation'
python3 -c 'import ast,sys; [ast.parse(open(p,encoding="utf-8").read(), filename=p) for p in sys.argv[1:]]' \
  "$WORK/panel/root/usr/bin/toploong-panel.py" "$CONTROL_HELPER" || fail 'Python helper syntax failed'

# Exercise V3 and V3.1 against isolated staged archives before touching real Addons.
tar -czf "$WORK/disks-v2.tgz" -C "$WORK/disks" .
tar -czf "$WORK/storagepanel-v2.tgz" -C "$WORK/panel" .
STAGE="$WORK/stage"
mkdir -p "$STAGE/addons/staged/disks" "$STAGE/addons/staged/storagepanel" "$STAGE/users"
STAGE_D="$STAGE/addons/staged/disks/all.tgz"
STAGE_P="$STAGE/addons/staged/storagepanel/all.tgz"
cp "$WORK/disks-v2.tgz" "$STAGE_D"
cp "$WORK/storagepanel-v2.tgz" "$STAGE_P"
mkdir "$STAGE/toploong-integration-backup-v2"
printf '%s\n' "$STAGE_D" > "$STAGE/toploong-integration-backup-v2/disks.path"
printf '0 0 %s 0\n' "$(hash_file "$STAGE_D")" > "$STAGE/toploong-integration-backup-v2/hashes"

TOPLOONG_P3="$STAGE" sh "$DEPS/toploong_integration_v3.sh" check || fail 'V3 staged check failed'
TOPLOONG_P3="$STAGE" sh "$DEPS/toploong_integration_v3.sh" apply || fail 'V3 staged apply failed'
TOPLOONG_P3="$STAGE" sh "$DEPS/toploong_integration_v31.sh" arc-check || fail 'V3.1 staged check failed'
TOPLOONG_P3="$STAGE" sh "$DEPS/toploong_integration_v31.sh" arc-apply || fail 'V3.1 staged apply failed'

mkdir "$WORK/final-disks"
tar -xzf "$STAGE_D" -C "$WORK/final-disks"
FINAL_DS="$WORK/final-disks/root/usr/bin/disks.sh"
grep -Fq '_toploong_v31_parse() {' "$FINAL_DS" || fail 'V3.1 SES parser missing from final disks archive'
grep -Fq 'TOPLOONG V3: automatic ADD candidate' "$FINAL_DS" || fail 'V3 automatic-remap guard missing from final disks archive'
tar -tzf "$STAGE_D" | grep -Fq './root/usr/lib/systemd/system/toploong-hdddb-refresh.timer' || fail 'HDDDB timer missing from final disks archive'
tar -tzf "$STAGE_D" | grep -Fq './root/usr/lib/systemd/system/timers.target.wants/toploong-hdddb-refresh.timer' || fail 'HDDDB timer enable link missing from final disks archive'
tar -tzf "$STAGE_P" | grep -Fq './root/usr/lib/systemd/system/toploong-control-panel.service' || fail 'Arc Control service missing from final panel archive'
tar -tzf "$STAGE_P" | grep -Fq './root/usr/lib/systemd/system/multi-user.target.wants/toploong-control-panel.service' || fail 'Arc Control enable link missing from final panel archive'
tar -tzf "$STAGE_P" | grep -Fq './root/usr/bin/toploong-panel.py' || fail 'TOPLOONG panel helper missing from final panel archive'
tar -tzf "$STAGE_P" | grep -Fq './root/usr/bin/toploong-control-panel.py' || fail 'TOPLOONG Control helper missing from final panel archive'

FINAL_D_HASH=$(hash_file "$STAGE_D")
FINAL_P_HASH=$(hash_file "$STAGE_P")
echo "ARC: $ARC_VERSION ($ARC_BUILD); Addons: $ADDONS_VERSION"
echo 'Structural adapter: upstream archive hashes are not pinned; required anchors matched.'
echo 'Static validation: disks patch + V3 + V3.1 + StoragePanel + HDDDB + Arc Control checks passed.'
echo 'Hardware acceptance: PENDING (DSM cold boot, DTB, disk enumeration, mdstat and panel UI).'
if [ "$ACTION" = check ]; then
  echo 'CHECK OK: no real Addons archive was modified.'
  exit 0
fi

# Commit both Addons only after the complete staged pipeline passes.
[ "$(hash_file "$D")" = "$ORIG_D" ] && [ "$(hash_file "$P")" = "$ORIG_P" ] || fail 'real Addons changed during staging; refusing commit'
STAMP=$(date +%Y%m%d%H%M%S)
case "$ADDONS_VERSION" in *[!a-zA-Z0-9._-]*) fail 'unsafe Addons version' ;; esac
BNAME="toploong-integration-backup-v32-rc2-${ADDONS_VERSION}-${STAMP}"
B="$P3/$BNAME"
[ ! -e "$B" ] || fail 'backup directory collision; retry apply'
mkdir "$B"
if [ -n "$PREVIOUS" ]; then printf '%s\n' "$PREVIOUS" > "$B/previous"; fi
cp -p "$D" "$B/disks.tgz"
cp -p "$P" "$B/storagepanel.tgz"
[ "$(hash_file "$B/disks.tgz")" = "$ORIG_D" ] && [ "$(hash_file "$B/storagepanel.tgz")" = "$ORIG_P" ] || fail 'backup archive verification failed'
printf '%s\n' "$D" > "$B/disks.path"
printf '%s\n' "$P" > "$B/storagepanel.path"
printf '%s %s %s %s\n' "$ORIG_D" "$ORIG_P" "$FINAL_D_HASH" "$FINAL_P_HASH" > "$B/hashes"
{
  echo "TOPLOONG ARC Integration V$VERSION"
  echo "ARC_VERSION=$ARC_VERSION"
  echo "ARC_BUILD=$ARC_BUILD"
  echo "ADDONS_VERSION=$ADDONS_VERSION"
  echo 'TARGET=SA6400 / X99-CH8 / LSI 9207-8i / TOPLOONG 24-bay / LSI 2U24 0500'
  echo 'STATIC_CHECK=PASS'
  echo 'HARDWARE_ACCEPTANCE=PENDING'
} > "$B/manifest"

cp "$STAGE_D" "$D.toploong-v32-new"
cp "$STAGE_P" "$P.toploong-v32-new"
chmod 644 "$D.toploong-v32-new" "$P.toploong-v32-new"
mv -f "$D.toploong-v32-new" "$D"
if ! mv -f "$P.toploong-v32-new" "$P"; then
  cp -p "$B/disks.tgz" "$D.toploong-v32-rollback"
  mv -f "$D.toploong-v32-rollback" "$D"
  fail 'storagepanel archive commit failed; disks archive rolled back'
fi
sync
if [ "$(hash_file "$D")" != "$FINAL_D_HASH" ] || [ "$(hash_file "$P")" != "$FINAL_P_HASH" ]; then
  cp -p "$B/disks.tgz" "$D.toploong-v32-rollback"
  cp -p "$B/storagepanel.tgz" "$P.toploong-v32-rollback"
  mv -f "$D.toploong-v32-rollback" "$D"
  mv -f "$P.toploong-v32-rollback" "$P"
  sync
  fail 'post-commit hash verification failed; original archives restored'
fi
printf '%s\n' "$BNAME" > "$LATEST.new"
mv -f "$LATEST.new" "$LATEST"
sync
echo "APPLY OK: TOPLOONG Integration V$VERSION installed; backup: $BNAME"
echo 'Return to Arc menu, select Build Loader, then Boot DSM.'
echo 'After DSM starts, verify DTB hashes, synodisk --enum, /proc/mdstat, StoragePanel config and Arc Control option before hotplug testing.'
