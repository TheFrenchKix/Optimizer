<#
.SYNOPSIS
    Network.ps1 - Diagnostic et optimisations reseau (Ethernet / Wi-Fi) pour le jeu en ligne.

.DESCRIPTION
    Principes (issus de la recherche, voir "Sources" du rapport) :
      * Ce qu'un PC controle pour la "hit registration" : ping, GIGUE et PERTE de paquets.
        Le tick rate est fixe par le serveur et ne se regle pas cote client.
      * Le diagnostic est LOCAL par defaut (ping de la passerelle) : aucun acces Internet.
        Un hote supplementaire (ex. IP d'un serveur de jeu) n'est teste que si l'utilisateur le saisit.
      * Seules des options documentees / raisonnables sont proposees, toutes reversibles.
      * Les "tweaks reseau" classiques sans preuve (ou contredits par des mesures) sont
        listes dans $script:NetNotApplied avec la raison, et ne sont JAMAIS appliques.
#>

$script:NetWifiSubGroup     = '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1'   # Parametres de carte sans fil
$script:NetWifiPowerSetting = '12bbebe6-58d6-4636-95bb-3217ef867c1a'   # Mode d'economie d'energie (0 = performances maximales)

# Tweaks populaires volontairement NON appliques.
$script:NetNotApplied = @(
    [pscustomobject]@{ Tweak = 'TcpAckFrequency / TCPNoDelay (desactiver Nagle)'; Reason = 'Ne concerne que le TCP ; les jeux de tir/competitifs utilisent surtout UDP (jamais soumis a Nagle). Gain non mesure, effet negatif possible sur les transferts de fichiers.'; Source = 'Microsoft KB 328890 ; SpeedGuide ; analyses du protocole' },
    [pscustomobject]@{ Tweak = 'NetworkThrottlingIndex = 0xFFFFFFFF'; Reason = 'Mesure xperf : la latence DPC de NDIS.sys augmente nettement quand on le desactive.'; Source = 'djdallmann/GamingPCSetup (NETWORK)' },
    [pscustomobject]@{ Tweak = 'Liberer les "20 % de bande passante reservee" (QoS)'; Reason = 'Placebo : c''est un plafond de reservation pour les applications QoS ; la part non utilisee reste disponible pour tout le monde.'; Source = 'Microsoft (QoS) ; Raymond Chen, The Old New Thing' },
    [pscustomobject]@{ Tweak = 'Desactiver l''auto-tuning TCP'; Reason = 'Microsoft ne le propose que comme TEST de diagnostic puis retour a "normal" : le desactiver bride le debit.'; Source = 'Microsoft Q&A / blog NetGeeks' },
    [pscustomobject]@{ Tweak = 'Changer de DNS "pour baisser le ping"'; Reason = 'Le DNS n''intervient qu''a la resolution du nom, pas pendant la partie : aucun effet sur le ping en jeu (au mieux, connexion/matchmaking initial).'; Source = 'Guides DNS gaming (consensus)' },
    [pscustomobject]@{ Tweak = 'Desactiver LSO / offloads / RSS'; Reason = 'Microsoft recommande de laisser les offloads actives ; aucun benchmark n''etablit un gain de ping.'; Source = 'Microsoft Learn - Performance Tuning Network Adapters' },
    [pscustomobject]@{ Tweak = 'Routeur "gaming" / bufferbloat'; Reason = 'Hors PC : le vrai levier sous charge est la gestion de file (SQM : Cake / fq_codel) sur le routeur, avec une limite sous le debit reel.'; Source = 'OpenWrt SQM ; RTINGS (un routeur gaming n''ameliore pas le ping)' }
)

# --------------------------------------------------------------------------
# Detection
# --------------------------------------------------------------------------

function Get-FPSAdapterMedium {
    param($Adapter)
    if ($Adapter.PhysicalMediaType -match '802\.11') { return 'Wi-Fi' }
    if ($Adapter.PhysicalMediaType -match '802\.3|Ethernet') { return 'Ethernet' }
    return 'Autre'
}

function Get-FPSActiveAdapters {
    <# Cartes physiques connectees (hors virtuelles / VPN). #>
    $list = @()
    try {
        foreach ($a in @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' })) {
            $m = Get-FPSAdapterMedium -Adapter $a
            if ($m -eq 'Autre') { continue }
            $list += [pscustomobject]@{
                Name = $a.Name; Description = $a.InterfaceDescription; Medium = $m
                LinkSpeed = $a.LinkSpeed; IfIndex = $a.ifIndex
                Driver = $a.DriverVersionString; DriverDate = ([string]$a.DriverDate -replace ' .*$', '')
            }
        }
    } catch { }
    return $list
}

function Get-FPSDefaultRoute {
    <# Interface et passerelle par defaut (route la moins couteuse). #>
    try {
        $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
            Sort-Object { $_.RouteMetric + (Get-NetIPInterface -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).InterfaceMetric } |
            Select-Object -First 1
        if ($route) {
            $dns = @()
            try { $dns = @((Get-DnsClientServerAddress -InterfaceIndex $route.ifIndex -AddressFamily IPv4 -ErrorAction Stop).ServerAddresses) } catch { }
            return [pscustomobject]@{ IfIndex = $route.ifIndex; Gateway = $route.NextHop; Dns = $dns }
        }
    } catch { }
    return $null
}

function Get-FPSWifiInfo {
    <# Infos radio du Wi-Fi (sans SSID/BSSID/adresses). Sortie netsh localisee : motifs FR + EN. #>
    $out = ''
    try { $out = (& netsh.exe wlan show interfaces 2>$null | Out-String) } catch { return $null }
    if ($out -notmatch '(?m)^\s*Signal\s*:') { return $null }

    function Get-Field([string]$pattern) {
        $m = [regex]::Match($out, "(?m)^\s*(?:$pattern)[^:\r\n]*:\s*(.+?)\s*$")
        if ($m.Success) { return $m.Groups[1].Value }
        return ''
    }
    return [pscustomobject]@{
        Radio   = Get-Field 'Radio type|Type de radio'
        Band    = Get-Field 'Band|Bande'
        Channel = Get-Field 'Channel|Canal'
        Signal  = Get-Field 'Signal'
        RxRate  = Get-Field 'Receive rate|Vitesse de r\W*ception|R\W*ception'
        TxRate  = Get-Field 'Transmit rate|Vitesse de transmission|Transmission'
    }
}

function Get-FPSNetAdvancedAudit {
    <# Reglages avances des cartes actives, avec recommandation (lecture seule). #>
    $notes = @{
        '*EEE'                = 'Off conseille (guides Intel/Dell : stabilite ; gain de latence non mesure)'
        'EnableGreenEthernet' = 'Off conseille (equivalent EEE)'
        '*InterruptModeration'= 'Compromis latence/CPU : Off = latence minimale mais CPU +, "Medium" suffit souvent (GamingPCSetup)'
        '*FlowControl'        = 'Off optionnel (Intel) : utile seulement si routeur/switch le gere'
        '*LsoV2IPv4'          = 'Laisser actif (Microsoft)'
        '*LsoV2IPv6'          = 'Laisser actif (Microsoft)'
        '*RSS'                = 'Laisser actif (Microsoft)'
        'ULPMode'             = 'Ultra Low Power : Off conseille (Intel)'
    }
    $rows = @()
    foreach ($a in @(Get-FPSActiveAdapters)) {
        try {
            foreach ($p in @(Get-NetAdapterAdvancedProperty -Name $a.Name -ErrorAction Stop)) {
                $kw = [string]$p.RegistryKeyword
                if ($notes.ContainsKey($kw) -or $p.DisplayName -match 'Roam|Power Sav|conomie') {
                    $rows += [pscustomobject]@{
                        Adapter = $a.Name; Setting = $p.DisplayName; Value = [string]$p.DisplayValue
                        Keyword = $kw; Note = $(if ($notes.ContainsKey($kw)) { $notes[$kw] } else { 'A tester : mode "performances maximales" pour le jeu' })
                    }
                }
            }
        } catch { }
    }
    return $rows
}

function Get-FPSNetTcpAudit {
    <# Parametres TCP globaux et reglages "legacy" modifies par d'autres outils (lecture seule). #>
    $rows = @()
    try {
        $t = Get-NetTCPSetting -SettingName 'Internet' -ErrorAction Stop
        $at = [string]$t.AutoTuningLevelLocal
        $rows += [pscustomobject]@{ Item = 'Auto-tuning TCP'; Value = $at; Verdict = $(if ($at -eq 'Normal') { 'OK (defaut Windows)' } else { 'ATTENTION : restaurer "Normal" (Microsoft ne conseille pas de le desactiver durablement)' }) }
        $ecn = [string]$t.EcnCapability
        $rows += [pscustomobject]@{ Item = 'ECN'; Value = $ecn; Verdict = $(if ($ecn -eq 'Disabled') { 'OK (defaut Windows)' } else { 'Modifie : a conserver seulement si votre reseau le gere' }) }
        $rows += [pscustomobject]@{ Item = 'Algorithme de congestion'; Value = [string]$t.CongestionProvider; Verdict = 'Information' }
    } catch { }

    $nt = Get-RegState -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'NetworkThrottlingIndex'
    $ntText = if ($nt.ValueExisted) { [string]$nt.Value } else { 'absent (defaut 10)' }
    $ntBad = $nt.ValueExisted -and ([int64]$nt.Value -ne 10)
    $rows += [pscustomobject]@{ Item = 'NetworkThrottlingIndex'; Value = $ntText; Verdict = $(if ($ntBad) { 'Modifie (probablement par un autre outil) : les mesures montrent une latence DPC plus haute quand il est desactive' } else { 'OK (defaut)' }) }

    $qos = Get-RegState -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Psched' -Name 'NonBestEffortLimit'
    $rows += [pscustomobject]@{ Item = 'QoS NonBestEffortLimit'; Value = $(if ($qos.ValueExisted) { [string]$qos.Value } else { 'absent' }); Verdict = $(if ($qos.ValueExisted) { 'Sans effet reel sur le jeu (placebo documente)' } else { 'OK' }) }

    # TcpAckFrequency / TCPNoDelay poses sur les interfaces
    $found = @()
    $ifRoot = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'
    if (Test-Path -LiteralPath $ifRoot) {
        foreach ($k in @(Get-ChildItem -LiteralPath $ifRoot -ErrorAction SilentlyContinue)) {
            foreach ($n in @('TcpAckFrequency', 'TCPNoDelay', 'TcpDelAckTicks')) {
                if (@($k.GetValueNames()) -contains $n) { $found += $n }
            }
        }
    }
    $rows += [pscustomobject]@{ Item = 'TcpAckFrequency / TCPNoDelay'; Value = $(if ($found) { ($found | Select-Object -Unique) -join ', ' } else { 'absent' }); Verdict = $(if ($found) { 'Presents (effet limite au TCP) : inoffensifs mais sans gain demontre pour les jeux UDP' } else { 'OK (defaut)' }) }
    return $rows
}

function Get-FPSNetworkInfo {
    <# Analyse reseau complete (lecture seule). #>
    $adapters = @(Get-FPSActiveAdapters)
    $route = Get-FPSDefaultRoute
    $primary = $null
    if ($route) { $primary = $adapters | Where-Object { $_.IfIndex -eq $route.IfIndex } | Select-Object -First 1 }
    $wifi = $null
    if ($adapters | Where-Object { $_.Medium -eq 'Wi-Fi' }) { $wifi = Get-FPSWifiInfo }

    $advice = New-Object System.Collections.ArrayList
    if ($adapters.Count -eq 0) { [void]$advice.Add('Aucune carte reseau physique connectee detectee.') }
    if ($primary -and $primary.Medium -eq 'Wi-Fi') {
        [void]$advice.Add('Connexion principale en Wi-Fi : le sans-fil ajoute de la latence et de la gigue par rapport a l''Ethernet quel que soit le routeur (mesures RTINGS). Pour le jeu competitif, preferez un cable Ethernet.')
        if ($wifi) {
            if ($wifi.Band -match '2[\.,]4') { [void]$advice.Add('Bande 2,4 GHz : plus encombree ; preferez 5 GHz ou 6 GHz si le signal le permet.') }
            $sig = 0; if ([int]::TryParse(($wifi.Signal -replace '\D', ''), [ref]$sig) -and $sig -gt 0 -and $sig -lt 70) { [void]$advice.Add(("Signal Wi-Fi faible ({0} %) : rapprochez-vous du point d'acces ou changez de bande/canal." -f $sig)) }
        }
    }
    if ($primary -and $primary.Medium -eq 'Ethernet' -and $primary.LinkSpeed -match '^(10|100) (M|m)') {
        [void]$advice.Add(("Lien Ethernet negocie a {0} : verifiez le cable (Cat5e minimum), la prise et le port du routeur (attendu : 1 Gb/s ou plus)." -f $primary.LinkSpeed))
    }
    [void]$advice.Add('Hit registration : le tick rate est impose par le serveur (non reglable). Cote PC, seuls comptent un ping bas, une gigue faible et zero perte de paquets : mesurez-les avec le test de latence, et evitez tout telechargement pendant la partie.')

    return [pscustomobject]@{
        Adapters   = $adapters
        Primary    = $primary
        Gateway    = $(if ($route) { $route.Gateway } else { $null })
        Dns        = $(if ($route) { @($route.Dns) } else { @() })
        Wifi       = $wifi
        Advanced   = @(Get-FPSNetAdvancedAudit)
        Tcp        = @(Get-FPSNetTcpAudit)
        Advice     = @($advice)
        NotApplied = $script:NetNotApplied
    }
}

# --------------------------------------------------------------------------
# Test de latence / gigue / perte (par defaut : passerelle locale, sans Internet)
# --------------------------------------------------------------------------

function Test-FPSNetworkQuality {
    <#
    .SYNOPSIS Mesure ping moyen, P95, gigue et perte de paquets vers une cible.
    .PARAMETER Target  Hote/IP. Par defaut : passerelle (test local, aucun acces Internet).
    #>
    param([string]$Target, [int]$Count = 40, [int]$IntervalMs = 200, [int]$TimeoutMs = 1000)

    if (-not $Target) {
        $r = Get-FPSDefaultRoute
        if ($r) { $Target = $r.Gateway }
    }
    if (-not $Target) { throw 'Aucune passerelle par defaut detectee : saisissez un hote a tester.' }
    if ($Target -notmatch '^[A-Za-z0-9\.\-:]{1,253}$') { throw "Cible invalide : $Target" }

    Write-FPSLog 'INFO' ("Test reseau vers {0} ({1} paquets)..." -f $Target, $Count)
    $ping = New-Object System.Net.NetworkInformation.Ping
    $rtt = New-Object System.Collections.Generic.List[double]
    $lost = 0
    for ($i = 0; $i -lt $Count; $i++) {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $reply = $ping.Send($Target, $TimeoutMs)
            $sw.Stop()
            if ($reply.Status -eq 'Success') { $rtt.Add($sw.Elapsed.TotalMilliseconds) } else { $lost++ }
        }
        catch { $sw.Stop(); $lost++ }
        if ($i -lt ($Count - 1)) { Start-FPSSleep -Milliseconds $IntervalMs }
    }

    $res = [ordered]@{
        Target = $Target; Sent = $Count; Received = $rtt.Count
        LossPct = [math]::Round(($lost / $Count) * 100, 1)
        MinMs = $null; AvgMs = $null; P95Ms = $null; MaxMs = $null; JitterMs = $null; StdDevMs = $null
        Timestamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    }
    if ($rtt.Count -gt 0) {
        $arr = $rtt.ToArray()
        $sorted = $arr | Sort-Object
        $avg = ($arr | Measure-Object -Average).Average
        $jit = 0.0
        if ($arr.Count -gt 1) { for ($j = 1; $j -lt $arr.Count; $j++) { $jit += [math]::Abs($arr[$j] - $arr[$j - 1]) }; $jit = $jit / ($arr.Count - 1) }
        $res.MinMs = [math]::Round($sorted[0], 2)
        $res.AvgMs = [math]::Round($avg, 2)
        $res.MaxMs = [math]::Round($sorted[$sorted.Count - 1], 2)
        $res.P95Ms = [math]::Round($sorted[[math]::Min($sorted.Count - 1, [int][math]::Ceiling(0.95 * $sorted.Count) - 1)], 2)
        $res.JitterMs = [math]::Round($jit, 2)
        $res.StdDevMs = Get-FPSStdDev $arr
    }
    $obj = [pscustomobject]$res
    $obj | Add-Member -NotePropertyName Verdict -NotePropertyValue (Get-FPSNetworkVerdict -Result $obj)
    Write-FPSLog 'OK' ("Reseau {0} : moy {1} ms | P95 {2} ms | gigue {3} ms | perte {4} %" -f $Target, $obj.AvgMs, $obj.P95Ms, $obj.JitterMs, $obj.LossPct)
    return $obj
}

function Get-FPSNetworkVerdict {
    <# Interpretation INDICATIVE (seuils empiriques, pas des normes). #>
    param($Result)
    $v = New-Object System.Collections.ArrayList
    if ($Result.Received -eq 0) { return 'Aucune reponse : la cible bloque peut-etre le ping (ICMP).' }
    if ($Result.LossPct -gt 0) { [void]$v.Add(("Perte de paquets {0} % : prioritaire - la perte degrade la hit registration plus qu'un ping moyen eleve." -f $Result.LossPct)) }
    $isLocal = $false
    $route = Get-FPSDefaultRoute
    if ($route -and $route.Gateway -eq $Result.Target) { $isLocal = $true }
    if ($isLocal) {
        if ($Result.AvgMs -gt 5 -or $Result.JitterMs -gt 3 -or $Result.P95Ms -gt 10) { [void]$v.Add('Latence/gigue elevees jusqu''a la passerelle : probleme local (Wi-Fi, cable, port, CPU/chauffe du routeur ou charge reseau). Testez en Ethernet.') }
        else { [void]$v.Add('Liaison locale saine (latence et gigue faibles jusqu''a la passerelle).') }
    }
    elseif ($Result.JitterMs -gt 8 -or ($Result.AvgMs -gt 0 -and ($Result.P95Ms / $Result.AvgMs) -gt 2)) {
        [void]$v.Add('Gigue ou pics eleves : verifier les telechargements en arriere-plan, le Wi-Fi et la file du routeur (bufferbloat -> SQM).')
    }
    if ($v.Count -eq 0) { [void]$v.Add('Aucun signal d''alerte sur cette mesure.') }
    return ($v -join ' ')
}

function Format-FPSNetQualityText {
    param($R, [string]$Label)
    if (-not $R) { return '' }
    $f = { param($x, $u) if ($null -eq $x) { 'n/d' } else { "$x$u" } }
    return (@(
            ("[{0}] cible {1} - {2}" -f $Label, $R.Target, $R.Timestamp),
            ("  Paquets : {0} envoyes, {1} recus (perte {2} %)" -f $R.Sent, $R.Received, $R.LossPct),
            ("  Latence : min {0} | moy {1} | P95 {2} | max {3}" -f (& $f $R.MinMs ' ms'), (& $f $R.AvgMs ' ms'), (& $f $R.P95Ms ' ms'), (& $f $R.MaxMs ' ms')),
            ("  Gigue   : {0} (ecart-type {1})" -f (& $f $R.JitterMs ' ms'), (& $f $R.StdDevMs ' ms')),
            ("  Verdict : {0}" -f $R.Verdict)
        ) -join "`r`n")
}

# --------------------------------------------------------------------------
# Optimisations reseau (reversibles, journalisees dans le manifeste)
# --------------------------------------------------------------------------

function Set-FPSAdapterAdvanced {
    <# Applique un reglage avance (mot-cle standard NDIS) sur les cartes actives du type voulu. #>
    param([string[]]$Keywords, [string]$Value, [string]$Medium, [string]$Reason)

    $targets = @(Get-FPSActiveAdapters | Where-Object { (-not $Medium) -or $_.Medium -eq $Medium })
    if ($targets.Count -eq 0) { Write-FPSLog 'INFO' ("Aucune carte {0} connectee : option sans objet." -f $(if ($Medium) { $Medium } else { 'reseau' })); return }

    foreach ($a in $targets) {
        $props = @()
        foreach ($kw in $Keywords) {
            $p = Get-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword $kw -ErrorAction SilentlyContinue
            if ($p) { $props += $p }
        }
        if ($props.Count -eq 0) { Write-FPSLog 'INFO' ("{0} : reglage non expose par le pilote ({1})." -f $a.Name, ($Keywords -join '/')); continue }

        foreach ($prop in $props) {
        $old = [string]@($prop.RegistryValue)[0]
        if ($old -eq $Value) { Write-FPSLog 'INFO' ("{0} : {1} deja a {2}." -f $a.Name, $prop.DisplayName, $Value); continue }
        $valid = @($prop.ValidRegistryValues)
        if ($valid.Count -gt 0 -and ($valid -notcontains $Value)) { Write-FPSLog 'WARN' ("{0} : valeur {1} non valide pour {2} - ignore." -f $a.Name, $Value, $prop.DisplayName); continue }

        if ($script:FPS.DryRun) { Write-FPSLog 'SIM' ("{0} : {1} {2} -> {3} (coupure reseau d'1-3 s)" -f $a.Name, $prop.DisplayName, $old, $Value); continue }

        Add-FPSManifestEntry @{ Type = 'NetAdapterProperty'; AdapterName = $a.Name; InterfaceDescription = $a.Description; Keyword = $prop.RegistryKeyword; DisplayName = $prop.DisplayName; OldValue = $old; NewValue = $Value; Reason = $Reason }
        Write-FPSLog 'WARN' ("{0} : la carte va redemarrer brievement (1-3 s de coupure)." -f $a.Name)
        Set-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword $prop.RegistryKeyword -RegistryValue $Value -ErrorAction Stop
        Write-FPSLog 'OK' ("{0} : {1} = {2} ({3})" -f $a.Name, $prop.DisplayName, $Value, $Reason)
        }
    }
}

function Invoke-OptNetEee {
    Set-FPSAdapterAdvanced -Keywords @('*EEE', 'EnableGreenEthernet', 'GreenEthernet', 'ULPMode') -Value '0' -Medium 'Ethernet' -Reason 'EEE / Ultra Low Power Mode desactives'
}

function Invoke-OptNetFlowControl {
    Set-FPSAdapterAdvanced -Keywords @('*FlowControl') -Value '0' -Medium 'Ethernet' -Reason 'Controle de flux desactive'
}

function Invoke-OptNetInterruptModeration {
    Write-FPSLog 'WARN' 'Interrupt Moderation Off : latence minimale mais plus de charge CPU (compromis documente par Microsoft). Mesurez l''effet.'
    Set-FPSAdapterAdvanced -Keywords @('*InterruptModeration') -Value '0' -Medium 'Ethernet' -Reason 'Interrupt Moderation desactive'
}

function Invoke-OptNetAdapterPm {
    <# Empeche Windows d'eteindre la carte pour economiser l'energie. #>
    foreach ($a in @(Get-FPSActiveAdapters)) {
        try {
            $pm = Get-NetAdapterPowerManagement -Name $a.Name -ErrorAction Stop
            $cur = [string]$pm.AllowComputerToTurnOffDevice
            if ($cur -ne 'Enabled') { Write-FPSLog 'INFO' ("{0} : economie d'energie de la carte = {1} (inchange)." -f $a.Name, $cur); continue }
            if ($script:FPS.DryRun) { Write-FPSLog 'SIM' ("{0} : interdirait l'extinction de la carte pour economiser l'energie." -f $a.Name); continue }
            Add-FPSManifestEntry @{ Type = 'NetAdapterPower'; AdapterName = $a.Name; InterfaceDescription = $a.Description; OldValue = $cur; Reason = 'Carte non eteinte pour economiser l''energie' }
            Set-NetAdapterPowerManagement -Name $a.Name -AllowComputerToTurnOffDevice Disabled -ErrorAction Stop
            Write-FPSLog 'OK' ("{0} : extinction pour economie d'energie desactivee." -f $a.Name)
        }
        catch { Write-FPSLog 'WARN' ("{0} : gestion d'alimentation indisponible ({1})" -f $a.Name, $_.Exception.Message) }
    }
}

function Invoke-OptWifiPowerSave {
    <# Wi-Fi en "performances maximales" dans le plan FPSBoost (documente par Intel / Microsoft). #>
    if (-not (@(Get-FPSActiveAdapters) | Where-Object { $_.Medium -eq 'Wi-Fi' })) {
        Write-FPSLog 'INFO' 'Aucune carte Wi-Fi connectee : option sans objet.'; return
    }
    Set-FPSPlanValue -SubGroup $script:NetWifiSubGroup -Setting $script:NetWifiPowerSetting -Value 0 -Label 'Mode d''economie d''energie Wi-Fi (0 = performances maximales)'
}

function Get-FPSNetTweakStatus {
    param([string]$Id)
    $kwMap = @{
        NetEee = @{ K = @('*EEE', 'EnableGreenEthernet', 'GreenEthernet', 'ULPMode'); V = '0'; M = 'Ethernet' }
        NetFlowControl = @{ K = @('*FlowControl'); V = '0'; M = 'Ethernet' }
        NetInterruptMod = @{ K = @('*InterruptModeration'); V = '0'; M = 'Ethernet' }
    }
    if ($kwMap.ContainsKey($Id)) {
        $m = $kwMap[$Id]; $ok = 0; $tot = 0
        foreach ($a in @(Get-FPSActiveAdapters | Where-Object { $_.Medium -eq $m.M })) {
            foreach ($kw in $m.K) {
                $p = Get-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword $kw -ErrorAction SilentlyContinue
                if ($p) { $tot++; if ([string]@($p.RegistryValue)[0] -eq $m.V) { $ok++ } }
            }
        }
        if ($tot -eq 0) { return 'N/A' }
        if ($ok -eq $tot) { return 'Applique' } elseif ($ok -eq 0) { return 'Non applique' } else { return 'Partiel' }
    }
    switch ($Id) {
        'NetAdapterPm' {
            $ok = 0; $tot = 0
            foreach ($a in @(Get-FPSActiveAdapters)) {
                try { $pm = Get-NetAdapterPowerManagement -Name $a.Name -ErrorAction Stop; $tot++; if ([string]$pm.AllowComputerToTurnOffDevice -ne 'Enabled') { $ok++ } } catch { }
            }
            if ($tot -eq 0) { return 'N/A' }
            if ($ok -eq $tot) { return 'Applique' } elseif ($ok -eq 0) { return 'Non applique' } else { return 'Partiel' }
        }
        'WifiPowerSave' {
            if (-not (@(Get-FPSActiveAdapters) | Where-Object { $_.Medium -eq 'Wi-Fi' })) { return 'N/A' }
            $plan = Get-FPSPowerPlans | Where-Object { $_.Active } | Select-Object -First 1
            if (-not $plan) { return 'N/A' }
            $q = Invoke-Native -FilePath 'powercfg.exe' -Arguments @('/query', $plan.Guid, $script:NetWifiSubGroup, $script:NetWifiPowerSetting)
            $hex = [regex]::Matches($q.Output, '0x[0-9a-fA-F]{8}')
            if ($hex.Count -ge 2) { if ([Convert]::ToInt32($hex[$hex.Count - 2].Value, 16) -eq 0) { return 'Applique' } else { return 'Non applique' } }
            return 'N/A'
        }
    }
    return 'N/A'
}

# Entrees du catalogue (ajoutees au catalogue principal charge par Optimize.ps1)
$script:FPSCatalog += @(
    @{ Id = 'NetAdapterPm';  Category = 'Reseau'; Default = $true;  Evidence = 'Documente'; Presets = @('Standard', 'Max'); Function = 'Invoke-OptNetAdapterPm';
       Name = 'Carte reseau : ne pas l''eteindre'; Description = 'Interdit a Windows d''eteindre la carte Ethernet/Wi-Fi pour economiser l''energie (evite micro-coupures et reveils). Reversible.' },
    @{ Id = 'WifiPowerSave'; Category = 'Reseau'; Default = $true;  Evidence = 'Documente'; Presets = @('Standard', 'Max'); Function = 'Invoke-OptWifiPowerSave';
       Name = 'Wi-Fi : performances maximales'; Description = 'Economie d''energie Wi-Fi sur "performances maximales" (plan FPSBoost). Recommande par Intel/Microsoft contre les pics de ping ; sans objet en Ethernet.' },
    @{ Id = 'NetEee';        Category = 'Reseau'; Default = $true;  Evidence = 'Documente'; Presets = @('Standard', 'Max'); Function = 'Invoke-OptNetEee';
       Name = 'Ethernet : EEE / Ultra Low Power Off'; Description = 'Energy Efficient Ethernet et Ultra Low Power Mode (si exposes par le pilote) : guides Intel/Dell, attenue deconnexions, micro-coupures et problemes de negociation. Gain de latence non mesure. Coupure reseau de 1 a 3 s a l''application.' },
    @{ Id = 'NetFlowControl';Category = 'Reseau'; Default = $false; Evidence = 'Peu prouve'; Presets = @('Max'); Function = 'Invoke-OptNetFlowControl';
       Name = 'Ethernet : controle de flux Off'; Description = 'Suggere par Intel pour la latence ; sans benchmark. Utile seulement si le routeur/switch gere le controle de flux.' },
    @{ Id = 'NetInterruptMod';Category = 'Reseau'; Default = $false; Evidence = 'Experimental'; Presets = @(); Function = 'Invoke-OptNetInterruptModeration';
       Name = 'Ethernet : Interrupt Moderation Off'; Description = 'Latence minimale mais CPU en hausse (compromis Microsoft) ; "Medium" suffit souvent. A mesurer avant de garder.' }
)

# --------------------------------------------------------------------------
# Restauration (appelee par Restore.ps1)
# --------------------------------------------------------------------------

function Restore-FPSNetEntry {
    param([Parameter(Mandatory)]$Entry)

    $name = $Entry.AdapterName
    $adapter = Get-NetAdapter -Name $name -ErrorAction SilentlyContinue
    if (-not $adapter -and $Entry.InterfaceDescription) {
        $adapter = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceDescription -eq $Entry.InterfaceDescription } | Select-Object -First 1
        if ($adapter) { $name = $adapter.Name }
    }
    if (-not $adapter) { throw ("Carte introuvable : {0}" -f $Entry.AdapterName) }

    if ($Entry.Type -eq 'NetAdapterProperty') {
        Set-NetAdapterAdvancedProperty -Name $name -RegistryKeyword $Entry.Keyword -RegistryValue ([string]$Entry.OldValue) -ErrorAction Stop
        Write-FPSLog 'OK' ("{0} : {1} restaure ({2})" -f $name, $Entry.DisplayName, $Entry.OldValue)
    }
    elseif ($Entry.Type -eq 'NetAdapterPower') {
        $state = if ($Entry.OldValue -eq 'Enabled') { 'Enabled' } else { 'Disabled' }
        Set-NetAdapterPowerManagement -Name $name -AllowComputerToTurnOffDevice $state -ErrorAction Stop
        Write-FPSLog 'OK' ("{0} : gestion d'alimentation de la carte restauree ({1})" -f $name, $state)
    }
}

# --------------------------------------------------------------------------
# Section du rapport HTML
# --------------------------------------------------------------------------

function New-FPSNetworkReportHtml {
    param($Network, $Before, $After)
    if (-not $Network) { return '' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<h2>Reseau (Ethernet / Wi-Fi)</h2>')

    $rows = @()
    foreach ($a in $Network.Adapters) { $rows += [pscustomobject]@{ Name = $a.Name; Medium = $a.Medium; Link = $a.LinkSpeed; Description = $a.Description; Driver = ('{0} ({1})' -f $a.Driver, $a.DriverDate) } }
    [void]$sb.AppendLine((ConvertTo-FPSHtmlTable -Rows $rows -Columns @('Name', 'Medium', 'Link', 'Description', 'Driver') -Headers @{ Name = 'Carte'; Medium = 'Type'; Link = 'Debit negocie'; Description = 'Description'; Driver = 'Pilote' }))

    $dnsText = if ($Network.Dns) { $Network.Dns -join ', ' } else { 'n/d' }
    [void]$sb.AppendLine('<div class="card">Passerelle : <code>' + (ConvertTo-FPSHtml $Network.Gateway) + '</code> - DNS : ' + (ConvertTo-FPSHtml $dnsText) + '</div>')

    if ($Network.Wifi) {
        $w = $Network.Wifi
        [void]$sb.AppendLine('<div class="card">Wi-Fi : radio ' + (ConvertTo-FPSHtml $w.Radio) + ' - bande ' + (ConvertTo-FPSHtml $w.Band) + ' - canal ' + (ConvertTo-FPSHtml $w.Channel) + ' - signal ' + (ConvertTo-FPSHtml $w.Signal) + ' - debit rx/tx ' + (ConvertTo-FPSHtml $w.RxRate) + ' / ' + (ConvertTo-FPSHtml $w.TxRate) + '</div>')
    }

    [void]$sb.AppendLine('<h3>Qualite de connexion (latence, gigue, perte)</h3>')
    if ($Before -or $After) {
        $q = @()
        foreach ($pair in @(@('Avant', $Before), @('Apres', $After))) {
            $r = $pair[1]
            if ($r) { $q += [pscustomobject]@{ When = $pair[0]; Target = $r.Target; Avg = $r.AvgMs; P95 = $r.P95Ms; Jitter = $r.JitterMs; Loss = $r.LossPct; Verdict = $r.Verdict } }
        }
        [void]$sb.AppendLine((ConvertTo-FPSHtmlTable -Rows $q -Columns @('When', 'Target', 'Avg', 'P95', 'Jitter', 'Loss', 'Verdict') -Headers @{ When = 'Mesure'; Target = 'Cible'; Avg = 'Moy (ms)'; P95 = 'P95 (ms)'; Jitter = 'Gigue (ms)'; Loss = 'Perte (%)'; Verdict = 'Verdict indicatif' }))
    }
    else { [void]$sb.AppendLine('<p class="muted">Aucune mesure reseau effectuee (onglet Reseau > Test de latence).</p>') }

    [void]$sb.AppendLine('<h3>Conseils</h3><ul>')
    foreach ($t in $Network.Advice) { [void]$sb.AppendLine('<li>' + (ConvertTo-FPSHtml $t) + '</li>') }
    [void]$sb.AppendLine('</ul>')

    [void]$sb.AppendLine('<h3>Reglages avances des cartes (lecture seule)</h3>')
    [void]$sb.AppendLine((ConvertTo-FPSHtmlTable -Rows $Network.Advanced -Columns @('Adapter', 'Setting', 'Value', 'Note') -Headers @{ Adapter = 'Carte'; Setting = 'Reglage'; Value = 'Valeur'; Note = 'Recommandation' }))

    [void]$sb.AppendLine('<h3>Parametres TCP et reglages "legacy" detectes</h3>')
    [void]$sb.AppendLine((ConvertTo-FPSHtmlTable -Rows $Network.Tcp -Columns @('Item', 'Value', 'Verdict') -Headers @{ Item = 'Element'; Value = 'Valeur'; Verdict = 'Verdict' }))

    [void]$sb.AppendLine('<h3>Tweaks reseau populaires volontairement NON appliques</h3>')
    [void]$sb.AppendLine((ConvertTo-FPSHtmlTable -Rows $Network.NotApplied -Columns @('Tweak', 'Reason', 'Source') -Headers @{ Tweak = 'Tweak'; Reason = 'Pourquoi'; Source = 'Source' }))
    [void]$sb.AppendLine('<div class="note">Sources reseau : RTINGS (Wi-Fi vs Ethernet), Riot / Valve (netcode, tick rate), Intel et Dell (EEE, Interrupt Moderation, flow control), Microsoft Learn (tuning des cartes, QoS, auto-tuning), djdallmann/GamingPCSetup (NETWORK), OpenWrt (SQM / bufferbloat).</div>')
    return $sb.ToString()
}
