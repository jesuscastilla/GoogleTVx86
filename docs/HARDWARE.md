# HARDWARE — máquinas objetivo y soporte de GPU

## Desktop ASUS (i5-11600K, 32 GB) — GTX 970 (GM204, Maxwell 2.0)

El equipo principal de pruebas fuera de QEMU. Dos opciones de GPU:

### Opción A (recomendada): iGPU Intel UHD 750 (Gen12)

- El kernel ya trae `i915` (`CONFIG_DRM_I915=m`); no hace falta recompilar nada.
- En la BIOS ASUS: *Advanced → System Agent (SA) Configuration → Graphics Configuration*,
  activar **iGPU Multi-Monitor** (y, si se quiere que Android use la iGPU aunque el monitor
  esté en la NVIDIA, dejar *Primary Display = Auto/PEG* y conectar el TV/monitor a la salida
  HDMI/DP de la **placa base**). Sin cable en la placa, la iGPU no enciende.
- Usuariospace: ANV de Intel (donante de gbos) + minigbm i915 + drm_hwcomposer + ANGLE.

### Opción B (experimental): NVIDIA GTX 970 vía nouveau + NVK

- **No usar el driver propietario de NVIDIA**: su userspace es glibc/Linux (X11/Wayland/GBM),
  no funciona en Android (bionic), y los módulos abiertos (`nvidia-open`) solo soportan Turing+.
- Vía abierta: kernel con `CONFIG_DRM_NOUVEAU=m` (ya activado en `kernel/configure_whl.py`),
  firmware firmado `nvidia/gm200` + `nvidia/gm204` (en `usb/firmware/nvidia`, regla añadida en
  `tools/fetch_firmware.sh`), y Vulkan con **NVK** (`tools/nvk-android/build.sh` →
  `build/nvk/vulkan.nouveau.so`; NVK soporta Kepler+..Blackwell, Vulkan 1.4, sin LLVM: NAK).
- minigbm donante ya trae backend `nouveau` (no requiere el parche amdgpu).
- Limitaciones conocidas de nouveau en Maxwell: sin reclocking útil (rendimiento muy por debajo
  del driver de Windows), sin decodificación de vídeo por hardware (ya se usa swcodec), audio
  HDMI por HDA (`snd_hda_intel`).
- Integración en `hook.sh` pendiente de F2 (sustituir composer/gralloc/Vulkan ranchu por
  minigbm + drm_hwcomposer + NVK + ANGLE).

### Notas comunes

- Secure Boot **off** y arranque por el pendrive (F8/F12 en el logo ASUS).
- Firmware del kernel: los `.bin` del firmware NVIDIA NO se comprimen en zstd en el stick
  (`CONFIG_FW_LOADER_COMPRESS` está desactivado).
