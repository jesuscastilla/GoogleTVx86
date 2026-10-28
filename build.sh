#!/bin/sh
# gtvx86: one-command build.
#   ./build.sh                     -> standard image (live USB + installer, MODE=ask)
#   ./build.sh --standard          -> dist/gtvx86-YYYYMMDD.img
#   ./build.sh --looper            -> dist/gtvx86-looper-YYYYMMDD.img (persistent /data, MODE=boot)
#   ./build.sh --looper --data-size 32
#   ./build.sh -y                  don't ask before downloading
#   ./build.sh --dry-run           show what would be downloaded and built, change nothing
#
# Each step is skipped when its result already exists (cheap to re-run, resumable):
#   1. Google TV SDK system image (pinned in googletv/BUILD): tools/fetch_googletv.py downloads
#      (or reuses the installed SDK image) and extracts the partitions from the liblp super.
#   2. busybox (Debian busybox-static, ~1 MB) via docker.
#   3. Kernel modules / firmware / KernelSU userspace: reused from the gbos-x86 releases (same
#      kernel tree) until gtvx86 hosts its own.
#   4. Assembles the flashable image with tools/make_gtv_image.sh.
# Needs: macOS or Linux, docker (running), python3, curl, tar, ~25 GB free disk.
set -e
cd "$(dirname "$0")"

YES=0
DRY=0
BUILD_TYPE=""
DATA_GB=64

while [ $# -gt 0 ]; do
  case "$1" in
    -y|--yes) YES=1;;
    --dry-run) DRY=1;;
    --standard) BUILD_TYPE="standard";;
    --looper|--loopback) BUILD_TYPE="looper";;
    --data-size) shift; DATA_GB="$1";;
    --data-size=*) DATA_GB="${1#*=}";;
    -h|--help) sed -n '2,17p' "$0"; exit 0;;
    *) echo "Unknown option: $1"; exit 1;;
  esac
  shift
done
[ -z "$BUILD_TYPE" ] && BUILD_TYPE="standard"

# Reusable kernel payload (same kernel tree as gbos-x86); fetched from the gbos-x86 releases
# until gtvx86 hosts its own.
REL=https://github.com/linuxkid473/gbos-x86/releases/download/v39
MODS=gbos86-modules-6.18.21-gbos-whl-r4.tar.xz;            MODS_SHA=ae9e2111af1873106fba4cc2e20152987c6ef4a08d17d133c898eacaedb9bc71
REL_FW=https://github.com/linuxkid473/gbos-x86/releases/download/v35
FW=gbos86-firmware-12dfe670-sof2026.09.2-r4.tar.xz;        FW_SHA=8ad4ce620194e6555fe747bff95eb75b74c3c8f198ff7e3d5280c02f37bb1463
REL_KSU=https://github.com/tiann/KernelSU/releases/download/v3.3.1
KSU_APK=KernelSU_v3.3.1_32680-release.apk;                 KSU_APK_SHA=b4a059ace71de2fa65cc7f12b1c58d55fc23ab25e057ee4230ce779742abe450
KSUD=ksud-x86_64-linux-android;                            KSUD_SHA=5324a1e8f2f3c74dc69624c4cd973fb9bc1d5da3614a2f2e694583f73bd13cbd

say() { printf '\n== %s\n' "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }
sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
fetch() { # url dest sha
  mkdir -p "$(dirname "$2")"
  curl -fL --retry 5 -C - -o "$2" "$1" || die "download failed: $1"
  [ "$(sha "$2")" = "$3" ] || { rm -f "$2"; die "checksum mismatch for $1 (file deleted, run again)"; }
}

for c in docker python3 curl tar; do command -v $c >/dev/null 2>&1 || die "missing '$c'"; done
docker info >/dev/null 2>&1 || die "docker is installed but not running"

have_parts() { for p in system_a vendor_a product_a system_ext_a system_dlkm_a; do [ -s googletv/parts/$p.img ] || return 1; done; }
have_mods() { ls usb/modules/lib/modules/*/kernel/drivers/iio/accel/hid-sensor-accel-3d.ko >/dev/null 2>&1; }
have_ksu() { [ -f usb/ksu/manager.apk ] && [ -f usb/ksu/ksud ]; }

NEED=""
have_parts || NEED="$NEED\n  - the Google TV SDK system image (tools/fetch_googletv.py, ~1 GB from dl.google.com)"
[ -x kernel/out/busybox ] || NEED="$NEED\n  - busybox-static via docker (about 1 MB)"
have_mods || NEED="$NEED\n  - kernel modules from the gbos-x86 release (~13 MB)"
[ -f usb/firmware/rtl_nic/rtl8168h-2.fw ] || NEED="$NEED\n  - linux-firmware subset from the gbos-x86 release (~70 MB)"
have_ksu || NEED="$NEED\n  - KernelSU manager + ksud from the KernelSU release (~19 MB)"
if [ -n "$NEED" ]; then printf 'This will download:%b\n' "$NEED"; fi
[ $DRY = 1 ] && { echo "(dry run: nothing changed)"; exit 0; }
if [ -n "$NEED" ] && [ $YES = 0 ]; then printf '\nContinue? [y/N] '; read -r a; case $a in y|Y|yes) ;; *) exit 1;; esac; fi

if ! have_parts; then
  say "1/4 Google TV system image"
  python3 tools/fetch_googletv.py
else say "1/4 Google TV system image: already extracted"; fi

# The TV partitions are ext4; the stage0 in the prebuilt kernel mounts erofs, so convert
# (owners/perms/SELinux xattrs preserved). Needs root in WSL for the loop mounts.
if [ ! -f googletv/erofs/system_a.img ] || [ googletv/parts/system_a.img -nt googletv/erofs/system_a.img ]; then
  say "1b/4 erofs conversion"
  sh tools/convert_erofs.sh || die "conversion failed (run the build as root in WSL: wsl -d Ubuntu -u root)"
else say "1b/4 erofs conversion: already converted"; fi

if [ ! -x kernel/out/busybox ]; then say "2/4 busybox"; sh tools/fetch_busybox.sh; else say "2/4 busybox: present"; fi

if ! have_mods; then
  say "3/4 kernel modules and firmware"
  fetch "$REL/$MODS" "build/dl/$MODS" "$MODS_SHA"; tar -xJf "build/dl/$MODS" -C usb
else say "3/4 kernel modules: present"; fi
if [ ! -f usb/firmware/rtl_nic/rtl8168h-2.fw ]; then
  fetch "$REL_FW/$FW" "build/dl/$FW" "$FW_SHA"; tar -xJf "build/dl/$FW" -C usb
else say "    firmware: present"; fi
if ! have_ksu; then
  mkdir -p usb/ksu
  fetch "$REL_KSU/$KSU_APK" "usb/ksu/manager.apk" "$KSU_APK_SHA"
  fetch "$REL_KSU/$KSUD" "usb/ksu/ksud" "$KSUD_SHA"
  chmod 755 usb/ksu/ksud
else say "    KernelSU manager + ksud: present"; fi

say "4/4 building the image ($BUILD_TYPE)"
sh tools/make_gtv_image.sh --type "$BUILD_TYPE" --data-size "$DATA_GB"
echo
echo "Done. Flash the .img in dist/ to a USB stick (Rufus, balenaEtcher or dd), then boot it."
