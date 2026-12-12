#!/usr/bin/env python3
"""DSM Toploong 24+1 temporary native M.2 preview. No boot config changes."""
import gzip, hashlib, os, sys, tempfile, fcntl
from pathlib import Path

JS = Path('/usr/local/packages/@appstore/StorageManager/ui/storage_panel.js')
BACK = Path('/root/toploong-m2-1x3-v2')
START = b'nativeMDot2:{slotClass:"native",slotLocation:"Native M.2",'
ONE = b'driveShape:"Mdot2-shape",major:"row",rowDir:"UD",colDir:"LR",driveSection:[{top:14,left:18,rowCnt:1,colCnt:1,xGap:6,yGap:6}]}'
THREE = ONE.replace(b'colCnt:1', b'colCnt:3')

def require(ok, msg):
    if not ok:
        raise ValueError(msg)

def transform(data, old, new):
    for tag in (START, b'containerName:"TOPLOONG-24+1"', b'RACK_25_Bay_1-M2X1', b'synology_epyc7002_sa6400'):
        require(tag in data, 'Missing panel marker: '+str(tag))
    require(data.count(START)==1, 'Ambiguous native M.2 section')
    i = data.index(START)
    j = data.index(b'}',i)
    require(j-i<600 and data[i:j+3].endswith(old), 'Unexpected native M.2 layout')
    return data[:i]+data[i:j+3].replace(old,new,1)+data[j+3:]

def write(path, data, meta=None):
    fd, tmp = tempfile.mkstemp(dir=str(path.parent),prefix='.tl-m2-')
    try:
        with os.fdopen(fd,'wb') as f:
            if meta:
                os.fchown(fd,meta.st_uid,meta.st_gid)
                os.fchmod(fd,meta.st_mode & 0o777)
            f.write(data)
            f.flush()
            os.fsync(fd)
        os.replace(tmp,path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)

def run(mode):
    paths = (JS,Path(str(JS)+'.gz'))
    require(all(p.is_file() and not p.is_symlink() for p in paths),'Expected regular JS and .gz files')
    def read():
        return tuple(p.read_bytes() for p in paths)
    before = read()
    pair = (before[0],gzip.decompress(before[1]))
    print('JS/gzip:', 'identical' if pair[0]==pair[1] else 'different; preserving separate versions')
    states = []
    for path,data in zip(paths,pair):
        require(len(data)>10000, 'Empty or truncated file: '+path.name)
        tags = (b'containerName:"TOPLOONG-24+1"',b'RACK_25_Bay_1-M2X1')
        marks = sum(tag in data for tag in tags)
        section = data.partition(START)[2].split(b'}]}',1)[0]+b'}]}'
        state = '1X3' if THREE in section else '1X1' if ONE in section else 'unknown'
        print(path.name, len(data), hashlib.sha256(data).hexdigest()[:16],
              'Toploong markers:',marks,'native:',state,'anchors:',data.count(START))
        states.append((marks,state))
    originals, previews = [], []
    active = set()
    for data,(marks,state) in zip(pair,states):
        require(marks!=1,'Incomplete Toploong markers')
        if not marks:
            require(b'TOPLOONG' not in data and b'toploong' not in data and b'Mdot2-shape' in data,
                    'Unrecognized panel variant')
            originals.append(data)
            previews.append(data)
            continue
        require(state!='unknown','Unexpected M.2 layout')
        active.add(state)
        orig = transform(data,THREE,ONE) if state=='1X3' else data
        preview = transform(orig,ONE,THREE)
        require(sum(x!=y for x,y in zip(orig,preview))==1 and len(orig)==len(preview),'Unexpected diff')
        originals.append(orig)
        previews.append(preview)
    require(len(active)==1,'No Toploong panel or inconsistent Toploong layouts')
    active = active.pop()=='1X3'
    key = hashlib.sha256(b''.join(hashlib.sha256(x).digest() for x in originals)).hexdigest()
    folder = BACK / key
    copies = tuple(folder/p.name for p in paths)
    changed = [i for i in range(2) if originals[i]!=previews[i]]
    print('Toploong targets:', ', '.join(paths[i].name for i in changed))
    if mode=='check':
        print('CHECK OK (read only)')
        return
    if (mode=='apply')==active:
        print('Already in requested layout. No writes.')
        return
    if mode=='apply':
        folder.mkdir(mode=0o700,parents=True,exist_ok=True)
        for p,b in zip(copies,before):
            if not p.exists():
                write(p,b)
            require(p.read_bytes()==b,'Backup differs, refusing overwrite')
        print('Backup:',folder)
        target = (previews[0],gzip.compress(previews[1],mtime=0) if 1 in changed else before[1])
    else:
        target = tuple(p.read_bytes() for p in copies)
        require([target[0],gzip.decompress(target[1])]==originals,'Backup does not match this build')
    require(all(before[i]==target[i] for i in range(2) if i not in changed),"Untouched file changed")
    stats = [p.stat() for p in paths]
    require(read()==before,'Panel changed during check')
    try:
        for i in changed:
            write(paths[i],target[i],stats[i])
        require(read()==target and gzip.decompress(target[1])==(previews if mode=="apply" else originals)[1],'Verification failed')
    except BaseException:
        for i in changed:
            write(paths[i],before[i],stats[i])
        raise
    print('APPLY OK 1X3' if mode=='apply' else 'ROLLBACK OK 1X1')

if __name__=='__main__':
    mode = sys.argv[1:] or ['check']
    if len(mode)!=1 or mode[0] not in ('check','apply','rollback'):
        sys.exit('Usage: python3 toploong_m2_v2.py check|apply|rollback')
    try:
        if mode[0]!='check':
            require(os.geteuid()==0,'Run as root')
            lock = os.open('/root',os.O_RDONLY)
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        run(mode[0])
    except Exception as e:
        sys.exit('STOP: '+str(e))
