# Castle Reconquest — Pipeline d'assets

> Version 0.1 — 11/12/2026. Règle de base : **aucun asset acheté**. Tout est généré par IA ou récupéré sous licence libre ; un outil de génération sous abonnement payé par le développeur est permis si ses conditions lui laissent les droits sur ce qu'il génère (**Tripo depuis le 17/12/2026**, voir §3.8), et **chaque asset est inscrit dans `assets/LICENSES.md`**. Le jeu est pour un usage perso, mais ce registre évite de tout refaire si un jour on le publie. **Licences non commerciales (NC) permises depuis le 16/12/2026**, audio compris (le jeu n'est pas vendu) : chaque asset NC est marqué « NC » dans le registre, pour être remplacé si le jeu était un jour vendu.

## 1. Rôle des machines

| Machine | Rôle |
|---|---|
| **PC maison, Windows, RTX 4070 Super 12 Go** | Toute la génération IA (Forge, ComfyUI, TRELLIS.2) et les gros bakes Blender. Réveillé à distance (Wake-on-LAN) ; les tâches s'y lancent à distance (à mettre en place en phase 4). |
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
- **Licence MakeHuman** : le logiciel est sous licence libre (AGPL pour l'application, GPL pour MPFB2), mais les modèles qu'il exporte sont **CC0** : on peut les mettre dans le jeu sans contrainte. L'application MakeHuman seule (export FBX/glTF) convient aussi si MPFB2 pose problème. **Attention aux assets de la communauté** (vêtements, peaux, cheveux) : leur licence varie (CC0, CC-BY, parfois non commerciale). On préfère CC0 et CC-BY ; le NC est admis depuis le 16/12/2026, marqué « NC ». Chacun a sa ligne dans `assets/LICENSES.md`.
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

- TRELLIS.2 tourne-t-il dans 12 Go de VRAM ? Les sources parlent de 16 à 24 Go : sans doute pas sans réglages de mémoire (à vérifier en phase 4).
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

**Toujours en arrière-plan, jamais de fenêtre** : `-b --factory-startup --python-exit-code 1` (mode d'emploi court : compétence `.claude/skills/blender/SKILL.md`).

| Commande | Version | Installation | Rôle |
|---|---|---|---|
| `blender` | 4.3.2 | paquet du système (`/usr/bin/blender`) | **armes de la phase 2b** : il reproduit les `.glb` à l'octet (vérifié le 16/12/2026 : les seize armes sont identiques aux fichiers du dépôt) |
| `blender5` | **5.2.6 LTS** | `~/.local/opt/blender-5.2.6/`, lien `~/.local/bin/blender5` | tout le nouveau : MPFB2, armures, engins de siège, arbres |

**Blender 5.2.6.** C'est la LTS de la série 5 (sortie le 14/07/2026, supportée jusqu'en 07/2028 ; la 5.3 est la version courante de décembre 2026, la prochaine LTS serait la 5.5). Archive `blender-5.2.6-linux-x64.tar.xz`, SHA-256 `cb46b4a3f2cb033e4a1813d024ca5b184bd8738194e5aca8e6d313cd8a4cde4e` (identique à `blender-5.2.6.sha256` publié sur download.blender.org ; la somme vient du même serveur que l'archive, elle protège d'un fichier corrompu, pas d'un serveur piraté). Installation sans droits : `tar -xf` dans `~/.local/opt/`, renommer en `blender-5.2.6`, `ln -sfn ~/.local/opt/blender-5.2.6/blender ~/.local/bin/blender5`. Ne touche pas au paquet système.

**Quel Blender pour les armes (décision du développeur, 16/12/2026) : on garde la 4.3 pour les seize armes existantes, et la 5.2 pour tout le neuf.** `tools/build_weapons.sh` lit la variable `BLENDER` (défaut `blender`, la 4.3, qui reproduit les fichiers du dépôt). Mesure du 16/12/2026, les seize armes reconstruites avec la 5.2.6 (`BLENDER=blender5`, dans une copie jetable ; contrôle indépendant par un relecteur) :

- **identique** : sommets, indices, UV, **normales** (écart absolu 0, bit à bit), **couleurs de sommet cuites** (occlusion, usure, saleté : écart 0), les 33 cibles de forme (arc, arbalète), triangles par niveau, tailles, volumes, catalogue JSON ;
- **différent dans le `.glb`** : le champ `generator` (4.3.47 → 5.2.42), l'ordre des nœuds (même contenu ; les `-convcolonly` et les repères `Grip`, `TraceGuard`… changent de place), la rugosité par défaut des matériaux du glb (0,4 → 0,5, sans effet : le constructeur de scènes les remplace par les matériaux partagés), la taille du fichier (−32 à −104 octets), et `meshes[].weights` qui passe de `[0]` à `[1]` sur les six maillages de l'arc et de l'arbalète (sans effet dans Godot : tests `phase2b` et rendu identiques ; cause non cherchée) ;
- **côté Godot** : les `.res` des trois LOD sont **identiques**, les `.tscn` ne diffèrent que par l'ordre des enfants de `Collision` et des marqueurs, les tests `phase2b` passent (3 468 réussis, 0 échec), et le rendu de la rangée d'armes (mannequin, seize armes) est identique à l'œil et au pixel près : écart moyen 0,011 sur 255, 0,003 % des pixels au-delà de 8 (bruit du GPU et du JPEG) ;
- la 5.2 est reproductible avec elle-même (deux exécutions, mêmes octets).

**Règle.** Les armes du dépôt restent celles de la 4.3 : un changement de version ne se mélange pas dans un lot (un `.glb` régénéré à moitié par chaque version rendrait le diff illisible). Un nouveau modèle par script (engins de siège, armures) se fait avec `blender5`. Le jour où une arme passera en 5.2 : mettre `sk.value = 0.0` après `ob.shape_key_add` dans `wl_lib.make_object` (vers la ligne 585) pour garder `weights = [0]`, et reconstruire les seize d'un coup. `tools/blender/compare_glb.py <dossier A> <dossier B>` mesure ce qu'un changement de version a modifié (attributs, angle des normales par `atan2`, cibles de forme, `weights`, nœuds par nom, fichiers présents d'un seul côté ; code 2 si rien n'est comparé).

**MPFB2.** Extension « MPFB » 2.0.18 de extensions.blender.org (Blender ≥ 4.2), installée pour la 5.2 seulement :

1. `blender5 -b --offline-mode --factory-startup --command extension install-file -r user_default --enable add-on-mpfb-v2.0.18.zip` (archive SHA-256 `c075b3e9b94b8e5556a5f03f4653602d02ea306de08126e8f55ed6dee28a2dad`, celle de l'index de l'extension) ; elle se range dans `~/.config/blender/5.2/extensions/user_default/mpfb/`.
2. Pack d'assets système `makehuman_system_assets_cc0.zip` (280 Mo, SHA-256 `b542127a8e25547c7c29c19f2d1d2adb9a664c80396ecd694095dbc8028a0107`, calculée le 16/12/2026, MakeHuman ne publie pas de somme), décompressé dans `~/.config/blender/5.2/extensions/.user/user_default/mpfb/data/` (c'est ce que fait le bouton « install asset pack »). Contenu : 94 assets, tous marqués `CC0`, auteur « makehuman_system » (peaux, yeux, sourcils, cils, dents, langue, cheveux, vêtements d'exemple, proxys).
3. Script : `tools/blender/mpfb_body.py` (corps masculin adulte de 1,72 m par défaut (moyenne retenue par le développeur le 16/12/2026, environ ±6 cm d'un soldat à l'autre, tirés par graine : `--height`), squelette `game_engine`, hauteur exacte au millimètre (dichotomie sur le curseur, puis échelle résiduelle de moins de 0,5 %), peau, yeux, sourcils, cils, dents, langue ; export glTF). Il active l'extension avec `addon_utils.enable("bl_ext.user_default.mpfb", default_set=True, persistent=False)`.
4. Commande : `blender5 -b --factory-startup --python-exit-code 1 --python tools/blender/mpfb_body.py -- --out <dossier>/mpfb_body_male.glb [--height 1.72 --age 30 --skin young_caucasian_male ...]`. Le glTF reste **hors du dépôt** jusqu'au lot `mpfb2-body`.
5. Rendu de comparaison avec le mannequin : `BODY_GLB=<glb> flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tools/preview/body_stage.tscn <dossier> 25 30`, puis `tools/preview/make_sheet.py`.

**Licences MPFB2** (vérifiées le 16/12/2026 sur [`LICENSE.md` du dépôt MPFB](https://github.com/makehumancommunity/mpfb2/blob/master/LICENSE.md), `blender_manifest.toml` de l'extension et le [catalogue des packs](https://static.makehumancommunity.org/assets/assetpacks.html)) : code de l'extension **GPL-3.0 ou plus** (c'est l'outil, il n'entre pas dans le jeu) ; assets livrés dans l'extension (maillage de base `base.obj`, cibles, textures, rigs, poses) **CC0 1.0** (l'en-tête de `base.obj` le dit : publié en CC0 en septembre 2020) ; **sorties** (fichiers exportés, rendus, scripts qui pilotent MPFB) : l'équipe de MakeHuman ne revendique rien (§D de `LICENSE.md`) ; pack d'assets système : 94 assets CC0. Les autres packs sont CC0 **ou CC-BY** selon l'asset (le catalogue les sépare en deux listes) : lire `license` dans le `.json` du pack avant d'en installer un, et ne garder que CC0, CC-BY ou NC marqué.

**Skill `cc-blender-skill`** (RobLe3, MIT, [dépôt](https://github.com/RobLe3/cc-blender-skill), v1.4.0, commit `a2634b5`) : **refusé** le 16/12/2026. Il fait piloter à Claude un **Blender déjà ouvert**, relié par un add-on à socket à un processus MCP séparé. Sources, dans le dépôt du skill :

- `README.md` l. 288 : « Both backends use a separate MCP process connected to an add-on socket » ; l. 35 : le MCP officiel exige « Blender 5.1+, its add-on and a separate MCP process » ;
- `skill/README.md` l. 57 : le MCP historique (ahujasid) demande « BlenderMCP addon running on port 9876 » ;
- `plugin/skills/text-to-blender/SKILL.md` l. 72-74 : dernière étape « Set viewport to Material Preview mode » parce que « the user is often looking at Blender's viewport » ; ses outils autorisés incluent `get_viewport_screenshot` ;
- `docs/process/MCP_COVERAGE_ASSESSMENT.md` l. 110 : « Headless Blender + subprocess » est écarté (❌).

Il exige donc une interface Blender ouverte. À la place : la compétence de projet `.claude/skills/blender/SKILL.md`.

**Le soldat MPFB2 (lot `mpfb2-body`, 17/12/2026).** Le mannequin est remplacé par un corps d'homme d'armes habillé de linge. Commande : `tools/build_soldier_body.py` (lance `blender5` sur `tools/blender/mpfb_soldier.py`, qui réutilise `mpfb_body.py`, copie les peaux, écrit les `.tres`), puis `godot --headless --path . --script res://tools/setup_mannequin_import.gd` pour le `.import` (carte d'os `assets/animations/bone_map_mpfb.tres`, profil `SkeletonProfileHumanoid`). Sortie : `assets/models/characters/mpfb/soldier_body.glb` (775 Ko, sans texture : les matériaux sont des `.tres` Godot), `face_atlas.png`, `face.tres`, `cloth.tres`, `skins/` (onze peaux en JPEG 2048², `skins.json`), `soldier_body_report.json` (triangles, pose, ourlet). Décisions :

- **Carrure** : taille 1,72 m, muscle 0,70, poids 0,50 (homme d'armes).
- **Pose de repos** : le squelette MPFB est en pose A (coude plié de 46°), le profil humanoïde de Godot en T, et le reciblage de Godot garde la géométrie : un maillage en A ferait tourner deux fois les bras des animations écrites pour le T. Le script **cuit donc le T dans Blender** (bras alignés sur ±X par rotation de plus court chemin de l'épaule, du coude et de la main, mesurés à 48,3°, 46,0° et 5,4°, puis la pose est appliquée comme repos). Les animations Quaternius se rejouent sans changement.
- **Longueur du bras** (vérifiée sur le maillage) : MPFB donne 0,249 m de bras et 0,255 m d'avant-bras pour 1,72 m, soit une envergure de 1,02 fois la taille : le total est juste, seul le bras (humérus) est court. Cible `measure-upperarm-length-incr` à 0,5 (`--upper-arm`) : humérus de 0,284 m, coude pendant à 0,63 de la taille et bout des doigts à 0,38. Le mannequin avait 0,274 + 0,273 m pour 1,83 m.
- **Pivots de la colonne** : les os `spine_01..03` de `game_engine` sont 4 à 7 cm derrière le milieu du tronc (ils suivent la colonne). Les animations tournent et penchent le buste autour d'eux : les épaules partaient de 6 à 9 cm sur le côté quand le buste tourne de 40°, et le bras du bouclier passait dans la poitrine. Le script déplace chaque os (tête et queue ensemble, donc mêmes axes) au milieu du tronc à sa hauteur (décalages 62, 57 et 62 mm, dans `soldier_body_report.json`) ; le maillage et les poids ne bougent pas.
- **Sous-vêtements** : une chemise (manches jusqu'au poignet, col à 1,43 m, pan sous la ceinture) et des braies jusqu'au-dessous du genou, obtenues en coupant le corps par des plans (bords nets) puis en gonflant le long des normales lissées (chemise 12 à 32 mm, braies 13 à 30 mm, plus lâches en bas). La peau cachée sous le linge est supprimée (sauf trois anneaux de raccord) : **si le jeu de vêtements change, il faut reconstruire** (l'armure du lot `scripted-armour` s'ajoute par-dessus sans le toucher).
- **Niveaux de détail** (triangles, corps + linge + visage) : LOD0 7 996 + 3 600 + 1 690 = 13 286 ; LOD1 2 998 + 1 498 + 172 = 4 668 ; LOD2 1 200 + 698 = 1 898 (visage et dents supprimés). Dents allégées à 700 triangles, langue à 260. Découpe par `COLLAPSE` symétrique en X, UV et arêtes vives conservées. Le budget d'un soldat complet (20 à 30 mille triangles au LOD0) laisse donc 7 à 17 mille triangles pour l'équipement.
- **Matériaux** : trois, tous à simple face au LOD0 : `Skin` (une peau tirée par graine parmi onze, pondérées), `Cloth` (teinté par armée) et `Face` (un atlas 2048 × 1024 : yeux, sourcils, cils, dents, langue, découpe alpha). Un seul n'est pas possible : la peau varie par soldat et le linge par armée. Poids : 6 matériaux en double face avant, 3 en simple face maintenant.
- **Peaux** : pack CC0 `skins02` (SHA-256 `1613f1ef3afca53094511d26620ed7cf1d2dedc29ed3d384d60bdebe250698ae`, installé dans `~/.config/blender/5.2/extensions/.user/user_default/mpfb/data/skins/`). Onze peaux d'homme gardées ; sans parties génitales, tatouage ni maquillage.

**Restes pour `rig-retarget`** : pas d'os de torsion de l'avant-bras ; doigts au repos presque droits (pas de courbure de prise) ; pas d'os des yeux ni de la mâchoire ; le T cuit dans le maillage est une décision à garder si on change de squelette ; les prises ont été ajustées par `tools/fit_hand_grips.gd` (bout des quatre doigts à 17 mm de l'axe de la poignée de l'épée et de la barre du bouclier : `weapon_offset`, `_grip_profile_fist`, courbures de `sword_grip` et `shield_grip`) : à refaire si le squelette ou la main changent, et à raffiner avec un vrai poignet ; les poses de l'arc et de l'arbalète (`hook`, `pinch`, bout des doigts à 2,2 cm de la corde au lieu de 2 cm) n'ont pas été recalées sur la main plus courte ; pas de cheveux ni de pieds chaussés ; le bras du bouclier en marche et en course garde le coude à 4 cm du côté droit de l'axe du corps (le pôle du coude de `hand_pose_profile.tres` a été réglé pour le mannequin ; l'essayer plus au dehors fait sauter le coude) ; les rayons du ragdoll sont ceux du mannequin ; la taille variable n'agit que sur l'affichage (voir TECH §5.2).

**Reprise du lot `mpfb2-body` (pause du 18/12/2026, commit « WIP pause »).** Fait : corps, linge, trois niveaux de détail, atlas du visage, onze peaux, taille et peau tirées par graine, poings ajustés, pivots de la colonne, volumes de touche à la taille de base, tests (suite complète sur `e44726b` : 19 143 réussis, 0 échec), traces inchangées, benchs CPU avant/après (TECH §5.2). Reste : (1) mesurer le coût GPU avant/après : `RESOLUTION=320x180 flock /tmp/wargame-gpu.lock tools/render_offscreen.sh run res://tests/bench/weapons_gpu_bench.tscn 100000` dans l'arbre de `e862cd3` (le « avant », à recréer par `git worktree add --detach <dossier> e862cd3`, `git lfs pull`, `godot --headless --path . --import`) et dans cet arbre ; (2) finir les captures avant/après (3ᵉ personne de face, de dos et de profil, première personne, duel à l'épée, volée de flèches, 150 soldats, poings sur les poignées) avec `tools/preview/soldier_stage.tscn` (`SOLDIER_CASE=turn|hands|lineup|levels`, copier les trois fichiers `soldier_stage.*` dans l'arbre « avant »), `tests/duel/first_person_demo.tscn`, `tests/duel/weapons_in_hand_demo.tscn` (`WIH_CASE=duel|crowd`) et `tests/duel/archery_volley.tscn`, planches par `tools/preview/make_sheet.py`, dans `scratchpad/reports/2026-12-17/mpfb2_body/` (déjà là : `after_turn_sheet.jpg` et `after_hands_sheet.jpg`) ; (3) chiffres du PC n4 (éteint) ; (4) rapport final. La relecture croisée est faite par le fil parent.

### 3.5 Rendus de qualité : la boucle dream-loop

Le skill [dream-loop](https://github.com/achimala/dream-loop) (MIT) est installé dans `.claude/skills/dream-loop/`.

**Le principe** :
1. Un modèle d'image produit une « capture cible » : une vraie capture du jeu, améliorée, et pas un concept art.
2. Des agents modifient la scène (éclairage, matériaux, assets, shaders) pour s'en rapprocher.
3. Une nouvelle capture hors écran est comparée à la cible, et la boucle recommence.

**Adaptations au projet** :
- **Capture cible** : générée par **Forge** sur le PC maison, en img2img à partir d'une capture de `tools/render_offscreen.sh`. Ainsi la cible améliore la scène existante au lieu d'en inventer une autre. L'utilisateur peut aussi fournir lui-même l'image cible.
- **Modèles 3D** : le skill passe par fal.ai, payé à l'appel, qu'on n'utilise pas. On utilise **Tripo** (abonnement du développeur, §3.8) ou **TRELLIS.2 en local** à la place, en suivant le même découpage : une image de l'objet isolé, extraite de la cible, puis la conversion image → 3D.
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

### 3.7 Armes modélisées par script (phase 2b)

Seize modèles du XIVe–XVe siècle, **modélisés par script Blender** (aucun asset tiers, aucune génération par IA) : même script, même Blender, même fichier (`.glb` identique à l'octet d'une exécution à l'autre). Les armes ne sont **pas encore en jeu** : l'étape 2 de la phase 2b remplace les formes simples du mannequin.

**Ordre des commandes**, depuis le dossier du projet :

1. `python3 -I tools/fetch_weapon_textures.py scratchpad/raw_assets` : télécharge dix lots PBR **ambientCG (CC0)** en 1K-JPG, avec le SHA-256 de chaque archive imposé dans le script (une archive modifiée est refusée). Sources brutes hors dépôt (`scratchpad/raw_assets/weapons/`).
2. `python3 -I tools/prepare_weapon_textures.py` : onze matériaux (`<mat>_albedo|normal|orm.jpg`, ORM : R = 1, G = rugosité, B = métal), les bois tournés pour que le fil suive la longueur de la pièce, l'atlas de blasons (huit meubles) et la plume ; écrit les `.import`.
3. `godot --headless --path . --import`
4. `tools/build_weapons.sh [id,id]` (sans argument : tout). Il enchaîne : `blender -b --factory-startup --python-exit-code 1 --python tools/blender/build_weapons.py` (géométrie, trois LOD, bake, export `.glb`, vérification des budgets, des dimensions, des repères et des volumes ; code de sortie 1 en cas d'écart), puis l'import, `tools/build_weapon_scenes.gd` (matériaux partagés `assets/models/weapons/materials/*.tres`, une scène `WeaponModel` par arme, plages de visibilité des LOD), puis l'import.
5. `tests` : `godot --headless --path . --script res://tests/run_tests.gd -- phase2b`.
6. Rendus : `tools/render_weapon_reports.sh <dossier> [feuilles|ligne|...]` (hors écran, verrou GPU pris à chaque rendu).

**Fichiers** : `tools/blender/wl_lib.py` (boîte à outils : balayage, tour, plaque, bake), `wl_specs.py` (le **catalogue**, lu par les scripts, le constructeur de scènes et les tests, écrit en `assets/models/weapons/weapons_catalog.json`), `wl_swords.py`, `wl_shields.py`, `wl_bow.py`, `wl_crossbow.py`, `wl_ammo.py`, `wl_melee.py`, `wl_polearms.py` ; côté Godot `game/weapons/weapon_model.gd`, `weapon_surface.gdshader`, `shield_paint.gdshader`, `weapon_wear.gdshaderinc` ; `tools/preview/weapon_stage.*` (studio de rendu).

**Conventions** : 1 unité = 1 m ; axe long **+Y** (lame, hampe, arc), avant d'un bouclier et sens de tir (arc, arbalète, projectile) **+Z** ; origine au pommeau (épées, masse, hache), au pied de la hampe (lance, hallebarde), au centre de la poignée (arc), à la noix (arbalète), à l'encoche (projectiles), au centre de la bouche (sac). Chaque scène a : `LOD0..2` (visibilité par distance avec hystérésis, `LOD_DISTANCES` du catalogue), `Collision` (StaticBody3D sans couche ni masque, hulls convexes), des `Marker3D` (`Grip`, `GripOff` pour deux mains, `TraceGuard`/`TraceTip` pour ce qui frappe, `Butt`, `Nut`, `BoltRest`…), les métadonnées `kind`, `version`, `title` et `mass_kg` (masse de l'objet réel, donnée d'équilibrage).

**Usure et matériaux** : trois valeurs cuites **par sommet** (couleur de sommet : R occlusion ambiante, V usure des arêtes convexes, B saleté des creux), lues par `weapon_surface.gdshader` ; les entailles du fil de l'épée sont de la vraie géométrie. Matériaux partagés (un `.tres` par matière, tous les modèles). Couleurs d'armée et blason des écus : **paramètres d'instance** du shader `shield_paint` (`army_color`, `blazon_color`, `blazon_cell`), posés par `WeaponModel.set_army()`, sans copie de matériau, donc batchables.

**Formes de tir** : arc `drawn_71cm` (clé de forme « bandé à 71 cm », corde comprise), arbalète `string_spanned` (« corde armée à la noix »). Les deux états sont construits avec la **même topologie** ; la flexion des branches est résolue pour que la corde garde sa longueur (dichotomie dans le script), pas dessinée à l'œil.

#### Dimensions, sources et doutes

| Modèle | Triangles LOD0 / 1 / 2 | Dimensions du modèle | Plage historique retenue | Masse réelle |
|---|---|---|---|---|
| Épée d'armes (Oakeshott XV) | 2 548 / 668 / 250 | 0,961 m, garde 0,20 m | 0,88–1,06 m ; lame 0,78 m (RA IX.1426 : 77,5–78 cm, 1,2–1,27 kg) | 1,2 kg |
| Épée longue (XVIIIa) | 3 616 / 668 / 250 | 1,14 m | 1,05–1,30 m | 1,5 kg |
| Écu | 2 908 / 792 / 306 | 0,53 × 0,77 m | 0,45–0,62 × 0,60–0,85 m | 2,6 kg |
| Rondache | 3 280 / 842 / 318 | ⌀ 0,64 m | 0,50–0,70 m | 2,8 kg |
| Pavois | 3 106 / 1 252 / 370 | 0,58 × 1,32 m, étai compris 0,47 m de profondeur | Met (Tchéquie, vers 1450) : 1,08 × 0,52 m, 7,6 kg ; Walters (Bohême) : 1,27 × 0,54 m | 8,0 kg |
| Arc long en if | 2 668 / 824 / 318 | 1,90 m, flèche de corde 16 cm | Mary Rose : 1,84–2,11 m (moyenne 1,98 m) | 1,0 kg |
| Arbalète à étrier | 2 504 / 1 484 / 906 | 0,72 (arc) × 0,73 m (long.) × 0,20 m | arcs d'acier ; course de la corde ≈ 15 cm | 4,8 kg |
| Cranequin | 1 368 / 900 / 536 | 0,41 m, manivelle comprise 0,18 m de large | 0,35–0,65 m | 2,2 kg |
| Flèche bodkin / à barbelures | 484 / 596 | 0,76 m | Mary Rose : 0,61–0,83 m (moyenne 0,76 m) ; fût en frêne | 65 / 62 g |
| Carreau | 364 | 0,345 m | 0,28–0,45 m | 85 g |
| Sac à flèches avec dix flèches | 3 460 / 1 168 / 796 | 0,38 m de sac + 0,40 m de flèches hors de la bouche | — (modèle de jeu) | 0,9 kg |
| Masse à ailettes (sept) | 2 172 / 1 032 / 596 | 0,62 m, tête ⌀ 0,096 m | 0,45–0,75 m | 1,4 kg |
| Hache à une main (à barbe) | 2 712 / 672 / 320 | 0,68 m, fer 0,19 m | 0,55–0,85 m | 1,3 kg |
| Lance d'infanterie | 2 494 / 1 088 / 444 | 2,43 m (hampe 2,04 m, fer 0,37 m) | 1,80–2,60 m | 1,8 kg |
| Hallebarde suisse | 2 902 / 1 320 / 524 | 2,15 m, fer 0,34 m de large | 1,60–2,30 m | 2,6 kg |

Sources : Oakeshott, *Records of the Medieval Sword* (1991) ; Royal Armouries (épées d'armes, boucliers, masses, lances) ; Hildred (dir.), *Weapons of Warre* (2011) et Mary Rose Trust (arcs et flèches) ; Hardy, *The Longbow* ; Strickland et Hardy, *The Great Warbow* (2005) ; Payne-Gallwey, *The Crossbow* (1903) ; Metropolitan Museum et Walters (pavois) ; Jessop (1996) pour les pointes. Les plages sont dans `wl_specs.py` (clé `aabb`) et **vérifiées à chaque construction et par les tests**.

**Doutes** (à relire avec le développeur) :
- **Arc : tirage.** Hardy estime 150–160 lbf à 30 pouces pour les arcs de la Mary Rose, mais la fourchette publiée va de 65 à 185 lbf et le bois s'est dégradé : la masse et la forme sont fiables, le tirage ne se lit pas sur le modèle. L'allonge de 71 cm correspond aux flèches de 28 pouces ; les flèches de 30 pouces (76 cm) donneraient 76 cm.
- **Cranequin au XVe siècle.** Les cranequins conservés sont surtout du XVIe siècle (une notice du Met le date de vers 1440, sans certitude) et les arcs d'acier se généralisent à la fin du XVe. Le modèle est donc une arbalète « de la fin du XVe siècle » ; il reste valable pour un jeu qui s'arrête vers 1450–1500, à confirmer.
- **Course de la corde de l'arbalète.** Le modèle a une course de 15 cm : les sources trouvées donnent des courses courtes (quelques pouces) sans chiffre fiable pour ce type. Un arc d'acier qui demande un cranequin (200 à plus de 400 kg) se contente d'une course de 10 à 15 cm.
- **Pavois.** Les pièces conservées varient de 0,57 à 1,27 m de haut ; le modèle prend 1,32 m avec l'étai posé pour tirer abrité. Épaisseur et masse sont celles de la pièce du Met.
- **Typologie de l'épée.** Les sources classent la même pièce (RA IX.1426) en XV ou XVIII : la lame hexagonale effilée du modèle suit le XV, la garde le XVIII.

#### Choix et justifications

- **Arbalète armée au cranequin.** Un arc d'acier de cette force ne s'arme ni à la main ni à la griffe de ceinture : le cranequin (crémaillère et pignon à manivelle) est l'engin de l'arbalète d'infanterie et de chasse, et c'est un modèle séparé (`cranequin`, repère `CranequinMount` sur l'arbalète, crochets `StringHook`), pour l'animation de rechargement de l'étape 3. L'alternative la plus simple, le pied dans l'étrier et la griffe, est possible pour les arcs plus faibles ; l'étrier est modélisé dans les deux cas.
- **Hache : à une main et à barbe**, qui se prête au combat de duel (le coin inférieur descend pour accrocher bouclier ou jambe) ; **lance d'infanterie** à fer à douille et à languettes (et non la lance de cavalerie) ; **hallebarde suisse** du XVe siècle (fer à lame, bec de corbin et pique, longues languettes).
- **Bouclier en deux formes**, écu et rondache, **toutes deux gardées au choix** (décision du développeur, 13/12/2026) ; à l'étape 2, la forme de collision et la garde de première personne suivent le bouclier porté. Les entailles de l'épée sont de la géométrie, pas une texture : elles se voient en première personne.
- **Couleurs d'armée et blason en paramètres d'instance**, pas en matériaux copiés (le `ArmyTint` du jeu ne sait traiter que des `BaseMaterial3D` : voir « Écarts avec les formes simples »).
- **Usure cuite dans la couleur de sommet** plutôt que dans de grandes textures : trois valeurs par sommet, pas de dépliage unique à maintenir, et le script reste rejouable ; les textures PBR sont tuilées en mètres (1K).
- **LOD construits, pas décimés** : chaque niveau est refait par le script avec moins de segments, ce qui garde les arêtes dures et les repères.

#### Écarts avec les formes simples (lus et traités par le lot `weapons-in-hand`, 15/12/2026, TECH §5.11)

| Pièce | Forme simple actuelle | Modèle réaliste |
|---|---|---|
| Épée *(fait : `grip_length` 0,142 et `blade_length` 0,823, lame recuite, écart cuite / dessinée 0,00 cm)* | 1,10 m (poignée 0,20, lame 0,90), `TraceGuard` y = 0,20, `TraceTip` y = 1,10 ; `DroppedGear.fit_sword` redimensionne selon `WeaponData.grip_length` (0,2) et `blade_length` (0,9) | 0,961 m (poignée 0,099 + pommeau, garde en y = 0,142, lame 0,823) ; `grip_length` passe à ≈ 0,14 et `blade_length` à ≈ 0,82 dans `arming_sword.tres`, sinon `fit_sword` étire le modèle. Même origine (pommeau) et même axe (lame +Y) : `weapon_offset` et `weapon_rotation` de `UnitVisual` restent valables |
| Bouclier *(fait : `ShieldData.model_id`, `outline`, `face_in_model`, `hold_offset`, `grip_in_face` ; forme de l'écu en polygone de 16 sommets)* | disque de 1 m mis à l'échelle de `ShieldData.width`/`height` (rond 0,66 × 0,66), face vers +Z | écu 0,526 × 0,77 m, rondache ⌀ 0,644 m (profondeur 0,08 et 0,15 m avec la bosse). La largeur × hauteur de `UnitSolid` et la couverture de la garde en première personne changent si l'on garde l'écu (0,50 × 0,72 au lieu de 0,66 × 0,66) ; la rondache de 0,644 est au plus près de l'existant. Épaisseur du modèle 0,08 m contre `ShieldStance` 0,06 |
| Couleur d'armée *(fait : `WeaponModel.set_army`, `ArmyPalette.charge_*`, fondu par paramètre d'instance)* | `ArmyTint` duplique le `BaseMaterial3D` et mélange l'albédo ; `ProximityFade` suppose un `StandardMaterial3D` | `ShaderMaterial` à paramètres d'instance : adapter `ArmyTint` (appeler `WeaponModel.set_army()`) et `ProximityFade` (le fondu de proximité doit passer par un paramètre d'instance ou un second matériau) |
| Première personne *(fait : `WeaponOverdraw`, copies des `ShaderMaterial` sans test de profondeur)* | le joueur voit le **dos** du bouclier, dessiné sans test de profondeur (`own_shield_overdraw`, matériaux copiés et éclaircis) | le dos du modèle a ses sangles et sa poignée : prévoir le même traitement (matériaux du dos à copier et éclaircir comme aujourd'hui) |
| Collision *(fait : le soldat reçoit le modèle sans son corps `Collision`, `WeaponModel.instantiate_for_unit`)* | boîtes et capsules calculées | hulls convexes dans `Collision` ; la simulation continue de piloter les traces de lame (`TraceGuard`/`TraceTip` donnent seulement la ligne) |

### 3.8 Modèles générés par Tripo (depuis le 17/12/2026)

Le développeur a un abonnement Tripo (Tripo Studio). C'est un outil de génération sous abonnement, permis par la règle de base ; aucun modèle n'est acheté à l'unité.

- **Réglages convenus** : Modèle HD (maillage « Ultra »), « Compléter avec l'IA » désactivé, textures 4K, éclairage supprimé, PBR, **1 million de polygones**. Le GLB sort avec un seul maillage, un matériau et trois cartes : couleur, rugosité et métal (`_rm`, G = rugosité, B = métal), normales. Il est normalisé à 1 m.
- **Images de départ** : photos du développeur, ou photos des musées en accès ouvert (lot `museum-refs`, CC0 vérifié objet par objet). Une génération par objet, en multi-vues quand le musée a plusieurs vues du même objet.
- **Réduction** : le modèle de 1 million de polygones est la source haute définition, gardée hors dépôt. Un script Blender le met à l'échelle réelle, le réduit au budget du §3.3 et cuit les cartes. Pour un objet statique, la décimation garde les UV : on garde alors les cartes de Tripo et on ne cuit que les normales. Les modèles animés (armure, cheval) passent par Smart Mesh de Tripo ou par une retopologie, puis par le transfert des poids (lot `scripted-armour`).
- **Défauts vus le 17/12/2026 sur les premières réductions** : fissures noires (cheval) et coutures claires (hache) dues à la cuisson. Corrections prévues : cage et distance des rayons plus grandes, marge de 16 à 32 px, cuisson en 4K puis réduction de l'image (lot `tripo-pipeline`).
- **Registre** : une ligne par modèle dans `assets/LICENSES.md`, avec l'outil (Tripo, version du modèle), la date, l'image de départ et sa licence.

### 3.9 Références des musées (`tools/museum_refs.py`, lot `museum-refs`)

Il n'existe presque aucun scan 3D de la période (recherche du 16/12/2026) : les références sont des **photos**. Elles servent à deux choses : (1) regarder les vraies pièces (forme, rivets, proportions, cotes), (2) **images de départ pour Tripo** (décision du 17/12/2026, `scripted-armour`) : une pièce du harnois par photo, isolée sur fond neutre.

**Commande** (jamais de fenêtre ; les images restent hors dépôt) :

```
python3 -I tools/museum_refs.py /home/matteo/.t3/projects/wargame/scratchpad/refs/museum
python3 -I tools/test_museum_refs.py        # test hors réseau (licence, dates, origine, type de pièce)
```

Options : `--museums met,cleveland,rijksmuseum,smithsonian` (les musées non nommés gardent leur dernière lecture complète, enregistrée dans `cache/records/`), `--per-piece 10`, `--limit N` (essai : N objets par musée, dossier neuf obligatoire), `--pause 0.3` (secondes entre deux requêtes au même serveur), `--refresh` (ignorer le cache des réponses), `--offline` (reconstruire tableaux et planches avec ce qui est sur disque), `--no-large` (pas de grandes images pour `pour_tripo`). Le dossier de sortie doit être hors du dépôt, ou dans le dépôt mais ignoré par git (`scratchpad/` l'est), liens symboliques résolus ; sinon refus (code 2). **Code de sortie** : 0 si tout est lu, 1 si un musée ou le téléchargement des images a échoué (une page de recherche manquante, 5 échecs de suite d'un même hôte, un objet en erreur) ; dans ce cas les tableaux, planches et `pour_tripo` ne sont jamais vidés : le musée en échec reprend sa dernière lecture complète, ou, sans lecture ancienne, rien n'est réécrit. Un 404 sur un objet est mémorisé et n'est pas une erreur. Une relance **reprend** : réponses d'API (`cache/api/`) et images déjà présentes ne sont pas retéléchargées, les numéros d'image (`numbers.json`) restent stables.

**Sources et filtre de licence** (vérifié objet par objet, la licence du fichier d'image lue dans la réponse de l'API, jamais supposée) :

| Source | API (sans clé) | Licence exigée |
|---|---|---|
| Metropolitan Museum of Art | `collectionapi.metmuseum.org` : `v1.1/search` (l'ancien `v1/search` est retiré depuis le 01/10/2026) puis `v1/objects/<id>` ; département Arms and Armor, plus des mots-clés dans les Cloisters | `isPublicDomain` vaut le booléen `true` (images Open Access CC0) et `rightsAndReproduction` est **vide** (toute mention de droits écarte l'objet) |
| Cleveland Museum of Art | `openaccess-api.clevelandart.org` ; collection « MED - Arms & Armor » plus mots-clés | `share_license_status == "CC0"` (« Copyrighted » refusé) et champ `copyright` vide |
| Rijksmuseum | `data.rijksmuseum.nl/search/collection?type=…` (Linked Art) puis l'objet, son `VisualItem` et son image IIIF | jugé **par `VisualItem`** : tous ses droits sont `publicdomain/mark/1.0` ou `publicdomain/zero/1.0` (un droit restrictif à côté d'un domaine public l'écarte) ; seules les images d'un `VisualItem` qui passe sont gardées. La licence écrite est « Public Domain Mark 1.0 » ou « CC0 1.0 » |
| Smithsonian Open Access | `api.si.edu` | **sautée** : elle exige une clé (`API_KEY_MISSING`) et on n'en demande pas ; l'outil le sonde et le note dans `SKIPPED.md` |

Autres filtres : date (début ≥ 1290 et fin ≤ 1510, c'est-à-dire 1300–1500 à ±10 ans pour « vers 1500 ») ; origine européenne reconnue (une origine vide, inconnue ou extra-européenne est écartée) ; type de pièce reconnu. Chaque objet écarté est dans `rejected.csv` avec sa raison. Seuls les hôtes des musées sont contactés, en https ; les réponses sont des données (texte nettoyé, noms de fichier fabriqués par l'outil) ; User-Agent générique.

**Dossier de sortie** (`/home/matteo/.t3/projects/wargame/scratchpad/refs/museum/`) :

| Fichier | Contenu |
|---|---|
| `table.csv`, `table.md` | une ligne par image : numéro, musée, n° d'inventaire, titre, date, origine, type de pièce, vue, licence vérifiée, URL de la page, chemin local, note Tripo |
| `images/<musée>/<inventaire>_<id objet>_<n>.jpg` | images réduites (≈ 450 à 1000 px) ; l'identifiant de l'objet évite qu'un même numéro d'inventaire partage un fichier |
| `sheets/<pièce>_<n>.jpg` | planches contact par type de pièce (20 images, numéro de chaque image ; cadre vert = bonne pour Tripo) |
| `sheets/tripo/<pièce>.jpg` | la sélection pour Tripo, par pièce |
| `pour_tripo/<groupe>/<pièce>/` | dix photos au plus par pièce, ≤ 2048 px, préfixe `TRIPO_` (bonne) ou `REF_` (référence seulement) ; `INDEX.md` et `INDEX.csv` (avec la colonne `licence_verifiee`, car ce dossier part vers Tripo) |
| `rejected.csv`, `SKIPPED.md`, `SUMMARY.md` | écartés et raison, API sautées, comptes |
| `overrides.json` | (facultatif) vérification visuelle : `{"<numéro d'image>": "bonne" \| "ref" \| "exclu"}`, relue à chaque lancement |

**Classement pour Tripo** : `tete/` (`bassinet`, `salade`, `armet`, `chapel_de_fer`, `grand_heaume`, `barbute`), `tronc/` (`plastron`, `dossiere`, `brigandine`, `faltes`), `bras/` (`epauliere`, `arriere_bras`, `cubitiere`, `avant_bras`, `gantelet`), `jambes/` (`cuissot`, `genouillere`, `greve`, `soleret`), `a_part/` (`harnois_complet`, références seulement, `ecu`, `rondache`, `pavois`). Une photo est « bonne pour Tripo » si l'heuristique trouve un fond uniforme (bordure d'une seule teinte), une seule pièce (pas de seconde forme grande), la pièce entière dans le cadre, ni trop petite ni trop grande, et au moins 350 px ; la **vérification visuelle** sur les planches corrige ensuite (mannequin, vitrine, pièce montée sur un harnois, vue de détail) par `overrides.json`. Le choix privilégie 1350–1450, puis le fond le plus net, avec au plus deux photos par objet. Les armes (épées, dagues, armes d'hast…), la maille et les gorgerins sont dans le tableau et les planches, pas dans `pour_tripo`.

**Premier lancement (17/12/2026)** : 1 739 objets lus (Met 1 223, Cleveland 233, Rijksmuseum 283), **367 retenus** (Met 322, Cleveland 39, Rijksmuseum 6), 1 384 images ; les écartés sont surtout des objets d'un autre type (pendentifs, éperons, vitraux, monnaies), des dates hors 1300–1500 et, pour le Met, **161 objets dont l'image n'est pas `isPublicDomain`** (la série Bashford Dean `14.25.*` par exemple). Pièces bien couvertes (au moins dix bonnes photos) : bassinet, salade, armet, barbute, avant-bras, arrière-bras, cubitière, gantelet. **Manques** : brigandine entière (seules des plaques isolées existent sous CC0 dans la période, rangées en « fragment »), faltes, soleret, grand heaume, harnois complet (aucun avant 1500 sous CC0), dossière (une bonne photo), cuissot et grève (une à deux pièces), épaulière (une pièce). Le Smithsonian est sauté (clé exigée).

**Limites** : les photos de musée montrent souvent la pièce de profil et à l'échelle d'un mannequin : Tripo reconstruit le dos et l'intérieur par déduction, donc le script Blender contrôle les cotes face aux pièces réelles (`scripted-armour`). Toute image tirée de ces photos et mise dans le jeu garde sa ligne dans `assets/LICENSES.md` (source : musée, objet, licence **telle qu'écrite dans `table.csv` ou `pour_tripo/INDEX.csv`** : CC0 pour le Met et Cleveland, CC0 ou Public Domain Mark 1.0 pour le Rijksmuseum ; outil : Tripo).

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
| Freesound | CC0 ou CC-BY (attribution) de préférence ; CC-BY-NC admis depuis le 16/12/2026, marqué « NC » | Effets sonores et ambiances |
| Sonniss, *GameAudioGDC Bundle* (gratuit, chaque année) | Libre de droits | Gros volume d'effets sonores de qualité pro |
| OpenGameArt | CC0 ou CC-BY | Musiques et effets |

- **Formats** : `.wav` mono 16 bits (44,1 kHz) pour tous les effets courts. **Pas d'Ogg pour un effet joué souvent** : démarrer une lecture Ogg Vorbis coûte environ 300 µs de CPU dans Godot (mesuré), contre moins de 1 µs pour un WAV, et 150 soldats lancent plusieurs sons par tick. `.ogg` seulement pour la musique et les ambiances longues.
- **Licences admises** : CC0 de préférence, CC-BY avec attribution exacte dans `assets/LICENSES.md`, et **NC depuis le 16/12/2026** (décision du développeur : le jeu n'est pas vendu), avec l'attribution exacte et la mention « NC » dans le registre. **Refusés** : le payant, une licence ND pour un fichier qu'on retouche (découpe, mixage, normalisation), une licence floue (« libre d'usage » sans texte). Sur Freesound, on vérifie la licence **de chaque fichier** et on évite le téléchargement qui demande un compte ; sur OpenGameArt, une page à double licence (par exemple OGA-BY ou CC0) est utilisée sous CC0.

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

### 6.2 Ambiances des cartes (phase 6, lot `ambience`)

Les sons de `assets/ambience/` (vent, feuillage, rivière, chants d'oiseaux, envol, chevaux) sont **hors** de `assets/audio/` : `prepare_audio_assets.py` supprime tout fichier de ce dossier qu'aucune de ses recettes ne produit, et `test_phase2_audio.gd` exige que chaque WAV de `assets/audio/` serve au set d'infanterie. Même principe que 6.1 (jamais à la main), en six étapes :

1. `python3 -I tools/fetch_audio_assets.py scratchpad/raw_assets` : en plus des sources de 6.1, télécharge quatre enregistrements OpenGameArt **CC0** (Park Ambiences : vent et rivière ; Storm Arwen 2022 ; wind1), SHA-256 vérifié. Les oiseaux n'y sont plus (voir « Oiseaux d'Europe » ci-dessous). Aucune source Freesound : le téléchargement y demande un compte.
2. `python3 -I tools/prepare_ambience_audio.py scratchpad/raw_assets` (numpy, scipy, ffmpeg) :
   - **six lits en boucle**, en **Ogg Vorbis 44,1 kHz** (une ambiance longue démarre une fois, pas 150 fois par tick : le coût de démarrage de l'Ogg signalé en 6 ne compte pas ici) : `wind/body` (vent régulier), `wind/gust` (vent fort, bande médium : le souffle des rafales), `wind/hiss` (bande haute : herbe et petites feuilles), `forest/canopy` (vent dans les arbres), `river/calm` (courant profond : l'enregistrement est ralenti à 0,85 et passé en passe-bas), `river/rapids` (eau blanche). Chaque lit est découpé (60 s environ), filtré par bande, **bouclé par un fondu enchaîné de 3 s à puissance égale**, normalisé vers **−20 LUFS** sans dépasser −1 dBFS de crête vraie (la crête l'emporte : les lits sortent entre −26 et −20 LUFS) ;
   - **claquement d'ailes** de l'envol : synthétisé (quatre graines), WAV.
3. **Oiseaux d'Europe** (décision du développeur le 17/12/2026 : le jeu se passe en France au XIVe siècle, on n'entend ni oiseaux australiens ni synthèse) :
   - `python3 -I tools/fetch_birds.py scratchpad/raw_birds` (`--list` pour voir le choix sans rien télécharger) lit la page publique de recherche de **xeno-canto** (l'API v3 demande une clé de compte : non utilisée, non contournée) et télécharge, à une requête par seconde, trois enregistrements par espèce parmi : alouette des champs, bruant jaune, perdrix grise, merle noir, rouge-gorge, pinson des arbres, troglodyte, mésange charbonnière, pic épeiche, coucou gris, corneille noire, grand corbeau, corbeau freux, choucas des tours. Règles : qualité A, France, 8 à 90 s (sinon Europe, puis qualité B : le manifeste le dit) ; licences CC0, CC BY, CC BY-SA, CC BY-NC, CC BY-NC-SA, **jamais ND** (les clips sont coupés) ; CC0 et CC BY d'abord, un auteur différent par fichier tant que possible. Le dossier reçoit les fichiers tels que déposés (WAV, MP3…) et `manifest.json` (espèce, auteur, numéro XC, lieu, licence, SHA-256).
   - `python3 -I tools/prepare_bird_audio.py scratchpad/raw_birds` : détection **propre à chaque espèce** (bande, durée mini et maxi du cri, silence qui sépare deux notes : un troglodyte trille quatre secondes, un pic frappe un dixième), nettoyage par soustraction spectrale du silence qui précède, fondus, normalisation −20 LUFS ; l'alouette, qui chante sans s'arrêter, est coupée en fenêtres de 5 s. Écrit `assets/ambience/birds/<espèce>_NN.wav`, **`assets/ambience/birds/manifest.json`** (un enregistrement par clip : espèce, auteur, XC, lieu, licence, indicateur NC, seconde de la source) et le bloc d'`assets/LICENSES.md` entre ses repères : les lignes de licence viennent du manifeste, jamais de la main. Il est le seul à écrire ce dossier (il supprime le reste).
   - **Licences** : la plupart des enregistrements de xeno-canto sont CC BY-NC-SA ; les clips concernés sont marqués **NC** (admis depuis le 16/12/2026, à remplacer si le jeu était vendu). `test_phase6_ambience` vérifie que chaque clip du set est dans le manifeste, sans licence ND, avec son numéro XC dans `LICENSES.md`.
4. **Chevaux** (lot `ambience`, 17/12/2026) :
   - `python3 -I tools/fetch_horses.py scratchpad/raw_horses` (dossier neuf et vide) télécharge **23 WAV** de trois items archive.org déclarés **CC0** (`licenseurl` de l'item) : *Red Library Horses 1* et *2*, *Gold Tape 38 Horses* (USC Sunset Editorial), chacun épinglé par son **SHA-256** (un fichier dont la somme change est refusé).
   - `python3 -I tools/prepare_horse_audio.py scratchpad/raw_horses` coupe les enregistrements en **six sortes** (souffle, hennissement bas, hennissement, piaffement, piétinement, harnais), nettoie, normalise (−20 LUFS) et écrit `assets/ambience/horses/*.wav` (39 clips), `manifest.json` et le bloc d'`assets/LICENSES.md` entre `<!-- horses:begin -->` et `<!-- horses:end -->`. Il est le seul à écrire ce dossier.
   - `python3 -I tools/build_horse_set.py` écrit `game/data/audio/horse_sounds.tres` (`HorseSoundSet` : une liste de clips par rôle).
5. `python3 -I tools/build_ambience_set.py` : écrit `game/data/audio/ambience_sounds.tres` (`AmbienceSoundSet` : lits avec leur niveau de calage, espèces d'oiseaux avec portée, hauteur et affinité d'habitat). Comme `build_sound_set.py`, il ne réécrit que les listes de fichiers : les réglages à la main sont conservés.
6. `godot --headless --path . --import`, puis **`loop=true` dans les six `.ogg.import`** des lits (l'import par défaut ne boucle pas ; sans cela le lit s'arrête au bout d'une minute) et un nouvel import.

**Niveaux** : les lits sont proches de −20 LUFS dans leur fichier ; leur niveau réel est dans `AmbienceSettings` (`wind_body_db`, `canopy_db`, `river_calm_db`…), en décibels, et le calage du fichier (« trim ») est dans le set. Les volumes des groupes sont dans `game/data/audio/audio_mix.tres` (bus Ambiances −4 dB, Musique −10 dB).

**Limites connues**
- **Écoute** : la machine n'a pas de haut-parleur ; les prises du 16 et du 17/12/2026 ont été écoutées par le développeur (« parfaites »), le reste a été vérifié par spectrogramme (trille du troglodyte, « tea-cher » de la mésange, trois croassements du corbeau, notes graves du coucou, bruit des lits) et par mesure de sonie, pas à l'oreille. Un humain doit écouter `REVUE_HUMAINE.md` avant de les croire.
- La rivière calme et les rapides viennent du **même enregistrement** (deux passages), le feuillage et les rafales de **la même tempête** (deux passages) : à varier avec d'autres sources si on les trouve trop semblables.
- **Clips écartés après relecture** : `REJECTED` dans `tools/prepare_bird_audio.py` (XC904390, premier clip : ronflement grave d'avion sous les notes du coucou, vu au spectrogramme le 17/12/2026).
- Les `affinity` du `.tres` (lisière, forêt, rivière) et le niveau relatif des quatorze espèces sont des réglages d'oreille à faire ; les recordings xeno-canto sont en majorité NC (clips marqués dans le manifeste). L'API v3 de xeno-canto demande une clé de compte : le lot a utilisé la page publique ; une clé du développeur permettrait un choix plus large.
- Le claquement d'ailes est synthétique et régulier : provisoire, à remplacer par un enregistrement d'envol (accepté tel quel par le développeur le 17/12/2026, à refaire avec le lot `audio-pass`).
- **Chevaux** : les trois items archive.org (*Red Library Horses 1* et *2*, *Gold Tape 38 Horses*, collection « USC Optical Sound Effects Library », déposés le 19/05/2023 par le compte jscott@archive.org) sont des **bruitages optiques 35 mm de studios d'Hollywood des années 1930–1950** (Paramount, Warner Brothers…), numérisés par Craig Smith (USC), qui les a publiés en CC0 sur Freesound (compte `craigsmith`, billets [2020](https://blog.freesound.org/?p=901) et [2023](https://blog.freesound.org/?p=1064)) en s'appuyant sur son avis que ces sons n'ont jamais été traités comme des propriétés séparées. Les studios n'ont rien libéré : ayants droit inconnus, risque jugé faible pour un jeu non vendu. **Les 39 clips sont « à remplacer si le jeu est vendu »**, comme les NC (décision du développeur en attente : garder ou remplacer).

## 7. Registre des licences (`assets/LICENSES.md`)

Une ligne par asset ou par lot :

| Fichier(s) | Source / outil | Modèle IA (le cas échéant) | Licence | Attribution requise |
|---|---|---|---|---|
| `assets/textures/ground/mud_01/*` | ambientCG | — | CC0 | Non |
| `assets/models/weapons/sword_01.glb` | Forge → TRELLIS.2 → Blender | SDXL (nom du checkpoint), TRELLIS.2 | Selon le checkpoint ; MIT | Non |

## 8. Sources vérifiées le 16/12/2026

Recherche faite sur les pages officielles, pour les pistes d'assets du développeur. Le rapport complet, avec liens et dates, est hors dépôt : `scratchpad/reports/2026-12-16/pistes_assets/LICENCES.md`.

| Source | Licence lue | Verdict | Lot |
|---|---|---|---|
| Bandai Namco Research Motion Dataset (jeux 1 et 2, BVH) | CC BY-NC 4.0 (le fichier `LICENSE` de chaque jeu ; les README disent à tort « All Rights Reserved ») | Admis, mention NC ; reciblage permis avec attribution et mention de la modification | `bandai-locomotion` |
| FreeMoCap | AGPL-3.0 (outil, hors dépôt) | Admis comme outil ; nos captures sont à nous | `freemocap-trial`, `fencing-capture` |
| Met, Cleveland, Rijksmuseum, Smithsonian Open Access | CC0, à vérifier **objet par objet** (certains objets 3D de Cleveland sont « Copyrighted ») | Admis pour les références ; presque aucun scan 3D du XIVe–XVe siècle | `museum-refs` |
| Meshroom 2025.1 (AliceVision), Open Camera | MPL-2.0, GPL-3.0+ (outils) | Admis ; les scans de nos objets sont à nous | `photogrammetry-n4` |
| ambientCG, Poly Haven, cgbookcase, 3DTextures.me | CC0 | Admis | `pbr-textures-pack` |
| ShareTextures | « CC0 » contredit par des conditions qui interdisent la redistribution | **Refusé** (dépôt public) | — |
| EZ-Tree | MIT (code) ; le paquet 1.1.0 embarque des écorces (sources citées : Poly Haven, TextureCan) et quatre feuilles d'origine non créditée : voir §9.2 | Admis pour le code ; **textures fournies par nous** | `eztree-trial` |
| ACE-Step 1.5 | MIT (code et poids) ; composants annexes à vérifier | Admis, ligne « généré par IA » au registre | `acestep-trial` |


## 9. Sources de la nature réaliste (lot `nature-sources`, 17/12/2026)

Cible : ROADMAP phase 1b (« Cible visuelle de la nature ») ; fin de printemps, Europe de l'Ouest. Recherche faite le 17/12/2026, licences lues **sur la page de la source** (ou, pour Sketchfab, dans la fiche du modèle par l'API publique). Rien n'est importé dans le dépôt ; échantillons et planche contact hors dépôt : `scratchpad/refs/nature/samples/planche_contact.jpg` (notes de travail : `scratchpad/refs/nature/ETAT.md`). Les identifications d'espèces des atlas ambientCG sont **visuelles** (le site ne les nomme pas) : à confirmer par le développeur avant usage.

### 9.1 Sources vérifiées

| Source | Ce qu'elle donne | Espèces utiles | Qualité pour l'AAA | Format | Licence lue (page) |
|---|---|---|---|---|---|
| **ambientCG** — atlas `LeafSet001`–`030`, `Foliage001`–`008`, `PineNeedles001` | **Scans de feuilles à plat sur fond ôté** : c'est exactement un atlas de cartes. `Foliage001/006/008` lames d'herbe, `002/003/004` panicules et épis de graminées, `LeafSet014` (type charme), `016` chêne (déjà utilisé), `018` (type cornouiller), `020` pissenlit (étiquette « dandelion »), `026` (feuilles très découpées à forme de pissenlit, mais l'étiquette dit seulement « foliage, grass, vegetation » : à confirmer), `024` (type hêtre), `029` lierre ; litière `LeafSet011/012/015/028/030` et `ScatteredLeaves001–008` | graminées, chêne, charme, cornouiller, pissenlit, lierre, pin (aiguilles) | Jusqu'à **8K**. Cartes : couleur, **opacité**, normales GL et DX, rugosité, relief. **Carte de translucidité (`scattering`) sur `LeafSet022`, `023`, `025` à `030`, `Foliage007` et `008`** (liste lue par l'API `full_json?include=mapData` sur les 38 atlas de feuilles et d'herbes) ; **absente** de `LeafSet001`–`021`, `024`, de `Foliage001`–`006` et de `PineNeedles001` : à dériver de la couleur. Fichiers vérifiés sur `LeafSet014` et `Foliage001` en 1K | JPG ou PNG en zip, `.tres` Godot fourni | **CC0 1.0** — [docs.ambientcg.com/license](https://docs.ambientcg.com/license/) |
| **Poly Haven** — modèles | Touffes et plantes scannées : `grass_medium_01/02`, `grass_bermuda_01`, `celandine_01` (ficaire), `dandelion_01`, `moss_01`, `nettle_plant`, `fern_02`, `shrub_02`–`04`, `pine_tree_01` (nœuds de géométrie, 17 M), `pine_sapling_*`, `root_cluster_01/02`, `single_root`, `dead_tree_trunk*`, `tree_stump_02` | herbe, ficaire, pissenlit, mousse, ortie, fougère, pin, racines. **Aucun chêne, hêtre, charme, frêne ni bouleau** ; le reste de la flore est sud-africaine ou tropicale. **Hors région, à écarter** : `periwinkle_plant` (fleurs roses : très probablement la pervenche de Madagascar ; la pervenche d'Europe est bleue), `tree_small_02` (étiqueté *Burkea africana*), `shrub_01` (étiqueté *Ageratina adenophora*, mexicaine), tous les `namaqualand_*` et `quiver_*` | Scans 1K–8K, PBR ; polygones de 6 000 à 17 millions : **toujours à réduire** (LOD, cartes de remplacement) | glTF, FBX, Blender | **CC0** — [polyhaven.com/license](https://polyhaven.com/license) |
| **Poly Haven** — textures | Sols et écorces : `leafy_grass`, `sparse_grass`, `grass_ground`, `grass_path_2/3`, `forest_ground_04–06`, `forest_leaves_02–04`, `leaves_forest_ground`, `dry_decay_leaves`, `brown_mud_leaves_01`, `mud_forest`, `moss_wood`, `rock_pitted_mossy`, `lichen_rock`, `yellow_flower_mulch` ; écorces `bark_brown_01/02`, `pine_bark`, `jolcham_oak_bark_01` (déjà utilisé), `knotted_pine_bark` | sol de prairie, de sous-bois, de chemin ; écorces de chêne et de pin | PBR 1K–8K | JPG, PNG, EXR | **CC0** (même page) |
| **Sketchfab** — `ffishAsia-and-floraZia` | **Plantes et parties de plantes entières scannées** (photogrammétrie, damier de couleur à retoucher) : trèfle blanc *T. repens*, trèfle *T. dubium*, pissenlit *T. officinale*, mouron des oiseaux *Stellaria media*, lamier pourpre *Lamium purpureum*, plantain corne-de-cerf *P. coronopus*, vesce *V. sativa*, *Briza minor*, fougère aigle, mousses (dont *Pogonatum*), **ronce *Rubus hirsutus*** (`14111c88dc994402a6318f6c1ba1b6f6`) ; **proxys asiatiques** (à retoucher ou à remplacer) : renoncules *R. silerifolius*, *R. cantoniensis*, *R. japonicus*, plantain *P. asiatica*, lierre *Hedera rhombea*, cornouillers *C. kousa* et *C. macrophylla*, rosiers, pin rouge du Japon *Pinus densiflora*, aulne *Alnus sieboldiana*, chênes *Q. serrata* et *glauca*, hêtre *F. crenata* (feuilles, fruits) | **Les seules sources libres de trèfle, de mouron, de lamier et de mousses scannées** ; la véronique de Perse (*V. persica*) du même compte est **écartée** : originaire du Caucase et d'Iran, signalée en Grande-Bretagne en 1825, donc postérieure à la période | 0,1 à 3 millions de triangles par pièce, texture haute définition : **matière première à cuire en cartes**, pas des assets de jeu. Seulement des pièces ou des plants isolés, pas de touffes | glTF/GLB (**téléchargement demande un compte Sketchfab**, fait à la main par le développeur ou jeton d'API) | **CC0** modèle par modèle (fiche de chaque modèle) — ex. [trèfle blanc](https://sketchfab.com/3d-models/98158fb9250c4a85a55925e69a220363). Recherche : `api.sketchfab.com/v3/search?type=models&user=ffishAsia-and-floraZia&q=<genre>` |
| **Sketchfab** — `matousekfoto`, `tomdee` (Treehouse Scans) | **Scans de troncs, souches, racines d'Europe**, par identifiant : souche de hêtre « Cut beech tree stump » (`1b827163f5cf4b4abf4457b59f2501f6`) et « Large cut beech tree forest scene » (`10a12b66935c44a5a653be32d38ed13b`), hêtres sûrs ; « Uprooted fallen hornbeam tree » (`870b595eda444b4ea23ab9f1db629942`) ; « Thick ash tree trunks » (`7bdf9f2039e144fe806d6685c7b8dddc`) ; racines de hêtre de `tomdee` (`f0684dc0aec840c7b82669f207be45b0`). **À écarter** : « Plane tree trunk » (`3bb1c5445e22498db449a296b34620a5`, un platane) ; « Beech tree trunk with rough bark » (`370e9dc12784494f9166f8be12c44ef6`, espèce incertaine : la description dit « beech Plane tree ») | troncs et souches de hêtre, charme, frêne | Photogrammétrie 24 Mpx, 0,6–0,7 M de triangles, textures 16K (`matousekfoto`) ; 3 346 triangles PBR prêts à jouer (`tomdee`) | glTF/GLB (compte) | **CC BY** : attribution exacte au registre. **Prendre le fichier sur Sketchfab** (la licence CC BY est celle de la fiche Sketchfab) et **pas sur la fiche Fab** que citent ses descriptions (licence Fab, redistribution interdite). Relire la licence de **chaque** modèle au moment du téléchargement |
| **Sketchfab** — modèles d'arbres « jeu » (`noobozkurt`, marque Stuffin3D, c'est le même auteur ; `Valery.Li`, `evolveduk`…) | Chêne pédonculé, bouleau, hêtre *Fagus sylvatica* (2,3 M de triangles, CC BY), hêtre fait avec Tree-It (6 577, CC BY) | — | **Refusé sauf cas par cas** : les chênes et bouleaux CC0 de `noobozkurt` (Stuffin3D) sont **générés par IA** (« Z-Image, TRELLIS.2 »), le feuillage tombe en masse sombre ; les autres sont stylisés ou trop lourds | — | CC0 ou CC BY selon la fiche |
| **cgbookcase** | 582 textures dont des **feuilles isolées scannées à plat, avec recto et verso** (cartes `front` et `back` : couleur, relief, normales, rugosité, AO, **opacité**) : `Oak Leaf 01`–`06` (3K), `Green Leaf 01`–`12` (4K), `Bush Leaf 01`–`06` (4K, sans opacité), `Walnut Leaf`, `Bilberry Leaf`, `Redcurrant Leaf`, `Maple Leaf` ; `Marguerite Flower 01` (2K, opacité : la marguerite *Leucanthemum*, pas la pâquerette), `Moss 01`, `Plant 01` (feuillage de géranium), `Grass 01`, `Forest Ground 01` ; écorces `Bark 01`–`19`, `Mossy Bark 01`–`03`, **`Birch Bark 01` (6K)** | chêne (feuille de pédonculé d'après l'aperçu), noisetier (`Green Leaf 05` y ressemble : ronde, doublement dentée ; à confirmer), buissons, groseillier, myrtille, marguerite, bouleau (écorce) | PBR 1K–6K, **sans carte de translucidité** ; une feuille par fichier (à assembler en atlas) | JPG, PNG, flux métal/rugosité ou canaux packés | **CC0 1.0** — [cgbookcase.com/textures](https://www.cgbookcase.com/textures) |
| **TextureCan** | 650+ textures dont une catégorie « Plants » ; écorces de bouleau ([221](https://www.texturecan.com/details/221/)) et de pin ([588](https://www.texturecan.com/details/588/)) | écorces de bouleau et de pin | PBR 1K–4K | JPG, SBSAR | « CC0 » annoncé en tête de site ; **sa page de licence n'a pas pu être lue** : à relire avant usage |
| **3DTextures.me**, **Polyscann** | Textures de sols, bois, pierre ; pas de végétation vue | — | PBR 2K–4K | JPG | **CC0** : « All textures on this site are licensed as CC0 » ([3dtextures.me/about](https://3dtextures.me/about/)) ; « CC0 License » sur [polyscann.com](https://polyscann.com/) |
| **OpenGameArt** — Yughues (*Grass Pack #01*, *Plants textures Pack 01*) | Cartes d'herbe et de plantes de 2011 | — | Basse définition, à écarter pour l'AAA | PNG, 3D | **CC0** ([page](https://opengameart.org/content/plants-textures-pack-01)) mais d'autres lots du même auteur sont CC BY : fiche par fiche |
| **Kenney**, **Quaternius** | Nature en polygones simples | — | **Stylisé**, hors cible | glTF, FBX | CC0 pour Kenney ([kenney.nl/support](https://kenney.nl/support)) ; Quaternius : licence à relire sur sa page |
| **Blendkit** (anciennement BlenderKit) | Modèles de plantes | — | Variable | Blender | « Royalty-free » **ou** CC0 selon l'auteur ([conditions](https://www.blendkit.com/terms-and-conditions-2026/)), compte requis. **Seuls les modèles CC0 sont admis** : la licence « royalty-free » n'a pas été lue en détail, et la redistribution brute dans un dépôt public n'y est pas garantie |
| **Textures.com** | Atlas, plantes 3D | — | Bonne | — | **Refusé**, pour trois raisons ([terms](https://www.textures.com/terms-of-use)) : les téléchargements demandent des crédits payants ; les atlas et la végétation 3D sont du « Special Content » aux droits « much stricter » (« Atlas Scans », « 3D Foliage »), qui ne peut pas être distribué seul ni groupé avec un modèle ; nos fichiers bruts vivent dans un dépôt public. Intégrer le contenu dans le jeu lui-même reste permis |
| **Quixel Megascans / Fab** | Plantes scannées de très haute qualité | — | AAA | — | **Exclu**. Lecture du [EULA Fab](https://www.fab.com/eula) du 17/12/2026 : l'usage n'est **pas** limité à Unreal (« any compatible tools »), mais « You may not resell or redistribute the asset for free on a standalone basis » et le partage ne va qu'aux collaborateurs, en dépôt privé : **incompatible avec notre dépôt public**. À rouvrir seulement si le dépôt devenait privé |
| **ShareTextures** | Feuillages | — | — | — | **Refusé** (16/12, conditions contradictoires) |

### 9.2 Générateurs procéduraux (licence, résultat, sans fenêtre)

Essayés dans Blender 5.2.6 `-b --factory-startup` : installation de l'extension par `bpy.ops.extensions.package_install_files(..., repo='user_default')`, activation par `addon_utils.enable('bl_ext.user_default.<id>')`, génération par opérateur, rendu Workbench en CPU, tout **sans fenêtre**.

| Outil | Licence | Ce qu'on obtient | Sans fenêtre |
|---|---|---|---|
| **Sapling Tree Gen 1.3.4** (extension Blender, Blender ≥ 5.2) | GPL-3.0-or-later (code) | Préréglages `cambridge_oak`, `black_oak` (*Quercus velutina*, américain : écarté), `coast_live_oak` (californien : écarté), `silver_birch`, `white_birch`, `quaking_aspen`, `hill_cherry`, `european_larch`, `small_pine`, `monterey_pine`… **Mesuré** : chêne `cambridge_oak` **890 000 triangles**, bouleau `silver_birch` **320 000** (couronne de cartes de feuilles, tronc à écorce). Rendu crédible pour le chêne et le bouleau ; **pas de hêtre, charme, frêne, noisetier** (à régler à la main) ; armature et vent fournis | **Oui** : `bpy.ops.curve.tree_add(preset='cambridge_oak')` |
| **Modular Tree (MTree) 5.6.0** (extension, Blender ≥ 4.5) | GPL-3.0-or-later | Nœuds de tronc, de branches, de feuilles, **export de pivots pour le vent**. **Mesuré** : préréglage `OAK` **7,5 millions de triangles** (feuilles en géométrie réelle, sans matériau) : branchage très beau, **à réduire** en cartes. Tronc, branches et sous-branches réglables : meilleur candidat pour une **haie** et un **hêtre** à la main | **Oui** : `bpy.ops.mtree.quick_generate(preset='OAK', seed=7)` |
| **EZ-Tree 1.1.0** | MIT (code). Le **paquet npm 1.1.0 embarque** `src/lib/assets/bark/{birch,oak,pine,willow}_*_1k.jpg` (le `README.md` du dossier cite Poly Haven CC0 pour le chêne et le saule, TextureCan pour le bouleau et le pin) et `src/lib/assets/leaves/{ash,aspen,oak,pine}_color.png` **sans aucun crédit** (seul le `LICENSE` MIT) ; le `CHANGELOG` annonce qu'une version plus récente ne livre plus de textures | Préréglages `oak_*`, `ash_*`, `aspen_*`, `pine_*`, `bush_1–3`, treillis ; textures **fournies par l'appelant** : **ne pas exporter les écorces et les quatre feuilles d'origine non créditée**, fournir nos atlas CC0 ; niveaux de détail et export GLB | Par Chromium sans fenêtre (lot `eztree-trial`) |
| **Nœuds de géométrie Blender** (Poly Haven `pine_tree_01`, `fir_tree_01` : leurs `.blend` CC0 sont des exemples de nœuds complets) | CC0 pour les `.blend` de Poly Haven | Résineux paramétriques ; pour un pin sylvestre, la base la plus complète | Oui |
| **Easy Tree**, **Generate Tree Plugin** (extensions) | GPL-3.0-or-later | Arbres rapides, bas polygone : **hors cible** | Oui |
| **Grove** | Payant | **Exclu** (règle : aucun asset acheté) | — |

**Licence des sorties** : la GPL des extensions couvre le code, pas les maillages qu'elles produisent (position courante, à ne pas citer comme avis juridique). **Mais** Sapling embarque ses propres `bark_textures/` et `leaf_textures/` dont la licence n'a pas été lue : **ne pas les réutiliser** sans la lire ; prendre nos écorces et atlas CC0.

### 9.3 Tripo (voir §3.8 pour la marche à suivre ; non répétée ici)

Ce qu'un générateur image → 3D peut apporter à la nature :
- **Utile** : troncs creux, arbres morts, souches, grosses racines, branches brisées, rochers moussus, blocs de pierre à moitié enterrés (le volume sort bien et la texture 4K porte le détail). Image de départ : une photo CC0 ou CC BY d'un vrai tronc (Wikimedia Commons, photos du développeur) plutôt qu'un rendu d'IA ; une ligne au registre avec la photo et sa licence (§3.8). C'est **mieux qu'une source libre** quand on veut une essence précise (tronc de hêtre ou de charme d'une photo d'Europe) et que les scans CC BY de `matousekfoto` ne tombent pas juste.
- **Médiocre** : un arbre entier. Le tronc est bon, la couronne devient une masse feuillue sombre sans ajour (l'exemple CC0 de chêne généré par TRELLIS.2 sur Sketchfab le montre sur la planche contact). Pour les arbres on garde le tronc de Tripo ou d'un scan, et la couronne vient d'un générateur et d'atlas de feuilles scannées.
- **Nul** : herbe, trèfle, fleurs, feuilles en cartes, haies, buissons, mousse fine, fougères. Ce sont des surfaces minces à découpe d'opacité et à translucidité, qu'un maillage plein de 1 M de polygones sans canal alpha ne sait pas porter.

### 9.4 Protocole de scan de feuilles à plat (pour faire nos propres atlas)

But : une feuille ou une tige **à plat, sans ombre, à l'échelle**, pour en tirer couleur, opacité et normales (même forme que les atlas ambientCG).
1. **Matériel** : le téléphone sur son pied ou posé sur un livre, à la verticale au-dessus du fond (ou un scanner à plat, meilleure qualité : un balayage à 600 dpi). Un fond **mat** uni, **gris neutre, blanc ou magenta** (papier), **jamais vert** : un fond vert se confond avec les feuilles vertes, rend le détourage difficile et teinte leurs bords par reflet ; le magenta est loin du vert et du jaune des feuilles, le gris et le blanc sont ceux d'ambientCG et de cgbookcase. Pas de vitre (reflets) sauf pour aplatir une feuille qui gondole : alors une vitre fine et propre, la lumière dessus à l'oblique.
2. **Lumière** : jour couvert, à l'ombre en extérieur, ou deux lampes diffuses de chaque côté (pas de flash, pas de soleil direct). **Aucune ombre portée** : la feuille posée à plat sur le fond, lumière molle venant de plusieurs côtés.
3. **Réglages** : mode photo normal (pas portrait ni HDR), mise au point verrouillée, ouverture/ISO automatiques, résolution maximale, **format JPG ou RAW** ; distance de 40 à 60 cm, objectif principal, téléphone **parallèle** au fond (niveau à bulle de l'appli).
4. **Échelle** : une règle ou un carré de papier de 5 cm posé dans le cadre à côté de la feuille, dans chaque photo, et un **damier de couleur** (ou une carte grise) dans la première photo de la série.
5. **Quantité** : par espèce, **12 à 20 feuilles** différentes (jeunes, moyennes, adultes ; **à l'endroit et à l'envers**, 4 à 6 chacune), **plus** 3 photos en **contre-jour** (la feuille tenue contre une fenêtre claire) pour la translucidité ; aussi 3 à 5 rameaux entiers à plat (pour les haies). **Fin de printemps : feuilles fraîches, vert tendre**, sans insecte ni déchirure marquée (quelques-unes, c'est bien). Cueillir loin des routes ; ne pas prélever d'espèce protégée.
6. **Nom** : un dossier par espèce en latin (`corylus_avellana`), photos nommées `endroit_01.jpg`, `envers_01.jpg`, `contrejour_01.jpg`, avec la date, le lieu, la météo. Les photos sont à nous (le développeur les a prises) : une ligne au registre avec l'auteur et « CC0 » ou « tous droits réservés, usage dans le jeu ».
7. **Ce que fait ensuite l'outil** (lot `leaf-atlas`, à créer) : redresser, découper chaque feuille (le fond uni donne l'opacité), recaler l'échelle sur la règle, étendre les bords (dilatation 8 px), dériver normales et rugosité, assembler en atlas 4K.
8. **Espèces à scanner en premier** (celles sans source) : aubépine, prunellier, sureau, frêne, hêtre (feuille), aulne glutineux, pâquerette, plantain lancéolé, véronique petit-chêne (*V. chamaedrys*) ; noisetier si `Green Leaf 05` n'en est pas un.

### 9.5 Jeu conseillé pour `battle_01` (espèce par espèce)

| Couche / espèce | Source conseillée | Limite | À produire |
|---|---|---|---|
| **Sol** (prairie, chemin, sous-bois) | Poly Haven et ambientCG (`leafy_grass`, `sparse_grass`, `grass_ground`, `forest_ground_04–06`, `forest_leaves_*`, `ScatteredLeaves*`, `Ground037` déjà là) | Répétition visible à grande échelle ; fondu à régler dans Terrain3D | Mélange par hauteur, teinte accordée à l'herbe |
| **Herbe (graminées)** | Atlas ambientCG `Foliage001/006/008` (lames), `002/003/004` (panicules) ; touffes Poly Haven `grass_medium_01/02` | Espèces non nommées ; ambientCG n'est que de l'herbe « de pelouse » pour 001 et 008 | Touffes en cartes cuites par script (3 hauteurs), shader d'herbe |
| **Trèfle** | Sketchfab `ffishAsia` *T. repens* et *T. dubium* (CC0) | Compte Sketchfab ; 1,2 M de triangles à cuire en cartes | Atlas trèfle (feuille à 3 folioles, fleur blanche) |
| **Pâquerette** (*Bellis perennis*) et marguerite | cgbookcase `Marguerite Flower 01` (CC0, 2K, opacité) : c'est la **marguerite** (*Leucanthemum*), grande fleur de prairie, utilisable en fleur isolée ; `ffishAsia` mouron des oiseaux (*Stellaria media*, petites fleurs blanches comme sur la référence de la prairie) | Pas de scan de la vraie pâquerette | **Scan maison** de la pâquerette (protocole 9.4), ou les pâquerettes générées du projet (`PlantGenerator`) en attendant |
| **Bouton d'or / ficaire** | `celandine_01` (Poly Haven, jaune, printemps) ; `ffishAsia` *Ranunculus* (**proxys asiatiques**) | La ficaire n'est pas le bouton d'or ; les renoncules du compte sont asiatiques | Choisir : accepter la ficaire ou scanner |
| **Pissenlit** | Poly Haven `dandelion_01`, atlas `LeafSet020/026`, `ffishAsia` *T. officinale* | — | — |
| **Plantain, véronique, vesce, lamier, fleurs blanches de la prairie** | `ffishAsia` : plantain corne-de-cerf *P. coronopus* (européen), *P. asiatica* (proxy asiatique), vesce *V. sativa*, lamier pourpre *L. purpureum*, mouron *S. media*. **Pas de *Veronica persica*** (anachronique) | Le plantain lancéolé (*P. lanceolata*), le plantain majeur et la véronique petit-chêne manquent | **Scan maison** du plantain lancéolé et de *Veronica chamaedrys* (véronique petit-chêne, indigène) |
| **Mousse** | Poly Haven `moss_01`, `moss_wood`, `ffishAsia` (mousses) | — | — |
| **Litière** | `ScatteredLeaves001–008`, `forest_leaves_*`, atlas `LeafSet012/028` en décalcomanies | — | Décalcomanies de feuilles mortes |
| **Fougère** | Poly Haven `fern_02` (déjà là), `ffishAsia` fougère aigle (*Pteridium*, crosses seulement) | Une seule forme | Fougère aigle étalée à cuire |
| **Noisetier, cornouiller, groseillier, myrtille** | cgbookcase `Green Leaf 05` (ressemble à une feuille de noisetier : à confirmer), `Redcurrant Leaf`, `Bilberry Leaf`, `Bush Leaf 01`–`06` ; atlas `LeafSet018` (type cornouiller) ; `ffishAsia` cornouillers (**proxys asiatiques**) | Feuilles isolées seulement, pas de rameau ni de port | Assembler les feuilles en atlas de rameaux ; scan maison pour confirmer |
| **Ronce** | `ffishAsia` *Rubus hirsutus* (`14111c88dc994402a6318f6c1ba1b6f6`, CC0, 0,5 M de triangles) : un vrai *Rubus*, meilleur proxy que le rosier (asiatique, à folioles et épines proches) | Espèce japonaise, pas *R. fruticosus* | Arceaux MTree + folioles de la ronce scannée |
| **Aubépine, prunellier, sureau** | **Trou.** Aucun scan d'Europe ; les *Prunus* de `ffishAsia` sont des fruitiers japonais (prunier, abricotier, cerisier), pas le prunellier | — | Scan maison des feuilles ; haie par MTree (branchage) + atlas |
| **Chêne** | **Sapling** `cambridge_oak` ou MTree + feuilles `LeafSet016` (atlas) et `Oak Leaf 01`–`06` de cgbookcase (recto et verso) + écorce `jolcham_oak_bark_01` | 0,9 M de triangles bruts : réduire en 3 LOD + impostor | Arbre de jeu, translucidité des feuilles |
| **Bouleau** | **Sapling** `silver_birch` (*Betula pendula*) + feuille scannée ; écorce : **cgbookcase `Birch Bark 01` (CC0, 6K)** | Les textures d'écorce de Sapling : licence non lue, non utilisées | Feuille de bouleau (scan maison) |
| **Hêtre** | MTree ou Sapling réglé à la main + atlas `LeafSet024` (type hêtre) ; tronc : scan CC BY `matousekfoto` ou Tripo d'après photo | Pas de préréglage ; écorce lisse grise | Arbre de jeu ; écorce du hêtre |
| **Charme** | Atlas `LeafSet014` (type charme) + générateur ; souche : `matousekfoto` charme déraciné (CC BY) | Pas de préréglage | Arbre de jeu |
| **Frêne** | EZ-Tree `ash_*` (MIT) + **feuilles composées à scanner** | Aucun atlas de frêne | Scan maison des feuilles |
| **Pin sylvestre** | Poly Haven `pine_tree_01`/`pine_sapling_*` (CC0) + `PineNeedles001`, `knotted_pine_bark` ; ou Sapling `small_pine` ; scans `ffishAsia` du pin rouge du Japon *P. densiflora* (**proxy asiatique**, voisin du pin sylvestre) pour l'écorce et les aiguilles | Espèce du modèle Poly Haven non vérifiée ; 17 M de triangles à réduire | Réduire en LOD + impostors |
| **Aulne** (bord de l'eau) | `ffishAsia` *Alnus sieboldiana* (`d6f53bd8e3ee440e8e95ead42066587f`, **proxy asiatique**, même genre) | Espèce japonaise | Scan maison des feuilles de l'aulne glutineux |
| **Troncs, souches, racines, bois mort** | Poly Haven (`dead_tree_trunk*`, `tree_stump_02`, `root_cluster_*`), scans CC BY `matousekfoto`/`tomdee` (identifiants en 9.1), **Tripo** d'après photo CC0 (§9.3) | CC BY : attribution | — |

**Décision demandée au développeur** : (1) créer un compte Sketchfab gratuit pour télécharger les scans de `ffishAsia` (CC0) et de `matousekfoto` (CC BY) ; (2) accepter le proxy ficaire pour le bouton d'or et le plantain d'Asie, ou faire un scan de fin de printemps (9.4) ; (3) lancer le lot `leaf-atlas` pour aubépine, prunellier, sureau, frêne, hêtre, aulne, pâquerette, plantain lancéolé et véronique petit-chêne, en confirmant d'abord si `Green Leaf 05` de cgbookcase est bien le noisetier.
