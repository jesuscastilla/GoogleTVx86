#!/bin/sh
# tests/qemu_boot.sh [IMG] [SECONDS]: boot a gtvx86 image under QEMU (OVMF + KVM) and dump
# the stick logs (gtv/logs/boot-N/) to tests/qemu-logs/ afterwards.
# IMG defaults to the newest dist/gtvx86-*.img (standard, not looper). SECONDS default 240.
set -e
IMG=${1:-$(ls dist/gtvx86-*.img 2>/dev/null | grep -v looper | tail -1)}
SECONDS=${2:-240}
[ -f "$IMG" ] || { echo "no image: $IMG (run build.sh first)"; exit 1; }
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=$ROOT/tests/qemu-logs
rm -rf "$OUT"; mkdir -p "$OUT"

# Standard layout: p1 EFI 256 MiB at 1 MiB, p2 GTV FAT32 at 257 MiB.
FATOFF=$(( (1 + 256) * 1048576 ))

echo "== qemu boot: $IMG (timeout ${SECONDS}s)"
set +e
timeout "$SECONDS" qemu-system-x86_64 -enable-kvm -m 4096 -smp 4 \
  -machine q35 -bios /usr/share/ovmf/OVMF.fd \
  -drive file="$IMG",format=raw,if=ide \
  -display none -serial none -monitor none -no-reboot
RC=$?
set -e
echo "== qemu exited (rc=$RC, 124 = timeout while booting = good)"

echo "== dumping stick logs (FAT32 @ byte offset $FATOFF)"
MTOOLS_SKIP_CHECK=1 mcopy -s -i "$IMG@@$FATOFF" ::/gtv/logs "$OUT" 2>&1 | tail -5 || true
echo "== logs:"
find "$OUT" -type f | sed 's#^#  #' | head -40
