# FPSBoost Ultimate - contexte projet

> **REGLE DE MAINTENANCE (a respecter a chaque session)** : apres TOUTE modification du code,
> mettre a jour ce fichier dans la meme reponse : sections concernees + une ligne datee dans
> "Journal des modifications" (tout en bas). Un hook (`.claude/hooks/claude-md-reminder.ps1`)
> rappelle cette regle apres chaque edition d'un `.ps1`. Ne jamais laisser ce fichier en retard.

## But

Outil PowerShell (Windows 11, PowerShell 5.1+, 64 bits) qui optimise un PC pour le jeu
(CS2, Valorant, Fortnite...) : stabilite, faible latence, perf CPU/GPU, reseau.
Aucune dependance externe, aucun acces Internet requis, tout est reversible et journalise.
Interface Windows Forms (theme sombre) + modes console.

Utilisateur : francophone. Reponses et chaines de l'outil en francais **sans accents**
(contrainte d'encodage historique ; les fichiers sont ecrits en UTF-8 avec BOM pour PS 5.1).

## Structure

| Fichier | Role |
|---|---|
| `FPSBoost.ps1` | Point d'entree. Params : `-NoGui -Auto -DryRun -Restore -NoElevate -Preset Safe\|Standard\|Max`. Auto-elevation, charge les modules (ordre : Utils, Hardware, Benchmark, Optimize, Network, Games, Restore, UI). |
| `Utils.ps1` | Contexte global `$script:FPS`, journal (`Write-FPSLog`), admin, manifeste de session, `Set-RegTracked` (ecriture registre avec sauvegarde de l'etat d'origine), `Get-RegState`, export `.reg`. |
| `Hardware.ps1` | Detection (CPU/GPU/RAM/disques/OS/BIOS/HAGS/Game Mode/MPO/ReBAR/XMP), analyses lecture seule : overlays, demarrage, memoire virtuelle, NVIDIA (rapport), securite (VBS/HVCI/TPM/SecureBoot), MSI, conseils BIOS, `Get-FPSAnalysis`. |
| `Benchmark.ps1` | Snapshots avant/apres (CIM, independant de la langue), ecart-type = bruit de mesure, rapport HTML autonome (`New-FPSHtmlReport`). |
| `Optimize.ps1` | Catalogue des optimisations (`$script:FPSCatalog`), table registre declarative (`$script:RegTweaks`), audit (`Get-FPSAudit`), presets, moteur `Invoke-FPSOptimization`, point de restauration, plans d'alimentation, services, nettoyages, preference GPU par exe. |
| `Network.ps1` | Diagnostic reseau, test ping/gigue/perte, optimisations carte reseau, liste des tweaks reseau NON appliques. Ajoute ses entrees au catalogue (`$script:FPSCatalog +=`). |
| `Games.ps1` | Onglet Jeux : catalogue `$script:FPSGames` (12 jeux : CS2, Valorant, Fortnite, FiveM, GTA V, Garry's Mod, Roblox, Apex, R6 Siege, Overwatch 2, Rocket League, LoL), detection (Steam `libraryfolders.vdf`/`appmanifest`, manifestes Epic, chemins connus), reglages conseilles avec source (Editeur/Guides/Communaute), `Invoke-FPSGameOptimize` (pref GPU, flag plein ecran, autoexec.cfg balise, cache FiveM), `Save-FPSGameGuide`. Console : `FPSBoost.ps1 -Games` (lecture seule). |
| `Restore.ps1` | Restaure depuis `Backup\Session_*\manifest.json`. Params prefixes `Restore*` (alias `-Session -All -List -Force`) pour ne pas ecraser les variables de l'appelant en dot-sourcing. |
| `UI.ps1` | Fenetre principale : pages Materiel, Analyse, Optimisations, Benchmark, Reseau, Restauration, Journal. |
| `Logs/ Reports/ Backup/` | Sorties (journaux, rapports HTML/JSON/TXT, sessions de sauvegarde). Gardes vides dans le depot. |

## Architecture cle

- **Session** : `New-FPSSession` cree `Backup\Session_<date>\` + `manifest.json` ; chaque changement est
  ajoute au manifeste AVANT d'etre applique (`Add-FPSManifestEntry`, ecriture immediate).
  Types d'entrees : `Registry`, `ActivePlan`, `PowerPlanCreated`, `Service`, `SPI`, `NetAdapterProperty`,
  `NetAdapterPower`, `GameFile` (autoexec.cfg : `Existed` + `BackupFile`, restaure par `Restore-FPSGameFileEntry`, phase 7), `Cleanup` (irreversible), `ProcessClosed`, `RestorePoint`.
- **Catalogue** : chaque option = `Id, Category, Name, Description, Default, Evidence, Presets, Function`.
  Si l'Id est dans `$script:RegTweaks`, `Invoke-FPSOption` applique le groupe registre puis `Function`.
  `Get-FPSTweakStatus` audite (Applique / Partiel / Non applique / N/A) ; les options reseau passent par `Get-FPSNetTweakStatus`.
- **Niveaux de preuve** (`Evidence`) : `Documente`, `Peu prouve`, `Confort`, `Experimental`. Ce qui n'a pas de
  preuve solide est decoche par defaut. Presets cumulatifs : Safe < Standard < Max (`Get-FPSPresetIds`).
- **DryRun** : `$script:FPS.DryRun` ; toute fonction qui modifie doit le respecter (log `SIM`, aucun effet).
- **Plan d'alimentation** : toujours un NOUVEAU plan "FPSBoost Ultimate" (duplication d'Ultimate Performance) ;
  le plan d'origine n'est jamais modifie ; la restauration le reactive et supprime le plan cree.
- **Reseau** : diagnostic par defaut = ping de la passerelle locale (pas d'Internet) ; hote externe seulement
  si l'utilisateur le saisit. Un changement de reglage de carte coupe le lien 1-3 s.

## Regles absolues (exclusions demandees par l'utilisateur)

Ne JAMAIS : desactiver Windows Defender ou Windows Update (le cache Update est vide en arretant puis relancant
`wuauserv`/`bits`), modifier BCDEdit, toucher aux timers HPET/TSC, supprimer/desactiver des services critiques
(liste `$script:ProtectedServices`), utiliser des API non documentees, appliquer des tweaks Internet obsoletes
ou dangereux, desactiver VBS/HVCI (choix de securite : seulement signale).
Les services non critiques passent en **Manuel**, jamais Desactive. Toute modification doit etre reversible
(sauf nettoyages de fichiers, marques `Irreversible`).

## Conventions de code / pieges PowerShell 5.1

- Compatible PS 5.1 : pas de `&&`, ternaire, `??`. Fichiers `.ps1` en **UTF-8 avec BOM** (re-ecrire avec BOM apres
  chaque creation/edition via `Write`/`Edit`, qui ecrivent sans BOM).
- Ne pas nommer une variable `$host`, `$args`, `$input`, `$Error`, `$Profile`... (variables automatiques).
- `GetNewClosure()` casse `$script:` (nouveau module) : preferer des scriptblocks non fermes + variables du scope appelant.
- `Invoke-FPSStep` execute un scriptblock en capturant les erreurs ; il voit les variables du scope appelant.
- Chaines francaises sans accents ; apostrophes doublees dans les chaines `'...'`.
- Sorties natives localisees (netsh, powercfg) : parser avec motifs FR+EN ou par format (`0x........`), jamais par libelle seul.
- Compteurs de perf : CIM `Win32_PerfFormattedData_*` (independants de la langue), pas `Get-Counter`.
- Dot-sourcing de `Restore.ps1` : son bloc principal est protege par `$MyInvocation.InvocationName -ne '.'`.

## Tester sans risque

1. Verifier la syntaxe de tous les `.ps1` avec `[Management.Automation.Language.Parser]::ParseFile`.
2. Copier le dossier dans `%TEMP%` (les tests ecrivent dans Logs/Reports/Backup), dot-sourcer les modules,
   `Initialize-FPSContext -Root <copie>`, puis `Invoke-FPSOptimization -DryRun`, `Get-FPSAudit`,
   `Get-FPSAnalysis`, `Get-FPSNetworkInfo`, `New-FPSHtmlReport`.
3. Test UI : script `-STA` qui redefinit `function Test-IsAdmin { $true }`, lance `Show-FPSMainForm` avec un
   `System.Windows.Forms.Timer` qui appelle les fonctions `Update-UI*` puis ferme la fenetre (sinon une MessageBox
   "non administrateur" bloque). La session de dev n'est pas administrateur : les applications reelles
   (point de restauration, powercfg, services, cartes reseau) ne sont donc PAS testees.
4. Ne rien laisser dans `Logs/ Reports/ Backup/` du depot (nettoyer les copies de test).

## Resultats de la recherche (a ne pas re-deriver)

- MMCSS : `Tasks\Games` (GPU Priority, SFIO Priority, Priority) inutilises selon Microsoft/mesures ; seul
  `SystemResponsiveness` (multiple de 10, <10 ramene a 20) est ecrit, option experimentale. `NetworkThrottlingIndex`
  non touche (mesure : latence DPC pire).
- `Win32PrioritySeparation` 0x26 : aucun benchmark, valeur par defaut proche -> experimental.
- VBS/HVCI : -5 a -10 % max dans certains jeux (Tom's Hardware), non modifie. ReBAR : +2-4 % moyen (TechPowerUp),
  regressions possibles ; non supporte avant Turing. HAGS/Game Mode : effet faible. Ultimate Performance : pas de
  test independant concluant. SysMain n'est desactive que sans aucun HDD.
- Reseau : tick rate fixe par le serveur ; compte = ping/gigue/perte. Wi-Fi > Ethernet en latence (RTINGS).
  Tweaks non appliques : TcpAckFrequency/TCPNoDelay, NetworkThrottlingIndex, QoS 20 %, auto-tuning off, DNS, offloads off.
- Jeux : jamais de modification de fichiers/priorite pour Valorant/LoL (Vanguard), Fortnite/Rocket League (EAC), R6 (BattlEye) ;
  Roblox : FFlags/ClientAppSettings NON touches (aucune doc officielle avec Hyperion) ; options de lancement Steam
  seulement affichees/copiees (localconfig.vdf non documente). CS2 : options inutiles selon SteamDB (-novid, -tickrate,
  -d3d9ex), `-high` conseille ; Valve recommande peu d'options. Gains Fortnite "x2-x3" Performance Mode non verifies.
  Packs FPS FiveM "craques" = risque malware. Pages non lisibles : Epic (403), EA Apex (timeout) -> reglages Apex/Fortnite
  completes par recherche web. "Rob Run" interprete comme Roblox (a confirmer avec l'utilisateur).
- Sources lues : doc Microsoft MMCSS, djdallmann/GamingPCSetup, valleyofdoom/PC-Tuning, Atlas, WinUtil, Sophia,
  Optimizer (hellzerg), Tom's Hardware, PCWorld, TechPowerUp, RTINGS, Intel/Dell (EEE), OpenWrt (SQM).
  Babeltech et TechSpot bloquent la lecture automatique.

## Etat connu / machine de dev

- Machine : i7-7700K, Quadro P1000 (+ Intel HD 630), 32 Go DDR4 2400 sans profil XMP, Windows 11 25H2, Intel I219-LM
  (lien negocie a 100 Mbps : probleme cable/port detecte), SSD systeme + HDD Toshiba, VBS actif.
- Rien n'a encore ete applique pour de vrai (test sans droits administrateur) : prochaine etape logique =
  test reel en administrateur (preset Safe puis `Restore.ps1`) en verifiant le journal et le manifeste.
- Idees non faites : profil par jeu, MSI mode modifiable, mesure frametimes (PresentMon/CapFrameX = externes),
  reparation des tweaks "legacy" reseau detectes, test de bufferbloat (necessite du trafic).

## Journal des modifications

- 2026-12-03 : creation du projet (7 scripts + Logs/Reports/Backup), GUI, benchmark, restauration par manifeste.
- 2026-12-03 : recherche logiciels similaires -> niveaux de preuve, presets, audit, registre declaratif,
  analyses securite/MSI/BIOS, bruit de mesure du benchmark, preference GPU par jeu, MMCSS/priorite demotes.
- 2026-12-03 : module `Network.ps1` (diagnostic, test ping/gigue/perte, 5 optimisations carte reseau, tweaks
  non appliques documentes), page Reseau, restauration des cartes.
- 2026-12-03 : creation de `CLAUDE.md` et du hook de rappel (`.claude/`).
- 2026-12-03 : module `Games.ps1` + page "Jeux" (UI : liste a cocher + reglages par jeu, actions GPU/plein ecran/autoexec/cache FiveM),
  entree manifeste `GameFile` + phase 7 de `Restore.ps1`, option `-Games` de `FPSBoost.ps1`. Teste : detection, application +
  restauration complete sur faux jeu (registre HKCU et autoexec existant/absent), page UI (12 jeux, 25 lignes).
