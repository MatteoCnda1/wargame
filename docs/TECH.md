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

**Entrées de grottes (phase 1b)** : chaque `MapCave` peut porter un `CaveStyle` (Resource dans `game/data/caves/`), un style par grotte ; sans style, l'ancienne approche creusée reste.
- **Styles** : `natural_cleft` (faille naturelle envahie de végétation) et `timbered` (étais de bois : deux poteaux et un linteau de travers). Prévus plus tard, pas encore codés : porte encastrée dans la roche, cascade au pied d'une falaise. Tous les réglages sont dans le `.tres` du style (aucune valeur en dur dans le code des entrées, sauf le collier et la lèvre des bouches sans style).
- **Principe (bouche en retrait)** : la bouche du tunnel est reculée de `recess` mètres **dans** la colline (`TerrainBuilder._find_recess`, par entrée : là où le terrain domine assez le plafond). Devant, `_carve_entrance` creuse une tranchée en déblai seul (`min(relief, cible)`) : mur de fond, flancs, sol qui suit le sol du tunnel puis le sol naturel sans jamais monter ni descendre de plus de `trench_slope` par mètre (le sol naturel est abaissé au besoin, une bosse ou une marche coupait le maillage de navigation). Le profil de l'ouverture est irrégulier (`CaveEntrance.profile`). La roche est peinte sur la carte de contrôle autour des déblais (`rock_paint_radius`).
- **Terrassement mesuré** à la construction (`TerrainBuilder.earthwork`, fenêtre de 70 × 60 m autour du point où le chemin du tunnel rejoint la colline) : remblai 0 m³ et hausse maximale ≤ 0,12 m pour les trois ouvertures (déblai 480 à 1 740 m³). Avant (relu par Fable 5.2) : remblai 1 084 à 1 420 m³, hausse jusqu'à 8,9 m. Les tests plafonnent le remblai (`MAX_FILL`) et la hausse (`MAX_RISE`).
- **Raccord** : le terrain 1 m ne suit pas une paroi raide, donc une « peau » de roche (`CaveMeshBuilder.build_portal`) recouvre les trous ; son premier anneau recouvre de 20 cm l'anneau de bouche, lui-même plaqué sur la paroi (`CaveEntrance.snap_to_face`). Le seuil (`_add_apron`) est un sol à part, **avec collision** (forme concave à une face) et source du navmesh (`NavChunkBaker.add_faces`) : c'est ce qui manquait (une capsule tombait ou restait coincée). `TerrainBuilder.uncovered_points` vérifie en 3D qu'aucune maille retirée n'échappe à la peau.
- **Contrôles** : `tests/map_view/cave_holes_check.tscn` rend chaque ouverture sur fond magenta et compte les pixels de vide sous l'horizon, dans une zone autour de l'ouverture, sans les arbres et sans les vides reliés au ciel (voir l'en-tête du script) : 0 px sur 21 vues dans les deux préréglages. `tests/map_view/cave_walk_N.tscn` fait marcher une caméra à hauteur d'yeux jusque dans le tunnel (vidéos). Les tests font marcher une capsule (r 0,35 m, 1,8 m) par plusieurs files dans les deux sens à travers chaque seuil, sondent la largeur libre à 0,3 / 1,0 / 1,9 m (un rayon qui ne touche rien est un échec) et la largeur du navmesh. Limite connue : la peau de roche de la bouche n'a pas de collision propre ; un rayon rasant exactement le joint entre tunnel et terrain, dans le premier mètre, peut passer entre les deux.
- **Habillage** : rochers fermés du jeu de mousse (`moss_set`, `CaveDressing`) : linteau, jambages, rochers de contour qui ne coupent jamais le profil de l'ouverture (`_clear`) et de pied ; les coques minces (`wall_plates`) sont désactivées (0) car elles laissaient des triangles noirs. Buissons et branches mortes en MultiMesh (`bushes`, `branches`), racines courbes collées au mur, étais, sol humide (`cave_wet` → poids de boue).
- **Brume** : `CaveMist` utilise un `FogVolume` bas (dense au sol, déborde de `mist_spill` m hors de la bouche) si le preset a `volumetric_fog`, sinon une carte d'assombrissement (`cave_fade.gdshader`).
- **Coût** : triangles par entrée, LOD 0 : 127 à 177 k (340 à 363 k avant) ; les rochers sont pris un cran plus bas (`rock_lod_bias`). Mesures du banc « battle_01 » (moyenne de 3 passes alternées base / branche, 320 × 180) : préréglage bas 7,90 ms (base 7,91), haut 24,78 ms (base 24,97) : pas de coût mesurable sur les 12 vues du banc, qui ne sont pas toutes tournées vers les grottes (le relevé annoncé 0,08 ms et les +0,14 à +0,59 ms mesurés en relecture portaient sur l'ancienne version, 329 k triangles par entrée). Passes : bas base 7,85 / 7,92 / 7,95, branche 7,86 / 7,89 / 7,94 ; haut base 24,92 / 24,98 / 25,00, branche 24,72 / 24,81 / 24,82.
- **Réglages** : tout est dans `CaveStyle` (tranchée, ouverture, peau, cadre de roche, étais, végétation, brume, sol humide).

**Rendu de la carte (phase 1b, étapes sol, vent, roseaux, herbe, buisson)** : un commit par étape sur `t3/phase1b-ground-wind-vegetation`, la carte reconstruite à chaque étape avec `tools/build_map.gd`.
- **Sol** (`GroundStyle`, `game/data/terrain/ground_temperate.tres`, lu par `TerrainBuilder`) :
  - Terre humide et sombre près de l'eau : `damp_at` mesure la distance au bord de l'eau (bruit d'effilochage), s'arrête quand le sol monte de 1,6 à 4,5 m au-dessus du niveau de l'eau, et ajoute de la boue sur la carte de contrôle (jamais sur la route). Les gués sont piétinés sur 34 m (`ford_mud`), mais le centre de la route reste de la terre.
  - Variation de couleur à grande échelle sur la carte de couleur : herbe sèche et herbe grasse (deux bruits, 220 m et 45 m ; la teinte sèche reste hors des forêts et du sol humide, où elle virait au rouille), brillance fine, ombre de forêt, teinte des dépôts d'érosion (verte) et des zones arrachées (ocre), ravines assombries, sol mouillé (teinte et rugosité).
  - Plaques d'herbe usée : intensité 0,16 (0,55 avant) et fréquence 2,6, soit à peine visibles.
  - Matériau Terrain3D : variation macro (deux couleurs, deux échelles), « dual scaling » sur la texture d'herbe (45 à 160 m), `blend_sharpness` 0,7.
  - **Piège de Terrain3D 1.1.0** : `set_shader_param` appelé **avant** que le matériau soit attaché à un `Terrain3D` dans l'arbre est perdu. Avant cette étape, les réglages du matériau de `build_map.gd` n'étaient donc jamais enregistrés (le `.tres` ne portait que des `null`), et la variation macro restait blanche (sans effet). `_tune_material` règle maintenant les paramètres après l'ajout au Terrain3D (et une image). Retirés au passage : `world_noise_height` et `world_noise_scale`, qui n'agissaient pas non plus : les collines de fond gardent leur forme par défaut.
  - `get_shader_param` renvoie `null` même pour une valeur réglée : les tests lisent `_shader_parameters`.
  - **Coût** : le `dual scaling` coûte 1,1 ms au bench en préréglage bas (RTX 2050, mesuré en alternance, `--graphics-set terrain_dual_scaling=true`). C'est donc un champ de `GraphicsPreset` (`terrain_dual_scaling`, faux en bas, vrai en haut, 2,1 ms en haut), appliqué par `Graphics` au `Terrain3D` qui entre dans l'arbre. Le matériau enregistré l'a désactivé (`build_map.gd`) : le shader n'est généré qu'une fois au chargement en bas ; seules les valeurs `dual_scale_*` sont dans `GroundStyle`. Les paramètres `dual_scale_*` survivent à la régénération du shader (ils sont dans `_shader_parameters`).
- **Vent commun** : `wind.gdshaderinc` déclare sept paramètres globaux de shader (`wind_direction`, `wind_strength`, `wind_gust_strength`, `wind_gust_speed`, `wind_gust_scale`, `wind_sway_speed`, `wind_flutter`, déclarés dans `project.godot` `[shader_globals]` pour que les shaders compilent avant tout) et les fonctions `wind_dir()`, `wind_gust()`, `wind_force()`, `wind_oscillation()`.
  - Une rafale est un front de vent plus fort qui traverse la carte à `wind_gust_speed` m/s dans le sens du vent. Sa position ne dépend que de la position dans le monde et de l'heure : tous les shaders qui appellent `wind_force(xz, TIME)` voient la même rafale, qui passe donc sur l'herbe, les roseaux, les fleurs, les fougères et les couronnes des arbres l'une après l'autre.
  - Les réglages sont dans une Resource `WindSettings` (`game/data/environment/wind_temperate.tres` : cap 70°, force 0,28, rafales 0,6, 9 m/s, une rafale tous les 110 m environ), appliquée par l'autoload `Wind` (`game/core/wind.gd`, `Wind.apply(settings)` pour changer le vent d'une carte).
  - Lu par : `grass_process.gdshader` (le vent par touffe, à la fréquence du process), `grass_blade.gdshader`, `foliage.gdshader` (arbres, fougères, buissons) et `wind_plant.gdshader` (roseaux, fleurs). Le `wind_sway` de `foliage.gdshader` veut maintenant dire « mètres d'inclinaison à `wind_reference_height` dans le vent maximal » (chêne 0,6 à 10 m, conifère 0,4, fougère 0,12 à 0,4 m, buisson 0,4 à 2 m). Les anciens paramètres de vent par matériau ont disparu.
  - Tests : `tests/unit/test_phase1b_wind.gd` (paramètres déclarés, valeurs du `.tres` égales aux valeurs par défaut de `project.godot`, autoload, aucun shader de plante sans l'include ni avec un vent à lui). **Coût mesuré : nul** (9,0 ms avant et après l'étape, bas).
- **Roseaux et fleurs** (`PlantGenerator`, `PlantStyle`, `game/data/vegetation/plants/*.tres`, `tools/build_plants.gd`) : touffes de lames en rubans (roseaux 2,2 à 2,3 m, massettes à tête brune, quatre fleurs : pâquerette, bouton-d'or, bleuet, coquelicot), 3 LOD, couleurs de sommets en sRGB converties dans `wind_plant.gdshader`. Aucun asset tiers : le générateur est la source (graine fixe par style et variante).
  - `ScatterRule` gagne : `near_water` (bande de `water_inside` m dans l'eau à `water_outside` m sur la berge, la distance de rivière habituelle est alors ignorée), `ford_clearance`, `patch_frequency` et `patch_threshold` (un bruit à soi, pour que chaque couleur de fleur ait ses plaques) et `cast_shadows`. Les règles ajoutées en fin de `layout.vegetation` ne bougent aucune autre placement (graine par rang de règle).
  - Sur `battle_01` : 2 412 roseaux et 523 massettes, environ 17 000 fleurs en plaques.
- **Herbe** (`GrassSpecies`, `game/data/vegetation/grass/*.tres`) : un `GrassField` par espèce (la première garde le nom `Grass`). Prairie (celle d'avant, herbe usée à 0,8 de densité au lieu de 0,55), herbe sèche haute (dorée, 1,1 à 1,9 fois plus haute que la prairie, en plaques de 36 m, deux fois plus clairsemée) et fines touffes (6 lames, basses, en plaques de 26 m). Densité par texture de terrain dans le `.tres` de l'espèce (plus en dur dans `build_map.gd`).
  - **Masque de dégagement** (`TerrainBuilder.make_clearing_image`, `generated/grass_clearing.res`) : route (+0,6 m), gués (+3 m) et approche des grottes (7 m) sont interdits à toutes les espèces, dans le shader de placement. Avant, le centre de la route (mi-terre, mi-herbe usée) portait environ 27 % d'herbe.
  - Chaque espèce a sa grille de particules : le coût de l'herbe croît avec leur nombre (voir le tableau de mesures).
- **Buisson et souches** : `bush.tres` (`TreeSpecies` de petit arbre à feuillage large, 14 branches depuis le pied, cartes de feuilles de chêne de 0,85 m, 2 000 à 2 600 triangles au LOD 0, 4 variantes), 336 sur la carte, aux lisières et en bosquets (`forest_edge_only`), sans collision. Souches procédurales (`StumpGenerator`, `tools/build_stumps.gd` : coupe nette avec anneaux de croissance, brisée, pourrie, 374 triangles au LOD 0), **sur la répartition d'avant** (6 par hectare en forêt, aucune à découvert, échelle 0,8 à 1,2, collision) : 29 sur la carte contre 31 avant.
  - **Navmesh** : 117 524 polygones contre 117 468 avant (+56, +0,05 %), parce que les nouvelles souches (29, deux de moins qu'avant) n'ont pas la même emprise que l'ancienne. Les collisions du terrain et des grottes ne bougent pas ; les étapes 1 à 4 reproduisent exactement le navmesh et les colliders de la base (un seul fichier ajouté dans `generated/` : le masque d’herbe). Une première version de l'étape 5 avait 97 souches (121 877 polygones) : retirée à la relecture, l'ordre était « plus lisibles », pas « plus nombreuses ».
  - **Limites connues** : (1) `TIME` des shaders revient à 0 à `rendering/limits/time/time_rollover_secs`, et le front des rafales saute alors une fois : le projet le règle à un jour (86 400 s) au lieu d'une heure. (2) `GrassField.set_density` (appelé par `Graphics`) reconstruit les cellules d'un champ déjà lancé, donc un changement de préréglage en partie refait aussi l'herbe ; le facteur `spacing_scale` de l'espèce s'applique à chaque fois (`spacing()`), sans se cumuler.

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
| 12/12/2026 | Même carte (avec la végétation basse), préréglage **bas**, GTX 1650 Super (PC Windows du réseau), 1080p, 2 passes | 7,9 ms | 10,3 – 12,8 ms | 335 – 888 | 0,7 – 1,6 M |
| 12/12/2026 | Même carte, préréglage **haut**, GTX 1650 Super, 1080p, 2 passes | 22,3 – 22,5 ms | 28,5 – 39,7 ms | 803 – 1 904 | 1,9 – 3,8 M |
| 13/12/2026 | Base `dfacf29` (avant la carte 1b), préréglage **bas**, RTX 2050, 3 passes en alternance | 7,75 – 7,80 ms | 8,86 – 8,92 ms | | |
| 13/12/2026 | Carte 1b terminée (`d16a03b`), préréglage **bas**, 3 passes en alternance | 8,42 – 8,52 ms | 9,54 – 9,66 ms | | |
| 13/12/2026 | Base `dfacf29`, préréglage **haut**, 3 passes en alternance | 24,16 – 24,32 ms | 27,89 – 28,03 ms | | |
| 13/12/2026 | Carte 1b terminée (`d16a03b`), préréglage **haut**, 3 passes en alternance | 29,29 – 29,50 ms | 33,56 – 34,08 ms | | |
| 13/12/2026 | Base `dfacf29`, préréglage **bas**, 3 passes en alternance (après les corrections de relecture ; le GPU chauffe d'une passe à l'autre, la base aussi) | 7,78 – 8,23 ms | 8,89 – 9,36 ms | | |
| 13/12/2026 | Carte 1b après relecture (`dca57ef`), préréglage **bas**, mêmes passes | 8,53 – 8,96 ms | 9,66 – 10,11 ms | | |
| 13/12/2026 | Base `dfacf29`, préréglage **haut**, mêmes passes | 24,68 – 25,55 ms | 28,53 – 29,65 ms | | |
| 13/12/2026 | Carte 1b après relecture (`dca57ef`), préréglage **haut**, mêmes passes | 30,35 – 30,81 ms | 34,81 – 35,87 ms | | |

**Coût de la carte 1b (13/12/2026, RTX 2050, `RESOLUTION=320x180`)** : le préréglage bas passe de 7,8 à 8,5 ms (+0,7 ms, pire p95 9,7 ms, sous les 10 ms demandés). Le haut passe de 24,3 à 29,4 ms (+5,1 ms, +21 %). Après les corrections de relecture (souches, teinte du sol, massettes), 3 nouvelles passes en alternance donnent le même écart : +0,73 à +0,76 ms en bas, +5,3 à +5,7 ms en haut. Les valeurs absolues montent d'une passe à l'autre (le GPU chauffe, la base aussi) : en bas, le pire p95 atteint 10,1 ms à la 3e passe contre 9,4 ms pour la base, donc la marge sous 10 ms est mince à chaud.
- Par étape en bas (moyenne GPU) : base 7,75 ; sol 9,0 (dont 1,1 ms de `dual scaling`, retiré depuis du préréglage bas) ; vent 9,0 ; roseaux et fleurs 8,9 à 9,0 ; herbes 9,8 ; buissons et souches (avec `dual scaling` coupé en bas) 8,8 ; fines touffes espacées de 1,1 : 8,5.
- Par étape en haut : base 24,3 ; sol 26,7 ; vent 26,6 ; roseaux et fleurs 26,7 ; herbes 31,3 ; final 29,4.
- Ablations en haut sur l'état final : `terrain_dual_scaling=false` 27,4 (le dual scaling coûte 2,1 ms) ; `grass_grid=1` 25,1 (toute l'herbe, les trois espèces, coûte environ 4,4 ms).
- Le haut est donc le préréglage qui a payé le plus : sol à double échelle (2,1 ms) et trois champs d'herbe au lieu d'un. Le but du haut est la 4070 Super, non mesurée ; si elle est trop juste, les leviers sont `spacing_scale` des espèces `tall_dry` et `fine_tufts`, puis le dual scaling.

**Sous Windows** (PC du réseau, GTX 1650 Super, Ryzen 5 2600) : le projet s'importe en 5 min 25 s et les 125 tests passent en 32 s. Le bench se lance dans la session ouverte par une tâche planifiée (`schtasks /IT`), car un processus lancé par SSH n'a pas de bureau et Vulkan n'y crée pas de fenêtre. La GTX 1650 Super fait jeu égal avec la RTX 2050 du portable en préréglage bas et la dépasse d'environ 9 % en haut. La vue 8 (forêt) a les pires p95 : jusqu'à 39,7 ms en haut lors d'une passe.

**Outil** `tools/windows_pc.sh` (hôte `WINDOWS_PC`, par défaut l'alias SSH `pc197`) :
- `sync <branche>` envoie n'importe quelle branche locale, même non poussée. Les commits absents de GitHub voyagent en bundle git, les objets LFS manquants en une archive tar.
- `tests` lance l'import puis la suite de tests en headless.
- `bench [low high]` lance le bench de la carte dans la session ouverte.

Par exemple, la branche des sons passe sous Windows : 1 440 tests sur 1 440, en 57 s.

**Préréglages graphiques** : une Resource `GraphicsPreset` par niveau (`game/data/graphics/low.tres`, `high.tres`). L'autoload `Graphics` (`game/core/graphics.gd`) l'applique à chaque nœud qui entre dans l'arbre : environnement, soleil, herbe et viewport. Les cartes ne portent donc aucun réglage de qualité.
- On choisit le préréglage avec `--graphics low|high` (haut par défaut), en attendant le menu d'options.
- `--graphics-set sdfgi=false,ssao=false` change un seul champ, pour mesurer ou déboguer une fonction. Exemple : `RESOLUTION=320x180 tools/render_offscreen.sh run res://tests/bench/battle_01_bench.tscn 100000 -- --graphics high --graphics-set sdfgi=false`.

| Réglage | Bas (RTX 2050) | Haut (RTX 4070 Super) |
|---|---|---|
| Anticrénelage | FXAA | TAA |
| Ombres du soleil | 200 m, 2 cascades, atlas 2048 | 500 m, 4 cascades, atlas 4096 |
| Occlusion et lumière indirecte | Aucune (ciel seul) | SSAO, SSIL, SDFGI (6 cascades) |
| Brouillard | Brouillard de distance | Plus brouillard volumétrique |
| Herbe | Une touffe tous les 0,45 m (prairie ; herbe sèche ×1,4 et fines touffes ×1,1 plus espacées), grille de 3×3 cellules | Une touffe tous les 0,35 m (mêmes facteurs), grille de 5×5 cellules |
| Terrain, dual scaling | Non (coûtait 1,1 ms) | Oui (2,1 ms) |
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

**Déterminisme** : un même script de commandes, joué deux fois, donne exactement les mêmes états, coups et dégâts (testé, duel de 460 ticks). **L'ordre des unités dans l'arbre ne décide plus d'un échange simultané** : la détection (toutes les unités tracent contre les hitboxes telles qu'elles étaient à la fin du tick précédent) est séparée de l'application (`end_tick`, ordre trié). Deux coups mortels simultanés tuent les deux unités ; les tests inversent l'ordre de l'arbre et l'ordre des ticks et comparent les signaux. La **réaction** de la victime (`BLOCK_IMPACT`, `STAGGERED`) est appliquée au début de son tick suivant. `HitInfo.tick` est le tick **global** (`CombatResolver.tick`) du tour dans lequel le coup a été détecté, et que l'`end_tick` de ce même tour applique. Pour la phase 10 (réseau), `CombatResolver` est le point d'entrée d'un gestionnaire de tick global : il suffira de lui donner l'horloge du serveur.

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
- Combat : `combat_state`, `attack_kind`, `combo_index` (0, 1 ou 2 ; 0 pour une lourde), `state_progress`, `dodge_direction`, `is_dead`. **(amendé)** `is_airborne` (propriété : vrai dès le tick d'un **saut volontaire** et jusqu'à l'atterrissage ; la grâce `airborne_grace_ticks` ne vaut que pour une perte de sol sans saut ; sinon plus de `airborne_grace_ticks` sans contact avec le sol), `is_settled` (cadavre couché, plus simulé), `setup_errors` (voir « Vérification du montage »).
- Ressources : `health_value`, `stamina_value` (et `health.max_value`, `stamina.max_value`, `stamina.exhausted`).

**Durée des états et `state_progress`** **(amendé)** : un état de durée D est observé à la fin d'exactement D ticks. `state_progress` vaut `(ticks écoulés + 1) / D` : il vaut 1/D au premier tick et **exactement 1,0 au dernier**. États sans durée fixe : `IDLE` (progress 0), `BLOCKING` (monte jusqu'à 1,0 en `raise_ticks`, puis reste à 1,0), `WINDUP` d'une attaque tenue (reste à 1,0 en attendant le relâchement), `DEAD` (1,0). **Attaque lourde (amendé)** : une attaque légère tenue au-delà du seuil devient lourde. `attack_started(LIGHT, i)` n'est émis qu'**une fois**, à l'appui. Au tick du seuil, dans cet ordre : `attack_kind` passe à `HEAVY` et `combo_index` à 0 ; l'endurance du supplément est dépensée (`stamina_changed`) ; `state_ticks` repart de 0 (donc `state_progress` vaut 1/D du `WINDUP` lourd à la fin de ce tick, depuis la pose levée du `WINDUP` léger) ; puis `attack_upgraded(HEAVY)` est émis. `combat_state` reste `WINDUP` : aucun `combat_state_changed`. Un combattant épuisé ne charge pas : le coup part en léger.

**Signaux de `Unit`** :
- `combat_state_changed(state)` (émis aussi quand un état est ré-entré, par exemple un second `BLOCK_IMPACT`) ;
- `attack_started(kind, combo_index)`, une seule fois par attaque ;
- `attack_upgraded(kind)` **(nouveau)** : l'attaque légère tenue devient lourde (voir ci-dessus) ;
- `hit_landed(info)` et `hit_received(info)`, où `info` est un `HitInfo` : `tick` (**tick global** `CombatResolver.tick` du tour où le coup est détecté puis appliqué, le même pour tous les coups d'un tour), `attacker`, `target`, `zone`, `damage_type`, `damage`, `point`, `direction`, `blocked`, `attack_kind`, `combo_index`, et **(amendé)** `block_broken` (garde cassée par ce coup) et `lethal` ;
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

**Caméras** **(amendé)** : `UnitCameraRig` (`game/camera/`) ne fait que lire. Ses réglages sont dans `UnitCameraSettings` (`game/data/camera/unit_camera.tres`). 3e personne à l'épaule : le pivot est à `pivot_above_head` (0,28 m) **au-dessus de la tête** (≈ 1,9 m), la caméra est inclinée vers le bas (`pitch_offset_degrees` −14°), sur un bras de 3 m (`SpringArm3D` contre les couches 1 et 2, pas contre les unités), avec un décalage d'épaule de 1,3 m. Une **sphère** (la même que celle du bras) est balayée du pivot vers l'épaule, quelle que soit la direction du regard (`cast_motion`, plus un test de recouvrement côté épaule quand le pivot est déjà collé au mur) : le décalage raccourcit près d'un mur, au plus de `shoulder_shrink_speed` (12 m/s : un tronc fin à côté du pivot ne fait plus sauter la caméra) et il revient à `shoulder_return_speed`. Un rayon coupe aussi le bras quand le pivot est à moins d'un rayon de sphère d'un mur, cas où le balayage du `SpringArm3D` ignore ce mur. Ces valeurs viennent d'un balayage mesuré : à 0,9 m, 1,2 m, 1,6 m et 2,4 m de l'adversaire, sa tête est visible partout, son torse dès 1,2 m (les anciennes valeurs cachaient tout l'adversaire au contact). 1re personne au socket `head`, touche V (`toggle_view`). La caméra n'utilise que la **position globale** des sockets (`target.to_local(head.global_position).y` pour la hauteur du pivot : plus de 0,12 en dur). Piste pour la **latence du joueur local** : `look_yaw` n'est échantillonné qu'à 60 Hz. Pour le joueur local, la caméra lit donc `controller.live_look()` (angles de la souris au dernier événement) au lieu de `unit.look_yaw` ; la simulation, elle, garde la valeur du tick. Pour que la position suive aussi sans saccade à plus de 60 images par seconde, la caméra appelle `get_global_transform_interpolated()`, **mais l'interpolation de physique n'est pas activée** (`physics/common/physics_interpolation` est absent de `project.godot`) : tant qu'elle ne l'est pas, cet appel rend la position du dernier tick et la caméra avance par pas de 60 Hz. Rien n'est lissé aujourd'hui, ni pour la caméra ni pour les unités. L'activer touche tous les nœuds du jeu (unités, mannequins, projectiles futurs) et se décide en phase 3, avec le bench « 150 soldats », pas dans un correctif. Remarque : le `SpringArm3D` ne place la caméra que dans son propre tick de physique : les tests lisent `camera.global_position` après de vraies images.

**Données** (`game/data/`) : les scripts sont dans `game/combat/` et `game/units/unit_stats.gd`, les `.tres` dans `game/data/combat/` (`arming_sword`, `round_shield`, `gambeson`, `mail`, `plate_partial`, `plate_full`, `damage_rules`) et `game/data/units/infantry_stats.tres`.
- `UnitStats` : vitesses, saut, PV, endurance, régénération (et son délai), seuil de fin d'épuisement, coûts, esquive, tampon d'entrées. **(amendé)** Aussi : vitesses de rotation en `WINDUP` (360°/s) et `ACTIVE` (90°/s), `attack_in_air` / `dodge_in_air` (faux : on n'attaque ni n'esquive en l'air), `airborne_grace_ticks`, `landing_min_air_ticks`, `floor_snap_length` et `sprint_floor_snap_length`, `sprint_min_forward`, `idle_ground_check_interval`, `corpse_settle_ticks`.
- `WeaponData` (valeurs de repli `fallback_*` pour une arme absente) : dégâts par type (tranchant, contondant, perforant), multiplicateurs léger (par coup du combo) et lourd, durées de préparation, d'action et de récupération (par coup), fenêtre d'enchaînement, seuil et durées de l'attaque lourde, coûts en endurance, ralentissement pendant l'attaque, longueur de lame.
- `ShieldData` : réduction au blocage, coût en endurance par impact (× multiplicateur de l'attaque), angle de protection, temps de levée, durée de l'impact, ralentissement, régénération.
- `ArmorData` : résistance par type de dégât et par zone, pénalités de vitesse et d'endurance.
- `DamageRules` : multiplicateurs de zone, plafond de résistance, étourdissements, et le balayage (`trace_substeps`, `trace_points_per_blade`, `trace_max_targets_per_ray`).
- `UnitCameraSettings` : toute la caméra (pivot, bras, épaule, inclinaison, champ de vision, collision, 1re personne).

Les valeurs non finies ou hors bornes sont refusées (`is_finite`, `maxf(0, …)`) dans `DamageModel`, `Health` et `Stamina`.

`HitInfo.damage` est le dégât calculé ; `HitInfo.damage_applied` est la vie réellement perdue (plafonnée à la vie restante).

**Dégâts** = Σ sur les types de dégât de (base de l'arme pour ce type × multiplicateur d'attaque × multiplicateur de zone × (1 − résistance de l'armure pour ce type et cette zone)), puis × (1 − réduction du bouclier) si le coup est paré. Le calcul est une fonction pure `DamageModel.compute(...)`, testée en headless. Un coup est paré si le bouclier est levé (`raise_ticks`) et si l'attaquant est dans l'angle de protection. Le blocage réduit puis coûte de l'endurance ; à zéro d'endurance, la garde casse et l'unité est étourdie (`STAGGERED`, 60 ticks). Un coup lourd non paré étourdit aussi (36 ticks), sauf une unité en pleine esquive. Les attaques et les esquives sont refusées en l'air. L'esquive donne des images d'invulnérabilité (ticks 3 à 12 de l'esquive). **Règle** : un coup dont le premier contact tombe pendant l'invulnérabilité est esquivé en entier, même si la lame est encore dans la zone après la fin de l'invulnérabilité (une cible n'est touchée qu'une fois par coup). À zéro d'endurance l'unité est **épuisée** : ni sprint, ni attaque, ni saut, ni esquive tant que l'endurance n'est pas remontée à 25.

**Mesure** (micro-bench `tests/bench/units_bench.gd`, headless, RTX non utilisée) : 150 unités greybox, temps CPU de `Unit.simulate_tick` pour toutes les unités par tick de 16,7 ms, six scénarios (`-- scenario` pour n'en lancer qu'un). Après les corrections de la revue (deux séries, comparées au commit `4a0a3bf` sur la même machine) : à l'arrêt 2,9–3,0 ms (avant 2,4–2,8), en marche 5,0–5,4 (avant 4,9–5,3), en formation serrée 5,6–5,8 (avant 5,0–5,3), deux blocs qui se heurtent 5,2–5,6 (avant 4,7–5,1), en combat 4,8–5,4 (avant 4,3), cadavres 0,2 (avant 2,4–2,7 : une unité morte et couchée ne s'exécute plus). Le balayage dense coûte donc environ +10 à +25 % en combat. La hausse vient d'un coût fixe d'environ 0,3 ms par tick (relevé des lames, tri des coups) plus 0,1 à 0,3 ms de balayage ; mesurée en combat : +0,7 à +0,8 ms pour 150 unités ; le résolveur de fin de tick coûte 0,03 ms. Le plus gros poste reste `move_and_slide` (environ 1,9 ms pour 150 unités en marche) : la distance d'adhérence plus longue (0,3 m) n'est donc appliquée qu'au sprint (la garder en permanence ajoutait 1,5 ms en marche). Les unités immobiles au sol ne l'appellent qu'un tick sur huit. Pistes pour la phase 3 : niveaux de détail du tick selon la distance au joueur, et C++ si le profiler le justifie ; ne pas appeler `capture_blade()` hors de `WINDUP` et `ACTIVE` ; exclure du balayage les hitboxes d'une cible déjà touchée par le même coup.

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

#### Changements depuis 3712bba (corrections de fin de phase 2)

Suite à la relecture complète de fin de phase (« la phase close après corrections »). Ce qui change pour qui lit ou étend la simulation :

- **Instantané de fin de tour** : `Unit.seen() -> UnitSnapshot` (`position`, `yaw`, `combat_state`, `attack_kind`, `combo_index`, `state_progress`, `stamina_ratio`, `exhausted`, `round_index`). Tout ce qu'une unité (ou une IA) lit d'**une autre** unité pour décider passe par là : l'état à la fin du tour précédent, quel que soit l'ordre des ticks. Les signaux, `HitInfo` et les lectures de la propre unité restent en direct.
- **`CombatResolver.new_game()`** remet à zéro le tick global, la file et la séquence : à appeler au début d'une partie, avant que les unités tickent. Sans lui, `HitInfo.tick` et ce qui en dérive (la graine de la mort : `hash([unit_id, tick])`) dépendaient de la durée de vie du programme. `duel_greybox` et `demo_stage` l'appellent ; `reset()` (entre deux scénarios de test) ne remet rien à zéro.
- **`HitInfo.friendly`** (même `army_id` pour l'attaquant et la cible), dernier champ de `to_array()` (12 champs). La simulation ne traite pas ces coups autrement ; la pénalité de Faveur du GDD (§6) s'y accrochera.
- **`UnitCommand.from_array(data)`** est la réciproque de `to_array()` : `null` si la taille ou les types sont faux, entiers acceptés pour des flottants et flottants entiers pour des entiers (JSON), `sanitize()` appliqué. Test d'aller-retour, y compris à travers `JSON`.
- **`UnitController.on_respawn(unit)`** : `PlayerController` y remet son cap, son tangage et le bouton d'attaque d'après l'unité ; sans cela, le joueur réapparu regardait là où il regardait en mourant.
- **Arme perdue en plein coup** : si `equipment.weapon` devient `null` pendant `WINDUP`, `ACTIVE` ou `RECOVERY`, le coup est abandonné (retour à `IDLE`, enchaînement oublié) au lieu de lire `weapon.active_ticks` sur `null`. Le garde `BLOCK_IMPACT` sans bouclier levé, inatteignable, a été retiré de `_apply_reaction`.
- **Un coup ne traverse pas le décor** : voir « Coups au corps à corps » (rayon des épaules au point d'impact, `scenery_mask` et `scenery_ray_height` de `DamageRules`).
- **Une seule source par valeur** : `Unit.TICK_DELTA`, `Unit.COLLISION_LAYER` (vérifié contre les deux `.tscn`), `Hitbox.LAYER_VALUE`, `DroppedGear.SWORD_GRIP/SWORD_BLADE`. Plus de calques, de plans de caméra (`near_plane`, `far_plane` dans `unit_camera.tres`), de `% 6` (`ragdoll_rest_check_ticks`), de graine (`seed_salt`) ni de seuil de raison d'attaque (`opening_reason_threshold`) en dur ; la raison d'une attaque de l'IA est une énumération (`DuelDecision.AttackReason`), plus un texte comparé avec `begins_with`.
- **Typage** : `UnitVisual._unit` est un `Unit` (plus de `_read` ni de `_info_get` sur des dictionnaires, plus d'énumérations recopiées). Les tests utilisent `FakeUnit extends Unit` et `FakeHitInfo extends HitInfo` : le faux a le même contrat que le vrai, et le compilateur le vérifie. Code mort retiré : `DuelPerception.is_held_windup`, `HumanoidHitZones.flush` et `zone_table`, `UnitVisual.current_clip`, `get_animation_lod`, `_on_floor`, `UnitAudio.connect_optional_signals`.
- **`DuelHud`** ne lit plus rien à chaque image : il suit les signaux de l'unité (santé, endurance, état de combat, intention de l'IA).
- **Couleur des armées** : voir « Couleur des armées » dans §5.2.
- **Deuxième passe (relecture allégée)** : `new_game()` incrémente aussi `CombatResolver.game_epoch` : une unité qui a déjà tické dans la partie précédente compte de nouveau comme « pas encore tickée » (son `seen()` ne rend plus l'instantané périmé de l'ancienne partie, sans appel à `respawn`). `Unit` accepte **l'absence de nœud `Visual`** (serveur sans rendu) : `_ready`, chaque tick et `respawn` sont gardés, la caméra aussi ; une telle unité n'a ni zone de dégâts ni arme tracée, donc ne frappe ni n'est frappée par une lame (les coups reçus par `receive_hit` et la mort fonctionnent), et `validate_setup` le signale. `UnitCommand.from_array` borne les flottants pris pour des entiers à 2^53. Le rayon contre le décor s'arrête 5 cm avant le point d'impact (`scenery_ray_margin`).
- **Tests** : `test_phase2_endfixes.gd` (les 10 mutations survivantes de la relecture sont toutes tuées, aller-retour des commandes, `friendly`, `new_game`, caméra sans effet sur la simulation, arme perdue, décor, gardes de 1re personne) et `test_phase2_army_colors.gd`.
- **Règle à garder** : le passage 1re/3e personne ne change pas la simulation. Aujourd'hui c'est vrai parce que le bras de l'épée revient à l'animation en `blend_out_seconds` (0,06 s, soit 3,6 ticks) avant la fin de la plus courte préparation d'un coup (10 ticks) ; deux tests le gardent (`test_switching_the_camera_never_changes_the_simulation` bascule la vue toutes les 5 et 7 ticks pendant des coups, `test_the_first_person_arm_leaves_a_swing_before_the_swing_can_matter` garde la donnée).

### 5.2 Présentation : `UnitVisual` (phase 2)

`game/units/visual/unit_visual.tscn` : le mannequin provisoire (Quaternius, CC0), son `AnimationTree`, ses points d'attache, ses zones de dégâts et son ragdoll. Il **lit** l'unité (propriétés et signaux du §5.1) et n'écrit jamais dedans. C'est le visuel **par défaut** de `unit.tscn` depuis l'intégration. `GreyboxVisual` (capsule, boîtes) reste dans `game/units/unit_greybox.tscn` (`UnitSpawner.GREYBOX_SCENE`) pour les tests et les benchs qui ne mesurent que la simulation. **Cette scène est volontairement muette** : elle n'a pas de nœud `Audio` (`UnitAudio`), donc aucun son de combat ; on ne s'en sert jamais pour une démo qu'on écoute. Le visuel se teste sur des `Unit` réels (`tests/unit/test_phase2_integration.gd`) et avec `tests/visual/fake_unit.gd`, qui imite le §5.1 (`simulate_tick()` finit par `advance_pose()`, comme `Unit`).

**Ce que `Unit` appelle** (par `has_method`, un nom faux échoue en silence : ils sont tous couverts par `test_phase2_visual.gd`) :

| Appel | Quand | Effet |
|---|---|---|
| `bind_unit(unit)` | `Unit._ready`, avant `hitboxes.collect()` | connecte les signaux, lit `unit.stats` (vitesses des anneaux de marche), `unit.equipment.weapon` (longueur de lame) et `unit.equipment.shield` (largeur et hauteur), **crée les zones de dégâts** (nœuds `Hitbox`) avant de retourner |
| `advance_pose()` | fin de `Unit.simulate_tick()`, à chaque tick | évalue l'état, avance l'`AnimationTree` et le squelette, place les sockets, les points de trace et les zones |
| `get_socket(nom)` | caméras, armes | `weapon_r`, `shield_l`, `head` (le point des yeux, voir plus bas), `weapon_guard`, `weapon_tip` |
| `weapon_blade_samples(n)` | trace d'arme, pendant `ACTIVE` | `n` lames intermédiaires, en positions du monde (voir plus bas) |
| `weapon_trace_points()` | traces d'arme | `[garde, pointe]`, à jour dès que `advance_pose()` a rendu la main |
| `set_first_person(bool)` | caméra | cache la tête seule (voir plus bas) |
| `reset_visual()` | `Unit.respawn()`, après `hitboxes.set_enabled(true)` | arrête le ragdoll, remet la pose, l'état et les zones, **remet l'épée dans la main et libère les objets tombés** |
| `start_ragdoll(impulsion)` | optionnel | la mort le fait elle-même sur `died` |

Autres : `hitbox_bones()` (os → `Unit.Zone` en entier : `HEAD`=0, `TORSO`=1, `ARMS`=2, `LEGS`=3), `unbind()`, `set_animation_lod(0, 1 ou 2)`, `current_state()`, `freeze_ragdoll()`. `UnitVisual` ne nomme jamais la classe `Unit` (elle n'existe pas dans la branche de présentation) : les zones sont des `Hitbox` de la simulation (`StandaloneHitbox` a été supprimé à l'intégration).

**Conventions alignées sur la simulation** :
- `Vector2` des directions (`dodge_direction`) : (droite, avant), **avant = +y**. Pas de direction = esquive en arrière.
- Le modèle regarde vers +Z dans le glTF ; le nœud `Model` est tourné de 180° pour regarder vers -Z. **C'est `Unit` qui s'oriente** (`rotation.y = look_yaw`) : le visuel ne recalcule pas le cap.
- `state_progress` est lu tel quel (1,0 au dernier tick). Le blocage, l'impact, l'esquive et l'étourdissement ne suivent donc **jamais** un chronomètre du visuel, seulement les durées de la simulation (`ShieldData.raise_ticks`/`impact_ticks`, `dodge_ticks`, durée d'étourdissement).
- Attaque lourde : commence comme une attaque légère (`attack_started(LIGHT, n)`, préparation tenue), puis `attack_upgraded(HEAVY)` à T+18 ; `state_progress` repart de 1/24, le maintien dure jusqu'à T+101. Le clip lourd part de la pose haute du premier coup léger : pas de fouet. Si la simulation réémet plutôt un second `attack_started`, le visuel lit `attack_kind` et se comporte de la même façon.
- Mort : `health_changed(0)`, `combat_state_changed(DEAD)`, `blocked` (si paré), `hit_received(info)`, `died(info)`. **Le ragdoll part sur `died`**, jamais sur `DEAD` seul ; `hit_received` et `died` mettent à jour la poussée tant que le ragdoll n'est pas parti (la direction du coup fatal n'est plus perdue). `died(null)` (`kill()`) : pas de poussée, le corps s'effondre.
- `HitInfo.direction` est le sens de déplacement de la lame. La poussée du ragdoll garde au moins `ragdoll_min_horizontal` de composante horizontale (un coup vertical pousserait le corps dans le sol) ; presque vertical, on pousse à l'opposé de l'attaquant.
- `hit_received` arrive aussi pour les coups parés (`info.blocked`) : pas de tressaillement, c'est `BLOCK_IMPACT` qui joue. Un second coup pendant une réaction relance le clip.

**Géométrie de l'arme** : `WeaponData` fait foi. Le socket `weapon_r` a son origine au pommeau ; la garde est à `grip_length`, la pointe à `grip_length + blade_length` (1,10 m pour l'épée d'armes : 0,2 + 0,9), lus au `bind_unit`. La scène `greybox_sword.tscn` est modélisée pour cette arme et redimensionnée par les transformations des nœuds (les maillages sont partagés).

**Coups au corps à corps : ce que le visuel garantit.** La simulation trace au début du tick, tant que l'état est `ACTIVE`, un balayage dense : `trace_substeps` (4) lames entre la pose du tick précédent et celle de ce tick, `trace_points_per_blade` (5) points par lame, un rayon par point et par sous-pas (sa trajectoire) et un rayon le long de chaque lame ; le premier croisement dans le temps gagne la zone (`DamageRules`). Un coup n'est mis en file que si **aucun décor** ne se trouve entre les épaules de l'attaquant et le point d'impact (un rayon de `scenery_ray_height` = 1,3 m au-dessus de ses pieds, contre les couches `world` et `vegetation`, `scenery_mask` = 3) : une lame ne traverse pas un mur de 20 cm, un tronc ni un talus ; la cible reste touchable pour le reste du coup si la lame trouve un autre chemin. Le rayon s'arrête `scenery_ray_margin` (5 cm) **avant** le point : un sol qui monte jusqu'aux jambes de la cible, ou le mur contre lequel elle est adossée, ne compte pas comme un obstacle. Les pièces d'équipement tombées (`DroppedGear`, couche `gear`) ne sont pas dans le masque et ne bloquent jamais un coup. **Limites acceptées** : la hauteur du départ (1,3 m) ne suit pas l'accroupi (un accroupi tient son rayon trop haut : un muret de 1,2 m peut ne pas arrêter un coup qui part d'un accroupi) ; un poteau plus fin que l'écart entre le rayon et la lame peut être contourné par le rayon alors que la lame le traverse (un tronc ou un mur, eux, arrêtent le coup). Les poses sont celles de la fin du tick précédent. Le visuel est réglé pour que ces traces touchent un mannequin immobile à 1,0-1,5 m pour les quatre attaques (`test_every_attack_hits_a_mannequin_...` rejoue l'algorithme de la simulation) :
- chaque clip d'attaque a deux marqueurs, `windup_end` et `active_end` (dans la bibliothèque, posés par `tools/build_animation_library.gd`) ; `WINDUP` joue de 0 à `windup_end`, `ACTIVE` de `windup_end` à `active_end`, `RECOVERY` du reste à la fin, au rythme de `state_progress` (lu en `ticks`, pas en secondes) ;
- **les arcs des coups sont dessinés**, pas repris de la capture de mouvement (dont les coups 2 et 3 visaient les jambes et jamais la tête). `tools/build_animation_library.gd` (clips de genre `designed`) donne la position de la main (le pommeau) dans le repère de l'unité, à quelques clés, et résout le bras (deux os, avec une part de la clavicule : `ArmReach` fait la même chose à l'exécution) : coup 1 de la droite vers la gauche au niveau du torse ; coup 2 de la gauche vers la droite à hauteur de poitrine ; coup 3 et coup lourd en descendant d'au-dessus vers la tête et l'épaule. La grille de touches (`tools/measure_hit_grid.gd`, distances 0,8 à 2,0 m, décalage latéral ±0,3 m) donne avant la refonte : coup 2 et 3 sur les jambes, tête jamais touchée ; après : plus aucun coup aux jambes, coup 3 et lourd sur la tête quand l'adversaire est en face, coups 1 et 2 sur les bras et le torse. Zones acceptées par coup (test `test_every_blow_of_the_mannequin_lands_where_a_sword_would`) : coups 1 et 2 → torse ou bras, coup 3 et lourd → tête, torse ou bras, jamais les jambes ;
- **`weapon_blade_samples(count) -> PackedVector3Array`** donne `count` lames intermédiaires [garde, pointe] en **positions du monde**, de la plus ancienne à la plus récente, entre la pose du tick précédent et celle de ce tick (hors lame finale = `weapon_trace_points()`), pendant `ACTIVE` et au niveau de détail 0. Le visuel rejoue le clip entre les deux instants **et** interpole le transform de l'unité elle-même (une fente déplace le corps entier). Vide si le visuel ne sait pas (`GreyboxVisual`) : la simulation interpole alors elle-même. Mesuré sur la grille 1,0-1,5 m : 12 touches sur 12 avec échantillons, au moins 10 sur 12 sans (le test imprime `blade hits 1.0-1.5 m`) ;
- au niveau de détail 1, la lame avance d'un tick sur 4 (décalé par `unit_id`) et n'a pas d'échantillons ; au niveau 2 elle ne bouge pas. **Règle pour la phase 3** : une unité dont l'arme est active ou qui est à portée d'une arme doit être au niveau 0 (à décider côté résolution des bots) ; une cible au niveau 2 reste touchable, car ses zones se réveillent près d'une arme qui se prépare.

**Zones de dégâts** (`humanoid_hit_zones.gd`, nœuds `Hitbox`, couche 4) : 7 formes sur les os (tête, thorax, bassin, bras hauts, cuisses ; `hit_zones` dans `unit_visual_tuning.tres`), des enfants du squelette. Elles ne sont **actives que près d'une arme qui se prépare** : le registre `UnitThreats` (`game/units/unit_threats.gd`) liste les unités en `WINDUP` ou `ACTIVE`, **quel que soit leur visuel** (c'est `Unit` qui les inscrit, pas un `UnitVisual`). Tant qu'un attaquant est plus proche que **la portée de son arme plus une marge** (`grip_length + blade_length + hit_zone_arm_reach`, plus `hit_zone_alert_margin`, ou `hit_zone_default_reach` sans arme), la zone est sur la couche 4 et suit son os à chaque tick, puis `hit_zone_hold_ticks` (20) après. Sinon elle est sur aucune couche. Une cible au niveau de détail 2 réveille ses zones de la même façon. Une unité morte n'a plus de zones. Il n'y a **pas de `force_update_transform()`** : le serveur physique ne voit la pose du tick qu'en fin d'image, comme pour toutes les unités, sinon l'ordre des unités déciderait de qui touche qui. **À ne pas supposer côté simulation** : « les zones sont sur la couche 4 au repos » ; `Hitboxes.set_enabled(true)` au respawn est accepté (`reset_visual()` les remet sous ce régime juste après). Une flèche ou un autre projectile devra réveiller les zones de la même façon (phase 3).

**Le socket `head` est le point des yeux** : il garde la hauteur et le cap du cou, mais ne s'éloigne jamais de plus de `eye_max_offset` (0,30 m) de l'axe de la capsule, horizontalement, quoi que fasse l'animation (fente, esquive, chute) : la caméra ne traverse pas un mur contre lequel la capsule est appuyée. L'os `Head` et la zone de la tête restent libres. Les sockets sont placés à la fin de `bind_unit` et de `reset_visual` : le premier tick les trouve déjà sur leurs os.

**Squelette** : profil humanoïde de Godot (`GeneralSkeleton`). Les doigts ne sont pas animés : la prise de l'épée et du bouclier est posée une fois (clip `hands_grip`). Les clips n'ont ni piste d'échelle ni piste de doigts (23 à 35 pistes au lieu de 105 à 141).

**`AnimationTree`** : mode **manuel**, avancé par `advance_pose()` (le squelette aussi) : la lame est où le dernier tick l'a laissée, **sans latence** (la pose de la fin du tick N est lue par la trace du début du tick N+1 ; l'ancienne version, en mode physique, avait un tick de retard et non trois). Sans `advance_pose()` appelé de l'extérieur, le visuel se fait avancer lui-même à chaque `_physics_process` (vitrine, outils). Les sockets sont placés à la main à chaque tick : `BoneAttachment3D` suit une frame trop tard.

Une machine à **11 états** (`unit_animation_tree.gd`, graphe construit une fois par jeu de vitesses et partagé) : `Locomotion`, `Crouch`, `Sprint`, `Block`, `Air`, `Attack`, `Dodge`, `Hit`, `Stunned`, `Death`, `ShieldBash`. `Air`, `Attack`, `Dodge` et `Hit` choisissent leur clip par un `AnimationNodeTransition` (`Pick`) ; les noms d'états de la liste V1 (`Attack2`, `HitLeft`, `DodgeRight`...) restent les noms logiques de `current_state()` (table `LOGICAL`). Un graphe à 24 états et 552 transitions coûtait la moitié du tick : la machine parcourt toutes ses transitions à chaque tick.
- `Locomotion` : blend space 2D (repos relâché, 8 directions en marche et en course, position = vitesse locale droite/avant en m/s). **Les anneaux viennent de `UnitStats`** (marche, course, accroupi) lus au `bind_unit` ; ils valent ceux du `.tres` sans stats. Le repos est le clip `idle` (relâché), pas la garde : les yeux restent à 1,60 m quand on s'arrête (la garde les baissait de 20 cm).
- `Block` : la locomotion plus un mélange du haut du corps vers la garde au bouclier (`Raise/blend_amount` = `state_progress` pendant la montée de 6 ticks, puis 1). Les jambes continuent leur cycle. À l'impact (`BLOCK_IMPACT`) le bouclier recule et s'incline, le corps recule un peu (`block_shake_*`).
- `Dodge` : une esquive de 20 ticks est un **pas**, pas une roulade : le clip suit `state_progress`, le bassin se tourne vers le côté (`dodge_twist_degrees`) et le corps penche (`dodge_lean_degrees`).
- `Stunned` : clip positionné par `state_progress`.
- Marche en 8 directions avec une seule marche avant : le clip avant sert aux directions avant et latérales, joué à l'envers à l'arrière ; `StrafeTwistModifier` tourne le bassin vers la direction du déplacement. Vitesses de référence des clips (`*_clip_speed`), **mesurées sur les pieds posés** (`tools/measure_clip_speeds.gd`) : marche 1,05 ; course 5,2 ; sprint 8,0 ; accroupi 0,55 m/s (les pieds ne glissent plus).

**1re personne** : `set_first_person(true)` réduit l'os `Head` à `first_person_head_scale` (le maillage entier du mannequin ne se coupe pas par surface). Les bras ne sont plus ceux de l'animation tant que l'unité n'attaque pas ni n'esquive : le bouclier et l'épée sont placés **devant la caméra** d'après `FirstPersonView` (`game/data/visual/first_person_view.tres`, repère de la vue : x droite, y haut, -z devant). Le bouclier est bas à gauche au repos, monte au centre à la parade (`parry_raise_seconds`, `parry_lower_seconds`) ; l'épée et sa main restent bas à droite. Les deux bras sont résolus par `ArmReach` (deux os et clavicule, coude vers `elbow_hint`) et mélangés à l'animation par un poids qui monte et descend (`blend_in_seconds`, `blend_out_seconds`) ; pendant un coup, le bras de l'épée est celui de l'animation (le coup garde son arc dessiné). **La taille du bouclier vient de `ShieldData`** (`width`, `height` : le modèle est un disque de 1 m mis à l'échelle) : un grand bouclier cache plus d'écran. Le champ de vue est `first_person_fov` de `unit_camera.tres` (85° vertical). `tools/measure_shield_screen.gd` projette la face de chaque bouclier à travers la vraie caméra (16:9) et donne la part de l'écran couverte au repos et à la parade ; `tests/unit/test_phase2_integration.gd` garde les fourchettes. Le socket `head` est accroché à l'os `Neck` pour ne pas suivre la tête réduite.

**Couleur des armées** (`ArmyPalette`, `game/data/visual/army_palette.tres`, `ArmyTint`, `UnitVisual.apply_army_colors`). `unit_visual.gd` ne lisait pas `army_id` (le greybox, lui, peignait sa capsule) : deux armées de mannequins étaient identiques, ambre partout. `bind_unit` peint maintenant le **corps** (matériau `M_Main`) et la **face du bouclier** de la couleur de l'armée ; les articulations (`M_Joints`, violettes) gardent la leur, d'où une palette sans violet : bleu, rouge, vert, jaune, ivoire (5 armées, la sixième reprend la première). La palette, la part de couleur prise par le corps, les articulations et le bouclier sont dans le `.tres`. Mécanisme : une copie du matériau avec la couleur mélangée, posée en surcharge de surface et **partagée par toutes les unités de l'armée** (les appels de dessin restent regroupés ; le matériau du mesh et celui de la scène du bouclier ne sont jamais modifiés). Le fondu de proximité part de cette copie (il garde les surcharges de surface), la 1re personne et les LOD d'animation n'y touchent pas ; repeindre (`apply_army_colors`) repart du matériau d'origine, sans cumul. Le greybox lit la même palette. Tests : `test_phase2_army_colors.gd`.

**Deux gardes en 1re personne** (`first_person_view.tres` et `first_person_view_edge.tres`, **les 16 champs écrits dans les deux** : un `.tres` ne stocke que ce qui diffère du défaut du script, donc changer un défaut déplaçait la vue sans bruit ; un test relit les fichiers). La garde **par défaut** lève le bouclier devant le visage : la face couvre 43,0 % de l'écran à la parade (15,4 % au repos), son bord haut monte à 0,84 de la hauteur d'écran. La garde **« bord sous les yeux »** abaisse et recule le bouclier (`shield_parry_position` (−0,12 ; −0,37 ; −0,45) au lieu de (−0,10 ; −0,03 ; −0,37)) : 16,8 % de l'écran, le bord haut juste sous la ligne des yeux (y = −0,09), la tête, les épaules et l'arme de l'adversaire sont visibles par-dessus. Le reste (repos, épée, temps de levée) est identique. En `duel_greybox`, **F10** bascule entre les deux (aide à l'écran) ; la garde par défaut reste la courante, le développeur tranche. Mesure : `tools/measure_shield_screen.gd [-- --view res://game/data/visual/first_person_view_edge.tres]`.

**Bouclier dessiné par-dessus le monde en 1re personne** (`own_shield_overdraw`, `own_shield_render_priority` de `unit_visual_tuning.tres`). Au corps à corps, la tête, l'épaule ou la lame de l'adversaire arrivent au plan du bouclier levé (0,37 m des yeux) : ils le traversaient et se voyaient à travers sa face. Le bouclier du joueur local est maintenant dessiné **sans test de profondeur, tard dans l'ordre de rendu** (comme l'arme d'un jeu de tir à la première personne) : rien de l'adversaire n'apparaît devant ou à travers lui. Chaque surface reçoit un matériau à elle (les matériaux partagés restent testés en profondeur pour tous les autres) ; repasser en 3e personne remet les matériaux partagés. Le fondu de proximité reste actif sur cette copie. Les copies sont faites une fois par unité (un dictionnaire `[matériau affiché, rang]`), pas à chaque bascule de caméra ni à chaque changement d'armée. **L'épée est dessinée de la même façon, après le bouclier** (rang au-dessus de celui du rim) : le bouclier ne cache plus la lame en fin de coup. **La face vue du joueur est sans éclairage** (`own_shield_unshaded`, `own_shield_brightness` de `unit_visual_tuning.tres`) : le joueur voit le dos du bouclier, que le soleil éclairait ou laissait dans l'ombre de son propre corps selon la direction du regard, d'où un disque qui passait du brun au presque noir d'une seconde à l'autre ; sans éclairage sa teinte ne dépend plus de l'angle. Limite acceptée : la **main** qui tient l'épée (les os du mannequin) reste testée en profondeur et peut passer derrière le bouclier ; le bouclier a perdu son relief (un aplat). Pur visuel : la simulation et les zones de dégâts ne changent pas.

**Ragdoll** (`unit_ragdoll.gd`, profil `ragdoll_humanoid.tres`) : `PhysicalBoneSimulator3D` avec 14 corps, joints 6DOF à limites angulaires (genoux et coudes : charnières). Couche 5 `ragdoll`, masque 1 `world`. 20 ragdolls actifs au plus (`max_active_ragdolls`) ; **au-delà, la mort joue le clip de sa variante jusqu'au bout** (il se termine couché) puis le corps n'est plus évalué (il ne reste plus debout figé). Un ragdoll immobile depuis `ragdoll_freeze_after` (6 s) ou vieux de `ragdoll_max_time` (14 s) est figé : la pose couchée est écrite dans le squelette et le simulateur est libéré. Le compte à rebours de la mort tourne même au niveau de détail 2. `reset_visual()` défait tout. **Le visuel gère seul son ragdoll après la mort** : l'unité cesse de s'exécuter une fois couchée (`corpse_settle_ticks`), mais le visuel a alors son propre `_physics_process` (il se saute lui-même si l'unité l'a déjà avancé dans l'image) et va au bout du clip, du ragdoll et du gel. **Pendant qu'un ragdoll simule, `Skeleton3D.get_bone_global_pose()` rend la pose du clip, pas celle des corps** : la vraie pose d'un os est `PhysicalBone3D.global_transform × body_offset⁻¹`. `freeze_ragdoll()` écrit donc la pose lue sur les corps physiques, et les sockets (bouclier, tête, épée) suivent les corps à chaque pas.

**Morts selon le coup mortel** (purement visuel ; `death_profile.tres`, classes `DeathProfile`, `DeathVariant`, `DeathRule`, `DeathFacts` dans `game/data/visual/`). Au `died(info)`, `UnitVisual` rassemble les **faits** (`DeathFacts`) : d'où vient le coup vu par la victime (secteur), la zone, la force, et si la victime courait. Le **secteur** se lit sur la direction de **poussée** = `away_weight` × (de l'attaquant vers la victime) + `blade_weight` × (sens de la lame, aplati ; ignoré si le coup est presque vertical), comparée à l'orientation `look_yaw` de la victime : avant ±55°, arrière ±55° (à 180°), le reste est gauche ou droite. Le **fort** = attaque lourde, ou dégâts ≥ `heavy_damage` (60). **En mouvement** = vitesse horizontale ≥ `run_speed` (3 m/s) ; un coup en cours ne compte pas (mesuré : la simulation ne déplace pas le corps pendant un coup, 0 m/s). La **table de règles** (`rules`, la première qui convient gagne) choisit une des 15 variantes ; quand une règle en liste plusieurs, `seed_value % n` tranche, avec `seed_value = hash([unit_id, tick du coup])` : **aucun aléa non semé**, le même coup sur la même unité donne toujours la même mort. Un petit écart de poussée (±12°, ±15 %) est tiré de la même graine pour que deux corps tués pareil ne tombent pas pareil.

| Règle (dans l'ordre) | Variante(s) | Clip |
|---|---|---|
| pas de coup (`kill()`) | `collapse` | `death_collapse` |
| zone jambes | `legs_left` / `legs_right` (côté du coup, sinon graine) | `death_legs`, `death_legs_m` (genou au sol puis chute sur le côté) |
| zone tête | `head_left` / `head_right` | `death_head`, `death_head_m` (s'effondre sur place, tout de suite) |
| en mouvement | `run_left` / `run_right` (graine) | `death_run`, `death_run_m` (la quantité de mouvement continue) |
| fort, de face / de dos | `heavy_front` / `heavy_back` | `death_heavy_front` (recul, deux pas, chute sur le dos), `death_heavy_back` (trébuche vers l'avant) |
| fort, de côté | `heavy_left` / `heavy_right` | clip du côté, mais poussée ×1,6 et ragdoll plus tôt |
| de face / de dos | `from_front` / `from_back` | `death_front` (recul, chute sur le dos), `death_back` (chute en avant) |
| de côté | `from_left` / `from_right` | `death_from_left`, `death_from_right` (rotation puis chute sur le côté) |

Les clips ne viennent pas d'une bibliothèque (UAL ne contient qu'une mort) : `tools/build_animation_library.gd` les **compose** à partir de poses clés décrites dans `tools/death_clips.gd` (rotations FK du tronc et de la tête, jambes et bras par IK à deux os, bassin posé au sol par un calage qui descend le squelette jusqu'à ce que l'os le plus bas touche), les variantes « miroir » échangent gauche et droite. **Passage au ragdoll** : à `ragdoll_at` secondes du clip (propre à chaque variante, dans le .tres) ; les corps **gardent la vitesse que le clip leur donnait** (différences finies des 14 os entre les deux derniers pas du clip, plafonnées par `death_inherit_max_speed` et `death_inherit_max_spin`, mises à l'échelle par `inherit_share`), et la poussée du coup est donnée pour sa part `impact_share` **à l'os touché, au point d'impact** (le corps pivote autour du coup), le reste est réparti sur tout le corps. L'os touché est celui dont le segment est le plus proche de `HitInfo.point` (`impact_bone()`) ; le point d'application est ramené **sur la surface de la capsule** de cet os (un point d'impact loin de l'os donnerait un bras de levier démesuré). **Plafond sur l'os touché** : la variation de vitesse que reçoit cet os est plafonnée à `death_impact_max_speed` (6 m/s, 20 rad/s de rotation : `death_impact_max_spin`), calculée à la main (Jolt n'applique `body_apply_impulse` qu'au pas suivant, on ne peut donc pas lire la vitesse après coup) ; la quantité de mouvement retenue est redonnée à **tous** les corps (÷ masse totale), si bien que le coup pousse toujours autant le corps mais n'envoie plus un avant-bras à 24 m/s (mesuré avant plafond : avant-bras 24 m/s, pied 13 m/s sur un coup lourd de côté). `impact_speed()` donne la vitesse réellement ajoutée (testée sur les 14 os). Un second coup reçu après `died` ne change pas la poussée choisie (`_on_hit_received`). **Profil mal rempli** : si `fallback` ne désigne aucune variante, `DeathProfile.fallback_variant()` fabrique une variante de secours (`emergency_collapse`, clip `death_collapse`) et `UnitVisual._ready` l'annonce (`assert` + `push_error`, ainsi que tout clip de mort absent de la bibliothèque) ; la première mort ne plante plus. Le sens de chute est testé : au moins 80 % des corps finissent à plus de 0,1 m plus loin de l'attaquant, pour dix cas (têtes, jambes, côtés). Un état de victime « en parade » ne change pas la variante : le bouclier reste au bras et le corps tombe selon le coup, comme les autres. L'orientation finale est testée sur des lots (`tests/unit/test_phase2_deaths.gd`) : un coup de face couche au moins 70 % des corps sur le dos, un coup de dos sur le ventre.

**Caméra à l'intérieur d'un corps** (`ProximityFade`, `game/units/visual/proximity_fade.gd`, réglages « Proximity fade » de `unit_visual_tuning.tres`). Au corps à corps (~1 m entre les capsules), un bras ou un torse de l'adversaire (et l'épaule du joueur pendant son propre coup) passait devant l'objectif : jusqu'à **23 % de l'écran** couvert par un adversaire à moins de 0,2 m, et **91 %** par le propre corps du joueur pendant un coup. Solution retenue : **chaque matériau d'une unité** (corps, épée, bouclier) est dupliqué une fois avec `distance_fade_mode = PIXEL_DITHER` (`distance_fade_min_distance`, `distance_fade_max_distance`) ; le moteur supprime les pixels plus proches que `min` de la caméra (distance au pixel, pas à l'objet), les tramé jusqu'à `max`, les laisse opaques au-delà. Seuls les `BaseMaterial3D` (`StandardMaterial3D`, `ORMMaterial3D`) peuvent s'estomper ; un `ShaderMaterial` reste tel quel avec un `push_warning` (une fois par matériau) : son shader devra faire le fondu lui-même. Le matériau de départ est celui que la surface **montre** (`get_active_material`), donc une surcharge de surface (couleur d'armée, plus tard) est conservée ; ré-appliquer d'autres distances repart de la source, jamais d'une variante. Les variantes sont partagées par toutes les unités (les appels de dessin restent regroupés) et la surface du mesh n'est jamais modifiée (on pose un `surface_override_material`). Distances : les autres corps `0,25 → 0,6 m` ; le propre corps du joueur en 1re personne `0,32 → 0,5 m` (épaules et bras hauts de l'animation de coup, derrière l'objectif ; les bras que la vue tient, à plus de 0,5 m, restent opaques) ; son épée et son bouclier `0,12 → 0,25 m`. `set_first_person()` change de jeu de distances. **Pourquoi pas autre chose** : relever le plan proche (`near`) ne résout pas le problème (il découpe le corps au lieu de le dissoudre, et le bouclier ou le bras proche resterait énorme) ; une distance minimale côté simulation changerait la jouabilité et le multijoueur pour un défaut purement visuel (et la lame du coup doit rester celle de l'animation quel que soit le mode de caméra) ; un chemin de lame propre à la 1re personne ferait voir un coup différent de celui qui touche. Le fondu agit pour n'importe quelle caméra (3e personne, spectateur, rediffusion) sans code par image. **Coût** : un test de bruit par pixel proche ; une seule variante de matériau par matériau d'origine. **Mesuré** (`tests/bench/fade_bench.tscn`, 150 mannequins, 1920×1080, RTX 2050, 14 tours alternant fondu actif et inactif, médiane du temps GPU) : vue large 7,09 ms avec fondu contre 7,47 sans, vue moyenne 7,14 contre 7,41, vue de près (corps plein écran) 6,92 contre 6,85 (+0,07 ms, +1 %). Le bruit de l'horloge GPU (± 1 ms d'une série à l'autre) est plus grand que l'écart : le fondu ne coûte pas de façon mesurable, il n'est donc pas limité aux unités proches de la caméra locale. Les « 14 objets ObjectDB et 2 ressources » signalés à la sortie des tests sont les mêmes sur `b9b434a` : ils ne viennent pas du fondu.

**Mesure** (`tests/duel/first_person_contact.tscn` + `tools/measure_cover.py`, sur images réelles rendues hors écran) : le joueur entre au contact de l'adversaire (1 m), donne trois coups légers et un lourd, lève le bouclier, pendant que l'adversaire frappe (230 images). La scène est rendue quatre fois (`FP_MEASURE=before_distance|after_distance|before_colors|after_colors`) : en « distance » chaque pixel porte sa distance à la caméra (adversaire en bleu, corps du joueur en vert, épée et bouclier en vert-bleu) avec ou sans le fondu, en « colors » les vrais matériaux de production (fondu compris) sont repeints à plat. Résultat :

| part de l'écran, % (max / moyenne) | sans le fondu | avec le fondu |
|---|---|---|
| adversaire à moins de 0,20 m | 23,46 / 1,12 | **0,00 / 0,00** |
| adversaire, tout | 71,4 / 14,4 | 25,7 / 10,8 |
| propre corps, pendant les coups (121 images) | 90,7 / 5,82 | **2,12 / 0,25** |
| propre épée + bouclier, pendant les coups | 17,5 / 11,5 | 17,9 / 12,1 |

Le pixel d'adversaire le plus proche passe de 0,048 m à 0,234 m. Le bouclier au repos (≈ 12 % de l'écran) est voulu et ne change pas. `tests/unit/test_phase2_proximity.gd` vérifie que chaque surface d'une unité porte le fondu avec les distances du réglage, que les variantes sont partagées, et que la 1re personne change de jeu de distances. **Réserve** : la mesure « distance » rejoue le fondu dans un shader (rejet sous `min`), car on ne peut pas lire la profondeur d'un matériau standard ; la mesure « colors » utilise les matériaux de production eux-mêmes.

**Équipement qui tombe à la mort** (`dropped_gear.gd`, profil `game/data/visual/dropped_gear.tres`, purement visuel, sur `died`) : l'épée quitte la main et devient un `RigidBody3D` lancé à la vitesse de la lame, de l'unité et d'une part de la poussée de la mort, avec une vrille tirée de `unit_id` ; elle est sur la couche 6 `gear` (masque `world`), s'endort puis se fige (`settle_seconds`, au plus `max_seconds`), et n'est sur aucune couche de coup. Le bouclier reste sangle à l'avant-bras et suit le ragdoll ; le `GreyboxVisual`, sans bras, laisse tomber les deux. Sur la carte, la collision de Terrain3D est `FULL_GAME` (`maps/battle_01/battle_01.tscn`, `tools/build_map.gd`, testé dans `tests/unit/test_battle_01.gd`) : elle couvre tout le terrain, pas seulement les environs de la caméra, donc une épée qui tombe loin du joueur ne traverse pas le sol. Au plus `max_pieces` objets par terre (le plus ancien est retiré) ; `reset_visual()` les libère et remet l'épée dans la main. **Pose et mains** : au `bind_unit` et au `reset_visual`, le squelette est posé une fois depuis l'arbre (temps zéro, `_prime_pose`), pour ne jamais dessiner la pose de liaison (un T) avant le premier tick ; l'arbre ne bouge pas, le premier tick le retrouve où il était. Les doigts n'ont aucune piste d'animation : le mixeur les remettait au repos à chaque `advance`, les mains restaient donc ouvertes. `_apply_grip()` (poings sur la poignée de l'épée et du bouclier, clip `hands_grip`) est maintenant rejoué à chaque évaluation. En 1re personne, la main du bouclier est placée derrière la face, au bord bas (`shield_hand_offset`), pour que le bouclier la cache et que seul l'avant-bras entre par le bas de l'écran.

**Son au sol** : une pièce qui touche le sol (`body_entered`, vitesse de l'image précédente) demande à `CombatAudio` le rôle `block_metal` (épée) ou `block_wood` (bouclier) de `infantry_sounds.tres`, très atténué (`sword_sound_db` −15 dB, `shield_sound_db` −13 dB, plus faible si l'impact est lent, rien sous `sound_min_speed`), au plus `sound_max_per_piece` fois par pièce. Aucun nouvel asset ; les réglages sont dans le profil. Avant la correction, l'épée et le bouclier restaient flottants en l'air (les sockets posés à la main ne suivaient pas le ragdoll).

**Mesure du visuel seul** (150 `UnitVisual` sur des `FakeUnit`, headless, `--fixed-fps 60`, ms par tick réel, meilleur de 3 passes, machine chargée par un autre rendu ; `tests/bench/unit_visual_bench.gd`) :

| Configuration | Avant l'intégration | Après | Cible |
|---|---|---|---|
| 150 au repos, niveau 0 | 7,0 | 7,6 | |
| 150 en course, niveau 0 | 8,3 | 8,3 | 5 |
| 150 en course, niveau 0, **toutes** les zones suivies | 9,5 | 9,5 | |
| mélange 30 niveau 0 + 70 niveau 1 + 50 niveau 2, avec zones | 3,7 | 3,0 | 4 |
| même mélange, avec 30 unités du niveau 0 en plein coup (zones autour) | | 5,6 | |

La première personne, le ragdoll et l'équipement qui tombe ne coûtent rien aux 150 du bench (ils ne tournent que pour le joueur, ou à la mort). Le coût d'un tick se partage entre l'`AnimationTree` (environ 19 µs par unité), la logique d'état en GDScript (environ 15 µs), les sockets et les zones. La cible niveau 0 à 5 ms n'est pas atteinte (8,3 ms) ; elle n'a de sens que pour une foule entière au niveau 0, ce qui n'arrivera pas.

**Mesure « 150 soldats » avec le mannequin** (corrigée à la fin de la phase 2). Les trois micro-benchs d'unités (`units_bench.gd`, `duel_ai_bench.gd`, `audio_bench.gd`) demandent désormais le type d'unité **en argument** (`-- greybox` ou `-- mannequin`, `BenchUnitKind`), qu'ils écrivent dans leur première ligne : sans cela, `unit.tscn` étant devenue le mannequin, des chiffres « greybox » étaient en fait ceux du mannequin (ou l'inverse). `audio_bench` n'accepte que `mannequin` : l'unité greybox n'a pas de nœud `UnitAudio`. Commandes : `godot --headless --path . --script res://tests/bench/units_bench.gd -- mannequin [scénario ...]`, `... duel_ai_bench.gd -- mannequin [lods]`. Conditions : temps CPU de `Unit.simulate_tick` pour les 150 unités par tick (budget 16,7 ms), headless, 60 ticks d'échauffement puis 300 ticks mesurés (600 pour l'IA), sous `flock /tmp/wargame-gpu.lock`, **3 passes alternant le commit de référence `3712bba` et la branche** (base, branche, branche, base, base, branche), médiane des 3 (écart entre passes ± 0,5 ms, un point aberrant à 34 ms écarté par la médiane). Le journal brut est dans le dossier de rapports de la correction.

| Scénario (150 unités) | Greybox (1 passe) | Mannequin, base `3712bba` | Mannequin, branche |
|---|---|---|---|
| à l'arrêt | 2,9 | 10,7 | 11,1 |
| en marche | 4,8 | 13,9 | 14,4 |
| formation serrée | 5,0 | 14,8 | 14,2 |
| deux blocs qui se heurtent | 5,6 | 14,5 | 13,8 |
| combat (75 duels scriptés, 450 touches) | 4,9 | 16,1 | 15,9 |
| cadavres | 0,2 | 0,9 | 1,0 |
| mélangé : combat, 30 niveau 0 + 70 niveau 1 + 50 niveau 2 | 5,0 | 8,5 | 9,2 |

La branche ne coûte pas plus que la base de façon mesurable (l'instantané de fin de tour et le rayon de décor sont dans le bruit). Un mannequin au niveau 0 coûte 70 à 110 µs par tick et par unité, contre 20 à 38 pour la simulation seule (greybox). Les chiffres de l'intégration (8,7 à 13,6 ms) avaient été pris sur une machine plus rapide à ce moment-là : ils ne se comparent pas à ceux-ci, mais seulement entre colonnes d'une même ligne. **Le jeu joue 2 ticks par image à 30 fps** : une simulation qui coûte plus de 8 ms par tick ne tient donc pas à 30 fps, quel que soit le rendu. **Pour la phase 3 : le niveau de détail est obligatoire** (30 au niveau 0 au plus autour du joueur), et le bench « 150 soldats » se fait avec ce mélange.

**Hypothèses de lecture, vérifiées à l'intégration** :
1. `Unit._ready` appelle `bind_unit` **avant** `hitboxes.collect()` (c'est le cas) et ne pose pas `set_active(true)` sur les zones en dehors du respawn.
2. `is_sprinting` existe sur `Unit` (le visuel l'utilise ; sinon il lit la vitesse).
3. Les valeurs de `combat_state` et `attack_kind` sont comparées comme des entiers dans l'ordre du §5.1 (`IDLE`=0 … `DEAD`=8 ; `LIGHT`=0, `HEAVY`=1).
4. L'intégration a remplacé le nœud `Visual` de `unit.tscn` par `unit_visual.tscn`. Les tests qui lisent des nœuds du visuel greybox (`Body`, `torso`...) ou mesurent sa géométrie tournent sur `unit_greybox.tscn` (`Phase2Fixture.greybox = true`) ; ceux qui supposaient les zones toujours sur la couche 4 acceptent le sommeil.
5. `project.godot` nomme les couches 3 à 6 : `units`, `hitboxes`, `ragdoll`, `gear`.

### 5.3 L'adversaire simple du duel

`DuelAIController` (`game/units/controllers/duel_ai_controller.gd`) est un `UnitController` ordinaire : un `UnitCommand` par tick, comme un joueur. Il se bat à l'épée et au bouclier, avec la même scène `Unit`. Ce n'est pas le soldat de la phase 3 (arbre LimboAI), mais ses trois briques sont faites pour être reprises.

```
DuelPerception ──▶ DuelDecision ──▶ DuelAction ──▶ UnitCommand
(game/ai/duel/)    (intention, plan,    (cap, déplacement,
                    garde, esquive)      boutons)
```

- **Perception honnête** (`duel_perception.gd`). L'IA lit ce qu'un joueur voit : position, orientation, vitesse de l'adversaire (suivies à chaque tick, depuis l'instantané de fin de tour `Unit.seen()`) ; son état de combat, le coup (léger ou lourd, numéro dans l'enchaînement) et la phase d'animation `state_progress` (**lus avec le délai de réaction**, par un tampon circulaire de 64 ticks) ; l'essoufflement en trois niveaux (frais, essoufflé, épuisé). Elle ne lit jamais `last_command`, le contrôleur de l'adversaire, ni un état futur. Les durées d'une arme sont lues dans la `WeaponData` de l'adversaire (un joueur les apprend en jouant). Des événements en sortent, vrais pendant un tick : début d'une attaque, passage au coup lourd, fente tenue (la préparation reste levée plusieurs observations de suite), fin du coup, ouverture (récupération, étourdissement, impact sur le bouclier).
- **Décision** (`duel_decision.gd`). L'intention affichée (`APPROACH`, `CIRCLE`, `ATTACK`, `DEFEND`, `DODGE`, `RETREAT`) est **dérivée** de variables persistantes à hystérésis (mode de distance avec seuils d'entrée et de sortie différents, minuteur de strafe, minuteur de garde, plan d'attaque, ordre d'esquive) : elle ne peut pas osciller d'un tick à l'autre, et une retombée d'un tick entre deux intentions engagées n'est pas annoncée. Les décisions calmes (lancer une attaque) sont prises toutes les 8 à 14 ticks, avec un tirage pondéré par l'agressivité, l'ouverture de l'adversaire et un délai entre deux plans. Les réactions sont dirigées par les événements : à chaque attaque vue, **un seul tirage** (un entier de 32 bits découpé en trois champs : quelle réaction, quelle erreur de date, quelle attention ensuite) donne esquive, parade ou rien (l'erreur) ; l'esquive est datée pour que ses images d'invulnérabilité encadrent l'impact estimé ; un coup lourd tenu est reconnu à sa fente levée, et l'attaque en cours est alors seulement **réévaluée** avec le même tirage (la date de l'esquive est recalculée, une parade qui ne peut pas payer un coup lourd devient une esquive), sans nouveau tirage. Le délai de réaction dérive d'un tick par tick vers une nouvelle valeur après chaque attaque (l'attention varie, mais le passé lu ne saute jamais). Une attaque légère se voit trop tard pour être parée depuis son seul début (10 ticks de préparation, plus 2 de trajet, pour un délai de réaction de 9 à 26 ticks selon la difficulté) : la réaction sert surtout contre les coups lourds et les enchaînements ; contre un coup léger, la défense vient de la **garde d'anticipation** (`guard_stance_chance`, boucliers levés par périodes quand l'adversaire est à portée) et de la garde maintenue après une parade (le coup suivant d'un enchaînement). L'IA frappe en 1 à 3 coups, ou en attaque lourde quand l'adversaire est épuisé, de dos ou campé derrière son bouclier ; elle punit une ouverture (coup raté, étourdissement, contre après esquive) ; elle recule et cesse d'attaquer sous un seuil d'endurance, ne lance pas une attaque qui entamerait sa réserve, et ne pare pas si le bouclier ne peut pas payer l'impact (une garde cassée coûte 60 ticks d'étourdissement). Un détecteur d'immobilité inverse le strafe et recule si l'unité reste bloquée.
- **Action** (`duel_action.gd`). Construit la commande : cap vers l'adversaire à vitesse de rotation limitée (plus lente pendant un coup), déplacement dans le repère du regard, `block`, impulsions `attack_pressed` / `attack_released` / `dodge`. Le plan d'attaque presse le coup quand l'adversaire est à `engage_distance`, enchaîne dans la fenêtre de combo de l'arme, et tient la lourde le temps voulu.
- **Difficulté** : `DuelAIDifficulty` (`game/data/ai/duel_ai_difficulty.gd`), trois `.tres` : `duel_ai_easy`, `duel_ai_normal`, `duel_ai_hard`. Elle contient le délai de réaction et sa variation, les probabilités de parer et d'esquiver, la garde d'anticipation, l'agressivité, la longueur des enchaînements, la probabilité de punir, la distance préférée et sa tolérance, la distance d'engagement, les seuils d'endurance (recul et reprise, avec hystérésis), la réserve d'endurance, la vitesse de rotation, mais aussi les seuils de la perception (essoufflement, fente tenue), les arcs de vue, les fenêtres de punition, les ouvertures de l'adversaire, les distances d'attaque et d'enchaînement, les délais de blocage et les paramètres du détecteur d'immobilité. Ne restent en dur que des constantes de structure (tirage à pile ou face, bornes à zéro, taille du tampon de perception).
- **Déterminisme** : un `RandomNumberGenerator` par contrôleur. Graine passée à la création (`rng_seed`) ou, à zéro, dérivée de `unit_id`. Même graine et mêmes entrées : même combat, tick pour tick (testé sur 3 000 ticks). Reprendre le contrôle de l'unité (F8) ne remet pas le générateur à zéro : la graine n'est posée qu'à la première prise. **Ordre de traitement des unités** : le résultat ne dépend pas de l'ordre dans lequel les unités tickent. Ce que l'IA lit d'une autre unité (position, cap, état de combat, coup, phase, endurance) vient de `Unit.seen()`, un instantané publié **en fin de tour** (`UnitSnapshot`, `game/units/unit_snapshot.gd`) : à tout moment d'un tour, `seen()` donne l'état de l'unité tel qu'il était à la fin du tour précédent, qu'elle ait déjà tické dans ce tour ou non. L'IA lit sa propre position en direct (elle ne dépend de personne). Le délai de réaction vaut donc exactement « délai + 1 tick » (le tour précédent), plus « délai + 0 ou 1 » comme avant. Le choix de la cible départage les égalités de distance par `unit_id` (plus petit d'abord), pas par l'ordre des nœuds. Un test rejoue des combats entre des IA des trois difficultés dans l'ordre des unités et dans l'ordre inverse sur 3 000 ticks : la trace tick par tick, la fin et le vainqueur sont **identiques** (`test_the_duel_trace_is_the_same_in_both_tick_orders`). Le coût est de 10 champs copiés par unité et par tour (aucune allocation).
- **Cible** : l'unité vivante la plus proche d'une autre armée parmi les unités sœurs (ou celle donnée à `set_target()`), recherchée toutes les 30 ticks, avec une marge pour ne pas osciller entre deux cibles. `army_id` est respecté : pas de coup contre un allié.
- **Débogage** : `debug_text()` (difficulté, intention, garde, raison, délai) est affiché par `DuelHud` à côté de chaque unité pilotée par l'IA.

**Scènes** : dans `tests/duel/duel_greybox.tscn`, l'adversaire est piloté par l'IA par défaut (F8 : IA ou mannequin immobile, F9 : difficulté). `tests/duel/duel_ai_vs_ai.tscn` est la démo IA contre IA (caméra de spectateur, nouvelle manche à chaque mort).

**Tests** : `tests/unit/test_phase2_duel_ai.gd` (IA contre mannequin, défense par difficulté, déterminisme, endurance, absence d'oscillation, mort, armée, délai de perception, ordre des unités inversé (trace identique tick par tick), instantané de fin de tour, départage des cibles par `unit_id`, et des tests directs : un appui bref et un appui tenu ne se distinguent qu'après le délai de réaction, la fente tenue est reconnue et jamais un appui bref, l'IA enchaîne, elle repart de zéro après une mort, un respawn ou un changement de contrôleur, la portée de vue est respectée).

**Mesure de la défense** (`tests/unit/duel_defence_meter.gd`) : l'attaquant `DuelAttackLoopController` frappe sans fin (toutes les 50 ticks), toujours tourné vers l'IA. Chaque **appui** est compté puis classé : paré (le coup touche le bouclier levé), esquivé (l'IA est invulnérable pendant la phase active du coup et l'attaquant s'était approché à portée), touché, ou raté (hors de portée, un coup dans le vide n'est pas une défense). Les coups lourds sont comptés une fois, dans leur catégorie. 6 graines × 3 000 ticks, coups légers :

| | appuis | parés | esquivés | touchés | ratés | **défendus** |
|---|---|---|---|---|---|---|
| facile | 238 | 34 | 0 | 91 | 113 | **14 %** |
| normal | 252 | 65 | 0 | 88 | 99 | **26 %** |
| difficile | 204 | 44 | 42 | 85 | 32 | **42 %** |

(Avant réglage de la garde d'anticipation, même protocole : 1 %, 9 %, 39 %.) Coups lourds seuls (un coup sur deux est tenu jusqu'à la fente, 4 graines) : facile 14 % (85 appuis : 12 parés, 11 touchés, 61 ratés), difficile **62 %** (69 appuis : 28 parés, 15 esquivés, 8 touchés, 16 ratés) : c'est là que le délai de réaction sert.

**Ce que l'indépendance à l'ordre a déplacé** (mesuré à la correction de fin de phase 2, mêmes graines, mêmes 3 000 ticks ; avant = `3712bba`). Avant, la défense dépendait de l'ordre de traitement : avec l'IA traitée **avant** son adversaire, facile 14 % / normal 28 % / difficile 45 % (lourds 26 % / 72 %) ; avec l'IA traitée **après**, 19 / 27 / 43 % (lourds 21 % / 68 %). L'attaquant du banc de mesure (`DuelAttackLoopController`) lisait lui aussi sa cible en direct : le rendre indépendant de l'ordre à son tour donne les chiffres du tableau ci-dessus, **les mêmes dans les deux ordres**. Écart par rapport à l'ancien ordre « IA d'abord » : −0 / −2 / −3 points aux coups légers (14 / 26 / 42 %), −12 / −10 points aux coups lourds (14 % / 62 %). La cause est la lecture d'un tour de retard imposée à l'IA (le délai de réaction vaut maintenant « délai + 1 tick » à coup sûr, au lieu de « + 0 ou 1 »), qui coûte surtout là où la réaction compte, les coups lourds. **Contre-mesure sur trois fois plus de graines** (18 graines pour les coups légers, 12 pour les lourds, mêmes 3 000 ticks ; journaux hors dépôt) : l'écart de 6 graines est du bruit d'échantillon. Le même protocole sur `3712bba` (IA traitée d'abord) donne, facile / normal / difficile : légers 15 / 27 / 42 %, lourds 22 % / 64 % ; sur la branche, légers **15 / 25 / 41 %**, lourds **18 % / 71 %** (le 64 % du même code avec 12 graines contre 72 % avec 4 : l'écart d'un échantillon à l'autre est de l'ordre de 8 points). Retirer des ticks de `reaction_ticks` n'améliore rien de façon fiable (lourds en difficile, 71 % sans retrait, puis 56 / 55 / 59 / 60 % en retirant 1, 2, 3, 4 ticks ; légers en normal 25 / 24 / 24 / 27 / 27 %) : la défense dépend surtout de la garde d'anticipation et des coups hors de portée, pas de ce tick. **Les `.tres` ne sont donc pas retouchés** : la défense d'avant la correction d'ordre est retrouvée dans le bruit de la mesure.

**Coût** (`tests/bench/duel_ai_bench.gd -- mannequin [lods]`, mêmes conditions que ci-dessus, 150 `DuelAIController` en 75 duels, 600 ticks mesurés) : les 150 contrôleurs seuls coûtent **3,5 ms par tick de 16,7 ms**, soit 23 µs par IA, quelle que soit la difficulté (greybox : 2,9 à 3,1 ms). Le `simulate_tick` complet des 150 **mannequins** (contrôleurs compris) fait **21,6 / 22,7 / 23,3 ms** (facile / normal / difficile ; base `3712bba` : 22,3 / 23,1 / 24,4), tous au niveau 0. **Correction d'une erreur de la phase 2** : ce paragraphe annonçait 9 à 10,5 ms ; c'était la mesure de l'unité **greybox** (9,2 / 8,9 / 9,6 ms aujourd'hui), faite avant que `unit.tscn` devienne le mannequin. **Configuration de référence de la phase 3** (mannequin + IA + niveaux de détail mélangés, 30 au niveau 0, 70 au niveau 1, 50 au niveau 2 : `-- mannequin lods`) : **13,8 / 14,9 / 15,0 ms** (base : 13,7 / 15,2 / 15,2), dont 3,2 à 3,3 ms pour l'IA, soit 83 à 90 % du budget d'un tick à 60 Hz ; à 30 fps, le moteur joue 2 ticks par image, donc 28 à 30 ms de simulation sur 33 ms disponibles, avant la physique, le rendu et l'audio. Autrement dit la configuration actuelle ne tient pas la cible, et il faut agir sur trois leviers : décider à fréquence réduite (perception et décision tous les 3 à 6 ticks, par niveau de détail selon la distance au joueur ; les briques `DuelPerception` et `DuelDecision` s'y prêtent : la perception n'écrit dans son tampon que quelques tableaux typés, la décision ne tire au sort qu'aux événements et toutes les 8 à 14 ticks), des niveaux de détail plus agressifs pour l'animation, et la trajectoire de lame cuite (ROADMAP, phase 3, tâches 1 et 2).

### 5.4 Sons du combat (phase 2, provisoires)

Le son **réagit aux signaux** de l'unité (§5.1) et ne pilote rien. Fichiers : `game/audio/`, données dans `game/data/audio/`, sons dans `assets/audio/` (WAV mono, pipeline : [ASSET_PIPELINE.md §6.1](ASSET_PIPELINE.md)).

```
Unit ── signaux ──▶ UnitAudio (nœud enfant `Audio`) ── request(rôle, position…) ──▶ CombatAudio (un seul par arbre)
                       │ lit UnitSoundSet (.tres)                                        │ pools d'AudioStreamPlayer3D, par catégorie
                       └ aucun chemin de son dans le code                                └ plafond, priorité, distance, ducking
```

- **`SoundRole`** (Resource) : un type de son. Son flux est un `AudioStreamRandomizer` (tirage sans répétition immédiate, hauteur et volume aléatoires), plus la catégorie, le niveau, la portée, la priorité et la `unit_size`.
- **`UnitSoundSet`** (Resource, `game/data/audio/infantry_sounds.tres`, généré par `tools/build_sound_set.py`) : tous les rôles et les règles de choix. 36 rôles : 3 surfaces de pas, 3 bruits d'équipement, 2 swings, 12 impacts (chair, gambison, mailles, plaques × tranchant, contondant, perforant), coup mortel, 3 blocages, 4 chutes, 2 réceptions, 6 voix.
- **`UnitAudio`** (`game/audio/unit_audio.gd`) : un par unité, un `RandomNumberGenerator` à graine `unit_id` pour les tirages de probabilité (le choix des variantes par le randomizer, lui, n'est pas rejouable : le son n'a pas d'effet sur la simulation).
- **`CombatAudio`** (`game/audio/combat_audio.gd`) : créé à la première demande, enfant de la racine (pas d'autoload : `--script` n'en charge aucun). Il rend les `AudioStreamPlayer3D` à la demande dans des pools bornés et mesure l'écouteur.

**Qui joue quoi** (un coup n'est jamais joué deux fois : c'est **la victime** qui joue tout ce qui le concerne) :

| Signal | Son | Règle de choix |
|---|---|---|
| `footstep` | pas + bruit d'équipement un pas sur deux (armure) | surface : méta `surface` du sol sous les pieds (`get_last_slide_collision`), sinon `default_surface` ; sprint +2 dB, accroupi −8 dB |
| `combat_state_changed(ACTIVE)` | swing léger ou lourd ; cri d'effort (toujours en lourd, 25 % en léger) | au départ de la lame, pas à l'appui (`attack_started` ne joue qu'un frottement de tenue). Esquive (`DODGING`) : frottement + effort possible |
| `attack_upgraded` (futur) | frottement | connecté seulement si l'unité a ce signal |
| `hit_received` | impact + cri de douleur (au plus un tous les 48 ticks) | **matériau** = armure portée (table `armor_materials` par chemin de ressource, sinon résistance au tranchant du torse) ; **type de dégât** ; **zone** (tête : +1 dB, plus aigu, et une tête sous mailles ou plaque sonne comme une plaque ; jambes : −2 dB, plus grave) ; lourd : +2 dB, plus grave ; un coup paré non mortel n'est pas rejoué ici ; mortel : plus un bruit sourd |
| `blocked` | bouclier de bois ou de métal (table `shield_materials`) ; garde cassée : bruit de rupture en plus | un coup mortel paré est joué par `hit_received` |
| `hit_landed` | rien de sonore : baisse l'ambiance | voir ducking |
| `died` | cri de mort, puis chute du corps 0,35 s après (selon l'armure) | le souffle s'arrête |
| `jumped`, `landed(vitesse)` | cri de saut (60 %) et frottement ; réception | réception muette sous 2 m/s, forte à partir de 7 m/s, volume selon la vitesse |
| `exhausted`, `stamina_changed` | souffle : tout de suite, puis toutes les 1,25 s | commence à `exhausted` ou sous 20 % d'endurance, s'arrête au-dessus de 50 % ou à la mort. `_process` ne tourne que pour une unité essoufflée : les autres ne coûtent rien par image |

Un mort ne fait plus de pas ni de saut (`unit.is_dead`), et `respawn()` lui rend la parole.

**Bus** (`default_bus_layout.tres`) : `Master` (limiteur à −1 dB : la somme du champ de bataille ne sature pas) → `SFX` (impacts, swings, pas, équipement), `Voice` (cris, souffle), `Ambient` et `Music` (prêts pour la phase 6, chacun avec un effet `Amplify` réservé au ducking), `UI`. Les curseurs d'options règleront le volume des bus ; le ducking passe par l'effet, donc ne les gêne pas.

**Ducking** : un `hit_landed` à moins de 14 m de l'écouteur baisse `Ambient` et `Music` de 3 dB, de 6 dB pour un coup lourd ou mortel (jamais plus), tenu 0,25 s puis relâché en 0,9 s. Réglages dans `game/data/audio/audio_budget.tres`.

**Tenir à 150 soldats** (`AudioBudget`, `audio_budget.tres`) :
- **plafond par catégorie** de sons simultanés : impacts 14, voix 10, pas 20, divers (swings, équipement, chutes) 12, soit **56 lecteurs au plus** dans toute la scène ;
- **priorité** = priorité du rôle (mort 90, bruit sourd du coup mortel 85, blocage 75 à 80, impact 80, douleur 65, effort 45 à 50, pas 30, équipement 15) − 1 par mètre de distance + 100 si le son concerne **le joueur local** (ses pas, son souffle, les coups qu'il donne ou reçoit). Pool plein : le nouveau son prend la place du son en cours de plus basse priorité, ou est abandonné s'il est le moins important ;
- **distance de coupure** par rôle (28 m pour un pas, 14 à 18 m pour l'équipement, 40 à 65 m pour les cris et les impacts) : au-delà, rien n'est alloué, et `UnitAudio` teste la portée avant même de demander ;
- **pool réutilisé** : aucun lecteur créé par son ; un lecteur n'est créé qu'une fois, jusqu'au plafond de sa catégorie ;
- **format WAV** : démarrer un Ogg coûte environ 300 µs (décodeur), un WAV (importé en QOA) moins de 1 µs ;
- **voix jeune protégée** : un son joué depuis moins de `AudioBudget.min_voice_age` (100 ms) n'est jamais volé. Sans cela, avec 150 marcheurs, 1 087 pas sur 1 427 lancés étaient volés après environ 70 ms ; avec, aucun pas n'est volé (les pas qui n'ont pas de voix libre sont refusés) ;
- **réglages hors du code** : hauteurs d'émission, décibels de frottement et de réception, bonus de priorité, variation du souffle (`UnitSoundSet`), vitesse du ducking et âge minimum (`AudioBudget`), chemin du budget (réglage de projet `wargame/audio/budget`).

**Mesure** (`tests/bench/audio_bench.gd -- mannequin`, headless, pilote audio Dummy, 150 mannequins, 300 ticks, portée à l'écouteur à 10 m ; l'unité greybox n'a pas de `UnitAudio`, le bench la refuse) :

| Scénario | Coût des gestionnaires de `UnitAudio` (par tick de 16,7 ms) | dont demandes au hub | Demandes par tick | Lecteurs créés |
|---|---|---|---|---|
| 150 unités qui marchent | 0,13 ms | 0,08 ms | 7,5 | 20 |
| 75 paires qui se battent (blocs et coups) | 0,05 ms | 0,03 ms | 3,4 | 56 |

Le simulate_tick des mannequins (13,5 à 16 ms) est le même avec ou sans le nœud `Audio` à ± 0,5 ms (l'écart mesuré change de signe d'une passe à l'autre : c'est du bruit). Les coûts des gestionnaires ci-dessus sont ceux de la correction de fin de phase 2 (0,14 et 0,05 ms), inchangés. Le mixage lui-même tourne sur le fil audio et est borné par les 56 lecteurs. Avec le pilote Dummy, il n'y a pas de coût matériel : à reconfirmer avec un vrai pilote sur la machine de jeu.

**Écouteur et joueur local** : `UnitCameraRig` crée une `Camera3D` courante, et Godot place l'écouteur sur la caméra courante (pas d'`AudioListener3D` nécessaire). Le test `test_the_listener_follows_the_camera_in_both_views` vérifie, en 1re et en 3e personne, que `CombatAudio.listener_position()` est la position de la caméra. Le joueur local (`controller.is_local_player()`) entend ses pas (+3 dB), son souffle (+5 dB) et ses cris (+2 dB) plus fort ; à la 3e personne la caméra est à 3,2 m, le bonus compense.

**Tests** : `tests/unit/test_phase2_audio.gd` (920 vérifications) : bus, chargement de tous les sons et de toutes les ressources (aucun fichier orphelin ni manquant), classification des armures et boucliers (matériau déclaré dans les données), choix de l'impact par armure, type de dégât et zone touchée, un duel complet dans la vraie simulation (touché, paré, mortel, paré-mortel), voix du joueur local, durée de vie du hub et changement de scène, contrôle des fichiers préparés (souffles propres, parades métal à l'heure), un seul son par coup paré, mort (cri puis chute), swing au passage en `ACTIVE`, saut et réception, souffle lié à l'endurance, mort sans pas, portée, joueur local, écouteur, vol de voix, ducking, et 150 unités sous le plafond.

### 5.5 Entrées : clavier-souris et manette (phase 3)

Le joueur se joue **au clavier-souris ou à la manette**, avec le même `UnitCommand` : le contrat de §5.1 ne change pas. La manette se branche entièrement avant les ordres et la vue tactique, pour que ces écrans soient conçus pour les deux appareils.

```
InputMap (project.godot, écrit par tools/write_input_map.gd)
   │ chaque action : touche physique / souris  +  bouton ou axe de manette
   ▼
PlayerController ── stick brut (get_vector, zone morte 0) ── InputSettings / StickProfile.shape()   (technique : zones mortes, courbes, gâchettes)
   │              ── préférences du joueur ─────────────── PlayerPreferences.current()           (personnel : sensibilités, inversions, champ de vision…)
   ├─ _process(delta) : stick droit ── StickLook.step ──▶ _yaw, _pitch      (vitesse × delta : indépendant des images/s)
   └─ produce() à chaque tick physique ──▶ UnitCommand   (identique clavier-souris / manette)
UnitCameraRig ── lit controller.live_look()  et  écoute PlayerPreferences.changed (champ de vision, distance, épaule)
InputDevices (autoload, InputDeviceService) ── _input ──▶ signal device_changed(device) ; focus de la fenêtre
```

- **Actions nommées partout.** Le code du jeu ne lit que des actions (`move_*`, `look_*`, `attack`, `block`, `dodge`, `jump`, `sprint`, `crouch`, `walk_toggle`, `toggle_view`, `interact`, `pause_menu`). Les actions des fonctions futures (`skill_*`, `order_wheel`, `squad_*`, `tactical_view`) sont déjà déclarées avec leurs liaisons, sans code de jeu. **La table des liaisons est dans `tools/write_input_map.gd`** (source unique) ; on la relance avec `godot --headless --path . --script res://tools/write_input_map.gd`, qui ne remplace que la section `[input]` de `project.godot` (fichier temporaire puis renommage, arrêt avec un message si la section est absente ou si l'écriture échoue ; deux exécutions donnent le même fichier, c'est testé). Les touches du clavier sont des **touches physiques** (`physical_keycode`). Les touches de débogage ne sont pas des actions : F6 à F10 dans le duel de test, **F12** pour la surcouche de performance (F3 est `squad_3`). `squad_5` est F5, clavier seulement (la croix a quatre directions). `ui_cancel` n'est plus utilisé en jeu : il contient le bouton B de la manette, qui est l'esquive ; le menu passe par `pause_menu` (Échap ou Menu).
- **Sticks** (`InputSettings`, `StickProfile`). Le stick est lu **brut** (`Input.get_vector(…, 0.0)`), puis : zone morte **radiale** (`inner_deadzone`), saturation extérieure (`outer_deadzone`) et courbe `longueur ^ response_exponent`. Un profil pour le déplacement et un pour la caméra (courbe plus fine au centre). Le déplacement garde la longueur : l'unité multiplie sa vitesse par `cmd.move.length()`, donc **l'inclinaison règle l'allure** (marche, course) sans touche de bascule. Une touche de clavier donne une longueur de 1, que la courbe ne change pas. Deux corrections se font dans le contrôleur (ni `locomotion.gd` ni `combat_controller.gd` ne sont touchés) : **l'esquive** envoie la direction **normalisée** dès que le stick n'est pas au centre (sinon une inclinaison de 0,18 à 0,26 donnait un pas en arrière alors que l'unité avançait), et **le sprint** envoie une direction normalisée, donc la vitesse pleine (sinon on payait tout le coût d'endurance pour une demi-vitesse).
- **Gâchettes** : analogiques, lues comme des **intensités avec hystérésis** (`TriggerButton`) : appui à `trigger_press_threshold` (0,40), relâchement sous `trigger_release_threshold` (0,30). Une lecture qui oscille autour de 0,40 ne relâche donc pas une attaque lourde ni la garde (testé avec une gâchette qui oscille, états identiques à ceux d'une gâchette stable). L'attaque maintenue devient lourde exactement comme le clic gauche maintenu : le contrôleur ne sait pas d'où vient l'appui. Un clic plus court qu'un tick est retenu par `_input`. Le seuil d'appui est aussi donné à l'`InputMap` pour les actions à axe de gâchette ; `InputDeviceService.refresh_input_map()` le réapplique **au démarrage, à chaque changement du `.tres` en mémoire** (signal `changed`) et doit être appelée par l'écran de reconfiguration des touches après tout changement de liaison (l'`InputMap` n'a pas de signal pour cela).
- **Caméra au stick droit** (`StickLook`, appelé par `PlayerController._process`). Rotation = vitesse × `delta`, donc **la même rotation à 30, 60 ou 240 images par seconde** (testé de 20 à 500). Les vitesses (`stick_speed_*_degrees`) et l'inversion sont des **préférences** ; la souris a les siennes. **Pas d'accélération** : elle existe dans `InputSettings` (`acceleration_*`) mais reste désactivée, à la demande du développeur. **Aucune aide à la visée.** La caméra lit toujours `live_look()`.
- **Préférences du joueur** (`PlayerPreferences`, `game/input/player_preferences.gd`, valeurs dans `game/data/input/player_preferences.tres`). **Une seule Resource et une seule interface** : `PlayerPreferences.current()` (instance partagée), `get_value(clé)`, `set_value(clé, valeur)` (clampe, refuse une clé inconnue ou un mauvais type), `keys()`, `reset_to_defaults()`, signal `changed`. Chacun relit les valeurs quand il en a besoin ou écoute `changed` : **tout s'applique en direct, sans relancer la scène** (planche : `tests/duel/preferences_demo.tscn`). Pas d'interface ni de sauvegarde dans `user://` : le menu d'options et l'enregistrement sont en phase 9.

  | Préférence | Défaut |
  |---|---|
  | `mouse_sensitivity_x`, `mouse_sensitivity_y` (radians par pixel) | 0,0022 ; 0,0022 |
  | `mouse_invert_y` | non |
  | `stick_speed_yaw_degrees`, `stick_speed_pitch_degrees` (°/s à fond) | 200 ; 130 |
  | `stick_invert_y` | non |
  | `fov_third_person`, `fov_first_person` | 72 ; 85 |
  | `camera_distance` (3e personne, mètres) | 3,0 |
  | `shoulder_side` (+1 droite, −1 gauche) | +1 |
  | `camera_shake_intensity` | 1,0 |
  | `sprint_mode_gamepad`, `crouch_mode_gamepad` | bascule |
  | `sprint_mode_keyboard`, `crouch_mode_keyboard` | maintien |

  Le **champ de vision, la distance et l'épaule** viennent de `UnitCameraSettings` / `unit_camera.tres`, que les préférences **recouvrent** : le rig par défaut (celui qui n'a pas reçu de `settings`) travaille sur **sa propre copie** du `.tres` et suit `PlayerPreferences.current()` ; un rig auquel on donne ses `settings` (les tests de mur, par exemple) les garde. Les valeurs par défaut des deux fichiers sont les mêmes (un test le vérifie). **Secousse de caméra** : `camera_shake_intensity` est **déclarée** mais rien ne la lit encore ; la secousse arrive avec la branche des collisions, et c'est après la fusion qu'elle sera branchée (multiplier l'amplitude par cette valeur ; 0 = aucune). **Sprint et accroupi** : `HoldToggle`, mode choisi **à l'appui** selon le dernier appareil utilisé (`InputDevices`) ; une bascule de sprint s'arrête quand le stick revient au centre.
- **Dernier appareil utilisé** (`InputDeviceService`, autoload `InputDevices`, `game/input/`). Émet `device_changed(device)` (`Device.KEYBOARD_MOUSE` ou `Device.GAMEPAD`) : touche ou clic = clavier-souris, mouvement de souris d'au moins `mouse_switch_distance` pixels = clavier-souris, bouton de manette ou stick poussé à `gamepad_axis_switch` = manette (une dérive légère ne change rien). **Délai minimal** `device_switch_delay` (0,3 s) entre deux changements : un stick tenu pendant qu'on tape F6 à F10 ne fait plus clignoter l'aide (un débranchement passe sans délai). Quand la manette utilisée est débranchée, retour au clavier-souris. Il lit les événements avant l'interface (`_input`) et **ne touche jamais à la simulation**. Aucune icône pour l'instant ; l'aide du duel de test suit déjà le signal.
- **Focus et capture de la souris.** Le service suit `NOTIFICATION_APPLICATION_FOCUS_OUT / IN` (`window_focused`, signal `focus_changed`) : sans le focus, le contrôleur n'obéit plus (l'unité s'arrête, les boutons tenus sont relâchés), donc plus de déplacement pendant un alt-tab. Avec `capture_mouse = false`, l'unité répond à la manette (et au clavier) même si la souris n'est pas capturée.
- **Multijoueur** : rien ne change. Le contrôleur écrit un `UnitCommand` à chaque tick physique, la logique reste dans `_physics_process`, et ni l'appareil ni les préférences n'entrent dans une commande.

**Régler les valeurs** : préférences dans `game/data/input/player_preferences.tres` ; technique (zones mortes, courbes, seuils des gâchettes, délai de changement d'appareil) dans `game/data/input/input_settings.tres`.

**Lancer le duel avec une vraie manette** (fenêtre normale, c'est le seul cas où une fenêtre s'ouvre ; la manette est reconnue au démarrage, il faut la brancher avant) :

```
godot --path . res://tests/duel/duel_greybox.tscn
```

Joueur = `PlayerController`, adversaire = IA du duel ; l'aide en bas à gauche passe à la disposition manette dès qu'on touche la manette. La démonstration sans manette est `tests/duel/gamepad_demo.tscn` (un « pilote » injecte des événements de manette ; à filmer hors écran avec `tools/render_video.sh`).

**Tests** : `tests/unit/test_phase3_input.gd` injecte de vrais événements (`InputEventJoypadMotion`, `InputEventJoypadButton`, `InputEventKey` avec `physical_keycode`, `InputEventMouseButton`) : deux liaisons par action (avec les exceptions documentées), disposition du GDD, touches physiques, `UnitCommand` identique clavier-souris et manette pour chaque action, attaque lourde maintenue à la gâchette comme au clic, hystérésis (y compris une gâchette qui oscille pendant une attaque lourde et pendant la garde), zone morte radiale et courbe, rotation de la caméra de 20 à 500 images par seconde, préférences (valeurs par défaut, interface, champ de vision / distance / épaule en direct sur le rig), bascule et maintien par appareil, petite inclinaison à l'esquive et au sprint, `device_changed` et son délai, focus, `capture_mouse = false`, idempotence de `write_input_map.gd`.

**Limites connues**
- **Fonctions futures sur les mêmes boutons** : X, Y et B portent `interact` / `toggle_view` / `dodge` **et** `skill_1` à `skill_3` (avec RB). Le contrôleur devra ignorer les premières tant que `skill_modifier` est tenu. Attention en particulier à **`toggle_view`** : c'est `UnitCameraRig` (`_unhandled_input`) qui le consomme, pas le contrôleur, donc RB + Y changerait aussi la vue. Quand les compétences auront du code, le rig devra tester `skill_modifier`, ou la bascule de vue passera par le contrôleur. Le rig n'a pas été touché pour cela.
- **Plusieurs manettes** : elles sont toutes lues (les liaisons sont sur « tous les appareils »), sans choix de manette. Sous Linux, certains périphériques (souris gaming, claviers, tablettes) apparaissent comme des manettes fantômes : à traiter en phase 9 (liste des manettes, choix de l'appareil, filtre par nom ou par nombre d'axes) avant d'en lire une seule.
- `look_*` n'a pas de liaison clavier (la souris regarde par ses mouvements) ; la manette n'a pas de bascule marche/course (l'inclinaison la remplace) ; la vibration n'est pas gérée.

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
