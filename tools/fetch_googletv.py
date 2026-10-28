#!/usr/bin/env python3
"""fetch_googletv.py [OUTDIR]

Get Google's Google TV x86_64 build (the Android SDK system image pinned in googletv/BUILD)
and extract the partitions gtvx86 needs:

  OUTDIR/system_a.img  vendor_a.img  product_a.img  system_ext_a.img  system_dlkm_a.img
  [vendor_dlkm_a.img, when the build has it]

Source 1 (fast, no download): an already-installed SDK image
  <sdk>/system-images/android-<API>/google-tv/<ABI>/system.img
  (found via ANDROID_SDK_ROOT / ANDROID_HOME / the standard per-OS SDK paths).

Source 2: the zip pinned in googletv/BUILD, downloaded with curl (resumable) to
  googletv/image/x86_64-36_r04.zip and verified against SHA1/SIZE.

The disk image is a GPT disk (vbmeta + super); the partitions live in the liblp `super`.
Writes OUTDIR/SOURCE.json (where the build came from) and prints the filesystem type of
each partition (erofs or ext4) so stage0 knows how to mount them.
"""
import hashlib, json, os, subprocess, sys, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import lp_extract as L

WANTED = ['system', 'vendor', 'product', 'system_ext', 'system_dlkm']
OPTIONAL = ['vendor_dlkm']


def say(*a):
    print(*a, flush=True)


def load_build():
    cfg = {}
    with open(os.path.join(ROOT, 'googletv', 'BUILD')) as f:
        for line in f:
            line = line.split('#', 1)[0].strip()
            if '=' in line:
                k, v = line.split('=', 1)
                cfg[k.strip()] = v.strip()
    return cfg


def sdk_image_path(cfg):
    rel = os.path.join('system-images', 'android-' + cfg['API'], cfg['TAG'], cfg['ABI'], 'system.img')
    roots = [os.environ.get('ANDROID_SDK_ROOT'), os.environ.get('ANDROID_HOME')]
    home = os.path.expanduser('~')
    roots += [os.path.join(home, 'AppData', 'Local', 'Android', 'Sdk'),
              os.path.join(home, 'Library', 'Android', 'sdk'),
              os.path.join(home, 'Android', 'Sdk')]
    for r in roots:
        if r:
            p = os.path.join(r, rel)
            if os.path.isfile(p):
                return p
    return None


def sha1_file(p):
    h = hashlib.sha1()
    with open(p, 'rb') as f:
        for chunk in iter(lambda: f.read(8 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def download(cfg):
    image = os.path.join(ROOT, 'googletv', 'image')
    os.makedirs(image, exist_ok=True)
    zname = os.path.basename(cfg['URL'])
    zp = os.path.join(image, zname)
    ok = os.path.isfile(zp) and os.path.getsize(zp) == int(cfg['SIZE']) and sha1_file(zp) == cfg['SHA1']
    if not ok:
        say('downloading %s (%.2f GB) ...' % (cfg['URL'], int(cfg['SIZE']) / 1e9))
        r = subprocess.run(['curl', '-fL', '--retry', '5', '-C', '-', '-o', zp, cfg['URL']])
        if r.returncode != 0:
            sys.exit('curl failed')
    got = sha1_file(zp)
    if got != cfg['SHA1']:
        os.remove(zp)
        sys.exit('sha1 mismatch for %s (%s); run again' % (zname, got))
    with zipfile.ZipFile(zp) as z:
        prefix = cfg['ABI'] + '/'
        for n in ['system.img', 'vendor.img', 'ramdisk.img', 'build.prop']:
            e = prefix + n
            if e in z.namelist():
                z.extract(e, image)
                say('unzipped %s' % e)
    return os.path.join(image, cfg['ABI'], 'system.img')


def fs_type(path):
    with open(path, 'rb') as f:
        f.seek(1024)
        m1 = f.read(4)
        f.seek(1080)
        m2 = f.read(2)
    if m1 == bytes.fromhex('e2e1f5e0'):
        return 'erofs'
    if m2 == bytes.fromhex('53ef'):
        return 'ext4'
    return 'unknown (%s %s)' % (m1.hex(), m2.hex())


def main():
    cfg = load_build()
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'googletv', 'parts')
    os.makedirs(out, exist_ok=True)
    src = sdk_image_path(cfg)
    if src:
        say('using installed SDK image: %s' % src)
        source = {'kind': 'sdk-install', 'path': src}
    else:
        src = download(cfg)
        say('using downloaded image: %s' % src)
        source = {'kind': 'zip', 'url': cfg['URL'], 'sha1': cfg['SHA1'],
                  'size': int(cfg['SIZE']), 'path': src}
    with open(src, 'rb') as f:
        parts = L.gpt(f)
        sup = parts.get('super') or parts.get('super_a')
        if not sup:
            sys.exit('no super partition in the disk image (%s)' % ', '.join(sorted(parts)))
        ver, lps = L.lp(f, sup[0])
        say('super: liblp v%d.%d, partitions: %s' % (ver[0], ver[1], ', '.join(sorted(lps))))
        missing = [n for n in WANTED if n not in lps]
        if missing:
            sys.exit('partitions not found in super: %s' % missing)
        names = WANTED + [n for n in OPTIONAL if n in lps]
        for n in names:
            dst = os.path.join(out, n + '_a.img')
            pos = 0
            with open(dst, 'wb') as o:
                for off, size in lps[n]:
                    if off is None:
                        o.seek(size, 1)
                    else:
                        f.seek(off)
                        left = size
                        while left:
                            chunk = f.read(min(left, 8 << 20))
                            if not chunk:
                                sys.exit('disk image ended inside %s' % n)
                            o.write(chunk)
                            left -= len(chunk)
                    pos += size
            say('%-14s %8.1f MiB  (%s) -> %s' % (n, pos / 2**20, fs_type(dst), dst))
    with open(os.path.join(out, 'SOURCE.json'), 'w') as f:
        json.dump(source, f, indent=1)
    say('done -> %s' % out)


if __name__ == '__main__':
    main()
