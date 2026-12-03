# Lo que ve el usuario: vigila los dialogos del actualizador de ulox-desktop por UI Automation (Windows PowerShell 5.1),
# apunta titulo, texto y botones, guarda una captura y pulsa como lo haria el usuario:
#   "ULOX: actualizacion"               -> el boton -Boton (Instalar | MasTarde)
#   "ULOX: actualizacion no instalada"  -> el unico boton (aceptar el aviso)
# Reserva si UIA no puede pulsar: ventana al frente y Enter (primer boton) o Escape (cancelar = Mas tarde).
# Termina sola a los -Segundos o cuando existe <Salida>\parar.txt. Solo ASCII en este fichero (5.1 lo lee como ANSI).
# Uso: powershell -NoProfile -File dialogos.ps1 -Salida DIR -Boton Instalar|MasTarde [-Segundos 900]
param([Parameter(Mandatory = $true)][string]$Salida, [string]$Boton = 'Instalar', [int]$Segundos = 900)
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
Add-Type -Namespace U -Name W -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetForegroundWindow(System.IntPtr h);'
New-Item -ItemType Directory -Force $Salida | Out-Null
$reg = Join-Path $Salida 'dialogos.txt'
function A([string]$t) { Add-Content -Path $reg -Value "$((Get-Date).ToUniversalTime().ToString('o')) $t" -Encoding utf8 }
$AE = [Windows.Automation.AutomationElement]
$TS = [Windows.Automation.TreeScope]
$CT = [Windows.Automation.ControlType]
function Hijos($e, $ct) { $e.FindAll($TS::Descendants, [Windows.Automation.PropertyCondition]::new($AE::ControlTypeProperty, $ct)) }
A "VIGILANDO boton=$Boton segundos=$Segundos usuario=$([Environment]::UserName) sesion=$((Get-Process -Id $PID).SessionId)"
$hechos = @{}
$n = 0
$t0 = Get-Date
while (((Get-Date) - $t0).TotalSeconds -lt $Segundos -and -not (Test-Path (Join-Path $Salida 'parar.txt'))) {
  try { $ws = $AE::RootElement.FindAll($TS::Children, [Windows.Automation.Condition]::TrueCondition) } catch { Start-Sleep -Milliseconds 500; continue }
  foreach ($w in $ws) {
    try { $nombre = $w.Current.Name; $wpid = $w.Current.ProcessId; $h = $w.Current.NativeWindowHandle; $clase = $w.Current.ClassName } catch { continue }
    if ("$nombre" -notlike 'ULOX: actualizaci*') { continue }
    $proc = (Get-Process -Id $wpid -ErrorAction SilentlyContinue).ProcessName
    $intentos = [int]$hechos["$h"]
    if ($intentos -ge 4) { continue }
    $hechos["$h"] = $intentos + 1
    $esAviso = "$nombre" -like '*no instalada*'
    $textos = @(Hijos $w $CT::Text | ForEach-Object { $_.Current.Name } | Where-Object { $_ })
    $botones = @(Hijos $w $CT::Button | ForEach-Object { $_ })
    $nombres = @($botones | ForEach-Object { $_.Current.Name })
    if ($intentos -eq 0) {
      $n++
      A "DIALOGO $n titulo=[$nombre] proceso=$proc clase=$clase aviso=$esAviso"
      A "DIALOGO $n texto=[$(($textos -join ' | ') -replace "`r?`n", ' / ')]"
      A "DIALOGO $n botones=[$($nombres -join ' | ')]"
      try {
        $r = $w.Current.BoundingRectangle
        $bmp = [Drawing.Bitmap]::new([int]$r.Width, [int]$r.Height)
        $g = [Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen([int]$r.X, [int]$r.Y, 0, 0, $bmp.Size); $g.Dispose()
        $bmp.Save((Join-Path $Salida "dialogo-$n.png"), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
        A "DIALOGO $n captura dialogo-$n.png"
      } catch { A "DIALOGO $n sin captura: $($_.Exception.Message)" }
    }
    # Que boton
    $obj = $null
    if ($esAviso) { $obj = $botones | Select-Object -First 1 }
    elseif ($Boton -eq 'Instalar') { $obj = $botones | Where-Object { $_.Current.Name -like 'Instalar*' } | Select-Object -First 1; if (-not $obj) { $obj = $botones | Select-Object -First 1 } }
    else { $obj = $botones | Where-Object { $_.Current.Name -like 'M*s tarde*' } | Select-Object -First 1; if (-not $obj -and $botones.Count -ge 2) { $obj = $botones[1] } }
    $hecho = $false
    if ($obj) {
      try { $obj.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); $hecho = $true; A "DIALOGO $n pulsado por UIA [$($obj.Current.Name)] intento=$($intentos + 1)" }
      catch { A "DIALOGO $n UIA no pudo pulsar [$($obj.Current.Name)]: $($_.Exception.Message)" }
    }
    if (-not $hecho) {
      try {
        [U.W]::SetForegroundWindow([IntPtr]$h) | Out-Null; Start-Sleep -Milliseconds 300
        $tecla = if ($esAviso -or $Boton -eq 'Instalar') { '{ENTER}' } else { '{ESC}' }
        [Windows.Forms.SendKeys]::SendWait($tecla); A "DIALOGO $n reserva: tecla $tecla intento=$($intentos + 1)"
      } catch { A "DIALOGO $n reserva fallida: $($_.Exception.Message)" }
    }
    Start-Sleep -Milliseconds 1500
  }
  Start-Sleep -Milliseconds 500
}
A "FIN dialogos=$n"
