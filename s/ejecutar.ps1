# Ejecuta un caso de prueba-local.ps1 con el entorno del usuario REAL del proceso (Start-Process -Credential hereda
# el entorno del padre: se recalculan LOCALAPPDATA/APPDATA/TEMP desde el token).
param([Parameter(Mandatory = $true)][string]$Caso, [Parameter(Mandatory = $true)][string]$Base)
$ErrorActionPreference = 'Continue'
# El perfil sale del registro por el SID del token (GetFolderPath expande %USERPROFILE% heredado del padre: 03-12 run
# 47099234117 dio la carpeta del usuario del ejecutor).
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$perfil = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid").ProfileImagePath
$env:USERPROFILE = $perfil
$env:HOMEDRIVE = $perfil.Substring(0, 2); $env:HOMEPATH = $perfil.Substring(2)
$env:LOCALAPPDATA = Join-Path $perfil 'AppData\Local'
$env:APPDATA = Join-Path $perfil 'AppData\Roaming'
$env:TEMP = Join-Path $env:LOCALAPPDATA 'Temp'; $env:TMP = $env:TEMP
$env:USERNAME = [Environment]::UserName
New-Item -ItemType Directory -Force $env:TEMP | Out-Null
$ev = Join-Path $Base "ev\$Caso"
New-Item -ItemType Directory -Force $ev | Out-Null
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
@("usuario=$([Environment]::UserName)", "admin=$admin", "sesion=$((Get-Process -Id $PID).SessionId)", "LOCALAPPDATA=$env:LOCALAPPDATA", "APPDATA=$env:APPDATA", "TEMP=$env:TEMP", '--- whoami /groups') + @(whoami /groups) |
  Set-Content -Encoding utf8 (Join-Path $Base "identidad-$Caso.txt")
if ($Caso -in 'actualiza', 'rechazos', 'publica-030', 'publica-020') {
  # KPMG CR-54: actualizador frente al canal de PRUEBA (c.yml).
  & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'cr54.ps1') -Caso $Caso -Kit (Join-Path $Base 'kit') -Evidencia $ev
  exit $LASTEXITCODE
}
$nuevo = Join-Path $Base 'inst\ulox-business-escritorio-setup.exe'
$previo = Join-Path $Base 'prev\ulox-business-escritorio-setup.exe'
if ($Caso -eq 'auto-business') {
  # Actualizacion automatica: 0.2.0 publicada instalada; ¿la lleva su propio actualizador a la 0.3.0 publicada?
  & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'auto.ps1') -Previo $previo -Producto 'ULOX Business' -Esperada '0.3.0' -Evidencia $ev
  exit $LASTEXITCODE
}
$a = @('-Instalador', $nuevo, '-Producto', 'ULOX Business', '-Evidencia', $ev)
if ($Caso -eq 'actualiza-business') { $a += @('-Previo', $previo) }
& pwsh -NoProfile -File (Join-Path $PSScriptRoot 'prueba-local.ps1') @a
exit $LASTEXITCODE
