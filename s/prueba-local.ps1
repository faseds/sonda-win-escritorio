# Prueba real del instalador en ESTE PC, sin administrador y sin tocar produccion:
#  instalacion silenciosa, arranque con la red de salida cortada (pantalla.mjs), lectura de la pantalla de entrada por
#  CDP, conexiones TCP de la app/conector/WebView2 muestreadas cada segundo (fuera de loopback = FALLA), motor de
#  montaje (uloxsc motor-check), cierre con WM_CLOSE, desinstalacion silenciosa y diferencia antes/despues.
#  Con -Previo: instala antes el instalador previo (0.1.0 publicado), lo arranca igual, y encima instala -Instalador
#  (actualizacion), comprobando version, ficheros y arranque.
# Uso: pwsh -NoProfile -File prueba-local.ps1 -Instalador X.exe [-Previo Y.exe] [-Producto 'ULOX Business'] -Evidencia DIR
param(
  [Parameter(Mandatory = $true)][string]$Instalador,
  [string]$Previo = '',
  [string]$Producto = 'ULOX',
  [Parameter(Mandatory = $true)][string]$Evidencia
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force $Evidencia | Out-Null
$reg = Join-Path $Evidencia 'registro.txt'
$script:fallos = 0
function Apunta([string]$t) { $l = "$(Get-Date -Format 'HH:mm:ss') $t"; Write-Host $l; Add-Content -Path $reg -Value $l -Encoding utf8 }
function Ok([string]$t) { Apunta "OK        $t" }
function Falla([string]$t) { $script:fallos++; Apunta "FALLA     $t" }
$dirApp = Join-Path $env:LOCALAPPDATA $Producto
$exeApp = Join-Path $dirApp 'ulox-desktop.exe'
$uloxsc = Join-Path $dirApp 'sidecar\uloxsc.exe'
$pantalla = Join-Path $PSScriptRoot 'pantalla.mjs'
$inicio = Get-Date

function Entrada {
  foreach ($k in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall') {
    try { foreach ($c in (Get-ChildItem $k -ErrorAction Stop)) { $p = Get-ItemProperty $c.PSPath; if ("$($p.DisplayName)" -eq $Producto) { return $p } } } catch {}
  }
  return $null
}
function Foto([string]$f) {
  $r = @()
  foreach ($d in @($dirApp, (Join-Path $env:APPDATA $Producto), "$env:APPDATA\Microsoft\Windows\Start Menu\Programs")) {
    $r += (Get-ChildItem -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
  }
  $r += (Get-ChildItem $env:LOCALAPPDATA -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'app.ulox*' } | ForEach-Object { $_.FullName })
  $r += (Get-ChildItem $env:APPDATA -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'app.ulox*' } | ForEach-Object { $_.FullName })
  $r += (Get-ChildItem $env:TEMP -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'ulox*' } | ForEach-Object { $_.FullName })
  $r += (Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
  $r += (Get-ChildItem 'HKCU:\Software' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
  # Marcas que limpia el vigilante: RunOnce de la sesion y valores del Asistente de compatibilidad con la ruta de la app.
  foreach ($k in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce', 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Compatibility Assistant\Store') {
    try { $r += @((Get-Item $k -ErrorAction Stop).GetValueNames() | Where-Object { $_ -match 'ulox' } | ForEach-Object { "$k :: $_" }) } catch {}
  }
  $r | Sort-Object | Set-Content -Encoding utf8 $f
}
function Esperar([scriptblock]$c, [int]$s) { $t0 = Get-Date; while (((Get-Date) - $t0).TotalSeconds -lt $s) { if (& $c) { return $true }; Start-Sleep -Milliseconds 500 }; return [bool](& $c) }
function Instalar([string]$exe, [string]$et) {
  $sha = (Get-FileHash -Algorithm SHA256 $exe).Hash.ToLower()
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $p = Start-Process -FilePath $exe -ArgumentList '/S' -Wait -PassThru
  $listo = Esperar { (Entrada) -and (Test-Path $exeApp) -and (Test-Path $uloxsc) } 180
  $e = Entrada
  if ($p.ExitCode -eq 0 -and $listo) { Ok "$et`: instalado sin admin (rc 0, $([int]$sw.Elapsed.TotalSeconds) s) sha256=$sha version=$($e.DisplayVersion)" }
  else { Falla "$et`: rc=$($p.ExitCode) app=$(Test-Path $exeApp) conector=$(Test-Path $uloxsc) entrada=$([bool]$e)" }
  Get-ChildItem -LiteralPath $dirApp -Recurse -File -Force | ForEach-Object { "$($_.FullName.Substring($dirApp.Length)) $($_.Length) $((Get-FileHash -Algorithm SHA256 $_.FullName).Hash.ToLower())" } | Set-Content -Encoding utf8 (Join-Path $Evidencia "ficheros-$et.txt")
  $wf = @(Get-ChildItem -LiteralPath $dirApp -Recurse -Force | Where-Object { $_.Name -match 'winfsp|fuse' })
  if ($wf.Count -eq 0) { Ok "$et`: nada de WinFsp/FUSE en la carpeta instalada" } else { Falla "$et`: hay WinFsp/FUSE instalado: $($wf.FullName -join ', ')" }
  $mc = & $uloxsc motor-check 2>&1 | Out-String
  Apunta "$et`: uloxsc motor-check rc=$LASTEXITCODE :: $($mc.Trim() -replace '\s+', ' ')"
}
function Arrancar([string]$et) {
  $json = Join-Path $Evidencia "pantalla-$et.json"
  $con = @()
  $psi = [Diagnostics.ProcessStartInfo]::new('node'); $psi.ArgumentList.Add($pantalla); $psi.ArgumentList.Add($exeApp); $psi.ArgumentList.Add($json)
  $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
  $n = [Diagnostics.Process]::Start($psi); $so = $n.StandardOutput.ReadToEndAsync(); $se = $n.StandardError.ReadToEndAsync()
  while (-not $n.HasExited) {
    $ids = @(Get-Process -Name 'ulox-desktop', 'uloxsc', 'msedgewebview2' -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    if ($ids.Count) {
      $con += @(Get-NetTCPConnection -ErrorAction SilentlyContinue | Where-Object { $ids -contains $_.OwningProcess -and $_.RemoteAddress -notmatch '^(127\.|::1$|0\.0\.0\.0$|::$)' } |
        ForEach-Object { "$($_.OwningProcess) $($_.RemoteAddress):$($_.RemotePort) $($_.State)" })
    }
    Start-Sleep -Milliseconds 1000
  }
  Apunta "$et`: pantalla.mjs rc=$($n.ExitCode) $($so.Result.Trim())"
  if ($se.Result.Trim()) { Apunta "$et`: stderr $($se.Result.Trim() -replace '\s+', ' ')" }
  $con = @($con | Sort-Object -Unique)
  $con | Set-Content -Encoding utf8 (Join-Path $Evidencia "conexiones-$et.txt")
  if ($con.Count -eq 0) { Ok "$et`: 0 conexiones TCP fuera de loopback de ulox-desktop/uloxsc/WebView2 durante el arranque" } else { Falla "$et`: conexiones fuera: $($con -join '; ')" }
  if ($n.ExitCode -eq 0) {
    $j = Get-Content $json -Raw | ConvertFrom-Json
    if ("$($j.href)" -like 'https://tauri.localhost/*' -and @($j.campos).Count -gt 0) { Ok "$et`: pantalla de entrada visible en $($j.href) ($(@($j.campos).Count) campos; botones: $(@($j.botones) -join ' | '))" }
    else { Falla "$et`: pantalla inesperada href=$($j.href) campos=$(@($j.campos).Count)" }
    Apunta "$et`: version (plugin app) = $($j.version); almacen_info = $($j.ordenes_almacen); cierre = $($j.cierre)"
  } else { Falla "$et`: no se leyo la pantalla (pantalla.mjs rc $($n.ExitCode))" }
  # Tras cerrar la app queda, POR DISENO, el vigilante de sin_rastro (el propio ulox-desktop.exe con
  # --sin-rastro-vigilante, huerfano): borra restos durante RESTOS_DURANTE=30 s (+ MARCAS_TRAS_BORRAR=20 s) y sale solo.
  # El 27-11 23:34 la primera version de esta prueba lo mato al momento y lo conto como FALLA (fallo del banco).
  # Ahora: el vigilante debe salir SOLO en <= 120 s; cualquier otro proceso vivo de la carpeta instalada es FALLA.
  $vivos = { @(Get-CimInstance Win32_Process -Filter "Name='ulox-desktop.exe' OR Name='uloxsc.exe'" -ErrorAction SilentlyContinue | Where-Object { "$($_.ExecutablePath)".StartsWith($dirApp, [StringComparison]::OrdinalIgnoreCase) }) }
  $sw = [Diagnostics.Stopwatch]::StartNew()
  foreach ($p in (& $vivos)) { Apunta "$et`: tras cerrar: pid $($p.ProcessId) padre $($p.ParentProcessId) $($p.Name) args: $("$($p.CommandLine)".Replace($exeApp, '<app>') -replace '^"?<app>"?\s*', '' -replace '\s+', ' ')" }
  $otros = @(& $vivos | Where-Object { "$($_.CommandLine)" -notmatch '--sin-rastro-vigilante' })
  foreach ($p in $otros) { Falla "$et`: sigue vivo $($p.Name) $($p.ProcessId) tras cerrar (no es el vigilante)"; Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
  $salio = Esperar { @(& $vivos).Count -eq 0 } 120
  if ($salio) { Ok "$et`: tras cerrar no queda ningun proceso de la app (vigilante salio solo en $([int]$sw.Elapsed.TotalSeconds) s)" }
  else { foreach ($p in (& $vivos)) { Falla "$et`: el vigilante $($p.ProcessId) sigue vivo pasados 120 s"; Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue } }
}
function Desinstalar([string]$et) {
  $e = Entrada
  if (-not $e) { Falla "$et`: no hay entrada de desinstalar"; return }
  Start-Process -FilePath ("$($e.UninstallString)".Trim('"')) -ArgumentList '/S' -Wait
  $limpio = Esperar { -not (Entrada) -and -not (Test-Path $exeApp) -and -not (Test-Path $uloxsc) } 180
  if ($limpio) { Ok "$et`: desinstalado (sin entrada, sin app, sin conector)" } else { Falla "$et`: queda entrada=$([bool](Entrada)) app=$(Test-Path $exeApp) conector=$(Test-Path $uloxsc)" }
}

Apunta "== prueba-local $Producto instalador=$Instalador previo=$Previo"
Apunta "PC: $([Environment]::OSVersion.VersionString); admin=$(([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)); servicio WinFsp=$([bool](Get-Service -Name 'WinFsp*' -ErrorAction SilentlyContinue)); dokan2=$([bool](Get-Service -Name 'dokan*' -ErrorAction SilentlyContinue))"
if (Entrada) { Falla "ya habia $Producto instalado antes de empezar: se para"; exit 2 }
Foto (Join-Path $Evidencia 'antes.txt')
if ($Previo) { Instalar $Previo 'previo'; Arrancar 'previo' }
Instalar $Instalador 'nuevo'
if ($Previo) {
  $a = Get-Content (Join-Path $Evidencia 'ficheros-previo.txt') | ForEach-Object { ($_ -split ' ')[0] }
  $b = Get-Content (Join-Path $Evidencia 'ficheros-nuevo.txt') | ForEach-Object { ($_ -split ' ')[0] }
  $solo = @($a | Where-Object { $b -notcontains $_ })
  if ($solo.Count) { Apunta "actualizacion: quedan de la previa ficheros que la nueva no trae: $($solo -join ', ')" } else { Ok 'actualizacion: no queda ningun fichero de la previa que la nueva no traiga' }
  $mismos = @(Compare-Object (Get-Content (Join-Path $Evidencia 'ficheros-previo.txt')) (Get-Content (Join-Path $Evidencia 'ficheros-nuevo.txt')) -IncludeEqual -ExcludeDifferent).Count
  Apunta "actualizacion: ficheros identicos (ruta, tamano y sha256) entre previa y nueva: $mismos"
}
Arrancar 'nuevo'
Desinstalar 'final'
Foto (Join-Path $Evidencia 'despues.txt')
$d = @(Compare-Object (Get-Content (Join-Path $Evidencia 'antes.txt')) (Get-Content (Join-Path $Evidencia 'despues.txt')))
$d | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" } | Set-Content -Encoding utf8 (Join-Path $Evidencia 'diferencia.txt')
if ($d.Count -eq 0) { Ok 'sin rastro: antes y despues identicos (carpeta, APPDATA, app.ulox*, TEMP ulox*, registro HKCU)' } else { Falla "rastro: $($d.Count) diferencias (diferencia.txt): $((($d | Select-Object -First 5) | ForEach-Object { $_.InputObject }) -join ', ')" }
Apunta "== fin fallos=$($script:fallos) en $([int]((Get-Date) - $inicio).TotalSeconds) s"
exit [int]($script:fallos -gt 0)
