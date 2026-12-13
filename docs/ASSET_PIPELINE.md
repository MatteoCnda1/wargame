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
  - **Quaternius**, *Universal Animation Library* 1 et 2 (CC0) : **retenues en phase 2** (voir la liste ci-dessous).
  - **Mixamo** : gratuit avec un compte Adobe, libre de droits, mais en simple maintenance. On récupère ce qu'il faut tôt.
  - **Animation faite main dans Blender** pour les attaques spécifiques.
- **Retargeting réalisé en phase 2** : le mannequin provisoire et les animations des deux bibliothèques Quaternius sont rattachés au profil `SkeletonProfileHumanoid` de Godot par une `BoneMap` (un squelette `GeneralSkeleton`, des pistes `%GeneralSkeleton:<Os du profil>`). Un nouveau squelette (Mixamo, soldat MPFB2 de la phase 4) n'a besoin que de sa propre `BoneMap` et des mêmes options d'import : ses animations joueront sur le même profil, et celles de la bibliothèque joueront sur lui.
- **Commandes** (depuis le dossier du projet, voir `tools/`) :
  1. `python3 -I tools/fetch_animation_assets.py <dossier_temporaire>` : télécharge les deux archives CC0 (miroir OpenGameArt), **vérifie leur SHA-256** (épinglé dans le script), les extrait sans suivre de chemin suspect, puis **copie elle-même** `ual1.glb`, `ual2.glb` dans `assets/animations/source/` et `mannequin.glb` dans `assets/models/characters/mannequin/` (le mannequin est celui de la bibliothèque 2, sans ses animations à l'import).
  2. `assets/animations/source/` est **hors dépôt** (`.gitignore`) : les sources brutes se retéléchargent à volonté. Restent dans Git (LFS) : `mannequin.glb` et `humanoid_v1.res`, qui suffisent à jouer le jeu. L'historique ancien contient encore les deux `.glb` bruts ; les purger (réécriture d'historique) est une décision du propriétaire du dépôt.
  3. `godot --headless --path . --import`, puis `godot --headless --path . --script res://tools/setup_mannequin_import.gd` (écrit les `BoneMap` et les options d'import), puis `godot --headless --path . --import` de nouveau.
  4. `godot --headless --path . --script res://tools/build_animation_library.gd` : assemble `assets/animations/humanoid_v1.res` (découpe, enchaînement de clips, suppression du mouvement du `Root`). Le tableau `CLIPS` du script est la liste ci-dessous.
  5. Aperçu d'un clip, sans fenêtre : `tools/render_offscreen.sh run res://tools/preview/anim_sheet.tscn 20 -- --clips u1:Walk,v1:attack_light_1 --out <dossier>`.
- **Liste des animations V1 (figée le 12/12/2026)**. Source : Quaternius, *Universal Animation Library* 1 (**UAL1**) et 2 (**UAL2**), versions *Standard*, licence **CC0** (vérifiée dans `License.txt` des archives et sur les pages quaternius.com / OpenGameArt). Les noms de clips ci-dessous sont ceux de `humanoid_v1.res`. **Couverte** = la source fait ce qu'on veut ; **approchée** = on prend la plus proche, avec le repli indiqué ; **manquante** = rien de convenable, solution notée.

| Catégorie | Animation (clip) | Source (fichier, clip, licence) | État et repli |
|---|---|---|---|
| Locomotion | Repos (`idle`, `idle_armed`) | UAL1 `Idle_Loop`, `Sword_Idle` (CC0) | Couverte. Le repos armé est la garde de combat. |
| Locomotion | Marche, 8 directions (`walk`) | UAL1 `Walk_Loop` (CC0) | **Approchée** : seule la marche avant existe. Arrière = clip joué à l'envers. Côtés et diagonales = marche avant avec torsion du bassin (`StrafeTwistModifier`) et blend space 2D. Manquantes : vrais pas chassés. Solution : Mixamo ou Blender en phase 4. |
| Locomotion | Course, 8 directions (`run`) | UAL1 `Jog_Fwd_Loop` (CC0) | **Approchée**, même repli que la marche. |
| Locomotion | Sprint (`sprint`) | UAL1 `Sprint_Loop` (CC0) | Couverte (avant seulement ; torsion du bassin pour les côtés). |
| Locomotion | Accroupi : repos, marche (`crouch_idle`, `crouch_walk`) | UAL1 `Crouch_Idle_Loop`, `Crouch_Fwd_Loop` (CC0) | Couverte pour l'avant ; autres directions par torsion du bassin. |
| Locomotion | Saut : départ, chute, réception (`jump_start`, `jump_fall`, `jump_land`) | UAL1 `Jump_Start` (tranche 0,10 à 0,55 s), `Jump_Loop`, `Jump_Land` (CC0) | Couverte. |
| Épée et bouclier | Attaque légère 1, 2, 3 (`attack_light_1..3`) | UAL2 `Sword_Regular_A` + `A_Rec`, `Sword_Regular_B` + `B_Rec`, `Sword_Regular_C` (CC0) | Couverte. Mouvements amples d'arts martiaux, épée en main ; la durée vient de l'arme (voir TECH §5.2). |
| Épée et bouclier | Attaque lourde : charge, maintien, frappe (`attack_heavy`) | UAL1 `Sword_Attack` (CC0) | **Approchée** : un seul clip, découpé en temps (charge 0 à 0,30 s, maintien = pose figée à 0,30 s, frappe 0,30 à 1,53 s). Pas de maintien animé (tremblement). |
| Épée et bouclier | Blocage : entrée, maintien, impact (`block_enter`, `block_hold`, `block_impact`) | UAL2 `Sword_Block` (0 à 0,40 s ; 0,25 à 0,80 s), `Idle_Shield_Loop` (CC0) | **Approchée** : l'impact est un tressaillement du clip d'entrée, pas un clip propre. |
| Épée et bouclier | Esquive, 4 directions (`dodge_roll`) | UAL1 `Roll` (CC0) | **Approchée** : une seule roulade, tournée vers la direction voulue. `Sword_Dash_RM` et `Shield_Dash_RM` (UAL2) existent mais ne servent pas. Manquants : pas de côté et saut arrière. |
| Épée et bouclier | Coup de bouclier (`shield_bash`) | UAL2 `Shield_OneShot` (CC0) | Couverte. Prête dans l'`AnimationTree`, mais aucune commande ne la déclenche encore (compétence de l'épéiste, phase 5). |
| Arc | Encocher, bander, maintenir, tirer | — | **Manquante** (phase 5). Ni UAL1 ni UAL2 n'ont d'animation d'arc. Solution : Mixamo (arc) ou Blender (Rigify). |
| Arbalète | Viser, tirer, recharger | UAL1 `Pistol_Aim_Neutral/Up/Down`, `Pistol_Shoot`, `Pistol_Reload` (CC0) | **Approchée**, non importée en phase 2 : les clips pistolet servent de base provisoire. Solution : Mixamo (phase 5). |
| Réactions | Touché devant (`hit_front`), à la tête (`hit_head`) | UAL1 `Hit_Chest`, `Hit_Head` (CC0) | Couverte. |
| Réactions | Touché derrière (`hit_back`) | UAL2 `Hit_Knockback` (0 à 0,22 s) (CC0) | **Approchée** : début du clip de projection (le corps se plie en avant). |
| Réactions | Touché sur les côtés | UAL1 `Hit_Head` (CC0) | **Approchée** : même clip pour la gauche et la droite. Manquants : vrais clips latéraux. |
| Réactions | Étourdi (`stunned`) | UAL2 `Idle_Shield_Break` (CC0) | **Approchée** : titube bouclier en avant. |
| Réactions | Morts (`death_*`, 9 clips dont 4 miroirs), puis ragdoll | Composés par `tools/death_clips.gd` (FK/IK sur le repos de UAL1) | Couverte : le clip de la variante choisie joue jusqu'à son `ragdoll_at`, puis `start_ragdoll` (voir TECH §5.2, `death_profile.tres`). |
| Divers | Ramasser (`pickup`) | UAL1 `PickUp_Table` (CC0) | Couverte (importée, pas encore utilisée). |
| Divers | Ouvrir un coffre (`chest_open`) | UAL2 `Chest_Open` (CC0) | Couverte (importée, pas encore utilisée). |
| Divers | Geste d'ordre (`order_call`) | UAL2 `Idle_Rail_Call` (CC0) | **Approchée** : un seul geste d'appel. **Manquants** : en avant, halte, repli. |
| Divers | Cri de ralliement | — | **Manquante** : solution provisoire, `order_call`. |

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

- **Formats** : `.wav` mono 16 bits (44,1 kHz) pour tous les effets courts. **Pas d'Ogg pour un effet joué souvent** : démarrer une lecture Ogg Vorbis coûte environ 300 µs de CPU dans Godot (mesuré), contre moins de 1 µs pour un WAV, et 150 soldats lancent plusieurs sons par tick. `.ogg` seulement pour la musique et les ambiances longues.
- **Licences admises** : CC0 de préférence, CC-BY avec attribution exacte dans `assets/LICENSES.md`. **Refusés** : toute licence NC, le payant, une licence floue (« libre d'usage » sans texte). Sur Freesound, on vérifie la licence **de chaque fichier** et on évite le téléchargement qui demande un compte ; sur OpenGameArt, une page à double licence (par exemple OGA-BY ou CC0) est utilisée sous CC0.

- **Placeholders** dès la phase 2, vraie passe audio en phase 6.

### 6.1 Sons provisoires du combat (phase 2)

Les sons de `assets/audio/` sont produits par script, jamais à la main :

1. `python3 -I tools/fetch_audio_assets.py scratchpad/raw_assets` : télécharge les archives sources (Kenney *Impact Sounds* et *RPG Audio*, huit packs OpenGameArt), vérifie leur SHA-256 et les range dans `scratchpad/raw_assets/audio/<source>/`. Une somme qui change arrête le script : la source a bougé, il faut relire sa licence avant de mettre à jour la somme. Requêtes avec le User-Agent `asset-fetch/1.0`, sans donnée personnelle. Il faut `7z` pour les archives `.7z`.
2. `python3 -I tools/prepare_audio_assets.py scratchpad/raw_assets` : applique la table de recettes (`build_recipes()`), c'est-à-dire pour chaque son final une ou plusieurs couches (fichier source, gain, retard, vitesse, découpe en secondes), puis :
   - **par couche, avant le mixage** : coupe le silence ou le souffle d'avant l'attaque (sous −40 dB de la crête de la couche, 4 ms de pré-roll), pour qu'une couche tombe là où la recette la place (les parades `block_metal` frappaient 110 à 170 ms trop tard à cause du silence de tête des sources) ; une couche peut aussi avoir des fondus sur ses bords de découpe et une **réduction de bruit spectrale** mesurée sur une partie « bruit seul » du même fichier (les souffles : la source est à −23 dBFS avec un sifflement à −46 dB, le souffle n'est que 8 à 13 dB au-dessus) ;
   - après le mixage : filtre passe-haut à 70 Hz, coupe le silence, fondu d'entrée de 3 ms et de sortie de 20 ms ;
   - **normalise** : tous les fichiers à **−20 LUFS** (puissance pondérée K sur la partie active du son, à ±0 près), sauf si la crête vraie dépasserait −1 dBFS : la crête gagne (**11 fichiers** sortent plus bas, entre −20 et −24 LUFS : les six `step/earth_*`, deux `rustle_cloth`, `plate_pierce_01`, `fall_plate_01` et `land_02` ; le script les marque « peak-limited ») ;
   - pour les souffles, affiche l'écart entre le souffle et le sifflement résiduel (31 à 38 dB) ;
   - écrit un WAV mono 16 bits à 44,1 kHz par son, et supprime les fichiers qu'aucune recette ne produit plus.
3. `python3 -I tools/build_sound_set.py` : met à jour `game/data/audio/infantry_sounds.tres` (le `UnitSoundSet`) à partir des fichiers présents : un rôle par préfixe de nom. Il ne réécrit **que les listes de fichiers** : volume, portée, priorité, taille et dispersion de hauteur de chaque rôle déjà dans le `.tres`, et toutes les autres propriétés du set, sont conservés, donc un réglage fait à l'oreille survit à une reconstruction. Les tables du script ne donnent que les valeurs de départ d'un rôle nouveau.
4. `godot --headless --path . --import`. **Format importé** : les WAV sont des sources 16 bits PCM, mais Godot les importe en **QOA** (`compress/mode=2`, le réglage par défaut de l'importeur `wav` ; les 119 fichiers sont dans ce cas), pas en PCM. Le coût de démarrage d'un son reste inférieur à celui d'un Ogg, et le décodage se fait sur le fil audio.

**Ajouter un son** :
1. Ajouter la source à `SOURCES` dans `fetch_audio_assets.py` (URL, SHA-256) et vérifier sa licence **page par page** ; une ligne dans `assets/LICENSES.md` (auteur, URL, licence, fichiers concernés, attribution exacte si CC-BY).
2. Ajouter une recette dans `prepare_audio_assets.py`. Le nom `catégorie/rôle_NN` décide du rôle : par exemple `impact/mail_slash_04` rejoint les coups de lame sur mailles.
3. Relancer les étapes 2 à 4, puis les tests (`test_phase2_audio.gd` vérifie que chaque fichier de `assets/audio/` est utilisé et que chaque son du `.tres` se charge).
4. Un **nouveau rôle** (un nouveau type de son) demande en plus un champ dans `UnitSoundSet` et la table `SIMPLE` de `build_sound_set.py` (valeurs de départ : niveau, portée, priorité).
5. Les matériaux d'une armure ou d'un bouclier se déclarent dans leur `.tres` (`ArmorData.material`, `ShieldData.material`), pas dans le set de sons.

**Scène sonore** : `tools/sound_scene/sound_scene.tscn` joue un duel scripté dans la vraie simulation avec une foule autour, et `SOUND_SCENE_RECORD=<fichier.wav> godot --headless --audio-driver Dummy --path . res://tools/sound_scene/sound_scene.tscn` en enregistre le mixage du Master (42 s en temps réel, rien ne sort sur les haut-parleurs). À refaire après chaque réglage de niveaux, de priorités ou de ducking.

Les niveaux relatifs entre rôles (un pas plus discret qu'un impact, un souffle plus doux qu'un cri) sont dans le `.tres`, pas dans les fichiers : on règle l'équilibre sans toucher aux WAV.

**Limite connue** : les voix n'ont pas été étiquetées à l'oreille. Le rôle de chaque cri (effort, saut, douleur, mort) vient de la description des packs et de la durée et du timbre mesurés. À réécouter et à réaffecter dans `build_recipes()` si un son tombe dans le mauvais rôle.

## 7. Registre des licences (`assets/LICENSES.md`)

Une ligne par asset ou par lot :

| Fichier(s) | Source / outil | Modèle IA (le cas échéant) | Licence | Attribution requise |
|---|---|---|---|---|
| `assets/textures/ground/mud_01/*` | ambientCG | — | CC0 | Non |
| `assets/models/weapons/sword_01.glb` | Forge → TRELLIS.2 → Blender | SDXL (nom du checkpoint), TRELLIS.2 | Selon le checkpoint ; MIT | Non |
