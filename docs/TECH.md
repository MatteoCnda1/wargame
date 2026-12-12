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

- **Traces d'arme** : pendant la fenêtre active d'une attaque, la lame (de la garde à la pointe) est balayée entre sa position du tick précédent et sa position actuelle : plusieurs lames intermédiaires (`trace_substeps`) et plusieurs points le long de chaque lame (`trace_points_per_blade`). Le plus précoce des croisements gagne la zone (voir §5.1, « Traces d'arme »).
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

La même scène (`game/units/unit.tscn`) sert au joueur et aux bots. Seul le contrôleur change, ce qui permet de reprendre un soldat à la mort.

```
Unit (CharacterBody3D, couche 3 `units`)            game/units/unit.gd
├── CollisionShape3D   capsule 0,35 × 1,8 m (1,2 m accroupi)
├── Controller         PlayerController, DummyController, ScriptedController… (interchangeables)
├── Locomotion         marche, course, sprint, saut, accroupi, pas d'esquive
├── Health, Stamina
├── Equipment          WeaponData, ShieldData, ArmorData (Resources)
├── CombatController   machine à états, traces d'arme (mise en file des coups), réception des coups
├── Hitboxes           registre des `Hitbox` (Area3D, couche 4) de l'unité
└── Visual             GreyboxVisual (provisoire) puis UnitVisual : présentation uniquement
```

Fichiers : `game/units/` (`unit.gd`, `unit_stats.gd`, `components/`, `controllers/`, `greybox/`), `game/combat/` (données et calcul des dégâts, `HitInfo`, `Hitbox`, `CombatResolver`), `game/core/commands/unit_command.gd`, `game/camera/unit_camera_rig.gd` et `unit_camera_settings.gd`. Les `.tres` sont dans `game/data/combat/` et `game/data/units/`.

**Flux d'une action** :

```
Controller → UnitCommand → Unit.simulate_tick() → signaux → Visual / VFX / Audio / UI / Faveur
```

**Un tick** (`Unit.simulate_tick()`, appelé par `_physics_process` à 60 Hz ; les durées sont comptées en ticks). Une unité morte n'exécute que `_tick_dead()` (chute, pose), puis cesse de s'exécuter une fois couchée. Une unité vivante :
1. le contrôleur produit la commande (`produce(unit, tick)`), l'unité la nettoie (`sanitize`) et y inscrit `tick` et `unit_id` ;
2. `look_yaw` va vers le cap demandé (vitesse de rotation limitée en `WINDUP` et `ACTIVE`, `UnitStats`), `look_pitch` est recopié, le corps est orienté ;
3. `CombatController.tick` : trace d'arme (si l'état est `ACTIVE` : les coups trouvés sont **mis en file**, pas appliqués), lecture des appuis, machine à états ;
4. `Locomotion.tick` : accroupi, saut, vitesse, `move_and_slide` ;
5. `Stamina.tick` : régénération et fin d'épuisement ;
6. `visual.advance_pose()` si le visuel le propose ;
7. `CombatController.capture_blade()` : la lame (garde, pointe, et les lames intermédiaires que le visuel fournit) telle qu'elle est à la fin de ce tick, pour la trace du tick suivant.

**Fin de tick** : une fois **toutes** les unités passées, `CombatResolver.end_tick()` applique les coups en file dans un ordre stable (trié par `unit_id` de l'attaquant, `unit_id` de la cible, identifiants d'instance des deux, puis numéro d'arrivée), émet `hit_landed` et incrémente le tick global (`CombatResolver.tick`). Trois déclencheurs : le nœud `CombatResolver` (priorité de physique 1 000 000, donc après toutes les unités de l'image), `Phase2Fixture.step()` après chaque tour dans les tests, et un filet de sécurité : une unité qui s'exécute une seconde fois avant que `end_tick()` ait été appelé ouvre un nouveau tour et vide l'ancien.

**Déterminisme** : un même script de commandes, joué deux fois, donne exactement les mêmes états, coups et dégâts (testé, duel de 460 ticks). **L'ordre des unités dans l'arbre ne décide plus d'un échange simultané** : la détection (toutes les unités tracent contre les hitboxes telles qu'elles étaient à la fin du tick précédent) est séparée de l'application (`end_tick`, ordre trié). Deux coups mortels simultanés tuent les deux unités ; les tests inversent l'ordre de l'arbre et l'ordre des ticks et comparent les signaux. La **réaction** de la victime (`BLOCK_IMPACT`, `STAGGERED`) est appliquée au début de son tick suivant. `HitInfo.tick` est le tick **global** (le tour de l'`end_tick` qui a appliqué le coup). Pour la phase 10 (réseau), `CombatResolver` est le point d'entrée d'un gestionnaire de tick global : il suffira de lui donner l'horloge du serveur.

**Tests sans temps réel** : une unité créée avec `auto_tick = false` n'avance que si on appelle `simulate_tick()`. Les tests de la machine à états et de l'endurance font ainsi des milliers de ticks en quelques millisecondes (`tests/unit/phase2_fixture.gd`). Les déplacements et les duels complets passent par de vraies images physiques.

### 5.1 Contrat de la phase 2 : simulation et présentation

Ce contrat fixe ce qui passe entre la simulation (`Unit` et ses composants) et la présentation (`UnitVisual`, caméras, sons). Les deux côtés se construisent en parallèle et se branchent à la fin de la phase. Les points marqués **(amendé)** ont été précisés ou modifiés à l'implémentation de la simulation.

**Énumérations** **(amendé)** : toutes sont dans `Unit` : `Unit.CombatState`, `Unit.AttackKind` (`LIGHT`, `HEAVY`), `Unit.Zone` (`HEAD`, `TORSO`, `ARMS`, `LEGS`, dans cet ordre : c'est l'ordre des tableaux de `ArmorData` et `DamageRules`) et `Unit.DamageType` (`SLASH`, `BLUNT`, `PIERCE`).

**Commande par tick** : `UnitCommand` (`game/core/commands/`), un objet de données produit par le contrôleur à chaque tick physique, puis appliqué par l'unité. C'est la forme qu'on enverra sur le réseau. Il contient :
- `tick`, `unit_id` ;
- `move: Vector2` : direction voulue dans le repère du regard (**x = droite, y = avant**), longueur au plus 1 ;
- `look_yaw`, `look_pitch` : en radians, dans le repère du monde (yaw 0 = vers −Z, positif = vers la gauche ; pitch positif = vers le haut) ;
- `run`, `sprint`, `crouch` : états maintenus. **(amendé)** `run` vaut `true` par défaut : c'est l'allure de base ; `false` = marche (Verr. Maj bascule). `sprint` ne fonctionne que vers l'avant, avec de l'endurance ;
- `jump`, `attack_pressed`, `attack_released`, `block`, `dodge` : `block` est maintenu, les autres sont des impulsions d'un tick ;
- `dodge_direction: Vector2` : ramenée par l'unité à l'une des 4 directions (aucune direction = pas en arrière).

L'unité relâche les entrées maintenues d'un contrôleur quand on le remplace (`attack_released` implicite). Un contrôleur ne pilote qu'une unité à la fois **(amendé)** : `set_controller` le détache de l'unité qui l'avait (`UnitController.attached_unit`) avant de le donner à la nouvelle. Les ordres d'escouade (phase 3) seront d'autres commandes, à part.

**Contrôleurs** **(amendé)** : `UnitController` est un `Node`, enfant `Controller` de l'unité. `produce(unit, tick) -> UnitCommand`, `on_attached(unit)`, `on_detached(unit)`. On le change avec `Unit.set_controller(c)`, qui rend l'ancien (non libéré) et émet `controller_changed`.
- `PlayerController` lit les actions de l'InputMap (touches physiques, §11 du GDD) et la souris (`look_yaw`/`look_pitch`). Quand la souris est libérée (Échap) pendant qu'un coup est tenu, le relâchement est envoyé (sinon le coup devenait lourd) ; le clic qui recapture la souris n'est pas une attaque. Actions : `move_forward`, `move_back`, `move_left`, `move_right`, `attack`, `block`, `dodge`, `sprint`, `jump`, `crouch`, `walk_toggle`, `toggle_view`.
- `DummyController` : immobile, `block` réglable, `face_target` optionnel.
- `ScriptedController` rejoue des commandes datées par tick de l'unité (`move(tick, v)`, `attack(tick, maintien)`, `dodge(tick, dir)`…), pour les tests et les démos.
- L'IA de la phase 3 sera un autre contrôleur.
- `is_local_player()` et `live_look()` servent aux caméras (voir plus bas).

**État lu par la présentation** : propriétés publiques de `Unit`, en lecture seule pour la présentation.
- Identité et mouvement : `unit_id`, `player_id`, `army_id`, `velocity`, `is_on_floor()`, `is_crouching`, `is_sprinting`, `look_yaw`, `look_pitch`, `sim_tick`, `last_command`.
- Combat : `combat_state`, `attack_kind`, `combo_index` (0, 1 ou 2 ; 0 pour une lourde), `state_progress`, `dodge_direction`, `is_dead`. **(amendé)** `is_airborne` (propriété : plus de `airborne_grace_ticks` sans contact avec le sol), `is_settled` (cadavre couché, plus simulé), `setup_errors` (voir « Vérification du montage »).
- Ressources : `health_value`, `stamina_value` (et `health.max_value`, `stamina.max_value`, `stamina.exhausted`).

**Durée des états et `state_progress`** **(amendé)** : un état de durée D est observé à la fin d'exactement D ticks. `state_progress` vaut `(ticks écoulés + 1) / D` : il vaut 1/D au premier tick et **exactement 1,0 au dernier**. États sans durée fixe : `IDLE` (progress 0), `BLOCKING` (monte jusqu'à 1,0 en `raise_ticks`, puis reste à 1,0), `WINDUP` d'une attaque tenue (reste à 1,0 en attendant le relâchement), `DEAD` (1,0). **Attaque lourde (amendé)** : une attaque légère tenue au-delà du seuil devient lourde. `attack_started(LIGHT, i)` n'est émis qu'**une fois**, à l'appui. Au tick du seuil, dans cet ordre : `attack_kind` passe à `HEAVY` et `combo_index` à 0 ; l'endurance du supplément est dépensée (`stamina_changed`) ; `state_ticks` repart de 0 (donc `state_progress` vaut 1/D du `WINDUP` lourd à la fin de ce tick, depuis la pose levée du `WINDUP` léger) ; puis `attack_upgraded(HEAVY)` est émis. `combat_state` reste `WINDUP` : aucun `combat_state_changed`. Un combattant épuisé ne charge pas : le coup part en léger.

**Signaux de `Unit`** :
- `combat_state_changed(state)` (émis aussi quand un état est ré-entré, par exemple un second `BLOCK_IMPACT`) ;
- `attack_started(kind, combo_index)`, une seule fois par attaque ;
- `attack_upgraded(kind)` **(nouveau)** : l'attaque légère tenue devient lourde (voir ci-dessus) ;
- `hit_landed(info)` et `hit_received(info)`, où `info` est un `HitInfo` : `tick` (**tick global** `CombatResolver.tick`, le même pour tous les coups d'un tour), `attacker`, `target`, `zone`, `damage_type`, `damage`, `point`, `direction`, `blocked`, `attack_kind`, `combo_index`, et **(amendé)** `block_broken` (garde cassée par ce coup) et `lethal` ;
- `blocked(info)` (le coup a été paré, garde cassée ou non, **y compris un coup mortel paré**) ;
- `jumped`, `landed(fall_speed)`, `footstep(foot)` (0 ou 1, en alternance) ;
- `health_changed(value, max)`, `stamina_changed(value, max)`, `exhausted` ;
- `died(info)` (`info` est nul pour une mort sans coup, `Unit.combat.kill()`) ;
- `controller_changed(controller)`.

**Ce que la présentation fournit** **(amendé)** (`UnitVisual`, `game/units/visual/`) : le visuel est le nœud enfant **`Visual`** de la scène `Unit`. Signatures exactes :
- `bind_unit(unit: Unit) -> void` : **obligatoire**, appelé une fois dans le `_ready` de l'unité. Le visuel s'abonne aux signaux, lit l'état, et **crée ses nœuds `Hitbox` avant de rendre la main** (champ `zone` de type `Unit.Zone`, au moins une par zone). L'unité les collecte juste après : il n'y a pas d'autre voie (l'ancienne alternative « ou `Hitboxes` les construira » est supprimée) ;
- `get_socket(socket_name: StringName) -> Node3D` : **obligatoire**. Au moins `weapon_r` (main droite), `shield_l` (avant-bras gauche) et `head` (yeux) ;
- `weapon_trace_points() -> Array[Node3D]` : **obligatoire**, **[garde, pointe]** de la lame. Après `advance_pose()`, ces points reflètent l'état du tick : un visuel qui avancerait seul dans son `_physics_process` ne convient pas aux tests pas à pas ;
- `advance_pose() -> void` : appelé à la fin de chaque tick de l'unité. Le `GreyboxVisual` y calcule sa pose ; le vrai visuel peut y appeler `AnimationTree.advance(delta)` ;
- `set_first_person(enabled: bool) -> void` : la caméra le demande pour cacher le corps (pas les bras ni l'arme) ;
- `reset_visual() -> void` : appelé après `Unit.respawn()` ; **arrête le ragdoll** et remet la pose ;
- `start_ragdoll(impulse: Vector3) -> void` : le visuel le lance lui-même sur `died` (jamais sur l'état `DEAD`) ;
- `weapon_blade_samples(count: int) -> PackedVector3Array` : **optionnel**. `count` lames entre la pose du tick précédent et celle-ci, en positions du monde, [garde, pointe] × `count`, de la plus ancienne à la plus récente (suivant la vraie trajectoire de l'animation). Sans cette méthode, l'unité interpole elle-même la lame (rotation de la direction) ;
- `hitbox_bones() -> Dictionary` : nom d'os → zone, pour la documentation et les outils.

**Orientation** : l'unité oriente le corps (`rotation.y = look_yaw`) ; le visuel ne réapplique jamais le cap. **Durée** : le visuel lit `Unit.state_progress`, jamais son propre chronomètre. **Allonge** : la portée est une donnée d'équilibrage ; `WeaponData` (`grip_length`, `blade_length`) fait foi et le visuel place `TraceGuard` et `TraceTip` à partir de ces deux valeurs. L'`AnimationTree` tourne en mode physique (`callback_mode_process = PHYSICS`), pour que la lame soit au même endroit à chaque tick.

**Vérification du montage** : à la fin de son `_ready`, l'unité vérifie (`validate_setup()`, résultat dans `setup_errors`, `push_error` si `Unit.report_setup_errors`) : un `Visual` avec `get_socket`, un socket `head`, au moins une `Hitbox` par zone, et deux points de trace si l'unité a une arme. Sans cela, une unité sans hitbox ou sans points de trace ne serait signalée par rien. Une attaque qui se déclenche sans lame valide le signale aussi, une fois.

**Ordre des signaux de la mort** **(amendé)** (coup mortel, tous émis par la victime sauf `hit_landed`) : `stamina_changed` (si le coup est paré), `health_changed`, `combat_state_changed(DEAD)`, `blocked(info)` (si paré), `hit_received(info)`, `died(info)`, puis `hit_landed(info)` chez l'attaquant. Le ragdoll démarre sur `died`, jamais sur `DEAD`. `Unit.combat.kill()` : `health_changed`, `combat_state_changed(DEAD)`, `died(null)`.

**Hitboxes** **(amendé)** : une `Hitbox` (`game/combat/hitbox.gd`) est une `Area3D` sur la couche 4 (aucun masque), avec `unit` et `zone`. `Hitboxes.collect()` enregistre tous les `Hitbox` situés sous l'unité, une fois le visuel lié. Le `GreyboxVisual` les crée lui-même (tête, torse, deux bras, jambes) sur la capsule. Le vrai visuel fournira les siens sous des `BoneAttachment3D`, dans `bind_unit`. Une hitbox accroupie n'est pas redimensionnée (Jolt refuse les échelles) : le greybox abaisse ses positions.

**Traces d'arme** **(amendé)** : le balayage est dense. À la fin de chaque tick passé en `WINDUP` ou `ACTIVE`, `capture_blade()` garde la lame (garde, pointe, et en `ACTIVE` les lames intermédiaires du visuel). **La trace se fait au début du tick** (avant la machine à états, l'état est encore `ACTIVE`) : pendant `ACTIVE`, la lame est balayée entre la capture précédente et la nouvelle : `trace_substeps` (4) lames, chacune avec `trace_points_per_blade` (5) points de la garde à la pointe, un rayon par point et par instant, plus un rayon le long de la lame à chaque instant. Les rayons visent la seule couche 4, avec `hit_from_inside`, en excluant les hitboxes de l'attaquant (`trace_max_targets_per_ray` cibles derrière la première, `DamageRules`). Chaque candidat porte son instant : **la zone retenue est la plus précoce réellement traversée** (à égalité, le point le plus proche de la pointe). Une cible n'est touchée qu'une fois par coup (`_hit_set` indexé par le `get_instance_id()` de l'unité touchée). Les coups trouvés sont **mis en file** puis appliqués en fin de tick (voir §5, « Fin de tick »). Les positions viennent du visuel *tel qu'il est à la fin du tick précédent* (pose et cap du tick précédent) : un décalage constant d'un tick, identique pour tous ; le texte et le code concordent. Les hitboxes sont lues à l'état du serveur physique à ce moment, c'est-à-dire à la fin du tick précédent pour toutes les unités (les tests qui font avancer les unités à la main passent par `Phase2Fixture.step()`, qui publie les transformations après chaque tour).

**Couches de collision** :
- 3 = `units` (valeur 4) : capsules des unités, qui entrent en collision avec les couches 1, 2 et 3 ;
- 4 = `hitboxes` (valeur 8) : zones de dégâts.

Les traces d'arme ne visent que la couche 4.

**Caméras** **(amendé)** : `UnitCameraRig` (`game/camera/`) ne fait que lire. Ses réglages sont dans `UnitCameraSettings` (`game/data/camera/unit_camera.tres`). 3e personne à l'épaule : le pivot est à `pivot_above_head` (0,28 m) **au-dessus de la tête** (≈ 1,9 m), la caméra est inclinée vers le bas (`pitch_offset_degrees` −14°), sur un bras de 3 m (`SpringArm3D` contre les couches 1 et 2, pas contre les unités), avec un décalage d'épaule de 1,3 m. Un rayon latéral du pivot vers l'épaule raccourcit le décalage près d'un mur (retour progressif, `shoulder_return_speed`). Ces valeurs viennent d'un balayage mesuré : à 0,9 m, 1,2 m, 1,6 m et 2,4 m de l'adversaire, sa tête est visible partout, son torse dès 1,2 m (les anciennes valeurs cachaient tout l'adversaire au contact). 1re personne au socket `head`, touche V (`toggle_view`). La caméra n'utilise que la **position globale** des sockets (`target.to_local(head.global_position).y` pour la hauteur du pivot : plus de 0,12 en dur). Piste pour la **latence du joueur local** : `look_yaw` n'est échantillonné qu'à 60 Hz. Pour le joueur local, la caméra lit donc `controller.live_look()` (angles de la souris au dernier événement) au lieu de `unit.look_yaw` ; la simulation, elle, garde la valeur du tick. Pour que la position suive aussi sans saccade à plus de 60 images par seconde, la caméra utilise `get_global_transform_interpolated()` ; il restera à activer `physics/common/physics_interpolation` dans le projet à l'intégration (non fait ici : cela touche tous les nœuds du jeu). Remarque : le `SpringArm3D` ne place la caméra que dans son propre tick de physique : les tests lisent `camera.global_position` après de vraies images.

**Données** (`game/data/`) : les scripts sont dans `game/combat/` et `game/units/unit_stats.gd`, les `.tres` dans `game/data/combat/` (`arming_sword`, `round_shield`, `gambeson`, `mail`, `plate_partial`, `plate_full`, `damage_rules`) et `game/data/units/infantry_stats.tres`.
- `UnitStats` : vitesses, saut, PV, endurance, régénération (et son délai), seuil de fin d'épuisement, coûts, esquive, tampon d'entrées. **(amendé)** Aussi : vitesses de rotation en `WINDUP` (360°/s) et `ACTIVE` (90°/s), `attack_in_air` / `dodge_in_air` (faux : on n'attaque ni n'esquive en l'air), `airborne_grace_ticks`, `landing_min_air_ticks`, `floor_snap_length` et `sprint_floor_snap_length`, `sprint_min_forward`, `idle_ground_check_interval`, `corpse_settle_ticks`.
- `WeaponData` (valeurs de repli `fallback_*` pour une arme absente) : dégâts par type (tranchant, contondant, perforant), multiplicateurs léger (par coup du combo) et lourd, durées de préparation, d'action et de récupération (par coup), fenêtre d'enchaînement, seuil et durées de l'attaque lourde, coûts en endurance, ralentissement pendant l'attaque, longueur de lame.
- `ShieldData` : réduction au blocage, coût en endurance par impact (× multiplicateur de l'attaque), angle de protection, temps de levée, durée de l'impact, ralentissement, régénération.
- `ArmorData` : résistance par type de dégât et par zone, pénalités de vitesse et d'endurance.
- `DamageRules` : multiplicateurs de zone, plafond de résistance, étourdissements, et le balayage (`trace_substeps`, `trace_points_per_blade`, `trace_max_targets_per_ray`).
- `UnitCameraSettings` : toute la caméra (pivot, bras, épaule, inclinaison, champ de vision, collision, 1re personne).

Les valeurs non finies ou hors bornes sont refusées (`is_finite`, `maxf(0, …)`) dans `DamageModel`, `Health` et `Stamina`.

`HitInfo.damage` est le dégât calculé ; `HitInfo.damage_applied` est la vie réellement perdue (plafonnée à la vie restante).

**Dégâts** = Σ sur les types de dégât de (base de l'arme pour ce type × multiplicateur d'attaque × multiplicateur de zone × (1 − résistance de l'armure pour ce type et cette zone)), puis × (1 − réduction du bouclier) si le coup est paré. Le calcul est une fonction pure `DamageModel.compute(...)`, testée en headless. Un coup est paré si le bouclier est levé (`raise_ticks`) et si l'attaquant est dans l'angle de protection. Le blocage réduit puis coûte de l'endurance ; à zéro d'endurance, la garde casse et l'unité est étourdie (`STAGGERED`, 60 ticks). Un coup lourd non paré étourdit aussi (36 ticks), sauf une unité en pleine esquive. Les attaques et les esquives sont refusées en l'air. L'esquive donne des images d'invulnérabilité (ticks 3 à 12 de l'esquive). À zéro d'endurance l'unité est **épuisée** : ni sprint, ni attaque, ni saut, ni esquive tant que l'endurance n'est pas remontée à 25.

**Mesure** (micro-bench `tests/bench/units_bench.gd`, headless, RTX non utilisée) : 150 unités greybox, temps CPU de `Unit.simulate_tick` pour toutes les unités par tick de 16,7 ms, six scénarios (`-- scenario` pour n'en lancer qu'un). Après les corrections de la revue (deux séries, comparées au commit `4a0a3bf` sur la même machine) : à l'arrêt 2,9–3,0 ms (avant 2,4–2,8), en marche 5,0–5,4 (avant 4,9–5,3), en formation serrée 5,6–5,8 (avant 5,0–5,3), deux blocs qui se heurtent 5,2–5,6 (avant 4,7–5,1), en combat 4,8–5,4 (avant 4,3), cadavres 0,2 (avant 2,4–2,7 : une unité morte et couchée ne s'exécute plus). Le balayage dense coûte donc environ +10 à +25 % en combat ; le résolveur de fin de tick coûte 0,03 ms. Le plus gros poste reste `move_and_slide` (environ 1,9 ms pour 150 unités en marche) : la distance d'adhérence plus longue (0,3 m) n'est donc appliquée qu'au sprint (la garder en permanence ajoutait 1,5 ms en marche). Les unités immobiles au sol ne l'appellent qu'un tick sur huit. Pistes pour la phase 3 : niveaux de détail du tick selon la distance au joueur, et C++ si le profiler le justifie.

#### Changements depuis 4a0a3bf

Suite à la relecture de `4a0a3bf` (Claude Fable 5.2). Ce qui change pour les branches qui travaillent en parallèle (mannequin animé, adversaire du duel, sons) :

- **Nouveau signal** `Unit.attack_upgraded(kind)` ; `attack_started` n'est plus émis une seconde fois au passage en lourde.
- **`blocked(info)` est aussi émis pour un coup mortel paré**, avant `hit_received` et `died` (ordre complet ci-dessus).
- **`HitInfo.tick` est le tick global** (`CombatResolver.tick`), plus le tick de l'attaquant ; **nouveau champ** `HitInfo.damage_applied`.
- **Résolution des coups en fin de tick** : `CombatResolver` (nouveau, `game/combat/`). Les coups des traces sont mis en file et appliqués dans un ordre stable une fois toutes les unités passées ; `hit_landed` arrive donc après les ticks de toutes les unités. Les tests qui font avancer les unités à la main doivent appeler `CombatResolver.end_tick()` après chaque tour (`Phase2Fixture.step()` le fait).
- **Le visuel crée ses `Hitbox` dans `bind_unit`** (zone de type `Unit.Zone`) ; `get_socket`, `weapon_trace_points` et `bind_unit` sont obligatoires ; `weapon_blade_samples(count)` est une nouvelle interface optionnelle ; `reset_visual()` arrête le ragdoll.
- **Montage vérifié** : `Unit.validate_setup()`, `Unit.setup_errors`, `Unit.report_setup_errors` (`push_error` pour une unité sans `Hitbox` ou avec moins de 2 points de trace).
- **Nouvelles propriétés de `Unit`** : `is_airborne`, `is_settled`, `round_seen` (interne au résolveur).
- **`UnitController.attached_unit`** ; `set_controller` détache le contrôleur de l'unité précédente.
- **Morts** : une unité morte ne demande plus rien à son contrôleur, ne régénère plus d'endurance (plus de `stamina_changed`) et cesse de s'exécuter une fois couchée (`corpse_settle_ticks`) ; `respawn()` la réveille.
- **Règles** : on ne peut ni attaquer ni esquiver en l'air (réglable dans `UnitStats`), la rotation est limitée en `WINDUP` et `ACTIVE`, un coup lourd n'étourdit pas une unité qui esquive.
- **Greybox** : la 3e attaque légère est un coup vertical centré (l'ancien passait à droite de la tête de 17 cm) ; la tête ne sort plus de la capsule pendant une esquive ou un étourdissement.
- **Caméra** : `UnitCameraSettings` (`.tres`), pivot au-dessus de la tête, inclinaison vers le bas, épaule plus large, rayon latéral contre les murs, positions globales des sockets uniquement.
- **Joueur** : le relâchement de la souris envoie le relâchement d'une attaque tenue.
- **Données** : nouveaux champs de `UnitStats`, `DamageRules` et `WeaponData` (voir « Données »). `floor_snap_length` vaut 0,1 m (défaut du moteur) et 0,3 m au sprint.

### 5.2 L'adversaire simple du duel

`DuelAIController` (`game/units/controllers/duel_ai_controller.gd`) est un `UnitController` ordinaire : un `UnitCommand` par tick, comme un joueur. Il se bat à l'épée et au bouclier, avec la même scène `Unit`. Ce n'est pas le soldat de la phase 3 (arbre LimboAI), mais ses trois briques sont faites pour être reprises.

```
DuelPerception ──▶ DuelDecision ──▶ DuelAction ──▶ UnitCommand
(game/ai/duel/)    (intention, plan,    (cap, déplacement,
                    garde, esquive)      boutons)
```

- **Perception honnête** (`duel_perception.gd`). L'IA lit ce qu'un joueur voit : position, orientation, vitesse de l'adversaire (suivies en temps réel) ; son état de combat, le coup (léger ou lourd, numéro dans l'enchaînement) et la phase d'animation `state_progress` (**lus avec le délai de réaction**, par un tampon circulaire de 64 ticks) ; l'essoufflement en trois niveaux (frais, essoufflé, épuisé). Elle ne lit jamais `last_command`, le contrôleur de l'adversaire, ni un état futur. Les durées d'une arme sont lues dans la `WeaponData` de l'adversaire (un joueur les apprend en jouant). Des événements en sortent, vrais pendant un tick : début d'une attaque, passage au coup lourd, fente tenue (la préparation reste levée plusieurs observations de suite), fin du coup, ouverture (récupération, étourdissement, impact sur le bouclier).
- **Décision** (`duel_decision.gd`). L'intention affichée (`APPROACH`, `CIRCLE`, `ATTACK`, `DEFEND`, `DODGE`, `RETREAT`) est **dérivée** de variables persistantes à hystérésis (mode de distance avec seuils d'entrée et de sortie différents, minuteur de strafe, minuteur de garde, plan d'attaque, ordre d'esquive) : elle ne peut pas osciller d'un tick à l'autre, et une retombée d'un tick entre deux intentions engagées n'est pas annoncée. Les décisions calmes (lancer une attaque) sont prises toutes les 8 à 14 ticks, avec un tirage pondéré par l'agressivité, l'ouverture de l'adversaire et un délai entre deux plans. Les réactions sont dirigées par les événements : à chaque attaque vue, **un seul tirage** (un entier de 32 bits découpé en trois champs : quelle réaction, quelle erreur de date, quelle attention ensuite) donne esquive, parade ou rien (l'erreur) ; l'esquive est datée pour que ses images d'invulnérabilité encadrent l'impact estimé ; un coup lourd tenu est reconnu à sa fente levée, et l'attaque en cours est alors seulement **réévaluée** avec le même tirage (la date de l'esquive est recalculée, une parade qui ne peut pas payer un coup lourd devient une esquive), sans nouveau tirage. Le délai de réaction dérive d'un tick par tick vers une nouvelle valeur après chaque attaque (l'attention varie, mais le passé lu ne saute jamais). Une attaque légère se voit trop tard pour être parée depuis son seul début (10 ticks de préparation, plus 2 de trajet, pour un délai de réaction de 9 à 26 ticks selon la difficulté) : la réaction sert surtout contre les coups lourds et les enchaînements ; contre un coup léger, la défense vient de la **garde d'anticipation** (`guard_stance_chance`, boucliers levés par périodes quand l'adversaire est à portée) et de la garde maintenue après une parade (le coup suivant d'un enchaînement). L'IA frappe en 1 à 3 coups, ou en attaque lourde quand l'adversaire est épuisé, de dos ou campé derrière son bouclier ; elle punit une ouverture (coup raté, étourdissement, contre après esquive) ; elle recule et cesse d'attaquer sous un seuil d'endurance, ne lance pas une attaque qui entamerait sa réserve, et ne pare pas si le bouclier ne peut pas payer l'impact (une garde cassée coûte 60 ticks d'étourdissement). Un détecteur d'immobilité inverse le strafe et recule si l'unité reste bloquée.
- **Action** (`duel_action.gd`). Construit la commande : cap vers l'adversaire à vitesse de rotation limitée (plus lente pendant un coup), déplacement dans le repère du regard, `block`, impulsions `attack_pressed` / `attack_released` / `dodge`. Le plan d'attaque presse le coup quand l'adversaire est à `engage_distance`, enchaîne dans la fenêtre de combo de l'arme, et tient la lourde le temps voulu.
- **Difficulté** : `DuelAIDifficulty` (`game/data/ai/duel_ai_difficulty.gd`), trois `.tres` : `duel_ai_easy`, `duel_ai_normal`, `duel_ai_hard`. Elle contient le délai de réaction et sa variation, les probabilités de parer et d'esquiver, la garde d'anticipation, l'agressivité, la longueur des enchaînements, la probabilité de punir, la distance préférée et sa tolérance, la distance d'engagement, les seuils d'endurance (recul et reprise, avec hystérésis), la réserve d'endurance, la vitesse de rotation, mais aussi les seuils de la perception (essoufflement, fente tenue), les arcs de vue, les fenêtres de punition, les ouvertures de l'adversaire, les distances d'attaque et d'enchaînement, les délais de blocage et les paramètres du détecteur d'immobilité. Ne restent en dur que des constantes de structure (tirage à pile ou face, bornes à zéro, taille du tampon de perception).
- **Déterminisme** : un `RandomNumberGenerator` par contrôleur. Graine passée à la création (`rng_seed`) ou, à zéro, dérivée de `unit_id`. Même graine et mêmes entrées : même combat, tick pour tick (testé sur 3 000 ticks). Reprendre le contrôle de l'unité (F8) ne remet pas le générateur à zéro : la graine n'est posée qu'à la première prise. **Ordre de traitement des unités** : les positions et l'état de combat de l'adversaire sont lus en direct ; si l'adversaire est traité avant l'IA dans le même tick, l'IA voit donc son état avec un tick de fraîcheur de plus (le délai de réaction vaut « délai + 0 ou 1 tick »). On l'accepte et on ne normalise pas : les tests de tendance (défense, durée des combats) sont refaits dans l'ordre inverse.
- **Cible** : l'unité vivante la plus proche d'une autre armée parmi les unités sœurs (ou celle donnée à `set_target()`), recherchée toutes les 30 ticks, avec une marge pour ne pas osciller entre deux cibles. `army_id` est respecté : pas de coup contre un allié.
- **Débogage** : `debug_text()` (difficulté, intention, garde, raison, délai) est affiché par `DuelHud` à côté de chaque unité pilotée par l'IA.

**Scènes** : dans `tests/duel/duel_greybox.tscn`, l'adversaire est piloté par l'IA par défaut (F8 : IA ou mannequin immobile, F9 : difficulté). `tests/duel/duel_ai_vs_ai.tscn` est la démo IA contre IA (caméra de spectateur, nouvelle manche à chaque mort).

**Tests** : `tests/unit/test_phase2_duel_ai.gd` (IA contre mannequin, défense par difficulté, déterminisme, endurance, absence d'oscillation, mort, armée, délai de perception, ordre des unités inversé, et des tests directs : un appui bref et un appui tenu ne se distinguent qu'après le délai de réaction, la fente tenue est reconnue et jamais un appui bref, l'IA enchaîne, elle repart de zéro après une mort, un respawn ou un changement de contrôleur, la portée de vue est respectée).

**Mesure de la défense** (`tests/unit/duel_defence_meter.gd`) : l'attaquant `DuelAttackLoopController` frappe sans fin (toutes les 50 ticks), toujours tourné vers l'IA. Chaque **appui** est compté puis classé : paré (le coup touche le bouclier levé), esquivé (l'IA est invulnérable pendant la phase active du coup et l'attaquant s'était approché à portée), touché, ou raté (hors de portée, un coup dans le vide n'est pas une défense). Les coups lourds sont comptés une fois, dans leur catégorie. 6 graines × 3 000 ticks, coups légers :

| | appuis | parés | esquivés | touchés | ratés | **défendus** |
|---|---|---|---|---|---|---|
| facile | 237 | 32 | 0 | 89 | 114 | **14 %** |
| normal | 258 | 72 | 0 | 99 | 86 | **28 %** |
| difficile | 203 | 43 | 48 | 87 | 24 | **45 %** |

(Avant réglage de la garde d'anticipation, même protocole : 1 %, 9 %, 39 %.) Coups lourds seuls (un coup sur deux est tenu jusqu'à la fente, 4 graines) : facile 26 %, difficile 72 % des appuis défendus : c'est là que le délai de réaction sert.

**Coût** (`tests/bench/duel_ai_bench.gd`, headless, 150 `DuelAIController` en 75 duels, 600 ticks mesurés, machine chargée par ailleurs) : les 150 contrôleurs seuls coûtent **3,3 à 3,6 ms par tick de 16,7 ms**, soit 22 à 24 µs par IA, quelle que soit la difficulté. Le `simulate_tick` complet des 150 unités (contrôleurs compris) fait 9 à 10,5 ms, contre 4,4 ms avec des `ScriptedController` (micro-bench de §5.1). Environ 20 % du budget pour la seule décision : trop pour le soldat de la phase 3, qui devra décider à fréquence réduite (perception et décision tous les 3 à 6 ticks, par niveau de détail selon la distance au joueur) ; ici, tout tourne à chaque tick. Les briques `DuelPerception` et `DuelDecision` se prêtent à cette réduction : la perception n'écrit dans son tampon que quelques tableaux typés, la décision ne tire au sort qu'aux événements et toutes les 8 à 14 ticks.

## 6. Outils de développement

**Règle : rien ne s'ouvre sur l'écran du développeur.** Il travaille sur la même machine, donc tout tourne en headless ou sur un écran virtuel.

| Besoin | Outil |
|---|---|
| Moteur | Godot 4.7.2 dans `~/.local/opt/godot-4.7.2/`, commande `godot` dans `~/.local/bin` |
| Import | `godot --headless --path . --import` |
| Tests de logique et de configuration | `godot --headless --path . --script res://tests/run_tests.gd`. Lance chaque méthode `test_*` des suites `tests/unit/test_*.gd` (sous-classes de `TestSuite`) ; code de sortie 1 en cas d'échec. |
| Captures d'images | `tools/render_offscreen.sh capture <scène> <dossier>` : écran X virtuel (Xvnc) rendu par le vrai GPU NVIDIA, images en PNG via le Movie Maker de Godot |
| Lancement de vérification | `tools/render_offscreen.sh run <scène> [images]`, puis chercher `SCRIPT ERROR` / `ERROR` dans le log |
| Mesure de performance | Dans le moteur (temps GPU et CPU par image). Le FPS sur l'écran virtuel est plafonné par la copie vers Xvnc et ne sert pas de mesure. Bench de la carte : voir §3 ; micro-bench des unités (`godot --headless --path . --script res://tests/bench/units_bench.gd`) : voir §5.1 ; bench « 150 soldats » en phase 3. |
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
