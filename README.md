# claude-usage-tray-windows

Indicador de uso de Claude para la bandeja de Windows (al lado del reloj). Muestra cuánto usaste de tu sesión de 5 horas y de tu límite semanal, y te avisa antes de que te quedes sin uso.

Es un solo script de PowerShell: no hay que instalar Python ni nada más.

![Tooltip del indicador](docs/tooltip.png)

## Qué hace

- **Ícono en la bandeja**: el número es el % usado de la sesión de 5 horas y la barrita blanca de abajo es el % semanal. Se pone rojo desde el 90%.
- **Al pasar el mouse**: muestra los dos porcentajes y cuánto falta para cada reinicio.
- **Al hacer clic**: abre un menú con el detalle y la hora exacta de cada reinicio.
- **Avisos de Windows** al pasar ciertos porcentajes (por defecto: sesión al 70% y 95%; semana al 50%, 80% y 95%), y cuando se reinicia una sesión que venías usando. Los porcentajes se cambian desde el menú.
- Se actualiza solo cada 60 segundos y arranca con Windows.
- **Se mantiene abierto**: una tarea programada lo vuelve a abrir en menos de 10 minutos si algo lo cierra, ideal si nunca apagás la compu.
- Si una consulta falla, sigue mostrando el último dato bueno y aclara de qué hora es.

## Requisitos

- Windows 10 u 11 (usa Windows PowerShell 5.1, que ya viene instalado).
- [Claude Code](https://docs.claude.com/en/docs/claude-code/overview) instalado y con la sesión iniciada con tu **cuenta de Claude** (Pro, Max, Team o Enterprise). Con una clave de API de Console no funciona.

## Instalación

Abrí PowerShell (no hace falta como administrador) y pegá:

```powershell
$f = "$env:TEMP\claude_uso_bandeja.ps1"
Invoke-WebRequest https://raw.githubusercontent.com/LucasEAlonso97/claude-usage-tray-windows/main/claude_uso_bandeja.ps1 -OutFile $f -UseBasicParsing
powershell -ExecutionPolicy Bypass -File $f -Instalar
```

El instalador copia el script a `%LOCALAPPDATA%\ClaudeUsoBandeja`, crea una tarea programada de tu usuario llamada `ClaudeUsoBandeja` (que lo abre al iniciar sesión y lo vuelve a abrir si se cierra) y lo arranca. `-ExecutionPolicy Bypass` solo afecta a ese comando, no cambia la configuración de tu sistema.

Si el ícono queda escondido detrás de la flechita `^` de la bandeja, arrastralo a la barra para tenerlo siempre a la vista.

Para actualizar a una versión nueva, corré los mismos comandos.

## Desinstalación

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\ClaudeUsoBandeja\claude_uso_bandeja.ps1" -Desinstalar
```

## Menú

| Opción | Qué hace |
|---|---|
| Actualizar ahora | Consulta el uso en el momento |
| Abrir página de uso | Abre la configuración de uso de Claude en el navegador |
| Iniciar con Windows | Activa o desactiva el arranque automático y el vigilante |
| Avisos activados | Activa o desactiva las notificaciones |
| Cambiar porcentajes de avisos | Abre `config.json` en el Bloc de notas para elegir en qué porcentajes avisar |
| Cerrar | Cierra el indicador y apaga el vigilante hasta que lo vuelvas a abrir |

## Cambiar los porcentajes de los avisos

Desde el menú, *Cambiar porcentajes de avisos* abre un archivo así:

```json
{
    "avisos_sesion": [70, 95],
    "avisos_semana": [50, 80, 95],
    "renovar_token": true
}
```

Poné los porcentajes que quieras (entre 1 y 100), guardá y listo: se aplica en la próxima actualización, sin reiniciar nada. Cada aviso sale una sola vez por sesión o por semana.

## Problemas frecuentes

**El ícono no aparece.** Fijate primero en la flechita `^` de la bandeja. Si no está, abrilo con:

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\ClaudeUsoBandeja\claude_uso_bandeja.ps1"
```

Para saber por qué se cerró, mirá el registro, que anota arranques, cierres y errores:

```powershell
Get-Content "$env:LOCALAPPDATA\ClaudeUsoBandeja\registro.log" -Tail 30
```

**Ícono gris con "Token de Claude Code vencido".** El token dura unas horas. El indicador lo renueva solo; si tenés Claude Code abierto, primero le da 3 minutos para que lo renueve él. Si el mensaje dura más que eso, o tenés la renovación automática apagada, abrí `claude` en una terminal, mandale cualquier mensaje y salí con `/exit`.

**Ícono gris con "Sesión de Claude Code vencida".** Anthropic rechazó la renovación y hay que volver a iniciar sesión: abrí `claude`, escribí `/login` y elegí *Claude account with subscription*.

**"Esperando por límite de consultas (HTTP 429)".** Anthropic limita cuántas veces se puede consultar este dato. El script espera solo (5 minutos la primera vez, hasta 1 hora si se repite) y vuelve a intentar. Mientras tanto sigue mostrando el último dato.

**"No encuentro la sesión de Claude Code".** No existe `%USERPROFILE%\.claude\.credentials.json`. Instalá Claude Code e iniciá sesión con `/login`.

**No aparecen las notificaciones.** Revisá en *Configuración → Sistema → Notificaciones* que estén activadas, que *No molestar* esté apagado y que *Windows PowerShell* tenga permiso. Las notificaciones salen a nombre de "Windows PowerShell".

## Privacidad y seguridad

- Lee el token de `%USERPROFILE%\.claude\.credentials.json` (o de `%CLAUDE_CONFIG_DIR%` si está definida). Nunca lo muestra ni lo copia a otro lado.
- **Renovación automática:** cuando el token vence, pide uno nuevo a Anthropic (`platform.claude.com`, como hace Claude Code) y escribe en ese archivo solo el token nuevo y su vencimiento; el resto queda igual. Si Claude Code está abierto, espera hasta 3 minutos después del vencimiento para darle prioridad, y antes de guardar relee el archivo para no pisar un cambio de Claude Code. Se puede apagar con `"renovar_token": false` en `config.json`.
- Solo se conecta a `api.anthropic.com` (uso) y, para renovar el token, a `platform.claude.com` (o `console.anthropic.com` como respaldo).
- Guarda el último dato de uso, el estado de los avisos y un registro de eventos en `%LOCALAPPDATA%\ClaudeUsoBandeja`. No guarda el token.
- No pide permisos de administrador: la tarea programada es de tu usuario y corre sin privilegios elevados. Si no se puede crear, usa la clave `HKCU\...\Run` como antes.

## Aviso

Usa el endpoint `https://api.anthropic.com/api/oauth/usage`, que **no está documentado oficialmente** por Anthropic. Puede cambiar o dejar de funcionar en cualquier momento. Este proyecto no está afiliado a Anthropic.

## Créditos

Basado en [claude-usage-tray-gnome](https://github.com/viindeel/claude-usage-tray-gnome), el indicador equivalente para Linux con GNOME.

## Licencia

[MIT](LICENSE)
