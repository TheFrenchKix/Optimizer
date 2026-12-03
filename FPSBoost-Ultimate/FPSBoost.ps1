<#
.SYNOPSIS
    FPSBoost Ultimate - Point d'entree. Optimisation Windows 11 pour le jeu.

.DESCRIPTION
    Lance l'interface graphique (par defaut) ou un mode console.
    Windows PowerShell 5.1+, aucune dependance externe, aucun acces Internet.

.PARAMETER NoGui
    Mode console : analyse seule (sauf avec -Auto / -Restore).
.PARAMETER Auto
    Mode console : benchmark avant, optimisations recommandees, benchmark apres, rapport HTML.
.PARAMETER DryRun
    Simulation : aucune modification n'est effectuee.
.PARAMETER Restore
    Mode console : restaure la derniere session de sauvegarde.
.PARAMETER Preset
    Safe | Standard | Max : jeu d'optimisations utilise par -Auto (defaut : Standard).
.PARAMETER Games
    Mode console : detecte les jeux installes et ecrit le guide des reglages par jeu (Reports\Guide_Jeux_*.txt). Lecture seule.
.PARAMETER NoElevate
    Ne tente pas de relancer le script en administrateur.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\FPSBoost.ps1
    .\FPSBoost.ps1 -NoGui -Auto -DryRun
    .\FPSBoost.ps1 -Restore
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [switch]$NoGui,
    [switch]$Auto,
    [switch]$DryRun,
    [switch]$Restore,
    [switch]$NoElevate,
    [switch]$Games,
    [ValidateSet("Safe", "Standard", "Max")][string]$Preset = "Standard"
)

$ErrorActionPreference = 'Continue'
$Root = $PSScriptRoot
if (-not $Root) { $Root = Split-Path -Parent $MyInvocation.MyCommand.Path }

# Registre 64 bits obligatoire (sinon redirection Wow6432Node).
if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    Write-Host 'Veuillez lancer ce script avec PowerShell 64 bits.' -ForegroundColor Red
    exit 1
}

# Elevation automatique
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $NoElevate -and -not $DryRun -and -not $Games) {
    Write-Host 'Privileges administrateur requis : relance elevee...' -ForegroundColor Yellow
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', ('"{0}"' -f $PSCommandPath))
    foreach ($name in @('NoGui', 'Auto', 'DryRun', 'Restore')) {
        if ($PSBoundParameters.ContainsKey($name) -and $PSBoundParameters[$name]) { $argList += ('-' + $name) }
    }
    $argList += @('-Preset', $Preset)
    try {
        Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs
    }
    catch {
        Write-Host "Elevation refusee : $($_.Exception.Message)" -ForegroundColor Red
        Write-Host 'Relancez avec -NoElevate pour un mode limite (analyse seule).' -ForegroundColor Yellow
    }
    exit
}

# Chargement des modules (meme dossier)
foreach ($module in @('Utils.ps1', 'Hardware.ps1', 'Benchmark.ps1', 'Optimize.ps1', 'Network.ps1', 'Games.ps1', 'Restore.ps1', 'UI.ps1')) {
    $path = Join-Path $Root $module
    if (-not (Test-Path -LiteralPath $path)) {
        Write-Host "Module manquant : $path" -ForegroundColor Red
        exit 1
    }
    . $path
}

Initialize-FPSContext -Root $Root

try {
    if ($Games) {
        $installs = Get-FPSGameInstalls
        foreach ($g in (Get-FPSGameCatalog)) {
            $i = $installs[$g.Id]
            Write-Host ('{0,-28} {1}' -f $g.Name, $(if ($i.Installed) { 'installe : ' + $(if ($i.ExePath) { $i.ExePath } else { $i.Dir }) } else { 'non detecte' }))
        }
        Write-Host ("`nGuide : " + (Save-FPSGameGuide)) -ForegroundColor Green
    }
    elseif ($Restore) {
        Assert-Admin
        $res = Invoke-FPSRestore
        $res | Format-Table -AutoSize
    }
    elseif ($Auto) {
        $hw = Get-FPSHardware
        $before = Get-FPSSnapshot -Label 'Avant' -Samples 5
        $result = Invoke-FPSOptimization -OptionIds (Get-FPSPresetIds -Preset $Preset) -DryRun:$DryRun
        $after = Get-FPSSnapshot -Label 'Apres' -Samples 5
        $analysis = Get-FPSAnalysis -Hardware $hw
        $report = New-FPSHtmlReport -Before $before -After $after -Hardware $hw -Analysis $analysis -Manifest $result.Manifest
        if ($analysis.Nvidia) {
            [void](Save-FPSNvidiaReport -Nvidia $analysis.Nvidia -Path ([System.IO.Path]::ChangeExtension($report, '.nvidia.txt')))
        }
        Write-Host "`nRapport : $report" -ForegroundColor Green
        Write-Host 'Redemarrez puis relancez le benchmark pour mesurer l''effet complet.' -ForegroundColor Yellow
    }
    elseif ($NoGui) {
        $hw = Get-FPSHardware
        ConvertTo-FPSInfoRows -Hardware $hw | Format-Table Category, Property, Value -AutoSize -Wrap
        $analysis = Get-FPSAnalysis -Hardware $hw
        $report = New-FPSHtmlReport -Hardware $hw -Analysis $analysis
        Write-Host "`nRapport d'analyse : $report" -ForegroundColor Green
    }
    else {
        Show-FPSMainForm
    }
}
catch {
    Write-FPSLog 'ERROR' ("Erreur fatale : {0}" -f $_.Exception.Message)
    Write-FPSLog 'ERROR' $_.ScriptStackTrace
    exit 1
}
