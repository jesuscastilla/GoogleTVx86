# Contexto del Proyecto — GoogleTVx86 (`G:\GoogleTVx86`)

> **Estado inicial (28-10-2026).** Proyecto nuevo: port **nativo** de Google TV (imagen SDK
> `system-images;android-36;google-tv;x86_64`, Android 16) a PCs x86_64, arrancable e instalable
> desde pendrive, construido sobre la infraestructura de gbos-x86 (`G:\gbos`).
> Fuera de `G:\GITHUB`: no afecta al CONTEXT.md global de Barrioteca/Lebeche.

## Glosario

| Término | Significado |
|---|---|
| **gbos-x86 / gbOS86** | Port del Googlebook OS (`lapis`) a x86. Fuente del kernel, stage0, instalador y HALs. |
| **Google TV (build SDK)** | Imagen de emulador `google-tv` x86_64; HALs `ranchu`/`goldfish` a sustituir en hardware real. |
| **stage0 / hook.sh / gtv.cfg** | Arranque initramfs, parches previos a Android y configuración del pendrive. |
| **super.img** | Particiones dinámicas (system, vendor, product, system_ext, system_dlkm) empaquetadas por `make_super.py`. |
| **estándar vs looper** | Imagen live+instalador (MODE=ask) vs persistente (MODE=boot, /data ext4). |

## Decisiones de diseño

- Etiquetas de volumen propias: `GTV` (USB) y `GTV_EFI`/`GTVSYS`/`GTV_META`/`GTV_DATA` (instalado)
  para no colisionar con gbOS86.
- Kernel: `usb/out/BOOTX64.EFI` de gbos (6.18.21-gbos-whl, ISA-emu + KernelSU). Los tokens del
  cmdline `gbos_permissive` y `gbos_install_confirm` se **mantienen** (kernel precompilado).
- Build fijada en `googletv/BUILD` (API 36, rev 4, SHA1 a2dce291…). `tools/fetch_googletv.py`
  extrae las particiones; `tools/make_gtv_image.sh` genera las imágenes.
- HALs: sustituir ranchu por minigbm/drm_hwcomposer/audio HDA donados de gbos vía `hook.sh`
  (variante **V1**). Fallbacks: **V2** vendor lapis A17 + system TV A16; **V3** lapis + capa TV.

## Entorno

- Windows 11 + WSL2 Ubuntu (Docker OK, 12 núcleos, 23 GB RAM, 922 GB libres en `/`).
- Android SDK en `C:\Users\jesus\AppData\Local\Android\Sdk` (emulator 37.3.3, AVD `gtv36`).
- Fuente base: `G:\gbos` (fork `jesuscastilla/gbos-x86`). git sin remoto por ahora.

## Fases (plan aprobado)

- **F0** análisis de imagen (en curso) → **F1** pipeline + QEMU → **F2** first-light en NUC8
  (gráficos + entrada) → **F3** audio/red/persistencia + instalador → **F4** experiencia TV →
  **F5** docs/CI/release.
