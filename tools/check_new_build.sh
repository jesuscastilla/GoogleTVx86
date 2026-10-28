#!/bin/sh
# check_new_build.sh [API]: is there a newer Google TV x86_64 SDK system image than the one in
# googletv/BUILD? Reads dl.google.com's sys-img2-3.xml (google-tv), prints every revision of the
# pinned package path and probes the pinned zip. Downloads only headers and one XML file.
# To move to a newer revision: edit googletv/BUILD (REV, URL, SIZE, SHA1) and re-run
# tools/fetch_googletv.py; then re-do the port with tools/port_build.sh (see porting.md).
B="$(cd "$(dirname "$0")/.." && pwd)"
. "$B/googletv/BUILD"
API=${1:-$API}
PKG="system-images;android-$API;$TAG;$ABI"
XML=https://dl.google.com/android/repository/sys-img/google-tv/sys-img2-3.xml
echo "pinned: $PKG rev $REV  ($URL)"
H=$(curl -sIL --max-time 20 "$URL" | head -1)
case "$H" in *200*) echo "  pinned zip still served";; *) echo "  pinned zip NOT served (or no network): $H";; esac
python3 - "$XML" "$PKG" "$REV" <<'PY'
import re, sys, urllib.request
xml, pkg, rev = sys.argv[1], sys.argv[2], int(sys.argv[3])
data = urllib.request.urlopen(xml, timeout=60).read().decode('utf-8', 'replace')
blocks = re.findall(r'<remotePackage path="' + re.escape(pkg) + r'">.*?</remotePackage>', data, re.S)
if not blocks:
    print('  package not found in the repository XML'); sys.exit(1)
for b in blocks:
    m = re.search(r'<major>(\d+)</major>', b)
    u = re.search(r'<url>([^<]+)</url>', b)
    sz = re.search(r'<size>(\d+)</size>', b)
    r = int(m.group(1)) if m else -1
    tag = '  <-- pinned' if r == rev else ('  <-- NEWER' if r > rev else '')
    print('  rev %d  %s  %s bytes%s' % (r, u.group(1) if u else '?', sz.group(1) if sz else '?', tag))
PY
