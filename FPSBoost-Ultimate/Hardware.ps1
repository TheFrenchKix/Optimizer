<#
.SYNOPSIS
    Hardware.ps1 - Detection materielle et analyses en LECTURE SEULE.

.DESCRIPTION
    Aucune fonction de ce fichier ne modifie le systeme.
    Sources : CIM/WMI, registre (lecture), nvidia-smi (outil officiel installe
    avec le pilote NVIDIA, utilise uniquement s'il est present - aucune API non
    documentee, aucun acces Internet).
#>

function Get-FPSNvidiaSmiPath {
    $cmd = Get-Command 'nvidia-smi.exe' -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($p in @(
            (Join-Path $env:ProgramFiles 'NVIDIA Corporation\NVSMI\nvidia-smi.exe'),
            (Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'))) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

function Get-FPSCpuInfo {
    $cpu = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cpu) { return $null }
    $sockets = @(Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue).Count
    return [pscustomobject]@{
        Name       = ($cpu.Name -replace '\s+', ' ').Trim()
        Cores      = $cpu.NumberOfCores
        Threads    = $cpu.NumberOfLogicalProcessors
        MaxMHz     = $cpu.MaxClockSpeed
        Sockets    = $sockets
        L3CacheMB  = [math]::Round($cpu.L3CacheSize / 1024, 1)
    }
}

function Get-FPSGpuInfo {
    <# Liste les GPU physiques (adaptateurs virtuels exclus). #>
    $gpus = @()
    $adapters = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -and $_.Name -notmatch 'Microsoft Basic|Remote Display|Virtual|Parsec|Meta Virtual|Mirage|Citrix|DisplayLink' }

    foreach ($a in $adapters) {
        $vendor = 'Autre'
        if ($a.Name -match 'NVIDIA|GeForce|Quadro|RTX|GTX') { $vendor = 'NVIDIA' }
        elseif ($a.Name -match 'AMD|Radeon|ATI')            { $vendor = 'AMD' }
        elseif ($a.Name -match 'Intel')                     { $vendor = 'Intel' }

        # VRAM 64 bits depuis le registre (AdapterRAM est plafonne a 4 Go).
        $vramBytes = [int64]$a.AdapterRAM
        try {
            $classKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
            foreach ($sub in (Get-ChildItem -LiteralPath $classKey -ErrorAction SilentlyContinue)) {
                $p = Get-ItemProperty -LiteralPath $sub.PSPath -ErrorAction SilentlyContinue
                if ($p -and $p.DriverDesc -eq $a.Name -and $p.PSObject.Properties['HardwareInformation.qwMemorySize']) {
                    $vramBytes = [int64]$p.'HardwareInformation.qwMemorySize'
                    break
                }
            }
        } catch { }

        # Version "marketing" du pilote NVIDIA (ex. 560.94) depuis la version Windows.
        $driverDisplay = $a.DriverVersion
        if ($vendor -eq 'NVIDIA' -and $a.DriverVersion) {
            $digits = ($a.DriverVersion -replace '\.', '')
            if ($digits.Length -ge 5) {
                $tail = $digits.Substring($digits.Length - 5)
                $driverDisplay = '{0}.{1}' -f $tail.Substring(0, 3), $tail.Substring(3)
            }
        }

        $gpus += [pscustomobject]@{
            Name          = $a.Name
            Vendor        = $vendor
            VramGB        = [math]::Round($vramBytes / 1GB, 1)
            DriverVersion = $a.DriverVersion
            DriverDisplay = $driverDisplay
            DriverDate    = $(if ($a.DriverDate) { $a.DriverDate.ToString('yyyy-MM-dd') } else { '' })
            Resolution    = $(if ($a.CurrentHorizontalResolution) { '{0}x{1} @ {2} Hz' -f $a.CurrentHorizontalResolution, $a.CurrentVerticalResolution, $a.CurrentRefreshRate } else { '' })
        }
    }
    return $gpus
}

function Get-FPSRamInfo {
    $modules = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    $totalGB = 0
    if ($os) { $totalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1) }

    $typeName = 'Inconnu'
    if ($modules.Count -gt 0) {
        $typeName = switch ([int]$modules[0].SMBIOSMemoryType) {
            20 { 'DDR' } 21 { 'DDR2' } 24 { 'DDR3' } 26 { 'DDR4' } 34 { 'DDR5' }
            default { 'Type ' + $modules[0].SMBIOSMemoryType }
        }
    }

    $list = @()
    foreach ($m in $modules) {
        $list += [pscustomobject]@{
            Slot       = $m.DeviceLocator
            CapacityGB = [math]::Round($m.Capacity / 1GB, 0)
            RatedMHz   = $m.Speed
            ConfigMHz  = $m.ConfiguredClockSpeed
            Maker      = ($m.Manufacturer -replace '\s+', ' ').Trim()
            Part       = ($m.PartNumber -replace '\s+', ' ').Trim()
        }
    }
    return [pscustomobject]@{ TotalGB = $totalGB; Type = $typeName; Modules = $list }
}

function Get-FPSXmpStatus {
    <#
    .SYNOPSIS Estime (LECTURE SEULE) si EXPO/XMP est actif, par comparaison
              entre la frequence configuree et les frequences JEDEC de base.
    .NOTES    Heuristique : seule la verification dans le BIOS fait foi.
    #>
    $ram = Get-FPSRamInfo
    if ($ram.Modules.Count -eq 0) { return 'Indetermine (modules non lisibles)' }

    $cfg  = ($ram.Modules | Measure-Object -Property ConfigMHz -Minimum).Minimum
    $rate = ($ram.Modules | Measure-Object -Property RatedMHz -Maximum).Maximum
    if (-not $cfg) { return 'Indetermine (frequence configuree non exposee)' }

    $jedecMax = 0
    switch ($ram.Type) {
        'DDR4' { $jedecMax = 3200 }
        'DDR5' { $jedecMax = 5600 }
        default { return ('Indetermine (memoire {0})' -f $ram.Type) }
    }

    if ($cfg -gt $jedecMax) {
        return ('Probablement ACTIF (configure a {0} MHz, au-dessus du JEDEC {1})' -f $cfg, $ram.Type)
    }
    if ($rate -and $rate -gt $cfg) {
        return ('Probablement INACTIF (configure a {0} MHz, module annonce {1} MHz) - verifier EXPO/XMP dans le BIOS' -f $cfg, $rate)
    }
    return ('Profil JEDEC de base ({0} MHz) - aucun profil EXPO/XMP detecte' -f $cfg)
}

function Get-FPSDiskInfo {
    $disks = @()
    try {
        foreach ($d in (Get-PhysicalDisk -ErrorAction Stop)) {
            $disks += [pscustomobject]@{
                Name      = $d.FriendlyName
                MediaType = [string]$d.MediaType
                BusType   = [string]$d.BusType
                SizeGB    = [math]::Round($d.Size / 1GB, 0)
                Health    = [string]$d.HealthStatus
                DeviceId  = [string]$d.DeviceId
            }
        }
    }
    catch {
        foreach ($d in (Get-CimInstance Win32_DiskDrive -ErrorAction SilentlyContinue)) {
            $disks += [pscustomobject]@{
                Name = $d.Model; MediaType = 'Inconnu'; BusType = $d.InterfaceType
                SizeGB = [math]::Round($d.Size / 1GB, 0); Health = $d.Status; DeviceId = [string]$d.Index
            }
        }
    }
    return $disks
}

function Get-FPSSystemDriveType {
    <# Retourne 'SSD', 'HDD' ou 'Unknown' pour le lecteur systeme. #>
    try {
        $letter = $env:SystemDrive.TrimEnd(':')
        $part = Get-Partition -DriveLetter $letter -ErrorAction Stop
        $pd = Get-PhysicalDisk -ErrorAction Stop | Where-Object { $_.DeviceId -eq [string]$part.DiskNumber } | Select-Object -First 1
        if ($pd) {
            if ($pd.MediaType -eq 'SSD' -or $pd.BusType -eq 'NVMe') { return 'SSD' }
            if ($pd.MediaType -eq 'HDD') { return 'HDD' }
        }
    } catch { }
    return 'Unknown'
}

function Get-FPSOsInfo {
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    $cv = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $display = ''
    if ($cv -and $cv.PSObject.Properties['DisplayVersion']) { $display = $cv.DisplayVersion }
    $ubr = ''
    if ($cv -and $cv.PSObject.Properties['UBR']) { $ubr = $cv.UBR }
    return [pscustomobject]@{
        Caption      = $os.Caption
        Version      = $os.Version
        Build        = $os.BuildNumber
        UBR          = $ubr
        DisplayVer   = $display
        Architecture = $os.OSArchitecture
        IsWindows11  = ([int]$os.BuildNumber -ge 22000)
        LastBoot     = $os.LastBootUpTime
    }
}

function Get-FPSBiosInfo {
    $b  = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue | Select-Object -First 1
    $bb = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue | Select-Object -First 1
    $uefi = 'Inconnu'
    try {
        $null = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -ErrorAction Stop
        $uefi = 'UEFI'
    } catch {
        if ($env:firmware_type) { $uefi = $env:firmware_type } else { $uefi = 'Legacy/Inconnu' }
    }
    $date = ''
    if ($b -and $b.ReleaseDate) { $date = $b.ReleaseDate.ToString('yyyy-MM-dd') }
    return [pscustomobject]@{
        Vendor    = $b.Manufacturer
        Version   = $b.SMBIOSBIOSVersion
        Date      = $date
        Mode      = $uefi
        Board     = ('{0} {1}' -f $bb.Manufacturer, $bb.Product).Trim()
    }
}

function Get-FPSHagsStatus {
    <# HAGS : HwSchMode = 2 (actif), 1 (inactif). #>
    $p = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
    $s = Get-RegState -Path $p -Name 'HwSchMode'
    if (-not $s.ValueExisted) { return [pscustomobject]@{ Code = $null; Text = 'Non expose / non supporte (valeur absente)' } }
    switch ([int]$s.Value) {
        2 { return [pscustomobject]@{ Code = 2; Text = 'Active' } }
        1 { return [pscustomobject]@{ Code = 1; Text = 'Desactive' } }
        default { return [pscustomobject]@{ Code = [int]$s.Value; Text = ('Valeur inattendue : {0}' -f $s.Value) } }
    }
}

function Get-FPSGameModeStatus {
    $s = Get-RegState -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AutoGameModeEnabled'
    if (-not $s.ValueExisted) { return 'Valeur absente (comportement par defaut de Windows 11 : actif)' }
    if ([int]$s.Value -eq 1) { return 'Active' }
    return 'Desactive'
}

function Get-FPSMpoStatus {
    <# MPO : OverlayTestMode = 5 signifie MPO desactive. #>
    $s = Get-RegState -Path 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -Name 'OverlayTestMode'
    if ($s.ValueExisted -and [int]$s.Value -eq 5) { return 'Desactive (OverlayTestMode = 5)' }
    return 'Actif (comportement par defaut)'
}

function Get-FPSResizableBarStatus {
    <#
    .SYNOPSIS Detecte Resizable BAR (LECTURE SEULE).
    .NOTES    NVIDIA : compare BAR1 total et memoire video via nvidia-smi.
              AMD / Intel : pas de methode fiable sans API non documentee.
    #>
    param($Gpus)

    $nv = $Gpus | Where-Object { $_.Vendor -eq 'NVIDIA' } | Select-Object -First 1
    if (-not $nv) { return 'Indetermine (verifier dans le BIOS / le logiciel du GPU)' }
    # Resizable BAR n'est pas pris en charge avant Turing (RTX 20) : GTX 9/10, Quadro P/M, etc.
    if ($nv.Name -match 'GTX\s*(9|10)\d\d|Quadro\s+[PMK]\d|GT\s*\d{3}|TITAN\s+(X|Xp|V)\b') {
        return 'Non pris en charge par ce GPU (architecture anterieure a Turing)'
    }

    $smi = Get-FPSNvidiaSmiPath
    if (-not $smi) { return 'Indetermine (nvidia-smi introuvable)' }

    try {
        $out = (& $smi -q -d MEMORY 2>&1 | Out-String)
        $fb   = [regex]::Match($out, 'FB Memory Usage\s+Total\s+:\s+(\d+)\s*MiB')
        $bar1 = [regex]::Match($out, 'BAR1 Memory Usage\s+Total\s+:\s+(\d+)\s*MiB')
        if ($fb.Success -and $bar1.Success) {
            $fbMiB = [int64]$fb.Groups[1].Value
            $barMiB = [int64]$bar1.Groups[1].Value
            if ($barMiB -ge ($fbMiB * 0.9)) { return ('ACTIF (BAR1 = {0} MiB pour {1} MiB de VRAM)' -f $barMiB, $fbMiB) }
            return ('INACTIF (BAR1 = {0} MiB pour {1} MiB de VRAM) - option "Above 4G Decoding / Resizable BAR" du BIOS' -f $barMiB, $fbMiB)
        }
    } catch { }
    return 'Indetermine (sortie nvidia-smi non exploitable)'
}

function Test-FPSIsLaptop {
    return [bool](Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1)
}

function Get-FPSHardware {
    <#
    .SYNOPSIS Regroupe toutes les informations materielles / systeme.
    #>
    Write-FPSLog 'INFO' 'Detection materielle...'
    $gpus = @(Get-FPSGpuInfo)
    $hw = [pscustomobject]@{
        Cpu         = Get-FPSCpuInfo
        Gpus        = $gpus
        Ram         = Get-FPSRamInfo
        Disks       = @(Get-FPSDiskInfo)
        SystemDrive = Get-FPSSystemDriveType
        Os          = Get-FPSOsInfo
        Bios        = Get-FPSBiosInfo
        Hags        = Get-FPSHagsStatus
        GameMode    = Get-FPSGameModeStatus
        Mpo         = Get-FPSMpoStatus
        ReBar       = Get-FPSResizableBarStatus -Gpus $gpus
        Xmp         = Get-FPSXmpStatus
        IsLaptop    = Test-FPSIsLaptop
        IsAdmin     = Test-IsAdmin
    }
    return $hw
}

function ConvertTo-FPSInfoRows {
    <# Aplatit l'objet materiel en lignes Categorie / Propriete / Valeur. #>
    param([Parameter(Mandatory)]$Hardware)

    $rows = New-Object System.Collections.ArrayList
    function Add-Row([string]$c, [string]$p, $v) {
        [void]$rows.Add([pscustomobject]@{ Category = $c; Property = $p; Value = [string]$v })
    }

    $cpu = $Hardware.Cpu
    if ($cpu) {
        Add-Row 'Processeur' 'Modele' $cpu.Name
        Add-Row 'Processeur' 'Coeurs / Threads' ('{0} / {1}' -f $cpu.Cores, $cpu.Threads)
        Add-Row 'Processeur' 'Frequence max' ('{0} MHz' -f $cpu.MaxMHz)
        Add-Row 'Processeur' 'Cache L3' ('{0} Mo' -f $cpu.L3CacheMB)
    }

    $i = 0
    foreach ($g in $Hardware.Gpus) {
        $i++
        Add-Row 'Carte graphique' ("GPU $i") $g.Name
        Add-Row 'Carte graphique' ("GPU $i - VRAM") ('{0} Go' -f $g.VramGB)
        Add-Row 'Carte graphique' ("GPU $i - Pilote") ('{0} ({1}, {2})' -f $g.DriverDisplay, $g.DriverVersion, $g.DriverDate)
        if ($g.Resolution) { Add-Row 'Carte graphique' ("GPU $i - Affichage") $g.Resolution }
    }

    Add-Row 'Memoire' 'Capacite' ('{0} Go ({1})' -f $Hardware.Ram.TotalGB, $Hardware.Ram.Type)
    foreach ($m in $Hardware.Ram.Modules) {
        Add-Row 'Memoire' ("Module " + $m.Slot) ('{0} Go - {1} MHz (annonce {2} MHz) - {3} {4}' -f $m.CapacityGB, $m.ConfigMHz, $m.RatedMHz, $m.Maker, $m.Part)
    }
    Add-Row 'Memoire' 'EXPO / XMP (lecture seule)' $Hardware.Xmp

    foreach ($d in $Hardware.Disks) {
        Add-Row 'Stockage' $d.Name ('{0} / {1} - {2} Go - Sante : {3}' -f $d.MediaType, $d.BusType, $d.SizeGB, $d.Health)
    }
    Add-Row 'Stockage' 'Type du lecteur systeme' $Hardware.SystemDrive

    Add-Row 'Systeme' 'Windows' ('{0} (build {1}.{2}) {3}' -f $Hardware.Os.Caption, $Hardware.Os.Build, $Hardware.Os.UBR, $Hardware.Os.DisplayVer)
    Add-Row 'Systeme' 'Architecture' $Hardware.Os.Architecture
    Add-Row 'Systeme' 'Type de machine' $(if ($Hardware.IsLaptop) { 'Portable (batterie detectee)' } else { 'Fixe' })
    Add-Row 'Systeme' 'Session administrateur' $(if ($Hardware.IsAdmin) { 'Oui' } else { 'Non' })

    Add-Row 'BIOS' 'Carte mere' $Hardware.Bios.Board
    Add-Row 'BIOS' 'Version' ('{0} {1} ({2})' -f $Hardware.Bios.Vendor, $Hardware.Bios.Version, $Hardware.Bios.Date)
    Add-Row 'BIOS' 'Mode' $Hardware.Bios.Mode

    Add-Row 'Jeu' 'HAGS (planification GPU)' $Hardware.Hags.Text
    Add-Row 'Jeu' 'Game Mode' $Hardware.GameMode
    Add-Row 'Jeu' 'MPO (Multi-Plane Overlay)' $Hardware.Mpo
    Add-Row 'Jeu' 'Resizable BAR (lecture seule)' $Hardware.ReBar

    return $rows
}

# --------------------------------------------------------------------------
# Analyses en lecture seule
# --------------------------------------------------------------------------

function Get-FPSOverlays {
    <# Detecte les overlays connus actuellement en cours d'execution. #>
    $known = @(
        @{ Pattern = 'GameOverlayUI';            Label = 'Steam Overlay' },
        @{ Pattern = 'DiscordHookHelper|DiscordOverlay'; Label = 'Discord Overlay' },
        @{ Pattern = 'RTSS|RTSSHooksLoader';     Label = 'RivaTuner Statistics Server' },
        @{ Pattern = 'MSIAfterburner';           Label = 'MSI Afterburner' },
        @{ Pattern = 'NVIDIA Overlay|NVIDIA Share|nvsphelper64|NVIDIA GeForce Experience|NVIDIA app'; Label = 'Overlay NVIDIA (GeForce Experience / app)' },
        @{ Pattern = 'GameBar|GameBarPresenceWriter|XboxGameBarWidgets'; Label = 'Xbox Game Bar' },
        @{ Pattern = 'RadeonSoftware|AMDRSServ|cncmd'; Label = 'AMD Software Overlay' },
        @{ Pattern = 'Overwolf|OverwolfBrowser'; Label = 'Overwolf' },
        @{ Pattern = 'EpicGamesLauncher';        Label = 'Epic Games Launcher (overlay)' },
        @{ Pattern = 'GalaxyClient';             Label = 'GOG Galaxy (overlay)' },
        @{ Pattern = 'Medal';                    Label = 'Medal.tv' },
        @{ Pattern = 'obs64|obs32';              Label = 'OBS Studio (capture)' }
    )
    $procs = @(Get-Process -ErrorAction SilentlyContinue)
    $found = @()
    foreach ($k in $known) {
        $m = @($procs | Where-Object { $_.ProcessName -match $k.Pattern })
        if ($m.Count -gt 0) {
            $found += [pscustomobject]@{
                Overlay   = $k.Label
                Processes = (($m | Select-Object -ExpandProperty ProcessName -Unique) -join ', ')
                Advice    = 'Desactiver l''overlay dans le jeu/logiciel s''il n''est pas utilise (gain CPU/latence faible mais reel).'
            }
        }
    }
    return $found
}

function Get-FPSStartupApps {
    <# Applications de demarrage - LECTURE SEULE, aucune modification. #>
    $disabled = @{}
    foreach ($p in @(
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run',
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder',
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run')) {
        if (Test-Path -LiteralPath $p) {
            $key = Get-Item -LiteralPath $p
            foreach ($n in $key.GetValueNames()) {
                try {
                    $bytes = [byte[]]$key.GetValue($n)
                    if ($bytes.Length -gt 0 -and (($bytes[0] -band 1) -eq 1)) { $disabled[$n] = $true }
                } catch { }
            }
        }
    }

    $apps = @()
    foreach ($c in @(Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue)) {
        $apps += [pscustomobject]@{
            Name     = $c.Name
            Command  = $c.Command
            Location = $c.Location
            User     = $c.User
            Status   = $(if ($disabled.ContainsKey($c.Name)) { 'Desactive' } else { 'Actif' })
        }
    }
    return ($apps | Sort-Object Status, Name)
}

function Get-FPSVirtualMemory {
    <# Verification de la memoire virtuelle (lecture seule). #>
    $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
    $pf = @(Get-CimInstance Win32_PageFileUsage -ErrorAction SilentlyContinue)
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    $ramGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    $auto = [bool]$cs.AutomaticManagedPagefile

    $allocMB = 0; $usedMB = 0; $files = @()
    foreach ($f in $pf) {
        $allocMB += $f.AllocatedBaseSize
        $usedMB  += $f.CurrentUsage
        $files += $f.Name
    }

    $advice = 'Configuration correcte.'
    if (-not $auto) {
        $advice = 'Le fichier d''echange n''est pas gere automatiquement : il est recommande de laisser Windows le gerer (certains jeux plantent sans fichier d''echange suffisant).'
    }
    if ($pf.Count -eq 0) {
        $advice = 'AUCUN fichier d''echange detecte : risque de plantages dans les jeux. Reactivez la gestion automatique.'
    }
    elseif ($allocMB -lt 2048 -and $ramGB -le 16) {
        $advice = 'Fichier d''echange inferieur a 2 Go avec <= 16 Go de RAM : preferer la gestion automatique par le systeme.'
    }

    return [pscustomobject]@{
        RamGB          = $ramGB
        AutoManaged    = $auto
        PageFiles      = ($files -join ', ')
        AllocatedMB    = $allocMB
        CurrentUsageMB = $usedMB
        Advice         = $advice
    }
}

function Get-FPSNvidiaRecommendations {
    <#
    .SYNOPSIS Parametres recommandes du Panneau de configuration NVIDIA.
    .NOTES    Rapport informatif uniquement : le panneau n'est jamais modifie
              (aucune API non documentee).
    #>
    param($Hardware)

    $nv = @($Hardware.Gpus | Where-Object { $_.Vendor -eq 'NVIDIA' })
    if ($nv.Count -eq 0) { return $null }
    $gpu = $nv[0]
    $laptop = $Hardware.IsLaptop

    $items = @(
        @('Parametres 3D > Mode de gestion de l''alimentation', $(if ($laptop) { 'Optimal power / Normal (portable : preserve batterie et thermique)' } else { 'Preferer les performances maximales' }), 'Evite les baisses de frequence GPU en cours de partie.'),
        @('Parametres 3D > Mode faible latence', 'Active (ou Desactive si le jeu propose NVIDIA Reflex ; ne pas cumuler "Ultra" avec Reflex)', 'Reduit la file d''attente de rendu CPU->GPU.'),
        @('Parametres 3D > Synchronisation verticale', 'Desactivee (ou "Utiliser le parametre de l''application 3D")', 'Le V-Sync ajoute de la latence. Avec un ecran G-SYNC : V-Sync Active dans le panneau + limiteur de FPS.'),
        @('Parametres 3D > Limite de frequence d''images', 'Active, reglee 3 FPS sous le taux de rafraichissement (si G-SYNC/VRR)', 'Reste dans la plage VRR, latence constante.'),
        @('Parametres 3D > Optimisation des threads', 'Auto', 'Laisser le pilote decider selon le jeu.'),
        @('Parametres 3D > Qualite du filtrage de texture', 'Hautes performances (jeux competitifs) ou Qualite (jeux solo)', 'Impact faible, utile sur GPU d''entree de gamme.'),
        @('Parametres 3D > Taille du cache de shaders', 'Par defaut du pilote (ou 10 Go si disque rapide)', 'Evite les saccades de recompilation de shaders.'),
        @('Parametres 3D > Mode d''affichage G-SYNC', 'Activer G-SYNC / G-SYNC Compatible en plein ecran (ou fenetre + plein ecran selon preference)', 'Uniquement si l''ecran est compatible.'),
        @('Parametres 3D > Technologie de surveillance', 'G-SYNC Compatible si disponible', 'Elimine le tearing sans V-Sync classique.'),
        @('Parametres 3D > DSR / Mise a l''echelle d''image', 'Desactive pour le jeu competitif', 'Evite un cout GPU inutile.'),
        @('Parametres 3D > Frequence max. en arriere-plan', 'Desactivee (ou 20 FPS)', 'Libere des ressources quand le jeu n''a pas le focus.'),
        @('Ajuster la taille et la position du bureau', 'Mise a l''echelle : Aucune / Ecran (plein ecran natif)', 'Evite la mise a l''echelle GPU additionnelle.'),
        @('Dans le jeu', 'Activer NVIDIA Reflex (On, ou On + Boost) lorsque disponible (CS2, Valorant, Fortnite...)', 'Meilleur levier de latence systeme.'),
        @('Windows', ('HAGS actuellement : {0} - tester Active/Desactive selon le jeu (pilote 530+ recommande pour DLSS 3)' -f $Hardware.Hags.Text), 'Comparer en conditions reelles ; reglage dans Parametres > Affichage > Graphiques.'),
        @('BIOS', ('Resizable BAR : {0}' -f $Hardware.ReBar), 'Option du BIOS (Above 4G Decoding + Re-Size BAR Support) ; gain variable selon le jeu.')
    )

    $rows = @()
    foreach ($i in $items) {
        $rows += [pscustomobject]@{ Setting = $i[0]; Recommended = $i[1]; Why = $i[2] }
    }

    return [pscustomobject]@{
        Gpu     = $gpu.Name
        Driver  = $gpu.DriverDisplay
        Laptop  = $laptop
        Rows    = $rows
    }
}

function Get-FPSAnalysis {
    <# Analyse complete en lecture seule (utilisee par l'interface et le rapport). #>
    param($Hardware)
    if (-not $Hardware) { $Hardware = Get-FPSHardware }
    Write-FPSLog 'INFO' 'Analyse (securite, MSI, BIOS, overlays, demarrage, memoire virtuelle, NVIDIA)...'
    $security = Get-FPSSecurityStatus
    return [pscustomobject]@{
        Security    = $security
        BiosAdvice  = @(Get-FPSBiosAdvice -Hardware $Hardware -Security $security)
        MsiAudit    = @(Get-FPSMsiAudit)
        PowerInfo   = Get-FPSPowerInfo
        Network     = $(if (Get-Command 'Get-FPSNetworkInfo' -ErrorAction SilentlyContinue) { Get-FPSNetworkInfo } else { $null })
        Overlays    = @(Get-FPSOverlays)
        Startup     = @(Get-FPSStartupApps)
        VirtualMem  = Get-FPSVirtualMemory
        Nvidia      = Get-FPSNvidiaRecommendations -Hardware $Hardware
        MpoAdvice   = 'MPO est laisse tel quel par defaut. Si vous observez des scintillements, ecrans noirs ou saccades dans certains jeux, vous pouvez le desactiver via l''option dediee (optionnelle, reversible, redemarrage requis).'
    }
}

function Save-FPSNvidiaReport {
    <# Ecrit le rapport texte des reglages NVIDIA recommandes. #>
    param($Nvidia, [string]$Path)
    if (-not $Nvidia) { return $null }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('FPSBoost Ultimate - Reglages NVIDIA recommandes (rapport informatif)')
    [void]$sb.AppendLine(('GPU : {0} - pilote {1}' -f $Nvidia.Gpu, $Nvidia.Driver))
    [void]$sb.AppendLine('Aucun reglage n''est applique automatiquement : a saisir manuellement dans le Panneau de configuration NVIDIA.')
    [void]$sb.AppendLine('')
    foreach ($r in $Nvidia.Rows) {
        [void]$sb.AppendLine(('* {0}' -f $r.Setting))
        [void]$sb.AppendLine(('    Recommande : {0}' -f $r.Recommended))
        [void]$sb.AppendLine(('    Pourquoi   : {0}' -f $r.Why))
    }
    Set-Content -LiteralPath $Path -Value $sb.ToString() -Encoding UTF8
    return $Path
}

# --------------------------------------------------------------------------
# Securite, MSI, alimentation, conseils BIOS (LECTURE SEULE)
# --------------------------------------------------------------------------

function Get-FPSSecurityStatus {
    <#
    .SYNOPSIS VBS / HVCI / TPM / Secure Boot - affiche l'etat, ne modifie RIEN.
    .NOTES    Desactiver VBS/HVCI est un choix de securite (et certains anti-cheat
              comme Vanguard ou FACEIT l'exigent) : FPSBoost ne le fait jamais.
    #>
    $vbs = 'Inconnu'; $hvci = 'Inconnu'
    try {
        $dg = Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName Win32_DeviceGuard -ErrorAction Stop
        switch ([int]$dg.VirtualizationBasedSecurityStatus) {
            0 { $vbs = 'Desactive' } 1 { $vbs = 'Active mais non demarre' } 2 { $vbs = 'En cours d''execution' }
        }
        $hvci = if (@($dg.SecurityServicesRunning) -contains 2) { 'Actif (Integrite de la memoire)' } else { 'Inactif' }
    } catch { }

    $tpm = 'Inconnu'
    if (-not (Test-IsAdmin)) {
        return [pscustomobject]@{ Vbs = $vbs; Hvci = $hvci; Tpm = 'Inconnu (droits administrateur requis)'; SecureBoot = 'Inconnu (droits administrateur requis)' }
    }
    try { $t = Get-Tpm -ErrorAction Stop; $tpm = $(if ($t.TpmPresent -and $t.TpmReady) { 'Present et pret' } elseif ($t.TpmPresent) { 'Present (non pret)' } else { 'Absent' }) } catch { }

    $sb = 'Inconnu'
    try { $sb = $(if (Confirm-SecureBootUEFI -ErrorAction Stop) { 'Actif' } else { 'Inactif' }) } catch { }

    return [pscustomobject]@{ Vbs = $vbs; Hvci = $hvci; Tpm = $tpm; SecureBoot = $sb }
}

function Get-FPSMsiAudit {
    <# Etat du mode MSI (interruptions) des GPU et cartes reseau PCI - lecture seule. #>
    $rows = @()
    try {
        foreach ($d in @(Get-PnpDevice -Class 'Display', 'Net' -PresentOnly -ErrorAction Stop)) {
            if ($d.InstanceId -notlike 'PCI\*') { continue }
            $p = 'HKLM:\SYSTEM\CurrentControlSet\Enum\{0}\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties' -f $d.InstanceId
            $state = 'Non defini (comportement par defaut du pilote)'
            $s = Get-RegState -Path $p -Name 'MSISupported'
            if ($s.ValueExisted) { $state = $(if ([int]$s.Value -eq 1) { 'MSI active' } else { 'MSI desactive' }) }
            $rows += [pscustomobject]@{ Device = $d.FriendlyName; Class = $d.Class; Msi = $state }
        }
    } catch { }
    return $rows
}

function Get-FPSPowerInfo {
    $plan = Get-FPSPowerPlans | Where-Object { $_.Active } | Select-Object -First 1
    $fast = Get-RegState -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'HiberbootEnabled'
    $fsText = if (-not $fast.ValueExisted) { 'Valeur absente (actif par defaut si l''hibernation est disponible)' } elseif ([int]$fast.Value -eq 1) { 'Actif' } else { 'Desactive' }
    return [pscustomobject]@{
        ActivePlan  = $(if ($plan) { $plan.Name } else { 'Inconnu' })
        FastStartup = $fsText
    }
}

function Get-FPSBiosAdvice {
    <#
    .SYNOPSIS Conseils BIOS / materiel hierarchises par niveau de preuve (lecture seule).
    #>
    param($Hardware, $Security)

    $rows = New-Object System.Collections.ArrayList
    function Add-Advice([string]$topic, [string]$state, [string]$advice, [string]$evidence) {
        [void]$rows.Add([pscustomobject]@{ Topic = $topic; State = $state; Advice = $advice; Evidence = $evidence })
    }

    # EXPO / XMP
    $xmpAdvice = 'Aucune action.'
    if ($Hardware.Xmp -match 'INACTIF|JEDEC de base') {
        $xmpAdvice = 'Activer le profil EXPO/XMP dans le BIOS (puis valider la stabilite). C''est l''un des reglages au meilleur rapport gain/risque, surtout quand le CPU limite les FPS.'
    }
    Add-Advice 'Memoire EXPO / XMP' $Hardware.Xmp $xmpAdvice 'Constat constant dans les guides ; chiffres constructeur (ex. ASUS jusqu''a +16 %) non independants'

    # Resizable BAR
    $rb = $Hardware.ReBar
    $rbAdvice = 'Aucune action.'
    if ($rb -match 'INACTIF') { $rbAdvice = 'Activer Above 4G Decoding + Resizable BAR dans le BIOS. Gain moyen faible, tres variable selon les jeux ; verifier les 1% lows apres activation.' }
    elseif ($rb -match 'Non pris en charge') { $rbAdvice = 'Rien a faire : ce GPU ne gere pas Resizable BAR.' }
    Add-Advice 'Resizable BAR' $rb $rbAdvice 'TechPowerUp (22 jeux) : +2 a 4 % en moyenne, jusqu''a ~+20 % dans quelques jeux, regressions possibles (~-7 %)'

    # Age du BIOS
    $biosState = ('{0} {1} ({2})' -f $Hardware.Bios.Vendor, $Hardware.Bios.Version, $Hardware.Bios.Date)
    $biosAdvice = 'Aucune action.'
    try {
        $age = ((Get-Date) - [datetime]$Hardware.Bios.Date).TotalDays / 365.25
        if ($age -gt 2) { $biosAdvice = ('BIOS date de {0:N1} ans : consultez le site du constructeur de la carte mere pour une mise a jour (microcode, stabilite memoire). Ne l''effectuez que si elle corrige un probleme ou apporte un support utile : risque non nul.' -f $age) }
    } catch { }
    Add-Advice 'Version du BIOS' $biosState $biosAdvice 'Recommandation generale (non chiffree)'

    # Virtualization-based security
    $vbsAdvice = 'Aucune action.'
    if ($Security.Vbs -eq 'En cours d''execution' -or $Security.Hvci -like 'Actif*') {
        $vbsAdvice = 'VBS/HVCI actif : cout mesure jusqu''a ~5-10 % dans certains jeux (souvent < 5 %). FPSBoost ne le desactive pas : c''est un compromis securite (et certains anti-cheat l''exigent). Decision manuelle : Securite Windows > Isolation du noyau.'
    }
    Add-Advice 'VBS / Integrite de la memoire' ('VBS : {0} - HVCI : {1}' -f $Security.Vbs, $Security.Hvci) $vbsAdvice 'Tom''s Hardware (15 jeux, RTX 4090) : jusqu''a -10 %, ~5-10 % constant ; PCWorld : < 6 % ; Flight Simulator le plus touche'

    # TPM / Secure Boot (anti-cheat)
    Add-Advice 'TPM / Secure Boot' ('TPM : {0} - Secure Boot : {1}' -f $Security.Tpm, $Security.SecureBoot) 'Ne pas desactiver : Valorant (Vanguard), FACEIT et Windows 11 en dependent.' 'Prerequis anti-cheat'

    # C-states / PBO / OC
    Add-Advice 'C-states, PBO, overclocking' 'Non modifie' 'Laisser les valeurs par defaut sauf besoin precis : aucun gain independant reproductible trouve, risque de chaleur/instabilite (PC-Tuning deconseille de forcer C0 avec Turbo/PBO).' 'PC-Tuning (benchmark-first)'

    # Gestion d'energie du processeur
    if ($Hardware.Cpu.Name -match 'Ryzen') {
        Add-Advice 'CPU AMD Ryzen' 'Detecte' 'Installer le pilote chipset AMD a jour (il fournit le plan d''alimentation optimise Ryzen) avant de choisir un plan.' 'Recommandation AMD'
    }

    return $rows
}
