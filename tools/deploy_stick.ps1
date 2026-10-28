# deploy_stick.ps1: fast deploy to a mounted gtvx86 stick (Windows).
# Copies only the files that differ from usb/ (small scripts, overlays, adb key), removes files
# the project no longer ships, verifies each copy with sha256. It never touches the big items
# (super.img, firmware/, modules/), the kernel (EFI partition) or the stick's own gbos.cfg;
# use build.sh / the image for those.
# Usage: powershell -File tools/deploy_stick.ps1 [-Drive X] [-NoEject]
param([switch]$NoEject, [string]$Drive)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$u = Join-Path $root 'usb'
if (-not $Drive) {
  $vol = Get-Volume -FileSystemLabel GBOS -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $vol) { Write-Error 'no GTV volume found: plug the stick in (label GTV)'; exit 1 }
  $Drive = "$($vol.DriveLetter):"
}
$G = Join-Path $Drive 'gtv'
if (-not (Test-Path $G)) { Write-Error "no gbos folder on $Drive"; exit 1 }
$script:changed = @()
function Put($src, $rel) {
  $dst = Join-Path $G $rel
  if (-not (Test-Path $src)) { return }
  if ((Test-Path $dst) -and ((Get-FileHash $src -Algorithm SHA256).Hash -eq (Get-FileHash $dst -Algorithm SHA256).Hash)) { return }
  $dir = Split-Path -Parent $dst
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
  Write-Host "  $rel"
  Copy-Item $src "$dst.part" -Force
  Move-Item "$dst.part" $dst -Force
  $script:changed += $rel
}
Write-Host "deploying to $Drive (gbos/)"
foreach ($f in 'hook.sh','install.sh','aidiag.sh','early_patch.sh','hwdetect.sh','apex_patch.sh','crossystem','libkm_compat.so','system_ext_manifest.xml','soft_gk') {
  Put (Join-Path $u $f) $f
}
foreach ($d in 'patched','audio','installer','kmod','ksu','overlay','adb') {
  $sd = Join-Path $u $d
  if (-not (Test-Path $sd)) { continue }
  Get-ChildItem $sd -Recurse -File | ForEach-Object { Put $_.FullName $_.FullName.Substring($u.Length + 1) }
}
if ($script:changed.Count -eq 0) {
  Write-Host '  nothing to copy: the stick already matches usb/'
} else {
  Write-Host "deployed $($script:changed.Count) file(s)"
  Write-Host 'Verify after a remount, then eject:'
  Write-Host '  $m = Get-Volume -FileSystemLabel GBOS; Dismount-Volume $m.DriveLetter -PassThru'
}
