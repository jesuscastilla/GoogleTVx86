#!/bin/sh
IMG=${1:-$(ls /mnt/g/googletvx86/dist/gtvx86-*.img 2>/dev/null | grep -v looper | tail -1)}
echo using $IMG
rm -f /tmp/qemu-mon.sock
exec qemu-system-x86_64 -enable-kvm -m 4096 -smp 4 -machine q35 -cpu host -bios /usr/share/ovmf/OVMF.fd -drive file="$IMG",format=raw,if=ide -display none -vga std -monitor unix:/tmp/qemu-mon.sock,server,nowait -no-reboot
