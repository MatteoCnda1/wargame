# Wargame — Architecture technique

> Version 0.1 — 11/12/2026. À lire avec le [GDD](GDD.md) (le jeu) et l'[ASSET_PIPELINE](ASSET_PIPELINE.md) (les assets).

## 1. Stack et versions figées

On ne change pas de version en cours de phase. Toute montée de version se décide et se teste à part.

| Brique | Version | Rôle | État au 11/12/2026 |
|---|---|---|---|
| **Godot** | **4.7.2-stable**, rendu Forward+ (Vulkan) | Moteur | Tous nos plugins ont des builds pour 4.7. La 4.8 est sortie le 10/12/2026 : on l'adoptera après la 4.8.1, une fois les plugins à jour. |
| **Jolt Physics** | Intégré à Godot | Physique | Moteur physique 3D par défaut des nouveaux projets depuis Godot 4.6 |
| **Terrain3D** | 1.1.0 | Terrain | Compatible Godot 4.5 à 4.8 |
| **Recast / Detour** | Via le NavigationServer3D de Godot | Navmesh et évitement entre agents (RVO) | Intégré à Godot. On n'appelle Recast directement que si un besoin le justifie. |
| **LimboAI** | 1.8.1, version GDExtension (compilée pour l'API Godot 4.6+) | IA : arbres de comportement et machines à états | Chargée et testée sous 4.7.2 (phase 0) |
| **Effekseer** | EffekseerForGodot4 1.80.7 | Effets visuels | **Validé en phase 0** sous Godot 4.7.2 et Linux (rendu Forward+ sur RTX 2050). Points connus : bug sur les ombres des projecteurs (issue #11), et une erreur bénigne `Attempt to disconnect a nonexistent connection` à la fermeture en headless. |
| godot_voxel | 1.7x, version GDExtension | Sape et terrain creusable (plus tard) | Version GDExtension expérimentale → essai isolé en phase 8 seulement |
| Sky3D | Dernière version au moment voulu | Cycle jour/nuit (phase 9) | — |
| netfox | Dernière version au moment voulu | Multijoueur (phase 10) | — |
| phantom-camera | Optionnel | Caméras | À évaluer en phase 2 face à une caméra maison |

## 2. Choix techniques et raisons

### 2.1 Langage : GDScript typé, C++ seulement si le profiler l'exige

- On écrit du **GDScript avec typage statique** partout : itération rapide, skills et MCP adaptés.
- 150 unités, c'est jouable en GDScript si on respecte les règles du §3.
- On passe en **C++ (GDExtension)** uniquement les points chauds mesurés au profiler : recherche de cibles, formations, simulation de masse si on vise 250 unités.
- **Pas de C#** : il ajoute une chaîne d'outils sans gain pour notre cas.

### 2.2 Physique (Jolt)

- **Unités** : des `CharacterBody3D` cinématiques, pas des corps rigides.
- **Ragdolls** : `PhysicalBoneSimulator3D`, 20 actifs au maximum. Au-delà, les plus anciens sont figés.
- **Projectiles** : la flèche est simulée par un rayon lancé à chaque tick (balistique calculée par nous), pas par un corps rigide. À l'impact, elle devient un objet statique planté.
- **Débris de destruction** : des corps rigides avec mise en veille et durée de vie limitée.
- **Couches de collision** (noms dans `project.godot`) : 1 = `world` (terrain, grottes, rochers), 2 = `vegetation` (troncs). Les rayons des tests et des projectiles choisissent leurs couches par masque.
- **Troncs d'arbres** : pas de nœud par arbre. `TreeColliders` crée directement dans le PhysicsServer3D un corps statique par carré de 64 m, avec un cylindre par tronc (formes partagées par taille arrondie).
- **Piège Jolt — valeurs NaN** : un seul corps dont une forme contient un NaN a une boîte englobante NaN. Cette boîte masque aux rayons tous les corps qui partagent son nœud dans l'arbre de la broad phase, sans aucun message d'erreur. Ce sont les rayons obliques qui sont touchés ; les requêtes de forme et les rayons alignés sur un axe passent encore. `Terrain3D.data.get_height()` renvoie NaN hors des régions (pas dans les trous : ceux-là se testent avec `get_control_hole()`), et lit la hauteur du pixel sans interpolation, avec jusqu'à 2,5 m d'écart sur les pentes. Pour poser des objets, on utilise `TerrainBuilder.height_at()` (bilinéaire, à 9 cm de la collision près, bornée à la carte) ou un rayon physique ; pour vérifier, un rayon sur la couche `world`. Le constructeur refuse toute hauteur non finie, et le test `every trunk is finite` vérifie les troncs contre la collision.

### 2.3 Coups au corps à corps

- **Traces d'arme** : pendant la fenêtre active d'une attaque, on lance des rayons entre la position précédente et la position actuelle de la lame (de la garde à la pointe).
- **Hitboxes par zone** (tête, torse, bras, jambes), attachées aux os du squelette.
- Plus précis que de simples zones de collision, et indispensable pour le futur combat directionnel.

### 2.4 Navigation (Recast via NavigationServer3D)

- **Navmesh** : calculé par `tools/build_map.gd` avec `NavChunkBaker`, en carrés de 64 m (`nav_chunk_size`) qui se raccordent bord à bord. Un `NavigationRegion3D` par carré, un fichier `generated/nav_x_z.res` chacun.
  - **Sources** : la surface Terrain3D là où son bit « navigable » est posé (pas au bord de la carte, pas dans l'eau profonde, pas dans les trous), les sols et parois des grottes, les rochers, et les troncs comme obstructions projetées élargies du rayon de l'agent.
  - **Réglages du fantassin** dans `game/data/navigation/infantry_navmesh.tres` : cellules de 0,5 m (comme `navigation/3d/default_cell_size`), rayon 0,5 m, hauteur 1,75 m, marche 0,5 m, pente 40°. La profondeur de gué (0,9 m) est dans `infantry_movement.tres`.
  - **Nettoyage** des polygones après calcul (repris de Terrain3D, MIT) : sommets arrondis à la grille, polygones dégénérés et superposés retirés (bug Godot #85548). Sans lui, Godot signale des « edge errors ».
  - **Chiffres sur `battle_01`** : 256 carrés, environ 106 000 polygones, 17 s de calcul. La carte de navigation est prête environ 1,5 s après le chargement (synchronisation asynchrone).
- **Recherche de chemin** : par défaut, Godot arrête la recherche après 4 096 polygones, soit environ 300 m sur cette carte. Les ordres d'escouade passent par `NavigationServer3D.query_path()` avec `path_search_max_polygons = 0` (sans limite). Un trajet d'un bout à l'autre de la carte prend 13 à 32 ms : il faudra les lancer hors du thread principal (phase 3).
- **Recalcul** : par morceaux, en arrière-plan, quand on construit ou détruit quelque chose ou qu'on creuse un fossé (phase 8).
- **Une seule recherche de chemin par escouade** : le chef d'escouade calcule le chemin. Les soldats suivent leur place dans la formation, avec un pilotage local et l'évitement RVO. On fait ainsi 5 à 25 requêtes de chemin au lieu de 150.

### 2.5 IA (LimboAI)

- **Soldat** : un arbre de comportement, mis à jour à fréquence réduite selon la distance au joueur (§3).
- **Escouade** : une machine à états (formation, en marche, engagée, en repli) qui traduit les ordres.
- **Commandant IA** : une IA par scores d'utilité, réévaluée toutes les 1 à 2 s.
- **Perception** : une grille spatiale (hash) maintenue à chaque tick, plutôt que des requêtes physiques globales.

### 2.6 Terrain, destruction et voxel

Ce que tu as demandé (terrain creusable, fortifications destructibles, construction), et comment on le fait :

| Besoin | Solution | Pourquoi |
|---|---|---|
| Sol, relief, grande carte réaliste | **Terrain3D** | Meilleur rendu réaliste, meilleures performances et outils d'édition, adapté aux grandes cartes |
| Fossés, tranchées, cratères | **Modification à chaud des hauteurs Terrain3D** + recalcul local de la collision et du navmesh | Pas besoin de voxel pour creuser vers le bas |
| Palissades, murs, portes, barricades | **Pièces modulaires destructibles** à 3 états (intacte, endommagée, détruite) ; maillages pré-fracturés dans Blender (Cell Fracture) → débris Jolt | Rendu réaliste maîtrisé ; c'est l'approche des jeux du genre |
| Construction (pieux, barricades, pavois) | **Les mêmes pièces modulaires**, posées sur une grille ou un rail de placement | Un seul système pour construire et détruire |
| Galeries de sape, tunnels | **godot_voxel**, dans des volumes localisés, après un essai en phase 8 | Seul cas où le voxel est vraiment nécessaire, et sa version GDExtension est encore expérimentale |

**Érosion (phase 1b)** : `TerrainBuilder._erode` applique `TerrainErosion` au relief naturel (bruit, collines, crêtes), avant la rivière, les routes et les grottes, pour que ces éléments de gameplay gardent la forme voulue.
- **Algorithme** : des gouttes d'eau (Beyer 2015, Lague 2019) descendent la pente. Elles arrachent de la terre quand elles accélèrent et la déposent quand elles ralentissent.
- **Grille** : 2 m. Le relief y est moyenné, puis la variation de hauteur est interpolée et ajoutée à la carte de 1 m, ce qui garde le détail fin du bruit.
- **Normalisation** : les hauteurs sont divisées par `height_unit` (400 m), pour que les constantes habituelles de l'algorithme restent valables en mètres.
- **Plaines** : l'érosion y est réduite à 30 % (`plain_strength`), pour que le terrain de bataille reste régulier.
- **Masques conservés** : l'écoulement, en échelle logarithmique, et la variation de hauteur. Ils pilotent l'éboulis dans les ravines et au pied des pentes (seulement au-delà de 10° de pente), l'herbe caillouteuse sur les pentes décapées et l'assombrissement humide des ravines.
- **Coût** : environ 28 s de plus à la construction de la carte, pour 0,6 goutte par cellule et 40 pas au maximum. Aucun coût en jeu.
- **Tests** : déterminisme (même graine, même relief), hauteurs finies, pente plus érodée que le plat. La crête doit rester infranchissable hors de la grotte ; le test de chemin par la grotte le vérifie.

**Point à vérifier en phase 1** : Terrain3D propose une collision dynamique autour de la caméra et une collision complète. Les bots se battent loin de la caméra : il faut soit la collision complète (1 km², c'est peu), soit coller les bots au sol par requête de hauteur.

### 2.7 Préparer le multijoueur sans le coder

On ne code pas le réseau avant la phase 10, mais on évite de le rendre impossible :

1. **Séparer simulation et présentation.** L'état des unités (position, PV, action en cours) vit dans des composants de simulation. Le visuel, le son, les effets et l'interface ne font que réagir à des signaux.
2. **Tout passe par des commandes.** Le joueur comme l'IA produisent des objets de données (`MoveCommand`, `AttackCommand`, `OrderCommand`…) appliqués au tick physique. Ces commandes deviendront ce qu'on enverra sur le réseau.
3. **Logique dans `_physics_process`**, à tick fixe (60 Hz).
4. **Aucune hypothèse « un seul joueur local »** : un `player_id` et un `army_id` partout.
5. **Aléatoire avec graine** par partie (cartes, loot, sponsors).

### 2.8 Données dans des fichiers Resource

Les classes, armes, armures, compétences, compositions d'armées, configurations de modes et tables de sponsors sont des **Resources `.tres`**. On équilibre le jeu sans toucher au code.

## 3. Budget de performance

**Cibles** :

| Machine | Objectif |
|---|---|
| RTX 4070 Super | 60 fps en 1440p, réglages hauts, 150 unités |
| RTX 2050, 4 Go (machine de dev actuelle) | 30 fps ou plus en 1080p, réglages bas, 150 unités |

**Règles** :

| Domaine | Règle |
|---|---|
| Niveau de détail des animations | Au-delà de 40 m, `AnimationTree` mis à jour en mode manuel et moins souvent. Au-delà de 120 m, animation minimale. Pour viser 250 unités : animations stockées dans des textures (VAT) avec `MultiMesh`. |
| Niveau de détail de l'IA | Arbre de comportement mis à jour à chaque frame près du joueur, toutes les 0,2 à 0,5 s loin de lui |
| Maillages | LOD automatique de Godot à l'import et distances de visibilité |
| Ombres | Distance des cascades réglée ; pas d'ombres sur les petits objets lointains |
| Recyclage d'objets | Flèches (300 actives au maximum), effets, sons |
| Corps et ragdolls | 20 ragdolls actifs au maximum, corps limités puis effacés en fondu |
| Mesure | **Scène de bench « 150 soldats »** dès la phase 3, mesurée à chaque phase. Toute régression bloque la phase. |

**Mesure de la carte (phase 1)** : `tests/bench/battle_01_bench.tscn` rend la carte en 1920×1080 dans un SubViewport. La fenêtre Xvnc reste minuscule (`RESOLUTION=320x180`), sinon la copie vers l'écran virtuel plafonne le rendu et le GPU reste à basse fréquence. Commande : `RESOLUTION=320x180 tools/render_offscreen.sh run res://tests/bench/battle_01_bench.tscn 100000`. Le bench affiche les temps GPU et CPU de rendu pour chacun des 12 points de vue de la visite.

| Date | Contenu | GPU moyen | Pire p95 GPU | Appels de dessin | Primitives |
|---|---|---|---|---|---|
| 11/12/2026 | Terrain, ~1 370 arbres (3 LOD), herbe GPU, grottes et rochers, RTX 2050, 1080p | 12,9 ms | 14,7 ms | 690 – 1 630 | 1,8 – 3,4 M |
| 11/12/2026 | Même carte, préréglage **bas**, RTX 2050, 1080p | 7,5 ms | 8,9 ms | 330 – 840 | 0,7 – 1,4 M |
| 11/12/2026 | Même carte, préréglage **haut**, RTX 2050, 1080p | 23,4 ms | 29,1 ms | 810 – 1 770 | 1,9 – 3,5 M |

**Préréglages graphiques** : une Resource `GraphicsPreset` par niveau (`game/data/graphics/low.tres`, `high.tres`). L'autoload `Graphics` (`game/core/graphics.gd`) l'applique à chaque nœud qui entre dans l'arbre : environnement, soleil, herbe et viewport. Les cartes ne portent donc aucun réglage de qualité.
- On choisit le préréglage avec `--graphics low|high` (haut par défaut), en attendant le menu d'options.
- `--graphics-set sdfgi=false,ssao=false` change un seul champ, pour mesurer ou déboguer une fonction. Exemple : `RESOLUTION=320x180 tools/render_offscreen.sh run res://tests/bench/battle_01_bench.tscn 100000 -- --graphics high --graphics-set sdfgi=false`.

| Réglage | Bas (RTX 2050) | Haut (RTX 4070 Super) |
|---|---|---|
| Anticrénelage | FXAA | TAA |
| Ombres du soleil | 200 m, 2 cascades, atlas 2048 | 500 m, 4 cascades, atlas 4096 |
| Occlusion et lumière indirecte | Aucune (ciel seul) | SSAO, SSIL, SDFGI (6 cascades) |
| Brouillard | Brouillard de distance | Plus brouillard volumétrique |
| Herbe | Une touffe tous les 0,45 m, grille de 3×3 cellules | Une touffe tous les 0,35 m, grille de 5×5 cellules |
| Seuil de LOD | 2,0 | 1,0 |

Le préréglage bas tient largement les 30 fps sur la 2050 (7,5 ms pour la carte seule), ce qui laisse environ 25 ms aux unités. Le haut vise la 4070 Super ; la 2050 le fait tourner à environ 43 fps pour la carte seule. Si les 60 fps en 1440p ne tiennent pas sur la 4070 Super, il faudra un préréglage moyen ou le FSR 2 (`render_scale` < 1), mesurés là-bas.

**Lumière des grottes** : sans lumière artificielle, l'intérieur d'un tunnel est noir.
- Le SDFGI du préréglage haut a raison de n'y trouver aucune lumière. En bas, il ne reste que le ciel atténué par l'occlusion.
- Le matériau des grottes ajoute donc une lumière d'appoint (émission) qui monte avec la profondeur, codée dans la couleur des sommets. Elle est la même dans les deux préréglages.
- Limite : cette lumière n'éclaire que les parois. Les unités dans une grotte recevront encore la lumière du ciel. À régler en phase 3, avec des sondes de réflexion « intérieures » le long des tunnels (ambiance de couleur fixe) ou un assombrissement des unités selon leur profondeur.

**Lumière des forêts** : en haut, l'intérieur des forêts était presque noir (luminance moyenne de la vue 6 de `battle_01_vegetation_tour` : 14 contre 31 en bas).
- Cause : la passe de voxélisation du SDFGI applique bien le seuil alpha, mais sur sa cible très grossière la texture des feuilles est lue à un niveau de mip très élevé, où `mip_alpha_boost` remplit l'alpha. Les voxels sont en plus très gros. Les couronnes deviennent un toit plein, et le sol ne reçoit plus aucune lumière ambiante du ciel. Mesure sans soleil : 1,6 avec les arbres, 56 sans, 18 avec les arbres et sans SDFGI.
- Piste écartée : sortir les instances du SDFGI par `gi_mode`. `Terrain3DMeshAsset` n'en a pas, le `gi_mode` de `Terrain3D` ne touche pas l'instancier (essayé avant et après création des instances), et l'instancier ne rend ses RID ni ses nœuds. Régler le SDFGI (occlusion, taille de cellule, rebond, biais) ne change presque rien.
- Solution : `foliage.gdshader` envoie ses sommets très loin pendant la passe de voxélisation du SDFGI. Cette passe se reconnaît à sa caméra orthographique alignée sur un axe du monde et à sa cible de 128 px de côté au plus : 128×128 pour une cascade entière, une tranche de 8×128 ou 128×8 quand la caméra avance. Les autres passes (ombres, vue, sondes) sont intactes, et les troncs restent dans le SDFGI. Relecture Fable : la première version ne reconnaissait que le 128×128 et le sol redevenait noir après une marche.
- **Contrainte** : une vue du jeu orthographique, alignée sur un axe et de 128 px de côté ou moins, perd elle aussi les couronnes. Pour une minicarte ou une vue tactique vue de dessus, prendre plus de 128 px, ou incliner la caméra d'un degré.
- **Garde-fou** : `flock /tmp/wargame-gpu.lock tools/render_offscreen.sh run res://tools/check_forest_gi.tscn 100000 -- --graphics high` mesure une vue de forêt après téléportation puis après une marche de 250 m, et sort en échec si le sol s'assombrit. À relancer après toute mise à jour de Godot. Aujourd'hui : 26,0 puis 25,8 ; l'ancienne détection donnait 13,6 après la marche.
- `sdfgi_energy` (1,25 dans le préréglage haut) compense le reste : les cascades larges transforment les troncs et branches en colonnes pleines. Effet mesuré : sol de forêt +1,2, terrain dégagé +0,6, grottes inchangées, aucun pixel saturé.
- Résultat sur la vue 6 : 14 → 27 (bas : 31, haut sans SDFGI : 29). Coût mesuré au bench : nul (24,6 ms de moyenne GPU avant et après).

## 4. Structure du projet

```
wargame/
├── project.godot
├── addons/                 # plugins tiers, versions figées (Terrain3D, LimboAI, Effekseer…)
├── game/
│   ├── core/               # autoloads (Game, Events, Settings), commandes
│   ├── units/              # scène Unit commune au joueur et aux bots, et ses composants
│   ├── combat/             # armes, dégâts, projectiles, compétences, hitboxes
│   ├── army/               # Army, Squad, formations, ordres
│   ├── ai/                 # arbres LimboAI, commandant IA, perception
│   ├── world/              # outils terrain, générateur de cartes, destructibles, construction
│   ├── modes/              # Battle, Arena, HungerGames, Tournament ; Faveur et sponsors
│   ├── camera/             # 1re personne, 3e personne, tactique, debug
│   ├── ui/                 # HUD, roue d'ordres, menus
│   ├── vfx/  audio/        # déclencheurs d'effets et de sons (réagissent aux événements)
│   └── data/               # Resources .tres (classes, armes, armures, compos, sponsors)
├── maps/                   # scènes de cartes et données Terrain3D
├── assets/                 # assets finaux (Git LFS) : models/ textures/ animations/ audio/ vfx/
│   └── LICENSES.md         # registre des licences
├── tests/                  # tests headless et scènes de bench
├── tools/                  # scripts du pipeline d'assets (hors jeu)
└── docs/
```

## 5. Architecture d'une unité

La même scène sert au joueur et aux bots. Seul le contrôleur change, ce qui permet de reprendre un soldat à la mort.

```
Unit (CharacterBody3D)
├── Controller         PlayerController ou AIController (interchangeables)
├── Locomotion         déplacement, sprint, saut, accroupi
├── Health, Stamina
├── Equipment          arme, bouclier, armure (Resources)
├── CombatController   états attaque / bloc / esquive, traces d'arme
├── Hitboxes           tête, torse, bras, jambes (attachées aux os)
└── Visual             modèle + AnimationTree (présentation uniquement)
```

**Flux d'une action** :

```
Controller → Command → Unit (tick physique) → signaux → Visual / VFX / Audio / UI / Faveur
```

### 5.1 Contrat de la phase 2 : simulation et présentation

Ce contrat fixe ce qui passe entre la simulation (`Unit` et ses composants) et la présentation (`UnitVisual`, caméras, sons). Les deux côtés se construisent en parallèle et se branchent à la fin de la phase.

**Commande par tick** : `UnitCommand` (`game/core/commands/`), un objet de données produit par le contrôleur à chaque tick physique, puis appliqué par l'unité. C'est la forme qu'on enverra sur le réseau. Il contient :
- `tick`, `unit_id` ;
- `move: Vector2` : direction voulue dans le repère du regard, longueur au plus 1 ;
- `look_yaw`, `look_pitch` : en radians, dans le repère du monde ;
- `run`, `sprint`, `crouch` : touches maintenues ;
- `jump`, `attack_pressed`, `attack_released`, `block`, `dodge` : appuis du tick, sauf `block` qui est maintenu ;
- `dodge_direction: Vector2`.

Les ordres d'escouade (phase 3) seront d'autres commandes, à part.

**Contrôleurs** : `UnitController.produce(unit, tick) -> UnitCommand`.
- `PlayerController` lit les actions de l'InputMap (touches physiques, §11 du GDD).
- `DummyController` ne fait rien, ou bloque.
- L'IA de la phase 3 sera un autre contrôleur.
- Changer de contrôleur ne change rien d'autre à l'unité.

**État lu par la présentation** : propriétés publiques de `Unit`, en lecture seule pour la présentation.
- Identité et mouvement : `unit_id`, `player_id`, `army_id`, `velocity`, `is_on_floor()`, `is_crouching`, `look_yaw`, `look_pitch`.
- Combat : `combat_state` (enum `CombatState` : `IDLE`, `WINDUP`, `ACTIVE`, `RECOVERY`, `BLOCKING`, `BLOCK_IMPACT`, `DODGING`, `STAGGERED`, `DEAD`), `attack_kind` (`LIGHT` ou `HEAVY`), `combo_index` (0, 1 ou 2), `state_progress` (0 à 1 dans l'état courant), `dodge_direction`.
- Ressources : `health`, `stamina`.

**Signaux de `Unit`** :
- `combat_state_changed(state)` ;
- `attack_started(kind, combo_index)` ;
- `hit_landed(info)` et `hit_received(info)`, où `info` est un `HitInfo` : attaquant, cible, zone, type de dégât, dégâts, point, direction, bloqué ou non ;
- `blocked(info)` ;
- `jumped`, `landed(fall_speed)`, `footstep(foot)` ;
- `health_changed(value, max)`, `stamina_changed(value, max)`, `exhausted` ;
- `died(info)`.

**Ce que la présentation fournit** (`UnitVisual`, `game/units/visual/`) :
- `get_socket(name) -> Node3D`, avec au moins `weapon_r` (main droite), `shield_l` (avant-bras gauche) et `head` (yeux, pour la caméra à la 1re personne) ;
- `weapon_trace_points() -> Array[Node3D]` : garde et pointe de la lame, suivis par les traces d'arme ;
- `hitbox_bones() -> Dictionary` : nom d'os → zone (`HEAD`, `TORSO`, `ARMS`, `LEGS`) ;
- `start_ragdoll(impulse: Vector3)`.

L'`AnimationTree` tourne en mode physique (`callback_mode_process = PHYSICS`), pour que la lame soit au même endroit à chaque tick, quelle que soit l'image affichée.

**Couches de collision** :
- 3 = `units` : capsules des unités ;
- 4 = `hitboxes` : zones de dégâts.

Les traces d'arme ne visent que la couche 4.

**Données** (`game/data/`) :
- `UnitStats` : vitesses, saut, PV, endurance, régénération, coûts.
- `WeaponData` : dégâts par type, multiplicateurs léger/lourd, durées de préparation, d'action et de récupération, fenêtre d'enchaînement, coûts en endurance, portée.
- `ShieldData` : réduction au blocage, coût en endurance par impact.
- `ArmorData` : résistance par type de dégât et par zone, pénalités de vitesse et d'endurance.
- `DamageRules` : multiplicateurs de zone.

**Dégâts** = base de l'arme (type) × multiplicateur d'attaque × multiplicateur de zone × (1 − résistance de l'armure pour ce type et cette zone). Le calcul est une fonction pure `DamageModel.compute(...)`, testée en headless. Le blocage réduit puis coûte de l'endurance ; à zéro d'endurance, le blocage casse et l'unité est étourdie (`STAGGERED`).

### 5.2 Présentation : `UnitVisual` (phase 2)

`game/units/visual/unit_visual.tscn` : le mannequin provisoire (Quaternius, CC0), son `AnimationTree`, ses points d'attache, ses zones de dégâts et son ragdoll. Il **lit** l'unité (propriétés et signaux du §5.1) et n'écrit jamais dedans. Il se teste avec `tests/visual/fake_unit.gd`, qui imite le §5.1 (`simulate_tick()` finit par `advance_pose()`, comme `Unit`).

**Ce que `Unit` appelle** (par `has_method`, un nom faux échoue en silence : ils sont tous couverts par `test_phase2_visual.gd`) :

| Appel | Quand | Effet |
|---|---|---|
| `bind_unit(unit)` | `Unit._ready`, avant `hitboxes.collect()` | connecte les signaux, lit `unit.stats` (vitesses des anneaux de marche) et `unit.equipment.weapon` (longueur de lame), **crée les zones de dégâts** (nœuds `Hitbox`) avant de retourner |
| `advance_pose()` | fin de `Unit.simulate_tick()`, à chaque tick | évalue l'état, avance l'`AnimationTree` et le squelette, place les sockets, les points de trace et les zones |
| `get_socket(nom)` | caméras, armes | `weapon_r`, `shield_l`, `head`, `weapon_guard`, `weapon_tip` |
| `weapon_trace_points()` | traces d'arme | `[garde, pointe]`, à jour dès que `advance_pose()` a rendu la main |
| `set_first_person(bool)` | caméra | cache la tête seule (voir plus bas) |
| `reset_visual()` | `Unit.respawn()`, après `hitboxes.set_enabled(true)` | arrête le ragdoll, remet la pose, l'état et les zones |
| `start_ragdoll(impulsion)` | optionnel | la mort le fait elle-même sur `died` |

Autres : `hitbox_bones()` (os → `Unit.Zone` en entier : `HEAD`=0, `TORSO`=1, `ARMS`=2, `LEGS`=3), `blade_samples()` et `blade_local_points()` (optionnels, voir plus bas), `unbind()`, `set_animation_lod(0, 1 ou 2)`, `current_state()`, `freeze_ragdoll()`. `UnitVisual` ne nomme jamais la classe `Unit` (elle n'existe pas dans la branche de présentation) : les zones passent par la classe globale `Hitbox` si elle existe, sinon par `StandaloneHitbox` (`standalone_hitbox.gd`, mêmes membres, **à supprimer à l'intégration**).

**Conventions alignées sur la simulation** :
- `Vector2` des directions (`dodge_direction`) : (droite, avant), **avant = +y**. Pas de direction = esquive en arrière.
- Le modèle regarde vers +Z dans le glTF ; le nœud `Model` est tourné de 180° pour regarder vers -Z. **C'est `Unit` qui s'oriente** (`rotation.y = look_yaw`) : le visuel ne recalcule pas le cap.
- `state_progress` est lu tel quel (1,0 au dernier tick). Le blocage, l'impact, l'esquive et l'étourdissement ne suivent donc **jamais** un chronomètre du visuel, seulement les durées de la simulation (`ShieldData.raise_ticks`/`impact_ticks`, `dodge_ticks`, durée d'étourdissement).
- Attaque lourde : commence comme une attaque légère (`attack_started(LIGHT, n)`, préparation tenue), puis `attack_upgraded(HEAVY)` à T+18 ; `state_progress` repart de 1/24, le maintien dure jusqu'à T+101. Le clip lourd part de la pose haute du premier coup léger : pas de fouet. Si la simulation réémet plutôt un second `attack_started`, le visuel lit `attack_kind` et se comporte de la même façon.
- Mort : `health_changed(0)`, `combat_state_changed(DEAD)`, `blocked` (si paré), `hit_received(info)`, `died(info)`. **Le ragdoll part sur `died`**, jamais sur `DEAD` seul ; `hit_received` et `died` mettent à jour la poussée tant que le ragdoll n'est pas parti (la direction du coup fatal n'est plus perdue). `died(null)` (`kill()`) : pas de poussée, le corps s'effondre.
- `HitInfo.direction` est le sens de déplacement de la lame. La poussée du ragdoll garde au moins `ragdoll_min_horizontal` de composante horizontale (un coup vertical pousserait le corps dans le sol) ; presque vertical, on pousse à l'opposé de l'attaquant.
- `hit_received` arrive aussi pour les coups parés (`info.blocked`) : pas de tressaillement, c'est `BLOCK_IMPACT` qui joue. Un second coup pendant une réaction relance le clip.

**Géométrie de l'arme** : `WeaponData` fait foi. Le socket `weapon_r` a son origine au pommeau ; la garde est à `grip_length`, la pointe à `grip_length + blade_length` (1,10 m pour l'épée d'armes : 0,2 + 0,9), lus au `bind_unit`. La scène `greybox_sword.tscn` est modélisée pour cette arme et redimensionnée par les transformations des nœuds (les maillages sont partagés).

**Coups au corps à corps : ce que le visuel garantit.** La simulation trace au début du tick, tant que l'état est `ACTIVE`, trois rayons (pointe précédente → pointe, garde précédente → garde, garde → pointe) avec les poses de la fin du tick précédent. Le visuel est réglé pour que ces traces touchent un mannequin immobile à 1,0-1,5 m pour les quatre attaques (`test_every_attack_hits_a_mannequin_...` rejoue l'algorithme de la simulation) :
- chaque clip d'attaque a deux marqueurs, `windup_end` et `active_end` (dans la bibliothèque, posés par `tools/build_animation_library.gd`) ; `WINDUP` joue de 0 à `windup_end`, `ACTIVE` de `windup_end` à `active_end`, `RECOVERY` du reste à la fin, au rythme de `state_progress` (lu en `ticks`, pas en secondes) ;
- l'arc actif est recomposé dans le constructeur à vitesse de pointe presque constante (0,5 à 0,85 m par tick) ;
- optionnel : **`blade_samples() -> Array[Transform3D]`** donne `blade_sub_samples` (3) poses intermédiaires du socket `weapon_r` entre la fin du tick précédent et la fin de celui-ci, hors pose finale (c'est `weapon_trace_points()`), pendant `ACTIVE` seulement et au niveau de détail 0. `blade_local_points()` donne la garde et la pointe dans le repère du socket. La simulation peut chaîner les rayons garde/pointe sur ces poses : mesuré sur la grille 1,0-1,5 m, 24 touches sur 24 avec échantillons, 22 sur 24 sans ;
- au niveau de détail 1, la lame avance d'un tick sur 4 (décalé par `unit_id`) et n'a pas d'échantillons ; au niveau 2 elle ne bouge pas. **Règle pour la phase 3** : une unité dont l'arme est active ou qui est à portée d'une arme doit être au niveau 0 (à décider côté résolution des bots).

**Zones de dégâts** (`humanoid_hit_zones.gd`, nœuds `Hitbox`, couche 4) : 7 formes sur les os (tête, thorax, bassin, bras hauts, cuisses ; `hit_zones` dans `unit_visual_tuning.tres`), des enfants du squelette. Elles ne sont **actives que près d'une arme qui se prépare** : tant qu'une unité à moins de `hit_zone_alert_radius` (4,5 m) est en `WINDUP` ou `ACTIVE`, la zone est sur la couche 4 et suit son os à chaque tick, puis `hit_zone_hold_ticks` (20) après. Sinon elle est sur aucune couche. Une unité morte n'a plus de zones. **À ne pas supposer côté simulation** : « les zones sont sur la couche 4 au repos » ; `Hitboxes.set_enabled(true)` au respawn est accepté (`reset_visual()` les remet sous ce régime juste après). Une flèche ou un autre projectile devra réveiller les zones de la même façon (phase 3).

**Squelette** : profil humanoïde de Godot (`GeneralSkeleton`). Les doigts ne sont pas animés : la prise de l'épée et du bouclier est posée une fois (clip `hands_grip`). Les clips n'ont ni piste d'échelle ni piste de doigts (23 à 35 pistes au lieu de 105 à 141).

**`AnimationTree`** : mode **manuel**, avancé par `advance_pose()` (le squelette aussi) : la lame est où le dernier tick l'a laissée, **sans latence** (la pose de la fin du tick N est lue par la trace du début du tick N+1 ; l'ancienne version, en mode physique, avait un tick de retard et non trois). Sans `advance_pose()` appelé de l'extérieur, le visuel se fait avancer lui-même à chaque `_physics_process` (vitrine, outils). Les sockets sont placés à la main à chaque tick : `BoneAttachment3D` suit une frame trop tard.

Une machine à **11 états** (`unit_animation_tree.gd`, graphe construit une fois par jeu de vitesses et partagé) : `Locomotion`, `Crouch`, `Sprint`, `Block`, `Air`, `Attack`, `Dodge`, `Hit`, `Stunned`, `Death`, `ShieldBash`. `Air`, `Attack`, `Dodge` et `Hit` choisissent leur clip par un `AnimationNodeTransition` (`Pick`) ; les noms d'états de la liste V1 (`Attack2`, `HitLeft`, `DodgeRight`...) restent les noms logiques de `current_state()` (table `LOGICAL`). Un graphe à 24 états et 552 transitions coûtait la moitié du tick : la machine parcourt toutes ses transitions à chaque tick.
- `Locomotion` : blend space 2D (repos relâché, 8 directions en marche et en course, position = vitesse locale droite/avant en m/s). **Les anneaux viennent de `UnitStats`** (marche, course, accroupi) lus au `bind_unit` ; ils valent ceux du `.tres` sans stats. Le repos est le clip `idle` (relâché), pas la garde : les yeux restent à 1,60 m quand on s'arrête (la garde les baissait de 20 cm).
- `Block` : la locomotion plus un mélange du haut du corps vers la garde au bouclier (`Raise/blend_amount` = `state_progress` pendant la montée de 6 ticks, puis 1). Les jambes continuent leur cycle. À l'impact (`BLOCK_IMPACT`) le bouclier recule et s'incline, le corps recule un peu (`block_shake_*`).
- `Dodge` : une esquive de 20 ticks est un **pas**, pas une roulade : le clip suit `state_progress`, le bassin se tourne vers le côté (`dodge_twist_degrees`) et le corps penche (`dodge_lean_degrees`).
- `Stunned` : clip positionné par `state_progress`.
- Marche en 8 directions avec une seule marche avant : le clip avant sert aux directions avant et latérales, joué à l'envers à l'arrière ; `StrafeTwistModifier` tourne le bassin vers la direction du déplacement. Vitesses de référence des clips (`*_clip_speed`) : marche 1,1 ; course 3,6 ; sprint 4,8 ; accroupi 0,85 m/s.

**1re personne** : `set_first_person(true)` réduit l'os `Head` à `first_person_head_scale` (le maillage entier du mannequin ne se coupe pas par surface) ; les bras, le torse et l'arme restent visibles et l'arme reste dans le champ. Le socket `head` est accroché à l'os `Neck` pour ne pas suivre la tête réduite.

**Ragdoll** (`unit_ragdoll.gd`, profil `ragdoll_humanoid.tres`) : `PhysicalBoneSimulator3D` avec 14 corps, joints 6DOF à limites angulaires (genoux et coudes : charnières). Couche 5 `ragdoll`, masque 1 `world`. 20 ragdolls actifs au plus (`max_active_ragdolls`) ; **au-delà, la mort joue le clip `death`** puis le corps n'est plus évalué (il ne reste plus debout figé). Un ragdoll immobile depuis `ragdoll_freeze_after` (6 s) ou vieux de `ragdoll_max_time` (14 s) est figé : la pose couchée est écrite dans le squelette et le simulateur est libéré. Le compte à rebours de la mort tourne même au niveau de détail 2. `reset_visual()` défait tout.

**Mesure** (150 `UnitVisual` dans le moteur, headless, `--fixed-fps 60`, ms par tick réel, meilleur de 4 passes sur une machine chargée ; `tests/bench/unit_visual_bench.gd`) :

| Configuration | Avant | Après | Cible |
|---|---|---|---|
| 150 au repos, niveau 0 | 8,6 | 7,0 | |
| 150 en course, niveau 0 | 8,0 | 8,3 | 5 |
| 150 en course, niveau 0, **toutes** les zones suivies | 13,3 | 9,5 | |
| mélange 30 niveau 0 + 70 niveau 1 + 50 niveau 2, avec zones | 7,1 | 3,7 | 4 |

Le coût d'un tick se partage entre l'`AnimationTree` (environ 19 µs par unité), la logique d'état en GDScript (environ 15 µs), les sockets et les zones. La cible niveau 0 à 5 ms n'est pas atteinte (8,3 ms) ; elle n'a de sens que pour une foule entière au niveau 0, ce qui n'arrivera pas. Le bench « 150 soldats » reste à faire en phase 3.

**Hypothèses de lecture à confirmer à l'intégration** :
1. `Unit._ready` appelle `bind_unit` **avant** `hitboxes.collect()` (c'est le cas) et ne pose pas `set_active(true)` sur les zones en dehors du respawn.
2. `is_sprinting` existe sur `Unit` (le visuel l'utilise ; sinon il lit la vitesse).
3. Les valeurs de `combat_state` et `attack_kind` sont comparées comme des entiers dans l'ordre du §5.1 (`IDLE`=0 … `DEAD`=8 ; `LIGHT`=0, `HEAVY`=1).
4. L'intégration remplace le nœud `Visual` de `unit.tscn` par `unit_visual.tscn` : les tests de la simulation qui lisent des nœuds du visuel greybox (`Body`, `torso`...) ou supposent les zones toujours sur la couche 4 sont à réécrire.
5. La fusion avec la branche de la simulation a un conflit trivial dans `project.godot` (noms des couches 3, 4 et 5 : garder les trois).

## 6. Outils de développement

**Règle : rien ne s'ouvre sur l'écran du développeur.** Il travaille sur la même machine, donc tout tourne en headless ou sur un écran virtuel.

| Besoin | Outil |
|---|---|
| Moteur | Godot 4.7.2 dans `~/.local/opt/godot-4.7.2/`, commande `godot` dans `~/.local/bin` |
| Import | `godot --headless --path . --import` |
| Tests de logique et de configuration | `godot --headless --path . --script res://tests/run_tests.gd`. Lance chaque méthode `test_*` des suites `tests/unit/test_*.gd` (sous-classes de `TestSuite`) ; code de sortie 1 en cas d'échec. |
| Captures d'images | `tools/render_offscreen.sh capture <scène> <dossier>` : écran X virtuel (Xvnc) rendu par le vrai GPU NVIDIA, images en PNG via le Movie Maker de Godot |
| Lancement de vérification | `tools/render_offscreen.sh run <scène> [images]`, puis chercher `SCRIPT ERROR` / `ERROR` dans le log |
| Mesure de performance | Dans le moteur (temps GPU et CPU par image). Le FPS sur l'écran virtuel est plafonné par la copie vers Xvnc et ne sert pas de mesure. Bench de la carte : voir §3 ; bench « 150 soldats » en phase 3. |
| Versionnage | Git + Git LFS pour les binaires (`.png`, `.exr`, `.glb`, `.ogg`, `.wav`, `.res`, `.so`, `.dll`, Effekseer…) |

**Serveur MCP Godot** (`hi-godot/godot-ai`) : **reporté**. Il fonctionne avec un éditeur headless (`GODOT_AI_ALLOW_HEADLESS=1`), mais demande uv, environ 67 paquets Python et une connexion authentifiée générée par l'éditeur. La ligne de commande couvre déjà nos besoins (fichiers de scènes, tests, captures). On le réévaluera si on a besoin de manipuler l'éditeur en direct.

## 7. Risques et parades

| Risque | Parade |
|---|---|
| **Animations insuffisantes** (tout gratuit ou généré) → mêlée peu crédible | Figer la liste des animations en phase 2. Un squelette humanoïde unique + le retargeting de Godot permettent de mélanger les sources. |
| **Modèles IA de qualité inégale** → style incohérent | Même base humaine pour tous les soldats (MPFB2). L'IA sert aux armes, armures et props, avec un passage de nettoyage obligatoire dans Blender. |
| **Effekseer** : petit projet, bug connu sous 4.7 | Essai dès la phase 0. Solution de repli : `GPUParticles3D` de Godot. |
| **Performances** de 150 unités animées | Bench en phase 3, niveaux de détail, C++ si le profiler l'exige |
| **godot_voxel** en GDExtension expérimentale | Isolé, et seulement en phase 8 |
| **Mixamo** en simple maintenance | Sources alternatives : Quaternius (CC0), Blender Rigify |
| **RTX 2050** (4 Go de VRAM) | Aucune génération IA dessus, tout se fait sur la 4070 Super |
| **Disque** (65 Go libres) et RAM (14 Go) sur la machine de dev | Sources IA brutes hors du dépôt ; uniquement les assets finaux dans Git LFS |
