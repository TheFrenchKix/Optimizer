<#
.SYNOPSIS
    Games.ps1 - Profils de jeux competitifs : detection, reglages conseilles, options de lancement,
    optimisations Windows par jeu (reversibles).

.DESCRIPTION
    Pour chaque jeu :
      * detection de l'installation (Steam, Epic, chemins connus) - lecture seule ;
      * reglages en jeu conseilles (video, lancement, systeme), avec leur SOURCE :
            Editeur    = documentation officielle de l'editeur
            Guides     = recommandations convergentes de guides / joueurs pro (non verifiees par mesure)
            Communaute = forums / wikis communautaires (a tester, effet variable)
      * optimisations appliquables (toutes enregistrees dans le manifeste et annulables) :
            - preference GPU hautes performances pour l'executable (Parametres > Graphiques),
            - desactivation des "optimisations plein ecran" pour l'executable (peu prouve),
            - autoexec.cfg (CS2, Garry's Mod) : cree ou complete, ancienne version sauvegardee,
            - vidage du cache serveur FiveM (recree automatiquement ; irreversible).
    Jamais modifie : fichiers proteges par un anti-cheat (Vanguard, EasyAntiCheat, BattlEye),
    priorite de processus, FFlags Roblox. Les options de lancement Steam sont AFFICHEES (copie
    presse-papiers), pas ecrites : le fichier de configuration de Steam n'est pas une API documentee.
#>

$script:FPSGameInstalls = @{}

function New-FPSGameRow {
    param([string]$Group, [string]$Name, [string]$Value, [string]$Why, [string]$Source)
    return [pscustomobject]@{ Group = $Group; Name = $Name; Value = $Value; Why = $Why; Source = $Source }
}

# --------------------------------------------------------------------------
# Reglages communs (tous les jeux)
# --------------------------------------------------------------------------

$script:FPSGameCommonRows = @(
    (New-FPSGameRow 'Systeme (commun)' 'Synchro verticale (V-Sync)' 'Desactivee dans le jeu' 'Ajoute de la latence d''entree ; utiliser plutot un cap FPS ou G-SYNC/FreeSync.' 'Guides'),
    (New-FPSGameRow 'Systeme (commun)' 'Limite de FPS' 'Au moins la frequence de l''ecran ; sinon illimite si les frametimes restent stables' 'Un FPS stable vaut mieux qu''un pic instable suivi de chutes.' 'Guides'),
    (New-FPSGameRow 'Systeme (commun)' 'NVIDIA Reflex' 'Active (ou Active + Boost) si le jeu le propose' 'Reduit la file de rendu ; remplace le mode faible latence du pilote (inutile de cumuler).' 'Editeur'),
    (New-FPSGameRow 'Systeme (commun)' 'Panneau NVIDIA : gestion de l''alimentation' 'Privilegier les performances maximales (par jeu)' 'Evite les baisses de frequence GPU pendant les scenes legeres.' 'Guides'),
    (New-FPSGameRow 'Systeme (commun)' 'Windows : Mode Jeu, plan Ultimate, overlays' 'Voir les onglets Optimisations et Analyse' 'Overlays et applications en fond (Discord, navigateurs, RGB) coutent CPU et latence.' 'Guides'),
    (New-FPSGameRow 'Systeme (commun)' 'Souris' 'Precision du pointeur Windows desactivee, 400-800 DPI, 1000 Hz' 'Mouvement lineaire ; la plupart des jeux utilisent l''entree brute.' 'Guides')
)

# --------------------------------------------------------------------------
# Reglages partages GTA V / FiveM
# --------------------------------------------------------------------------

$script:FPSGtaRows = @(
    (New-FPSGameRow 'Video' 'Version DirectX' 'DirectX 11' 'Version la plus stable ; DX10 / DX10.1 sont plus lents.' 'Guides'),
    (New-FPSGameRow 'Video' 'Mode d''affichage' 'Plein ecran' 'Latence d''affichage minimale.' 'Guides'),
    (New-FPSGameRow 'Video' 'Densite de population / variete' 'Reduire a 40-60 %' 'GTA V est limite par le CPU : c''est le reglage qui rend le plus de FPS en ville.' 'Guides'),
    (New-FPSGameRow 'Video' 'Echelle de distance' 'Reduire (30-60 %)' 'Moins d''objets a afficher au loin (CPU).' 'Guides'),
    (New-FPSGameRow 'Video' 'Distance etendue / ombres etendues / ombres longues' '0 % / 0 % / Desactive' 'Cout important pour un gain visuel faible.' 'Guides'),
    (New-FPSGameRow 'Video' 'Qualite des textures' 'Normale (Elevee si VRAM >= 4 Go)' 'Depasser la VRAM provoque des saccades.' 'Guides'),
    (New-FPSGameRow 'Video' 'Qualite des ombres' 'Normale' 'Les ombres Tres elevee/Douces coutent cher.' 'Guides'),
    (New-FPSGameRow 'Video' 'Ombres douces' 'Nettes (Sharp)' 'Moins de cout GPU.' 'Guides'),
    (New-FPSGameRow 'Video' 'Reflets / Eau / Particules / Herbe / Post-traitement' 'Normal' 'L''herbe et les reflets sont parmi les plus gourmands.' 'Guides'),
    (New-FPSGameRow 'Video' 'MSAA / MSAA reflets' 'Desactive' 'Tres gourmand ; utiliser FXAA a la place si besoin.' 'Guides'),
    (New-FPSGameRow 'Video' 'Occlusion ambiante / Tessellation' 'Desactive' 'Gain de FPS notable, rendu peu affecte.' 'Guides'),
    (New-FPSGameRow 'Video' 'Filtrage anisotrope' 'x4' 'Cout faible, texture plus nette.' 'Guides')
)

# --------------------------------------------------------------------------
# Catalogue des jeux
# --------------------------------------------------------------------------

$script:FPSGames = @(
    @{
        Id = 'cs2'; Name = 'Counter-Strike 2'; Genre = 'FPS tactique'; Launcher = 'Steam'
        SteamAppId = 730; SteamExes = @('game\bin\win64\cs2.exe')
        Process = 'cs2'
        Autoexec = @{
            RelPath = 'game\csgo\cfg\autoexec.cfg'
            Lines   = @('fps_max 0')
        }
        Launch = @{
            Text  = '-high +exec autoexec.cfg'
            Where = 'Steam > Bibliotheque > Counter-Strike 2 > Proprietes > Options de lancement'
        }
        Settings = @(
            (New-FPSGameRow 'Video' 'Resolution' '1280x960 (4:3 etire) ou native 1920x1080' 'Plus de la moitie des pros jouent en 4:3 etire ; question de preference et de gain de FPS.' 'Guides'),
            (New-FPSGameRow 'Video' 'Mode d''affichage' 'Plein ecran' 'Chemin de rendu le plus direct.' 'Guides'),
            (New-FPSGameRow 'Video' 'V-Sync' 'Desactive' 'Ajoute de la latence.' 'Guides'),
            (New-FPSGameRow 'Video' 'NVIDIA Reflex' 'Active (ou Active + Boost)' 'Reduit la latence de rendu sur cartes NVIDIA.' 'Editeur'),
            (New-FPSGameRow 'Video' 'Anti-aliasing' 'CMAA2' 'Le moins couteux ; MSAA 4x seulement si le GPU a de la marge.' 'Guides'),
            (New-FPSGameRow 'Video' 'Ombres globales' 'Bas' 'Les ombres des joueurs restent affichees ; plus haut coute des FPS.' 'Guides'),
            (New-FPSGameRow 'Video' 'Ombres dynamiques' 'Toutes' 'Garde visibles les ombres ennemies a distance (Soleil seul les retire).' 'Guides'),
            (New-FPSGameRow 'Video' 'Detail des modeles / textures' 'Bas ou Moyen (selon la VRAM)' 'Surtout visuel.' 'Guides'),
            (New-FPSGameRow 'Video' 'Detail des shaders / particules' 'Bas' 'Gain de FPS, fumees et molotovs moins charges.' 'Guides'),
            (New-FPSGameRow 'Video' 'Occlusion ambiante' 'Desactivee' 'Gros cout, purement cosmetique.' 'Guides'),
            (New-FPSGameRow 'Video' 'HDR' 'Qualite' 'Le mode Performance ajoute un filtre granuleux.' 'Guides'),
            (New-FPSGameRow 'Video' 'FidelityFX Super Resolution' 'Desactive' 'Rend les ennemis lointains flous.' 'Guides'),
            (New-FPSGameRow 'Video' 'Contraste des joueurs' 'Active' 'Meilleure visibilite sans cout.' 'Guides'),
            (New-FPSGameRow 'Video' 'fps_max' '0 (illimite) ; si frametimes irreguliers : legerement au-dessus de la frequence de l''ecran' 'Le cap se regle en console / autoexec.' 'Guides'),
            (New-FPSGameRow 'Windows' 'Vitesse du pointeur' '6/11, precision du pointeur desactivee' 'Entree brute forcee dans CS2.' 'Guides'),
            (New-FPSGameRow 'Attention' 'Options de lancement inutiles' '-novid, -tickrate, -d3d9ex, -limitvsconst' 'Sans effet dans CS2 (le tick rate est impose par le serveur).' 'Guides'),
            (New-FPSGameRow 'Attention' '-insecure / -vulkan' 'A eviter' '-insecure desactive VAC et bloque le matchmaking ; -vulkan est un test de depannage.' 'Guides'),
            (New-FPSGameRow 'Attention' 'Position de Valve' 'Les options de lancement sont facultatives' 'Valve teste surtout la configuration par defaut ; limiter la liste a 3-5 options.' 'Guides')
        )
    },
    @{
        Id = 'valorant'; Name = 'VALORANT'; Genre = 'FPS tactique'; Launcher = 'Riot'
        Paths = @('{D}Riot Games\VALORANT\live\ShooterGame\Binaries\Win64\VALORANT-Win64-Shipping.exe')
        Process = 'VALORANT-Win64-Shipping'
        Launch = $null
        Settings = @(
            (New-FPSGameRow 'Video' 'Resolution / mode' 'Native, plein ecran' 'Les pros jouent en 1920x1080 plein ecran ; le 4:3 etire est une preference.' 'Guides'),
            (New-FPSGameRow 'Video' 'Limiter les FPS' 'Desactive (illimite)' 'Frequence d''image la plus haute ; si instable, viser un cap stable.' 'Guides'),
            (New-FPSGameRow 'Video' 'Rendu multithread' 'Active' 'Repartit le travail de rendu sur plusieurs coeurs.' 'Guides'),
            (New-FPSGameRow 'Video' 'Qualite materiaux / details / interface' 'Bas' 'Quasi tous les pros jouent tout au minimum.' 'Guides'),
            (New-FPSGameRow 'Video' 'Qualite des textures' 'Bas (Moyen si VRAM >= 4 Go)' 'Les avis divergent ; faible cout sur GPU recent.' 'Guides'),
            (New-FPSGameRow 'Video' 'Vignettage, Bloom, Distorsion' 'Desactives' 'Effets purement visuels, cout CPU/GPU.' 'Guides'),
            (New-FPSGameRow 'Video' 'Ombres projetees / ombres premiere personne' 'Desactivees' 'Aucun impact sur le gameplay.' 'Guides'),
            (New-FPSGameRow 'Video' 'Anti-aliasing / filtrage anisotrope' 'Aucun / 1x' 'Le plus leger.' 'Guides'),
            (New-FPSGameRow 'Video' 'Ameliorer la clarte / nettete experimentale' 'Desactive' 'Cout sans benefice de gameplay.' 'Guides'),
            (New-FPSGameRow 'Video' 'NVIDIA Reflex' 'Active + Boost' 'Moins de latence de rendu.' 'Editeur'),
            (New-FPSGameRow 'Attention' 'Anti-cheat Vanguard' 'Aucune modification de fichiers ni de priorite' 'Vanguard peut refuser le lancement ; seul le reglage Windows de preference GPU est applique.' 'Editeur'),
            (New-FPSGameRow 'Attention' 'Windows 11' 'TPM 2.0 et Secure Boot doivent rester actifs' 'Requis par Vanguard ; non modifies par cet outil.' 'Editeur'),
            (New-FPSGameRow 'Attention' 'Stabilite' 'Preferer un 120 FPS stable a un 180 FPS instable' 'Les chutes pendant les combats nuisent plus que la moyenne.' 'Guides')
        )
    },
    @{
        Id = 'fortnite'; Name = 'Fortnite'; Genre = 'Battle royale'; Launcher = 'Epic'
        EpicApp = 'Fortnite'; EpicExes = @('FortniteGame\Binaries\Win64\FortniteClient-Win64-Shipping.exe')
        Paths = @('{D}Program Files\Epic Games\Fortnite\FortniteGame\Binaries\Win64\FortniteClient-Win64-Shipping.exe')
        Process = 'FortniteClient-Win64-Shipping'
        Launch = $null
        Settings = @(
            (New-FPSGameRow 'Video' 'Moteur de rendu' 'Mode Performance (meilleur gain de FPS)' 'Epic le recommande pour le competitif ; DirectX 11 = stable, DirectX 12 = a tester sur CPU recent.' 'Editeur'),
            (New-FPSGameRow 'Video' 'Resolution 3D' '100 %' 'Reduire floute les ennemis lointains ; a ne baisser qu''en dernier recours.' 'Guides'),
            (New-FPSGameRow 'Video' 'Distance d''affichage' 'Epique (Moyenne si CPU limite)' 'Permet de voir les ennemis au loin.' 'Guides'),
            (New-FPSGameRow 'Video' 'Ombres' 'Desactivees' 'Gros gain de FPS, peu d''impact visuel utile.' 'Guides'),
            (New-FPSGameRow 'Video' 'Anti-aliasing' 'Desactive' 'Gain de FPS (ou TSR si besoin de nettete).' 'Guides'),
            (New-FPSGameRow 'Video' 'Textures' 'Basses a Moyennes selon la VRAM' 'Garder une VRAM suffisante evite les saccades.' 'Guides'),
            (New-FPSGameRow 'Video' 'Effets / post-traitement' 'Bas' 'Moins de bruit visuel pendant les combats.' 'Guides'),
            (New-FPSGameRow 'Video' 'NVIDIA Reflex' 'Active + Boost' 'Moins de latence.' 'Editeur'),
            (New-FPSGameRow 'Video' 'Limite de FPS' 'Frequence de l''ecran (ou illimite)' 'Evite les variations de frametime.' 'Guides'),
            (New-FPSGameRow 'Attention' 'Apres une mise a jour' 'Laisser la compilation des shaders se terminer' 'Les saccades juste apres une MAJ viennent du cache de shaders, pas d''un probleme du PC.' 'Guides'),
            (New-FPSGameRow 'Attention' 'Gains annonces (x2-x3)' 'Non verifies' 'Aucun benchmark controle publie ; tester soi-meme a reglages identiques.' 'Guides')
        )
    },
    @{
        Id = 'fivem'; Name = 'FiveM (GTA V RP)'; Genre = 'GTA RP / serveurs modes'; Launcher = 'FiveM'
        Paths = @('%LOCALAPPDATA%\FiveM\FiveM.exe')
        Process = 'FiveM'
        CachePaths = @('%LOCALAPPDATA%\FiveM\FiveM.app\data\server-cache', '%LOCALAPPDATA%\FiveM\FiveM.app\data\server-cache-priv')
        Launch = $null
        Settings = $script:FPSGtaRows + @(
            (New-FPSGameRow 'Systeme' 'Cache serveur FiveM' 'Vider server-cache et server-cache-priv en cas de saccades' 'Recree automatiquement a la connexion ; corrige les caches corrompus (action disponible ci-dessous).' 'Communaute'),
            (New-FPSGameRow 'Systeme' 'Le serveur compte autant que le PC' 'Beaucoup de ressources / vehicules modes = FPS bas' 'Les FPS dependent fortement du serveur choisi, pas seulement de vos reglages.' 'Guides'),
            (New-FPSGameRow 'Attention' 'Packs FPS "craques" / scripts payants' 'Ne pas utiliser' 'Les packs pirates peuvent contenir des malwares ; les gains annonces des vendeurs ne sont pas verifies.' 'Guides')
        )
    },
    @{
        Id = 'gtav'; Name = 'GTA V (solo / Online)'; Genre = 'Monde ouvert'; Launcher = 'Steam'
        SteamAppId = 271590; SteamExes = @('GTA5.exe')
        Paths = @('{D}Program Files\Rockstar Games\Grand Theft Auto V\GTA5.exe')
        Process = 'GTA5'
        Launch = $null
        Settings = $script:FPSGtaRows
    },
    @{
        Id = 'gmod'; Name = 'Garry''s Mod'; Genre = 'Bac a sable'; Launcher = 'Steam'
        SteamAppId = 4000; SteamExes = @('bin\win64\gmod.exe', 'hl2.exe')
        Process = 'gmod'
        Autoexec = @{
            RelPath = 'garrysmod\cfg\autoexec.cfg'
            Lines   = @('gmod_mcore_test 1', 'mat_queue_mode 2', 'cl_threaded_bone_setup 1', 'cl_threaded_client_leaf_system 1', 'r_threaded_client_shadow_manager 1', 'r_threaded_particles 1', 'r_threaded_renderables 1')
        }
        Launch = @{
            Text  = '-high -novid -nojoy +exec autoexec.cfg'
            Where = 'Steam > Bibliotheque > Garry''s Mod > Proprietes > Options de lancement'
        }
        Settings = @(
            (New-FPSGameRow 'Video' 'Detail des modeles / textures' 'Bas / Bas ou Moyen' 'Moins de charge CPU et GPU.' 'Guides'),
            (New-FPSGameRow 'Video' 'Detail des ombres / shaders' 'Bas' 'Gain de FPS sur grandes cartes.' 'Guides'),
            (New-FPSGameRow 'Video' 'Detail de l''eau' 'Reflets simples' 'Les reflets complets du monde coutent cher.' 'Guides'),
            (New-FPSGameRow 'Video' 'Correction des couleurs / HDR' 'Desactivee / Aucun' 'Passes de rendu supplementaires.' 'Guides'),
            (New-FPSGameRow 'Video' 'Anti-aliasing / filtrage' 'Aucun / Bilineaire ou Trilineaire' 'Le plus leger.' 'Guides'),
            (New-FPSGameRow 'Console' 'autoexec.cfg (bouton Appliquer)' 'gmod_mcore_test 1, mat_queue_mode 2, cl_threaded_* 1' 'Active le rendu multithread du moteur Source ; pas d''effet pro verifie, peut etre instable selon la version : annuler via Restauration en cas de plantage.' 'Communaute'),
            (New-FPSGameRow 'Systeme' 'Branche x86-64 (Steam > Proprietes > Betas)' 'A essayer' 'Version 64 bits : meilleure gestion memoire des gros serveurs avec addons.' 'Communaute'),
            (New-FPSGameRow 'Attention' 'Les addons Workshop sont le premier facteur de FPS' 'Desabonner les addons inutiles ; tester avec -noworkshop / -noaddons' 'Les scripts Lua clients des serveurs et addons pesent plus que les reglages video.' 'Editeur'),
            (New-FPSGameRow 'Attention' 'Reglages de graphismes via console' 'Eviter les commandes necessitant sv_cheats 1' 'Inutilisables sur serveur et risque de kick.' 'Communaute')
        )
    },
    @{
        Id = 'roblox'; Name = 'Roblox'; Genre = 'Plateforme de jeux'; Launcher = 'Roblox'
        Paths = @('%LOCALAPPDATA%\Roblox\Versions\*\RobloxPlayerBeta.exe')
        Process = 'RobloxPlayerBeta'
        Launch = $null
        Settings = @(
            (New-FPSGameRow 'Video' 'Mode graphique' 'Manuel' 'Permet de fixer le niveau de qualite au lieu de l''automatique.' 'Guides'),
            (New-FPSGameRow 'Video' 'Niveau de qualite graphique' '1 a 3 (jeux competitifs / CPU faible)' 'Reduit ombres, effets et distance de rendu.' 'Guides'),
            (New-FPSGameRow 'Video' 'Limite de FPS' 'Frequence de l''ecran (reglage du client si disponible)' 'Le plafond de 60 FPS est leve par une option du client sur les versions recentes.' 'Communaute'),
            (New-FPSGameRow 'Attention' 'Fichier ClientAppSettings.json / FFlags' 'NON modifie par cet outil' 'Aucune documentation officielle de Roblox n''autorise ces reglages avec le client protege (Hyperion).' 'Communaute'),
            (New-FPSGameRow 'Attention' 'FPS unlockers tiers' 'A eviter' 'Certains modifient la memoire du client ; risque de blocage de compte et d''erreurs.' 'Communaute'),
            (New-FPSGameRow 'Attention' 'Preference GPU' 'Chemin dependant de la version' 'Le dossier de version change a chaque mise a jour : la preference doit etre reappliquee apres MAJ.' 'Guides')
        )
    },
    @{
        Id = 'apex'; Name = 'Apex Legends'; Genre = 'Battle royale FPS'; Launcher = 'Steam'
        SteamAppId = 1172470; SteamExes = @('r5apex_dx12.exe', 'r5apex.exe')
        Process = 'r5apex'
        Launch = @{
            Text  = '-novid +fps_max unlimited'
            Where = 'Steam > Bibliotheque > Apex Legends > Proprietes > Options de lancement (EA App : Parametres du jeu)'
        }
        Settings = @(
            (New-FPSGameRow 'Video' 'Mode d''affichage' 'Plein ecran' 'Meilleure latence.' 'Guides'),
            (New-FPSGameRow 'Video' 'V-Sync' 'Desactive' 'Ajoute de la latence.' 'Guides'),
            (New-FPSGameRow 'Video' 'Anti-aliasing' 'Aucun' 'Recommande par EA pour les FPS.' 'Editeur'),
            (New-FPSGameRow 'Video' 'Detail des modeles' 'Bas' 'Recommande par EA.' 'Editeur'),
            (New-FPSGameRow 'Video' 'Detail des effets' 'Bas' 'Recommande par EA.' 'Editeur'),
            (New-FPSGameRow 'Video' 'Ombres de spots dynamiques' 'Desactivees' 'Recommande par EA.' 'Editeur'),
            (New-FPSGameRow 'Video' 'Resolution adaptative (cible FPS)' 'Desactivee' 'EA : a n''activer qu''en cas de chutes frequentes.' 'Editeur'),
            (New-FPSGameRow 'Video' 'Budget de streaming des textures' 'Adapte a la VRAM (Bas/Moyen)' 'Eviter de depasser la VRAM disponible.' 'Guides'),
            (New-FPSGameRow 'Video' 'Occlusion ambiante / eclairage volumetrique' 'Desactives' 'Cout eleve.' 'Guides'),
            (New-FPSGameRow 'Video' 'Detail des ombres du soleil / couverture' 'Bas' 'Cout eleve en exterieur.' 'Guides'),
            (New-FPSGameRow 'Video' 'Champ de vision (FOV)' '90-100' 'Un FOV plus grand coute des FPS ; preference.' 'Guides'),
            (New-FPSGameRow 'Attention' 'Cap de FPS' '+fps_max <valeur> ou unlimited' 'EA indique ce parametre de lancement ; un cap trop haut peut poser des problemes de performance.' 'Editeur')
        )
    },
    @{
        Id = 'r6'; Name = 'Rainbow Six Siege'; Genre = 'FPS tactique'; Launcher = 'Steam'
        SteamAppId = 359550; SteamExes = @('RainbowSix.exe', 'RainbowSix_Vulkan.exe')
        Paths = @('{D}Program Files (x86)\Ubisoft\Ubisoft Game Launcher\games\Tom Clancy''s Rainbow Six Siege\RainbowSix.exe')
        Process = 'RainbowSix'
        Launch = $null
        Settings = @(
            (New-FPSGameRow 'Video' 'Textures' 'Elevees' 'Les trous des murs destructibles restent lisibles (conseil d''un pro).' 'Guides'),
            (New-FPSGameRow 'Video' 'Qualite LOD' 'Elevee' 'Distance de traitement de la geometrie lointaine ; conseille comme minimum.' 'Guides'),
            (New-FPSGameRow 'Video' 'Qualite des ombres' 'Moyenne' 'En Basse, les ombres des joueurs ne sont pas traitees.' 'Guides'),
            (New-FPSGameRow 'Video' 'Effets de lentille, reflets, occlusion ambiante, anti-aliasing' 'Desactives / Bas' 'Sans interet pour le gameplay.' 'Guides'),
            (New-FPSGameRow 'Video' 'Format d''ecran / FOV' '16:9 ou 4:3 ; FOV 75-90 (87 avec le 4:3)' 'Preference ; reduire le FOV quand on elargit le format.' 'Guides'),
            (New-FPSGameRow 'Video' 'API graphique' 'DirectX 11 (Vulkan a tester)' 'Vulkan se lance par une version dediee ; resultats variables selon le GPU.' 'Guides'),
            (New-FPSGameRow 'Video' 'NVIDIA Reflex' 'Active' 'Moins de latence.' 'Editeur'),
            (New-FPSGameRow 'Attention' 'Cap de FPS dans GameSettings.ini' 'Verifier FPSLimit (0 = illimite)' 'Fichier : Documents\My Games\Rainbow Six - Siege\<id>\GameSettings.ini ; non modifie par l''outil (plusieurs profils, BattlEye).' 'Guides')
        )
    },
    @{
        Id = 'ow2'; Name = 'Overwatch 2'; Genre = 'FPS hero shooter'; Launcher = 'Battle.net'
        Paths = @('{D}Program Files (x86)\Overwatch\_retail_\Overwatch.exe', '{D}Program Files\Overwatch\_retail_\Overwatch.exe')
        Process = 'Overwatch'
        Launch = $null
        Settings = @(
            (New-FPSGameRow 'Video' 'Mode d''affichage' 'Plein ecran' 'Meilleure latence.' 'Guides'),
            (New-FPSGameRow 'Video' 'Echelle de rendu' '100 % (dynamique desactivee)' 'Evite le flou et les variations de nettete.' 'Guides'),
            (New-FPSGameRow 'Video' 'Qualite graphique' 'Basse (preset)' 'Le plus d''FPS ; chaque option detaillee en Bas.' 'Guides'),
            (New-FPSGameRow 'Video' 'Ombres / details de modeles / refraction / brouillard local' 'Bas' 'Peu d''impact visuel utile.' 'Guides'),
            (New-FPSGameRow 'Video' 'Anti-aliasing' 'Desactive ou FXAA' 'Moins de charge GPU.' 'Guides'),
            (New-FPSGameRow 'Video' 'Reduire la mise en memoire tampon' 'Active' 'Reduit la latence.' 'Guides'),
            (New-FPSGameRow 'Video' 'NVIDIA Reflex' 'Active' 'Moins de latence.' 'Editeur'),
            (New-FPSGameRow 'Video' 'Entree souris haute precision' 'Active' 'Meilleure precision.' 'Guides'),
            (New-FPSGameRow 'Video' 'Limite de FPS' 'Personnalisee (>= refresh)' 'Evite la limite par defaut basee sur l''affichage.' 'Guides')
        )
    },
    @{
        Id = 'rocketleague'; Name = 'Rocket League'; Genre = 'Sport / vehicules'; Launcher = 'Steam'
        SteamAppId = 252950; SteamExes = @('Binaries\Win64\RocketLeague.exe')
        Paths = @('{D}Program Files\Epic Games\rocketleague\Binaries\Win64\RocketLeague.exe')
        Process = 'RocketLeague'
        Launch = $null
        Settings = @(
            (New-FPSGameRow 'Video' 'Qualite de rendu / details (textures, monde, particules)' 'Performance (la plus basse)' 'Le plus d''FPS et d''images stables.' 'Communaute'),
            (New-FPSGameRow 'Video' 'Intensite des effets' 'Basse' 'Moins de bruit visuel.' 'Communaute'),
            (New-FPSGameRow 'Video' 'Anti-aliasing, bloom, reflets de lentille, profondeur de champ, flou de mouvement' 'Desactives' 'Aucun benefice competitif.' 'Communaute'),
            (New-FPSGameRow 'Video' 'Ombres dynamiques / occlusion ambiante' 'Desactivees' 'Gain de FPS.' 'Communaute'),
            (New-FPSGameRow 'Video' 'V-Sync' 'Desactive' 'Latence.' 'Guides'),
            (New-FPSGameRow 'Video' 'FPS max' 'Frequence de l''ecran ou 250' 'Physique a 120 Hz : au-dela, le gain est surtout de fluidite.' 'Communaute')
        )
    },
    @{
        Id = 'lol'; Name = 'League of Legends'; Genre = 'MOBA'; Launcher = 'Riot'
        Paths = @('{D}Riot Games\League of Legends\Game\League of Legends.exe')
        Process = 'League of Legends'
        Launch = $null
        Settings = @(
            (New-FPSGameRow 'Video' 'Qualite des personnages / de l''environnement' 'Tres basse / Basse' 'Le jeu est surtout limite par le CPU.' 'Guides'),
            (New-FPSGameRow 'Video' 'Ombres / effets' 'Desactives / Bas' 'Moins de charge.' 'Guides'),
            (New-FPSGameRow 'Video' 'Limite de FPS' 'Frequence de l''ecran ou illimite' 'Fluidite.' 'Guides'),
            (New-FPSGameRow 'Video' 'V-Sync / anti-aliasing' 'Desactives' 'Latence.' 'Guides'),
            (New-FPSGameRow 'Attention' 'Anti-cheat Vanguard' 'Aucune modification de fichiers' 'Seul le reglage Windows de preference GPU est applique.' 'Editeur')
        )
    }
)

# --------------------------------------------------------------------------
# Detection
# --------------------------------------------------------------------------

function Get-FPSGameCatalog { return @($script:FPSGames) }

function Get-FPSGameById {
    param([Parameter(Mandatory)][string]$Id)
    foreach ($g in $script:FPSGames) { if ($g.Id -eq $Id) { return $g } }
    return $null
}

function Get-FPSSteamLibraries {
    <# Dossiers de bibliotheque Steam (lecture seule : registre + libraryfolders.vdf). #>
    $libs = @()
    $steam = $null
    try { $steam = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath } catch { }
    if (-not $steam) { try { $steam = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' -ErrorAction Stop).InstallPath } catch { } }
    if (-not $steam) { return @() }
    $steam = ([string]$steam) -replace '/', '\'
    $libs += $steam
    $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        try {
            $raw = Get-Content -LiteralPath $vdf -Raw -ErrorAction Stop
            foreach ($m in [regex]::Matches($raw, '"path"\s+"([^"]+)"')) { $libs += ($m.Groups[1].Value -replace '\\\\', '\') }
        }
        catch { Write-FPSLog 'DEBUG' ("libraryfolders.vdf illisible : {0}" -f $_.Exception.Message) }
    }
    return @($libs | Select-Object -Unique)
}

function Get-FPSSteamAppDir {
    param([int]$AppId)
    foreach ($lib in (Get-FPSSteamLibraries)) {
        $acf = Join-Path $lib ("steamapps\appmanifest_{0}.acf" -f $AppId)
        if (Test-Path -LiteralPath $acf) {
            try {
                $m = [regex]::Match((Get-Content -LiteralPath $acf -Raw -ErrorAction Stop), '"installdir"\s+"([^"]+)"')
                if ($m.Success) {
                    $dir = Join-Path $lib ("steamapps\common\" + $m.Groups[1].Value)
                    if (Test-Path -LiteralPath $dir) { return $dir }
                }
            }
            catch { }
        }
    }
    return $null
}

function Get-FPSEpicAppDir {
    param([string]$AppName)
    $dir = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
    if (-not (Test-Path -LiteralPath $dir)) { return $null }
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.item' -ErrorAction SilentlyContinue)) {
        try {
            $j = Get-Content -LiteralPath $f.FullName -Raw -ErrorAction Stop | ConvertFrom-Json
            if ($j.AppName -eq $AppName -and $j.InstallLocation -and (Test-Path -LiteralPath $j.InstallLocation)) { return [string]$j.InstallLocation }
        }
        catch { }
    }
    return $null
}

function Find-FPSGameInstall {
    <#
    .SYNOPSIS Cherche l'installation d'un jeu. Retourne @{ Installed; ExePath; Dir } (lecture seule).
    #>
    param([Parameter(Mandatory)]$Game)

    $result = @{ Installed = $false; ExePath = $null; Dir = $null }

    # 1) Steam
    if ($Game.SteamAppId) {
        $dir = Get-FPSSteamAppDir -AppId $Game.SteamAppId
        if ($dir) {
            $result.Dir = $dir
            foreach ($rel in @($Game.SteamExes)) {
                $p = Join-Path $dir $rel
                if (Test-Path -LiteralPath $p -PathType Leaf) { $result.Installed = $true; $result.ExePath = $p; return $result }
            }
            $result.Installed = $true   # installe, executable principal introuvable
            return $result
        }
    }

    # 2) Epic
    if ($Game.EpicApp) {
        $dir = Get-FPSEpicAppDir -AppName $Game.EpicApp
        if ($dir) {
            $result.Dir = $dir
            foreach ($rel in @($Game.EpicExes)) {
                $p = Join-Path $dir $rel
                if (Test-Path -LiteralPath $p -PathType Leaf) { $result.Installed = $true; $result.ExePath = $p; return $result }
            }
        }
    }

    # 3) Chemins connus ({D} = racine de chaque disque fixe, variables d'environnement, jokers)
    $roots = @()
    foreach ($d in @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        if ($d.Root -and $d.Root -match '^[A-Za-z]:\\$') { $roots += $d.Root }
    }
    foreach ($pattern in @($Game.Paths)) {
        if ([string]::IsNullOrWhiteSpace($pattern)) { continue }
        $candidates = @()
        if ($pattern -like '{D}*') { foreach ($r in $roots) { $candidates += ($r + $pattern.Substring(3)) } }
        else { $candidates += [Environment]::ExpandEnvironmentVariables($pattern) }
        foreach ($c in $candidates) {
            $hit = @(Get-Item -Path $c -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1)
            if ($hit.Count -gt 0 -and $hit[0]) {
                $result.Installed = $true
                $result.ExePath = $hit[0].FullName
                $result.Dir = Split-Path -Parent $hit[0].FullName
                return $result
            }
        }
    }
    return $result
}

function Get-FPSGameInstalls {
    <# Detecte tous les jeux du catalogue (resultat en cache dans $script:FPSGameInstalls). #>
    param([switch]$Refresh)
    if ($Refresh) { $script:FPSGameInstalls = @{} }
    foreach ($g in $script:FPSGames) {
        if (-not $script:FPSGameInstalls.ContainsKey($g.Id)) {
            $script:FPSGameInstalls[$g.Id] = Find-FPSGameInstall -Game $g
            Invoke-FPSPump
        }
    }
    return $script:FPSGameInstalls
}

# --------------------------------------------------------------------------
# Etat actuel (lecture seule)
# --------------------------------------------------------------------------

$script:FPSGameMarkerBegin = '// FPSBOOST-BEGIN (genere par FPSBoost Ultimate - supprimable via Restauration)'
$script:FPSGameMarkerEnd   = '// FPSBOOST-END'
$script:FPSFsoFlag         = 'DISABLEDXMAXIMIZEDWINDOWEDMODE'

function Get-FPSGameAutoexecPath {
    param($Game, $Install)
    if (-not $Game.Autoexec -or -not $Install.Dir) { return $null }
    return (Join-Path $Install.Dir $Game.Autoexec.RelPath)
}

function Get-FPSGameStatus {
    <# Etat des optimisations Windows / fichiers d'un jeu. Retourne un objet (lecture seule). #>
    param([Parameter(Mandatory)]$Game, [Parameter(Mandatory)]$Install)

    $gpu = 'N/A'; $fso = 'N/A'; $cfg = 'N/A'
    if ($Install.ExePath) {
        $gpu = 'Non applique'; $fso = 'Non applique'
        try {
            $v = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' -Name $Install.ExePath -ErrorAction Stop).($Install.ExePath)
            if ($v -match 'GpuPreference=2') { $gpu = 'Applique (hautes performances)' } elseif ($v) { $gpu = "Autre : $v" }
        } catch { }
        try {
            $v = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers' -Name $Install.ExePath -ErrorAction Stop).($Install.ExePath)
            if ($v -match $script:FPSFsoFlag) { $fso = 'Applique' }
        } catch { }
    }
    $path = Get-FPSGameAutoexecPath -Game $Game -Install $Install
    if ($path) {
        $cfg = 'Non applique'
        if (Test-Path -LiteralPath $path) {
            $txt = Get-Content -LiteralPath $path -Raw -ErrorAction SilentlyContinue
            if ($txt -and $txt.Contains($script:FPSGameMarkerBegin)) { $cfg = 'Applique' }
        }
    }
    return [pscustomobject]@{ Gpu = $gpu; Fso = $fso; Config = $cfg }
}

function Get-FPSGameDetailRows {
    <# Lignes d'affichage (Group, Name, Value, Why, Source) : lancement + reglages + commun. #>
    param([Parameter(Mandatory)]$Game)
    $rows = @()
    if ($Game.Launch) {
        $rows += (New-FPSGameRow 'Lancement' 'Options de lancement Steam' $Game.Launch.Text ("A coller dans : " + $Game.Launch.Where + " (bouton Copier).") 'Guides')
    }
    $rows += @($Game.Settings)
    $rows += @($script:FPSGameCommonRows)
    return $rows
}

# --------------------------------------------------------------------------
# Application (reversible)
# --------------------------------------------------------------------------

function Set-FPSGameAutoexec {
    <# Cree ou complete autoexec.cfg avec un bloc balise. Ancienne version sauvegardee. #>
    param([Parameter(Mandatory)]$Game, [Parameter(Mandatory)]$Install)

    $path = Get-FPSGameAutoexecPath -Game $Game -Install $Install
    if (-not $path) { return }
    $block = $script:FPSGameMarkerBegin + "`r`n" + ((@($Game.Autoexec.Lines)) -join "`r`n") + "`r`n" + $script:FPSGameMarkerEnd + "`r`n"

    $existed = Test-Path -LiteralPath $path -PathType Leaf
    $original = ''
    if ($existed) { $original = [string](Get-Content -LiteralPath $path -Raw -ErrorAction SilentlyContinue) }

    # Retire un ancien bloc FPSBoost avant d'ajouter le nouveau
    $pattern = '(?s)' + [regex]::Escape($script:FPSGameMarkerBegin) + '.*?' + [regex]::Escape($script:FPSGameMarkerEnd) + '\r?\n?'
    $clean = [regex]::Replace($original, $pattern, '')
    if ($clean.Length -gt 0 -and -not $clean.EndsWith("`n")) { $clean += "`r`n" }
    $newContent = $clean + $block

    if ($script:FPS.DryRun) {
        Write-FPSLog 'SIM' ("Ecrirait {0} ({1} lignes FPSBoost ; fichier {2})" -f $path, @($Game.Autoexec.Lines).Count, $(if ($existed) { 'existant, complete' } else { 'nouveau' }))
        return
    }

    $backup = $null
    if ($existed -and $script:FPS.SessionDir) {
        $dir = Join-Path $script:FPS.SessionDir 'GameFiles'
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $backup = Join-Path $dir ('{0}_autoexec.cfg.bak' -f $Game.Id)
        Copy-Item -LiteralPath $path -Destination $backup -Force
    }
    Add-FPSManifestEntry @{ Type = 'GameFile'; Game = $Game.Name; Path = $path; Existed = $existed; BackupFile = $backup; Reason = 'autoexec.cfg (reglages moteur)' }

    $parent = Split-Path -Parent $path
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    [System.IO.File]::WriteAllText($path, $newContent, (New-Object System.Text.UTF8Encoding($false)))
    Write-FPSLog 'OK' ("autoexec.cfg ecrit : {0}" -f $path)
}

function Restore-FPSGameFileEntry {
    <# Restaure une entree GameFile du manifeste (utilise par Restore.ps1). #>
    param([Parameter(Mandatory)]$Entry)
    if ($Entry.Existed) {
        if ($Entry.BackupFile -and (Test-Path -LiteralPath $Entry.BackupFile)) {
            Copy-Item -LiteralPath $Entry.BackupFile -Destination $Entry.Path -Force
            Write-FPSLog 'OK' ("Fichier restaure : {0}" -f $Entry.Path)
        }
        else { throw "Sauvegarde introuvable pour $($Entry.Path)" }
    }
    else {
        if (Test-Path -LiteralPath $Entry.Path) {
            Remove-Item -LiteralPath $Entry.Path -Force
            Write-FPSLog 'OK' ("Fichier cree par FPSBoost supprime : {0}" -f $Entry.Path)
        }
    }
}

function Set-FPSGameFsoFlag {
    param([Parameter(Mandatory)][string]$ExePath)
    $key = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
    $flags = @()
    try {
        $cur = (Get-ItemProperty -LiteralPath $key -Name $ExePath -ErrorAction Stop).($ExePath)
        foreach ($t in ([string]$cur -split '\s+')) { if ($t -and $t -ne '~') { $flags += $t } }
    } catch { }
    if ($flags -notcontains $script:FPSFsoFlag) { $flags += $script:FPSFsoFlag }
    Set-RegTracked -Path $key -Name $ExePath -Value ('~ ' + ($flags -join ' ')) -Kind String -Reason 'Desactiver les optimisations plein ecran pour ce jeu'
}

function Invoke-FPSGameOptimize {
    <#
    .SYNOPSIS Applique les optimisations Windows / fichiers choisies a un ou plusieurs jeux
              (une seule session de sauvegarde). Retourne le nom de session.
    #>
    param(
        [Parameter(Mandatory)][string[]]$GameId,
        [switch]$GpuPref,
        [switch]$DisableFso,
        [switch]$WriteConfig,
        [switch]$CleanCache,
        [switch]$DryRun
    )

    if (-not $DryRun) { Assert-Admin }
    New-FPSSession -DryRun:$DryRun
    $installs = Get-FPSGameInstalls

    foreach ($id in $GameId) {
        $g = Get-FPSGameById -Id $id
        if (-not $g) { Write-FPSLog 'WARN' ("Jeu inconnu : {0}" -f $id); continue }
        $inst = $installs[$id]
        if (-not $inst -or -not $inst.Installed) { Write-FPSLog 'WARN' ("{0} : non detecte, ignore." -f $g.Name); continue }
        Write-FPSLog 'INFO' ("--- {0} ---" -f $g.Name)

        if ($GpuPref) {
            $null = Invoke-FPSStep -Name ("{0} : preference GPU" -f $g.Name) -Action {
                if (-not $inst.ExePath) { throw 'Executable principal introuvable.' }
                Set-RegTracked -Path 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' -Name $inst.ExePath -Value 'GpuPreference=2;' -Kind String -Reason ("GPU hautes performances : {0}" -f $g.Name)
            }
        }
        if ($DisableFso) {
            $null = Invoke-FPSStep -Name ("{0} : optimisations plein ecran" -f $g.Name) -Action {
                if (-not $inst.ExePath) { throw 'Executable principal introuvable.' }
                Set-FPSGameFsoFlag -ExePath $inst.ExePath
            }
        }
        if ($WriteConfig -and $g.Autoexec) {
            $null = Invoke-FPSStep -Name ("{0} : autoexec.cfg" -f $g.Name) -Action { Set-FPSGameAutoexec -Game $g -Install $inst }
        }
        if ($CleanCache -and $g.CachePaths) {
            foreach ($cp in @($g.CachePaths)) {
                $path = [Environment]::ExpandEnvironmentVariables($cp)
                $null = Invoke-FPSStep -Name ("{0} : cache" -f $g.Name) -Action { Clear-FPSFolderContents -Path $path -Label ("Cache " + $g.Name) }
            }
        }
    }
    Save-FPSManifest
    Write-FPSLog 'OK' ("Jeux traites. Session : {0}{1}" -f $script:FPS.Session, $(if ($DryRun) { ' (simulation)' } else { '' }))
    return $script:FPS.Session
}

# --------------------------------------------------------------------------
# Export du guide
# --------------------------------------------------------------------------

function Format-FPSGameGuideText {
    param([Parameter(Mandatory)]$Game, $Install)
    $t = New-Object System.Text.StringBuilder
    [void]$t.AppendLine(('=== {0} ({1}) ===' -f $Game.Name, $Game.Genre))
    if ($Install -and $Install.Installed) { [void]$t.AppendLine(('Installe : {0}' -f $(if ($Install.ExePath) { $Install.ExePath } else { $Install.Dir }))) }
    else { [void]$t.AppendLine('Installe : non detecte') }
    $group = ''
    foreach ($r in (Get-FPSGameDetailRows -Game $Game)) {
        if ($r.Group -ne $group) { $group = $r.Group; [void]$t.AppendLine(''); [void]$t.AppendLine(('[{0}]' -f $group)) }
        [void]$t.AppendLine(('  - {0} : {1}' -f $r.Name, $r.Value))
        [void]$t.AppendLine(('      {0} (source : {1})' -f $r.Why, $r.Source))
    }
    [void]$t.AppendLine('')
    return $t.ToString()
}

function Save-FPSGameGuide {
    <# Ecrit Reports\Guide_Jeux_<date>.txt (tous les jeux). Retourne le chemin. #>
    param([string]$Path)
    if (-not $Path) { $Path = Join-Path $script:FPS.ReportDir ('Guide_Jeux_{0}.txt' -f (Get-Date -Format 'yyyyMMdd_HHmmss')) }
    $installs = Get-FPSGameInstalls
    $t = New-Object System.Text.StringBuilder
    [void]$t.AppendLine('FPSBoost Ultimate - Guide des reglages par jeu')
    [void]$t.AppendLine('Sources : Editeur = documentation officielle ; Guides = guides / pros (non mesure) ; Communaute = forums (a tester).')
    [void]$t.AppendLine('')
    foreach ($g in $script:FPSGames) { [void]$t.AppendLine((Format-FPSGameGuideText -Game $g -Install $installs[$g.Id])) }
    Set-Content -LiteralPath $Path -Value $t.ToString() -Encoding UTF8
    Write-FPSLog 'OK' ("Guide des jeux : {0}" -f $Path)
    return $Path
}
