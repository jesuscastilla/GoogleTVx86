# GoogleTVx86 (gtvx86)

Google TV (build del SDK `system-images;android-36;google-tv;x86_64`, Android 16) ejecutándose
**de forma nativa** en PCs x86_64: arranca desde un pendrive (live o persistente) o se instala en
el disco interno (NVMe/eMMC/SATA), con datos persistentes y Play Store.

**Estado: F0** — imagen descargada y particiones extraídas; inspección de HALs y arranque en
hardware pendientes. Nada funciona en un PC todavía.

## Cómo funciona

Reutiliza la infraestructura de [gbos-x86](https://github.com/linuxkid473/gbos-x86) (kernel
x86_64 con emulación de instrucciones, stage0, instalador y menú de arranque):

```text
UEFI
 └─ EFI/BOOT/BOOTX64.EFI        kernel gbos + stage0 (initramfs)
     └─ stage0
         ├─ busca el volumen GTV (USB) o GTVSYS (instalado)
         ├─ monta super.img (system/vendor/product/system_ext/system_dlkm)
         ├─ ejecuta hook.sh: props, HALs reales, parches, keylayout
         └─ switch_root → /system/bin/init   (Google TV API 36)
```

La imagen de Google TV del SDK es una imagen de **emulador**: sus HALs `ranchu`/`goldfish`
no existen en hardware real. `hook.sh` los sustituye por los HALs reales donados de gbos
(minigbm + drm_hwcomposer, audio HDA/HDMI, evdev, ...), manteniendo el resto del vendor intacto.

## Requisitos de build

- Windows 10/11 + WSL2 Ubuntu (o macOS/Linux) con **docker** en marcha, `python3`, `curl`.
- ~35 GB de disco libre. La imagen de Google TV (1,01 GB) se descarga del SDK de Android
  (`sdkmanager "system-images;android-36;google-tv;x86_64"` o `tools/fetch_googletv.py`).

## Build

```sh
# 1. Obtener la imagen de Google TV (vía SDK instalado o zip del repositorio)
python3 tools/fetch_googletv.py

# 2. Generar la imagen flashable (pendrive)
./build.sh --standard          # live USB + instalador (MODE=ask)
./build.sh --looper            # persistente, arranque directo (MODE=boot)
```

Flasha `dist/gtvx86-YYYYMMDD.img` con Rufus, balenaEtcher o `dd` y arranca (Secure Boot off,
F12 en el logo). Nada se escribe en el disco interno sin teclear su número de serie.

## Hardware de referencia

| Equipo | GPU | Estado |
|---|---|---|
| Intel NUC8BEH (i3-8109U) | UHD 620 (i915) | objetivo first-light |
| Desktop ASUS (i5-11600K) | iGPU UHD 750 (i915) — recomendado | objetivo first-light |
| Desktop ASUS (i5-11600K) | GTX 970 (nouveau + NVK) — experimental | tras F2 |
| Desktop AMD (RX 5700 XT) | amdgpu + RADV | siguiente |

## Nota legal

La imagen de Google TV es propietaria y su licencia de SDK está pensada para desarrollo/emulador.
Este repo contiene **solo scripts y documentación**: la imagen se descarga localmente y no se
redistribuye. Uso personal.

## Estructura

```text
googletv/   BUILD (build fijada) · parts/ · image/ · qemu/
usb/        stage0_init.sh · hook.sh · install.sh · gtv.cfg · audio/ · patched/ · ...
kernel/     fuentes y scripts de build (kernel = usb/out/BOOTX64.EFI)
tools/      fetch_googletv.py · make_gtv_image.sh · lp_extract.py · ...
docs/       SPIKE.md · HAL-MATRIX.md · HARDWARE.md
```
