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
    '[DllImport("user32.dll")] public static extern bool DestroyIcon(System.IntPtr h);'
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

# ------------------------------------------------------------ renovación del token
# Igual que Claude Code: cuando el token vence, se pide uno nuevo con el token de
# renovación y se guardan los dos en el archivo de credenciales.

$UrlsToken = @('https://platform.claude.com/v1/oauth/token', 'https://console.anthropic.com/v1/oauth/token')
$ClientIdClaudeCode = '9d1c250a-e61b-44d9-88ed-5944d1962f5e'
$script:renovacionRechazada = ''              # token de renovación que Anthropic ya rechazó
$script:proximaRenovacion = [DateTime]::MinValue
$script:tokenRechazado = ''                   # token que la API ya rechazó (no insistimos)

function Leer-Credenciales {
    try { return Get-Content (Ruta-Credenciales) -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch { return $null }
}

# Busca Claude Code (terminal o extensión de VS Code) abierto. Ojo: la app de escritorio
# de Claude también se llama claude.exe, así que se identifica por la carpeta.
# Devuelve la ruta del proceso encontrado, o $null.
function Claude-Code-Abierto {
    try {
        $p = Get-CimInstance Win32_Process -Filter "Name='claude.exe' OR Name='node.exe'" -ErrorAction Stop |
             Where-Object {
                 $ruta = [string]$_.ExecutablePath
                 if ($_.Name -eq 'node.exe') { [string]$_.CommandLine -like '*@anthropic-ai*claude-code*' }
                 else { $ruta -like '*\.local\*' -or $ruta -like '*claude-code*' -or $ruta -like '*ClaudeCode*' }
             } | Select-Object -First 1
        if ($p) { return [string]$p.ExecutablePath }
    } catch { }
    return $null
}

# Anota en el registro un motivo, sin repetirlo mientras no cambie
$script:ultimoMotivo = ''
function Log-Una-Vez([string]$m) {
    if ($m -ne $script:ultimoMotivo) { Log $m; $script:ultimoMotivo = $m }
}

function Fijar($obj, [string]$nombre, $valor) {
    $obj | Add-Member -NotePropertyName $nombre -NotePropertyValue $valor -Force
}

# Devuelve el token nuevo, o $null si esta vez no corresponde o no se pudo.
function Renovar-Token {
    if (-not (Leer-Config).Renovar) { Log-Una-Vez 'No renuevo el token: está apagado en config.json'; return $null }
    $c = Leer-Credenciales
    $o = if ($c) { $c.claudeAiOauth } else { $null }
    if (-not $o -or -not $o.refreshToken) { return $null }
    if ($o.refreshToken -eq $script:renovacionRechazada) { throw 'LOGIN_NECESARIO' }
    if ([DateTime]::Now -lt $script:proximaRenovacion) { return $null }
    $abierto = Claude-Code-Abierto
    if ($abierto) {
        # Le damos prioridad a Claude Code para no pisarnos. Pero si está abierto sin uso
        # no renueva nada: pasados 3 minutos del vencimiento, lo renovamos nosotros.
        $vencidoHace = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - [long]$o.expiresAt
        if ($vencidoHace -lt 180000) {
            Log-Una-Vez "Espero a que renueve Claude Code, que está abierto ($abierto)"
            return $null
        }
        Log-Una-Vez 'Claude Code está abierto pero no renovó el token: lo renuevo yo'
    }

    $cuerpo = @{ grant_type = 'refresh_token'; refresh_token = [string]$o.refreshToken; client_id = $ClientIdClaudeCode } | ConvertTo-Json
    $r = $null; $rechazado = $false
    foreach ($url in $UrlsToken) {
        try {
            $r = Invoke-RestMethod -Uri $url -Method Post -ContentType 'application/json' -Body $cuerpo `
                 -UserAgent 'claude-code/2.1.0' -TimeoutSec 15 -ErrorAction Stop
            if ($r.access_token) { break }
        } catch {
            $codigo = 0
            if ($_.Exception.Response) { $codigo = [int]$_.Exception.Response.StatusCode }
            Log "Renovación del token falló en $url (HTTP $codigo)"
            if ($codigo -eq 400 -or $codigo -eq 401) { $rechazado = $true }
            $r = $null
        }
    }
    if (-not $r -or -not $r.access_token) {
        if ($rechazado) {
            $script:renovacionRechazada = [string]$o.refreshToken
            throw 'LOGIN_NECESARIO'
        }
        $script:proximaRenovacion = [DateTime]::Now.AddMinutes(10)   # sin conexión: reintento luego
        return $null
    }

    # Releer justo antes de guardar: si Claude Code lo cambió mientras tanto, no lo pisamos
    $c2 = Leer-Credenciales
    if (-not $c2 -or -not $c2.claudeAiOauth) { return $r.access_token }
    if ([string]$c2.claudeAiOauth.refreshToken -ne [string]$o.refreshToken) { return [string]$c2.claudeAiOauth.accessToken }

    Fijar $c2.claudeAiOauth 'accessToken' ([string]$r.access_token)
    if ($r.refresh_token) { Fijar $c2.claudeAiOauth 'refreshToken' ([string]$r.refresh_token) }
    if ($r.expires_in) {
        Fijar $c2.claudeAiOauth 'expiresAt' ([long]([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() + [double]$r.expires_in * 1000))
    }
    try {
        $ruta = Ruta-Credenciales
        $temporal = "$ruta.tmp"
        # UTF-8 sin BOM, que es lo que espera Claude Code
        [IO.File]::WriteAllText($temporal, ($c2 | ConvertTo-Json -Depth 30 -Compress), [Text.UTF8Encoding]::new($false))
        Move-Item $temporal $ruta -Force
        $vence = if ($r.expires_in) { (Get-Date).AddSeconds([double]$r.expires_in).ToString('HH:mm') } else { '?' }
        Log "Token renovado automáticamente (vence a las $vence)"
        $script:ultimoMotivo = ''
    } catch {
        Log "No se pudo guardar el token renovado: $($_.Exception.Message)"
    }
    return [string]$r.access_token
}

# ------------------------------------------------------------ consulta de uso

function Pedir-Uso([string]$token) {
    $h = @{
        'Authorization'  = "Bearer $token"
        'anthropic-beta' = 'oauth-2025-04-20'
        'Accept'         = 'application/json'
    }
    try {
        return Invoke-RestMethod -Uri 'https://api.anthropic.com/api/oauth/usage' -Headers $h `
               -UserAgent 'claude-code/2.1.0' -TimeoutSec 10 -ErrorAction Stop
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
}

function Consultar {
    if ([DateTime]::Now -lt $script:esperaHasta) { throw 'Esperando por limite de consultas (HTTP 429)' }
    $c = Leer-Credenciales
    $o = if ($c) { $c.claudeAiOauth } else { $null }
    $token = if ($o) { [string]$o.accessToken } else { '' }
    if (-not $token) { throw 'SIN_CREDENCIALES' }

    # Si vence en menos de 5 minutos (o ya venció), lo renovamos antes de consultar
    $ahoraMs = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $vencido = $false
    if ($o.expiresAt -and $ahoraMs -gt ([long]$o.expiresAt - 300000)) {
        $nuevo = Renovar-Token
        if ($nuevo) { $token = $nuevo }
        else { $vencido = $ahoraMs -gt [long]$o.expiresAt }
    }

    # Consultar con un token vencido o ya rechazado no sirve y hace que Anthropic
    # nos frene (HTTP 429): esperamos a que cambie (renovado por nosotros o por Claude Code)
    if ($vencido -or $token -eq $script:tokenRechazado) { throw 'TOKEN_VENCIDO' }

    try {
        $d = Pedir-Uso $token
    } catch {
        if ($_.Exception.Message -ne 'TOKEN_VENCIDO') { throw }
        # Anthropic lo rechazó aunque no figuraba vencido: probamos renovarlo una vez
        $nuevo = Renovar-Token
        if (-not $nuevo -or $nuevo -eq $token) { $script:tokenRechazado = $token; throw 'TOKEN_VENCIDO' }
        $d = Pedir-Uso $nuevo
    }
    $script:cant429 = 0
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
    $S = 32
    $bmp = [Drawing.Bitmap]::new($S, $S)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::AntiAliasGridFit

    $color = if ($conError) { $Gris } elseif ($p5 -ge 0.9) { $Rojo } else { $Terracota }
    $fondo = [Drawing.SolidBrush]::new($color)
    $g.FillPath($fondo, (Rect-Redondeado 0 0 ($S - 1) ($S - 1) 6))

    $texto = if ($conError) { '?' } else { [string][Math]::Min([Math]::Round($p5 * 100), 999) }
    $tam = if ($texto.Length -le 2) { 18 } else { 13 }
    $fuente = [Drawing.Font]::new('Segoe UI', [single]$tam, [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
    $fmt = [Drawing.StringFormat]::new()
    $fmt.Alignment = [Drawing.StringAlignment]::Center
    $fmt.LineAlignment = [Drawing.StringAlignment]::Center
    $alto = if ($conError) { $S } else { $S - 6 }
    $g.DrawString($texto, $fuente, [Drawing.Brushes]::White, [Drawing.RectangleF]::new(0, 0, $S, $alto), $fmt)

    if (-not $conError) {
        $pista = [Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(110, 255, 255, 255))
        $g.FillRectangle($pista, 4, $S - 7, $S - 8, 3)
        if ($pw -gt 0) {
            $ancho = [Math]::Max([Math]::Min($pw, 1) * ($S - 8), 2)
            $g.FillRectangle([Drawing.Brushes]::White, [single]4, [single]($S - 7), [single]$ancho, [single]3)
        }
        $pista.Dispose()
    }
    $g.Dispose(); $fondo.Dispose(); $fuente.Dispose()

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

$mAvisos = [Windows.Forms.ToolStripMenuItem]::new('Avisos activados')
$mAvisos.add_Click({
    $script:estado.activos = -not $script:estado.activos
    Guardar-Estado
})
[void]$menu.Items.Add($mAvisos)

$mConfig = [Windows.Forms.ToolStripMenuItem]::new('Cambiar porcentajes de avisos...')
$mConfig.add_Click({
    [void](Leer-Config)      # crea el archivo si no existe
    Start-Process notepad.exe -ArgumentList "`"$ArchivoConfig`""
})
[void]$menu.Items.Add($mConfig)

$menu.add_Opening({
    $mInicio.Checked = Inicio-Activado
    $mAvisos.Checked = [bool]$script:estado.activos
    $cfg = Leer-Config
    $mConfig.Text = "Cambiar porcentajes de avisos (sesión $(Texto-Umbrales $cfg.Sesion), semana $(Texto-Umbrales $cfg.Semana))..."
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

$ArchivoEstado = Join-Path $Dest 'avisos.json'

# Porcentajes de aviso, editables desde el menú ("Cambiar porcentajes de avisos").
# Se releen en cada actualización, así los cambios valen sin reiniciar.
$ArchivoConfig = Join-Path $Dest 'config.json'
$ConfigInicial = [ordered]@{
    avisos_sesion = @(70, 95)
    avisos_semana = @(50, 80, 95)
    renovar_token = $true
}

function Limpiar-Umbrales($lista, $porDefecto) {
    $n = @($lista | ForEach-Object { try { [int]$_ } catch { } } | Where-Object { $_ -ge 1 -and $_ -le 100 })
    if (-not $n.Count) { $n = $porDefecto }
    return @($n | Sort-Object -Unique -Descending)            # de mayor a menor
}

function Leer-Config {
    if (-not (Test-Path $ArchivoConfig)) {
        try {
            New-Item -ItemType Directory -Force $Dest | Out-Null
            $ConfigInicial | ConvertTo-Json | Set-Content $ArchivoConfig -Encoding UTF8
        } catch { }
    }
    try { $c = Get-Content $ArchivoConfig -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch { $c = $null }
    [pscustomobject]@{
        Sesion = Limpiar-Umbrales $c.avisos_sesion $ConfigInicial.avisos_sesion
        Semana = Limpiar-Umbrales $c.avisos_semana $ConfigInicial.avisos_semana
        Renovar = if ($c -and $null -ne $c.renovar_token) { [bool]$c.renovar_token } else { $true }
    }
}

function Texto-Umbrales($lista) {
    $l = @($lista | Sort-Object | ForEach-Object { "$_%" })
    if ($l.Count -le 1) { return ($l -join '') }
    return (($l[0..($l.Count - 2)] -join ', ') + ' y ' + $l[-1])
}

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
    $cfg = Leer-Config
    foreach ($par in @(@('5', $v5, 'Sesión de 5 horas', $cfg.Sesion), @('Sem', $vw, 'Límite semanal', $cfg.Semana))) {
        $sufijo = $par[0]; $v = $par[1]; $nombre = $par[2]; $Umbrales = $par[3]
        $alto = $Umbrales[0]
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
                $tipo = if ($u -ge $alto -and $u -ge 90) { [Windows.Forms.ToolTipIcon]::Warning } else { [Windows.Forms.ToolTipIcon]::Info }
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
$script:huboConsultaOk = $false
function Actualizar {
  try {
    Revisar-Reinicio
    try {
        $u = Consultar
        if ($script:ultimoError -or -not $script:huboConsultaOk) { Log 'Consulta OK' }
        $script:ultimoError = ''
        $script:huboConsultaOk = $true
        Revisar-Umbrales $u[0] $u[1]
        Guardar-Ultimo $u[0] $u[1]
        Mostrar $u[0] $u[1] "Actualizado $(Get-Date -Format HH:mm)"
    } catch {
        $msg = $_.Exception.Message
        if ($msg -ne $script:ultimoError) { Log "Consulta fallida: $msg"; $script:ultimoError = $msg }
        switch ($msg) {
            'SIN_CREDENCIALES' { $t = 'No encuentro la sesión de Claude Code'; $d = 'Instalá Claude Code e iniciá sesión' }
            'TOKEN_VENCIDO'    { $t = 'Token de Claude Code vencido'; $d = 'Abrí claude un momento' }
            'LOGIN_NECESARIO'  { $t = 'Sesión de Claude Code vencida'; $d = 'Abrí claude y usá /login' }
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
    $cfg = Leer-Config
    Avisar 'Claude: avisos activados' "Sesión: $(Texto-Umbrales $cfg.Sesion). Semana: $(Texto-Umbrales $cfg.Semana). También cuando se reinicie la sesión."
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
