# Registre des licences

Chaque asset ou lot d'assets ajouté au dépôt a sa ligne ici (voir `docs/ASSET_PIPELINE.md` §7).

## Assets

| Fichier(s) | Source / outil | Modèle IA (le cas échéant) | Licence | Attribution requise |
|---|---|---|---|---|
| `assets/icon.svg` | Créé pour le projet | — | Propriété du projet | Non |
| `assets/vfx/effekseer_samples/**` | Effets d'exemple du dépôt [EffekseerForGodot4](https://github.com/effekseer/EffekseerForGodot4) (`Demo/effects/samples`) — servent uniquement à la scène de test de la phase 0 | — | MIT | Conserver la notice MIT si redistribué |
| `assets/textures/terrain/grass/*` | ambientCG [Grass004](https://ambientcg.com/view?id=Grass004), packé par `tools/pack_terrain_textures.gd` | — | CC0 | Non |
| `assets/textures/terrain/worn_grass/*` | ambientCG [Ground037](https://ambientcg.com/view?id=Ground037), packé | — | CC0 | Non |
| `assets/textures/terrain/rock/*` | Poly Haven [rock_face_04](https://polyhaven.com/a/rock_face_04), packé | — | CC0 | Non |
| `assets/textures/terrain/dirt/*` | Poly Haven [muddy_tracks](https://polyhaven.com/a/muddy_tracks), packé | — | CC0 | Non |
| `assets/textures/terrain/mud/*` | Poly Haven [brown_mud_02](https://polyhaven.com/a/brown_mud_02), packé | — | CC0 | Non |
| `assets/textures/terrain/riverbed/*` | Poly Haven [river_small_rocks](https://polyhaven.com/a/river_small_rocks), packé | — | CC0 | Non |
| `assets/textures/terrain/forest_floor/*` | Poly Haven [forrest_ground_01](https://polyhaven.com/a/forrest_ground_01), packé | — | CC0 | Non |
| `assets/textures/terrain/scree/*` | Poly Haven [rocky_trail](https://polyhaven.com/a/rocky_trail), packé | — | CC0 | Non |
| `assets/textures/terrain/rocky_grass/*` | Poly Haven [rocky_terrain_02](https://polyhaven.com/a/rocky_terrain_02), packé | — | CC0 | Non |
| `assets/textures/terrain/mossy_rock/*` | Poly Haven [aerial_rocks_02](https://polyhaven.com/a/aerial_rocks_02), packé | — | CC0 | Non |
| `assets/textures/bark/oak/*` | Poly Haven [jolcham_oak_bark_01](https://polyhaven.com/a/jolcham_oak_bark_01) (1K), renommé | — | CC0 | Non |
| `assets/textures/bark/pine/*` | Poly Haven [knotted_pine_bark](https://polyhaven.com/a/knotted_pine_bark) (1K), renommé | — | CC0 | Non |
| `assets/textures/foliage/*.png` | Composés par `tools/make_leaf_atlas.py` à partir d'ambientCG [LeafSet016](https://ambientcg.com/view?id=LeafSet016) et [LeafSet019](https://ambientcg.com/view?id=LeafSet019) | — | CC0 | Non |
| `assets/models/vegetation/trees/*` | Arbres générés par `tools/build_vegetation.gd` (espèces dans `game/data/vegetation/`) | — | Propriété du projet | Non |
| `assets/models/rocks/source/rock_moss_set_01/*`, `rock_moss_set_02/*` | Poly Haven [rock_moss_set_01](https://polyhaven.com/a/rock_moss_set_01) et [rock_moss_set_02](https://polyhaven.com/a/rock_moss_set_02) (glTF 1K) | — | CC0 | Non |
| `assets/models/rocks/moss_set_*.res`, `.tscn` | Rochers extraits des deux lots ci-dessus par `tools/extract_rocks.gd` | — | CC0 (dérivé) | Non |
| `assets/models/rocks/source/rock_face_01/*`, `rock_face_02/*` | Poly Haven [rock_face_01](https://polyhaven.com/a/rock_face_01) et [rock_face_02](https://polyhaven.com/a/rock_face_02) (glTF 1K), scans d'un pan de roche angulaire | — | CC0 | Non |
| `assets/models/rocks/face_0*_0.res`, `.tscn` | Pans de roche extraits des deux scans ci-dessus par `tools/extract_rocks.gd` (entrées de grottes) | — | CC0 (dérivé) | Non |
| `assets/textures/timber/medieval_wood/*` | Poly Haven [medieval_wood](https://polyhaven.com/a/medieval_wood) (1K), renommé : bois des étais d'entrée de grotte | — | CC0 | Non |
| `game/world/map/materials/cave_root.tres` | Matériau des racines d'entrée de grotte : réutilise l'écorce de chêne `assets/textures/bark/oak/*` (ligne ci-dessus) | — | CC0 | Non |
| `assets/models/vegetation/ferns/*`, `assets/models/vegetation/materials/fern_02.tres`, `assets/models/vegetation/textures/fern_02_albedo.*` | Poly Haven [fern_02](https://polyhaven.com/a/fern_02) (glTF 1K), extrait et doté de LOD par `tools/extract_low_vegetation.gd` | — | CC0 | Non |
| `assets/models/vegetation/shrubs/*`, `assets/models/vegetation/materials/shrub_02.tres`, `assets/models/vegetation/textures/shrub_02_*` | Poly Haven [shrub_02](https://polyhaven.com/a/shrub_02) (glTF 1K), extrait et doté de LOD par `tools/extract_low_vegetation.gd` | — | CC0 | Non |
| `assets/models/vegetation/stumps/*`, `assets/models/vegetation/materials/tree_stump_01.tres`, `assets/models/vegetation/textures/tree_stump_01_*` | Poly Haven [tree_stump_01](https://polyhaven.com/a/tree_stump_01) (glTF 1K), extrait et doté de LOD par `tools/extract_low_vegetation.gd` | — | CC0 | Non |
| `assets/models/vegetation/branches/dry_branches_medium_01_*`, `assets/models/vegetation/materials/dry_branches_medium_01.tres`, `assets/models/vegetation/textures/dry_branches_medium_01_*` | Poly Haven [dry_branches_medium_01](https://polyhaven.com/a/dry_branches_medium_01) (glTF 1K), extrait et doté de LOD par `tools/extract_low_vegetation.gd` | — | CC0 | Non |
| `assets/models/vegetation/branches/dead_quiver_branch_01_*`, `assets/models/vegetation/materials/dead_quiver_branch_01.tres`, `assets/models/vegetation/textures/dead_quiver_branch_01_*` | Poly Haven [dead_quiver_branch_01](https://polyhaven.com/a/dead_quiver_branch_01) (glTF 1K), extrait et doté de LOD par `tools/extract_low_vegetation.gd` | — | CC0 | Non |
| `assets/animations/source/ual1.glb` (+ `.import`) | Quaternius [Universal Animation Library](https://quaternius.com/packs/universalanimationlibrary.html) 1, *Standard* (miroir [OpenGameArt](https://opengameart.org/content/universal-animation-library)), téléchargé par `tools/fetch_animation_assets.py` (SHA-256 vérifié) ; **non versionné** (`.gitignore`), à retélécharger pour rebuild | — | CC0 (`License.txt` de l'archive) | Non (merci facultatif à Quaternius) |
| `assets/animations/source/ual2.glb` (+ `.import`) | Quaternius [Universal Animation Library 2](https://quaternius.com/packs/universalanimationlibrary2.html), *Standard* (miroir [OpenGameArt](https://opengameart.org/content/universal-animation-library-2)), même script ; **non versionné** | — | CC0 (`License.txt` de l'archive) | Non |
| `assets/models/characters/mannequin/mannequin.glb` (+ `.import`) | Mannequin de la bibliothèque 2 ci-dessus (même fichier, animations ignorées à l'import) | — | CC0 | Non |
| `assets/animations/bone_map_ual1.tres`, `bone_map_ual2.tres`, `humanoid_v1.res` | Dérivés des deux bibliothèques par `tools/setup_mannequin_import.gd` et `tools/build_animation_library.gd` (retargeting sur le profil humanoïde de Godot, découpe et enchaînement de clips) | — | CC0 (dérivé) | Non |
| `game/units/visual/greybox_sword.tscn`, `greybox_shield.tscn` | Créés pour le projet (boîtes) | — | Propriété du projet | Non |
| `maps/battle_01/terrain/*`, `maps/battle_01/generated/*` | Générés par `tools/build_map.gd` depuis `battle_01_layout.tres` | — | Propriété du projet | Non |
| `assets/models/vegetation/plants/*` (roseaux, massettes, pâquerettes, boutons-d’or, bleuets, coquelicots) | Générés par `tools/build_plants.gd` (`PlantGenerator`, `game/world/vegetation/plant_generator.gd`) depuis les `PlantStyle` de `game/data/vegetation/plants/*.tres` ; aucun asset tiers, graine fixe par style et variante | — | Propriété du projet | Non |
| `assets/models/vegetation/trees/bush_*` (buissons) | Générés par `tools/build_vegetation.gd` (`TreeGenerator`) depuis `game/data/vegetation/bush.tres` ; texture de feuillage `assets/textures/foliage/oak_cluster.png` déjà listée plus haut | — | Propriété du projet | Non |
| `assets/models/vegetation/stumps/stump_*` (souches coupée, brisée, pourrie) et `stump_cut.res` (anneaux de croissance dessinés par code) | Générés par `tools/build_stumps.gd` (`StumpGenerator`, `game/world/vegetation/stump_generator.gd`) ; écorce `assets/textures/bark/oak/*` déjà listée ; aucune autre source | — | Propriété du projet | Non |
| `assets/audio/step/grass_*`, `impact/{flesh,cloth,mail,plate}_*`, `impact/kill_*`, `impact/block_wood_*`, `impact/block_metal_*` (couche), `impact/block_break_*`, `body/fall_*` (couche), `body/land_hard_*` (couche) | Kenney, [Impact Sounds](https://kenney.nl/assets/impact-sounds) 1.0, découpé, mixé et normalisé par `tools/prepare_audio_assets.py` — consulté le 12/12/2026, [archive](https://web.archive.org/web/20261211111258/https://kenney.nl/assets/impact-sounds) | — | CC0 | Non (crédit apprécié : Kenney, www.kenney.nl) |
| `assets/audio/impact/flesh_slash_*`, `impact/flesh_pierce_*` (couche), `foley/rustle_cloth_*` | Kenney, [RPG Audio](https://kenney.nl/assets/rpg-audio), mêmes traitements — consulté le 12/12/2026, [archive](https://web.archive.org/web/20261211111258/https://kenney.nl/assets/rpg-audio) | — | CC0 | Non (crédit apprécié : Kenney) |
| `assets/audio/swing/light_01..04`, `swing/heavy_*` | OpenGameArt, [Swishes Sound Pack](https://opengameart.org/content/swishes-sound-pack) par artisticdude, ralentis par le script — consulté le 12/12/2026, [archive](https://web.archive.org/web/20261209202712/https://opengameart.org/content/swishes-sound-pack) | — | CC0 | Non |
| `assets/audio/swing/light_05`, `swing/heavy_*` (couche), `foley/rustle_mail_*`, `foley/rustle_plate_*`, couches de `impact/{cloth,mail,plate}_*` et de `body/fall_*` | OpenGameArt, [RPG Sound Pack](https://opengameart.org/content/rpg-sound-pack) par artisticdude — consulté le 12/12/2026, [archive](https://web.archive.org/web/20261211045629/https://opengameart.org/content/rpg-sound-pack) | — | CC0 | Non |
| `assets/audio/impact/block_metal_*` | OpenGameArt, [20 Sword Sound Effects (Attacks and Clashes)](https://opengameart.org/content/20-sword-sound-effects-attacks-and-clashes) par StarNinjas (partie « clashes ») — consulté le 12/12/2026, [archive](https://web.archive.org/web/20261128203950/https://opengameart.org/content/20-sword-sound-effects-attacks-and-clashes) | — | CC0 | Non (crédit apprécié : StarNinjas) |
| `assets/audio/impact/block_break_*` (couche) | OpenGameArt, [75 CC0 breaking / falling / hit sfx](https://opengameart.org/content/75-cc0-breaking-falling-hit-sfx) par rubberduck — consulté le 12/12/2026, [archive](https://web.archive.org/web/20261209194549/https://opengameart.org/content/75-cc0-breaking-falling-hit-sfx) | — | CC0 | Non |
| `assets/audio/step/earth_*`, `step/stone_*` | OpenGameArt, [Fantozzi's Footsteps (Grass/Sand & Stone)](https://opengameart.org/content/fantozzis-footsteps-grasssand-stone), de Fantozzi (Freesound, lot 10338, CC0) — consulté le 12/12/2026, [archive](https://web.archive.org/web/20261211110638/https://opengameart.org/content/fantozzis-footsteps-grasssand-stone) | — | CC0 | Non (crédit apprécié : Fantozzi) |
| `assets/audio/body/fall_*` | OpenGameArt, [12 wet towel hitting/falling/punching floor sounds](https://opengameart.org/content/12-wet-towel-hittingfallingpunching-floor-sounds) par qubodup Historique : le fichier texte de l'archive dit MIT/zlib/BSD ; la page indique « aussi CC0 depuis le 24/08/2024 » et demande d'ignorer ce fichier. — consulté le 12/12/2026, [archive](https://web.archive.org/web/20261121014743/https://opengameart.org/content/12-wet-towel-hittingfallingpunching-floor-sounds) | — | CC0 (aussi MIT/zlib) | Non |
| `assets/audio/body/land_*`, `body/land_hard_*` | OpenGameArt, [Jump Landing](https://opengameart.org/content/jump-landing) par Macro (Dan Knoflicek) — consulté le 12/12/2026, [archive](https://web.archive.org/web/20261021203906/https://opengameart.org/content/jump-landing) | — | CC0 | Non (crédit demandé par l'auteur, par courtoisie : « sfx by Dan Knoflicek ») |
| `assets/audio/voice/jump_*`, `voice/pain_01..03` | OpenGameArt, [15 vocal male strain/hurt/pain/jump sounds](https://opengameart.org/content/15-vocal-male-strainhurtpainjump-sounds) par qubodup Historique : CC0 « à partir du 30/08/2024 » (page de l'auteur). — consulté le 12/12/2026, [archive](https://web.archive.org/web/20261128193147/https://opengameart.org/content/15-vocal-male-strainhurtpainjump-sounds) | — | CC0 | Non |
| `assets/audio/voice/effort_*` | OpenGameArt, [Male Grunt/Yelling sounds](https://opengameart.org/content/male-gruntyelling-sounds) par HaelDB (double licence OGA-BY 3.0 ou CC0 : on retient CC0) — consulté le 12/12/2026, [archive](https://web.archive.org/web/20261209194102/https://opengameart.org/content/male-gruntyelling-sounds) | — | CC0 | Non |
| `assets/audio/voice/pain_04..06`, `voice/death_01..04` | OpenGameArt, [grunts of male death and pain](https://opengameart.org/content/grunts-male-death-and-pain) par thebardofblasphemy (découpé dans un seul fichier) Historique : l'auteur (thebardofblasphemy) a annoncé « GPL » dans un commentaire de 2023 ; la page affiche CC0 aujourd'hui et il y répond lui-même (28/02/2023) qu'il ne s'oppose à aucun usage. Voir la note 1. — consulté le 12/12/2026, [archive](https://web.archive.org/web/20261128195703/https://opengameart.org/content/grunts-male-death-and-pain) | — | CC0 | Non |
| `assets/audio/voice/death_05..06` | OpenGameArt, [Male dead voice](https://opengameart.org/content/male-dead-voice) par mieki256 Doute : auteur de l'enregistrement non précisé (voir la note 2). — consulté le 12/12/2026, [archive](https://web.archive.org/web/20260224075059/https://opengameart.org/content/male-dead-voice) | — | CC0 | Non |
| `assets/audio/voice/breath_*` | OpenGameArt, [Breathing Tired](https://opengameart.org/content/breathing-tired) par mikeask (découpé en trois souffles) Doute : auteur de l'enregistrement non précisé (voir la note 3). — consulté le 12/12/2026, [archive](https://web.archive.org/web/20261007155720/https://opengameart.org/content/breathing-tired) | — | CC0 | Non |
| `assets/audio/ranged/*` (arc, flèche, arbalète : tension, lâcher, sifflement, impacts, remontage) | Synthétisés par `tools/synthesize_ranged_audio.py` (bruit filtré et sinusoïdes, graines fixes) — créés le 13/12/2026, aucune source extérieure | — | Création du projet (provisoire, remplaçable par des enregistrements CC0) | Non |
| `assets/textures/weapons/{yew,walnut,ash,oak,paint_base,horn,steel,iron,leather_dark,leather_tan,linen}_{albedo,normal,orm}.jpg` | ambientCG 1K-JPG : [Wood081](https://ambientcg.com/view?id=Wood081) (if), [Wood063](https://ambientcg.com/view?id=Wood063) (noyer), [Wood090A](https://ambientcg.com/view?id=Wood090A) (frêne, et corne par étalonnage), [Wood049](https://ambientcg.com/view?id=Wood049) (chêne), [Wood094](https://ambientcg.com/view?id=Wood094) (fond des boucliers peints), [Metal054A](https://ambientcg.com/view?id=Metal054A) (acier), [Metal038](https://ambientcg.com/view?id=Metal038) (fer), [Leather028](https://ambientcg.com/view?id=Leather028) (cuir sombre), [Leather029](https://ambientcg.com/view?id=Leather029) (cuir clair), [Fabric032](https://ambientcg.com/view?id=Fabric032) (lin). Téléchargés par `tools/fetch_weapon_textures.py` (SHA-256 imposé, sources brutes dans `scratchpad/raw_assets/weapons/`, hors dépôt), recadrés et packés (ORM) par `tools/prepare_weapon_textures.py` | — | CC0 | Non |
| `assets/textures/weapons/blazon_atlas.png`, `feather.png` | Dessinés par code dans `tools/prepare_weapon_textures.py` (huit meubles d'écu en masque blanc ; une plume d'oie) | — | Propriété du projet | Non |
| `assets/models/weapons/*/*.glb`, `*_lod*.res`, `*.tscn`, `materials/*.tres`, `weapons_catalog.json` | Armes réalistes modélisées par script (épée d'armes, épée longue, écu, rondache, pavois, arc long, arbalète, cranequin, flèches, carreau, sac à flèches, masse, hache, lance, hallebarde) : `tools/blender/wl_*.py` (Blender 4.3, sans aucun asset tiers) puis `tools/build_weapon_scenes.gd` ; reproductibles à l'octet (`tools/build_weapons.sh`) | — | Propriété du projet | Non |

### Notes sur les sons (consultation du 12/12/2026)

Copies locales du texte de licence de chaque page (hors dépôt) : `scratchpad/raw_assets/licenses/*.license.txt`, avec la page entière en `.html` et le lien d'archive en `.archive.txt`. Les liens d'archive sont des captures **existantes** de web.archive.org (aucune capture demandée).

1. **thebardofblasphemy, « grunts of male death and pain »** : CC0 sur la page aujourd'hui. Des commentaires de 2023 (utilisateur Umplix) affirment que le fichier est sous GPL, ce que l'auteur ne confirme pas : il répond le même jour qu'il ne se soucie pas de l'usage qu'on en fait, et la page dit « You have my blessing to do whatever you want ». On retient CC0 ; si l'auteur changeait d'avis, le remplacement touche `pain_04..06` et `death_01..04`.
2. **mieki256, « Male dead voice »** : CC0 affiché, mais la page ne dit pas qui a prêté sa voix ni si l'enregistrement est de l'auteur. Risque jugé faible ; fichiers concernés : `death_05..06`.
3. **mikeask, « Breathing Tired »** : CC0 affiché, enregistrement de « some person » sans autre précision. Même risque ; fichiers concernés : `breath_01..03` (recoupés et débruités).
4. **qubodup, « 12 wet towel »** : CC0 depuis le 24/08/2024 ; le `.txt` de l'archive dit encore MIT/zlib/BSD (toutes compatibles avec un usage commercial). **« 15 vocal male strain »** : CC0 depuis le 30/08/2024. Les captures d'archive citées contiennent ces mentions.
5. **HaelDB, « Male Grunt/Yelling »** : double licence OGA-BY 3.0 / CC0, on retient CC0.

## Code tiers adapté

| Fichier(s) | Source | Licence |
|---|---|---|
| `game/world/vegetation/grass/grass_field.gd`, `grass_process.gdshader` | Dérivés de l'exemple de particules de Terrain3D 1.1.0 (`terrain_3D_particles.gd`, `particles.gdshader`) | MIT — notice conservée en tête des fichiers |
| `game/world/navigation/nav_chunk_baker.gd` (fonction `_clean`) | Adapté du baker de navmesh de Terrain3D 1.1.0 (`addons/terrain_3d/menu/baker.gd`) | MIT — notice en tête du fichier |

## Compétences d'agent (`.claude/skills/`)

| Dossier | Source | Licence |
|---|---|---|
| `.claude/skills/dream-loop/` | [achimala/dream-loop](https://github.com/achimala/dream-loop), commit `9bddb901` (outil de développement, pas livré avec le jeu) | MIT (`.claude/skills/dream-loop/LICENSE`) |
| `.claude/skills/` sauf `cross-review/`, `dream-loop/` et `godot-gdscript-patterns/` | [gamedev-skills/awesome-gamedev-agent-skills](https://github.com/gamedev-skills/awesome-gamedev-agent-skills) (outils de développement, pas livrés avec le jeu) | Apache-2.0 (`.claude/skills/LICENSE-awesome-gamedev-agent-skills`, notice dans `.claude/skills/NOTICE-awesome-gamedev-agent-skills`) |
| `.claude/skills/godot-gdscript-patterns/` | [wshobson/agents](https://github.com/wshobson/agents), `plugins/game-development/skills/godot-gdscript-patterns` (outil de développement, pas livré avec le jeu) | MIT (`.claude/skills/godot-gdscript-patterns/LICENSE`) |
| `.claude/skills/cross-review/` | Écrit pour ce projet | Celle du projet |

## Plugins tiers (`addons/`)

| Plugin | Version | Source | Licence |
|---|---|---|---|
| Terrain3D | 1.1.0 | https://github.com/TokisanGames/Terrain3D | MIT (`addons/terrain_3d/LICENSE.txt`) |
| LimboAI | 1.8.1 (GDExtension, API 4.6+) | https://github.com/limbonaut/limboai | MIT (`addons/limboai/LICENSE.md`) |
| EffekseerForGodot4 | 1.80.7 | https://github.com/effekseer/EffekseerForGodot4 | MIT (`addons/effekseer/LICENSE`) |
