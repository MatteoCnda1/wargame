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

### 2.3 Coups au corps à corps

- **Traces d'arme** : pendant la fenêtre active d'une attaque, on lance des rayons entre la position précédente et la position actuelle de la lame (de la garde à la pointe).
- **Hitboxes par zone** (tête, torse, bras, jambes), attachées aux os du squelette.
- Plus précis que de simples zones de collision, et indispensable pour le futur combat directionnel.

### 2.4 Navigation (Recast via NavigationServer3D)

- **Navmesh** : calculé à partir de Terrain3D (outil de génération intégré) et des obstacles statiques.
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

## 6. Outils de développement

**Règle : rien ne s'ouvre sur l'écran du développeur.** Il travaille sur la même machine, donc tout tourne en headless ou sur un écran virtuel.

| Besoin | Outil |
|---|---|
| Moteur | Godot 4.7.2 dans `~/.local/opt/godot-4.7.2/`, commande `godot` dans `~/.local/bin` |
| Import | `godot --headless --path . --import` |
| Tests de logique et de configuration | `godot --headless --path . --script res://tests/run_tests.gd`. Lance chaque méthode `test_*` des suites `tests/unit/test_*.gd` (sous-classes de `TestSuite`) ; code de sortie 1 en cas d'échec. |
| Captures d'images | `tools/render_offscreen.sh capture <scène> <dossier>` : écran X virtuel (Xvnc) rendu par le vrai GPU NVIDIA, images en PNG via le Movie Maker de Godot |
| Lancement de vérification | `tools/render_offscreen.sh run <scène> [images]`, puis chercher `SCRIPT ERROR` / `ERROR` dans le log |
| Mesure de performance | Dans le moteur (temps GPU et CPU par image). Le FPS sur l'écran virtuel est plafonné par la copie vers Xvnc et ne sert pas de mesure. La scène de bench arrive en phase 3. |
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
