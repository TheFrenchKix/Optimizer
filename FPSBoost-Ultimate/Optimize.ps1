<#
.SYNOPSIS
    Optimize.ps1 - Catalogue et moteur d'optimisation Windows 11 pour le jeu.

.DESCRIPTION
    Chaque optimisation :
      * est documentee (catalogue $script:FPSCatalog),
      * enregistre l'etat d'origine AVANT modification (manifeste de session),
      * est reversible via Restore.ps1 (sauf les nettoyages de fichiers, qui
        sont des suppressions definitives par nature - et sont marques comme tels).

    JAMAIS modifie : Windows Defender, Windows Update (le service est seulement
    arrete le temps de vider le cache de telechargement puis relance),
    BCDEdit, timers HPET/TSC, services critiques.
#>

# --------------------------------------------------------------------------
# P/Invoke documente (SystemParametersInfo) pour les animations
# --------------------------------------------------------------------------
if (-not ('FPSNative.Win32' -as [type])) {
    Add-Type -Namespace FPSNative -Name Win32 -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll", SetLastError = true, EntryPoint = "SystemParametersInfo")]
public static extern bool SpiGet(uint uiAction, uint uiParam, ref int pvParam, uint fWinIni);
[System.Runtime.InteropServices.DllImport("user32.dll", SetLastError = true, EntryPoint = "SystemParametersInfo")]
public static extern bool SpiSet(uint uiAction, uint uiParam, System.IntPtr pvParam, uint fWinIni);
'@
}

# --------------------------------------------------------------------------
# Constantes
# --------------------------------------------------------------------------
$script:GuidUltimate     = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
$script:GuidHighPerf     = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$script:GuidBalanced     = '381b4222-f694-41f0-9685-ff5bb260df2e'
$script:GuidSubUsb       = '2a737441-1930-4402-8d77-b2bebba308a3'
$script:GuidUsbSuspend   = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
$script:GuidSubPciExp    = '501a4d13-42af-4429-9fd1-a8218c268e20'
$script:GuidPciLinkState = 'ee12f906-d277-404b-b6da-e5fa1a576df5'

# Services qui ne seront JAMAIS touches, quelle que soit la liste ci-dessous.
$script:ProtectedServices = @(
    'WinDefend', 'WdNisSvc', 'WdNisDrv', 'WdFilter', 'Sense', 'SecurityHealthService', 'wscsvc',
    'wuauserv', 'UsoSvc', 'WaaSMedicSvc', 'BITS', 'TrustedInstaller', 'CryptSvc',
    'EventLog', 'RpcSs', 'RpcEptMapper', 'DcomLaunch', 'LSM', 'Dhcp', 'Dnscache', 'nsi',
    'mpssvc', 'BFE', 'Winmgmt', 'PlugPlay', 'Power', 'ProfSvc', 'SamSs', 'LanmanServer',
    'LanmanWorkstation', 'Audiosrv', 'AudioEndpointBuilder', 'gpsvc', 'Schedule', 'StateRepository',
    'SystemEventsBroker', 'TimeBrokerSvc', 'UserManager', 'VaultSvc', 'KeyIso', 'swprv', 'VSS'
)

# Services peu utiles pour le jeu. Ils passent de "Automatique" a "Manuel"
# (jamais "Desactive") : Windows les relance a la demande si necessaire.
$script:ServiceCandidates = @(
    @{ Name = 'DiagTrack';     Why = 'Telemetrie (experiences utilisateur connectees)'; SsdOnly = $false },
    @{ Name = 'MapsBroker';    Why = 'Cartes hors connexion';                           SsdOnly = $false },
    @{ Name = 'Fax';           Why = 'Telecopie';                                       SsdOnly = $false },
    @{ Name = 'RetailDemo';    Why = 'Mode demonstration commerce';                     SsdOnly = $false },
    @{ Name = 'WMPNetworkSvc'; Why = 'Partage reseau Windows Media Player';             SsdOnly = $false },
    @{ Name = 'SysMain';       Why = 'Superfetch : inutile sur SSD';                    SsdOnly = $true  }
)

# Processus non essentiels fermables (option, non persistant : ils reviennent au prochain demarrage).
$script:CloseableProcesses = @(
    'ms-teams', 'Teams', 'OneDrive', 'Widgets', 'WidgetService', 'PhoneExperienceHost',
    'YourPhone', 'GameBarPresenceWriter', 'SkypeApp', 'SkypeBackgroundHost', 'Cortana'
)

# --------------------------------------------------------------------------
# Catalogue des optimisations
# --------------------------------------------------------------------------
$script:FPSPresets = @('Safe', 'Standard', 'Max')

# Niveaux de preuve (voir "Sources" dans le rapport HTML) :
#   Documente  : mecanisme documente / recommande par des guides techniques, effet plausible
#   Peu prouve : aucun benchmark independant concluant trouve ; gain faible ou non demontre
#   Confort    : hygiene, espace disque, visuel - pas un gain FPS
#   Experimental : effet non demontre, a tester soi-meme (A/B), desactive par defaut
$script:FPSCatalog = @(
    # Alimentation
    @{ Id = 'PowerPlan';    Category = 'Alimentation'; Default = $true;  Evidence = 'Peu prouve'; Presets = @('Safe', 'Standard', 'Max'); Function = 'Invoke-OptPowerPlan';
       Name = 'Plan Ultimate Performance'; Description = 'Plan "FPSBoost" base sur Ultimate Performance. Gain moyen faible face a Haute performance (pas de test independant concluant) ; peut lisser les 1% lows si le CPU reste en Equilibre. Consommation au repos plus elevee.' },
    @{ Id = 'UsbSuspend';   Category = 'Alimentation'; Default = $true;  Evidence = 'Documente'; Presets = @('Safe', 'Standard', 'Max'); Function = 'Invoke-OptUsbSuspend';
       Name = 'USB Selective Suspend : Off'; Description = 'Evite les micro-coupures / reveils de la souris et du clavier. Applique au plan FPSBoost.' },
    @{ Id = 'PcieLsp';      Category = 'Alimentation'; Default = $true;  Evidence = 'Documente'; Presets = @('Standard', 'Max'); Function = 'Invoke-OptPcieLsp';
       Name = 'PCI Express Link State PM : Off'; Description = 'Empeche la mise en veille du lien PCIe (GPU / NVMe) ; recommande par les guides de latence (PC-Tuning). Applique au plan FPSBoost.' },
    @{ Id = 'PowerThrottle';Category = 'Alimentation'; Default = $true;  Evidence = 'Peu prouve'; Presets = @('Standard', 'Max'); Function = 'Invoke-OptPowerThrottle';
       Name = 'Desactiver Power Throttling'; Description = 'Desactive la limitation de puissance des processus en arriere-plan. Effet FPS non mesure ; augmente la consommation (a eviter sur portable).' },
    @{ Id = 'FastStartup';  Category = 'Alimentation'; Default = $false; Evidence = 'Documente'; Presets = @('Max'); Function = $null;
       Name = 'Demarrage rapide : Off (optionnel)'; Description = 'Force un vrai redemarrage a chaque arret (stabilite des pilotes / reglages). Le demarrage mesure peut etre un peu plus long.' },

    # Jeu
    @{ Id = 'GameMode';     Category = 'Jeu'; Default = $true;  Evidence = 'Peu prouve'; Presets = @('Safe', 'Standard', 'Max'); Function = $null;
       Name = 'Game Mode : On'; Description = 'Mode jeu de Windows. Tests communautaires : effet quasi nul sur les FPS moyens ; limite les mises a jour pilotes et taches de fond en jeu.' },
    @{ Id = 'GameDvr';      Category = 'Jeu'; Default = $true;  Evidence = 'Documente'; Presets = @('Safe', 'Standard', 'Max'); Function = $null;
       Name = 'Desactiver Game DVR'; Description = 'Supprime l''enregistrement en arriere-plan de Game DVR (cout CPU/GPU/disque).' },
    @{ Id = 'XboxCapture';  Category = 'Jeu'; Default = $true;  Evidence = 'Documente'; Presets = @('Safe', 'Standard', 'Max'); Function = $null;
       Name = 'Desactiver captures Xbox'; Description = 'Desactive la capture en arriere-plan de la Xbox Game Bar et son ouverture par la manette. Les enregistrements manuels restent possibles apres reactivation.' },
    @{ Id = 'Mmcss';        Category = 'Jeu'; Default = $false; Evidence = 'Experimental'; Presets = @('Max'); Function = $null;
       Name = 'MMCSS SystemResponsiveness = 10'; Description = 'Valeur valide documentee par Microsoft (10 % reserve aux taches de fond). Aucun gain FPS demontre. Les cles Tasks\Games (GPU Priority, SFIO, Priority...) ne sont PAS modifiees : Microsoft les indique inutilisees.' },
    @{ Id = 'PrioritySep';  Category = 'Jeu'; Default = $false; Evidence = 'Experimental'; Presets = @('Max'); Function = $null;
       Name = 'Win32PrioritySeparation = 0x26'; Description = 'Aucun benchmark controle trouve ; sur Windows client la valeur par defaut est deja proche (quantum court, boost 3:1) donc effet probablement nul. A tester en A/B.' },
    @{ Id = 'MpoOff';       Category = 'Jeu'; Default = $false; Evidence = 'Experimental'; Presets = @(); Function = 'Invoke-OptMpoOff';
       Name = 'Desactiver MPO (si probleme)'; Description = 'A n''activer qu''en cas de scintillement / ecran noir / saccades (probleme connu de certains pilotes). Redemarrage requis.' },
    @{ Id = 'CloseProcs';   Category = 'Jeu'; Default = $false; Evidence = 'Confort'; Presets = @('Max'); Function = 'Invoke-OptCloseProcesses';
       Name = 'Fermer processus inutiles (session)'; Description = 'Ferme Teams, OneDrive, Widgets, etc. Non persistant : reviennent au prochain demarrage.' },

    # Visuel
    @{ Id = 'Animations';   Category = 'Visuel'; Default = $true;  Evidence = 'Confort'; Presets = @('Standard', 'Max'); Function = 'Invoke-OptAnimations';
       Name = 'Desactiver animations Windows'; Description = 'Animations de fenetres, barre des taches et zone client (interface plus reactive, pas de gain FPS).' },
    @{ Id = 'Transparency'; Category = 'Visuel'; Default = $true;  Evidence = 'Confort'; Presets = @('Standard', 'Max'); Function = $null;
       Name = 'Desactiver transparence'; Description = 'Supprime les effets de transparence (leger gain GPU sur iGPU).' },

    # Nettoyage
    @{ Id = 'CleanTemp';    Category = 'Nettoyage'; Default = $true;  Evidence = 'Confort'; Presets = @('Safe', 'Standard', 'Max'); Function = 'Invoke-OptCleanTemp';
       Name = 'Nettoyer TEMP'; Description = 'Fichiers temporaires utilisateur et Windows (suppression definitive, fichiers en cours d''usage ignores).' },
    @{ Id = 'CleanWU';      Category = 'Nettoyage'; Default = $true;  Evidence = 'Confort'; Presets = @('Standard', 'Max'); Function = 'Invoke-OptCleanWuCache';
       Name = 'Nettoyer cache Windows Update'; Description = 'Vide SoftwareDistribution\Download (le service est relance ensuite). Ignore si redemarrage en attente.' },
    @{ Id = 'CleanPrefetch';Category = 'Nettoyage'; Default = $false; Evidence = 'Experimental'; Presets = @('Max'); Function = 'Invoke-OptCleanPrefetch';
       Name = 'Nettoyer Prefetch'; Description = 'Benefice discute : Windows reconstruit le Prefetch (lancements un peu plus lents au debut). Utile surtout pour liberer quelques Mo.' },
    @{ Id = 'CleanShader';  Category = 'Nettoyage'; Default = $false; Evidence = 'Experimental'; Presets = @('Max'); Function = 'Invoke-OptCleanShaderCache';
       Name = 'Nettoyer cache shaders DirectX'; Description = 'Utile apres changement de pilote ; provoque une recompilation (saccades) au prochain lancement des jeux.' },
    @{ Id = 'StorageSense'; Category = 'Nettoyage'; Default = $true;  Evidence = 'Confort'; Presets = @('Standard', 'Max'); Function = $null;
       Name = 'Storage Sense'; Description = 'Nettoyage automatique des temporaires quand l''espace disque est faible.' },

    # Services
    @{ Id = 'Services';     Category = 'Services'; Default = $true;  Evidence = 'Peu prouve'; Presets = @('Standard', 'Max'); Function = 'Invoke-OptServices';
       Name = 'Services non critiques -> Manuel'; Description = 'DiagTrack, MapsBroker, Fax, RetailDemo, WMPNetworkSvc, SysMain (uniquement si AUCUN disque dur mecanique n''est present). Jamais Defender / Update / services critiques.' }
)

function Get-FPSCatalog { return $script:FPSCatalog }

function Get-FPSPresetIds {
    <# Ids des optimisations d'un preset (Safe < Standard < Max). #>
    param([ValidateSet('Safe', 'Standard', 'Max')][string]$Preset)
    return @($script:FPSCatalog | Where-Object { $_.Presets -contains $Preset } | ForEach-Object { $_.Id })
}

# Optimisations 100 % registre : table declarative (utilisee pour appliquer ET auditer).
$script:RegTweaks = @{
    PowerThrottle = @(
        @{ P = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling'; N = 'PowerThrottlingOff'; V = 1; K = 'DWord'; R = 'Power Throttling desactive' }
    )
    FastStartup = @(
        @{ P = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'; N = 'HiberbootEnabled'; V = 0; K = 'DWord'; R = 'Demarrage rapide desactive' }
    )
    GameMode = @(
        @{ P = 'HKCU:\Software\Microsoft\GameBar'; N = 'AutoGameModeEnabled'; V = 1; K = 'DWord'; R = 'Game Mode actif' },
        @{ P = 'HKCU:\Software\Microsoft\GameBar'; N = 'AllowAutoGameMode'; V = 1; K = 'DWord'; R = 'Game Mode autorise' }
    )
    GameDvr = @(
        @{ P = 'HKCU:\System\GameConfigStore'; N = 'GameDVR_Enabled'; V = 0; K = 'DWord'; R = 'Game DVR desactive' },
        @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'; N = 'AppCaptureEnabled'; V = 0; K = 'DWord'; R = 'Capture d''application desactivee' }
    )
    XboxCapture = @(
        @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'; N = 'HistoricalCaptureEnabled'; V = 0; K = 'DWord'; R = 'Enregistrement en arriere-plan desactive' },
        @{ P = 'HKCU:\Software\Microsoft\GameBar'; N = 'UseNexusForGameBarEnabled'; V = 0; K = 'DWord'; R = 'Ouverture Game Bar par manette desactivee' },
        @{ P = 'HKCU:\Software\Microsoft\GameBar'; N = 'ShowStartupPanel'; V = 0; K = 'DWord'; R = 'Panneau de demarrage Game Bar desactive' }
    )
    Mmcss = @(
        @{ P = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; N = 'SystemResponsiveness'; V = 10; K = 'DWord'; R = 'MMCSS : 10 % reserve aux taches de fond (valeur documentee)' }
    )
    PrioritySep = @(
        @{ P = 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl'; N = 'Win32PrioritySeparation'; V = 38; K = 'DWord'; R = 'Priorite premier plan (0x26)' }
    )
    MpoOff = @(
        @{ P = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; N = 'OverlayTestMode'; V = 5; K = 'DWord'; R = 'MPO desactive (optionnel)' }
    )
    Animations = @(
        @{ P = 'HKCU:\Control Panel\Desktop\WindowMetrics'; N = 'MinAnimate'; V = '0'; K = 'String'; R = 'Animation reduction/agrandissement desactivee' },
        @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; N = 'TaskbarAnimations'; V = 0; K = 'DWord'; R = 'Animations de la barre des taches desactivees' }
    )
    Transparency = @(
        @{ P = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize'; N = 'EnableTransparency'; V = 0; K = 'DWord'; R = 'Transparence desactivee' }
    )
    StorageSense = @(
        @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'; N = '01'; V = 1; K = 'DWord'; R = 'Storage Sense actif' },
        @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'; N = '04'; V = 1; K = 'DWord'; R = 'Suppression des fichiers temporaires inutilises' },
        @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'; N = '2048'; V = 0; K = 'DWord'; R = 'Execution quand l''espace disque est faible' }
    )
}

function Invoke-FPSRegGroup {
    param([Parameter(Mandatory)][string]$Id)
    foreach ($t in $script:RegTweaks[$Id]) {
        Set-RegTracked -Path $t.P -Name $t.N -Value $t.V -Kind $t.K -Reason $t.R
    }
}

function Get-FPSTweakStatus {
    <#
    .SYNOPSIS Audit (lecture seule) : 'Applique', 'Partiel', 'Non applique' ou 'N/A'.
    #>
    param([Parameter(Mandatory)][string]$Id)

    if ($script:RegTweaks.ContainsKey($Id)) {
        $ok = 0; $total = 0
        foreach ($t in $script:RegTweaks[$Id]) {
            $total++
            $s = Get-RegState -Path $t.P -Name $t.N
            if ($s.ValueExisted -and ("$($s.Value)" -eq "$($t.V)")) { $ok++ }
        }
        if ($Id -eq 'Animations' -and $ok -eq $total) {
            $cur = 0
            if ([FPSNative.Win32]::SpiGet(0x1042, 0, [ref]$cur, 0) -and $cur -ne 0) { $ok-- }
        }
        if ($ok -eq $total) { return 'Applique' }
        if ($ok -eq 0) { return 'Non applique' }
        return 'Partiel'
    }

    switch ($Id) {
        'PowerPlan' {
            $active = Get-FPSPowerPlans | Where-Object { $_.Active } | Select-Object -First 1
            if ($active -and $active.Name -like 'FPSBoost*') { return 'Applique' }
            return 'Non applique'
        }
        'Services' {
            foreach ($c in $script:ServiceCandidates) {
                $svc = Get-CimInstance Win32_Service -Filter ("Name='{0}'" -f $c.Name) -ErrorAction SilentlyContinue
                if ($svc -and $svc.StartMode -eq 'Auto' -and -not $c.SsdOnly) { return 'Non applique' }
            }
            return 'Applique'
        }
        default { if (Get-Command 'Get-FPSNetTweakStatus' -ErrorAction SilentlyContinue) { return (Get-FPSNetTweakStatus -Id $Id) }; return 'N/A' }
    }
}

function Get-FPSAudit {
    <# Etat actuel de chaque optimisation du catalogue (lecture seule). #>
    $rows = @()
    foreach ($o in $script:FPSCatalog) {
        $rows += [pscustomobject]@{ Id = $o.Id; Name = $o.Name; Category = $o.Category; Evidence = $o.Evidence; Status = (Get-FPSTweakStatus -Id $o.Id) }
    }
    return $rows
}

function Invoke-FPSGpuPreference {
    <#
    .SYNOPSIS Parametre "Graphiques" de Windows : force le GPU hautes performances
              pour un executable (utile avec iGPU + GPU dedie). Reversible.
    #>
    param(
        [Parameter(Mandatory)][string]$ExePath,
        [ValidateSet(1, 2)][int]$Preference = 2
    )
    Assert-Admin
    if (-not (Test-Path -LiteralPath $ExePath -PathType Leaf) -or [IO.Path]::GetExtension($ExePath) -ne '.exe') {
        throw "Executable invalide : $ExePath"
    }
    New-FPSSession
    Set-RegTracked -Path 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' -Name $ExePath -Value ("GpuPreference={0};" -f $Preference) -Kind String -Reason 'GPU hautes performances pour ce jeu (Parametres > Graphiques)'
    Save-FPSManifest
    return $script:FPS.Session
}


# --------------------------------------------------------------------------
# Point de restauration et sauvegarde des plans d'alimentation
# --------------------------------------------------------------------------

function New-FPSRestorePoint {
    <#
    .SYNOPSIS Cree un point de restauration Windows. Retourne $true si verifie.
    #>
    $description = 'FPSBoost Ultimate ' + (Get-Date -Format 'yyyy-MM-dd HH:mm')
    $srKey  = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $srName = 'SystemRestorePointCreationFrequency'
    $prev   = Get-RegState -Path $srKey -Name $srName

    try {
        # Windows limite a 1 point / 24 h : on leve temporairement la limite, puis on remet l'etat d'origine.
        New-ItemProperty -LiteralPath $srKey -Name $srName -Value 0 -PropertyType DWord -Force | Out-Null
        Write-FPSLog 'INFO' 'Creation du point de restauration...'
        Checkpoint-Computer -Description $description -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop -WarningAction SilentlyContinue

        $ok = $false
        foreach ($rp in @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue)) {
            if ($rp.Description -eq $description) { $ok = $true; break }
        }
        if ($ok) {
            Write-FPSLog 'OK' ("Point de restauration cree : {0}" -f $description)
            Add-FPSManifestEntry @{ Type = 'RestorePoint'; Description = $description }
            return $true
        }
        Write-FPSLog 'WARN' 'Point de restauration non retrouve apres creation.'
        return $false
    }
    catch {
        Write-FPSLog 'WARN' ("Point de restauration impossible : {0}" -f $_.Exception.Message)
        return $false
    }
    finally {
        try {
            if ($prev.ValueExisted) {
                New-ItemProperty -LiteralPath $srKey -Name $srName -Value ([int]$prev.Value) -PropertyType DWord -Force | Out-Null
            }
            else {
                Remove-ItemProperty -LiteralPath $srKey -Name $srName -ErrorAction SilentlyContinue
            }
        } catch { }
    }
}

function Get-FPSPowerPlans {
    <# Liste les plans : @{ Guid; Name; Active }. #>
    $r = Invoke-Native -FilePath 'powercfg.exe' -Arguments @('/list')
    $plans = @()
    foreach ($line in ($r.Output -split "`r?`n")) {
        $m = [regex]::Match($line, '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\s+\((.*?)\)(\s*\*)?')
        if ($m.Success) {
            $plans += [pscustomobject]@{ Guid = $m.Groups[1].Value.ToLower(); Name = $m.Groups[2].Value; Active = [bool]$m.Groups[3].Success }
        }
    }
    return $plans
}

function Backup-FPSPowerPlans {
    <# Exporte tous les plans (.pow) et enregistre le plan actif d'origine. #>
    $dir = Join-Path $script:FPS.SessionDir 'PowerPlans'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null

    $plans = @(Get-FPSPowerPlans)
    foreach ($p in $plans) {
        $file = Join-Path $dir ($p.Guid + '.pow')
        $r = Invoke-Native -FilePath 'powercfg.exe' -Arguments @('/export', $file, $p.Guid)
        if ($r.ExitCode -eq 0) { Write-FPSLog 'OK' ("Plan sauvegarde : {0} ({1})" -f $p.Name, $p.Guid) }
        else { Write-FPSLog 'WARN' ("Export du plan {0} impossible : {1}" -f $p.Name, $r.Output) }
    }

    $active = $plans | Where-Object { $_.Active } | Select-Object -First 1
    if ($active) {
        Add-FPSManifestEntry @{
            Type = 'ActivePlan'; Guid = $active.Guid; Name = $active.Name
            ExportFile = (Join-Path $dir ($active.Guid + '.pow'))
        }
        Write-FPSLog 'INFO' ("Plan actif d'origine : {0} ({1})" -f $active.Name, $active.Guid)
    }
}

function Initialize-FPSPlan {
    <#
    .SYNOPSIS Cree (une seule fois par session) le plan "FPSBoost Ultimate" base sur
              Ultimate Performance (ou Haute performance a defaut) et l'active.
    #>
    if ($script:FPS.OurPlanGuid) { return $script:FPS.OurPlanGuid }

    if ($script:FPS.DryRun) {
        Write-FPSLog 'SIM' 'Creerait le plan "FPSBoost Ultimate" (duplication d''Ultimate Performance) et l''activerait.'
        return $null
    }

    $source = $script:GuidUltimate
    $r = Invoke-Native -FilePath 'powercfg.exe' -Arguments @('-duplicatescheme', $source)
    $m = [regex]::Match($r.Output, '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
    if ($r.ExitCode -ne 0 -or -not $m.Success) {
        Write-FPSLog 'WARN' 'Ultimate Performance indisponible sur ce systeme : repli sur Haute performance.'
        $source = $script:GuidHighPerf
        $r = Invoke-Native -FilePath 'powercfg.exe' -Arguments @('-duplicatescheme', $source)
        $m = [regex]::Match($r.Output, '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
        if ($r.ExitCode -ne 0 -or -not $m.Success) { throw "Impossible de dupliquer un plan d'alimentation : $($r.Output)" }
    }

    $guid = $m.Value.ToLower()
    # Enregistre IMMEDIATEMENT la creation pour que la restauration puisse supprimer ce plan.
    Add-FPSManifestEntry @{ Type = 'PowerPlanCreated'; Guid = $guid; Source = $source }

    [void](Invoke-Native -FilePath 'powercfg.exe' -Arguments @('-changename', $guid, 'FPSBoost Ultimate Performance', 'Plan cree par FPSBoost Ultimate (supprime par Restore.ps1)'))
    $a = Invoke-Native -FilePath 'powercfg.exe' -Arguments @('-setactive', $guid)
    if ($a.ExitCode -ne 0) { throw "Activation du plan impossible : $($a.Output)" }

    $script:FPS.OurPlanGuid = $guid
    Write-FPSLog 'OK' ("Plan FPSBoost Ultimate cree et active : {0}" -f $guid)
    return $guid
}

function Set-FPSPlanValue {
    <# Ecrit un reglage dans le plan FPSBoost (secteur) puis le reactive. #>
    param([string]$SubGroup, [string]$Setting, [int]$Value, [string]$Label)

    $guid = Initialize-FPSPlan
    if ($script:FPS.DryRun) {
        Write-FPSLog 'SIM' ("Reglerait {0} = {1} dans le plan FPSBoost" -f $Label, $Value)
        return
    }
    $ac = Invoke-Native -FilePath 'powercfg.exe' -Arguments @('-setacvalueindex', $guid, $SubGroup, $Setting, [string]$Value)
    if ($ac.ExitCode -ne 0) { throw "powercfg AC : $($ac.Output)" }

    if (-not (Test-FPSIsLaptop)) {
        $dc = Invoke-Native -FilePath 'powercfg.exe' -Arguments @('-setdcvalueindex', $guid, $SubGroup, $Setting, [string]$Value)
        if ($dc.ExitCode -ne 0) { Write-FPSLog 'WARN' ("powercfg DC : {0}" -f $dc.Output) }
    }
    else {
        Write-FPSLog 'INFO' ("Portable detecte : {0} applique sur secteur uniquement (batterie preservee)." -f $Label)
    }
    [void](Invoke-Native -FilePath 'powercfg.exe' -Arguments @('-setactive', $guid))
    Write-FPSLog 'OK' ("Plan FPSBoost : {0} = {1}" -f $Label, $Value)
}

# --------------------------------------------------------------------------
# Optimisations : alimentation
# --------------------------------------------------------------------------

function Invoke-OptPowerPlan {
    [void](Initialize-FPSPlan)
}

function Invoke-OptUsbSuspend {
    Set-FPSPlanValue -SubGroup $script:GuidSubUsb -Setting $script:GuidUsbSuspend -Value 0 -Label 'USB selective suspend (0 = desactive)'
}

function Invoke-OptPcieLsp {
    Set-FPSPlanValue -SubGroup $script:GuidSubPciExp -Setting $script:GuidPciLinkState -Value 0 -Label 'PCI Express Link State Power Management (0 = Off)'
}

function Invoke-OptPowerThrottle {
    if (Test-FPSIsLaptop) { Write-FPSLog 'WARN' 'Portable detecte : la desactivation du Power Throttling augmente la consommation sur batterie.' }
}

# --------------------------------------------------------------------------
# Optimisations : jeu
# --------------------------------------------------------------------------











function Invoke-OptMpoOff {
    Write-FPSLog 'WARN' 'MPO desactive sur demande explicite : un redemarrage est necessaire.'
}

function Invoke-OptCloseProcesses {
    foreach ($name in $script:CloseableProcesses) {
        foreach ($p in @(Get-Process -Name $name -ErrorAction SilentlyContinue)) {
            if ($script:FPS.DryRun) {
                Write-FPSLog 'SIM' ("Fermerait le processus {0} (PID {1})" -f $p.ProcessName, $p.Id)
                continue
            }
            try {
                if ($p.MainWindowHandle -ne [IntPtr]::Zero) { [void]$p.CloseMainWindow(); [void]$p.WaitForExit(3000) }
                if (-not $p.HasExited) { $p.Kill() }
                Add-FPSManifestEntry @{ Type = 'ProcessClosed'; Name = $p.ProcessName; Pid = $p.Id; Reason = 'Non persistant' }
                Write-FPSLog 'OK' ("Processus ferme : {0} (PID {1})" -f $p.ProcessName, $p.Id)
            }
            catch { Write-FPSLog 'WARN' ("Impossible de fermer {0} : {1}" -f $name, $_.Exception.Message) }
        }
    }
}

# --------------------------------------------------------------------------
# Optimisations : visuel
# --------------------------------------------------------------------------

function Invoke-OptAnimations {
    # (cles registre : voir $script:RegTweaks['Animations'])
    # SPI_GETCLIENTAREAANIMATION (0x1042) / SPI_SETCLIENTAREAANIMATION (0x1043) : API Win32 documentee.
    $current = 0
    if (-not [FPSNative.Win32]::SpiGet(0x1042, 0, [ref]$current, 0)) {
        Write-FPSLog 'WARN' 'Lecture de l''etat des animations impossible.'
        return
    }
    if ($current -eq 0) { Write-FPSLog 'INFO' 'Animations de la zone client deja desactivees.'; return }
    if ($script:FPS.DryRun) { Write-FPSLog 'SIM' 'Desactiverait les animations de la zone client (SPI).'; return }

    Add-FPSManifestEntry @{ Type = 'SPI'; Action = 'ClientAreaAnimation'; OldValue = $current; Reason = 'Animations de la zone client' }
    # SPIF_UPDATEINIFILE | SPIF_SENDCHANGE = 0x3
    if ([FPSNative.Win32]::SpiSet(0x1043, 0, [IntPtr]::Zero, 3)) { Write-FPSLog 'OK' 'Animations de la zone client desactivees.' }
    else { Write-FPSLog 'WARN' 'SystemParametersInfo a echoue pour les animations.' }
}



# --------------------------------------------------------------------------
# Optimisations : nettoyage (suppressions definitives)
# --------------------------------------------------------------------------

function Clear-FPSFolderContents {
    <#
    .SYNOPSIS Vide le contenu d'un dossier (pas le dossier). Protections :
              chemin non racine, existant, fichiers verrouilles ignores.
    #>
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Label)

    if ([string]::IsNullOrWhiteSpace($Path) -or $Path.Length -lt 12 -or $Path -match '^[A-Za-z]:\\?$') {
        Write-FPSLog 'ERROR' ("Chemin refuse par securite : '{0}'" -f $Path); return
    }
    if (-not (Test-Path -LiteralPath $Path)) { Write-FPSLog 'INFO' ("{0} : dossier absent ({1})" -f $Label, $Path); return }

    $before = Get-FolderSizeBytes -Path $Path
    if ($script:FPS.DryRun) {
        Write-FPSLog 'SIM' ("{0} : liberait environ {1} ({2})" -f $Label, (Format-Bytes $before), $Path); return
    }

    $removed = 0
    foreach ($item in @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue)) {
        try { Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop; $removed++ } catch { }
        Invoke-FPSPump
    }
    $after = Get-FolderSizeBytes -Path $Path
    $freed = [math]::Max(0, $before - $after)
    Add-FPSManifestEntry @{ Type = 'Cleanup'; Label = $Label; Path = $Path; FreedBytes = $freed; Freed = (Format-Bytes $freed); Irreversible = $true; Reason = 'Suppression definitive' }
    Write-FPSLog 'OK' ("{0} : {1} libere(s) ({2} elements supprimes, fichiers verrouilles ignores)" -f $Label, (Format-Bytes $freed), $removed)
}

function Invoke-OptCleanTemp {
    Clear-FPSFolderContents -Path $env:TEMP -Label 'TEMP utilisateur'
    Clear-FPSFolderContents -Path (Join-Path $env:SystemRoot 'Temp') -Label 'TEMP Windows'
}

function Invoke-OptCleanPrefetch {
    Clear-FPSFolderContents -Path (Join-Path $env:SystemRoot 'Prefetch') -Label 'Prefetch'
}

function Invoke-OptCleanShaderCache {
    Clear-FPSFolderContents -Path (Join-Path $env:LOCALAPPDATA 'D3DSCache') -Label 'Cache shaders DirectX'
    Clear-FPSFolderContents -Path (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache') -Label 'Cache shaders NVIDIA DX'
    Clear-FPSFolderContents -Path (Join-Path $env:LOCALAPPDATA 'NVIDIA\GLCache') -Label 'Cache shaders NVIDIA GL'
    Clear-FPSFolderContents -Path (Join-Path $env:LOCALAPPDATA 'AMD\DxCache') -Label 'Cache shaders AMD'
}

function Invoke-OptCleanWuCache {
    $pending = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'
    ) | Where-Object { Test-Path -LiteralPath $_ }
    if ($pending) {
        Write-FPSLog 'WARN' 'Redemarrage en attente : nettoyage du cache Windows Update ignore par prudence.'
        return
    }

    $target = Join-Path $env:SystemRoot 'SoftwareDistribution\Download'
    if ($script:FPS.DryRun) { Clear-FPSFolderContents -Path $target -Label 'Cache Windows Update'; return }

    # Arrete temporairement wuauserv / bits (SANS les desactiver) puis restaure leur etat.
    $wasRunning = @{}
    foreach ($svc in @('wuauserv', 'bits')) {
        $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
        $wasRunning[$svc] = ($s -and $s.Status -eq 'Running')
    }
    try {
        foreach ($svc in @('wuauserv', 'bits')) {
            if ($wasRunning[$svc]) { Stop-Service -Name $svc -Force -ErrorAction Stop }
        }
        Clear-FPSFolderContents -Path $target -Label 'Cache Windows Update'
    }
    finally {
        foreach ($svc in @('bits', 'wuauserv')) {
            if ($wasRunning[$svc]) {
                try { Start-Service -Name $svc -ErrorAction Stop; Write-FPSLog 'INFO' ("Service {0} relance." -f $svc) }
                catch { Write-FPSLog 'ERROR' ("Service {0} non relance : {1}" -f $svc, $_.Exception.Message) }
            }
        }
    }
}



# --------------------------------------------------------------------------
# Optimisations : services
# --------------------------------------------------------------------------

function Invoke-OptServices {
    $driveType = Get-FPSSystemDriveType
    $hasHdd = [bool](@(Get-FPSDiskInfo) | Where-Object { $_.MediaType -eq 'HDD' })
    foreach ($c in $script:ServiceCandidates) {
        $name = $c.Name
        if ($script:ProtectedServices -contains $name) { Write-FPSLog 'ERROR' ("Service protege refuse : {0}" -f $name); continue }
        if ($c.SsdOnly -and ($driveType -ne 'SSD' -or $hasHdd)) {
            Write-FPSLog 'INFO' ("{0} conserve (lecteur systeme : {1} ; disque dur mecanique present : {2}) - Superfetch aide encore les HDD." -f $name, $driveType, $hasHdd)
            continue
        }

        $svc = Get-CimInstance Win32_Service -Filter ("Name='{0}'" -f $name) -ErrorAction SilentlyContinue
        if (-not $svc) { Write-FPSLog 'INFO' ("Service {0} absent." -f $name); continue }
        if ($svc.StartMode -ne 'Auto') { Write-FPSLog 'INFO' ("{0} deja en mode {1} : inchange." -f $name, $svc.StartMode); continue }

        $delayed = $false
        $dv = Get-RegState -Path ("HKLM:\SYSTEM\CurrentControlSet\Services\{0}" -f $name) -Name 'DelayedAutostart'
        if ($dv.ValueExisted -and [int]$dv.Value -eq 1) { $delayed = $true }

        if ($script:FPS.DryRun) { Write-FPSLog 'SIM' ("Passerait {0} ({1}) en Manuel" -f $name, $c.Why); continue }

        Add-FPSManifestEntry @{ Type = 'Service'; Name = $name; StartMode = 'Auto'; Delayed = $delayed; Reason = $c.Why }
        try {
            Set-Service -Name $name -StartupType Manual -ErrorAction Stop
            Write-FPSLog 'OK' ("Service {0} : Automatique -> Manuel ({1})" -f $name, $c.Why)
        }
        catch { Write-FPSLog 'ERROR' ("Service {0} : {1}" -f $name, $_.Exception.Message) }
    }
}

# --------------------------------------------------------------------------
# Moteur
# --------------------------------------------------------------------------

function Invoke-FPSOption {
    <# Applique une entree du catalogue : groupe registre (declaratif) puis fonction dediee. #>
    param([Parameter(Mandatory)]$Option)
    if ($script:RegTweaks.ContainsKey($Option.Id)) { Invoke-FPSRegGroup -Id $Option.Id }
    if ($Option.Function) { & $Option.Function }
}

function Invoke-FPSOptimization {
    <#
    .SYNOPSIS Applique les optimisations choisies avec sauvegarde complete.
    .PARAMETER OptionIds  Ids du catalogue ; par defaut : options recommandees.
    .PARAMETER DryRun     Simulation : aucune modification.
    .PARAMETER AllowNoRestorePoint  Poursuit meme si le point de restauration echoue.
    #>
    param(
        [string[]]$OptionIds,
        [switch]$DryRun,
        [switch]$AllowNoRestorePoint
    )

    if (-not $DryRun) { Assert-Admin }
    if (-not $OptionIds -or $OptionIds.Count -eq 0) {
        $OptionIds = @($script:FPSCatalog | Where-Object { $_.Default } | ForEach-Object { $_.Id })
    }

    New-FPSSession -DryRun:$DryRun

    if (-not $DryRun) {
        $rp = New-FPSRestorePoint
        if (-not $rp -and -not $AllowNoRestorePoint) {
            throw 'RESTOREPOINT_FAILED : point de restauration impossible (Protection du systeme desactivee ?). Aucune modification effectuee.'
        }
        if (-not $rp) { Write-FPSLog 'WARN' 'Poursuite SANS point de restauration (sauvegardes registre / alimentation / services actives).' }
        Backup-FPSPowerPlans
    }

    $ok = 0; $ko = 0
    $selected = @($script:FPSCatalog | Where-Object { $OptionIds -contains $_.Id })
    $i = 0
    foreach ($opt in $selected) {
        $i++
        Write-FPSLog 'INFO' ("[{0}/{1}] {2}" -f $i, $selected.Count, $opt.Name)
        $action = { Invoke-FPSOption -Option $opt }
        if (Invoke-FPSStep -Name $opt.Name -Action $action) { $ok++ } else { $ko++ }
        Invoke-FPSPump
    }

    # Marque la fin de session
    if (-not $DryRun) { Save-FPSManifest }
    Write-FPSLog 'INFO' ("Termine : {0} reussie(s), {1} en erreur. Session : {2}" -f $ok, $ko, $script:FPS.Session)

    return [pscustomobject]@{
        Session    = $script:FPS.Session
        SessionDir = $script:FPS.SessionDir
        Succeeded  = $ok
        Failed     = $ko
        DryRun     = [bool]$DryRun
        Manifest   = $script:FPS.Manifest
    }
}
