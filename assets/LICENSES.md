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
| `maps/battle_01/terrain/*`, `maps/battle_01/generated/*` | Générés par `tools/build_map.gd` depuis `battle_01_layout.tres` | — | Propriété du projet | Non |

## Plugins tiers (`addons/`)

| Plugin | Version | Source | Licence |
|---|---|---|---|
| Terrain3D | 1.1.0 | https://github.com/TokisanGames/Terrain3D | MIT (`addons/terrain_3d/LICENSE.txt`) |
| LimboAI | 1.8.1 (GDExtension, API 4.6+) | https://github.com/limbonaut/limboai | MIT (`addons/limboai/LICENSE.md`) |
| EffekseerForGodot4 | 1.80.7 | https://github.com/effekseer/EffekseerForGodot4 | MIT (`addons/effekseer/LICENSE`) |
