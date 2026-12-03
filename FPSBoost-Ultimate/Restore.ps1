<#
.SYNOPSIS
    Restore.ps1 - Annule les modifications de FPSBoost Ultimate.

.DESCRIPTION
    Lit le manifeste (Backup\Session_xxx\manifest.json) ecrit AVANT chaque
    modification et remet exactement l'etat d'origine :
      * valeurs de registre (valeur d'origine, type, ou suppression si absente),
      * plan d'alimentation actif d'origine (re-import du .pow si supprime),
        suppression du plan "FPSBoost Ultimate" cree,
      * mode de demarrage des services (y compris "Automatique (differe)"),
      * reglages avances et gestion d'alimentation des cartes reseau,
      * animations de la zone client (SystemParametersInfo).

    Limites (par nature) : les nettoyages de fichiers (TEMP, Prefetch, caches)
    et les processus fermes ne sont pas "restaurables" - ils sont listes dans
    le journal. Le point de restauration Windows reste disponible pour un
    retour arriere systeme complet (rstrui.exe).

.EXAMPLE
    .\Restore.ps1 -List
    .\Restore.ps1                      # restaure la derniere session
    .\Restore.ps1 -All                 # restaure toutes les sessions (recente -> ancienne)
    .\Restore.ps1 -Session Session_20260101_120000
#>
[CmdletBinding()]
param(
    [Alias('Session')][string]$RestoreSession,
    [Alias('All')][switch]$RestoreAll,
    [Alias('List')][switch]$RestoreList,
    [Alias('Force')][switch]$RestoreForce
)

if (-not ('FPSNative.Win32' -as [type])) {
    Add-Type -Namespace FPSNative -Name Win32 -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll", SetLastError = true, EntryPoint = "SystemParametersInfo")]
public static extern bool SpiGet(uint uiAction, uint uiParam, ref int pvParam, uint fWinIni);
[System.Runtime.InteropServices.DllImport("user32.dll", SetLastError = true, EntryPoint = "SystemParametersInfo")]
public static extern bool SpiSet(uint uiAction, uint uiParam, System.IntPtr pvParam, uint fWinIni);
'@
}

function Test-FPSPlanExists {
    param([string]$Guid)
    $r = Invoke-Native -FilePath 'powercfg.exe' -Arguments @('/query', $Guid)
    return ($r.ExitCode -eq 0)
}

function Restore-FPSSession {
    <#
    .SYNOPSIS Restaure une session de sauvegarde. Retourne un resume.
    #>
    param(
        [Parameter(Mandatory)][string]$SessionDir,
        [switch]$Force
    )

    Assert-Admin
    $manifest = Read-FPSManifest -SessionDir $SessionDir
    if ($null -eq $manifest) { throw "Manifeste introuvable dans $SessionDir" }
    if ($manifest.Restored -and -not $Force) {
        Write-FPSLog 'WARN' ("Session {0} deja restauree le {1} (utilisez -Force pour rejouer)." -f $manifest.Session, $manifest.Restored)
        return [pscustomobject]@{ Session = $manifest.Session; Restored = 0; Failed = 0; Skipped = $true }
    }

    Write-FPSLog 'INFO' ("=== Restauration de {0} ({1} entrees) ===" -f $manifest.Session, @($manifest.Entries).Count)
    $entries = @($manifest.Entries)
    $okCount = 0; $koCount = 0

    # Phase 1 : plan d'alimentation d'origine (avant de supprimer le plan cree)
    foreach ($e in @($entries | Where-Object { $_.Type -eq 'ActivePlan' })) {
        $step = Invoke-FPSStep -Name ("Plan actif " + $e.Name) -Action {
            $target = $e.Guid
            if (-not (Test-FPSPlanExists -Guid $target)) {
                if ($e.ExportFile -and (Test-Path -LiteralPath $e.ExportFile)) {
                    Write-FPSLog 'INFO' 'Plan d''origine absent : re-import du fichier .pow...'
                    $r = Invoke-Native -FilePath 'powercfg.exe' -Arguments @('/import', $e.ExportFile, $e.Guid)
                    $m = [regex]::Match($r.Output, '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
                    if ($r.ExitCode -eq 0 -and $m.Success) { $target = $m.Value } else { throw "Import impossible : $($r.Output)" }
                }
                else { $target = '381b4222-f694-41f0-9685-ff5bb260df2e'; Write-FPSLog 'WARN' 'Plan d''origine introuvable : bascule sur "Equilibre".' }
            }
            $a = Invoke-Native -FilePath 'powercfg.exe' -Arguments @('-setactive', $target)
            if ($a.ExitCode -ne 0) { throw $a.Output }
            Write-FPSLog 'OK' ("Plan d'alimentation restaure : {0} ({1})" -f $e.Name, $target)
        }
        if ($step) { $okCount++ } else { $koCount++ }
    }

    # Phase 2 : suppression des plans crees par FPSBoost
    foreach ($e in @($entries | Where-Object { $_.Type -eq 'PowerPlanCreated' })) {
        $step = Invoke-FPSStep -Name ("Suppression du plan " + $e.Guid) -Action {
            if (Test-FPSPlanExists -Guid $e.Guid) {
                $d = Invoke-Native -FilePath 'powercfg.exe' -Arguments @('-delete', $e.Guid)
                if ($d.ExitCode -ne 0) { throw $d.Output }
                Write-FPSLog 'OK' ("Plan FPSBoost supprime : {0}" -f $e.Guid)
            }
            else { Write-FPSLog 'INFO' ("Plan {0} deja supprime." -f $e.Guid) }
        }
        if ($step) { $okCount++ } else { $koCount++ }
    }

    # Phase 3 : registre (ordre inverse)
    $regEntries = @($entries | Where-Object { $_.Type -eq 'Registry' })
    [array]::Reverse($regEntries)
    foreach ($e in $regEntries) {
        $step = Invoke-FPSStep -Name ("Registre {0}\{1}" -f $e.Path, $e.Name) -Action { Restore-RegValueFromEntry -Entry $e }
        if ($step) { $okCount++ } else { $koCount++ }
    }

    # Phase 4 : services
    foreach ($e in @($entries | Where-Object { $_.Type -eq 'Service' })) {
        $step = Invoke-FPSStep -Name ("Service " + $e.Name) -Action {
            if ($e.StartMode -eq 'Auto') {
                Set-Service -Name $e.Name -StartupType Automatic -ErrorAction Stop
                if ($e.Delayed) {
                    $r = Invoke-Native -FilePath 'sc.exe' -Arguments @('config', $e.Name, 'start=', 'delayed-auto')
                    if ($r.ExitCode -ne 0) { throw $r.Output }
                }
            }
            elseif ($e.StartMode -eq 'Disabled') { Set-Service -Name $e.Name -StartupType Disabled -ErrorAction Stop }
            else { Set-Service -Name $e.Name -StartupType Manual -ErrorAction Stop }
            Write-FPSLog 'OK' ("Service {0} restaure : {1}{2}" -f $e.Name, $e.StartMode, $(if ($e.Delayed) { ' (differe)' } else { '' }))
        }
        if ($step) { $okCount++ } else { $koCount++ }
    }

    # Phase 5 : SystemParametersInfo
    foreach ($e in @($entries | Where-Object { $_.Type -eq 'SPI' })) {
        $step = Invoke-FPSStep -Name 'Animations (SPI)' -Action {
            if ($e.Action -eq 'ClientAreaAnimation') {
                $ptr = [IntPtr][int]$e.OldValue
                if (-not [FPSNative.Win32]::SpiSet(0x1043, 0, $ptr, 3)) { throw 'SystemParametersInfo a echoue.' }
                Write-FPSLog 'OK' 'Animations de la zone client restaurees.'
            }
        }
        if ($step) { $okCount++ } else { $koCount++ }
    }

    # Phase 6 : cartes reseau (proprietes avancees, gestion d'alimentation)
    foreach ($e in @($entries | Where-Object { $_.Type -in @('NetAdapterProperty', 'NetAdapterPower') })) {
        $step = Invoke-FPSStep -Name ("Carte reseau " + $e.AdapterName) -Action { Restore-FPSNetEntry -Entry $e }
        if ($step) { $okCount++ } else { $koCount++ }
    }

    # Phase 7 : fichiers de jeux (autoexec.cfg)
    foreach ($e in @($entries | Where-Object { $_.Type -eq 'GameFile' })) {
        $step = Invoke-FPSStep -Name ("Fichier de jeu " + $e.Path) -Action { Restore-FPSGameFileEntry -Entry $e }
        if ($step) { $okCount++ } else { $koCount++ }
    }

    # Informations : elements non restaurables par nature
    foreach ($e in @($entries | Where-Object { $_.Type -eq 'Cleanup' })) {
        Write-FPSLog 'INFO' ("Non restaurable (suppression definitive) : {0} - {1} liberes" -f $e.Label, $e.Freed)
    }
    foreach ($e in @($entries | Where-Object { $_.Type -eq 'ProcessClosed' })) {
        Write-FPSLog 'INFO' ("Processus ferme (reviendra au prochain demarrage / lancement) : {0}" -f $e.Name)
    }
    foreach ($e in @($entries | Where-Object { $_.Type -eq 'RestorePoint' })) {
        Write-FPSLog 'INFO' ("Point de restauration Windows disponible : {0} (rstrui.exe)" -f $e.Description)
    }

    # Marque la session comme restauree (si tout est OK)
    if ($koCount -eq 0) {
        try {
            $manifest.Restored = (Get-Date).ToString('o')
            $manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $SessionDir 'manifest.json') -Encoding UTF8
        } catch { Write-FPSLog 'WARN' ("Manifeste non mis a jour : {0}" -f $_.Exception.Message) }
    }

    Write-FPSLog 'INFO' ("=== Restauration terminee : {0} operations reussies, {1} en erreur ===" -f $okCount, $koCount)
    if ($koCount -eq 0) { Write-FPSLog 'OK' 'Restauration complete. Un redemarrage est recommande (MPO, Power Throttling, animations).' }
    return [pscustomobject]@{ Session = $manifest.Session; Restored = $okCount; Failed = $koCount; Skipped = $false }
}

function Invoke-FPSRestore {
    <#
    .SYNOPSIS Restaure la derniere session, une session nommee, ou toutes.
    #>
    param([string]$Name, [switch]$All, [switch]$Force)

    $sessions = @(Get-FPSSessions | Where-Object { -not $_.DryRun })
    if ($sessions.Count -eq 0) { Write-FPSLog 'WARN' 'Aucune session de sauvegarde a restaurer.'; return @() }

    $targets = @()
    if ($All) { $targets = $sessions }
    elseif ($Name) {
        $targets = @($sessions | Where-Object { $_.Name -eq $Name -or $_.Path -eq $Name })
        if ($targets.Count -eq 0) { throw "Session introuvable : $Name" }
    }
    else { $targets = @($sessions[0]) }

    $results = @()
    foreach ($t in $targets) { $results += Restore-FPSSession -SessionDir $t.Path -Force:$Force }
    return $results
}

# --------------------------------------------------------------------------
# Execution directe (pas lorsque le fichier est charge par "dot-sourcing")
# --------------------------------------------------------------------------
if ($MyInvocation.InvocationName -ne '.') {
    $here = Split-Path -Parent $MyInvocation.MyCommand.Path
    if (-not (Get-Command 'Write-FPSLog' -ErrorAction SilentlyContinue)) { . (Join-Path $here 'Utils.ps1') }
    if (-not (Get-Command 'Restore-FPSNetEntry' -ErrorAction SilentlyContinue) -and (Test-Path -LiteralPath (Join-Path $here 'Network.ps1'))) { . (Join-Path $here 'Network.ps1') }
    if (-not (Get-Command 'Restore-FPSGameFileEntry' -ErrorAction SilentlyContinue) -and (Test-Path -LiteralPath (Join-Path $here 'Games.ps1'))) { . (Join-Path $here 'Games.ps1') }
    Initialize-FPSContext -Root $here

    try {
        if ($RestoreList) {
            Get-FPSSessions | Format-Table Name, Created, Entries, DryRun, Restored -AutoSize
        }
        else {
            Assert-Admin
            $res = Invoke-FPSRestore -Name $RestoreSession -All:$RestoreAll -Force:$RestoreForce
            $res | Format-Table -AutoSize
        }
    }
    catch {
        Write-FPSLog 'ERROR' $_.Exception.Message
        exit 1
    }
}
