# Notas para agentes trabajando en googletvx86

Lee `README.md` (qué/cómo) y `HANDOFF.md` (registro cronológico de errores y arreglos) primero.

## Reglas duras

- **Nunca borres el disco del usuario sin que teclee el número de serie en la máquina.**
  No añadas atajos. `gbos_install_confirm=` en el cmdline del kernel existe solo para pruebas QEMU.
- **Nunca commitees la imagen de Google TV** (`googletv/image/`, `googletv/parts/`, `dist/`) ni
  claves, tokens o datos personales. Este repo lleva solo scripts y documentación; las imágenes
  se descargan localmente y no se redistribuyen.
- Pregunta antes de descargar algo grande (imágenes, firmware) y di qué, de dónde y cuánto.
- Tras cambiar un fichero en el pendrive, haz el mismo cambio en `usb/` aquí (deben coincidir) y commitea.

## Flujo de trabajo con el usuario

- El PC objetivo no tiene adb por defecto; toda la evidencia viene de los logs del pendrive
  (`gtv/logs/boot-N/`). Leer primero `stage0-dmesg.txt`, `kmsg.log`, `logcat.txt`, `hwdetect.txt`.
- Deploy rápido: `tools/deploy_stick.sh` (macOS) o `tools/deploy_stick.ps1` (Windows). Luego el
  usuario arranca el pendrive y elige **1 (Update)**.
- Los cambios de kernel van a **ambas** copias EFI (`/Volumes/EFI/EFI/BOOT/BOOTX64.EFI` y
  `GTV/EFI/BOOT/`); el instalador actualiza la del disco.
- Imagen grande sin cambios: el instalador las omite; `UPDATE_FULL=1` en gtv.cfg fuerza todo.

## Trampas que ya costaron horas (heredadas de gbos-x86)

- **La ausencia de error no es éxito.** Comprueba que el log cubre el momento del evento
  (logs truncados por corrupción FAT, o kernel viejo desde la copia EFI equivocada).
- **Confirma el kernel en marcha:** `Linux version ... #N` en `kmsg.log`.
- **FAT:** leer más allá de la cadena de clusters real da ceros o EINVAL; copiar con
  `dd conv=noerror,sync` y quitar NULs. Nunca dejes que Android (vold) monte el pendrive.
- **init `exec`/`service` necesitan `seclabel` explícito**, incluso en permissive.
- **`$` en una línea de init `.rc` es una referencia a property.** No usar variables de shell ahí.
- **Los HALs del emulador (ranchu/goldfish) no existen en hardware real**: hay que sustituirlos
  por los reales en `hook.sh` (gráficos, audio, wifi) y ocultar los servicios que esperan
  dispositivos goldfish.
- **Trusty/GSC nunca responden aquí**: un cuelgue esperando uno significa ocultarlo en `hook.sh`.
- La imagen SDK es una build de **emulador**: `ro.boot.qemu=1`, dispositivos virtio. Muchos props
  se leen al arrancar desde `/proc/cmdline` del kernel: el cmdline está compilado en
  `BOOTX64.EFI` (`kernel/isa_emu_patch/generic_cmdline.txt`).

## Dónde corre cada cosa

- Builds de kernel: docker volume `gbos-ksrc` (/build/src, /build/out), imagen `gbos-kbuild`,
  `kernel/isa_emu_patch/build.sh` (se comparte con gbos-x86, no renombrar ahí).
- Extracción de la imagen TV: `python3 tools/fetch_googletv.py` (usa `tools/lp_extract.py`).
- Imágenes: `tools/make_gtv_image.sh` (estándar/looper) → `dist/`.
- Chequeos de sintaxis: `sh -n usb/hook.sh usb/install.sh usb/stage0_init.sh usb/apex_patch.sh`.

## Commits

Termina los mensajes con `Co-Authored-By: <modelo> <noreply@...>`. Añade una línea con fecha a
`HANDOFF.md` por cada cosa aprendida en hardware o QEMU.
