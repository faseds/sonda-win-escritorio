# Actualizacion automatica medida de verdad: instala la version PREVIA publicada (0.2.0), arranca la app con su propio
# actualizador (busqueda al arrancar + actualizacion_buscar por el puente, actualizador.mjs), con la salida nativa por
# proxy.mjs (solo edsitlab.github.io:443) y WebView2 sin DNS; mira si la app se actualiza sola a la publicada; luego
# desinstala y comprueba que no queda rastro. Sin admin. No toca produccion.
# Uso: pwsh -NoProfile -File auto.ps1 -Previo X.exe [-Producto 'ULOX Business'] -Esperada 0.3.0 -Evidencia DIR
param(
  [Parameter(Mandatory = $true)][string]$Previo,
  [string]$Producto = 'ULOX',
  [string]$Esperada = '0.3.0',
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
$prod = if ($Producto -eq 'ULOX Business') { 'ulox-business-escritorio' } else { 'ulox-escritorio' }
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
  foreach ($k in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce', 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Compatibility Assistant\Store') {
    try { $r += @((Get-Item $k -ErrorAction Stop).GetValueNames() | Where-Object { $_ -match 'ulox' } | ForEach-Object { "$k :: $_" }) } catch {}
  }
  $r | Sort-Object | Set-Content -Encoding utf8 $f
}
function Esperar([scriptblock]$c, [int]$s) { $t0 = Get-Date; while (((Get-Date) - $t0).TotalSeconds -lt $s) { if (& $c) { return $true }; Start-Sleep -Milliseconds 500 }; return [bool](& $c) }
$vivos = { @(Get-CimInstance Win32_Process -Filter "Name='ulox-desktop.exe' OR Name='uloxsc.exe'" -ErrorAction SilentlyContinue | Where-Object { "$($_.ExecutablePath)".StartsWith($dirApp, [StringComparison]::OrdinalIgnoreCase) }) }

Apunta "== auto $Producto previo=$Previo esperada=$Esperada"
Apunta "PC: $([Environment]::OSVersion.VersionString); admin=$(([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))"
if (Entrada) { Falla "ya habia $Producto instalado antes de empezar: se para"; exit 2 }
Foto (Join-Path $Evidencia 'antes.txt')

# Lo que el actualizador pide al sitio de descargas (paquete/actualizacion.json del binario: <indice_base><producto>/indice.json y tauri.json).
foreach ($f in 'indice.json', 'tauri.json') {
  $u = "https://edsitlab.github.io/ulox-descargas/escritorio/$prod/$f"
  try { $w = Invoke-WebRequest -Uri $u -MaximumRedirection 0 -SkipHttpErrorCheck -UseBasicParsing -TimeoutSec 30; Apunta "sitio: GET $u -> HTTP $($w.StatusCode) ($($w.RawContentLength) B)" }
  catch { Apunta "sitio: GET $u -> error $($_.Exception.Message)" }
}

$sha = (Get-FileHash -Algorithm SHA256 $Previo).Hash.ToLower()
$p = Start-Process -FilePath $Previo -ArgumentList '/S' -Wait -PassThru
$ok = Esperar { (Entrada) -and (Test-Path $exeApp) } 180
$e = Entrada
if ($p.ExitCode -eq 0 -and $ok) { Ok "previo instalado sin admin (rc 0) sha256=$sha version=$($e.DisplayVersion)" } else { Falla "previo: rc=$($p.ExitCode) app=$(Test-Path $exeApp)" }
$vAntes = "$($e.DisplayVersion)"
$fvAntes = (Get-Item $exeApp).VersionInfo.ProductVersion

# Proxy de la salida nativa (solo el sitio de descargas).
$pp = 8899
$plog = Join-Path $Evidencia 'proxy.txt'
$px = Start-Process -FilePath (Get-Command node).Source -ArgumentList @((Join-Path $PSScriptRoot 'proxy.mjs'), "$pp", "`"$plog`"") -PassThru -WindowStyle Hidden
Esperar { (Test-Path $plog) -and ((Get-Content $plog -Raw) -match 'ESCUCHANDO') } 15 | Out-Null

$json = Join-Path $Evidencia 'actualizador.json'
$con = @()
$psi = [Diagnostics.ProcessStartInfo]::new('node'); foreach ($a in @((Join-Path $PSScriptRoot 'actualizador.mjs'), $exeApp, $json, '9334', "$pp", (Join-Path $Evidencia 'sin-rastro.log'))) { $psi.ArgumentList.Add($a) }
$psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
$n = [Diagnostics.Process]::Start($psi); $so = $n.StandardOutput.ReadToEndAsync(); $se = $n.StandardError.ReadToEndAsync()
$instaladores = @()
while (-not $n.HasExited) {
  $ids = @(Get-Process -Name 'ulox-desktop', 'uloxsc', 'msedgewebview2' -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
  if ($ids.Count) {
    $con += @(Get-NetTCPConnection -ErrorAction SilentlyContinue | Where-Object { $ids -contains $_.OwningProcess -and $_.RemoteAddress -notmatch '^(127\.|::1$|0\.0\.0\.0$|::$)' } |
      ForEach-Object { "$($_.OwningProcess) $($_.RemotePort) $($_.State)" })
  }
  $instaladores += @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'setup|install|nsis' -and "$($_.ExecutablePath)" -match 'Temp|ulox' } | ForEach-Object { "$($_.ProcessId) $($_.Name)" })
  Start-Sleep -Milliseconds 1000
}
Apunta "actualizador.mjs rc=$($n.ExitCode) $($so.Result.Trim())"
if ($se.Result.Trim()) { Apunta "actualizador.mjs stderr $($se.Result.Trim() -replace '\s+', ' ')" }
$con = @($con | Sort-Object -Unique); $con | Set-Content -Encoding utf8 (Join-Path $Evidencia 'conexiones.txt')
if ($con.Count -eq 0) { Ok '0 conexiones TCP directas fuera de loopback de ulox-desktop/uloxsc/WebView2 (todo por el proxy)' } else { Falla "conexiones directas fuera (puerto remoto): $($con -join '; ')" }
$instaladores = @($instaladores | Sort-Object -Unique); Apunta "procesos de instalador vistos durante la prueba: $($instaladores.Count) $($instaladores -join '; ')"

# Esperar a que acabe cualquier instalacion lanzada por el actualizador y el vigilante sin_rastro.
Esperar { @(& $vivos).Count -eq 0 } 150 | Out-Null
Stop-Process -Id $px.Id -Force -ErrorAction SilentlyContinue
$pl = @(Get-Content $plog)
$perm = @($pl | Where-Object { $_ -match ' PERMITIDO ' }); $den = @($pl | Where-Object { $_ -match ' DENEGADO ' })
Apunta "proxy: $($perm.Count) CONNECT permitidos al sitio de descargas; $($den.Count) denegados (proxy.txt)"

$e = Entrada
$vDespues = "$($e.DisplayVersion)"
$fvDespues = if (Test-Path $exeApp) { (Get-Item $exeApp).VersionInfo.ProductVersion } else { 'sin exe' }
Apunta "version instalada: antes entrada=$vAntes exe=$fvAntes ; despues entrada=$vDespues exe=$fvDespues"
if (Test-Path $json) {
  $j = Get-Content $json -Raw | ConvertFrom-Json
  Apunta "app: version=$($j.version) estado_tras_arranque=$($j.estado_tras_arranque) buscar=$($j.buscar) estado_tras_buscar=$($j.estado_tras_buscar) cierre=$($j.cierre)"
}
if ($vDespues -eq $Esperada) { Ok "ACTUALIZACION AUTOMATICA: la $vAntes instalada paso sola a $vDespues" }
else { Falla "ACTUALIZACION AUTOMATICA: la $vAntes instalada NO paso a $Esperada por su actualizador (sigue en $vDespues)" }

# Desinstalar y sin rastro.
if ($e) { Start-Process -FilePath ("$($e.UninstallString)".Trim('"')) -ArgumentList '/S' -Wait }
$limpio = Esperar { -not (Entrada) -and -not (Test-Path $exeApp) -and -not (Test-Path $uloxsc) } 180
if ($limpio) { Ok 'desinstalado (sin entrada, sin app, sin conector)' } else { Falla "queda entrada=$([bool](Entrada)) app=$(Test-Path $exeApp)" }
Foto (Join-Path $Evidencia 'despues.txt')
$d = @(Compare-Object (Get-Content (Join-Path $Evidencia 'antes.txt')) (Get-Content (Join-Path $Evidencia 'despues.txt')))
$d | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" } | Set-Content -Encoding utf8 (Join-Path $Evidencia 'diferencia.txt')
if ($d.Count -eq 0) { Ok 'sin rastro: antes y despues identicos' } else { Falla "rastro: $($d.Count) diferencias (diferencia.txt)" }
Apunta "== fin fallos=$($script:fallos) en $([int]((Get-Date) - $inicio).TotalSeconds) s"
exit [int]($script:fallos -gt 0)
