<#
.SYNOPSIS
    Utils.ps1 - Fonctions communes de FPSBoost Ultimate.

.DESCRIPTION
    - Contexte global ($script:FPS)
    - Journalisation (fichier + console + interface)
    - Verification des privileges administrateur
    - Lecture / ecriture du registre AVEC suivi (chaque modification est
      enregistree dans le manifeste de session pour pouvoir etre annulee)
    - Gestion du manifeste de sauvegarde (Backup\Session_xxx\manifest.json)
    - Utilitaires divers (taille, appel de commandes natives, pause non bloquante)

    Ce fichier ne modifie rien par lui-meme : il ne contient que des fonctions.
#>

$script:FPS = @{
    Version     = '1.0.0'
    Root        = $null
    LogDir      = $null
    ReportDir   = $null
    BackupDir   = $null
    LogFile     = $null
    LogSink     = $null      # scriptblock(level, line) : relais vers l'interface
    Pump        = $null      # scriptblock : DoEvents de l'interface
    DryRun      = $false
    Session     = $null
    SessionDir  = $null
    Manifest    = $null
    Tracked     = @{}
    ExportedKeys = @{}
    OurPlanGuid = $null
    Snapshots   = @{}
    NetResults  = @{}
}

# --------------------------------------------------------------------------
# Contexte et journalisation
# --------------------------------------------------------------------------

function Initialize-FPSContext {
    <#
    .SYNOPSIS Prepare les dossiers Logs / Reports / Backup et le fichier de journal.
    #>
    param([Parameter(Mandatory)][string]$Root)

    $script:FPS.Root      = $Root
    $script:FPS.LogDir    = Join-Path $Root 'Logs'
    $script:FPS.ReportDir = Join-Path $Root 'Reports'
    $script:FPS.BackupDir = Join-Path $Root 'Backup'

    foreach ($dir in @($script:FPS.LogDir, $script:FPS.ReportDir, $script:FPS.BackupDir)) {
        if (-not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
    }

    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $script:FPS.LogFile = Join-Path $script:FPS.LogDir ("FPSBoost_{0}.log" -f $stamp)
    Write-FPSLog 'INFO' ("FPSBoost Ultimate v{0} - journal : {1}" -f $script:FPS.Version, $script:FPS.LogFile)
}

function Write-FPSLog {
    <#
    .SYNOPSIS Ecrit une ligne dans le journal, la console et l'interface.
    #>
    param(
        [Parameter(Mandatory, Position = 0)][ValidateSet('INFO', 'OK', 'WARN', 'ERROR', 'DEBUG', 'SIM')][string]$Level,
        [Parameter(Mandatory, Position = 1)][string]$Message
    )

    $line = '{0} [{1,-5}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff'), $Level, $Message

    if ($script:FPS.LogFile) {
        try { Add-Content -LiteralPath $script:FPS.LogFile -Value $line -Encoding UTF8 } catch { }
    }

    $color = switch ($Level) {
        'OK'    { 'Green' }
        'WARN'  { 'Yellow' }
        'ERROR' { 'Red' }
        'SIM'   { 'Cyan' }
        'DEBUG' { 'DarkGray' }
        default { 'Gray' }
    }
    try { Write-Host $line -ForegroundColor $color } catch { }

    if ($script:FPS.LogSink) {
        try { & $script:FPS.LogSink $Level $line } catch { }
    }
}

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($id)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Assert-Admin {
    if (-not (Test-IsAdmin)) {
        throw "Privileges administrateur requis. Relancez PowerShell en tant qu'administrateur."
    }
}

function Invoke-FPSPump {
    if ($script:FPS.Pump) { try { & $script:FPS.Pump } catch { } }
}

function Start-FPSSleep {
    <# Pause non bloquante pour l'interface (tranches de 100 ms). #>
    param([int]$Milliseconds = 1000)
    $elapsed = 0
    while ($elapsed -lt $Milliseconds) {
        Invoke-FPSPump
        Start-Sleep -Milliseconds 100
        $elapsed += 100
    }
}

function Invoke-FPSStep {
    <#
    .SYNOPSIS Execute un bloc en capturant toute erreur. Retourne $true / $false.
    #>
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][scriptblock]$Action)
    try {
        & $Action
        return $true
    }
    catch {
        Write-FPSLog 'ERROR' ("{0} : {1}" -f $Name, $_.Exception.Message)
        return $false
    }
}

function Invoke-Native {
    <#
    .SYNOPSIS Lance un executable natif et retourne @{ ExitCode; Output }.
    #>
    param([Parameter(Mandatory)][string]$FilePath, [string[]]$Arguments = @())
    $output = & $FilePath @Arguments 2>&1 | Out-String
    return @{ ExitCode = $LASTEXITCODE; Output = $output.Trim() }
}

function Format-Bytes {
    param([double]$Bytes)
    if ($Bytes -ge 1GB) { return ('{0:N2} Go' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:N1} Mo' -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ('{0:N0} Ko' -f ($Bytes / 1KB)) }
    return ('{0:N0} o' -f $Bytes)
}

# --------------------------------------------------------------------------
# Manifeste de session (sauvegarde)
# --------------------------------------------------------------------------

function New-FPSSession {
    <#
    .SYNOPSIS Cree une session de sauvegarde (dossier + manifeste vide).
    #>
    param([switch]$DryRun)

    $script:FPS.DryRun       = [bool]$DryRun
    $script:FPS.Tracked      = @{}
    $script:FPS.ExportedKeys = @{}
    $script:FPS.OurPlanGuid  = $null
    $script:FPS.Session      = 'Session_' + (Get-Date -Format 'yyyyMMdd_HHmmss')

    if ($DryRun) {
        $script:FPS.SessionDir = $null
    }
    else {
        $script:FPS.SessionDir = Join-Path $script:FPS.BackupDir $script:FPS.Session
        New-Item -ItemType Directory -Path $script:FPS.SessionDir -Force | Out-Null
    }

    $script:FPS.Manifest = @{
        Version   = $script:FPS.Version
        Session   = $script:FPS.Session
        CreatedAt = (Get-Date).ToString('o')
        Computer  = $env:COMPUTERNAME
        User      = $env:USERNAME
        DryRun    = [bool]$DryRun
        Restored  = $null
        Entries   = New-Object System.Collections.ArrayList
    }
    Save-FPSManifest
    Write-FPSLog 'INFO' ("Session {0} (simulation = {1})" -f $script:FPS.Session, [bool]$DryRun)
}

function Save-FPSManifest {
    if (-not $script:FPS.SessionDir -or -not $script:FPS.Manifest) { return }
    $path = Join-Path $script:FPS.SessionDir 'manifest.json'
    $json = $script:FPS.Manifest | ConvertTo-Json -Depth 8
    Set-Content -LiteralPath $path -Value $json -Encoding UTF8
}

function Add-FPSManifestEntry {
    <#
    .SYNOPSIS Ajoute une entree au manifeste et le sauvegarde immediatement
              (une session interrompue reste donc restaurable).
    #>
    param([Parameter(Mandatory)][hashtable]$Entry)
    if (-not $script:FPS.Manifest) { return }
    $Entry['Time'] = (Get-Date).ToString('o')
    [void]$script:FPS.Manifest.Entries.Add($Entry)
    Save-FPSManifest
}

function Read-FPSManifest {
    param([Parameter(Mandatory)][string]$SessionDir)
    $path = Join-Path $SessionDir 'manifest.json'
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Get-FPSSessions {
    <#
    .SYNOPSIS Liste les sessions de sauvegarde (la plus recente en premier).
    #>
    param([string]$BackupDir = $script:FPS.BackupDir)
    $result = @()
    if (-not $BackupDir -or -not (Test-Path -LiteralPath $BackupDir)) { return $result }

    foreach ($dir in (Get-ChildItem -LiteralPath $BackupDir -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)) {
        try {
            $m = Read-FPSManifest -SessionDir $dir.FullName
            if ($null -eq $m) { continue }
            $count = @($m.Entries).Count
            $result += [pscustomobject]@{
                Name     = $dir.Name
                Path     = $dir.FullName
                Created  = $m.CreatedAt
                Entries  = $count
                DryRun   = [bool]$m.DryRun
                Restored = $m.Restored
            }
        }
        catch { Write-FPSLog 'WARN' ("Manifeste illisible : {0}" -f $dir.FullName) }
    }
    return $result
}

# --------------------------------------------------------------------------
# Registre avec suivi
# --------------------------------------------------------------------------

function Get-RegState {
    <#
    .SYNOPSIS Lit l'etat exact d'une valeur de registre (type compris).
    #>
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Name)

    $state = @{ KeyExisted = $false; ValueExisted = $false; Kind = $null; Value = $null }
    if (Test-Path -LiteralPath $Path) {
        $state.KeyExisted = $true
        $key = Get-Item -LiteralPath $Path
        if (@($key.GetValueNames()) -contains $Name) {
            $state.ValueExisted = $true
            $kind = $key.GetValueKind($Name)
            $raw  = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            $state.Kind = $kind.ToString()
            switch ($kind.ToString()) {
                'Binary'      { $state.Value = [Convert]::ToBase64String([byte[]]$raw) }
                'MultiString' { $state.Value = @($raw) }
                default       { $state.Value = $raw }
            }
        }
    }
    return $state
}

function Backup-FPSRegKey {
    <# Exporte une cle au format .reg (une seule fois par session). #>
    param([Parameter(Mandatory)][string]$Path)

    if (-not $script:FPS.SessionDir) { return }
    if ($script:FPS.ExportedKeys.ContainsKey($Path)) { return }
    $script:FPS.ExportedKeys[$Path] = $true
    if (-not (Test-Path -LiteralPath $Path)) { return }

    $dir = Join-Path $script:FPS.SessionDir 'RegistryExports'
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

    $native = $Path -replace '^(HKLM|HKCU):', '$1'
    $safe   = ($Path -replace '[\\/:*?"<>|]', '_')
    $file   = Join-Path $dir ($safe + '.reg')
    $r = Invoke-Native -FilePath 'reg.exe' -Arguments @('export', $native, $file, '/y')
    if ($r.ExitCode -ne 0) {
        Write-FPSLog 'WARN' ("Export .reg impossible pour {0} : {1}" -f $Path, $r.Output)
    }
    else {
        Write-FPSLog 'DEBUG' ("Cle sauvegardee : {0}" -f $file)
    }
}

function Set-RegTracked {
    <#
    .SYNOPSIS Ecrit une valeur de registre apres avoir enregistre son etat
              d'origine dans le manifeste (restauration exacte possible).
    #>
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$Value,
        [ValidateSet('DWord', 'String', 'ExpandString', 'QWord', 'Binary', 'MultiString')][string]$Kind = 'DWord',
        [string]$Reason = ''
    )

    $before = Get-RegState -Path $Path -Name $Name
    if ($before.ValueExisted -and $before.Kind -eq $Kind -and ("$($before.Value)" -eq "$Value")) {
        Write-FPSLog 'INFO' ("Deja configure : {0}\{1} = {2}" -f $Path, $Name, $Value)
        return
    }

    if ($script:FPS.DryRun) {
        Write-FPSLog 'SIM' ("Ecrirait {0}\{1} = {2} ({3}) [actuel : {4}]" -f $Path, $Name, $Value, $Kind, $(if ($before.ValueExisted) { $before.Value } else { 'absent' }))
        return
    }

    Backup-FPSRegKey -Path $Path

    $id = "$Path|$Name"
    if (-not $script:FPS.Tracked.ContainsKey($id)) {
        # Plus haut ancetre inexistant : sera nettoye a la restauration si vide.
        $createdRoot = $null
        if (-not $before.KeyExisted) {
            $cursor = $Path
            while ($cursor -and -not (Test-Path -LiteralPath $cursor)) {
                $createdRoot = $cursor
                $cursor = Split-Path -Path $cursor -Parent
            }
        }
        Add-FPSManifestEntry @{
            Type         = 'Registry'
            Path         = $Path
            Name         = $Name
            KeyExisted   = $before.KeyExisted
            CreatedRoot  = $createdRoot
            ValueExisted = $before.ValueExisted
            Kind         = $before.Kind
            Value        = $before.Value
            NewKind      = $Kind
            NewValue     = $Value
            Reason       = $Reason
        }
        $script:FPS.Tracked[$id] = $true
    }

    if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Kind -Force | Out-Null
    Write-FPSLog 'OK' ("{0}\{1} = {2}  ({3})" -f $Path, $Name, $Value, $Reason)
}

function Restore-RegValueFromEntry {
    <# Restaure une entree Registry du manifeste. Utilise par Restore.ps1. #>
    param([Parameter(Mandatory)]$Entry)

    $path = $Entry.Path
    $name = $Entry.Name

    if ($Entry.ValueExisted) {
        if (-not (Test-Path -LiteralPath $path)) { New-Item -Path $path -Force | Out-Null }
        $value = $Entry.Value
        switch ($Entry.Kind) {
            'Binary'      { $value = [byte[]][Convert]::FromBase64String([string]$Entry.Value) }
            'MultiString' { $value = [string[]]@($Entry.Value) }
            'DWord'       { $value = [int]$Entry.Value }
            'QWord'       { $value = [int64]$Entry.Value }
        }
        New-ItemProperty -LiteralPath $path -Name $name -Value $value -PropertyType $Entry.Kind -Force | Out-Null
        Write-FPSLog 'OK' ("Restaure {0}\{1}" -f $path, $name)
    }
    else {
        if (Test-Path -LiteralPath $path) {
            Remove-ItemProperty -LiteralPath $path -Name $name -ErrorAction SilentlyContinue
            Write-FPSLog 'OK' ("Valeur supprimee (n'existait pas) {0}\{1}" -f $path, $name)
        }
        if ($Entry.CreatedRoot) {
            # Remonte de la feuille vers la racine creee, en supprimant les cles vides.
            $cursor = $path
            $stop   = $Entry.CreatedRoot
            while ($cursor -and (Test-Path -LiteralPath $cursor)) {
                $key = Get-Item -LiteralPath $cursor
                if ($key.ValueCount -gt 0 -or $key.SubKeyCount -gt 0) { break }
                Remove-Item -LiteralPath $cursor -Force -ErrorAction SilentlyContinue
                if ($cursor -ieq $stop) { break }
                $cursor = Split-Path -Path $cursor -Parent
            }
        }
    }
}

function Get-FolderSizeBytes {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    $sum = (Get-ChildItem -LiteralPath $Path -Force -Recurse -File -ErrorAction SilentlyContinue |
            Measure-Object -Property Length -Sum).Sum
    if ($null -eq $sum) { return 0 }
    return [int64]$sum
}
