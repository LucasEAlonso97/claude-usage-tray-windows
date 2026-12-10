# claude-usage-tray-windows

Indicador de uso de Claude para la bandeja de Windows (al lado del reloj). Muestra cuánto usaste de tu sesión de 5 horas y de tu límite semanal, y te avisa antes de que te quedes sin uso.

Es un solo script de PowerShell: no hay que instalar Python ni nada más.

![Tooltip del indicador](docs/tooltip.png)

## Qué hace

- **Ícono en la bandeja**: el número es el % usado de la sesión de 5 horas y la barrita blanca de abajo es el % semanal. Se pone rojo desde el 90%.
- **Al pasar el mouse**: muestra los dos porcentajes y cuánto falta para cada reinicio.
- **Al hacer clic**: abre un menú con el detalle y la hora exacta de cada reinicio.
- **Avisos de Windows** al llegar al 80% y al 95% (de la sesión y de la semana), y cuando se reinicia una sesión que venías usando.
- Se actualiza solo cada 60 segundos y arranca con Windows.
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

El instalador copia el script a `%LOCALAPPDATA%\ClaudeUsoBandeja`, lo configura para que arranque con Windows y lo abre. `-ExecutionPolicy Bypass` solo afecta a ese comando, no cambia la configuración de tu sistema.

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
| Iniciar con Windows | Activa o desactiva el arranque automático |
| Avisos (80% y 95%) | Activa o desactiva las notificaciones |
| Salir | Cierra el indicador hasta el próximo inicio de Windows |

## Problemas frecuentes

**Ícono gris con "?" y "El token de Claude Code venció".** El token que guarda Claude Code dura unas horas y se renueva cuando lo usás. Abrí `claude` en una terminal, mandale cualquier mensaje y salí con `/exit`. Si te pide iniciar sesión, elegí la opción *Claude account with subscription*.

**"Esperando por límite de consultas (HTTP 429)".** Anthropic limita cuántas veces se puede consultar este dato. El script espera solo (5 minutos la primera vez, hasta 1 hora si se repite) y vuelve a intentar. Mientras tanto sigue mostrando el último dato.

**"No encuentro la sesión de Claude Code".** No existe `%USERPROFILE%\.claude\.credentials.json`. Instalá Claude Code e iniciá sesión con `/login`.

**No aparecen las notificaciones.** Revisá en *Configuración → Sistema → Notificaciones* que estén activadas, que *No molestar* esté apagado y que *Windows PowerShell* tenga permiso. Las notificaciones salen a nombre de "Windows PowerShell".

## Privacidad y seguridad

- Lee el token de `%USERPROFILE%\.claude\.credentials.json` (o de `%CLAUDE_CONFIG_DIR%` si está definida). Nunca lo muestra, lo copia ni lo modifica.
- Solo se conecta a `api.anthropic.com`.
- Guarda el último dato de uso y el estado de los avisos en `%LOCALAPPDATA%\ClaudeUsoBandeja`. No guarda el token.
- No pide permisos de administrador: el arranque automático usa la clave `HKCU\...\Run` de tu usuario.

## Aviso

Usa el endpoint `https://api.anthropic.com/api/oauth/usage`, que **no está documentado oficialmente** por Anthropic. Puede cambiar o dejar de funcionar en cualquier momento. Este proyecto no está afiliado a Anthropic.

## Créditos

Basado en [claude-usage-tray-gnome](https://github.com/viindeel/claude-usage-tray-gnome), el indicador equivalente para Linux con GNOME.

## Licencia

[MIT](LICENSE)
