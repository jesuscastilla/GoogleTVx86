# gtvx86 pre-Android hook (Google TV): sourced by stage0 just before switch_root
# (helpers log/fail/shell and $G=/gbos/gbos available). Edit freely, no kernel rebuild needed.

# Library patches: same sha256-gated mechanism as gbos-x86. patched/MANIFEST is written by
# tools/port_build.sh for the pinned TV build; without it nothing is bound (slower, not fatal).
gtv_bind_patches() {
  gp_ok=0; gp_bad=0
  if [ ! -f $G/patched/MANIFEST ]; then
    log "hook: PATCH-STATUS patched/MANIFEST missing: no library patches"
    return 0
  fi
  while read -r gp_kind gp_target gp_want gp_file gp_rest; do
    case $gp_kind in early|bind) ;; *) continue;; esac
    if grep -q " $gp_target " /proc/mounts; then
      log "hook: $gp_target already patched (early_patch.sh)"; gp_ok=$((gp_ok+1))
    elif [ ! -f $G/$gp_file ]; then
      log "hook: $gp_target NOT patched (missing $gp_file)"; gp_bad=$((gp_bad+1))
    elif [ ! -f $gp_target ]; then
      log "hook: $gp_target NOT patched (not in this Google build)"; gp_bad=$((gp_bad+1))
    else
      gp_have=$(sha256sum $gp_target | cut -d' ' -f1)
      if [ "$gp_have" != "$gp_want" ]; then
        log "hook: $gp_target NOT patched (original is $gp_have, patch was made for $gp_want)"; gp_bad=$((gp_bad+1))
      elif mount --bind $G/$gp_file $gp_target; then
        log "hook: patched $gp_target active"; gp_ok=$((gp_ok+1))
      else
        log "hook: $gp_target NOT patched (bind mount failed)"; gp_bad=$((gp_bad+1))
      fi
    fi
  done < $G/patched/MANIFEST
  log "hook: PATCH-STATUS $gp_ok applied, $gp_bad not applied"
}

# Google's userspace needs AVX (see gbos-x86); REQUIRE_AVX=0 in gbos.cfg boots anyway.
if [ "${REQUIRE_AVX:-1}" != 0 ] && ! grep -qw avx ${CPUINFO:-/proc/cpuinfo}; then
  log "CPU: $(grep -m1 'model name' ${CPUINFO:-/proc/cpuinfo})"
  fail "this CPU has no AVX, so Android cannot run on it (REQUIRE_AVX=0 in gbos.cfg skips this check)."
fi

# zram (module; the vendor fstab swaps zram0 at boot_completed)
modprobe zram && log "hook: zram loaded" || log "hook: modprobe zram FAILED"

# Generic hardware bring-up: module tree + firmware + coldplug (Wi-Fi, audio, input, ...)
FWP=/sys/module/firmware_class/parameters/path
if [ "$HWDETECT" != 0 ] && [ -f $G/hwdetect.sh ] && [ -d $G/modules/lib/modules ]; then
  . $G/hwdetect.sh
  gtv_hwdetect 15
fi

# The stick (mounted at /gbos) must stay reachable after switch_root.
mount --bind /gbos /new/postinstall && log "hook: /gbos bound to /postinstall" || log "hook: bind /gbos -> /postinstall FAILED"

# --- TV vendor init rc ----------------------------------------------------------
# The prebuilt gbos kernel cmdline says androidboot.hardware=android-desktop; Android init imports
# /vendor/etc/init/hw/init.${ro.hardware}.rc, so bind the TV vendor's ranchu rc under that name.
RCN=/new/vendor/etc/init/hw/init.android-desktop.rc
if [ ! -f $RCN ] && [ -f $G/overlay/vendor/etc/init/hw/init.android-desktop.rc ]; then
  mount --bind $G/overlay/vendor/etc/init/hw/init.android-desktop.rc $RCN \
    && log "hook: vendor rc overlaid (init.android-desktop.rc = TV init.ranchu.rc)" \
    || log "hook: vendor rc overlay FAILED"
else
  log "hook: vendor rc: $([ -f $RCN ] && echo already present || echo 'overlay file missing on the stick')"
fi

# --- vendor/build.prop overrides ------------------------------------------------
# Hide emulator-only props; keep ranchu graphics for now (replaced in a later step), set TV density.
case "$DENSITY" in ''|*[!0-9]*) DENSITY=;; esac
DROP='^ro.kernel.qemu=|^ro.surface_flinger.supports_background_blur=|^ro.surface_flinger.has_wide_color_display=|^ro.surface_flinger.use_color_management='
[ -n "$DENSITY" ] && DROP="$DROP|^ro.sf.lcd_density="
{ grep -v -E "$DROP" /new/vendor/build.prop
  echo "ro.kernel.qemu=0"
  if [ -n "$DENSITY" ]; then echo "ro.sf.lcd_density=$DENSITY"; fi
} > /tmp/vendor.build.prop && mount --bind /tmp/vendor.build.prop /new/vendor/build.prop \
  && log "hook: vendor build.prop overlaid (qemu=0, density=${DENSITY:-stock})"

# --- system/etc/init overlay ----------------------------------------------------
# Own rc with log rotation (FAT truncation safety), sync loop, adb over TCP, KernelSU userspace.
mkdir -p /tmp/sysinit && cp -a /new/system/etc/init/. /tmp/sysinit/
rm -f /tmp/sysinit/gscd.rc   # needs Google's security chip; crash-loops without it
cat > /tmp/sysinit/gbos.rc <<RC
service gtv_logcat /system/bin/logcat -b all -v threadtime -r 1024 -n 99 -f /postinstall/gbos/logs/boot-$N/logcat.txt
    user root
    group root log
    seclabel u:r:shell:s0
    oneshot
    disabled

service gtv_sync /system/bin/sh -c "while true; do sleep 5; sync; done"
    user root
    group root
    seclabel u:r:shell:s0
    oneshot
    disabled

# Development: pre-authorize the host's adb key and expose adbd on TCP 5555 (Ethernet/Wi-Fi).
service gtv_adb /system/bin/sh -c "mkdir -p /data/misc/adb && cp /postinstall/gbos/adb/adb_keys /data/misc/adb/adb_keys 2>/dev/null; chmod 0640 /data/misc/adb/adb_keys 2>/dev/null; setprop service.adb.tcp.port 5555; stop adbd; start adbd"
    user root
    group root shell
    seclabel u:r:shell:s0
    oneshot
    disabled

# KernelSU userspace (kernel part is built in; the manager app needs the framework)
service gtv_ksu /system/bin/sh /postinstall/gbos/ksu/install.sh $N ${KSU_MANAGER:-1}
    user root
    group root
    seclabel u:r:shell:s0
    oneshot
    disabled

on post-fs
    start gtv_logcat
    start gtv_sync

on post-fs-data
    start gtv_logcat
    start gtv_sync
    start gtv_ksu

on property:sys.boot_completed=1
    start gtv_adb
RC
mount -t tmpfs -o mode=0755 tmpfs /new/system/etc/init && cp -a /tmp/sysinit/. /new/system/etc/init/ \
  && log "hook: system init overlaid: gtv.rc added ($(ls /new/system/etc/init | wc -l) rc files)" \
  || log "hook: init overlay FAILED"

gtv_bind_patches
log "hook: done"