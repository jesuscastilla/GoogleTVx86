# SPIKE F0 — Google TV x86_64, radiografía de la imagen (28-10-2026)

Objetivo: confirmar qué hay en la imagen SDK de Google TV para x86_64 y qué hace falta para
arrancarla nativa en hardware real.

## Fuente y extracción

- Paquete: `system-images;android-36;google-tv;x86_64`, rev 4, 1.010.386.331 bytes,
  SHA1 `a2dce29124eeb4f3611efcfb23260dd6b40abd0d`.
  URL: `https://dl.google.com/android/repository/sys-img/google-tv/x86_64-36_r04.zip`
- `system.img` (8,6 GB) es un disco GPT: `vbmeta` (1 MiB) + `super` (8,2 GB, liblp v10.0).
- Particiones del super (extraídas con `tools/lp_extract.py` → `tools/fetch_googletv.py`):

| Partición | Tamaño | FS |
|---|---|---|
| system | 818,0 MiB | **ext4** |
| vendor | 94,0 MiB | **ext4** |
| product | 732,3 MiB | **ext4** |
| system_ext | 70,4 MiB | **ext4** |
| system_dlkm | 7,0 MiB | **erofs** |
| vendor_dlkm | — | no existe |

Consecuencia: el stage0 de gbos montaba todo con `-t erofs`; aquí hay que montar con
`-t auto` (ya aplicado en `usb/stage0_init.sh`).

## Identidad del build

- Fingerprint: `google/sdk_google_atv64_amati_x86_64/emu64xa:16/BT2A.260319.001/15058170:user/dev-keys`
- `ro.build.flavor=sdk_google_atv64_amati_x86_64-user`, SDK 36 (Android 16), parche seguridad 2026-04.
- `ro.build.characteristics=emulator`, `ro.product.page_size=4096`, `ro.zygote=zygote64` (solo 64 bits).
- `ro.product.vendor.device=emu64xa`, board `goldfish_x86_64`, `ro.kernel.qemu=1`,
  `ro.hardware.gralloc=ranchu`, `ro.hardware.power=ranchu`, `ro.hardware.egl=emulation` (en runtime).
- Play Store presente: `com.android.vending`; GMS = `PrebuiltGmsCorePano` (product/priv-app).

## Arranque en el emulador (referencia)

- Emulador 37.3.3 con WHPX, AVD `gtv36` (`tv_1080p`), `-gpu swiftshader_indirect -no-window`.
- Boot completo (`sys.boot_completed=1`). Foco = `com.google.android.apps.tv.launcherx/.home.HomeActivity`.
- Captura: `docs/f0-home.png`; props: `docs/f0-props.txt`; features/packages: `docs/f0-*.txt`.
- Features TV: `android.software.leanback`, `leanback_only`, `live_tv`,
  `com.google.android.feature.TV_AUDIO_OUTPUT_SWITCHING`, `com.google.android.tv.installed`.
- Densidad del emulador: `qemu.sf.lcd_density=320`.

## Inventario de HALs (vendor)

`/vendor/bin/hw`: audio.service (AIDL), bluetooth-service.default, camera.provider.ranchu +
provider@2.7-google, drm clearkey + **widevine** (L3), graphics.allocator-service.ranchu,
graphics.composer3-service.ranchu, health/health-storage/lights/usb `*.example`, media.c2@1.0-goldfish,
radio.ranchu, security.keymint-service, uwb-service, **wifi-service (AIDL)** + hostapd + wpa_supplicant.

`/vendor/lib64/hw`: audio.effect@7.0, audio@7.1-impl.ranchu, audio.legacy@7.1-impl.ranchu,
**audio.primary.default.so** (ALSA tinyalsa: `ro.hardware.audio.tinyalsa.*`), gralloc.default.so,
mapper.ranchu.so, tv_input.default.so, vulkan.ranchu.so.

VINTF del vendor (fragmentos): audio@7.1 ranchu, bluetooth+bluetooth_audio, camera ×2, drm clearkey+widevine,
**composer3 AIDL v4 (IComposer/default)**, **allocator AIDL v2 (IAllocator/default)**,
**mapper HIDL @5.0/ranchu**, media.c2 goldfish, radio, keymint/secureclock/sharedsecret,
usb/health/lights example, wifi-service AIDL + supplicant + hostapd.

- `fstab.ranchu`: system/vendor/product/system_ext erofs|ext4 + system_dlkm erofs, /data en vdc,
  /metadata por PCI, zram swap.
- `init.ranchu.rc` (vendida como `init.android-desktop.rc` en `usb/overlay/`): qemu-props,
  ranchu-setup, ranchu-net, wpa_supplicant AIDL, bt_vhci_forwarder, ril-daemon, dlkm_loader,
  modprobe zram desde /system/lib/modules.
- APEX del sistema: **com.google.android.media.swcodec.capex** (codecs software), media.capex,
  **com.google.android.wifi.capex**, bt.apex, conscrypt, art, adbd, resolv, tethering,
  healthfitness, permission, sdkext, … y **vendor/apex/com.android.hardware.power.apex** (power HAL).

## Escaneo de instrucciones (`tools/isa_scan.py`)

- **vendor**: 327 ELF, 11.124.530 instr → **AVX-512 ×677 en 5 ficheros**, VAES-256, SHA-NI, ADX.
  AVX-512 NO lo emula el kernel gbos (igual que lapis: rutas protegidas por CPU checks; vigilar).
- system/product: pendiente (ver `googletv/scan/*.json`).

## Conclusiones de diseño

1. **Casi todo el vendor es genérico y funciona en hardware real**: wifi AIDL + wpa_supplicant,
   audio tinyalsa por props, power (APEX), lights/health/usb `example`, keymint software,
   Widevine L3, codecs software (swcodec). Solo hay que sustituir **gráficos** (allocator/mapper/
   composer/Vulkan ranchu) y, probablemente, retocar audio y ocultar servicios goldfish (radio,
   camera ranchu, uwb, ranchu-net, goldfish-logcat).
2. **Arranque sin recompilar kernel (Combo A)**: el kernel gbos lleva `androidboot.hardware=android-desktop`
   y `slot_suffix=_a`; se montan las particiones como `system_a`… (make_super) y `hook.sh` inyecta
   `init.android-desktop.rc` = copia del `init.ranchu.rc`. Recompilación de kernel: fase posterior.
3. **GMS/Play**: presente; certificación en hardware real por comprobar (fingerprint del emulador
   se conserva).
4. **Riesgos**: AVX-512 en vendor (gated, esperado), fstab /data en vdc (mount_all fallará,
   /data ya montado por stage0), qemu-props sin goldfish (falla sin daño), SELinux permissive.

## Siguiente paso

Build de la imagen `dist/gtvx86-*.img` y arranque en QEMU/OVMF (F1) → first-light en NUC8 (F2).
