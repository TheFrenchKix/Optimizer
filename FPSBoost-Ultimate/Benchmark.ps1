<#
.SYNOPSIS
    Benchmark.ps1 - Mesures avant / apres et generation du rapport HTML.

.DESCRIPTION
    Les compteurs sont lus via CIM (Win32_PerfFormattedData_*), independants de
    la langue de Windows. Aucune dependance externe, aucun acces reseau.
    Le rapport HTML est autonome (CSS integre).
#>

function Get-FPSCpuLoad {
    $v = (Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction SilentlyContinue).PercentProcessorTime
    if ($null -eq $v) { return $null }
    return [double]$v
}

function Get-FPSGpuLoad {
    <# Charge GPU 3D : nvidia-smi si disponible, sinon compteurs Windows GPU Engine. #>
    $smi = Get-FPSNvidiaSmiPath
    if ($smi) {
        try {
            $out = (& $smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>$null | Select-Object -First 1)
            $n = 0.0
            if ([double]::TryParse(([string]$out).Trim(), [ref]$n)) { return $n }
        } catch { }
    }
    try {
        $engines = Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction Stop |
            Where-Object { $_.Name -like '*engtype_3D*' }
        if (-not $engines) { return $null }
        $groups = @{}
        foreach ($e in $engines) {
            $m = [regex]::Match($e.Name, 'luid_0x[0-9A-Fa-f]+_0x[0-9A-Fa-f]+_phys_\d+_eng_\d+')
            $key = if ($m.Success) { $m.Value } else { 'x' }
            if (-not $groups.ContainsKey($key)) { $groups[$key] = 0.0 }
            $groups[$key] += [double]$e.UtilizationPercentage
        }
        $max = 0.0
        foreach ($k in $groups.Keys) { if ($groups[$k] -gt $max) { $max = $groups[$k] } }
        return [math]::Min(100.0, $max)
    } catch { return $null }
}

function Get-FPSGpuTemp {
    $smi = Get-FPSNvidiaSmiPath
    if ($smi) {
        try {
            $out = (& $smi --query-gpu=temperature.gpu --format=csv,noheader,nounits 2>$null | Select-Object -First 1)
            $n = 0.0
            if ([double]::TryParse(([string]$out).Trim(), [ref]$n)) { return $n }
        } catch { }
    }
    return $null
}

function Get-FPSCpuTemp {
    <# Zone thermique ACPI (non disponible sur toutes les cartes meres). #>
    try {
        $zones = Get-CimInstance -Namespace 'root/wmi' -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop
        $temps = @()
        foreach ($z in $zones) {
            $c = ($z.CurrentTemperature / 10.0) - 273.15
            if ($c -gt 5 -and $c -lt 120) { $temps += $c }
        }
        if ($temps.Count -gt 0) { return [math]::Round(($temps | Measure-Object -Maximum).Maximum, 1) }
    } catch { }
    return $null
}

function Get-FPSBootDuration {
    <# Duree du dernier demarrage (evenement Diagnostics-Performance 100), en secondes. #>
    try {
        $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 1 -ErrorAction Stop
        $xml = [xml]$ev.ToXml()
        foreach ($d in $xml.Event.EventData.Data) {
            if ($d.Name -eq 'BootTime') { return [math]::Round([double]$d.'#text' / 1000.0, 1) }
        }
    } catch { }
    return $null
}

function Get-FPSStdDev {
    param([double[]]$Values)
    if (-not $Values -or $Values.Count -lt 2) { return 0 }
    $avg = ($Values | Measure-Object -Average).Average
    $sum = 0.0
    foreach ($v in $Values) { $sum += [math]::Pow($v - $avg, 2) }
    return [math]::Round([math]::Sqrt($sum / ($Values.Count - 1)), 2)
}

function Get-FPSSnapshot {
    <#
    .SYNOPSIS Mesure l'etat du systeme (moyenne de plusieurs echantillons).
    #>
    param(
        [Parameter(Mandatory)][string]$Label,
        [int]$Samples = 5,
        [int]$IntervalMs = 1000
    )

    Write-FPSLog 'INFO' ("Benchmark '{0}' : {1} echantillons..." -f $Label, $Samples)
    $cpu = @(); $gpu = @()
    for ($i = 0; $i -lt $Samples; $i++) {
        $c = Get-FPSCpuLoad; if ($null -ne $c) { $cpu += $c }
        $g = Get-FPSGpuLoad; if ($null -ne $g) { $gpu += $g }
        if ($i -lt ($Samples - 1)) { Start-FPSSleep -Milliseconds $IntervalMs }
    }

    $os = Get-CimInstance Win32_OperatingSystem
    $totalGB = $os.TotalVisibleMemorySize / 1MB
    $usedGB  = ($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB

    $svc = @(Get-Service -ErrorAction SilentlyContinue)
    $uptime = (Get-Date) - $os.LastBootUpTime

    $snap = [pscustomobject]@{
        Label          = $Label
        Timestamp      = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        CpuPercent     = $(if ($cpu.Count) { [math]::Round(($cpu | Measure-Object -Average).Average, 1) } else { $null })
        CpuStdDev      = (Get-FPSStdDev $cpu)
        GpuStdDev      = (Get-FPSStdDev $gpu)
        RamUsedGB      = [math]::Round($usedGB, 2)
        RamTotalGB     = [math]::Round($totalGB, 2)
        RamPercent     = [math]::Round(($usedGB / $totalGB) * 100, 1)
        GpuPercent     = $(if ($gpu.Count) { [math]::Round(($gpu | Measure-Object -Average).Average, 1) } else { $null })
        GpuTempC       = Get-FPSGpuTemp
        CpuTempC       = Get-FPSCpuTemp
        ProcessCount   = @(Get-Process -ErrorAction SilentlyContinue).Count
        ServicesRunning = @($svc | Where-Object { $_.Status -eq 'Running' }).Count
        ServicesTotal  = $svc.Count
        BootTimeSec    = Get-FPSBootDuration
        UptimeMin      = [math]::Round($uptime.TotalMinutes, 0)
    }

    $script:FPS.Snapshots[$Label] = $snap
    if ($script:FPS.ReportDir) {
        $file = Join-Path $script:FPS.ReportDir ("Snapshot_{0}_{1}.json" -f $Label, (Get-Date -Format 'yyyyMMdd_HHmmss'))
        try { $snap | ConvertTo-Json | Set-Content -LiteralPath $file -Encoding UTF8 } catch { }
    }
    Write-FPSLog 'OK' ("Benchmark '{0}' : CPU {1}% | RAM {2} Go | GPU {3}% | Processus {4} | Services actifs {5}" -f $Label, $snap.CpuPercent, $snap.RamUsedGB, $snap.GpuPercent, $snap.ProcessCount, $snap.ServicesRunning)
    return $snap
}

function Format-FPSSnapshotText {
    param([Parameter(Mandatory)]$Snapshot)
    function V($x, $unit) { if ($null -eq $x) { 'n/d' } else { "$x$unit" } }
    $lines = @(
        ("[{0}] {1}" -f $Snapshot.Label, $Snapshot.Timestamp),
        ("  CPU                  : {0}" -f (V $Snapshot.CpuPercent ' %')),
        ("  RAM                  : {0} Go / {1} Go ({2} %)" -f $Snapshot.RamUsedGB, $Snapshot.RamTotalGB, $Snapshot.RamPercent),
        ("  GPU                  : {0}" -f (V $Snapshot.GpuPercent ' %')),
        ("  Temperature GPU      : {0}" -f (V $Snapshot.GpuTempC ' C')),
        ("  Temperature CPU      : {0}" -f (V $Snapshot.CpuTempC ' C')),
        ("  Processus            : {0}" -f $Snapshot.ProcessCount),
        ("  Services actifs      : {0} / {1}" -f $Snapshot.ServicesRunning, $Snapshot.ServicesTotal),
        ("  Temps de demarrage   : {0}" -f (V $Snapshot.BootTimeSec ' s')),
        ("  Uptime               : {0} min" -f $Snapshot.UptimeMin)
    )
    return ($lines -join "`r`n")
}

# --------------------------------------------------------------------------
# Rapport HTML
# --------------------------------------------------------------------------

function ConvertTo-FPSHtml {
    param($Text)
    if ($null -eq $Text) { return '' }
    return [System.Net.WebUtility]::HtmlEncode([string]$Text)
}

function ConvertTo-FPSHtmlTable {
    param([object[]]$Rows, [string[]]$Columns, [hashtable]$Headers = @{})
    if (-not $Rows -or $Rows.Count -eq 0) { return '<p class="muted">Aucune donnee.</p>' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<table><thead><tr>')
    foreach ($c in $Columns) {
        $h = if ($Headers.ContainsKey($c)) { $Headers[$c] } else { $c }
        [void]$sb.Append('<th>' + (ConvertTo-FPSHtml $h) + '</th>')
    }
    [void]$sb.Append('</tr></thead><tbody>')
    foreach ($r in $Rows) {
        [void]$sb.Append('<tr>')
        foreach ($c in $Columns) {
            [void]$sb.Append('<td>' + (ConvertTo-FPSHtml $r.$c) + '</td>')
        }
        [void]$sb.Append('</tr>')
    }
    [void]$sb.Append('</tbody></table>')
    return $sb.ToString()
}

function New-FPSComparisonRows {
    param($Before, $After)

    $defs = @(
        @{ L = 'Utilisation CPU (%)';        P = 'CpuPercent'; S = 'CpuStdDev' },
        @{ L = 'RAM utilisee (Go)';          P = 'RamUsedGB' },
        @{ L = 'RAM utilisee (%)';           P = 'RamPercent' },
        @{ L = 'Utilisation GPU 3D (%)';     P = 'GpuPercent'; S = 'GpuStdDev' },
        @{ L = 'Temperature GPU (C)';        P = 'GpuTempC' },
        @{ L = 'Temperature CPU (C)';        P = 'CpuTempC' },
        @{ L = 'Nombre de processus';        P = 'ProcessCount' },
        @{ L = 'Services en cours';          P = 'ServicesRunning' },
        @{ L = 'Temps de demarrage (s)';     P = 'BootTimeSec' }
    )
    $rows = @()
    foreach ($d in $defs) {
        $b = if ($Before) { $Before.($d.P) } else { $null }
        $a = if ($After)  { $After.($d.P) }  else { $null }
        $delta = $null; $cls = ''
        if ($null -ne $b -and $null -ne $a) {
            $delta = [math]::Round(([double]$a - [double]$b), 2)
            if ($delta -lt 0) { $cls = 'good' } elseif ($delta -gt 0) { $cls = 'bad' }
            # Difference inferieure au bruit de mesure (ecart-type des echantillons) : non significative.
            if ($d.S -and $Before -and $After) {
                $noise = [math]::Max([double]$Before.($d.S), [double]$After.($d.S))
                if ([math]::Abs($delta) -le $noise) { $cls = 'noise' }
            }
        }
        $rows += [pscustomobject]@{
            Metric = $d.L
            Before = $(if ($null -eq $b) { 'n/d' } else { $b })
            After  = $(if ($null -eq $a) { 'n/d' } else { $a })
            Delta  = $(if ($null -eq $delta) { 'n/d' } else { ('{0:+0.##;-0.##;0}' -f $delta) + $(if ($cls -eq 'noise') { ' (dans le bruit de mesure)' } else { '' }) })
            Class  = $cls
        }
    }
    return $rows
}

function New-FPSHtmlReport {
    <#
    .SYNOPSIS Genere le rapport HTML (benchmark, modifications, materiel, analyses).
    #>
    param(
        $Before,
        $After,
        $Hardware,
        $Analysis,
        $Manifest,
        [string]$Path
    )

    if (-not $Path) {
        $Path = Join-Path $script:FPS.ReportDir ("FPSBoost_Report_{0}.html" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
    }

    $sb = New-Object System.Text.StringBuilder
    $css = @'
:root{color-scheme:dark}
body{font-family:Segoe UI,Arial,sans-serif;background:#12131a;color:#e6e6f0;margin:0;padding:32px}
h1{margin:0 0 4px 0;font-size:28px}
h1 span{color:#00b4ff}
h2{margin-top:36px;border-bottom:1px solid #2c2e40;padding-bottom:6px;color:#00b4ff;font-size:19px}
.muted{color:#8a8da6}
table{border-collapse:collapse;width:100%;margin:10px 0;background:#1b1c28;border-radius:6px;overflow:hidden}
th{background:#23243a;text-align:left;padding:8px 12px;font-weight:600}
td{padding:7px 12px;border-top:1px solid #272941;vertical-align:top;font-size:14px}
tr.good td.delta{color:#3ddc84;font-weight:600}
tr.bad td.delta{color:#ff6b6b;font-weight:600}
tr.noise td.delta{color:#8a8da6;font-style:italic}
.tag{display:inline-block;padding:1px 8px;border-radius:10px;font-size:12px;background:#23243a}
.tag.Documente{color:#3ddc84}.tag.Peu{color:#ffb020}.tag.Experimental{color:#ff6b6b}.tag.Confort{color:#8a8da6}
.card{background:#1b1c28;border:1px solid #2c2e40;border-radius:8px;padding:14px 18px;margin:10px 0}
.note{border-left:4px solid #ffb020;background:#2a2417;padding:10px 14px;border-radius:4px;margin:12px 0}
code{background:#23243a;padding:1px 5px;border-radius:3px}
'@
    [void]$sb.AppendLine('<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>FPSBoost Ultimate - Rapport</title><style>' + $css + '</style></head><body>')
    [void]$sb.AppendLine('<h1>FPSBoost <span>Ultimate</span> - Rapport</h1>')
    [void]$sb.AppendLine('<div class="muted">Genere le ' + (Get-Date -Format 'dd/MM/yyyy HH:mm:ss') + ' - ' + (ConvertTo-FPSHtml $env:COMPUTERNAME) + ' - version ' + $script:FPS.Version + '</div>')

    # --- Benchmark
    [void]$sb.AppendLine('<h2>Benchmark avant / apres</h2>')
    if (-not $Before -and -not $After) {
        [void]$sb.AppendLine('<p class="muted">Aucune mesure disponible.</p>')
    }
    else {
        $cmp = New-FPSComparisonRows -Before $Before -After $After
        [void]$sb.AppendLine('<table><thead><tr><th>Mesure</th><th>Avant</th><th>Apres</th><th>Difference</th></tr></thead><tbody>')
        foreach ($r in $cmp) {
            [void]$sb.AppendLine(('<tr class="{0}"><td>{1}</td><td>{2}</td><td>{3}</td><td class="delta">{4}</td></tr>' -f $r.Class, (ConvertTo-FPSHtml $r.Metric), (ConvertTo-FPSHtml $r.Before), (ConvertTo-FPSHtml $r.After), (ConvertTo-FPSHtml $r.Delta)))
        }
        [void]$sb.AppendLine('</tbody></table>')
        [void]$sb.AppendLine('<div class="note">Les mesures instantanees (CPU, GPU, RAM) varient selon les applications ouvertes. Le temps de demarrage et la comparaison complete ne sont representatifs qu''apres un redemarrage. Les valeurs "n/d" ne sont pas exposees par ce materiel.</div>')
    }

    # --- Modifications
    [void]$sb.AppendLine('<h2>Modifications appliquees (reversibles via Restore.ps1)</h2>')
    if ($Manifest -and @($Manifest.Entries).Count -gt 0) {
        [void]$sb.AppendLine('<p>Session : <code>' + (ConvertTo-FPSHtml $Manifest.Session) + '</code></p>')
        $rows = @()
        foreach ($e in @($Manifest.Entries)) {
            $what = ''
            switch ($e.Type) {
                'Registry'        { $what = '{0}\{1} : {2} -> {3}' -f $e.Path, $e.Name, $(if ($e.ValueExisted) { $e.Value } else { '(absent)' }), $e.NewValue }
                'Service'         { $what = '{0} : demarrage {1} -> Manuel' -f $e.Name, $e.StartMode }
                'PowerPlanCreated'{ $what = 'Plan d''alimentation cree : {0}' -f $e.Guid }
                'ActivePlan'      { $what = 'Plan actif d''origine : {0} ({1})' -f $e.Name, $e.Guid }
                'SPI'             { $what = 'Animations de la zone client : {0} -> desactivees' -f $e.OldValue }
                'Cleanup'         { $what = '{0} : {1} liberes (suppression definitive)' -f $e.Label, $e.Freed }
                'ProcessClosed'   { $what = 'Processus ferme : {0}' -f $e.Name }
                'RestorePoint'    { $what = 'Point de restauration : {0}' -f $e.Description }
                default           { $what = ($e | ConvertTo-Json -Compress -Depth 3) }
            }
            $rows += [pscustomobject]@{ Type = $e.Type; Detail = $what; Reason = $e.Reason }
        }
        [void]$sb.AppendLine((ConvertTo-FPSHtmlTable -Rows $rows -Columns @('Type', 'Detail', 'Reason') -Headers @{ Detail = 'Detail'; Reason = 'Raison' }))
    }
    else {
        [void]$sb.AppendLine('<p class="muted">Aucune modification enregistree (simulation ou analyse seule).</p>')
    }

    # --- Materiel
    if ($Hardware) {
        [void]$sb.AppendLine('<h2>Materiel et systeme</h2>')
        $rows = ConvertTo-FPSInfoRows -Hardware $Hardware
        [void]$sb.AppendLine((ConvertTo-FPSHtmlTable -Rows $rows -Columns @('Category', 'Property', 'Value') -Headers @{ Category = 'Categorie'; Property = 'Propriete'; Value = 'Valeur' }))
    }

    # --- Analyses
    if ($Analysis) {
        [void]$sb.AppendLine('<h2>Overlays detectes</h2>')
        [void]$sb.AppendLine((ConvertTo-FPSHtmlTable -Rows $Analysis.Overlays -Columns @('Overlay', 'Processes', 'Advice') -Headers @{ Processes = 'Processus'; Advice = 'Conseil' }))

        [void]$sb.AppendLine('<h2>Applications de demarrage (lecture seule)</h2>')
        [void]$sb.AppendLine((ConvertTo-FPSHtmlTable -Rows $Analysis.Startup -Columns @('Name', 'Status', 'Location', 'Command') -Headers @{ Name = 'Nom'; Status = 'Etat'; Location = 'Emplacement'; Command = 'Commande' }))

        [void]$sb.AppendLine('<h2>Memoire virtuelle</h2>')
        $vm = $Analysis.VirtualMem
        [void]$sb.AppendLine('<div class="card">RAM : ' + $vm.RamGB + ' Go - Gestion automatique : ' + $(if ($vm.AutoManaged) { 'oui' } else { 'non' }) + ' - Fichier(s) : ' + (ConvertTo-FPSHtml $vm.PageFiles) + ' - Alloue : ' + $vm.AllocatedMB + ' Mo - Utilise : ' + $vm.CurrentUsageMB + ' Mo<br><strong>' + (ConvertTo-FPSHtml $vm.Advice) + '</strong></div>')

        [void]$sb.AppendLine('<h2>MPO (Multi-Plane Overlay)</h2>')
        [void]$sb.AppendLine('<div class="card">' + (ConvertTo-FPSHtml $Analysis.MpoAdvice) + '</div>')

        [void]$sb.AppendLine('<h2>NVIDIA - reglages recommandes du Panneau de configuration</h2>')
        if ($Analysis.Nvidia) {
            [void]$sb.AppendLine('<p>GPU : <strong>' + (ConvertTo-FPSHtml $Analysis.Nvidia.Gpu) + '</strong> - pilote ' + (ConvertTo-FPSHtml $Analysis.Nvidia.Driver) + '</p>')
            [void]$sb.AppendLine((ConvertTo-FPSHtmlTable -Rows $Analysis.Nvidia.Rows -Columns @('Setting', 'Recommended', 'Why') -Headers @{ Setting = 'Reglage'; Recommended = 'Valeur recommandee'; Why = 'Pourquoi' }))
            [void]$sb.AppendLine('<div class="note">Rapport informatif : FPSBoost ne modifie jamais le Panneau NVIDIA.</div>')
        }
        else {
            [void]$sb.AppendLine('<p class="muted">Aucun GPU NVIDIA detecte.</p>')
        }
    }

    if ($Analysis) {
        [void]$sb.AppendLine('<h2>Conseils BIOS / materiel (lecture seule)</h2>')
        [void]$sb.AppendLine((ConvertTo-FPSHtmlTable -Rows $Analysis.BiosAdvice -Columns @('Topic', 'State', 'Advice', 'Evidence') -Headers @{ Topic = 'Sujet'; State = 'Etat detecte'; Advice = 'Conseil'; Evidence = 'Preuves / sources' }))

        [void]$sb.AppendLine('<h2>Mode MSI des GPU et cartes reseau (lecture seule)</h2>')
        [void]$sb.AppendLine((ConvertTo-FPSHtmlTable -Rows $Analysis.MsiAudit -Columns @('Device', 'Class', 'Msi') -Headers @{ Device = 'Peripherique'; Class = 'Classe'; Msi = 'Etat MSI' }))

        [void]$sb.AppendLine('<h2>Alimentation</h2>')
        [void]$sb.AppendLine('<div class="card">Plan actif : <strong>' + (ConvertTo-FPSHtml $Analysis.PowerInfo.ActivePlan) + '</strong> - Demarrage rapide : ' + (ConvertTo-FPSHtml $Analysis.PowerInfo.FastStartup) + '</div>')
    }

    if ($Analysis -and $Analysis.Network -and (Get-Command 'New-FPSNetworkReportHtml' -ErrorAction SilentlyContinue)) {
        [void]$sb.AppendLine((New-FPSNetworkReportHtml -Network $Analysis.Network -Before $script:FPS.NetResults['Avant'] -After $script:FPS.NetResults['Apres']))
    }

    [void]$sb.AppendLine('<h2>Etat et niveau de preuve des optimisations</h2>')
    try {
        $audit = @(Get-FPSAudit)
        [void]$sb.AppendLine((ConvertTo-FPSHtmlTable -Rows $audit -Columns @('Category', 'Name', 'Evidence', 'Status') -Headers @{ Category = 'Categorie'; Name = 'Optimisation'; Evidence = 'Preuve'; Status = 'Etat actuel' }))
    } catch { }
    [void]$sb.AppendLine('<div class="note"><strong>Lire les niveaux de preuve :</strong> <em>Documente</em> = mecanisme etabli ; <em>Peu prouve</em> = aucun benchmark independant concluant trouve (gain faible ou non demontre) ; <em>Confort</em> = hygiene / visuel, pas un gain FPS ; <em>Experimental</em> = a tester soi-meme en A/B. Pour mesurer reellement l''effet sur un jeu, comparez FPS moyens, 1% lows et frametimes avec un outil de capture (FrameView, PresentMon, CapFrameX) en changeant UN reglage a la fois : le benchmark de ce rapport ne mesure que l''etat du systeme au repos.</div>')

    [void]$sb.AppendLine('<h2>Sources de la recherche</h2><div class="card"><ul>' +
        '<li>Microsoft Learn - Multimedia Class Scheduler Service (SystemResponsiveness, Tasks\Games : GPU Priority / SFIO Priority non utilises)</li>' +
        '<li>djdallmann/GamingPCSetup - mesures xperf/ETW : NetworkThrottlingIndex augmente la latence DPC NDIS ; aucune activite observee sur la tache MMCSS Games</li>' +
        '<li>valleyofdoom/PC-Tuning - guide benchmark-first (ASPM/power-saving, SysMain sans HDD, avertissements VBS/C-states/MSI)</li>' +
        '<li>Tom''s Hardware (VBS/HVCI, 15 jeux RTX 4090 : jusqu''a -10 %) ; PCWorld (< 6 %)</li>' +
        '<li>TechPowerUp - NVIDIA Resizable BAR, 22 jeux : +2 a 4 % en moyenne, gains et regressions selon les jeux</li>' +
        '<li>Babeltech / Tom''s Hardware / OC3D - HAGS : effet faible et inconstant</li>' +
        '<li>Atlas, WinUtil, Sophia Script, Optimizer (Hellzerg) : comparaison des fonctionnalites et des limites de reversibilite</li>' +
        '</ul></div>')

    [void]$sb.AppendLine('<h2>Garanties</h2><div class="card">Windows Defender, Windows Update, BCDEdit et les timers (HPET/TSC) ne sont jamais modifies. Chaque modification de registre / alimentation / service est sauvegardee dans <code>Backup\</code> et annulable avec <code>Restore.ps1</code>. Les nettoyages de fichiers (TEMP, Prefetch, caches) sont des suppressions definitives, non restaurables par nature.</div>')
    [void]$sb.AppendLine('</body></html>')

    Set-Content -LiteralPath $Path -Value $sb.ToString() -Encoding UTF8
    Write-FPSLog 'OK' ("Rapport HTML : {0}" -f $Path)
    return $Path
}
