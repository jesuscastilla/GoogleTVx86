#!/bin/sh
# convert_erofs.sh [PARTSDIR] [OUTDIR]: convert the extracted partition images to erofs.
#
# The TV SDK images are ext4, but the stage0 embedded in the prebuilt gbos kernel mounts the
# partitions with -t erofs. Convert system/vendor/product/system_ext to erofs (owners/perms and
# SELinux xattrs preserved via loop-mount + tar), and copy system_dlkm (already erofs).
# Needs root (losetup/mount) and erofs-utils (mkfs.erofs).
set -e
SCRIPT=$(cd "$(dirname "$0")" && pwd); REPO=$(cd "$SCRIPT/.." && pwd)
PARTS=$(cd "${1:-$REPO/googletv/parts}" && pwd)
OUTDIR=${2:-$REPO/googletv/erofs}
mkdir -p "$OUTDIR"; OUTDIR=$(cd "$OUTDIR" && pwd)
for n in system vendor product system_ext; do
  IMG=$PARTS/${n}_a.img
  [ -s "$IMG" ] || continue
  # dash's test -nt is FALSE when the right side is missing, so check existence explicitly.
  if [ -s "$OUTDIR/${n}_a.img" ] && [ "$OUTDIR/${n}_a.img" -nt "$IMG" ]; then
    echo "== $n: already converted"
    continue
  fi
  echo "== converting $n ($(du -h "$IMG" | cut -f1))"
  LOOP=$(losetup -f --show "$IMG")
  M=$(mktemp -d); T=$(mktemp -d)
  mount -o ro "$LOOP" "$M"
  (cd "$M" && tar -cf - --xattrs --numeric-owner .) | (cd "$T" && tar -xf - --xattrs --numeric-owner)
  umount "$M"; losetup -d "$LOOP"; rmdir "$M"
  mkfs.erofs -zlz4hc,5 -T0 -x1 "$OUTDIR/${n}_a.img" "$T"
  rm -rf "$T"
  echo "    -> $(du -h "$OUTDIR/${n}_a.img" | cut -f1)"
done
cp "$PARTS/system_dlkm_a.img" "$OUTDIR/system_dlkm_a.img"
echo "done -> $OUTDIR"
