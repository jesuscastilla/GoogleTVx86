#!/bin/sh
# convert_erofs.sh [PARTSDIR] [OUTDIR]: convert the extracted partition images to erofs.
#
# The TV SDK images are ext4, but the stage0 embedded in the prebuilt gbos kernel mounts the
# partitions with -t erofs. Convert system/vendor/product/system_ext to erofs (owners/perms and
# SELinux xattrs preserved via loop-mount + tar), and copy system_dlkm (already erofs).
# Needs root (losetup/mount) and erofs-utils (mkfs.erofs).
set -e
PARTS=${1:-$(dirname "$0")/../googletv/parts}
OUT=${2:-$(dirname "$0")/../googletv/erofs}
PARTS=$(cd "$PARTS" && pwd)
OUT=$(cd "$(dirname "$OUT")" && mkdir -p "$OUT" && cd "$OUT" && pwd)
mkdir -p "$OUT"
for n in system vendor product system_ext; do
  IMG=$PARTS/${n}_a.img
  [ -s "$IMG" ] || continue
  if [ "$IMG" -nt "$OUT/${n}_a.img" ]; then
    echo "== converting $n ($(du -h "$IMG" | cut -f1))"
    LOOP=$(losetup -f --show "$IMG")
    M=$(mktemp -d); T=$(mktemp -d)
    mount -o ro "$LOOP" "$M"
    (cd "$M" && tar -cf - --xattrs --numeric-owner .) | (cd "$T" && tar -xf - --xattrs --numeric-owner)
    umount "$M"; losetup -d "$LOOP"; rmdir "$M"
    mkfs.erofs -zlz4hc,5 -T0 -x1 "$OUT/${n}_a.img" "$T"
    rm -rf "$T"
    echo "    -> $(du -h "$OUT/${n}_a.img" | cut -f1)"
  else
    echo "== $n: already converted"
  fi
done
cp "$PARTS/system_dlkm_a.img" "$OUT/system_dlkm_a.img"
echo "done -> $OUT"
