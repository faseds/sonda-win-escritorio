# Diagnostico (no es la medida): por que en el ejecutor alojado no aparece la pagina CDP y de quien es la conexion :443.
param([string]$Exe, [string]$Sal)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force $Sal | Out-Null
$r = Join-Path $Sal 'diag.txt'
function A([string]$t) { Add-Content -Path $r -Value "$(Get-Date -Format 'HH:mm:ss') $t" -Encoding utf8 }
A "sesion propia=$((Get-Process -Id $PID).SessionId) usuario=$([Environment]::UserName) interactivo=$([Environment]::UserInteractive)"
foreach ($p in (Get-CimInstance Win32_Process -Filter "Name='explorer.exe' OR Name='Runner.Worker.exe' OR Name='Runner.Listener.exe' OR Name='winlogon.exe'")) { A "proc $($p.Name) pid=$($p.ProcessId) sesion=$($p.SessionId)" }
foreach ($k in 'HKLM:\SOFTWARE\Policies\Microsoft', 'HKCU:\SOFTWARE\Policies\Microsoft', 'HKLM:\SOFTWARE\WOW6432Node\Policies\Microsoft') { Get-ChildItem $k -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Edge|WebView' } | ForEach-Object { $it = $_; A "politica $($it.Name): $(($it.GetValueNames() | ForEach-Object { "$_=$($it.GetValue($_))" }) -join '; ')" } }
A "env WEBVIEW2*: $((Get-ChildItem env: | Where-Object Name -like 'WEBVIEW2*' | ForEach-Object { $_.Name }) -join ',')"
A "query user: $((query user 2>&1 | Out-String) -replace '\s+', ' ')"
Start-Process -FilePath (Join-Path $PSScriptRoot '..\inst\ulox-business-escritorio-setup.exe') -ArgumentList '/S' -Wait
A "instalado: $(Test-Path $Exe)"
function Muestra([string]$et, [int]$seg, [int]$puerto) {
  for ($i = 0; $i -lt $seg; $i += 3) {
    $ps = @(Get-CimInstance Win32_Process -Filter "Name='ulox-desktop.exe' OR Name='msedgewebview2.exe' OR Name='uloxsc.exe' OR Name='WerFault.exe'")
    $ids = @($ps | ForEach-Object { $_.ProcessId })
    $tcp = @(Get-NetTCPConnection -ErrorAction SilentlyContinue | Where-Object { $ids -contains $_.OwningProcess } | ForEach-Object { "$($_.OwningProcess) $($_.LocalAddress):$($_.LocalPort)->$($_.RemoteAddress):$($_.RemotePort) $($_.State)" })
    $cdp = try { (Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 "http://127.0.0.1:$puerto/json/list").Content -replace '\s+', ' ' } catch { "no: $($_.Exception.Message)" }
    $ven = @(Get-Process -Name 'ulox-desktop' -ErrorAction SilentlyContinue | ForEach-Object { "$($_.Id) hwnd=$($_.MainWindowHandle) titulo=$($_.MainWindowTitle) resp=$($_.Responding)" })
    A "$et t=$i procs=$($ps.Count) [$((($ps | ForEach-Object { "$($_.Name)/$($_.ProcessId)/p$($_.ParentProcessId)/s$($_.SessionId)" }) -join ' '))] tcp=[$($tcp -join '; ')] ventana=[$($ven -join '; ')] cdp=$($cdp.Substring(0, [Math]::Min(300, $cdp.Length)))"
    Start-Sleep -Seconds 3
  }
  foreach ($p in (Get-CimInstance Win32_Process -Filter "Name='msedgewebview2.exe' OR Name='ulox-desktop.exe'")) { A "$et cmd $($p.ProcessId): $("$($p.CommandLine)".Substring(0, [Math]::Min(600, "$($p.CommandLine)".Length)))" }
  foreach ($p in (Get-CimInstance Win32_Process -Filter "Name='msedgewebview2.exe'" | Where-Object { "$($_.CommandLine)" -match '--embedded-browser-webview=1' -and "$($_.CommandLine)" -notmatch '--type=' })) { $c = "$($p.CommandLine)"; A "$et navegador $($p.ProcessId): remote-debugging=$($c -match 'remote-debugging') host-resolver=$($c -match 'host-resolver') largo=$($c.Length) cola=$($c.Substring([Math]::Max(0, $c.Length - 700)))" }
  $todos = @(Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue | Where-Object { $_.RemoteAddress -notmatch '^(127\.|::1$)' } | ForEach-Object { $pp = Get-CimInstance Win32_Process -Filter "ProcessId=$($_.OwningProcess)"; "$($_.OwningProcess) $($pp.Name) ->$($_.RemoteAddress):$($_.RemotePort)" })
  A "$et todas las conexiones establecidas de la maquina: $($todos -join '; ')"
  taskkill /F /IM ulox-desktop.exe 2>&1 | Out-Null
  Start-Sleep -Seconds 3
}
$MUERTO = 'http://127.0.0.1:9'
foreach ($v in 'HTTPS_PROXY', 'HTTP_PROXY', 'ALL_PROXY') { Set-Item "env:$v" $MUERTO }
$env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS = '--remote-debugging-port=9333 --remote-allow-origins=* --host-resolver-rules="MAP * ~NOTFOUND , EXCLUDE localhost , EXCLUDE tauri.localhost , EXCLUDE ipc.localhost , EXCLUDE 127.0.0.1"'
$p = Start-Process -FilePath $Exe -PassThru
A "A (como pantalla.mjs) pid=$($p.Id)"
Muestra 'A' 25 9333
$env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS = '--remote-debugging-port=9334 --remote-allow-origins=*'
$p = Start-Process -FilePath $Exe -PassThru
A "B (solo CDP, sin reglas DNS) pid=$($p.Id)"
Muestra 'B' 25 9334
Get-ChildItem -LiteralPath $env:TEMP -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'ulox*' } | ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue | Select-Object -First 80 | ForEach-Object { A "temp: $($_.FullName) $($_.Length)" } }
Get-WinEvent -LogName Application -MaxEvents 40 -ErrorAction SilentlyContinue | Where-Object { $_.Message -match 'ulox|webview' } | ForEach-Object { A "evento $($_.Id) $($_.ProviderName): $(($_.Message -replace '\s+', ' ').Substring(0, [Math]::Min(400, $_.Message.Length)))" }
A 'fin'
