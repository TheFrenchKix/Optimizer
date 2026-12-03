<#
.SYNOPSIS
    UI.ps1 - Interface Windows Forms (theme sombre) de FPSBoost Ultimate.

.DESCRIPTION
    Pages : Materiel, Analyse, Optimisations, Benchmark, Restauration, Journal.
    Les operations longues s'executent dans le thread de l'interface avec
    DoEvents (aucun runspace, donc simple et robuste) ; les boutons sont
    desactives pendant l'execution.
#>

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$script:UI = @{}

$script:Theme = @{
    Back    = [System.Drawing.Color]::FromArgb(18, 19, 26)
    Panel   = [System.Drawing.Color]::FromArgb(27, 28, 40)
    Side    = [System.Drawing.Color]::FromArgb(13, 14, 20)
    Hover   = [System.Drawing.Color]::FromArgb(40, 42, 62)
    Accent  = [System.Drawing.Color]::FromArgb(0, 168, 255)
    Text    = [System.Drawing.Color]::FromArgb(230, 230, 240)
    Muted   = [System.Drawing.Color]::FromArgb(140, 143, 166)
    Good    = [System.Drawing.Color]::FromArgb(61, 220, 132)
    Danger  = [System.Drawing.Color]::FromArgb(255, 107, 107)
}

# --------------------------------------------------------------------------
# Fabriques de controles
# --------------------------------------------------------------------------

function New-UIButton {
    param([string]$Text, [int]$Width = 190, [bool]$Primary = $false)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text
    $b.Width = $Width
    $b.Height = 36
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderSize = 0
    $b.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Regular)
    $b.ForeColor = $script:Theme.Text
    $b.BackColor = $(if ($Primary) { $script:Theme.Accent } else { $script:Theme.Hover })
    if ($Primary) { $b.ForeColor = [System.Drawing.Color]::White }
    $b.Margin = New-Object System.Windows.Forms.Padding(0, 0, 10, 0)
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    return $b
}

function New-UIPage {
    <# Page = tableau 3 lignes (titre / contenu / boutons). Retourne @{ Page; Main; Buttons }. #>
    param([string]$Title, [string]$Subtitle)

    $page = New-Object System.Windows.Forms.TableLayoutPanel
    $page.Dock = 'Fill'
    $page.BackColor = $script:Theme.Back
    $page.ColumnCount = 1
    $page.RowCount = 3
    [void]$page.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
    [void]$page.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
    [void]$page.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
    $page.Padding = New-Object System.Windows.Forms.Padding(20, 16, 20, 12)

    $head = New-Object System.Windows.Forms.Label
    $head.AutoSize = $true
    $head.Text = $Title
    $head.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 17)
    $head.ForeColor = $script:Theme.Text
    $head.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 0)

    $sub = New-Object System.Windows.Forms.Label
    $sub.AutoSize = $true
    $sub.Text = $Subtitle
    $sub.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $sub.ForeColor = $script:Theme.Muted
    $sub.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 10)

    $headPanel = New-Object System.Windows.Forms.FlowLayoutPanel
    $headPanel.FlowDirection = 'TopDown'
    $headPanel.AutoSize = $true
    $headPanel.Dock = 'Fill'
    $headPanel.WrapContents = $false
    $headPanel.Controls.Add($head)
    $headPanel.Controls.Add($sub)

    $buttons = New-Object System.Windows.Forms.FlowLayoutPanel
    $buttons.FlowDirection = 'LeftToRight'
    $buttons.AutoSize = $true
    $buttons.Dock = 'Fill'
    $buttons.Padding = New-Object System.Windows.Forms.Padding(0, 10, 0, 0)

    $page.Controls.Add($headPanel, 0, 0)
    $page.Controls.Add($buttons, 0, 2)
    return @{ Page = $page; Buttons = $buttons }
}

function Set-UIMain {
    param($PageInfo, $Control)
    $Control.Dock = 'Fill'
    $PageInfo.Page.Controls.Add($Control, 0, 1)
}

function New-UIListView {
    param([string[]]$Columns, [int[]]$Widths, [bool]$Checks = $false)
    $lv = New-Object System.Windows.Forms.ListView
    $lv.View = 'Details'
    $lv.FullRowSelect = $true
    $lv.GridLines = $false
    $lv.HideSelection = $false
    $lv.CheckBoxes = $Checks
    $lv.BackColor = $script:Theme.Panel
    $lv.ForeColor = $script:Theme.Text
    $lv.BorderStyle = 'None'
    $lv.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    for ($i = 0; $i -lt $Columns.Count; $i++) { [void]$lv.Columns.Add($Columns[$i], $Widths[$i]) }
    return $lv
}

function New-UITextBox {
    $t = New-Object System.Windows.Forms.TextBox
    $t.Multiline = $true
    $t.ReadOnly = $true
    $t.ScrollBars = 'Vertical'
    $t.BackColor = $script:Theme.Panel
    $t.ForeColor = $script:Theme.Text
    $t.BorderStyle = 'None'
    $t.Font = New-Object System.Drawing.Font('Consolas', 9.5)
    return $t
}

# --------------------------------------------------------------------------
# Etat global de l'interface
# --------------------------------------------------------------------------

function Set-UIStatus {
    param([string]$Text, [int]$Progress = -1)
    $script:UI.Status.Text = $Text
    if ($Progress -ge 0) {
        $script:UI.Progress.Style = 'Blocks'
        $script:UI.Progress.Value = [math]::Min(100, $Progress)
    }
    [System.Windows.Forms.Application]::DoEvents()
}

function Set-UIBusy {
    param([bool]$Busy)
    foreach ($b in $script:UI.ActionButtons) { $b.Enabled = (-not $Busy) }
    foreach ($b in $script:UI.NavButtons)    { $b.Enabled = (-not $Busy) }
    if ($Busy) {
        $script:UI.Progress.Style = 'Marquee'
        $script:UI.Form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    }
    else {
        $script:UI.Progress.Style = 'Blocks'
        $script:UI.Progress.Value = 0
        $script:UI.Form.Cursor = [System.Windows.Forms.Cursors]::Default
    }
    [System.Windows.Forms.Application]::DoEvents()
}

function Invoke-UIAction {
    <# Execute une action avec gestion d'erreur et etat occupe. #>
    param([string]$Title, [scriptblock]$Action)
    try {
        Set-UIBusy $true
        Set-UIStatus $Title
        & $Action
        Set-UIStatus 'Pret.'
    }
    catch {
        Write-FPSLog 'ERROR' ("{0} : {1}" -f $Title, $_.Exception.Message)
        [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'FPSBoost Ultimate - Erreur', 'OK', 'Error')
        Set-UIStatus 'Erreur - voir le journal.'
    }
    finally { Set-UIBusy $false }
}

function Show-UIPage {
    param([string]$Name)
    foreach ($k in $script:UI.Pages.Keys) { $script:UI.Pages[$k].Visible = ($k -eq $Name) }
    foreach ($k in $script:UI.NavMap.Keys) {
        $script:UI.NavMap[$k].BackColor = $(if ($k -eq $Name) { $script:Theme.Hover } else { $script:Theme.Side })
        $script:UI.NavMap[$k].ForeColor = $(if ($k -eq $Name) { $script:Theme.Accent } else { $script:Theme.Text })
    }
    if ($Name -eq 'Restore') { Update-UIRestoreList }
    if ($Name -eq 'Games' -and $script:UI.GameList.Items.Count -eq 0) { Update-UIGames }
}

# --------------------------------------------------------------------------
# Page : Materiel
# --------------------------------------------------------------------------

function Update-UIHardware {
    Invoke-UIAction 'Detection materielle...' {
        $script:UI.Hardware = Get-FPSHardware
        $rows = ConvertTo-FPSInfoRows -Hardware $script:UI.Hardware
        $lv = $script:UI.HwList
        $lv.BeginUpdate()
        $lv.Items.Clear(); $lv.Groups.Clear()
        $groups = @{}
        foreach ($r in $rows) {
            if (-not $groups.ContainsKey($r.Category)) {
                $g = New-Object System.Windows.Forms.ListViewGroup($r.Category, $r.Category)
                [void]$lv.Groups.Add($g); $groups[$r.Category] = $g
            }
            $item = New-Object System.Windows.Forms.ListViewItem($r.Property)
            [void]$item.SubItems.Add($r.Value)
            $item.Group = $groups[$r.Category]
            [void]$lv.Items.Add($item)
        }
        $lv.EndUpdate()
        if (-not $script:UI.Hardware.IsAdmin) {
            Write-FPSLog 'WARN' 'Session non administrateur : l''application des optimisations est desactivee.'
        }
    }
}

# --------------------------------------------------------------------------
# Page : Analyse
# --------------------------------------------------------------------------

function Update-UIAnalysis {
    Invoke-UIAction 'Analyse en cours...' {
        if (-not $script:UI.Hardware) { $script:UI.Hardware = Get-FPSHardware }
        $a = Get-FPSAnalysis -Hardware $script:UI.Hardware
        $script:UI.Analysis = $a

        $t = New-Object System.Text.StringBuilder
        [void]$t.AppendLine('=== CONSEILS BIOS / MATERIEL (lecture seule) ===')
        foreach ($b in $a.BiosAdvice) {
            [void]$t.AppendLine(('  * {0} : {1}' -f $b.Topic, $b.State))
            [void]$t.AppendLine(('      -> {0}' -f $b.Advice))
            [void]$t.AppendLine(('      preuves : {0}' -f $b.Evidence))
        }
        [void]$t.AppendLine(''); [void]$t.AppendLine('=== MODE MSI (GPU / RESEAU) ===')
        foreach ($m in $a.MsiAudit) { [void]$t.AppendLine(('  - {0} : {1}' -f $m.Device, $m.Msi)) }
        [void]$t.AppendLine(''); [void]$t.AppendLine('=== ALIMENTATION ===')
        [void]$t.AppendLine(('  Plan actif : {0} | Demarrage rapide : {1}' -f $a.PowerInfo.ActivePlan, $a.PowerInfo.FastStartup))

        [void]$t.AppendLine(''); [void]$t.AppendLine('=== OVERLAYS DETECTES ===')
        if ($a.Overlays.Count -eq 0) { [void]$t.AppendLine('  Aucun overlay connu detecte.') }
        foreach ($o in $a.Overlays) { [void]$t.AppendLine(('  - {0}  [{1}]' -f $o.Overlay, $o.Processes)) }

        [void]$t.AppendLine(''); [void]$t.AppendLine('=== APPLICATIONS DE DEMARRAGE (lecture seule) ===')
        foreach ($s in $a.Startup) { [void]$t.AppendLine(('  [{0}] {1}  ({2})' -f $s.Status, $s.Name, $s.Location)) }

        [void]$t.AppendLine(''); [void]$t.AppendLine('=== MEMOIRE VIRTUELLE ===')
        $vm = $a.VirtualMem
        [void]$t.AppendLine(('  RAM {0} Go | gestion auto : {1} | alloue {2} Mo | utilise {3} Mo' -f $vm.RamGB, $vm.AutoManaged, $vm.AllocatedMB, $vm.CurrentUsageMB))
        [void]$t.AppendLine('  ' + $vm.Advice)

        [void]$t.AppendLine(''); [void]$t.AppendLine('=== HAGS / MPO ===')
        [void]$t.AppendLine('  HAGS : ' + $script:UI.Hardware.Hags.Text)
        [void]$t.AppendLine('  MPO  : ' + $script:UI.Hardware.Mpo)
        [void]$t.AppendLine('  ' + $a.MpoAdvice)

        [void]$t.AppendLine(''); [void]$t.AppendLine('=== NVIDIA - REGLAGES RECOMMANDES (informatif) ===')
        if ($a.Nvidia) {
            [void]$t.AppendLine(('  GPU : {0} - pilote {1}' -f $a.Nvidia.Gpu, $a.Nvidia.Driver))
            foreach ($r in $a.Nvidia.Rows) {
                [void]$t.AppendLine(('  * {0}' -f $r.Setting))
                [void]$t.AppendLine(('      -> {0}' -f $r.Recommended))
            }
        }
        else { [void]$t.AppendLine('  Aucun GPU NVIDIA detecte.') }

        $script:UI.AnalysisBox.Text = $t.ToString().Replace("`n", "`r`n").Replace("`r`r`n", "`r`n")
    }
}

function Save-UIAnalysis {
    if (-not $script:UI.Analysis) { Update-UIAnalysis }
    Invoke-UIAction 'Enregistrement du rapport NVIDIA...' {
        $path = Join-Path $script:FPS.ReportDir ("NVIDIA_Recommandations_{0}.txt" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
        $saved = Save-FPSNvidiaReport -Nvidia $script:UI.Analysis.Nvidia -Path $path
        if ($saved) {
            Write-FPSLog 'OK' ("Rapport NVIDIA : {0}" -f $saved)
            Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $saved)
        }
        else { [void][System.Windows.Forms.MessageBox]::Show('Aucun GPU NVIDIA detecte.', 'FPSBoost Ultimate', 'OK', 'Information') }
    }
}

# --------------------------------------------------------------------------
# Page : Optimisations
# --------------------------------------------------------------------------

function Get-UICheckedIds {
    $ids = @()
    foreach ($item in $script:UI.OptList.Items) { if ($item.Checked) { $ids += [string]$item.Tag } }
    return $ids
}

function Set-UIPreset {
    param([string]$Preset)
    $ids = @(Get-FPSPresetIds -Preset $Preset)
    foreach ($it in $script:UI.OptList.Items) { $it.Checked = ($ids -contains [string]$it.Tag) }
    Set-UIStatus ("Preset {0} : {1} optimisation(s)." -f $Preset, $ids.Count)
}

function Update-UIAudit {
    Invoke-UIAction 'Audit de l''etat actuel...' {
        $audit = @(Get-FPSAudit)
        foreach ($it in $script:UI.OptList.Items) {
            $row = $audit | Where-Object { $_.Id -eq [string]$it.Tag } | Select-Object -First 1
            if ($row) { $it.SubItems[2].Text = $row.Status }
        }
    }
}

function Invoke-UIGpuPreference {
    if (-not (Test-IsAdmin)) {
        [void][System.Windows.Forms.MessageBox]::Show('Les privileges administrateur sont requis.', 'FPSBoost Ultimate', 'OK', 'Warning'); return
    }
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = 'Choisissez l''executable du jeu'
    $dlg.Filter = 'Executable (*.exe)|*.exe'
    if ($dlg.ShowDialog() -ne 'OK') { return }
    $exe = $dlg.FileName
    $q = "Forcer le GPU hautes performances pour :`r`n$exe`r`n`r`n(Equivalent de Parametres > Affichage > Graphiques. Annulable via l'onglet Restauration.)"
    if ([System.Windows.Forms.MessageBox]::Show($q, 'Preference GPU', 'YesNo', 'Question') -ne 'Yes') { return }
    Invoke-UIAction 'Preference GPU...' {
        $session = Invoke-FPSGpuPreference -ExePath $exe -Preference 2
        [void][System.Windows.Forms.MessageBox]::Show("Preference GPU appliquee (session $session).", 'FPSBoost Ultimate', 'OK', 'Information')
    }
}

function Invoke-UIApply {
    param([bool]$DryRun)

    $ids = @(Get-UICheckedIds)
    if ($ids.Count -eq 0) {
        [void][System.Windows.Forms.MessageBox]::Show('Selectionnez au moins une optimisation.', 'FPSBoost Ultimate', 'OK', 'Information')
        return
    }
    if (-not $DryRun) {
        if (-not (Test-IsAdmin)) {
            [void][System.Windows.Forms.MessageBox]::Show('Les privileges administrateur sont requis. Relancez FPSBoost.ps1 en administrateur.', 'FPSBoost Ultimate', 'OK', 'Warning')
            return
        }
        $msg = "Appliquer {0} optimisation(s) ?`r`n`r`nUn point de restauration et une sauvegarde complete seront crees avant toute modification.`r`nVous pourrez tout annuler depuis l'onglet Restauration (ou Restore.ps1)." -f $ids.Count
        if ([System.Windows.Forms.MessageBox]::Show($msg, 'Confirmation', 'YesNo', 'Question') -ne 'Yes') { return }
    }

    Invoke-UIAction $(if ($DryRun) { 'Simulation...' } else { 'Application des optimisations...' }) {
        if (-not $DryRun -and -not $script:FPS.Snapshots.ContainsKey('Avant')) {
            Set-UIStatus 'Mesure "Avant" automatique...'
            $s = Get-FPSSnapshot -Label 'Avant' -Samples 3 -IntervalMs 700
            $script:UI.BenchBox.Text = (Format-FPSSnapshotText $s)
        }

        $result = $null
        try {
            $result = Invoke-FPSOptimization -OptionIds $ids -DryRun:$DryRun
        }
        catch {
            if ($_.Exception.Message -like 'RESTOREPOINT_FAILED*') {
                $q = "Le point de restauration n'a pas pu etre cree (Protection du systeme desactivee ?).`r`n`r`nContinuer quand meme ? Les sauvegardes du registre, des plans d'alimentation et des services restent actives et Restore.ps1 fonctionnera."
                if ([System.Windows.Forms.MessageBox]::Show($q, 'Point de restauration', 'YesNo', 'Warning') -eq 'Yes') {
                    $result = Invoke-FPSOptimization -OptionIds $ids -DryRun:$DryRun -AllowNoRestorePoint
                }
                else { Write-FPSLog 'WARN' 'Operation annulee par l''utilisateur.'; return }
            }
            else { throw }
        }

        if ($result) {
            $script:UI.LastManifest = $result.Manifest
            $txt = "{0} : {1} reussie(s), {2} en erreur.`r`nSession : {3}" -f $(if ($DryRun) { 'Simulation' } else { 'Optimisation' }), $result.Succeeded, $result.Failed, $result.Session
            if (-not $DryRun) { $txt += "`r`n`r`nUn redemarrage est recommande. Relancez ensuite la mesure 'Apres' (onglet Benchmark)." }
            [void][System.Windows.Forms.MessageBox]::Show($txt, 'FPSBoost Ultimate', 'OK', 'Information')
        }
    }
}

# --------------------------------------------------------------------------
# Page : Benchmark
# --------------------------------------------------------------------------

function Invoke-UIBenchmark {
    param([string]$Label)
    Invoke-UIAction ("Benchmark '{0}'..." -f $Label) {
        $snap = Get-FPSSnapshot -Label $Label -Samples 5 -IntervalMs 1000
        $text = ''
        foreach ($k in @('Avant', 'Apres')) {
            if ($script:FPS.Snapshots.ContainsKey($k)) { $text += (Format-FPSSnapshotText $script:FPS.Snapshots[$k]) + "`r`n`r`n" }
        }
        $script:UI.BenchBox.Text = $text
    }
}

function Invoke-UIReport {
    Invoke-UIAction 'Generation du rapport HTML...' {
        if (-not $script:UI.Hardware) { $script:UI.Hardware = Get-FPSHardware }
        if (-not $script:UI.Analysis) { $script:UI.Analysis = Get-FPSAnalysis -Hardware $script:UI.Hardware }
        $path = New-FPSHtmlReport `
            -Before $script:FPS.Snapshots['Avant'] -After $script:FPS.Snapshots['Apres'] `
            -Hardware $script:UI.Hardware -Analysis $script:UI.Analysis -Manifest $script:UI.LastManifest
        if ($script:UI.Analysis.Nvidia) {
            [void](Save-FPSNvidiaReport -Nvidia $script:UI.Analysis.Nvidia -Path ([System.IO.Path]::ChangeExtension($path, '.nvidia.txt')))
        }
        Start-Process -FilePath $path
    }
}

# --------------------------------------------------------------------------
# Page : Restauration
# --------------------------------------------------------------------------

function Update-UIRestoreList {
    $lv = $script:UI.RestoreList
    $lv.Items.Clear()
    foreach ($s in @(Get-FPSSessions)) {
        $item = New-Object System.Windows.Forms.ListViewItem($s.Name)
        [void]$item.SubItems.Add(([datetime]$s.Created).ToString('dd/MM/yyyy HH:mm'))
        [void]$item.SubItems.Add([string]$s.Entries)
        $status = if ($s.DryRun) { 'Simulation' } elseif ($s.Restored) { 'Restauree' } else { 'Appliquee' }
        [void]$item.SubItems.Add($status)
        $item.Tag = $s.Path
        if ($status -eq 'Restauree') { $item.ForeColor = $script:Theme.Muted }
        [void]$lv.Items.Add($item)
    }
}

function Update-UINetwork {
    Invoke-UIAction 'Analyse reseau...' {
        $n = Get-FPSNetworkInfo
        $script:UI.Network = $n
        $t = New-Object System.Text.StringBuilder
        [void]$t.AppendLine('=== CARTES CONNECTEES ===')
        foreach ($a in $n.Adapters) { [void]$t.AppendLine(('  - {0} [{1}] {2} - {3}' -f $a.Name, $a.Medium, $a.LinkSpeed, $a.Description)) }
        [void]$t.AppendLine(('  Passerelle : {0} | DNS : {1}' -f $n.Gateway, ($n.Dns -join ', ')))
        if ($n.Wifi) { [void]$t.AppendLine(('  Wi-Fi : {0} | bande {1} | canal {2} | signal {3}' -f $n.Wifi.Radio, $n.Wifi.Band, $n.Wifi.Channel, $n.Wifi.Signal)) }
        [void]$t.AppendLine(''); [void]$t.AppendLine('=== CONSEILS ===')
        foreach ($a in $n.Advice) { [void]$t.AppendLine('  * ' + $a) }
        [void]$t.AppendLine(''); [void]$t.AppendLine('=== REGLAGES AVANCES DES CARTES (lecture seule) ===')
        foreach ($r in $n.Advanced) { [void]$t.AppendLine(('  - {0} / {1} = {2}   [{3}]' -f $r.Adapter, $r.Setting, $r.Value, $r.Note)) }
        [void]$t.AppendLine(''); [void]$t.AppendLine('=== TCP / REGLAGES LEGACY ===')
        foreach ($r in $n.Tcp) { [void]$t.AppendLine(('  - {0} : {1}  ->  {2}' -f $r.Item, $r.Value, $r.Verdict)) }
        [void]$t.AppendLine(''); [void]$t.AppendLine('=== TWEAKS POPULAIRES NON APPLIQUES (et pourquoi) ===')
        foreach ($r in $n.NotApplied) { [void]$t.AppendLine(('  x {0}' -f $r.Tweak)); [void]$t.AppendLine(('      {0}' -f $r.Reason)) }
        $script:UI.NetBox.Text = $t.ToString()
    }
}

function Invoke-UINetTest {
    param([string]$Label)
    Invoke-UIAction ("Test de latence '{0}'..." -f $Label) {
        $target = $script:UI.NetHost.Text.Trim()
        $r = Test-FPSNetworkQuality -Target $target
        $script:FPS.NetResults[$Label] = $r
        $text = ''
        foreach ($k in @('Avant', 'Apres')) {
            if ($script:FPS.NetResults.ContainsKey($k)) { $text += (Format-FPSNetQualityText $script:FPS.NetResults[$k] $k) + "`r`n`r`n" }
        }
        $script:UI.NetBox.Text = $text
    }
}

function Update-UIGames {
    Invoke-UIAction 'Detection des jeux...' {
        $installs = Get-FPSGameInstalls -Refresh
        $lv = $script:UI.GameList
        $lv.BeginUpdate()
        $lv.Items.Clear()
        foreach ($g in (Get-FPSGameCatalog)) {
            $inst = $installs[$g.Id]
            $item = New-Object System.Windows.Forms.ListViewItem($g.Name)
            if ($inst.Installed) {
                $st = Get-FPSGameStatus -Game $g -Install $inst
                [void]$item.SubItems.Add('Oui')
                [void]$item.SubItems.Add($st.Gpu)
                [void]$item.SubItems.Add($st.Config)
                $item.Checked = $true
            }
            else {
                [void]$item.SubItems.Add('Non detecte')
                [void]$item.SubItems.Add('-')
                [void]$item.SubItems.Add('-')
                $item.ForeColor = $script:Theme.Muted
            }
            $item.Tag = $g.Id
            [void]$lv.Items.Add($item)
        }
        $lv.EndUpdate()
        if ($lv.Items.Count -gt 0) { $lv.Items[0].Selected = $true }
    }
}

function Show-UIGameDetail {
    $lv = $script:UI.GameList
    $dv = $script:UI.GameDetail
    $dv.BeginUpdate()
    $dv.Items.Clear()
    $dv.Groups.Clear()
    if ($lv.SelectedItems.Count -gt 0) {
        $g = Get-FPSGameById -Id ([string]$lv.SelectedItems[0].Tag)
        if ($g) {
            $script:UI.GameDetailTitle.Text = ('{0} - {1}' -f $g.Name, $g.Genre)
            foreach ($r in (Get-FPSGameDetailRows -Game $g)) {
                $grp = $null
                foreach ($x in $dv.Groups) { if ($x.Name -eq $r.Group) { $grp = $x } }
                if (-not $grp) { $grp = New-Object System.Windows.Forms.ListViewGroup($r.Group, $r.Group); [void]$dv.Groups.Add($grp) }
                $item = New-Object System.Windows.Forms.ListViewItem($r.Name)
                [void]$item.SubItems.Add($r.Value)
                [void]$item.SubItems.Add($r.Source)
                [void]$item.SubItems.Add($r.Why)
                $item.Group = $grp
                if ($r.Group -eq 'Attention') { $item.ForeColor = $script:Theme.Danger }
                elseif ($r.Source -eq 'Communaute') { $item.ForeColor = $script:Theme.Muted }
                [void]$dv.Items.Add($item)
            }
        }
    }
    $dv.EndUpdate()
}

function Get-UICheckedGameIds {
    $ids = @()
    foreach ($it in $script:UI.GameList.CheckedItems) {
        $inst = $script:FPSGameInstalls[[string]$it.Tag]
        if ($inst -and $inst.Installed) { $ids += [string]$it.Tag }
    }
    return $ids
}

function Invoke-UIGamesApply {
    param([bool]$DryRun)

    $ids = @(Get-UICheckedGameIds)
    if ($ids.Count -eq 0) {
        [void][System.Windows.Forms.MessageBox]::Show('Cochez au moins un jeu detecte.', 'FPSBoost Ultimate', 'OK', 'Information'); return
    }
    $gpu = $script:UI.ChkGpu.Checked; $fso = $script:UI.ChkFso.Checked
    $cfg = $script:UI.ChkCfg.Checked; $cache = $script:UI.ChkCache.Checked
    if (-not ($gpu -or $fso -or $cfg -or $cache)) {
        [void][System.Windows.Forms.MessageBox]::Show('Cochez au moins une action.', 'FPSBoost Ultimate', 'OK', 'Information'); return
    }
    if (-not $DryRun) {
        if (-not (Test-IsAdmin)) {
            [void][System.Windows.Forms.MessageBox]::Show('Les privileges administrateur sont requis. Relancez FPSBoost.ps1 en administrateur.', 'FPSBoost Ultimate', 'OK', 'Warning'); return
        }
        $q = "Appliquer les actions choisies a {0} jeu(x) ?`r`n`r`nChaque changement est sauvegarde et annulable depuis l'onglet Restauration (le vidage de cache FiveM est definitif mais sans risque)." -f $ids.Count
        if ([System.Windows.Forms.MessageBox]::Show($q, 'Confirmation', 'YesNo', 'Question') -ne 'Yes') { return }
    }
    Invoke-UIAction $(if ($DryRun) { 'Simulation jeux...' } else { 'Optimisation des jeux...' }) {
        $session = Invoke-FPSGameOptimize -GameId $ids -GpuPref:$gpu -DisableFso:$fso -WriteConfig:$cfg -CleanCache:$cache -DryRun:$DryRun
        $msg = if ($DryRun) { 'Simulation terminee (aucun changement). Voir le journal.' } else { "Optimisation terminee (session $session). Annulable via l'onglet Restauration." }
        [void][System.Windows.Forms.MessageBox]::Show($msg, 'FPSBoost Ultimate', 'OK', 'Information')
    }
    if (-not $DryRun) { Update-UIGames }
}

function Invoke-UIGameCopyLaunch {
    if ($script:UI.GameList.SelectedItems.Count -eq 0) { return }
    $g = Get-FPSGameById -Id ([string]$script:UI.GameList.SelectedItems[0].Tag)
    if (-not $g.Launch) {
        [void][System.Windows.Forms.MessageBox]::Show("Ce jeu n'a pas d'option de lancement conseillee (voir les reglages en jeu).", 'FPSBoost Ultimate', 'OK', 'Information'); return
    }
    [System.Windows.Forms.Clipboard]::SetText($g.Launch.Text)
    [void][System.Windows.Forms.MessageBox]::Show(("Copie dans le presse-papiers :`r`n{0}`r`n`r`nA coller dans : {1}" -f $g.Launch.Text, $g.Launch.Where), 'FPSBoost Ultimate', 'OK', 'Information')
}

function Invoke-UIGameOpenFolder {
    if ($script:UI.GameList.SelectedItems.Count -eq 0) { return }
    $inst = $script:FPSGameInstalls[[string]$script:UI.GameList.SelectedItems[0].Tag]
    if ($inst -and $inst.Dir -and (Test-Path -LiteralPath $inst.Dir)) { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $inst.Dir) }
}

function Invoke-UIRestore {
    param([bool]$All)

    if (-not (Test-IsAdmin)) {
        [void][System.Windows.Forms.MessageBox]::Show('Les privileges administrateur sont requis.', 'FPSBoost Ultimate', 'OK', 'Warning'); return
    }
    $name = $null
    if (-not $All) {
        if ($script:UI.RestoreList.SelectedItems.Count -eq 0) {
            [void][System.Windows.Forms.MessageBox]::Show('Selectionnez une session.', 'FPSBoost Ultimate', 'OK', 'Information'); return
        }
        $name = $script:UI.RestoreList.SelectedItems[0].Tag
    }
    $q = if ($All) { 'Restaurer TOUTES les sessions non restaurees (de la plus recente a la plus ancienne) ?' } else { 'Restaurer la session selectionnee ?' }
    if ([System.Windows.Forms.MessageBox]::Show($q, 'Restauration', 'YesNo', 'Question') -ne 'Yes') { return }

    Invoke-UIAction 'Restauration...' {
        $res = @(Invoke-FPSRestore -Name $name -All:$All)
        $fail = 0; foreach ($r in $res) { $fail += $r.Failed }
        $msg = if ($fail -eq 0) { 'Restauration terminee. Un redemarrage est recommande.' } else { "Restauration terminee avec $fail erreur(s) : consultez le journal." }
        [void][System.Windows.Forms.MessageBox]::Show($msg, 'FPSBoost Ultimate', 'OK', 'Information')
        Update-UIRestoreList
    }
}

# --------------------------------------------------------------------------
# Fenetre principale
# --------------------------------------------------------------------------

function Show-FPSMainForm {
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $T = $script:Theme

    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'FPSBoost Ultimate'
    $form.Size = New-Object System.Drawing.Size(1120, 740)
    $form.MinimumSize = New-Object System.Drawing.Size(900, 600)
    $form.StartPosition = 'CenterScreen'
    $form.BackColor = $T.Back
    $form.ForeColor = $T.Text
    $form.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    $script:UI.Form = $form
    $script:UI.ActionButtons = New-Object System.Collections.ArrayList
    $script:UI.NavButtons = New-Object System.Collections.ArrayList
    $script:UI.NavMap = @{}
    $script:UI.Pages = @{}
    $script:UI.Hardware = $null
    $script:UI.Analysis = $null
    $script:UI.LastManifest = $null

    # Mise en page principale : [sidebar | contenu] / [sidebar | statut]
    $root = New-Object System.Windows.Forms.TableLayoutPanel
    $root.Dock = 'Fill'
    $root.ColumnCount = 2
    $root.RowCount = 2
    [void]$root.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute', 210)))
    [void]$root.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
    [void]$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
    [void]$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 38)))
    $root.Margin = New-Object System.Windows.Forms.Padding(0)
    $root.Padding = New-Object System.Windows.Forms.Padding(0)

    # Sidebar
    $side = New-Object System.Windows.Forms.FlowLayoutPanel
    $side.Dock = 'Fill'
    $side.BackColor = $T.Side
    $side.FlowDirection = 'TopDown'
    $side.WrapContents = $false
    $side.Padding = New-Object System.Windows.Forms.Padding(0, 14, 0, 0)

    $logo = New-Object System.Windows.Forms.Label
    $logo.Text = "FPSBoost`r`nULTIMATE"
    $logo.AutoSize = $false
    $logo.Width = 210; $logo.Height = 70
    $logo.TextAlign = 'MiddleCenter'
    $logo.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 15)
    $logo.ForeColor = $T.Accent
    $side.Controls.Add($logo)

    $navItems = @(
        @('Hardware', 'Materiel'), @('Analysis', 'Analyse'), @('Optimize', 'Optimisations'),
        @('Bench', 'Benchmark'), @('Network', 'Reseau'), @('Games', 'Jeux'), @('Restore', 'Restauration'), @('Log', 'Journal')
    )
    foreach ($n in $navItems) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = '   ' + $n[1]
        $b.TextAlign = 'MiddleLeft'
        $b.Width = 210; $b.Height = 44
        $b.FlatStyle = 'Flat'
        $b.FlatAppearance.BorderSize = 0
        $b.BackColor = $T.Side
        $b.ForeColor = $T.Text
        $b.Font = New-Object System.Drawing.Font('Segoe UI', 10.5)
        $b.Margin = New-Object System.Windows.Forms.Padding(0)
        $b.Cursor = [System.Windows.Forms.Cursors]::Hand
        $b.Tag = $n[0]
        $b.Add_Click({ param($s, $e) Show-UIPage ([string]$s.Tag) })
        $side.Controls.Add($b)
        [void]$script:UI.NavButtons.Add($b)
        $script:UI.NavMap[$n[0]] = $b
    }

    # Zone de contenu + barre de statut
    $content = New-Object System.Windows.Forms.Panel
    $content.Dock = 'Fill'
    $content.BackColor = $T.Back

    $statusBar = New-Object System.Windows.Forms.TableLayoutPanel
    $statusBar.Dock = 'Fill'
    $statusBar.BackColor = $T.Side
    $statusBar.ColumnCount = 2
    $statusBar.RowCount = 1
    [void]$statusBar.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
    [void]$statusBar.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute', 220)))
    $status = New-Object System.Windows.Forms.Label
    $status.Dock = 'Fill'; $status.TextAlign = 'MiddleLeft'; $status.ForeColor = $T.Muted
    $status.Text = 'Pret.'
    $status.Padding = New-Object System.Windows.Forms.Padding(14, 0, 0, 0)
    $progress = New-Object System.Windows.Forms.ProgressBar
    $progress.Dock = 'Fill'
    $progress.Margin = New-Object System.Windows.Forms.Padding(8, 10, 12, 10)
    $progress.MarqueeAnimationSpeed = 30
    $statusBar.Controls.Add($status, 0, 0)
    $statusBar.Controls.Add($progress, 1, 0)
    $script:UI.Status = $status
    $script:UI.Progress = $progress

    $root.Controls.Add($side, 0, 0)
    $root.SetRowSpan($side, 2)
    $root.Controls.Add($content, 1, 0)
    $root.Controls.Add($statusBar, 1, 1)
    $form.Controls.Add($root)

    # ---------------- Page Materiel
    $p = New-UIPage 'Materiel et systeme' 'Detection automatique (lecture seule) : CPU, GPU, RAM, stockage, Windows, BIOS, HAGS, Game Mode, Resizable BAR, EXPO/XMP.'
    $lv = New-UIListView -Columns @('Propriete', 'Valeur') -Widths @(300, 650)
    $script:UI.HwList = $lv
    Set-UIMain $p $lv
    $btn = New-UIButton 'Actualiser' 170 $true
    $btn.Add_Click({ Update-UIHardware })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $script:UI.Pages['Hardware'] = $p.Page; $content.Controls.Add($p.Page)

    # ---------------- Page Analyse
    $p = New-UIPage 'Analyse' 'Overlays, demarrage, memoire virtuelle, HAGS/MPO et reglages NVIDIA recommandes - aucune modification.'
    $tb = New-UITextBox
    $script:UI.AnalysisBox = $tb
    Set-UIMain $p $tb
    $btn = New-UIButton 'Lancer l''analyse' 170 $true
    $btn.Add_Click({ Update-UIAnalysis })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'Enregistrer rapport NVIDIA' 220
    $btn.Add_Click({ Save-UIAnalysis })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $script:UI.Pages['Analysis'] = $p.Page; $content.Controls.Add($p.Page)

    # ---------------- Page Optimisations
    $p = New-UIPage 'Optimisations' 'Cochez les optimisations. Tout est sauvegarde avant modification et annulable. Defender, Windows Update, BCDEdit et HPET/TSC ne sont jamais touches.'
    $lv = New-UIListView -Columns @('Optimisation', 'Preuve', 'Etat actuel', 'Description') -Widths @(270, 100, 100, 620) -Checks $true
    foreach ($opt in (Get-FPSCatalog)) {
        $grp = $null
        foreach ($g in $lv.Groups) { if ($g.Name -eq $opt.Category) { $grp = $g } }
        if (-not $grp) { $grp = New-Object System.Windows.Forms.ListViewGroup($opt.Category, $opt.Category); [void]$lv.Groups.Add($grp) }
        $item = New-Object System.Windows.Forms.ListViewItem($opt.Name)
        [void]$item.SubItems.Add($opt.Evidence)
        [void]$item.SubItems.Add('-')
        [void]$item.SubItems.Add($opt.Description)
        $item.ForeColor = switch ($opt.Evidence) { 'Documente' { $T.Text } 'Experimental' { $T.Danger } default { $T.Muted } }
        $item.Tag = $opt.Id
        $item.Checked = [bool]$opt.Default
        $item.Group = $grp
        [void]$lv.Items.Add($item)
    }
    $script:UI.OptList = $lv
    Set-UIMain $p $lv

    $btn = New-UIButton 'Appliquer' 150 $true
    $btn.Add_Click({ Invoke-UIApply $false })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'Simuler (aucun changement)' 220
    $btn.Add_Click({ Invoke-UIApply $true })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'Recommandees' 140
    $btn.Add_Click({ foreach ($it in $script:UI.OptList.Items) { $id = $it.Tag; $it.Checked = [bool](@(Get-FPSCatalog | Where-Object { $_.Id -eq $id })[0].Default) } })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    foreach ($preset in @('Safe', 'Standard', 'Max')) {
        $btn = New-UIButton ("Preset " + $preset) 120
        $btn.Tag = $preset
        $btn.Add_Click({ param($s, $e) Set-UIPreset ([string]$s.Tag) })
        $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    }
    $btn = New-UIButton 'Auditer l''etat' 140
    $btn.Add_Click({ Update-UIAudit })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'GPU d''un jeu...' 140
    $btn.Add_Click({ Invoke-UIGpuPreference })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $script:UI.Pages['Optimize'] = $p.Page; $content.Controls.Add($p.Page)

    # ---------------- Page Benchmark
    $p = New-UIPage 'Benchmark' 'Mesurez avant puis apres optimisation (idealement apres redemarrage) et generez le rapport HTML.'
    $tb = New-UITextBox
    $tb.Text = 'Aucune mesure. Cliquez sur "Mesure AVANT".'
    $script:UI.BenchBox = $tb
    Set-UIMain $p $tb
    $btn = New-UIButton 'Mesure AVANT' 160 $true
    $btn.Add_Click({ Invoke-UIBenchmark 'Avant' })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'Mesure APRES' 160 $true
    $btn.Add_Click({ Invoke-UIBenchmark 'Apres' })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'Rapport HTML' 160
    $btn.Add_Click({ Invoke-UIReport })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'Dossier Reports' 160
    $btn.Add_Click({ Start-Process explorer.exe -ArgumentList ('"{0}"' -f $script:FPS.ReportDir) })
    $p.Buttons.Controls.Add($btn)
    $script:UI.Pages['Bench'] = $p.Page; $content.Controls.Add($p.Page)

    # ---------------- Page Reseau
    $p = New-UIPage 'Reseau (Ethernet / Wi-Fi)' 'Diagnostic local (ping de la passerelle, aucun acces Internet). Hote optionnel : saisissez par exemple l''IP d''un serveur de jeu.'
    $tb = New-UITextBox
    $tb.Text = 'Cliquez sur "Analyser le reseau" puis "Test de latence".'
    $script:UI.NetBox = $tb
    Set-UIMain $p $tb
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = 'Hote (optionnel) :'; $lbl.AutoSize = $true; $lbl.ForeColor = $T.Muted
    $lbl.Margin = New-Object System.Windows.Forms.Padding(0, 9, 6, 0)
    $p.Buttons.Controls.Add($lbl)
    $hostBox = New-Object System.Windows.Forms.TextBox
    $hostBox.Width = 150; $hostBox.BackColor = $T.Panel; $hostBox.ForeColor = $T.Text; $hostBox.BorderStyle = 'FixedSingle'
    $hostBox.Margin = New-Object System.Windows.Forms.Padding(0, 7, 12, 0)
    $script:UI.NetHost = $hostBox
    $p.Buttons.Controls.Add($hostBox)
    $btn = New-UIButton 'Analyser le reseau' 170 $true
    $btn.Add_Click({ Update-UINetwork })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    foreach ($lab in @('Avant', 'Apres')) {
        $btn = New-UIButton ("Test latence " + $lab.ToUpper()) 190
        $btn.Tag = $lab
        $btn.Add_Click({ param($s, $e) Invoke-UINetTest ([string]$s.Tag) })
        $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    }
    $script:UI.Pages['Network'] = $p.Page; $content.Controls.Add($p.Page)

    # ---------------- Page Jeux
    $p = New-UIPage 'Jeux competitifs' 'Cochez les jeux a optimiser (cote Windows), cliquez un jeu pour voir ses reglages conseilles. Les reglages en jeu se font dans le jeu : l''outil les liste, avec leur source.'
    $split = New-Object System.Windows.Forms.TableLayoutPanel
    $split.ColumnCount = 2; $split.RowCount = 1
    [void]$split.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute', 400)))
    [void]$split.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
    [void]$split.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
    $gl = New-UIListView -Columns @('Jeu', 'Detecte', 'GPU', 'autoexec') -Widths @(170, 80, 70, 70) -Checks $true
    $gl.MultiSelect = $false
    $gl.Dock = 'Fill'
    $gl.Add_SelectedIndexChanged({ Show-UIGameDetail })
    $script:UI.GameList = $gl
    $right = New-Object System.Windows.Forms.TableLayoutPanel
    $right.Dock = 'Fill'; $right.ColumnCount = 1; $right.RowCount = 2
    [void]$right.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
    [void]$right.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
    $dt = New-Object System.Windows.Forms.Label
    $dt.AutoSize = $true; $dt.ForeColor = $T.Accent; $dt.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 11)
    $dt.Margin = New-Object System.Windows.Forms.Padding(8, 0, 0, 6); $dt.Text = 'Selectionnez un jeu'
    $script:UI.GameDetailTitle = $dt
    $dv = New-UIListView -Columns @('Reglage', 'Valeur conseillee', 'Source', 'Pourquoi') -Widths @(250, 290, 90, 520)
    $dv.Dock = 'Fill'
    $script:UI.GameDetail = $dv
    $right.Controls.Add($dt, 0, 0)
    $right.Controls.Add($dv, 0, 1)
    $split.Controls.Add($gl, 0, 0)
    $split.Controls.Add($right, 1, 0)
    Set-UIMain $p $split

    foreach ($def in @(@('ChkGpu', 'GPU hautes perf.', $true), @('ChkCfg', 'autoexec.cfg', $true), @('ChkFso', 'Plein ecran (peu prouve)', $false), @('ChkCache', 'Cache FiveM', $false))) {
        $cb = New-Object System.Windows.Forms.CheckBox
        $cb.Text = $def[1]; $cb.Checked = $def[2]; $cb.AutoSize = $true
        $cb.ForeColor = $T.Text; $cb.Margin = New-Object System.Windows.Forms.Padding(0, 9, 12, 0)
        $script:UI[$def[0]] = $cb
        $p.Buttons.Controls.Add($cb)
    }
    $btn = New-UIButton 'Optimiser' 120 $true
    $btn.Add_Click({ Invoke-UIGamesApply $false })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'Simuler' 100
    $btn.Add_Click({ Invoke-UIGamesApply $true })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'Detecter' 100
    $btn.Add_Click({ Update-UIGames })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'Copier lancement' 150
    $btn.Add_Click({ Invoke-UIGameCopyLaunch })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'Dossier du jeu' 130
    $btn.Add_Click({ Invoke-UIGameOpenFolder })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'Guide (TXT)' 120
    $btn.Add_Click({ Invoke-UIAction 'Guide des jeux...' { $f = Save-FPSGameGuide; Start-Process notepad.exe -ArgumentList ('"{0}"' -f $f) } })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $script:UI.Pages['Games'] = $p.Page; $content.Controls.Add($p.Page)

    # ---------------- Page Restauration
    $p = New-UIPage 'Restauration' 'Annule les modifications a partir des sauvegardes (registre, plans d''alimentation, services).'
    $lv = New-UIListView -Columns @('Session', 'Date', 'Modifications', 'Etat') -Widths @(260, 180, 130, 140)
    $script:UI.RestoreList = $lv
    Set-UIMain $p $lv
    $btn = New-UIButton 'Restaurer la selection' 200 $true
    $btn.Add_Click({ Invoke-UIRestore $false })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'Tout restaurer' 150
    $btn.Add_Click({ Invoke-UIRestore $true })
    $p.Buttons.Controls.Add($btn); [void]$script:UI.ActionButtons.Add($btn)
    $btn = New-UIButton 'Restauration du systeme' 200
    $btn.Add_Click({ Start-Process rstrui.exe })
    $p.Buttons.Controls.Add($btn)
    $btn = New-UIButton 'Dossier Backup' 150
    $btn.Add_Click({ Start-Process explorer.exe -ArgumentList ('"{0}"' -f $script:FPS.BackupDir) })
    $p.Buttons.Controls.Add($btn)
    $script:UI.Pages['Restore'] = $p.Page; $content.Controls.Add($p.Page)

    # ---------------- Page Journal
    $p = New-UIPage 'Journal' 'Journal complet de la session (egalement ecrit dans le dossier Logs).'
    $tb = New-UITextBox
    $script:UI.LogBox = $tb
    Set-UIMain $p $tb
    $btn = New-UIButton 'Ouvrir le fichier' 160
    $btn.Add_Click({ if ($script:FPS.LogFile) { Start-Process notepad.exe -ArgumentList ('"{0}"' -f $script:FPS.LogFile) } })
    $p.Buttons.Controls.Add($btn)
    $btn = New-UIButton 'Dossier Logs' 150
    $btn.Add_Click({ Start-Process explorer.exe -ArgumentList ('"{0}"' -f $script:FPS.LogDir) })
    $p.Buttons.Controls.Add($btn)
    $script:UI.Pages['Log'] = $p.Page; $content.Controls.Add($p.Page)

    # Relais du journal et de la pompe de messages
    $script:FPS.LogSink = { param($level, $line) $script:UI.LogBox.AppendText($line + "`r`n") }
    $script:FPS.Pump    = { [System.Windows.Forms.Application]::DoEvents() }

    $form.Add_Shown({
        Show-UIPage 'Hardware'
        if (-not (Test-IsAdmin)) {
            [void][System.Windows.Forms.MessageBox]::Show("Session NON administrateur : l'analyse est possible, mais l'application des optimisations est bloquee.`r`nRelancez FPSBoost.ps1 en tant qu'administrateur.", 'FPSBoost Ultimate', 'OK', 'Warning')
        }
        Update-UIHardware
    })
    $form.Add_FormClosed({ $script:FPS.LogSink = $null; $script:FPS.Pump = $null })

    Show-UIPage 'Hardware'
    [void]$form.ShowDialog()
}
