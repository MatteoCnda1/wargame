# Wargame — Pipeline d'assets

> Version 0.1 — 11/12/2026. Règle de base : **aucun asset payant**. Tout est généré par IA ou récupéré sous licence libre, et **chaque asset est inscrit dans `assets/LICENSES.md`**. Le jeu est pour un usage perso, mais ce registre évite de tout refaire si un jour on le publie.

## 1. Rôle des machines

| Machine | Rôle |
|---|---|
| **PC maison, Windows, RTX 4070 Super 16 Go** | Toute la génération IA (Forge, ComfyUI, TRELLIS.2) et les gros bakes Blender. Réveillé à distance (Wake-on-LAN) ; les tâches s'y lancent à distance (à mettre en place en phase 4). |
| **Portable, RTX 2050 4 Go** (machine de dev actuelle) | Godot, Blender pour les retouches légères. **Aucune génération IA**, la VRAM est insuffisante. |

- **Assets finaux** : dans le dépôt, via Git LFS.
- **Sources brutes** (générations, essais, fichiers `.blend` de travail) : hors du dépôt, dans un dossier `wargame-raw/` synchronisé entre les deux machines (par exemple avec Syncthing, gratuit).

## 2. Textures et matériaux

### 2.1 D'où viennent les textures

1. **D'abord les scans CC0** pour tout ce qui est naturel ou classique : herbe, terre, boue, roche, sable, bois, pierre, enduit, métal rouillé. Sources : Poly Haven et ambientCG. Ce sont déjà des matériaux PBR complets, plus réalistes que ce que l'IA produit aujourd'hui.
2. **Ensuite l'IA**, pour ce qui n'existe pas en scan : tissus héraldiques, blasons, bannières, tabards, cuirs travaillés, motifs, décals (sang, boue, usure), concept art.

### 2.2 Générer avec Forge

- **Outil** : Stable Diffusion WebUI Forge (c'est ce qu'on suppose derrière « ForgeUI », à confirmer). Le dépôt d'origine (`lllyasviel/stable-diffusion-webui-forge`) n'est plus maintenu depuis 07/2025 : on utilise le fork maintenu `Haoming02/sd-webui-forge-classic`.
- **Modèles** :
  - SDXL et ses dérivés photoréalistes. Vérifier la licence de chaque checkpoint.
  - FLUX.1-schnell (licence Apache 2.0).
  - FLUX.1-dev est sous **licence non commerciale** : utilisable pour un jeu perso, à noter dans le registre.
- **Textures répétables** : activer l'option de tiling, puis vérifier les raccords en répétant la texture 3 × 3.

### 2.3 Passer de l'image au matériau PBR

Une image générée n'est qu'une couleur de base. Il faut produire les autres maps (relief, rugosité, hauteur, occlusion) :

| Outil | Ce qu'il fait |
|---|---|
| **CHORD** (Ubisoft, modèle ouvert, dans ComfyUI) | Déduit les maps relief, hauteur, rugosité et métallique d'une texture générée |
| **Material Maker** (gratuit, fait avec Godot) | Calcule relief, occlusion et rugosité à partir d'une map de hauteur ; sert aussi aux matériaux 100 % procéduraux |

### 2.4 Formats pour Godot et Terrain3D

- **Cartes de relief** au format OpenGL (Y+), la convention de Godot.
- **Terrain3D** attend des textures « empaquetées » : couleur + hauteur dans le canal alpha, et relief + rugosité dans le canal alpha. On utilise l'outil *Pack Textures* fourni dans le menu Terrain3D.
- **Résolutions** :

| Usage | Résolution |
|---|---|
| Terrain, armures, personnages | 2K |
| Props, armes | 1K |
| Cas exceptionnels | 4K |

## 3. Modèles 3D

### 3.1 Personnages

- **Base humaine réaliste unique** : **MPFB2**, le plugin MakeHuman pour Blender (gratuit). On l'utilise pour tous les soldats : même squelette, donc animations partagées. Des variations du visage et du corps évitent l'effet clones.
- **Licence MakeHuman** : le logiciel est sous licence libre (AGPL pour l'application, GPL pour MPFB2), mais les modèles qu'il exporte sont **CC0** : on peut les mettre dans le jeu sans contrainte. L'application MakeHuman seule (export FBX/glTF) convient aussi si MPFB2 pose problème. **Attention aux assets de la communauté** (vêtements, peaux, cheveux) : leur licence varie (CC0, CC-BY, parfois non commerciale). On ne garde que CC0 et CC-BY, et chacun a sa ligne dans `assets/LICENSES.md`.
- **Vêtements et armures** : concept dans Forge → modèle 3D par TRELLIS.2 → ajustement sur le corps dans Blender (shrinkwrap, transfert des poids de peau). **C'est l'étape la plus longue du pipeline**, à rôder en phase 4 sur un seul soldat avant de produire en série.
- **Variantes par armée** : la couleur du tabard et du bouclier et le blason sont des paramètres de matériau, pas des modèles différents.

### 3.2 Armes, boucliers, props, bâtiments : de l'image au jeu

| Étape | Où | Quoi |
|---|---|---|
| 1. Concept | Forge | Une image de l'objet : fond neutre, vue de 3/4, éclairage plat, objet entier dans le cadre |
| 2. Génération 3D | **TRELLIS.2** (Microsoft, licence MIT) | Image → maillage texturé (.glb) |
| 3. Nettoyage | Blender | Échelle réelle (1 unité = 1 m), origine au bon endroit, réduction des polygones ou retopologie, dépliage UV propre, bake des textures PBR |
| 4. Collision | Blender | Forme de collision simplifiée, avec les suffixes d'import Godot `-col` ou `-colonly` |
| 5. Export | Blender | glTF 2.0 (`.glb`) dans `assets/models/<catégorie>/<nom>/` |
| 6. Import | Godot | LOD automatiques, matériaux vérifiés, objet placé dans une scène de test |
| 7. Registre | `assets/LICENSES.md` | Une ligne : source, outil, modèle IA, licence |

**À vérifier en phase 4** :

- TRELLIS.2 tourne-t-il dans 16 Go de VRAM ? Les sources parlent de 16 à 24 Go.
- Quelle est la licence de l'outil de détourage utilisé par son script ? La licence MIT couvre le modèle 3D, pas forcément chaque dépendance.

**Exclu : Hunyuan3D** (Tencent). Sa licence ne s'applique pas dans l'Union européenne.

### 3.3 Budgets de polygones

| Asset | Triangles (LOD0) | Textures |
|---|---|---|
| Soldat complet (corps + armure) | 20 à 30k | 2K |
| Arme | 2 à 5k | 1K |
| Bouclier | 2 à 4k | 1K, blason en paramètre |
| Pièce de fortification modulaire | 1 à 5k | 1 à 2K, matériaux partagés |
| Prop de décor | 0,5 à 3k | 1K ou matériaux partagés |

### 3.4 Blender

Blender 4.3.2 est installé sur le portable. Le skill `cc-blender-skill`, qui permet à Claude de piloter Blender, vise Blender 5.x : il faudra mettre Blender à jour avant de l'utiliser (phase 4).

### 3.5 Rendus de qualité : la boucle dream-loop

Le skill [dream-loop](https://github.com/achimala/dream-loop) (MIT) est installé dans `.claude/skills/dream-loop/`.

**Le principe** :
1. Un modèle d'image produit une « capture cible » : une vraie capture du jeu, améliorée, et pas un concept art.
2. Des agents modifient la scène (éclairage, matériaux, assets, shaders) pour s'en rapprocher.
3. Une nouvelle capture hors écran est comparée à la cible, et la boucle recommence.

**Adaptations au projet** :
- **Capture cible** : générée par **Forge** sur le PC maison, en img2img à partir d'une capture de `tools/render_offscreen.sh`. Ainsi la cible améliore la scène existante au lieu d'en inventer une autre. L'utilisateur peut aussi fournir lui-même l'image cible.
- **Modèles 3D** : le skill passe par fal.ai, qui est payant, ce qui est exclu. On utilise **TRELLIS.2 en local** à la place, en suivant le même découpage : une image de l'objet isolé, extraite de la cible, puis la conversion image → 3D.
- **Organisation** : la session principale (Opus ou Sonnet) orchestre, et des sous-agents Fable font les passes. Le skill déconseille de prendre un très gros modèle comme orchestrateur.
- **Contraintes** : headless uniquement, et la performance est vérifiée au bench à chaque passe. Une passe qui fait perdre le budget de la RTX 2050 en réglages bas est refusée.
- **Prérequis** : Forge accessible à distance sur le PC maison (Wake-on-LAN), à mettre en place avant la première boucle.

### 3.6 Végétation basse (fougères, buissons, souches, branches mortes)

Cinq modèles CC0 de Poly Haven (`fern_02`, `shrub_02`, `tree_stump_01`, `dry_branches_medium_01`, `dead_quiver_branch_01`), préparés par script. Les sources brutes restent dans `scratchpad/raw_assets` (ignoré par Git, avec un `.gdignore` pour que Godot ne l'importe pas). Ordre des commandes, depuis le dossier du projet :

1. `python3 -I tools/fetch_assets.py scratchpad/raw_assets` : télécharge les sources.
2. `python3 -I tools/prepare_vegetation_assets.py` : copie les textures sous `<asset>_albedo|normal|orm.jpg` et écrit leurs réglages d'import (compression VRAM).
3. `godot --headless --path . --import`
4. `godot --headless --path . --script res://tools/extract_low_vegetation.gd` : une scène par variante, trois LODs, un matériau par asset dans `assets/models/vegetation/materials/`.
5. `godot --headless --path . --import`, puis reconstruction de la carte avec `tools/build_map.gd`.

**Piège Terrain3D** : l'instancier ignore la transformation des nœuds `<Nom>LODn` et dessine le maillage à l'origine de l'instance. Le pivot (au sol, centré) et la rotation propre à chaque asset sont donc appliqués aux sommets, et tous les nœuds restent à l'identité (le test `test_low_vegetation_pivot_baked` le vérifie).

## 4. Squelette et animations

- **Un seul squelette humanoïde**, celui de MPFB2. Le **retargeting de Godot** (profil humanoïde à l'import) permet de mélanger des animations venues de sources différentes.
- **Rigging automatique : [UniRig](https://github.com/VAST-AI-Research/UniRig)** (MIT, SIGGRAPH 2025 ; son successeur annoncé est SkinTokens).
  - **Usage** : il pose un squelette et les poids de peau sur un modèle qui n'en a pas, comme les modèles TRELLIS.2 (armures et créatures éventuelles), les props articulés ou les personnages hors MPFB2.
  - **Pour les soldats MPFB2**, le squelette d'origine reste la référence. UniRig sert alors à transférer ou corriger les poids des vêtements et armures générés.
  - **Machine** : il tourne sur le PC maison (Python 3.11, PyTorch, GPU).
  - **Licence des poids** pré-entraînés (Hugging Face `VAST-AI/UniRig`) : à vérifier avant le premier usage.
- **Sources gratuites** :
  - **Quaternius**, *Universal Animation Library* (CC0).
  - **Mixamo** : gratuit avec un compte Adobe, libre de droits, mais en simple maintenance. On récupère ce qu'il faut tôt.
  - **Animation faite main dans Blender** pour les attaques spécifiques.
- **Liste des animations V1**, à figer en phase 2 :

| Catégorie | Animations |
|---|---|
| Locomotion | Repos, marche dans 8 directions, course, sprint, accroupi (repos et marche), saut (départ, chute, réception) |
| Épée et bouclier | 3 attaques légères enchaînées, attaque lourde (charge puis frappe), blocage (entrée, maintien, impact), esquive dans 4 directions, coup de bouclier |
| Arc | Encocher, bander, maintenir, tirer |
| Arbalète | Viser, tirer, recharger |
| Réactions | Touché (avant, arrière, côtés), étourdi, mort (ensuite le ragdoll prend le relais) |
| Divers | Ramasser, ouvrir un coffre, gestes d'ordre (en avant, halte, repli), cri de ralliement |

## 5. Effets visuels (Effekseer)

- Les effets se créent dans l'**éditeur Effekseer** (version 1.80.7, assortie au plugin ; il existe une version Linux), puis s'exportent en `.efkefc` dans `assets/vfx/`.
- **Effets V1** : étincelles métal sur métal, éclats de bois, sang (impact et gouttes), poussière de pas et de chute, traînée de flèche, fumée de coffre piégé.
- Le skill `effekseer-vfx` (petit projet) sera relu avant installation, en phase 5.
- **Solution de repli** si le plugin pose problème : `GPUParticles3D` de Godot.

## 6. Audio

| Source | Licence | Usage |
|---|---|---|
| Freesound | CC0 ou CC-BY (attribution). **Éviter CC-BY-NC.** | Effets sonores et ambiances |
| Sonniss, *GameAudioGDC Bundle* (gratuit, chaque année) | Libre de droits | Gros volume d'effets sonores de qualité pro |
| OpenGameArt | CC0 ou CC-BY | Musiques et effets |

- **Formats** : `.wav` pour les effets courts, `.ogg` pour la musique et les ambiances.
- **Placeholders** dès la phase 2, vraie passe audio en phase 6.

## 7. Registre des licences (`assets/LICENSES.md`)

Une ligne par asset ou par lot :

| Fichier(s) | Source / outil | Modèle IA (le cas échéant) | Licence | Attribution requise |
|---|---|---|---|---|
| `assets/textures/ground/mud_01/*` | ambientCG | — | CC0 | Non |
| `assets/models/weapons/sword_01.glb` | Forge → TRELLIS.2 → Blender | SDXL (nom du checkpoint), TRELLIS.2 | Selon le checkpoint ; MIT | Non |
