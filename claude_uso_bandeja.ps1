<#
Indicador de uso de Claude para la bandeja de Windows (al lado del reloj).
Versión PowerShell, no necesita Python.

El número del ícono es el % de la sesión de 5 horas; la barrita de abajo, el % semanal.
Pasando el mouse se ven los dos y cuánto falta para cada reinicio. Se actualiza cada 60 s.

Usa el token que Claude Code guarda en %USERPROFILE%\.claude\.credentials.json y solo se
conecta a api.anthropic.com. Basado en github.com/viindeel/claude-usage-tray-gnome.

Instalar:     powershell -ExecutionPolicy Bypass -File .\claude_uso_bandeja.ps1 -Instalar
Desinstalar:  powershell -ExecutionPolicy Bypass -File .\claude_uso_bandeja.ps1 -Desinstalar
#>
param([switch]$Instalar, [switch]$Desinstalar, [switch]$Inicio)

$Nombre     = 'ClaudeUsoBandeja'
$Dest       = Join-Path $env:LOCALAPPDATA $Nombre
$DestScript = Join-Path $Dest 'claude_uso_bandeja.ps1'
$RunKey     = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

function Comando-Lanzar([string]$ruta) {
    "powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$ruta`" -Inicio"
}

# Marca de "lo cerré desde el menú": el vigilante queda apagado hasta que lo abras a mano
$Pausa = Join-Path $Dest 'cerrado.txt'

# Tarea programada: abre el indicador al iniciar sesión y, cada 10 minutos, lo vuelve
# a abrir si se cerró. Mientras está abierto, Windows no lanza otra copia (IgnoreNew).
function Registrar-Tarea {
    $ErrorActionPreference = 'Stop'
    $accion = New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$DestScript`" -Inicio"
    $usuario = "$env:USERDOMAIN\$env:USERNAME"
    $alIniciar = New-ScheduledTaskTrigger -AtLogOn -User $usuario
    $cada10 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) `
        -RepetitionInterval (New-TimeSpan -Minutes 10)
    $ajustes = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -StartWhenAvailable `
        -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
    $quien = New-ScheduledTaskPrincipal -UserId $usuario -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName $Nombre -Action $accion -Trigger $alIniciar, $cada10 `
        -Settings $ajustes -Principal $quien -Force -ErrorAction Stop | Out-Null
}

function Tarea-Existe { $null -ne (Get-ScheduledTask -TaskName $Nombre -ErrorAction SilentlyContinue) }

function Detener-Otros {
    Stop-ScheduledTask -TaskName $Nombre -ErrorAction SilentlyContinue
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
        Where-Object { $_.CommandLine -like '*claude_uso_bandeja.ps1*' -and $_.ProcessId -ne $PID } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

# Registro en %LOCALAPPDATA%\ClaudeUsoBandeja\registro.log (arranques, cierres y errores)
$Registro = Join-Path $Dest 'registro.log'
function Log([string]$m) {
    try {
        New-Item -ItemType Directory -Force $Dest | Out-Null
        if ((Test-Path $Registro) -and (Get-Item $Registro).Length -gt 200KB) {
            Move-Item $Registro "$Registro.old" -Force
        }
        Add-Content $Registro ('{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding UTF8
    } catch { }
}

# ------------------------------------------------------------ instalar / desinstalar

if ($Desinstalar) {
    Detener-Otros
    Unregister-ScheduledTask -TaskName $Nombre -Confirm:$false -ErrorAction SilentlyContinue
    Remove-ItemProperty $RunKey -Name $Nombre -ErrorAction SilentlyContinue
    Remove-Item $Dest -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host 'Desinstalado.'
    return
}

if ($Instalar) {
    Detener-Otros
    New-Item -ItemType Directory -Force $Dest | Out-Null
    if ((Resolve-Path $PSCommandPath).Path -ne $DestScript) {
        Copy-Item $PSCommandPath $DestScript -Force
    }
    Unblock-File $DestScript -ErrorAction SilentlyContinue
    Remove-Item $Pausa -ErrorAction SilentlyContinue
    try {
        Registrar-Tarea
        Remove-ItemProperty $RunKey -Name $Nombre -ErrorAction SilentlyContinue   # versión vieja
        Start-ScheduledTask -TaskName $Nombre
        Log 'Instalado con tarea programada (vigilante cada 10 min)'
    } catch {
        # sin tarea programada: arranque clásico al iniciar sesión
        Log "No se pudo crear la tarea programada: $($_.Exception.Message)"
        Set-ItemProperty $RunKey -Name $Nombre -Value (Comando-Lanzar $DestScript)
        Start-Process powershell.exe -WindowStyle Hidden -ArgumentList `
            "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$DestScript`""
        Write-Host 'Aviso: no se pudo crear el vigilante; queda solo el arranque al iniciar Windows.'
    }
    Write-Host ''
    Write-Host 'Listo. Busca el icono naranja al lado del reloj.'
    Write-Host 'Si no lo ves, toca la flechita ^ de la bandeja y arrastralo a la barra.'
    return
}

# ------------------------------------------------------------ una sola instancia

if ($Inicio) {
    # Lanzado por la tarea programada. Si Windows recién arrancó, esperamos un poco
    # a que estén la barra de tareas y la red.
    try {
        $encendida = (Get-Date) - (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
        if ($encendida.TotalMinutes -lt 5) { Start-Sleep -Seconds 20 }
    } catch { }
} elseif (Tarea-Existe) {
    # Abierto a mano: si lo habías cerrado desde el menú, se vuelve a prender el vigilante,
    # y lo abrimos a través de la tarea para que el vigilante lo reconozca como propio.
    if (Test-Path $Pausa) {
        Remove-Item $Pausa -ErrorAction SilentlyContinue
        Enable-ScheduledTask -TaskName $Nombre -ErrorAction SilentlyContinue | Out-Null
    }
    if ((Get-ScheduledTask -TaskName $Nombre).State -ne 'Disabled') {
        Start-ScheduledTask -TaskName $Nombre
        Write-Host 'Indicador abierto.'
        return
    }
}

$creado = $false
$mutex = New-Object System.Threading.Mutex($true, "Local\$Nombre", [ref]$creado)
if (-not $creado) {
    if (-not $Inicio) { Log "Ya había otro indicador abierto, este se cierra (PID $PID)" }
    return
}
Log "Arranque (PID $PID$(if ($Inicio) { ', al iniciar Windows' } else { '' }))"

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
# Un error inesperado en un evento queda registrado en vez de cerrar el programa
[Windows.Forms.Application]::SetUnhandledExceptionMode([Windows.Forms.UnhandledExceptionMode]::CatchException)
[Windows.Forms.Application]::add_ThreadException({
    param($s, $e)
    Log "Error inesperado (sigue andando): $($e.Exception.Message)"
})
Add-Type -Namespace ClaudeUso -Name Nativo -MemberDefinition `
    ('[DllImport("user32.dll")] public static extern bool DestroyIcon(System.IntPtr h);' +
     '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();')
[void][ClaudeUso.Nativo]::SetProcessDPIAware()
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Terracota = [Drawing.Color]::FromArgb(217, 119, 87)
$Rojo      = [Drawing.Color]::FromArgb(200, 50, 40)
$Gris      = [Drawing.Color]::FromArgb(110, 110, 110)

# ------------------------------------------------------------ API

$script:esperaHasta = [DateTime]::MinValue
$script:cant429 = 0

function Ruta-Credenciales {
    $base = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $env:USERPROFILE '.claude' }
    Join-Path $base '.credentials.json'
}

function Ventana($w) {
    $p = 0.0; $r = $null
    if ($w) {
        if ($null -ne $w.utilization) { $p = [double]$w.utilization / 100 }
        if ($w.resets_at) {
            $r = [DateTimeOffset]::Parse([string]$w.resets_at, [Globalization.CultureInfo]::InvariantCulture)
        }
    }
    [pscustomobject]@{ Pct = $p; Reinicio = $r }
}

function Consultar {
    if ([DateTime]::Now -lt $script:esperaHasta) { throw 'Esperando por limite de consultas (HTTP 429)' }
    $token = $null
    try {
        $token = (Get-Content (Ruta-Credenciales) -Raw -Encoding UTF8 -ErrorAction Stop |
                  ConvertFrom-Json).claudeAiOauth.accessToken
    } catch { }
    if (-not $token) { throw 'SIN_CREDENCIALES' }

    $h = @{
        'Authorization'  = "Bearer $token"
        'anthropic-beta' = 'oauth-2025-04-20'
        'Accept'         = 'application/json'
    }
    try {
        $d = Invoke-RestMethod -Uri 'https://api.anthropic.com/api/oauth/usage' -Headers $h `
             -UserAgent 'claude-code/2.1.0' -TimeoutSec 10 -ErrorAction Stop
        $script:cant429 = 0
    } catch {
        $codigo = 0
        $resp = $_.Exception.Response
        if ($resp) { $codigo = [int]$resp.StatusCode }
        if ($codigo -eq 401) { throw 'TOKEN_VENCIDO' }
        if ($codigo -eq 429) {
            $script:cant429++
            $min = [Math]::Min(5 * [Math]::Pow(2, $script:cant429 - 1), 60)
            $script:esperaHasta = [DateTime]::Now.AddMinutes($min)
            throw 'Demasiadas consultas (HTTP 429), reintento en un rato'
        }
        if ($codigo) { throw "HTTP $codigo" }
        throw 'Sin conexion'
    }
    return @((Ventana $d.five_hour), (Ventana $d.seven_day))
}

# ------------------------------------------------------------ textos

function Falta($r) {
    if (-not $r) { return '-' }
    $m = [int][Math]::Max([Math]::Floor(($r - [DateTimeOffset]::Now).TotalMinutes), 0)
    if ($m -ge 1440) { return ('{0}d {1}h' -f [Math]::Floor($m / 1440), [Math]::Floor(($m % 1440) / 60)) }
    return ('{0}h {1:00}m' -f [Math]::Floor($m / 60), ($m % 60))
}

function Hora-Local($r) {
    if (-not $r) { return '' }
    $l = $r.ToLocalTime()
    if ($l.Date -eq [DateTime]::Today) { return $l.ToString('HH:mm') }
    $dias = 'dom', 'lun', 'mar', 'mié', 'jue', 'vie', 'sáb'
    return ('{0} {1}' -f $dias[[int]$l.DayOfWeek], $l.ToString('HH:mm'))
}

# ------------------------------------------------------------ ícono

function Rect-Redondeado($x, $y, $w, $h, $r) {
    $p = [Drawing.Drawing2D.GraphicsPath]::new()
    $d = $r * 2
    $p.AddArc($x, $y, $d, $d, 180, 90)
    $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
}

function Dibujar([double]$p5, [double]$pw, [bool]$conError) {
    # Se dibuja al tamaño real de los íconos de la bandeja (16 px al 100% de escala,
    # 20 al 125%, 24 al 150%...), así Windows no lo achica y sale nítido.
    $S = [Math]::Max([Windows.Forms.SystemInformation]::SmallIconSize.Width, 16)
    $bmp = [Drawing.Bitmap]::new($S, $S)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality

    $color = if ($conError) { $Gris } elseif ($p5 -ge 0.9) { $Rojo } else { $Terracota }
    $fondo = [Drawing.SolidBrush]::new($color)
    $g.FillPath($fondo, (Rect-Redondeado 0 0 $S $S ([Math]::Max([int]($S / 5), 2))))

    # Zona del número: todo el ícono menos un margen mínimo y la barrita semanal
    $margen = if ($S -ge 20) { 2 } else { 1 }
    $barra  = if ($conError) { 0 } else { [Math]::Max([int][Math]::Round($S / 8), 2) }
    $areaW  = $S - 2 * $margen
    $areaH  = $S - 2 * $margen - $(if ($barra) { $barra + 1 } else { 0 })

    # El número se agranda hasta llenar el alto disponible; si es ancho (ej. "100")
    # se angosta un poco en vez de achicarse, hasta un límite.
    $texto = if ($conError) { '?' } else { [string][Math]::Min([Math]::Round($p5 * 100), 999) }
    $trazo = [Drawing.Drawing2D.GraphicsPath]::new()
    $trazo.AddString($texto, [Drawing.FontFamily]::new('Segoe UI'), [int][Drawing.FontStyle]::Bold,
        [single]100, [Drawing.PointF]::new(0, 0), [Drawing.StringFormat]::GenericTypographic)
    $b = $trazo.GetBounds()
    $escY = $areaH / $b.Height
    $escX = [Math]::Min($escY, $areaW / $b.Width)
    if ($escX -lt $escY * 0.6) { $escY = $escX / 0.6 }      # no angostar más del 60%
    $altoFinal = $b.Height * $escY
    $m = [Drawing.Drawing2D.Matrix]::new()
    $m.Translate($margen + ($areaW - $b.Width * $escX) / 2, $margen + ($areaH - $altoFinal) / 2)
    $m.Scale($escX, $escY)
    $m.Translate(-$b.X, -$b.Y)
    $trazo.Transform($m)
    $g.FillPath([Drawing.Brushes]::White, $trazo)
    $trazo.Dispose(); $m.Dispose()

    if ($barra) {
        $y = $S - $margen - $barra
        $pista = [Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(110, 255, 255, 255))
        $g.FillRectangle($pista, [single]$margen, [single]$y, [single]$areaW, [single]$barra)
        if ($pw -gt 0) {
            $ancho = [Math]::Max([Math]::Min($pw, 1) * $areaW, 1)
            $g.FillRectangle([Drawing.Brushes]::White, [single]$margen, [single]$y, [single]$ancho, [single]$barra)
        }
        $pista.Dispose()
    }
    $g.Dispose(); $fondo.Dispose()

    $hIcon = $bmp.GetHicon()
    $ico = [Drawing.Icon]::FromHandle($hIcon).Clone()
    [void][ClaudeUso.Nativo]::DestroyIcon($hIcon)
    $bmp.Dispose()
    return $ico
}

# ------------------------------------------------------------ bandeja

$icono = [Windows.Forms.NotifyIcon]::new()
$menu  = [Windows.Forms.ContextMenuStrip]::new()
$info  = @()
for ($i = 0; $i -lt 5; $i++) {
    $it = [Windows.Forms.ToolStripMenuItem]::new('...')
    $it.Enabled = $false
    [void]$menu.Items.Add($it)
    $info += $it
}
[void]$menu.Items.Add([Windows.Forms.ToolStripSeparator]::new())

$mActualizar = [Windows.Forms.ToolStripMenuItem]::new('Actualizar ahora')
$mActualizar.add_Click({ Actualizar })
[void]$menu.Items.Add($mActualizar)

$mPagina = [Windows.Forms.ToolStripMenuItem]::new('Abrir página de uso')
$mPagina.add_Click({ Start-Process 'https://claude.ai/settings/usage' })
[void]$menu.Items.Add($mPagina)

$mInicio = [Windows.Forms.ToolStripMenuItem]::new('Iniciar con Windows')
function Inicio-Activado {
    $tarea = Get-ScheduledTask -TaskName $Nombre -ErrorAction SilentlyContinue
    if ($tarea) { return $tarea.State -ne 'Disabled' }
    return $null -ne (Get-ItemProperty $RunKey -Name $Nombre -ErrorAction SilentlyContinue)
}
$mInicio.add_Click({
    if (Tarea-Existe) {
        if (Inicio-Activado) { Disable-ScheduledTask -TaskName $Nombre | Out-Null }
        else { Enable-ScheduledTask -TaskName $Nombre | Out-Null }
    } elseif ($null -ne (Get-ItemProperty $RunKey -Name $Nombre -ErrorAction SilentlyContinue)) {
        Remove-ItemProperty $RunKey -Name $Nombre -ErrorAction SilentlyContinue
    } else {
        Set-ItemProperty $RunKey -Name $Nombre -Value (Comando-Lanzar $PSCommandPath)
    }
})
[void]$menu.Items.Add($mInicio)

$mAvisos = [Windows.Forms.ToolStripMenuItem]::new('Avisos (80% y 95%)')
$mAvisos.add_Click({
    $script:estado.activos = -not $script:estado.activos
    Guardar-Estado
})
[void]$menu.Items.Add($mAvisos)

$menu.add_Opening({
    $mInicio.Checked = Inicio-Activado
    $mAvisos.Checked = [bool]$script:estado.activos
})

$mSalir = [Windows.Forms.ToolStripMenuItem]::new('Cerrar')
$mSalir.add_Click({
    Log 'Cerrado desde el menú'
    if (Tarea-Existe) {
        # apagamos el vigilante para que no lo vuelva a abrir; se prende al abrirlo a mano
        try {
            Set-Content $Pausa 'cerrado desde el menú' -Encoding UTF8
            Disable-ScheduledTask -TaskName $Nombre | Out-Null
        } catch { }
    }
    $script:saliendo = $true
    $icono.Visible = $false
    $icono.Dispose()
    [Windows.Forms.Application]::Exit()
})
[void]$menu.Items.Add($mSalir)

$icono.ContextMenuStrip = $menu
# Clic izquierdo: abre el mismo menú que el clic derecho (no consulta de nuevo)
$icono.add_MouseClick({
    param($s, $e)
    if ($e.Button -eq [Windows.Forms.MouseButtons]::Left) {
        $metodo = [Windows.Forms.NotifyIcon].GetMethod('ShowContextMenu',
            [Reflection.BindingFlags]'Instance, NonPublic')
        [void]$metodo.Invoke($icono, $null)
    }
})

$script:iconoActual = $null
function Poner-Icono($ico, [string]$tip) {
    $viejo = $script:iconoActual
    $icono.Icon = $ico
    $script:iconoActual = $ico
    if ($viejo) { $viejo.Dispose() }
    if ($tip.Length -gt 63) { $tip = $tip.Substring(0, 63) }   # límite de Windows
    $icono.Text = $tip
}

# Último dato bueno, guardado en disco para mostrarlo aunque falle una consulta
$Ultimo = Join-Path $Dest 'ultimo.json'

function Guardar-Ultimo($v5, $vw) {
    try {
        New-Item -ItemType Directory -Force $Dest | Out-Null
        @{
            p5 = $v5.Pct; r5 = if ($v5.Reinicio) { $v5.Reinicio.ToString('o') } else { $null }
            pw = $vw.Pct; rw = if ($vw.Reinicio) { $vw.Reinicio.ToString('o') } else { $null }
            hora = (Get-Date).ToString('HH:mm')
            cuando = (Get-Date).ToString('o')
        } | ConvertTo-Json | Set-Content $Ultimo -Encoding UTF8
    } catch { }
}

function Leer-Ultimo {
    try {
        $j = Get-Content $Ultimo -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
        # solo sirve si es reciente (menos de 30 min); si no, mejor mostrar el error
        if (-not $j.cuando) { return $null }
        $cuando = if ($j.cuando -is [DateTime]) { $j.cuando } else {
            [DateTime]::Parse([string]$j.cuando, [Globalization.CultureInfo]::InvariantCulture) }
        $edad = (Get-Date) - $cuando
        if ($edad.TotalMinutes -gt 30) { return $null }
        $a = Ventana ([pscustomobject]@{ utilization = $j.p5 * 100; resets_at = $j.r5 })
        $b = Ventana ([pscustomobject]@{ utilization = $j.pw * 100; resets_at = $j.rw })
        # si la ventana de 5 h ya se reinició, el dato viejo no sirve
        if ($a.Reinicio -and $a.Reinicio -lt [DateTimeOffset]::Now) { $a.Pct = 0.0; $a.Reinicio = $null }
        if ($b.Reinicio -and $b.Reinicio -lt [DateTimeOffset]::Now) { $b.Pct = 0.0; $b.Reinicio = $null }
        return @($a, $b, $j.hora)
    } catch { return $null }
}

function Mostrar($v5, $vw, [string]$pie) {
    $p5 = [Math]::Round($v5.Pct * 100); $pw = [Math]::Round($vw.Pct * 100)
    $info[0].Text = "Sesión (5 h): $p5%"
    $info[1].Text = "     reinicia en $(Falta $v5.Reinicio) ($(Hora-Local $v5.Reinicio))"
    $info[2].Text = "Semana: $pw%"
    $info[3].Text = "     reinicia en $(Falta $vw.Reinicio) ($(Hora-Local $vw.Reinicio))"
    $info[2].Visible = $true
    $info[4].Text = $pie
    Poner-Icono (Dibujar $v5.Pct $vw.Pct $false) ("Claude 5h: $p5% · $(Falta $v5.Reinicio)`nSemana: $pw% · $(Falta $vw.Reinicio)")
}

# ------------------------------------------------------------ avisos

$Umbrales = @(95, 80)        # de mayor a menor
$ArchivoEstado = Join-Path $Dest 'avisos.json'

function Guardar-Estado {
    try {
        New-Item -ItemType Directory -Force $Dest | Out-Null
        $script:estado | ConvertTo-Json | Set-Content $ArchivoEstado -Encoding UTF8
    } catch { }
}

$primeraVez = -not (Test-Path $ArchivoEstado)
try { $e = Get-Content $ArchivoEstado -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch { $e = $null }
$script:estado = [pscustomobject]@{
    activos         = if ($e -and $null -ne $e.activos) { [bool]$e.activos } else { $true }
    clave5          = if ($e) { [string]$e.clave5 } else { '' }
    nivel5          = if ($e) { [int]$e.nivel5 } else { 0 }
    claveSem        = if ($e) { [string]$e.claveSem } else { '' }
    nivelSem        = if ($e) { [int]$e.nivelSem } else { 0 }
    reinicioAvisado = if ($e) { [string]$e.reinicioAvisado } else { '' }
}

function Avisar([string]$titulo, [string]$texto, $tipo = [Windows.Forms.ToolTipIcon]::Info) {
    if (-not $script:estado.activos) { return }
    $icono.ShowBalloonTip(10000, $titulo, $texto, $tipo)
}

# Identifica cada ventana por su hora de reinicio (redondeada a los 10 min más cercanos)
function Clave-Ventana($r) {
    if (-not $r) { return '' }
    $u = $r.UtcDateTime.AddMinutes(5)
    $u = $u.AddMinutes(-($u.Minute % 10)).AddSeconds(-$u.Second).AddMilliseconds(-$u.Millisecond)
    return $u.ToString('yyyyMMddHHmm')
}

function Revisar-Umbrales($v5, $vw) {
    $cambio = $false
    foreach ($par in @(@('5', $v5, 'Sesión de 5 horas'), @('Sem', $vw, 'Límite semanal'))) {
        $sufijo = $par[0]; $v = $par[1]; $nombre = $par[2]
        $clave = Clave-Ventana $v.Reinicio
        if ($clave -ne $script:estado."clave$sufijo") {
            # ventana nueva: se vuelve a avisar desde cero
            $script:estado."clave$sufijo" = $clave
            $script:estado."nivel$sufijo" = 0
            $cambio = $true
        }
        $pct = [Math]::Round($v.Pct * 100)
        foreach ($u in $Umbrales) {
            if ($pct -ge $u -and $script:estado."nivel$sufijo" -lt $u) {
                $tipo = if ($u -ge 95) { [Windows.Forms.ToolTipIcon]::Warning } else { [Windows.Forms.ToolTipIcon]::Info }
                Avisar "Claude: $nombre al $pct%" "Se reinicia en $(Falta $v.Reinicio) ($(Hora-Local $v.Reinicio))." $tipo
                $script:estado."nivel$sufijo" = $u
                $cambio = $true
                break
            }
        }
    }
    if ($cambio) { Guardar-Estado }
}

# Avisa cuando pasa la hora de reinicio de una sesión que venías usando (50% o más)
function Revisar-Reinicio {
    try { $j = Get-Content $Ultimo -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch { return }
    if (-not $j.r5 -or [double]$j.p5 -lt 0.5) { return }
    $r = [DateTimeOffset]::Parse([string]$j.r5, [Globalization.CultureInfo]::InvariantCulture)
    $clave = Clave-Ventana $r
    if ($r -lt [DateTimeOffset]::Now -and $script:estado.reinicioAvisado -ne $clave) {
        Avisar 'Claude: se reinició tu sesión' 'Ya tenés de nuevo el 100% de la sesión de 5 horas.'
        $script:estado.reinicioAvisado = $clave
        Guardar-Estado
    }
}

$script:ultimoError = ''
function Actualizar {
  try {
    Revisar-Reinicio
    try {
        $u = Consultar
        if ($script:ultimoError) { Log 'Consulta OK de nuevo'; $script:ultimoError = '' }
        Revisar-Umbrales $u[0] $u[1]
        Guardar-Ultimo $u[0] $u[1]
        Mostrar $u[0] $u[1] "Actualizado $(Get-Date -Format HH:mm)"
    } catch {
        $msg = $_.Exception.Message
        if ($msg -ne $script:ultimoError) { Log "Consulta fallida: $msg"; $script:ultimoError = $msg }
        switch ($msg) {
            'SIN_CREDENCIALES' { $t = 'No encuentro la sesión de Claude Code'; $d = 'Instalá Claude Code e iniciá sesión' }
            'TOKEN_VENCIDO'    { $t = 'El token de Claude Code venció'; $d = 'Abrí Claude Code un momento para renovarlo' }
            default            { $t = 'No se pudo consultar el uso'; $d = $msg }
        }
        $previo = Leer-Ultimo
        if ($previo) {
            # seguimos mostrando el último dato bueno, avisando que no está al día
            Mostrar $previo[0] $previo[1] "Dato de las $($previo[2]) · $d"
        } else {
            $info[0].Text = $t
            $info[1].Text = $d
            $info[2].Visible = $false
            $info[3].Text = ''
            $info[4].Text = "Último intento: $(Get-Date -Format HH:mm)"
            Poner-Icono (Dibujar 0 0 $true) ("Claude: $t`n$d")
        }
    }
  } catch {
    Log "Error al actualizar (sigue andando): $($_.Exception.Message)"
  }
}

# El ícono tiene que existir antes de cualquier aviso, si no Windows los descarta
Poner-Icono (Dibujar 0 0 $true) 'Claude: consultando...'
$icono.Visible = $true
Actualizar
if ($primeraVez) {
    Guardar-Estado
    Avisar 'Claude: avisos activados' 'Te aviso al 80% y al 95% de la sesión y de la semana, y cuando se reinicie la sesión.'
}
$timer = [Windows.Forms.Timer]::new()
$timer.Interval = 60000
$script:ultimoTick = Get-Date
$timer.add_Tick({
    $ahora = Get-Date
    $minutos = ($ahora - $script:ultimoTick).TotalMinutes
    if ($minutos -gt 3) { Log ('Volvió después de {0:N0} min sin actividad (suspensión o hibernación)' -f $minutos) }
    $script:ultimoTick = $ahora
    Actualizar
})
$timer.Start()

$script:saliendo = $false
while (-not $script:saliendo) {
    try {
        [Windows.Forms.Application]::Run()
        $script:saliendo = $true
    } catch {
        Log "Error grave, reinicio el indicador: $($_.Exception.Message)"
        Start-Sleep -Seconds 5
        $icono.Visible = $true
    }
}
Log 'Salida'
$mutex.ReleaseMutex()
