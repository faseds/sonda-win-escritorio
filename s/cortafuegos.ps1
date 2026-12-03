# Red de seguridad (no forma parte de la medida): bloquea la salida a la red de la app, su conector y WebView2 en el
# ejecutor, para que ningun arranque llegue a produccion aunque WebView2 ignore las reglas DNS de pantalla.mjs
# (03-12: en el ejecutor WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS no se aplico y la app pidio /bootstrap a produccion).
# Loopback no lo filtra el cortafuegos de Windows: CDP sigue funcionando.
param([string]$Sal)
$ErrorActionPreference = 'Continue'
Set-NetFirewallProfile -Profile Domain, Private, Public -Enabled True -DefaultOutboundAction Allow
$prog = @()
$prog += @(Get-ChildItem 'C:\Program Files (x86)\Microsoft\EdgeWebView\Application' -Recurse -Filter 'msedgewebview2.exe' -ErrorAction SilentlyContinue | ForEach-Object FullName)
foreach ($u in 'runneradmin', 'ulxprueba') { foreach ($pr in 'ULOX Business', 'ULOX') { foreach ($f in 'ulox-desktop.exe', 'sidecar\uloxsc.exe') { $prog += "C:\Users\$u\AppData\Local\$pr\$f" } } }
$i = 0
foreach ($p in $prog) { $i++; New-NetFirewallRule -DisplayName "ulox-bloqueo-$i" -Direction Outbound -Action Block -Program $p -Profile Any | Out-Null }
$l = @(Get-NetFirewallProfile | ForEach-Object { "perfil $($_.Name) enabled=$($_.Enabled) salida=$($_.DefaultOutboundAction)" })
$l += @(Get-NetFirewallRule -DisplayName 'ulox-bloqueo-*' | ForEach-Object { "$($_.DisplayName) $($_.Action) $((($_ | Get-NetFirewallApplicationFilter).Program))" })
$l | Set-Content -Encoding utf8 $Sal
