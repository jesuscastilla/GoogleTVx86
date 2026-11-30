# HAL-MATRIX — Google TV x86_64 en hardware real

Estado de cada subsistema de la imagen `system-images;android-36;google-tv;x86_64`
(HALs del emulador `ranchu`/`goldfish`) frente al objetivo de ejecutarla nativa en PC.

Leyenda: ✅ funciona · 🔧 en trabajo · ⏳ pendiente · ❌ no aplica/no funcionará

| Subsistema | En la imagen (emulador) | Plan en hardware real | Estado |
|---|---|---|---|
| Gralloc allocator | `allocator-service.ranchu` (AIDL v2) | sustituir por `allocator-service.minigbm` (lapis/AOSP) | ⏳ F2 |
| Gralloc mapper | `mapper.ranchu.so` (HIDL @5.0, instancia `ranchu`) | sustituir por `mapper.minigbm.so` + fragmento VINTF `@5.0/minigbm` | ⏳ F2 |
| Composer | `composer3-service.ranchu` (AIDL v4) | sustituir por `drm_hwcomposer` composer3 (lapis/AOSP) | ⏳ F2 |
| Vulkan | `vulkan.ranchu.so` | Intel ANV (lapis) / RADV (gbos `tools/radv-android`) / **NVK (gbos `tools/nvk-android`, NVIDIA)** / SwiftShader | ⏳ F2 |
| GLES | `ro.hardware.egl=emulation` (goldfish pipe) | ANGLE/SwiftShader o `libEGL_angle` (ver props del emulador) | ⏳ F2 |
| Audio | `audio.service` AIDL + `audio.primary.default` (tinyalsa) + impl ranchu | `audio.primary.default` con props tinyalsa + HDA/SOF del kernel; política TV (primary + r_submix + bt) | ⏳ F3 |
| Wi-Fi | `wifi-service` AIDL + wpa_supplicant + wificond (sistema) | genérico: kernel cfg80211 (iwlwifi/rtw88…) + mismo servicio; `wifi.interface=wlan0` | ⏳ F3 (v1: Ethernet) |
| Bluetooth | `bluetooth-service.default` + `bt_vhci_forwarder` (virtio) | genérico con btusb; ocultar el forwarder ranchu | ⏳ F4 |
| Codecs media | `media.c2@1.0-goldfish` | ocultar goldfish; `com.google.android.media.swcodec` (APEX, ya presente) | 🔧 F2/F4 |
| DRM | clearkey + **widevine (L3)** | se conserva (L3 software; sin L1 → no HD en Netflix) | ✅ esperado |
| KeyMint/SecureClock | `keymint-service` software + secureclock/sharedsecret | se conserva | ✅ esperado |
| Power | `com.android.hardware.power.apex` (vendor APEX) | se conserva (genérico) | ✅ esperado |
| Health/Lights/USB | `*.example` | se conservan (genéricos sysfs) | ✅ esperado |
| Camera | `camera.provider.ranchu` + @2.7-google | ocultar en TV | ⏳ F4 |
| Radio (telefonía) | `radio-service.ranchu` + ril-daemon | ocultar (sin módem) | ⏳ F4 |
| UWB | `uwb-service` + hvc2 | ocultar | ⏳ F4 |
| Entrada | virtio-input (evdev en framework) | evdev del kernel + `.kl` de mando (OK/Back/Home/media) | ⏳ F2 |
| CEC/HDMI | `ro.hdmi.cec_device_types=playback_device` (solo prop) | spike con USB-CEC; no en v1 | ⏳ F5 |
| Boot HAL / cgpt | no aplica (no hay) | bootdisk.img de gbos no se necesita | ✅ |
| SELinux | permissive en cmdline | permissive en v1; enforcing después | ✅ v1 |

## Overlays de `hook.sh` (en producción)

1. `init.android-desktop.rc` ← copia del `init.ranchu.rc` (el cmdline del kernel precompilado
   dice `androidboot.hardware=android-desktop`).
2. `vendor/build.prop`: oculta `ro.kernel.qemu=1`, blur/wide-color emulador, fija densidad 320.
3. `/system/etc/init/gtv.rc`: logcat rotado al pendrive, sync loop, adb TCP 5555 + adb_keys,
   instalador de KernelSU.

## Donantes (de gbos-x86 / AOSP)

- `libminigbm_gralloc.so` (+ parche amdgpu), `drm_hwcomposer`, `libgbm.so` (parcheado),
  `vulkan.intel.so`, `vulkan.radv.so` (built), `vulkan.swiftshader.so`.
- Audio: `usb/audio/` (config HDA + `gen_config.sh`), prop de la comunidad `hal.audio.out.*`
  (sin confirmar en esta build).
- Si las versiones AIDL/HIDL no encajan (A17 vs A16): compilar drm_hwcomposer/minigbm de
  AOSP android16 con NDK (docker).
