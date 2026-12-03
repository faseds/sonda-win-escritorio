# KPMG CR-54: el actualizador del escritorio de extremo a extremo, como usuario ESTANDAR, frente al canal de PRUEBA que
# sirve servidor.mjs (edsitlab.github.io -> 127.0.0.1, CA de prueba en LocalMachine\Root; lo monta c.yml como admin).
# Cada sesion: elige canal (C:\prueba\canal-actual.txt), arranca proxy.mjs, dialogos.ps1 (UI Automation) y e2e.mjs, y
# apunta version instalada (entrada de desinstalacion y version del exe) antes y despues.
#   actualiza   : 0.3.1 -> canal A (0.3.2 contador 5) + Instalar; reinicio: canal A otra vez (contador igual: al_dia);
#                 canal D (0.3.1 contador 6, degradacion) -> rechazo version, sigue 0.3.2.
#   rechazos    : 0.3.1 -> canal B (tauri.json firmado con OTRA clave minisign) + Instalar -> rechazo firma_updater;
#                 canal C1 (un byte del .ulxp cambiado), C2 (paquete de OTRO escenario) y C3 (un byte del manifiesto
#                 firmado, contenedor bien formado) -> rechazo paquete;
#                 canal A + Mas tarde -> aplazada. Siempre sigue la 0.3.1.
#   publica-030 / publica-020: el instalador publico viejo frente al canal A (+ Instalar si preguntara).
# Solo ASCII. Uso: pwsh -NoProfile -File cr54.ps1 -Caso X -Kit C:\prueba\kit -Evidencia DIR
param([Parameter(Mandatory = $true)][string]$Caso, [Parameter(Mandatory = $true)][string]$Kit, [Parameter(Mandatory = $true)][string]$Evidencia)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force $Evidencia | Out-Null
$reg = Join-Path $Evidencia 'registro.txt'
$script:fallos = 0
function Apunta([string]$t) { $l = "$((Get-Date).ToUniversalTime().ToString('HH:mm:ss'))Z $t"; Write-Host $l; Add-Content -Path $reg -Value $l -Encoding utf8 }
function Ok([string]$t) { Apunta "OK        $t" }
function Falla([string]$t) { $script:fallos++; Apunta "FALLA     $t" }
$Producto = 'ULOX'
$dirApp = Join-Path $env:LOCALAPPDATA $Producto
$exeApp = Join-Path $dirApp 'ulox-desktop.exe'
$canalActual = 'C:\prueba\canal-actual.txt'
function Entrada {
  foreach ($k in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall') {
    try { foreach ($c in (Get-ChildItem $k -ErrorAction Stop)) { $p = Get-ItemProperty $c.PSPath; if ("$($p.DisplayName)" -eq $Producto) { return $p } } } catch {}
  }
  return $null
}
function Esperar([scriptblock]$c, [int]$s) { $t0 = Get-Date; while (((Get-Date) - $t0).TotalSeconds -lt $s) { if (& $c) { return $true }; Start-Sleep -Milliseconds 500 }; return [bool](& $c) }
function Version { $e = Entrada; $fv = if (Test-Path $exeApp) { (Get-Item $exeApp).VersionInfo.ProductVersion } else { 'sin-exe' }; return "entrada=$($e.DisplayVersion) exe=$fv" }
$vivos = { @(Get-CimInstance Win32_Process -Filter "Name='ulox-desktop.exe' OR Name='uloxsc.exe'" -ErrorAction SilentlyContinue) }
function Instaladores { @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'setup|install|nsis|^Au_' -and $_.Name -notin @('TrustedInstaller.exe', 'msiexec.exe') } | ForEach-Object { "$($_.ProcessId) $($_.Name) $($_.CommandLine)" }) }

function Instalar([string]$exe) {
  $sha = (Get-FileHash -Algorithm SHA256 $exe).Hash.ToLower()
  $p = Start-Process -FilePath $exe -ArgumentList '/S' -Wait -PassThru
  $ok = Esperar { (Entrada) -and (Test-Path $exeApp) } 180
  if ($p.ExitCode -eq 0 -and $ok) { Ok "instalado sin admin $(Split-Path -Leaf $exe) sha256=$sha $(Version)" } else { Falla "instalar $(Split-Path -Leaf $exe): rc=$($p.ExitCode) $(Version)" }
}

# Una sesion: devuelve el objeto de e2e.mjs y deja su carpeta de evidencia.
function Sesion([string]$Etiqueta, [string]$Canal, [string]$Boton, [string]$Opcion = '') {
  $d = Join-Path $Evidencia $Etiqueta
  New-Item -ItemType Directory -Force $d | Out-Null
  Set-Content -Path $canalActual -Value $Canal -Encoding ascii -NoNewline
  Apunta "== sesion $Etiqueta canal=$Canal boton=$Boton antes: $(Version)"
  $pp = 8899
  $plog = Join-Path $d 'proxy.txt'
  $px = Start-Process -FilePath (Get-Command node).Source -ArgumentList @((Join-Path $PSScriptRoot 'proxy.mjs'), "$pp", "`"$plog`"") -PassThru -WindowStyle Hidden
  Esperar { (Test-Path $plog) -and ((Get-Content $plog -Raw) -match 'ESCUCHANDO') } 15 | Out-Null
  $dg = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'dialogos.ps1'), '-Salida', "`"$d`"", '-Boton', $Boton, '-Segundos', '900') -PassThru -WindowStyle Hidden
  Start-Sleep -Seconds 3
  $json = Join-Path $d 'app.json'
  $psi = [Diagnostics.ProcessStartInfo]::new('node')
  foreach ($a in @((Join-Path $PSScriptRoot 'e2e.mjs'), $exeApp, $json, '9334', "$pp", (Join-Path $d 'sin-rastro.log'))) { $psi.ArgumentList.Add($a) }
  if ($Opcion) { $psi.ArgumentList.Add($Opcion) }
  $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
  $n = [Diagnostics.Process]::Start($psi); $so = $n.StandardOutput.ReadToEndAsync(); $se = $n.StandardError.ReadToEndAsync()
  $inst = @()
  while (-not $n.HasExited) { $inst += Instaladores; Start-Sleep -Milliseconds 1000 }
  Apunta "e2e.mjs rc=$($n.ExitCode) $($so.Result.Trim())"
  if ($se.Result.Trim()) { Apunta "e2e.mjs stderr $($se.Result.Trim() -replace '\s+', ' ')" }
  # Si se lanzo un instalador, esperar a que termine (y a la app que relance).
  $t0 = Get-Date
  while (((Get-Date) - $t0).TotalSeconds -lt 240) { $x = Instaladores; $inst += $x; if (-not $x.Count -and ((Get-Date) - $t0).TotalSeconds -gt 20) { break }; Start-Sleep -Milliseconds 1000 }
  $inst = @($inst | Sort-Object -Unique); $inst | Set-Content -Encoding utf8 (Join-Path $d 'instaladores.txt')
  Apunta "procesos de instalador vistos: $($inst.Count)"
  $relanz = @(& $vivos | ForEach-Object { "$($_.ProcessId) $($_.Name) $($_.ExecutablePath)" })
  if ($relanz.Count) {
    Apunta "app en marcha tras la sesion (relanzada por el instalador?): $($relanz -join '; ')"
    $relanz | Set-Content -Encoding utf8 (Join-Path $d 'relanzada.txt')
    Start-Sleep -Seconds 20 # que la app relanzada haga su al_arrancar (confirma el pendiente) antes de cerrarla
    & taskkill /IM ulox-desktop.exe 2>&1 | Out-Null
    Esperar { @(& $vivos).Count -eq 0 } 30 | Out-Null
    if (@(& $vivos).Count) { & taskkill /F /IM ulox-desktop.exe 2>&1 | Out-Null; & taskkill /F /IM uloxsc.exe 2>&1 | Out-Null }
  }
  Esperar { @(& $vivos).Count -eq 0 } 60 | Out-Null
  Set-Content -Path (Join-Path $d 'parar.txt') -Value 'fin' -Encoding ascii
  Esperar { $dg.HasExited } 15 | Out-Null
  if (-not $dg.HasExited) { Stop-Process -Id $dg.Id -Force -ErrorAction SilentlyContinue }
  Stop-Process -Id $px.Id -Force -ErrorAction SilentlyContinue
  $dl = Join-Path $d 'dialogos.txt'
  if (Test-Path $dl) { Get-Content $dl | ForEach-Object { Apunta "  ui $_" } } else { Apunta '  ui sin registro de dialogos' }
  $sr = Join-Path $d 'sin-rastro.log'
  if (Test-Path $sr) { Get-Content $sr | Where-Object { $_ -match 'actualizador' } | ForEach-Object { Apunta "  app $_" } }
  $j = $null; if (Test-Path $json) { $j = Get-Content $json -Raw | ConvertFrom-Json }
  Apunta "== fin sesion $Etiqueta despues: $(Version)"
  return [pscustomobject]@{ j = $j; dialogos = $(if (Test-Path $dl) { Get-Content $dl -Raw } else { '' }); sinrastro = $(if (Test-Path $sr) { Get-Content $sr -Raw } else { '' }); inst = $inst }
}
function Fase($s) { try { return ($s.j.estados[-1].v | ConvertFrom-Json) } catch { return $null } }
function Busca($s) { try { return ($s.j.buscar | ConvertFrom-Json) } catch { return $null } }
function Dialogo($s, [string]$patron) { return [bool]($s.dialogos -match $patron) }

$inicio = Get-Date
Apunta "== cr54 caso=$Caso usuario=$([Environment]::UserName) admin=$(([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))"
if (Entrada) { Falla 'ya habia ULOX instalado antes de empezar: se para'; exit 2 }
$i031 = Join-Path $Kit 'inst\ULOX_0.3.1_x64-setup.exe'

switch ($Caso) {
  'actualiza' {
    Instalar $i031
    $s = Sesion '1-actualiza' 'A' 'Instalar'
    $v = Version
    if ((Dialogo $s 'titulo=\[ULOX: actualizaci[^\]]*n\] ') -and (Dialogo $s 'pulsado por UIA \[Instalar\]|reserva: tecla \{ENTER\}')) { Ok 'caso 1: dialogo de actualizacion visto y Instalar pulsado' } else { Falla 'caso 1: no se vio o no se pudo pulsar el dialogo de actualizacion' }
    if ($s.j.cierre -eq 'la app se cerro sola') { Ok 'caso 1: la app se cerro sola para instalar' } else { Falla "caso 1: la app no se cerro para instalar (cierre=$($s.j.cierre))" }
    if ($v -match 'entrada=0\.3\.2 exe=0\.3\.2') { Ok "caso 1: ACTUALIZADA 0.3.1 -> 0.3.2 ($v)" } else { Falla "caso 1: no quedo la 0.3.2 ($v)" }
    if ($s.sinrastro -match 'pendiente confirmada') { Ok 'caso 1: la 0.3.2 relanzada confirmo el pendiente' } else { Apunta 'caso 1: sin confirmacion en la app relanzada (se mira en la sesion siguiente)' }
    $s = Sesion '4b-contador-igual' 'A' 'MasTarde'
    $f = Fase $s; $b = Busca $s
    Apunta "caso 4b: version=$($s.j.version) estado=$($s.j.estados[-1].v) buscar=$($s.j.buscar)"
    if ($s.j.version -eq '0.3.2' -and $f.fase -eq 'al_dia' -and [int]$f.contador_instalado -eq 5 -and $b.fase -eq 'al_dia') { Ok 'caso 4b: 0.3.2 en marcha, contador instalado 5, canal con contador 5 -> al_dia' } else { Falla 'caso 4b: no al_dia con contador 5' }
    if ($s.sinrastro -match 'pendiente (confirmada|nada)') { Apunta "caso 4b: pendiente al arrancar: $([regex]::Match($s.sinrastro, 'pendiente \w+').Value)" }
    $s = Sesion '4a-degradacion' 'D' 'Instalar'
    $f = Fase $s; $b = Busca $s; $v = Version
    Apunta "caso 4a: version=$($s.j.version) estado=$($s.j.estados[-1].v) buscar=$($s.j.buscar)"
    if ($f.fase -eq 'rechazada' -and $f.codigo -eq 'version') { Ok "caso 4a: degradacion 0.3.1 (contador 6) rechazada: version ($($f.mensaje))" } else { Falla "caso 4a: degradacion no rechazada por version (fase=$($f.fase) codigo=$($f.codigo))" }
    if (Dialogo $s 'titulo=\[ULOX: actualizaci[^\]]*n\] ') { Falla 'caso 4a: se pregunto al usuario por la 0.3.1' } else { Ok 'caso 4a: no se ofrecio la 0.3.1 al usuario' }
    if ($v -match 'entrada=0\.3\.2 exe=0\.3\.2') { Ok "caso 4a: sigue la 0.3.2 ($v)" } else { Falla "caso 4a: cambio la version ($v)" }
  }
  'rechazos' {
    Instalar $i031
    foreach ($c in @(@('2-otra-clave', 'B', 'firma_updater'), @('3a-byte-ulxp', 'C1', 'paquete'), @('3b-otro-escenario', 'C2', 'paquete'), @('3c-manifiesto-alterado', 'C3', 'paquete'))) {
      $s = Sesion $c[0] $c[1] 'Instalar'
      $f = Fase $s; $v = Version
      Apunta "caso $($c[0]): estado=$($s.j.estados[-1].v) buscar=$($s.j.buscar)"
      if ($f.fase -eq 'rechazada' -and $f.codigo -eq $c[2]) { Ok "caso $($c[0]): rechazada $($f.codigo) ($($f.mensaje))" } else { Falla "caso $($c[0]): se esperaba rechazada $($c[2]) (fase=$($f.fase) codigo=$($f.codigo))" }
      if (Dialogo $s 'no instalada') { Ok "caso $($c[0]): el usuario ve el aviso de actualizacion no instalada" } else { Falla "caso $($c[0]): sin aviso al usuario" }
      if ($v -match 'entrada=0\.3\.1 exe=0\.3\.1') { Ok "caso $($c[0]): sigue la 0.3.1 ($v)" } else { Falla "caso $($c[0]): cambio la version ($v)" }
      if ($s.inst.Count) { Falla "caso $($c[0]): se lanzo un instalador: $($s.inst -join '; ')" } else { Ok "caso $($c[0]): ningun instalador lanzado" }
    }
    $s = Sesion 'control-mas-tarde' 'A' 'MasTarde'
    $f = Fase $s; $v = Version
    if ($f.fase -eq 'aplazada' -and $f.version -eq '0.3.2') { Ok 'control: canal bueno + Mas tarde -> aplazada 0.3.2' } else { Falla "control: se esperaba aplazada (fase=$($f.fase))" }
    if ($v -match 'entrada=0\.3\.1 exe=0\.3\.1') { Ok "control: sigue la 0.3.1 ($v)" } else { Falla "control: cambio la version ($v)" }
  }
  { $_ -in 'publica-030', 'publica-020' } {
    $ver = if ($Caso -eq 'publica-030') { '0.3.0' } else { '0.2.0' }
    Instalar (Join-Path $Kit "pub\ulox-escritorio-setup-$ver.exe")
    $s = Sesion "5-$Caso" 'A' 'Instalar'
    $v = Version
    Apunta "caso 5 $ver : version=$($s.j.version) estados=$(($s.j.estados | ForEach-Object { $_.v }) -join ' || ') buscar=$($s.j.buscar) estado_tras_buscar=$($s.j.estado_tras_buscar) error=$($s.j.error)"
    if ($v -match "entrada=$([regex]::Escape($ver))") { Ok "caso 5 $ver : no se actualiza ($v)" } else { Falla "caso 5 $ver : cambio la version ($v)" }
  }
  default { Falla "caso desconocido $Caso" }
}
$e = Entrada
if ($e) { Start-Process -FilePath ("$($e.UninstallString)".Trim('"')) -ArgumentList '/S' -Wait; if (Esperar { -not (Entrada) -and -not (Test-Path $exeApp) } 180) { Ok 'desinstalado' } else { Falla 'no se desinstalo' } }
Apunta "== fin fallos=$($script:fallos) en $([int]((Get-Date) - $inicio).TotalSeconds) s"
exit [int]($script:fallos -gt 0)
