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
