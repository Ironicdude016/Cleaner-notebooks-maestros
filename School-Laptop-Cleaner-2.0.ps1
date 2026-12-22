#requires -Version 5.1
<#
.SYNOPSIS
    School Laptop Cleaner 2.0
.DESCRIPTION
    Asistente interactivo para identificar y retirar datos personales de un equipo Windows.
    Incluye modo simulacion, registro y confirmaciones reforzadas.
    No desconecta cuentas de trabajo/escuela ni elimina perfiles Windows automaticamente.
.NOTES
    Compatible con Windows PowerShell 5.1 y Windows 10/11.
    Ejecutar como el usuario cuyos datos se desean limpiar. No requiere administrador
    para las funciones de navegadores y credenciales del usuario actual.
#>

Set-StrictMode -Version 2
$ErrorActionPreference = 'Continue'

# -------------------- Inicializacion y registro --------------------

$script:DryRun = $true
$script:LogFile = $null
$script:LogDirectory = $null

function Initialize-Logger {
    $desktop = [Environment]::GetFolderPath('Desktop')
    if ([string]::IsNullOrWhiteSpace($desktop) -or -not (Test-Path -LiteralPath $desktop)) {
        $desktop = Join-Path $env:USERPROFILE 'Documents'
    }
    if (-not (Test-Path -LiteralPath $desktop)) {
        $desktop = $env:TEMP
    }

    $script:LogDirectory = Join-Path $desktop 'SchoolLaptopCleaner-Logs'
    New-Item -ItemType Directory -Path $script:LogDirectory -Force | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $script:LogFile = Join-Path $script:LogDirectory "SLC-$stamp.log"
    Add-Content -LiteralPath $script:LogFile -Value "School Laptop Cleaner 2.0 - $(Get-Date -Format s)" -Encoding UTF8
}

function Write-Log {
    param(
        [Parameter(Mandatory=$true)][string]$Message,
        [ValidateSet('INFO','WARN','ERROR','OK','PLAN')][string]$Level = 'INFO'
    )
    $line = '[{0}] [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    if ($script:LogFile) {
        Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8
    }
}

function Invoke-SLCAction {
    param(
        [Parameter(Mandatory=$true)][string]$Description,
        [Parameter(Mandatory=$true)][scriptblock]$Action
    )
    if ($script:DryRun) {
        Write-Log "SIMULACION: $Description" 'PLAN'
        return
    }
    try {
        & $Action
        Write-Log $Description 'OK'
    }
    catch {
        Write-Log ("Fallo: {0}. Detalle: {1}" -f $Description, $_.Exception.Message) 'ERROR'
    }
}

function Read-YesNo {
    param([string]$Prompt)
    while ($true) {
        $answer = (Read-Host "$Prompt (S/N)").Trim()
        if ($answer -match '^(?i:s|si|sí|y|yes)$') { return $true }
        if ($answer -match '^(?i:n|no)$') { return $false }
        Write-Host 'Responde S o N.' -ForegroundColor Yellow
    }
}

function Confirm-Destructive {
    param([string]$Description, [string]$RequiredWord = 'BORRAR')
    Write-Host ''
    Write-Host $Description -ForegroundColor Yellow
    if ($script:DryRun) {
        Write-Host 'Modo SIMULACION: no se modificara ningun dato.' -ForegroundColor Cyan
        return $true
    }
    $answer = Read-Host "Para confirmar, escribe exactamente $RequiredWord"
    return ($answer -ceq $RequiredWord)
}

function Set-ExecutionMode {
    Write-Host ''
    Write-Host 'Modo actual:' -NoNewline
    if ($script:DryRun) {
        Write-Host ' SIMULACION (no borra nada)' -ForegroundColor Cyan
    } else {
        Write-Host ' LIMPIEZA REAL' -ForegroundColor Yellow
    }
    Write-Host '1. Mantener simulacion'
    Write-Host '2. Activar limpieza REAL'
    Write-Host '3. Volver a simulacion'
    $choice = Read-Host 'Elegir'
    switch ($choice) {
        '1' { $script:DryRun = $true; Write-Log 'Modo simulacion activado.' }
        '2' {
            Write-Host 'La limpieza real puede eliminar datos personales del usuario actual.' -ForegroundColor Yellow
            if (Read-YesNo '¿Entiendes el riesgo y quieres habilitar acciones reales?') {
                $script:DryRun = $false
                Write-Log 'Modo LIMPIEZA REAL activado por el operador.' 'WARN'
            }
        }
        '3' { $script:DryRun = $true; Write-Log 'Modo simulacion activado.' }
        default { Write-Host 'Opcion no valida.' }
    }
}

# -------------------- Utilidades --------------------

function Get-ProfileDisplayName {
    param([string]$Browser, [string]$ProfilePath)
    $leaf = Split-Path -Leaf $ProfilePath
    $prefs = $null
    if ($Browser -in @('Chrome','Edge')) {
        $prefs = Join-Path $ProfilePath 'Preferences'
    } elseif ($Browser -eq 'Firefox') {
        $prefs = Join-Path $ProfilePath 'prefs.js'
    }

    if ($Browser -eq 'Firefox') {
        return $leaf
    }

    try {
        $localState = if ($Browser -eq 'Chrome') {
            Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data\Local State'
        } else {
            Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data\Local State'
        }
        if (Test-Path -LiteralPath $localState) {
            $json = Get-Content -LiteralPath $localState -Raw -ErrorAction Stop | ConvertFrom-Json
            $info = $json.profile.info_cache
            if ($info) {
                $prop = $info.PSObject.Properties[$leaf]
                if ($prop -and $prop.Value.name) { return [string]$prop.Value.name }
            }
        }
    } catch {}
    return $leaf
}

function Get-BrowserProfiles {
    $result = @()

    $chromium = @(
        @{
            Browser = 'Chrome'
            Root = (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data')
        },
        @{
            Browser = 'Edge'
            Root = (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data')
        }
    )

    foreach ($entry in $chromium) {
        if (Test-Path -LiteralPath $entry.Root) {
            Get-ChildItem -LiteralPath $entry.Root -Directory -ErrorAction SilentlyContinue |
                Where-Object {
                    $_.Name -eq 'Default' -or $_.Name -match '^Profile [0-9]+$'
                } | ForEach-Object {
                    $result += [pscustomobject]@{
                        Browser = $entry.Browser
                        Name = Get-ProfileDisplayName -Browser $entry.Browser -ProfilePath $_.FullName
                        Folder = $_.Name
                        Path = $_.FullName
                        Root = $entry.Root
                    }
                }
        }
    }

    $firefoxRoot = Join-Path $env:APPDATA 'Mozilla\Firefox\Profiles'
    if (Test-Path -LiteralPath $firefoxRoot) {
        Get-ChildItem -LiteralPath $firefoxRoot -Directory -ErrorAction SilentlyContinue |
            ForEach-Object {
                $result += [pscustomobject]@{
                    Browser = 'Firefox'
                    Name = $_.Name
                    Folder = $_.Name
                    Path = $_.FullName
                    Root = $firefoxRoot
                }
            }
    }

    return $result
}

function Stop-BrowserProcess {
    param([string]$Browser)
    $processName = switch ($Browser) {
        'Chrome' { 'chrome' }
        'Edge' { 'msedge' }
        'Firefox' { 'firefox' }
    }
    if ($processName) {
        Stop-Process -Name $processName -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 900
    }
}

# -------------------- Navegadores --------------------

function Show-BrowserInventory {
    $profiles = @(Get-BrowserProfiles)
    Write-Host ''
    Write-Host 'Perfiles detectados en el usuario actual:' -ForegroundColor Cyan
    if ($profiles.Count -eq 0) {
        Write-Host 'No se encontraron perfiles locales de Chrome, Edge o Firefox.'
        return
    }
    $i = 1
    foreach ($p in $profiles) {
        Write-Host ("{0}. [{1}] {2}  (carpeta: {3})" -f $i, $p.Browser, $p.Name, $p.Folder)
        Write-Host ("   {0}" -f $p.Path) -ForegroundColor DarkGray
        $i++
    }
    Write-Log "Inventario de navegadores: $($profiles.Count) perfil(es) detectado(s)."
}

function Remove-ChromiumProfileSafely {
    param($Profile)

    $localState = Join-Path $Profile.Root 'Local State'
    $backupLocalState = $null
    $json = $null

    if (Test-Path -LiteralPath $localState) {
        $backupLocalState = "$localState.slc-backup"
        if (-not $script:DryRun) {
            Copy-Item -LiteralPath $localState -Destination $backupLocalState -Force
        }
        try {
            $json = Get-Content -LiteralPath $localState -Raw -ErrorAction Stop | ConvertFrom-Json
        } catch {
            throw "No se pudo leer Local State; se cancela para no dejar el perfil inconsistente."
        }
    }

    if ($script:DryRun) {
        Write-Log "SIMULACION: se eliminaria el perfil $($Profile.Browser) / $($Profile.Folder)." 'PLAN'
        return
    }

    if (Test-Path -LiteralPath $Profile.Path) {
        Remove-Item -LiteralPath $Profile.Path -Recurse -Force -ErrorAction Stop
    }

    # Retirar la entrada del perfil de Local State para que el navegador no conserve un perfil fantasma.
    if ($json -and $json.profile -and $json.profile.info_cache) {
        $json.profile.info_cache.PSObject.Properties.Remove($Profile.Folder)
        $remaining = @($json.profile.info_cache.PSObject.Properties | ForEach-Object { $_.Name })
        if ($json.profile.last_used -eq $Profile.Folder) {
            if ($remaining.Count -gt 0) {
                $json.profile.last_used = $remaining[0]
            } else {
                $json.profile.PSObject.Properties.Remove('last_used')
            }
        }
        $json | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $localState -Encoding UTF8
    }
    Write-Log "Perfil eliminado: $($Profile.Browser) / $($Profile.Folder). Respaldo de Local State: $backupLocalState" 'OK'
}

function Clear-BrowserProfiles {
    $profiles = @(Get-BrowserProfiles)
    if ($profiles.Count -eq 0) {
        Write-Host 'No se encontraron perfiles.'
        return
    }

    Show-BrowserInventory
    Write-Host ''
    Write-Host 'IMPORTANTE: quitar un perfil elimina sus contrasenas, cookies, sesiones, historial,' -ForegroundColor Yellow
    Write-Host 'favoritos y datos locales. No elimina la cuenta online. La sincronizacion podria restaurar datos.'
    Write-Host 'No selecciones perfiles de la escuela ni perfiles compartidos.'
    if (-not (Read-YesNo '¿Continuar y elegir perfiles?')) { return }

    $selected = @()
    for ($i = 0; $i -lt $profiles.Count; $i++) {
        $p = $profiles[$i]
        if (Read-YesNo ("¿Es un perfil PERSONAL que quieres retirar? [{0}] {1} / {2}" -f ($i+1), $p.Browser, $p.Name)) {
            $selected += $p
        }
    }
    if ($selected.Count -eq 0) {
        Write-Log 'No se seleccionaron perfiles para limpiar.'
        return
    }

    Write-Host ''
    Write-Host 'Perfiles seleccionados:' -ForegroundColor Yellow
    $selected | ForEach-Object { Write-Host (" - {0}: {1} ({2})" -f $_.Browser, $_.Name, $_.Folder) }
    if (-not (Confirm-Destructive 'Se eliminaran los perfiles seleccionados. Esta accion borra datos locales.' 'ELIMINAR')) {
        Write-Log 'Limpieza de navegadores cancelada.'
        return
    }

    foreach ($browser in @($selected.Browser | Select-Object -Unique)) {
        Stop-BrowserProcess -Browser $browser
    }

    foreach ($p in $selected) {
        if ($p.Browser -eq 'Firefox') {
            Write-Host "Firefox: perfil $($p.Name). Para evitar corromper profiles.ini, se abre about:profiles."
            Write-Host 'En Firefox, identifica el perfil personal y usa "Eliminar perfil" > "Eliminar archivos".'
            if (-not $script:DryRun -and (Read-YesNo '¿Abrir Firefox para administrar perfiles manualmente?')) {
                Start-Process 'firefox.exe' -ArgumentList 'about:profiles' -ErrorAction SilentlyContinue
            }
            Write-Log "Firefox requiere retirada manual del perfil: $($p.Name)" 'WARN'
        } else {
            Invoke-SLCAction -Description "Eliminar perfil $($p.Browser) $($p.Folder)" -Action {
                Remove-ChromiumProfileSafely -Profile $p
            }
        }
    }
}

# -------------------- Credenciales de Windows --------------------

function Get-CmdKeyTargets {
    $lines = @(& cmdkey.exe /list 2>&1)
    $targets = @()
    foreach ($line in $lines) {
        $s = [string]$line
        if ($s -match 'Target:\s*(.+)$') {
            $targets += $Matches[1].Trim()
        } elseif ($s -match 'Destino:\s*(.+)$') {
            $targets += $Matches[1].Trim()
        }
    }
    return @($targets | Where-Object { $_ } | Select-Object -Unique)
}

function Show-Credentials {
    Write-Host ''
    Write-Host 'Destinos de credenciales guardadas (usuario actual):' -ForegroundColor Cyan
    $targets = @(Get-CmdKeyTargets)
    if ($targets.Count -eq 0) {
        Write-Host 'No se detectaron destinos o cmdkey devolvio un formato no reconocido.'
        & cmdkey.exe /list
    } else {
        $i = 1
        foreach ($target in $targets) {
            Write-Host ("{0}. {1}" -f $i, $target)
            $i++
        }
    }
    Write-Host ''
    Write-Host 'El listado no muestra contrasenas. No elimines credenciales institucionales.'
    Write-Log "Consulta de credenciales: $($targets.Count) destino(s) detectado(s)."
}

function Remove-OneCredential {
    $targets = @(Get-CmdKeyTargets)
    if ($targets.Count -eq 0) {
        Show-Credentials
        Write-Host 'No se pudo construir una lista seleccionable. No se realizo ningun cambio.'
        return
    }

    Show-Credentials
    $raw = Read-Host 'Numero de la credencial personal que quieres quitar (Enter cancela)'
    if ([string]::IsNullOrWhiteSpace($raw)) { return }
    $number = 0
    if (-not [int]::TryParse($raw, [ref]$number) -or $number -lt 1 -or $number -gt $targets.Count) {
        Write-Host 'Numero invalido.'
        return
    }

    $target = $targets[$number - 1]
    # Heuristica conservadora: bloquear destinos que parecen vinculados a escuela, Microsoft u Office.
    $protectedPattern = '(?i)(school|escuela|educ|\.edu\b|domain|azuread|aad|microsoft|office|teams|sharepoint|onedrive|windowslive|msteams|adfs|login\.windows)'
    if ($target -match $protectedPattern) {
        Write-Log "Se bloqueo por precaucion el destino: $target" 'WARN'
        Write-Host 'Bloqueado por precaucion: parece vinculado a Microsoft o a una organizacion.' -ForegroundColor Red
        return
    }

    Write-Host "Destino seleccionado: $target" -ForegroundColor Yellow
    Write-Host 'Verifica que sea personal. El filtro automatico no puede determinar la propiedad con certeza.'
    if (-not (Confirm-Destructive "Se quitara una sola credencial: $target" 'QUITAR')) { return }

    Invoke-SLCAction -Description "Quitar credencial seleccionada: $target" -Action {
        & cmdkey.exe "/delete:$target" | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "cmdkey devolvio codigo $LASTEXITCODE" }
    }
}

# -------------------- Cuentas de Windows --------------------

function Show-WindowsAccounts {
    Write-Host ''
    Write-Host 'Identidad del usuario actual:' -ForegroundColor Cyan
    Write-Host ("  {0}\{1}" -f $env:USERDOMAIN, $env:USERNAME)
    Write-Host ("  SID: {0}" -f [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value)

    Write-Host ''
    Write-Host 'Cuentas locales detectadas:' -ForegroundColor Cyan
    try {
        Get-CimInstance Win32_UserAccount -Filter 'LocalAccount=True' |
            Select-Object Name, Domain, Disabled, SID |
            Format-Table -AutoSize
    } catch {
        Write-Log "No se pudo consultar cuentas locales: $($_.Exception.Message)" 'ERROR'
    }

    Write-Host 'Cuentas Microsoft, correo y trabajo/escuela: Windows no expone una clasificacion fiable'
    Write-Host 'para que un script distinga con seguridad las personales de las institucionales.'
    Write-Host 'Se abriran pantallas de Configuracion para inspeccion manual.'
    Write-Log 'Inventario de cuentas locales realizado; no se elimino ninguna cuenta.'
}

function Open-AccountSettings {
    Write-Host ''
    Write-Host 'Se abriran las pantallas de cuentas. Retira unicamente cuentas personales reconocidas.'
    Write-Host 'NO desconectes "Acceso al trabajo o la escuela" si corresponde a la institucion.'
    Write-Host 'NO elimines el usuario de Windows que estas usando.'
    if (Read-YesNo '¿Abrir Correo electronico y cuentas?') {
        Start-Process 'ms-settings:emailandaccounts'
    }
    if (Read-YesNo '¿Abrir Tu informacion para revisar si Windows inicia con una cuenta Microsoft personal?') {
        Start-Process 'ms-settings:yourinfo'
    }
    if (Read-YesNo '¿Abrir Acceso al trabajo o la escuela SOLO para inspeccionarlo?') {
        Start-Process 'ms-settings:workplace'
        Write-Host 'Inspeccion solamente: no pulses Desconectar en la cuenta institucional.' -ForegroundColor Yellow
    }
}

function Remove-ConfirmedLocalAccount {
    Write-Host ''
    Write-Host 'Esta funcion solo puede retirar cuentas LOCALES adicionales, nunca la cuenta actual.'
    Write-Host 'No elimina automaticamente la carpeta de perfil ni sus archivos.'
    Write-Host 'No uses esto para cuentas de escuela, dominio o cuentas cuyo origen no conozcas.'
    try {
        $currentSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $users = @(Get-CimInstance Win32_UserAccount -Filter 'LocalAccount=True' |
            Where-Object { $_.SID -ne $currentSid -and $_.Name -notin @('Administrator','Guest','DefaultAccount','WDAGUtilityAccount') })
    } catch {
        Write-Host 'No se pudo obtener la lista de usuarios locales.'
        return
    }

    if ($users.Count -eq 0) {
        Write-Host 'No se encontraron cuentas locales adicionales elegibles.'
        return
    }

    for ($i=0; $i -lt $users.Count; $i++) {
        Write-Host ("{0}. {1} (equipo: {2}; deshabilitada: {3}; SID: {4})" -f ($i+1), $users[$i].Name, $users[$i].Domain, $users[$i].Disabled, $users[$i].SID)
    }
    $raw = Read-Host 'Numero de la cuenta que confirmaste que es PERSONAL (Enter cancela)'
    if ([string]::IsNullOrWhiteSpace($raw)) { return }
    $n = 0
    if (-not [int]::TryParse($raw,[ref]$n) -or $n -lt 1 -or $n -gt $users.Count) {
        Write-Host 'Numero invalido.'
        return
    }
    $u = $users[$n-1]
    if ($u.Domain -ne $env:COMPUTERNAME) {
        Write-Host 'Bloqueada: la cuenta no parece ser local de este equipo.' -ForegroundColor Red
        return
    }
    Write-Host "Cuenta elegida: $($u.Name)" -ForegroundColor Yellow
    Write-Host 'La cuenta y su capacidad de iniciar sesion se eliminaran; los archivos del perfil pueden quedar en disco.'
    Write-Host 'Antes de continuar, confirma con la institucion que no sea una cuenta administrada por ella.'
    if (-not (Confirm-Destructive "Eliminar cuenta local $($u.Name)?" 'ELIMINAR USUARIO')) { return }

    if ($script:DryRun) {
        Write-Log "SIMULACION: se eliminaria la cuenta local $($u.Name)." 'PLAN'
        return
    }
    try {
        if (-not (Get-Command Remove-LocalUser -ErrorAction SilentlyContinue)) {
            throw 'Remove-LocalUser no esta disponible en este sistema.'
        }
        Remove-LocalUser -Name $u.Name -ErrorAction Stop
        Write-Log "Cuenta local eliminada: $($u.Name). El perfil y archivos no se borraron." 'OK'
    } catch {
        Write-Log "No se pudo eliminar la cuenta $($u.Name): $($_.Exception.Message)" 'ERROR'
    }
}

# -------------------- Office --------------------

function Open-OfficeSignOutGuide {
    Write-Host ''
    Write-Host 'Office / Microsoft 365:' -ForegroundColor Cyan
    Write-Host 'No se borraran tokens, carpetas Identity, OneAuth ni TokenBroker.'
    Write-Host 'Para cerrar SOLO la cuenta personal: abrir Word > Archivo > Cuenta > Cerrar sesion.'
    Write-Host 'No cierres la sesion institucional ni desvincules el dispositivo de la organizacion.'
    Write-Log 'Guia de Office mostrada; no se modificaron tokens ni sesiones.'
    if (Read-YesNo '¿Intentar abrir Word?') {
        $candidates = @(
            (Join-Path $env:ProgramFiles 'Microsoft Office\root\Office16\WINWORD.EXE'),
            (Join-Path ${env:ProgramFiles(x86)} 'Microsoft Office\root\Office16\WINWORD.EXE'),
            (Join-Path $env:ProgramFiles 'Microsoft Office\Office16\WINWORD.EXE'),
            (Join-Path ${env:ProgramFiles(x86)} 'Microsoft Office\Office16\WINWORD.EXE')
        )
        $word = $candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
        if ($word) { Start-Process -FilePath $word }
        else { Write-Host 'No se encontro Word en las rutas habituales. Abrelo desde Inicio.' }
    }
}

# -------------------- Menu --------------------

function Show-MainMenu {
    Clear-Host
    Write-Host '==================================================' -ForegroundColor Cyan
    Write-Host '           SCHOOL LAPTOP CLEANER 2.0' -ForegroundColor Cyan
    Write-Host '==================================================' -ForegroundColor Cyan
    Write-Host ("Usuario: {0}\{1}" -f $env:USERDOMAIN, $env:USERNAME)
    if ($script:DryRun) {
        Write-Host 'MODO: SIMULACION - no se borran datos' -ForegroundColor Cyan
    } else {
        Write-Host 'MODO: LIMPIEZA REAL' -ForegroundColor Yellow
    }
    Write-Host ("Log: {0}" -f $script:LogFile) -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '1. Ver perfiles de navegadores'
    Write-Host '2. Limpiar perfiles personales seleccionados'
    Write-Host '3. Ver credenciales guardadas'
    Write-Host '4. Quitar una credencial personal seleccionada'
    Write-Host '5. Identificar cuentas de Windows'
    Write-Host '6. Abrir configuracion para retirar cuentas personales'
    Write-Host '7. Eliminar una cuenta LOCAL adicional (solo si confirmaste que es personal)'
    Write-Host '8. Guia para cerrar sesion personal de Office'
    Write-Host '9. Cambiar entre simulacion y limpieza real'
    Write-Host '0. Salir'
}

Initialize-Logger
Write-Log "Inicio. Usuario $env:USERDOMAIN\$env:USERNAME. PowerShell $($PSVersionTable.PSVersion)."
Write-Host ''
Write-Host 'AVISO: el script opera sobre el usuario que lo ejecuta.' -ForegroundColor Green
Write-Host 'No desconecta cuentas de trabajo/escuela ni borra el perfil Windows actual.' -ForegroundColor Green
Write-Host 'Empieza en SIMULACION. Revisa el inventario antes de habilitar limpieza real.' -ForegroundColor Cyan
Read-Host 'Presiona Enter para abrir el menu' | Out-Null

do {
    Show-MainMenu
    $choice = Read-Host 'Selecciona una opcion'
    switch ($choice) {
        '1' { Show-BrowserInventory; Read-Host 'Enter para continuar' | Out-Null }
        '2' { Clear-BrowserProfiles; Read-Host 'Enter para continuar' | Out-Null }
        '3' { Show-Credentials; Read-Host 'Enter para continuar' | Out-Null }
        '4' { Remove-OneCredential; Read-Host 'Enter para continuar' | Out-Null }
        '5' { Show-WindowsAccounts; Read-Host 'Enter para continuar' | Out-Null }
        '6' { Open-AccountSettings; Read-Host 'Enter para continuar' | Out-Null }
        '7' { Remove-ConfirmedLocalAccount; Read-Host 'Enter para continuar' | Out-Null }
        '8' { Open-OfficeSignOutGuide; Read-Host 'Enter para continuar' | Out-Null }
        '9' { Set-ExecutionMode; Read-Host 'Enter para continuar' | Out-Null }
        '0' { Write-Log 'Fin del programa.' }
        default { Write-Host 'Opcion no valida.'; Start-Sleep -Seconds 1 }
    }
} while ($choice -ne '0')

Write-Host ''
Write-Host "Terminado. Registro: $script:LogFile" -ForegroundColor Green
