# Wargame — Plan d'action

> Version 0.1 — 11/12/2026. Pas de deadline : on avance phase par phase, et **chaque phase se termine par quelque chose de jouable**, vérifié selon ses critères de fin.

## Ce qui change par rapport à ton ordre initial

Ton ordre : carte → modèles 3D → déplacements et actions → sons et musique → caméra 1re personne.

| Changement | Pourquoi |
|---|---|
| **Caméra et déplacements avant les modèles** | Il faut pouvoir se déplacer pour tester la carte. La caméra 1re/3e personne passe donc en phase 2 au lieu de la fin. |
| **Gameplay avec des formes simples avant les vrais assets** (*greybox*) | Les modèles dépendent des animations, et les animations dépendent du gameplay. Produire les assets avant de savoir quels coups, armes et ordres existent, c'est les refaire plus tard. |
| **Test de performance « 150 soldats » dès la phase 3** | C'est le plus gros risque technique. On le mesure avant d'investir dans les assets. |
| **Sons provisoires dès le combat** | Un coup sans son ne se ressent pas. La vraie passe audio reste après les modèles, comme tu le voulais. |

## Vue d'ensemble

| Phase | Contenu | Taille |
|---|---|---|
| 0 | Fondations | S |
| 1 | La carte | M |
| 2 | Le joueur (formes simples) | M |
| 3 | Armées et IA (formes simples) + bench 150 | L |
| 4 | Pipeline d'assets et vrais soldats | L |
| 5 | Combat complet (distance, compétences, loot, VFX) | L |
| 6 | Son et musique | M |
| 7 | Modes de jeu et Faveur du public | L |
| 8 | Fortifications, destruction, construction | L |
| 9 | Monde vivant et finitions | M |
| 10 | Multijoueur | XL |

S, M, L, XL donnent l'effort relatif, pas une durée.

---

## Phase 0 — Fondations ✅ (11/12/2026)

- [x] Installer Godot **4.7.2-stable** (somme SHA-512 vérifiée), commande `godot` disponible.
- [x] Créer le projet : rendu Forward+, Jolt, avertissements de typage GDScript activés, `.gitignore`, `.gitattributes` pour Git LFS.
- [x] Installer les plugins **Terrain3D 1.1.0**, **LimboAI 1.8.1** et **EffekseerForGodot4 1.80.7**, avec uniquement les binaires Linux et Windows x86_64.
- [x] **Tester Effekseer** : 3 effets d'exemple s'affichent sous Godot 4.7.2 et Linux, sur la RTX 2050.
- [x] Scène de test `tests/sandbox/sandbox.tscn` : caméra libre de debug, overlay de performance (F3), caisses Jolt, effets Effekseer.
- [x] Exécuteur de tests headless (`tests/run_tests.gd`) et suite de la phase 0 : 16 vérifications au vert.
- [x] Rendu hors écran (`tools/render_offscreen.sh`) : vérifications visuelles sans ouvrir de fenêtre.
- [ ] ~~Serveur MCP Godot~~ : reporté, voir [TECH.md §6](TECH.md#6-outils-de-développement).

**Critères de fin** : atteints. Le projet s'importe sans erreur, les 3 plugins se chargent, l'effet Effekseer s'affiche, la scène de test tourne (144 FPS, plafonnés par la synchro verticale, sur la RTX 2050), et Claude lance et vérifie le jeu en headless.

## Phase 1 — La carte (bataille rangée, 1 km²)

- Carte Terrain3D faite main : collines, une rivière avec un gué, une forêt, une plaine centrale pour la bataille.
- Textures CC0 (herbe, terre, boue, roche, chemin), empaquetées pour Terrain3D, mélangées selon la pente.
- Végétation : herbe et buissons avec l'outil d'instanciation de Terrain3D, arbres et rochers.
- Lumière réaliste : soleil, ciel, brouillard volumétrique, illumination globale, occlusion ambiante.
- Navmesh calculé sur la carte. Choix du mode de collision Terrain3D ([TECH.md §2.6](TECH.md#26-terrain-destruction-et-voxel)).
- Première mesure de performance.

**Critères de fin** : on se balade en caméra libre sur toute la carte ; le navmesh la couvre (chemin valide d'un bout à l'autre) ; au moins 30 fps sur la RTX 2050 en réglages bas.

## Phase 2 — Le joueur (formes simples)

- Mannequin provisoire (humanoïde CC0), avec un vrai squelette humanoïde dès le départ.
- **Caméras 1re et 3e personne** avec changement à la volée. Choix entre une caméra maison et phantom-camera.
- Locomotion : marche, course, sprint avec endurance, saut, accroupi.
- **Combat V1 épée et bouclier** : attaque légère (3 coups enchaînés), attaque lourde, blocage, esquive, traces d'arme, hitboxes par zone, PV et endurance, dégâts par zone et par armure.
- Mort avec ragdoll Jolt. Mannequin d'entraînement et adversaire simple.
- Sons provisoires (impacts, pas, souffle).
- **Figer la liste des animations V1** ([ASSET_PIPELINE.md §4](ASSET_PIPELINE.md#4-squelette-et-animations)).

**Critères de fin** : un duel contre un adversaire simple est jouable et lisible en 1re comme en 3e personne ; des tests headless couvrent le calcul des dégâts.

## Phase 3 — Armées et IA (formes simples)

- Scène `Unit` commune au joueur et aux bots, avec un contrôleur interchangeable.
- Soldat IA avec un arbre de comportement LimboAI : formation → repérer → engager → combattre → repli.
- Escouades, formations (ligne, colonne, cercle, mur de boucliers), recherche de chemin par escouade.
- **Ordres** : raccourcis clavier, roue d'ordres, **vue tactique** (clic sur la carte).
- Commandant IA (scores d'utilité).
- **Bataille rangée v0** : 2 armées de 75 soldats, victoire au dernier survivant. À sa mort, le joueur prend le contrôle d'un soldat.
- **Bench « 150 soldats »** et premiers niveaux de détail (IA et animations).

**Critères de fin** : une bataille 75 contre 75 est jouable du début à la victoire ; les ordres changent visiblement l'issue ; la cible de performance est atteinte ([TECH.md §3](TECH.md#3-budget-de-performance)).

## Phase 4 — Pipeline d'assets et premiers vrais soldats

- **Accès à distance au PC maison (Windows)** : réveil par le réseau (Wake-on-LAN) et serveur OpenSSH Windows, pour que Claude lance les générations à distance et rapatrie les résultats.
- Sur le PC maison : installer Forge (fork Classic), ComfyUI avec CHORD, TRELLIS.2, et vérifier qu'ils tiennent dans 16 Go de VRAM.
- Mettre Blender à jour (5.x), installer MPFB2 et le skill `cc-blender-skill`.
- Base humaine MPFB2, rig et retargeting des animations V1 (Quaternius, Mixamo).
- **Un épéiste complet**, avec 2 variantes d'armure : épée, bouclier, tabard et blason paramétrables par armée.
- Remplacer les formes simples dans la bataille de la phase 3.
- Créer `assets/LICENSES.md` et le tenir à jour.

**Critères de fin** : la bataille de la phase 3 tourne avec de vrais soldats animés, et le bench tient toujours la cible ; le pipeline est documenté et rejouable.

## Phase 5 — Combat complet

- **Arc et arbalète** : balistique, flèches plantées et récupérables, munitions, tir de l'IA (précision selon la difficulté).
- Classes archer et arbalétrier : modèles, animations, comportement en escouade.
- **Compétences V1** ([GDD §4.4](GDD.md#44-compétences-couche-rpg)), armures et types de dégâts.
- **Loot** : ramasser armes, boucliers et carquois ; inventaire simple.
- **Effets Effekseer** : étincelles, sang, poussière, éclats. Ralenti à l'impact et vibration de caméra.

**Critères de fin** : une bataille mixte (épéistes, archers, arbalétriers) est lisible et satisfaisante, et un tir d'archer bien placé se ressent.

## Phase 6 — Son et musique

- Passe audio complète : effets sonores, ambiances, cris et ordres, mixage 3D (distance, occlusion).
- Musique adaptative à trois niveaux (calme, tension, combat).

**Critères de fin** : une bataille jouée les yeux fermés permet de deviner ce qui se passe.

## Phase 7 — Modes de jeu et Faveur du public

- **Faveur du public et sponsors** : barème, paliers, coffres avantageux ou piégés ([GDD §6](GDD.md#6-faveur-du-public-et-sponsors)).
- **Arène 1v1** (carte de l'arène).
- **Hunger Games** : carte de 2 × 2 km, zone qui se resserre, loot dispersé, sponsors.
- **Tournoi** : tableau éliminatoire.
- Menus, déroulement d'une partie (choix du mode, de l'armée, de la carte), écran de fin.
- **Générateur de cartes v1** (relief, rivière, forêts, avec une graine).

**Critères de fin** : les 4 modes sont jouables du menu à l'écran de fin ; un coffre piégé a déjà retourné une partie.

## Phase 8 — Fortifications, destruction, construction

- Pièces modulaires destructibles (palissade, barricade, porte, mur en bois), avec 3 états et des débris Jolt.
- Construction par le joueur et les bots : pieux, barricade, pavois.
- **Fossés et tranchées** : modification à chaud du terrain Terrain3D, recalcul local de la collision et du navmesh.
- **Essai godot_voxel** pour la sape et les galeries, dans un volume isolé. On décide ensuite si ça entre dans le jeu.

**Critères de fin** : on fortifie une position avant l'assaut, l'ennemi la détruit, et les bots recalculent leurs chemins.

## Phase 9 — Monde vivant et finitions

- Cycle jour/nuit (Sky3D), météo (pluie, brouillard, effet sur la visibilité et la boue).
- Options graphiques complètes, sauvegarde des réglages, reconfiguration des touches.
- Passe de performance et de finition visuelle.
- Envisager la montée de version vers Godot 4.8.x (ou la suivante).

## Phase 10 — Multijoueur

- netfox : un joueur héberge la partie (listen server), puis serveurs dédiés.
- Jusqu'à 5 joueurs, un par armée, avec leurs bots. Prédiction côté client et compensation de latence pour la mêlée.

## Plus tard

Combat directionnel, cavalerie, sièges (béliers, échelles, tours, trébuchets), moral et déroute, build Windows, campagne.
