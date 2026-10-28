# gtvx86 handoff

## Objetivo

Ejecutar Google TV (imagen SDK `system-images;android-36;google-tv;x86_64`, Android 16) de forma
nativa en PCs x86_64, arrancable desde USB e instalable en disco interno, reutilizando la
infraestructura de gbos-x86 (kernel con ISA-emu, stage0, instalador).

## 2026-10-28 — F0 completado y F1 en marcha

- Imagen SDK descargada (1,01 GB, SHA1 a2dce291…) e instalada en el SDK local
  (`system-images/android-36/google-tv/x86_64`); particiones extraídas a `googletv/parts/`
  con `tools/fetch_googletv.py` (system/vendor/product/system_ext ext4; system_dlkm erofs;
  **no hay vendor_dlkm**).
- Radiografía completa en `docs/SPIKE.md` y `docs/HAL-MATRIX.md`. Confirmado en el emulador
  (WHPX, AVD gtv36): launcher `com.google.android.apps.tv.launcherx`, Play Store, features
  leanback, Widevine L3, swcodec APEX.
- `isa_scan` del vendor: 327 ELF, **AVX-512 ×677 en 5 ficheros** (no emulado por el kernel gbos;
  como en lapis se espera que esté gated por CPU checks — vigilar en hardware).
- Andamiaje copiado de gbos-x86 y renombrado a gtv (etiquetas GTV/GTVSYS/GTV_EFI/GTV_META/GTV_DATA);
  el token del kernel `gbos_install_confirm` se mantiene (kernel precompilado).
- `hook.sh` reescrito para TV: rc overlay (`init.android-desktop.rc` ← `init.ranchu.rc`),
  vendor build.prop overlay (qemu=0, densidad 320), gtv.rc (logcat/sync/adb TCP 5555 + adb_keys/KSU).
- `stage0_init.sh`: montaje `-t auto` (ext4/erofs), menú GoogleTVx86. `gtv.cfg`: MODE=ask,
  LOAD_I915=1, DENSITY=320.
- `build.sh` + `tools/make_gtv_image.sh` (partes desde googletv/parts, sin vendor_dlkm,
  sha256 portable, dirs overlay/adb incluidas en instalador).
- **Combo A decidido**: arrancar sin recompilar el kernel — particiones `system_a`… en el super
  (slot_suffix=_a del cmdline precompilado) + rc overlay en hook.sh. Rebuild de kernel (cmdline
  `hardware=ranchu` sin suffix, initramfs con el stage0 gtv) queda para después.

## Trampas encontradas (para no repetirlas)

- PowerShell `-replace` es **case-insensitive**: para renombrar gbos→gtv hay que usar `-creplace`.
- `wsl bash -c "..."` desde PowerShell: las comillas dobles y `$` se expanden en PowerShell;
  usar `bash -c '...'` con comillas simples en PS y dobles dentro.
- `debugfs rdump` no funciona contra `/mnt/g` (drvfs: chown EPERM); extraer a `~/gtvtree` (ext4).
- `shasum` no existe en Ubuntu; usar helper sha256sum/shasum (ya aplicado).
- Los scripts creados con el editor llevan CRLF; pasarlos a LF antes de `sh -n`.
- Los procesos `wsl bash -c '... &'` mueren al cerrar la sesión WSL: lanzarlos con
  `Start-Process wsl.exe -ArgumentList ...` desde Windows, o ejecutar un script (build/run_all.sh).
- `screendump` del monitor QEMU + `tesseract` = la forma de leer la pantalla del guest sin VNC
  (el modelo no puede ver imágenes; OCR del framebuffer sí).
- El kernel gbos no tiene driver serie 8250: `console=ttyS0` no imprime nada en QEMU.
- QEMU: usar `-cpu host` (qemu64 no tiene AVX → el gate AVX de hook.sh para el boot).
- La etiqueta de volumen FAT que leen blkid/findfs es la **entrada de directorio**, no el BPB:
  parchear el BPB a 0x47 no basta; hay que regenerar con `mkfs.fat -n GBOS` (o mlabel).
- El kernel precompilado lleva el stage0 de gbos (LABEL=GBOS, /gbos/gbos/gbos.cfg): las
  etiquetas/directorios del stick deben ser GBOS/GBOSSYS hasta recompilar el kernel.

## 2026-10-28 (tarde) — QEMU bring-up

- Imagen `dist/gtvx86-20261028.img` (6,7 GB) construida (build.sh + make_gtv_image.sh + docker).
- QEMU/OVMF/KVM en WSL (root): el kernel arranca, stage0 corre, pero findfs no encontraba el
  volumen: la etiqueta del directorio seguía siendo GTV (mkfs.fat -n GTV) aunque el BPB dijera
  GBOS. `make_gtv_image.sh` corregido a `-n GBOS`; rebuild en curso para la prueba definitiva.
