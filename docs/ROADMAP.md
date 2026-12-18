# Castle Reconquest — Plan d'action

> Version 0.1 — 11/12/2026. Pas de deadline : on avance phase par phase, et **chaque phase se termine par quelque chose de jouable**, vérifié selon ses critères de fin.
>
> **Lots et dépendances** : depuis le 13/12/2026, le contenu des phases est découpé en lots dans [WORK_PLAN.md](WORK_PLAN.md). Un lot démarre dès que les lots dont il dépend sont faits, sans attendre la fin de la phase précédente (`python3 -I tools/work_plan.py` liste ce qui est prêt).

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
| 0 | Fondations ✅ | S |
| 1 | La carte ✅ | M |
| 1b | Rendu de la carte (en partie faite, reprise après la phase 2) | M |
| 2 | Le joueur (formes simples) ✅ | M |
| 2b | Armes réalistes et tir à l'arc et à l'arbalète (formes simples) | M |
| 3 | Armées et IA (formes simples) + bench 150 | L |
| 4 | Pipeline d'assets et vrais soldats | L |
| 5 | Combat complet (distance, compétences, loot, VFX) | L |
| 5b | IA stratégique : vraies manœuvres de bataille | L |
| 6 | Son et musique | M |
| 7 | Modes de jeu et Faveur du public | L |
| 8 | Fortifications, destruction, construction | L |
| 8b | Sièges et mode Siège | XL |
| 9 | Monde vivant et finitions | M |
| 10 | Multijoueur | XL |

S, M, L, XL donnent l'effort relatif, pas une durée.

---

## Phase 0 — Fondations ✅ (11/12/2026)

- [x] Installer Godot **4.7.2-stable** (somme SHA-512 vérifiée), commande `godot` disponible.
- [x] Créer le projet : rendu Forward+, Jolt, avertissements de typage GDScript activés, `.gitignore`, `.gitattributes` pour Git LFS.
- [x] Installer les plugins **Terrain3D 1.1.0**, **LimboAI 1.8.1** et **EffekseerForGodot4 1.80.7**, avec uniquement les binaires Linux et Windows x86_64.
- [x] **Tester Effekseer** : 3 effets d'exemple s'affichent sous Godot 4.7.2 et Linux, sur la RTX 2050.
- [x] Scène de test `tests/sandbox/sandbox.tscn` : caméra libre de debug, overlay de performance (F12), caisses Jolt, effets Effekseer.
- [x] Exécuteur de tests headless (`tests/run_tests.gd`) et suite de la phase 0 : 16 vérifications au vert.
- [x] Rendu hors écran (`tools/render_offscreen.sh`) : vérifications visuelles sans ouvrir de fenêtre.
- [ ] ~~Serveur MCP Godot~~ : reporté, voir [TECH.md §6](TECH.md#6-outils-de-développement).

**Critères de fin** : atteints. Le projet s'importe sans erreur, les 3 plugins se chargent, l'effet Effekseer s'affiche, la scène de test tourne (144 FPS, plafonnés par la synchro verticale, sur la RTX 2050), et Claude lance et vérifie le jeu en headless.

## Phase 1 — La carte (bataille rangée, 1 km²)

- [x] Carte Terrain3D décrite dans un fichier de données (`battle_01_layout.tres`) et construite par `tools/build_map.gd` : collines, falaises, une rivière avec un gué, une route, deux grottes traversantes, des forêts, une plaine centrale pour la bataille.
- [x] Textures CC0 (herbe, terre, boue, roche, chemin, lit de rivière, sous-bois), empaquetées pour Terrain3D, mélangées selon la pente.
- [x] Arbres : chênes et pins générés (`tools/build_vegetation.gd`, 3 niveaux de détail), répartis par des règles de données (`ScatterRule`) avec l'instancieur de Terrain3D, environ 1 370 arbres, collision des troncs.
- [x] Herbe sur le GPU autour de la caméra, densité et couleur selon la texture du sol.
- [x] Grottes : maillage, collision, matériau triplanaire avec occlusion, entrées habillées de rochers CC0.
- [ ] Buissons et semis de rochers sur la carte (optionnel).
- [x] Lumière : soleil, ciel, brouillard, et préréglages graphiques bas et haut appliqués par l'autoload `Graphics` (`--graphics low|high`). Le haut ajoute SSAO, SSIL, SDFGI, le brouillard volumétrique, des ombres plus lointaines et une herbe plus dense. Les grottes ont une lumière d'appoint qui monte avec la profondeur, la même dans les deux préréglages ([TECH.md §3](TECH.md#3-budget-de-performance)).
- [x] Navmesh calculé sur la carte en carrés de 64 m, sols des grottes compris, troncs comme obstacles. Les tests vérifient un chemin d'un bout à l'autre de la carte, le passage de la rivière par le gué, la traversée des deux grottes, et qu'aucun tronc n'est sur le navmesh ([TECH.md §2.4](TECH.md#24-navigation-recast-via-navigationserver3d)). Collision Terrain3D : `FULL_GAME`, pour que les bots aient le sol partout.
- [x] Mesure de performance en 1080p sur la RTX 2050 ([TECH.md §3](TECH.md#3-budget-de-performance)) :
  - préréglage bas : 7,5 ms GPU en moyenne, 8,9 ms au pire (environ 130 fps pour la carte seule) ;
  - préréglage haut : 23,4 ms en moyenne, 29,1 ms au pire (environ 43 fps).
- [x] Relecture complète de la phase par un second modèle (Fable 5.2) : 16 remarques, 13 corrigées. Restent les identifiants qui changent dans le `.tscn` à chaque reconstruction, et deux améliorations de tests.

**Critères de fin** : on se balade en caméra libre sur toute la carte ; le navmesh la couvre (chemin valide d'un bout à l'autre) ; au moins 30 fps sur la RTX 2050 en réglages bas.

**Phase terminée le 11/12/2026** :
- la caméra libre se lance avec `tests/map_view/battle_01_view.tscn` ;
- les tests vérifient le navmesh de bout en bout, par le gué et à travers les deux grottes ;
- en préréglage bas, la carte seule tourne à environ 130 fps.

Les buissons et semis de rochers passent à la phase 1b.

## Phase 1b — Rendu de la carte (proposée, à placer avec l'utilisateur)

> **Décision du 11/12/2026** : on termine les deux chantiers en cours (entrées de grotte, sous-bois en préréglage haut), puis on passe à la phase 2. Le reste de la 1b est repris plus tard, pour qu'on puisse juger la carte en s'y promenant. Ce reste comprend le sol, le vent commun, les roseaux, les fleurs et le buisson, ainsi que tout ce qui demande le PC fixe.

Constat honnête après la phase 1 : la carte est jouable et tient le budget, mais elle a l'air d'un prototype propre, pas d'un jeu AAA. Les écarts principaux :
- **Relief** : bruit et formes analytiques, sans érosion. Les collines sont molles, sans ravines, éboulis ni dépôts.
- **Sol** : une texture qui se répète, peu de variation à grande échelle, des falaises texturées par étirement.
- **Arbres** : générés, lisibles de loin, mais pauvres de près. Ni sous-bois ni impostors pour les forêts lointaines.
- **Herbe** : une seule espèce, uniforme, sans fleurs ni touffes variées.
- **Ciel et eau** : un ciel sans nuages, une eau basique.
- **Décor** : pas d'objets (clôtures, ruines, chemins usés, décalcomanies de boue).

**Sans le PC maison** (technique, possible tout de suite sur le portable) :
- [x] **Érosion** hydraulique par gouttes dans `TerrainBuilder` (`TerrainErosion`, réglages dans `game/data/terrain/erosion_temperate.tres`), sur le relief naturel avant la rivière, les routes et les grottes. Elle produit les masques d'écoulement et de dépôt qui pilotent les textures ([TECH.md §2.6](TECH.md#26-terrain-destruction-et-voxel)). Pas d'érosion thermique : elle aurait aplani les falaises voulues. Reste en option : partir d'un vrai relief de l'IGN (RGE ALTI, Licence Ouverte).
- [x] **Sol** :
  - [x] trois couches CC0 de plus : éboulis dans les ravines et au pied des pentes, herbe caillouteuse sur les pentes décapées, roche moussue sur les faces nord ;
  - [x] mélange par hauteur et anti-répétition de Terrain3D (variation macro, « dual scaling » en préréglage haut seulement : 1,1 ms en bas) ;
  - [x] variation de couleur à grande échelle tirée des masques d'érosion (herbe sèche et grasse, dépôts, zones arrachées) ;
  - [x] terre humide et sombre près de l'eau et aux gués, plaques d'herbe usée discrètes (`GroundStyle`, [TECH.md §2.6](TECH.md#26-terrain-destruction-et-voxel)).
- [x] **Falaises et rochers** : environ 320 rochers scannés CC0 (Poly Haven) sur les pentes de 20 à 55°, avec collision et découpe du navmesh (règle `slope_rocks`).
- [x] **Atmosphère** : ciel procédural avec cumulus et cirrus sur un dôme courbé, disque solaire, étalonnage par LUT 3D (Gemini, relu par Codex). Vent commun à l'herbe, aux roseaux, aux fleurs, aux fougères et aux arbres : paramètres globaux de shader, réglés par `wind_temperate.tres`, avec des rafales qui traversent la carte. Le sous-bois presque noir en préréglage haut (SDFGI) est réglé.
- [x] **Rivière** : courant en deux couches selon la profondeur, lit visible au gué, fin liseré d'écume, reflets du ciel (Codex, relu et contre-relu par Fable). Roseaux et massettes le long des berges, jamais dans le gué (générés, `PlantGenerator`).
- [x] **Végétation basse** : environ 11 500 fougères en touffes (Codex puis Sonnet, relu par Fable) ; sur la carte de la 1b : trois espèces d'herbe (prairie, herbe sèche haute, fines touffes) sans herbe sur les routes, gués et entrées de grotte, quatre fleurs en plaques, un vrai buisson (336, aux lisières), des souches procédurales qui se voient (97) et les branches mortes.
- [x] **Entrées de grotte** : ouvertures enfoncées dans une paroi rocheuse, profil irrégulier, surplomb de rochers, racines et fougères, brume, boisage pour le passage de la crête (fusionnées le 12/12/2026, `b8e63ac`).
- [ ] **Impostors octaédriques** pour les arbres lointains : des forêts denses sans exploser le budget. **Reporté.** Une première version (branche `t3/octahedral-tree-impostors`, non fusionnée) a été jugée « à refaire » par la relecture : arbres à l'envers, trop sombres, trop étroits, en double avec le LOD2, cuisson non reproductible. Mesure : sur `battle_01` (≈ 1 700 arbres), elle ne fait gagner aucun temps GPU. À reprendre quand les forêts seront plus denses ou quand le bench le justifiera, avec les 16 remarques de la relecture (`docs/REVIEWS.md`, 11/12/2026). À vérifier avant : le fondu entre LOD des arbres actuels marche-t-il vraiment ? Nos shaders écrivent `ALPHA`, ce qui peut écraser le tramage de Godot.

**Avec le PC maison** (Forge, TRELLIS.2 ; l'accès à distance prévu en phase 4 serait avancé) :
- [ ] **Arbres de meilleure qualité** : Blender avec MTree (gratuit) et des feuilles scannées, ou des arbres scannés sous licence libre. Les règles de répartition actuelles restent.
- [ ] **Objets médiévaux** (clôtures, ruines, charrettes, palissades) avec TRELLIS.2. Grottes habillées de roche scannée.
- [ ] **Boucles dream-loop** sur 4 à 5 points de vue fixes, avec des captures cibles faites par Forge ([ASSET_PIPELINE.md §3.5](ASSET_PIPELINE.md#35-rendus-de-qualité--la-boucle-dream-loop)).

**Cible visuelle de la nature (demande du développeur du 17/12/2026)** : le sol, les plantes, l'herbe et les arbres doivent être **vraiment réalistes**, au niveau de deux images de référence qu'il a données : une lisière de forêt (buissons feuillus denses, herbe grasse de longueurs variées, bord de chemin pierreux, soleil bas filtré par les arbres, brume au fond) et une prairie de colline (herbe courte, dense et très verte en touffes, petites fleurs blanches, trèfle, rochers à moitié enterrés, brume lointaine). Les images restent hors du dépôt, car leurs droits sont inconnus : `scratchpad/refs/nature/`.
- **Saison de `battle_01`** : fin de printemps, verte. Herbe grasse et dense, trèfle et fleurs (pâquerettes, boutons d'or), feuillage plein ; l'herbe sèche ne reste qu'en petites plaques sur les crêtes exposées (décision du 17/12/2026, GDD §14).
- **Rendu « cinéma »** : léger en partie (brume, rayons de soleil, halo, flou seulement très loin, pour bien voir les ennemis), fort hors partie (écran titre, ralentis, caméra libre) (décision du 17/12/2026, GDD §14).
- **Réalisme** : des espèces d'Europe de l'Ouest des XIVe et XVe siècles. Graminées de pâture et de prairie de fauche, trèfle, pâquerette, bouton d'or, pissenlit, plantain ; mousse, fougère et litière de feuilles en sous-bois ; noisetier, ronce, aubépine, prunellier, sureau et cornouiller en lisière et en haie ; chêne, hêtre, charme, frêne, bouleau, pin sylvestre et aulne au bord de l'eau.
- **Méthode** : la boucle dream-loop sur des points de vue fixes, dont deux au cadrage des références. Captures côte à côte à chaque passe, jugées par le développeur. Chaque passe repasse le bench des 150 soldats, sur n4 pour le préréglage haut et sur le portable pour le bas.
- **Lots** (WORK_PLAN) : `nature-sources` (recherche des plantes et arbres scannés utilisables hors Unreal), `nature-light` (lumière et atmosphère), `ground-cover` (herbe et couvre-sol), `shrubs-hedges` (buissons et haies), `better-trees` (arbres).
- **À terme, tout ce qui fait la qualité d'image** (demande du développeur du 17/12/2026 : « il faut vraiment que le jeu soit magnifique ») : ray tracing (éclairage, réflexions, ombres) si Godot 4.7 l'expose ou par extension, upscaling, flou de mouvement, ombres de contact, effets de lentille. Lot `image-quality-study` : ce qui est possible, ce que ça coûte, ce qui demanderait de changer de version du moteur (la stack est figée, à décider avec lui).

**Garde-fou** : chaque passe repasse le bench. En réglages bas sur la RTX 2050, la carte doit rester sous 10 ms GPU, pour laisser la place aux 150 soldats.

**Critères de fin** : sur 5 points de vue de référence, les captures soutiennent la comparaison avec des captures de jeux récents du genre, jugées par l'utilisateur. Le budget de performance est tenu.

## Phase 2 — Le joueur (formes simples) ✅ (13/12/2026)

> **Phase close le 13/12/2026** par le développeur, après l'écoute des sons (« nickel »). Commencée le 12/12/2026, branche `phase-2-joueur`.

**État au 13/12/2026.** Tout le contenu de la phase est fusionné dans `phase-2-joueur` (`e867974`). La relecture complète de fin de phase a conclu « la phase close après corrections » ; les corrections sont faites sur `t3/phase2-end-fixes` (3 580 tests réussis sous Linux, 0 échec) :
- le cœur : unité, commandes, combat, résolveur de fin de tick, caméras ;
- l'IA de duel, **indépendante de l'ordre de traitement des unités** (instantané de fin de tour, trace identique tick par tick dans les deux ordres) ;
- le mannequin humain `UnitVisual` : coups redessinés, ragdoll, armes qui tombent, vue 1re personne avec le bouclier, **couleur des armées**, bouclier dessiné par-dessus le monde (la tête de l'adversaire ne le traverse plus) ;
- les morts selon le coup mortel ;
- **les collisions des équipements et les réactions aux coups** (`t3/phase2-collisions-reactions`, [TECH.md §5.1](TECH.md#51-contrat-de-la-phase-2--simulation-et-présentation)) : bouclier solide dans la simulation (la tête ne le traverse plus), chocs de boucliers, poussée et vacillement selon le coup, réactions de présentation en table de données, secousse de caméra, dos du bouclier modelé ;
- les sons du combat ;
- les corrections des grottes (phase 1b) ;
- les corrections de fin de phase : un coup ne traverse plus un mur, les 10 mutations survivantes de la relecture sont tuées, benchs d'unités à type explicite (`greybox` ou `mannequin`), docs corrigées ([TECH.md §5.1](TECH.md#51-contrat-de-la-phase-2--simulation-et-présentation), « Changements depuis 3712bba »).

Chaque partie a été relue par Fable. Depuis le 12/12 au soir, les relectures sont allégées, à la demande du développeur ; le détail est dans [REVIEWS.md](REVIEWS.md). Les vidéos et sons de démonstration sont rassemblés hors dépôt pour la revue humaine.

Avant la clôture :
- les tests Windows : **faits le 13/12/2026** sur le PC fixe (Windows 11, RTX 4070 Super, `WINDOWS_PC=n4 tools/windows_pc.sh sync <commit> && WINDOWS_PC=n4 tools/windows_pc.sh tests`) au commit `e6d05b4` : 5 662 sur 5 663. Le seul échec, « every corpse is frozen (side) » (`test_phase2_deaths.gd`, un pantin pas encore immobile après 7 s), ne se reproduit pas : 3 passages sur 3 de cette suite seule. C'est de la présentation (ragdoll Jolt), pas la simulation, mais le test est fragile sous charge : élargir sa fenêtre ou son seuil d'immobilité. Le déterminisme Linux / Windows reste à comparer (phase 3, tâche 6) ;
- l'écoute et le visionnage par le développeur : **faits le 13/12/2026**, sons validés. **La garde de 1re personne par défaut** est « bord sous les yeux » (choisie le 13/12/2026 ; F10 dans `duel_greybox` bascule vers la garde haute) ;
- les défauts connus, **reportés en phase 3** : le test fragile des pantins sous Windows ci-dessus ; des morts encore raides (mannequin) ; **150 mannequins avec IA et niveaux de détail mélangés coûtent 13,8 à 15,0 ms par tick** (21,6 à 23,3 ms tous au niveau 0) : la cible n'est pas tenue, c'est la première tâche de la phase 3 ; l'IA de duel lit l'adversaire avec un tick de retard garanti (indépendance à l'ordre) ; mesurée sur 3 fois plus de graines, sa défense est la même qu'avant (légers 15 / 25 / 41 % contre 15 / 27 / 42 %, lourds en difficile 71 % contre 64 %), les `.tres` n'ont pas bougé ([TECH.md §5.3](TECH.md#53-ladversaire-simple-du-duel)).

- Mannequin provisoire (humanoïde CC0), avec un vrai squelette humanoïde dès le départ.
- **Caméras 1re et 3e personne** avec changement à la volée. Choix entre une caméra maison et phantom-camera.
- Locomotion : marche, course, sprint avec endurance, saut, accroupi.
- **Combat V1 épée et bouclier** : attaque légère (3 coups enchaînés), attaque lourde, blocage, esquive, traces d'arme, hitboxes par zone, PV et endurance, dégâts par zone et par armure.
- Mort avec ragdoll Jolt. Mannequin d'entraînement et adversaire simple.
  - [x] **Adversaire simple** : `DuelAIController` (perception → décision → action), trois difficultés en `.tres` (`game/data/ai/`), déterministe à la graine, intégré à `duel_greybox.tscn` (F8 : IA ou mannequin, F9 : difficulté) et démo IA contre IA (`tests/duel/duel_ai_vs_ai.tscn`). Voir [TECH.md §5.3](TECH.md#53-ladversaire-simple-du-duel).
- [x] Sons provisoires (impacts, pas, souffle) : **faits le 12/12/2026, validés à l'écoute le 13/12/2026**. 119 sons CC0 (pas sur herbe, terre et pierre ; swings léger et lourd ; chair, gambison, mailles et plaques sous une lame, un contondant ou une pointe ; coups bloqués sur bois ou métal ; efforts, douleur, mort, souffle d'épuisement ; saut, réception, chute du corps), bus `SFX`, `Voice`, `Ambient`, `Music` et `UI`, nœud `UnitAudio` sur chaque unité, plafond de voix par catégorie. Mesuré avec 150 unités : environ 0,14 ms par tick en marche, 0,05 ms au combat ([TECH.md §5.4](TECH.md#54-sons-du-combat-phase-2-provisoires)). La vraie passe audio est en phase 6.
- [x] **Figer la liste des animations V1** : figée le 12/12/2026 ([ASSET_PIPELINE.md §4](ASSET_PIPELINE.md#4-squelette-et-animations)).

**Critères de fin** : un duel contre un adversaire simple est jouable et lisible en 1re comme en 3e personne ; des tests headless couvrent le calcul des dégâts.

**Phase terminée le 13/12/2026** : critères atteints. Le duel se joue en 1re et 3e personne, au clavier-souris comme à la manette, contre une IA à trois difficultés (`tests/duel/duel_greybox.tscn`). Les tests headless passent : 5 663 sous Linux, 5 662 sur 5 663 sous Windows (l'échec restant est le test fragile des pantins). La relecture de fin de phase est faite et ses corrections sont fusionnées.

## Phase 2b — Armes réalistes et tir (avancée le 13/12/2026)

Décidé avec le développeur le 13/12/2026 : on avance avant la phase 3 ce qui ne risque pas d'être refait.
- **Les armes** sont des objets fixes, sans squelette ni animation.
- **Le tir en formes simples** sert à concevoir l'IA, les formations et les ordres de la phase 3 avec des archers déjà présents.

Les personnages réalistes complets restent après le bench de la phase 3.

1. **Armes réalistes du XIVe–XVe siècle**, modélisées par script dans Blender (`tools/blender/`, rejouable) aux dimensions historiques, avec des textures PBR CC0 (bois, acier, cuir) :
   - [x] **V1** : épée à une main, bouclier, arc long, arbalète (et son cranequin), flèches (bodkin, à barbelures), carreau et sac à flèches ;
   - [x] **pavois** (grand bouclier posé de l'arbalétrier) ;
   - [x] **V2, modèles seuls** (le combat avec ces armes reste en V2) : épée longue, masse, hache, lance, hallebarde.

   Fait le 13/12/2026 (étape 1, [ASSET_PIPELINE.md §3.7](ASSET_PIPELINE.md#37-armes-modélisées-par-script-phase-2b)) : 16 modèles, tests `tests/unit/test_phase2b_weapons.gd`, rendus dans `scratchpad/reports/2026-12-13/armes_realistes/`. Relu par Fable (repères tournés d'un quart de tour et formes de collision corrigés). **Bouclier : les deux formes restent au choix** (décision du développeur, 13/12/2026). **Fait le 15/12/2026** : l'étape 2 (item 2 ci-dessous).

   Le bouclier est fait en deux formes, écu et rondache, **toutes deux gardées au choix** : à l'étape 2, chaque soldat porte l'une ou l'autre, et la forme de collision et la garde de 1re personne suivent le bouclier porté (l'écu, plus haut dans sa face, a sa propre pose de garde : le bras monte plus haut, et la vue descend un bouclier plus grand de la différence des demi-hauteurs pour que son bord reste sous les yeux). Pour chaque arme : 3 niveaux de détail, forme de collision et point de prise en main. Couleurs d'armée et blason en paramètres de matériau. Une ligne par asset dans `assets/LICENSES.md` (faits).
2. **Les armes en jeu** ✅ (faites le 15/12/2026, reprises après la relecture du 16/12 et trois contre-relectures du 17/12, **fusionnées le 17/12/2026**, lot `weapons-in-hand`, [TECH §5.11](TECH.md#511-armes-en-main--lépée-et-les-deux-boucliers-modélisés-phase-2b-lot-weapons-in-hand)) : l'épée et le bouclier réalistes remplacent les formes simples sur le mannequin, en 1re et 3e personne, pour le joueur et les bots, sans changer les règles du combat (les traces de lame et les formes de collision restent pilotées par la simulation). **Le bouclier se choisit par soldat dans une donnée** (`UnitStats.shield` : rondache `round_shield.tres` ou écu `scutcheon_shield.tres`) ; le solide de l'écu a sa vraie forme pointue (polygone convexe de 16 sommets, 91,6 % de recouvrement avec la coque du modèle contre 83,9 % pour l'ellipse) ; la garde haute (haut du bouclier à 1,71 m, le coup lourd de face est arrêté à 0,8 / 1,1 / 1,4 m) vaut pour les deux. **L'épée du jeu est celle du modèle** (0,965 m de la poignée, 13,5 cm de moins que la forme simple : les données et la lame cuite ont été corrigées, écart entre lame cuite et lame dessinée 0,00 cm). Les doigts se ferment sur la poignée de l'épée et sur la barre du bouclier, le bras gauche est résolu sur la poignée, le volume du bras du bouclier se termine dans le poing. 3 niveaux de détail, couleurs d'armée et blason, fondu de proximité (jamais sur la tête) et trame du bouclier dans le dos. **Reste au développeur** : trancher la portée de l'épée (le duel de l'IA a été réglé avec 1,10 m, lot `duel-ai-retune`) et la hauteur du bord de la vue de 1re personne (4 cm sous les yeux, le solide monte à 12 cm au-dessus).
3. **Arc et arbalète en formes simples — fait le 13/12/2026** ([TECH §5.6](TECH.md#56-arc-et-arbalète-phase-2b)), en 1re et 3e personne :
   - [x] **arc** : tension progressive, trajectoire balistique avec chute, flèches qui restent plantées (corps, boucliers, sol, murs) et se récupèrent, munitions limitées ;
   - [x] **arbalète** : rechargement long, gros dégâts, perce mieux les armures ;
   - [x] **l'adversaire IA tire aussi**, avec une précision qui dépend de la difficulté ;
   - [x] **le reste suit les règles du projet** : projectiles simulés dans `_physics_process`, déterministes à la graine, réglages en `.tres`, sons provisoires CC0, poses de tir provisoires (aucune animation d'arc dans les bibliothèques Quaternius).
   - [x] Coût mesuré avec une volée de 50 flèches.
   - [x] **Passe de revue (14/12/2026)** : sac à flèches et encochage dans la simulation (≈ 17 flèches/min), tenue de l'arc sans traverser la main, visée en toutes directions (−60° à +75°, buste penché, IA en élévation), caméra de visée par-dessus l'épaule avec convergence de la flèche sur le réticule, bouclier dans le dos, flèches plantées qui suivent le bouclier, volumes de coup de simulation pour les flèches, file de tirs triée, HUD par signaux, `ProjectileView` statique pour les flèches au sol ; corrections de la revue de Fable (esquive, flèche tombée, flèches d'unité libérée, valeurs en `.tres`, benchs `ai_volley` et `dense`) ; démos et rendus dans `scratchpad/reports/2026-12-13/arc_arbalete/v2/`. **Reste** : mêlée sur les volumes de simulation (tâche 3.1), solution de tir partagée par escouade pour 150 archers IA, ligne de feu amie (phase 5).
   - [x] **Main sur le manche et contre-relecture (14/12/2026)** : poing refermé sur le manche à toutes les étapes et élévations, l'arc revient à la main quand le bras n'atteint pas (allonge 0,43 m à l'horizontale, à reprendre avec le vrai squelette en phase 4), validé à l'œil par le développeur ; contre-relecture de Fable : test segment contre capsule corrigé (2 flèches sur 3 traversaient jambes et bras), tête qui n'est plus couverte par le torse, bras de caméra limité à 35° en visée haute, regard borné aux limites de l'arme. Rendus dans `scratchpad/reports/2026-12-13/arc_arbalete/v3/`. Fusionné dans `phase-2-joueur` le 14/12/2026.
   - [x] **Bouclier dans le dos transparent en visée à l'épaule (14/12/2026, lot `aim-shield-fade`)** : tramé à 35 % (`unit_visual_tuning.tres`), seulement pour l'unité de la caméra, il arrête toujours les flèches ; les shaders des armes réalistes ont l'opacité tramée et le fondu de proximité, prêts pour `weapons-in-hand` ([TECH §5.2](TECH.md#52-présentation--unitvisual-phase-2)). Rendus dans `scratchpad/reports/2026-12-14/bouclier_transparent/`.
4. **Si le quota le permet, préparer le soldat réaliste** : corps MPFB2 (CC0) seul sur le même profil de squelette, animations actuelles rejouées dessus, coût mesuré avec le bench des 150 mannequins. Les armures (génération par IA sur le PC maison) et la validation finale restent en phase 4, après le bench de la phase 3.

**Critères de fin** :
- les armes réalistes sont en jeu ;
- un duel à l'arc ou à l'arbalète contre l'IA est jouable en 1re et 3e personne ;
- une flèche plantée se ramasse ;
- les tests passent et le coût de la volée est mesuré.

**Avancement au 13/12/2026** : l'étape 3 (arc et arbalète en formes simples) est faite et mesurée (critères 2 à 4 remplis : duel jouable en 1re et 3e personne, flèche plantée ramassable, coût de la volée de 50 flèches dans [TECH §5.6](TECH.md#56-arc-et-arbalète-phase-2b)). Les étapes 1, 2 et 4 (armes réalistes, personnage) sont menées à part ; la phase 2b n'est pas terminée tant que les armes réalistes ne sont pas en jeu.

**Avancement au 17/12/2026** : les armes réalistes sont en jeu (étape 2 fusionnée), les quatre critères de fin sont remplis. Avant de cocher la phase : la relecture complète de fin de phase. Restent dans la phase des lots de finition (`shield-enarmes`, `war-bow-anchor`, `aim-camera-high`) ; l'étape 4 (corps MPFB2, `mpfb2-body`) est menée avec la phase 4.

## Phase 3 — Armées et IA (formes simples)

**Premières tâches, héritées de la relecture de fin de phase 2** (à faire avant d'ajouter des soldats, dans cet ordre : chacune conditionne la mesure de la suivante) :
1. **Trajectoires de lame cuites par coup et par tick**, dans une Resource indépendante du niveau de détail (`tools/dump_attack_arcs.gd` en donne déjà les positions). Aujourd'hui une unité au LOD 2 touche 0,7 fois sur 1 contre 6,6 au LOD 0 : un coup ne doit pas dépendre de la distance à la caméra. La règle actuelle (« une unité qui frappe est au LOD 0 ») ne passe pas à 150.
2. **Budget par tick.** Mannequin : 70 à 110 µs par unité et par tick, IA de duel : 23 µs ; le moteur joue 2 ticks par image à 30 fps. 150 mannequins avec IA coûtent 13,8 à 15,0 ms par tick de 16,7 ms avec les LOD mélangés (30 / 70 / 50) et 21,6 à 23,3 ms tous au niveau 0 (mesure de fin de phase 2, [TECH.md §5.3](TECH.md#53-ladversaire-simple-du-duel)) : décision à fréquence réduite, animation au LOD, bench de référence « mannequin + IA + LOD mélangés » (`tests/bench/duel_ai_bench.gd -- mannequin lods`). **Solveur de contacts** (`UnitContacts`) : en formation serrée de 150, il coûtait 14 ms avec les boucliers solides entre alliés ; depuis le 13/12/2026, `allied_shields_solid = false` (2,8 ms). Le développeur veut retrouver ce réalisme : **optimiser le solveur jusqu'à pouvoir remettre les boucliers alliés solides** dans le budget (solveur en C++, paires au repos endormies, ou boucliers alliés solides seulement près du joueur, à condition que la règle reste identique pour tous les joueurs en multijoueur).
3. **[x] Coûts en O(n²)** (fait le 14/12/2026, [TECH §5.3](TECH.md#53-ladversaire-simple-du-duel) et §5.1) : grille des attaquants pour `_threat_near` (même réponse que la boucle, 17,9 → 4,4 µs par unité à 150 unités, 71,7 → 4,5 µs à 600 ; −1 à −2 ms par tick pour 150 soldats) et `stamina_changed` par pas (gain sous le bruit). Était : `_threat_near` (`unit_visual.gd`, chaque unité parcourt les attaquants) et `stamina_changed` émis à chaque tick de régénération (un signal par unité et par tick, même sans personne pour l'écouter).
4. **Une seule scène d'unité** (`unit.tscn` et `unit_greybox.tscn` sont dupliquées) ; le duel et les classes d'unité sortent de `tests/` pour devenir du code du jeu.
5. **Zones de dégâts pour les avant-bras et les tibias** (7 formes aujourd'hui : un coup aux jambes touche la cuisse, jamais le tibia).
6. **Déterminisme Linux / Windows** : **mesuré le 13/12/2026** ([TECH.md §2.7](TECH.md#27-préparer-le-multijoueur-sans-le-coder)). Le duel IA contre IA (3 600 ticks) diverge au tick 41 d'un bit de flottant sur une position (3 µm au plus), sans jamais changer un état de combat, des PV ni l'issue. Le lockstep entre plateformes est exclu ; le serveur qui fait autorité (phase 10) reste le schéma. À refaire avec les projectiles quand l'outil de trace les inclura.
7. **Un `.tres` ne stocke que les valeurs qui diffèrent du défaut du script** : changer un défaut change l'équilibrage sans bruit. Écrire toutes les valeurs d'équilibrage dans les `.tres` (c'est fait pour `FirstPersonView`), ou un test qui compare chaque `.tres` à un instantané.
8. **Interpolation de physique** (`physics/common/physics_interpolation`) : non activée aujourd'hui, la caméra avance à 60 Hz ([TECH.md §5.1](TECH.md#51-contrat-de-la-phase-2--simulation-et-présentation)).
9. **[x] Test fragile des pantins** (fait le 14/12/2026, [TECH §5.2](TECH.md#52-présentation--unitvisual-phase-2), « Temps de pose d'un ragdoll ») : pas de fuite d'état ; la graine de la mort (`hash([unit_id, tick])`) et un ragdoll chaotique (100 à 400 ticks pour se coucher) rendaient la fenêtre fixe de 420 ticks aléatoire d'une suite à l'autre. Lot de morts à tick fixé et attente jusqu'à `ragdoll_max_time`, plus test de régression sur la graine fautive. Était : **Test fragile des pantins** (`test_phase2_deaths.gd`, « every corpse is frozen ») : il a échoué une fois sur la suite complète sous Windows (pantin pas encore immobile après 7 s) et passe seul. Élargir sa fenêtre ou son seuil d'immobilité.
10. **Cœur de la simulation en C++ (GDExtension)**, décidé le 14/12/2026. Le bench « carte + combats » (`tests/bench/battle_01_fight_bench.tscn`, 75 duels IA sur battle_01) donne 18 à 25 ms de simulation par tick pour 150 soldats, au-dessus des 16,7 ms d'un tick : le moteur enchaîne 8 ticks par image et tombe à 4 ou 5 images par seconde. Après les gains de méthode des tâches 1 à 3, on porte en C++ les boucles faites pour chaque soldat à chaque tick : le tick d'unité et l'état de combat, le test du trajet des lames, les contacts entre corps et boucliers, la perception et la décision de l'IA, les projectiles. Forme du code : un **monde de simulation** qui garde l'état de tous les soldats dans des tableaux contigus et les met à jour en une seule boucle ; les nœuds Godot ne font plus qu'afficher ce qu'ils y lisent. On mesure aussi le coût du déplacement (moteur physique ou déplacement simplifié en C++ sur une grille, hauteur lue dans le terrain). Le reste (interface, scènes, modes de jeu, réglages, outils, tests) reste en GDScript. Les tests GDScript existants servent de filet pendant le portage. Compilation Linux et Windows. But : 150 soldats en moins de 8 ms par tick sur le portable, et plusieurs centaines pour les grandes batailles et les sièges ([TECH.md §2.1](TECH.md#21-langage--gdscript-typé-c-pour-le-cœur-de-la-simulation)).
11. **Simulation sur plusieurs cœurs** (ajouté le 14/12/2026 ; pour le développeur, c'est le plus gros levier). Une fois l'état en tableaux C++ (tâche 10), ce que chaque soldat perçoit et décide, le test de ses lames et ses contacts se calculent en parallèle (`WorkerThreadPool` ou fils C++) : chaque soldat n'écrit que son propre état, à partir de l'état du tick précédent, et les résultats sont fusionnés dans un ordre fixe pour que la partie reste déterministe. Mesuré sur les 6 cœurs du portable et les 12 de n4.
12. **Foules animées par la carte graphique** (ajouté le 14/12/2026). Au-delà d'une distance, un soldat n'a plus de squelette ni d'`AnimationTree` : ses animations, cuites dans des textures (VAT), sont jouées par la carte graphique, un `MultiMesh` par type de soldat, avec une transition propre vers le squelette en se rapprochant. Pour viser 250 soldats et plus ([TECH.md §3](TECH.md#3-budget-de-performance)).

- Scène `Unit` commune au joueur et aux bots, avec un contrôleur interchangeable.
- Soldat IA avec un arbre de comportement LimboAI : formation → repérer → engager → combattre → repli.
- Escouades, formations (ligne, colonne, cercle, mur de boucliers), recherche de chemin par escouade.
- **Ordres** : raccourcis clavier, roue d'ordres, **vue tactique** (clic sur la carte). La vue tactique elle-même est faite (lot `tactical-view`, [TECH §5.8](TECH.md#58-vue-tactique-phase-3)) : caméra haute, clic précis sur le terrain, curseur souris et manette, marqueurs, commande de désignation avec `player_id` ; les ordres qui la consomment restent à faire (lot `orders`).
- **Clavier-souris et manette** ([GDD §11](GDD.md#11-contrôles), [TECH §5.5](TECH.md#55-entrées-clavier-souris-et-manette-phase-3)). Toutes les actions du joueur passent par des actions nommées de l'InputMap, avec une liaison clavier-souris **et** une liaison manette :
  - [x] actions nommées avec les deux liaisons (touches physiques au clavier), actions des compétences, des ordres, des escouades et de la vue tactique déclarées sans code ;
  - [x] sticks avec zone morte radiale et courbe de réponse, réglables dans un `.tres` ;
  - [x] caméra au stick droit, avec une sensibilité séparée de la souris, indépendante du nombre d'images par seconde, accélération optionnelle, sans aide à la visée ;
  - [x] attaque (maintenue = lourde) et blocage sur les gâchettes, seuil des gâchettes réglable ;
  - [x] service « dernier appareil utilisé » (`device_changed`, avec un délai anti-clignotement), pour les touches affichées (phase 9) ;
  - [x] gâchettes avec hystérésis (appui 0,4, relâchement 0,3) ; sprint et accroupi en maintien ou en bascule selon l'appareil ;
  - [x] **préférences du joueur** dans une seule Resource (`PlayerPreferences` : sensibilités de la souris et du stick, inversions, champ de vision, distance et épaule de la caméra, maintien ou bascule, intensité de la secousse), appliquées en direct ([TECH §5.5](TECH.md#55-entrées-clavier-souris-et-manette-phase-3)) ;
  - [x] brancher la secousse de caméra sur `camera_shake_intensity` (fait à la fusion des deux branches) ;
  - [ ] roue d'ordres utilisable au stick (avec les ordres) ;
  - [x] curseur au stick dans la vue tactique : curseur virtuel au stick droit, zone morte radiale et courbe, aimant léger, indépendant des images par seconde ([TECH §5.8](TECH.md#58-vue-tactique-phase-3)) ;
  - [ ] compétences, escouades et interaction : les actions existent, le code viendra avec ces fonctions.

  On le pose ici, avant que les ordres et la vue tactique existent, pour concevoir ces deux écrans d'emblée pour les deux appareils. Le duel de la phase 2 devient aussi jouable à la manette.
- **Commandant IA v0** (scores d'utilité) : il choisit déjà entre tenir une position, attaquer de front et déborder, au lieu de foncer tout droit. Les manœuvres complètes viennent en phase 5b ([GDD §5.3](GDD.md#53-comportement-de-lia)). Pour préparer le moral de la phase 5b, chaque coup sait déjà s'il vient de face, du flanc ou du dos, et chaque escouade compte ses pertes.
- **Bataille rangée v0** : 2 armées de 75 soldats, victoire au dernier survivant. À sa mort, le joueur prend le contrôle d'un soldat.
- **Bench « 150 soldats »** et premiers niveaux de détail (IA et animations).

**Critères de fin** : une bataille 75 contre 75 est jouable du début à la victoire, **au clavier-souris comme à la manette** ; les ordres changent visiblement l'issue ; la cible de performance est atteinte ([TECH.md §3](TECH.md#3-budget-de-performance)).

## Phase 4 — Pipeline d'assets et premiers vrais soldats

- **Accès à distance au PC maison (Windows)** : réveil par le réseau (Wake-on-LAN) et serveur OpenSSH Windows, pour que Claude lance les générations à distance et rapatrie les résultats.
- Sur le PC maison : installer Forge (fork Classic), ComfyUI avec CHORD, TRELLIS.2, et vérifier qu'ils tiennent dans 12 Go de VRAM.
- Mettre Blender à jour (5.x), installer MPFB2 et le skill `cc-blender-skill`.
- Base humaine MPFB2, rig et retargeting des animations V1 (Quaternius, Mixamo).
- **Variété des corps** (demande du développeur du 18/12/2026, lot `body-variety`) : chaque soldat a sa taille, sa musculature, sa corpulence et ses proportions, tirées par graine ; le linge et l'armure s'ajustent à chaque carrure, et la simulation suit le corps affiché.
- **Un épéiste complet**, avec 2 variantes d'armure (gambison, cotte de mailles, plates) : il reprend les armes de la phase 2b, et le tabard et le blason sont paramétrables par armée. Le corps MPFB2 a peut-être déjà été préparé en phase 2b.
- Remplacer les formes simples dans la bataille de la phase 3.
- Créer `assets/LICENSES.md` et le tenir à jour.
- **Modèles libres trouvés sur Sketchfab** (13/12/2026, 19 candidats en CC-BY téléchargés hors dépôt) : casques, gambison, armure, décor de camp (tente, charrette, tonneaux, palissade). **Tri fait le 14/12/2026** : on garde 10 modèles. Ce sont les casques (bassinet à visière, chapel de fer, salade), le gambison, l'armure de maille, l'armure de chevalier, la tente, la charrette, les tonneaux et la palissade. Les armes restent celles modélisées par script en 2b : même style, repères de prise en main et collisions déjà faits, textures CC0. Ensuite : échelle, allègement, niveaux de détail, une ligne par modèle dans `assets/LICENSES.md` et les crédits en jeu. Licences admises : CC0 et CC-BY, et depuis le 16/12/2026 les licences non commerciales (NC, marquées dans le registre ; le dépôt public reste un partage non commercial) ; pas de « Royalty Free » de CGTrader ni de modèle « usage personnel ».

**Critères de fin** : la bataille de la phase 3 tourne avec de vrais soldats animés, et le bench tient toujours la cible ; le pipeline est documenté et rejouable.

## Phase 5 — Combat complet

- **Arc et arbalète** : la mécanique de tir est faite en phase 2b. Restent les vraies animations (Mixamo ou Blender) et les réglages en bataille.
- Classes archer et arbalétrier : modèles, animations, comportement en escouade.
- **Compétences V1** ([GDD §4.4](GDD.md#44-compétences-couche-rpg)), armures et types de dégâts.
- **Loot** : ramasser armes, boucliers et carquois ; inventaire simple.
- **Effets Effekseer** : étincelles, sang, poussière, éclats. Ralenti à l'impact et vibration de caméra.

**Critères de fin** : une bataille mixte (épéistes, archers, arbalétriers) est lisible et satisfaisante, et un tir d'archer bien placé se ressent.

## Phase 5b — IA stratégique

Ajoutée le 13/12/2026 à la demande du développeur : des IA qui mènent de vraies manœuvres, pas un simple rentre-dedans ([GDD §5.3](GDD.md#53-comportement-de-lia)). Elle vient après la phase 5, parce que les manœuvres intéressantes combinent épéistes, archers et arbalétriers.

- **Trois niveaux** : le commandant choisit un plan et répartit ses escouades ; chaque escouade exécute une manœuvre en gardant sa formation ; chaque soldat garde son arbre de comportement de la phase 3.
- **Lecture du terrain** : hauteurs, forêts, rivière et gués, lignes de vue et couverts, précalculés par carte (cartes d'influence) pour tenir dans le budget par tick.
- **Plans** :
  - fixer et déborder : une escouade tient l'ennemi de front pendant qu'une autre frappe son flanc ;
  - prise à revers par la forêt ou un relief ;
  - tenaille (les deux flancs) ;
  - réserve engagée au moment décisif ou là où la ligne cède ;
  - tenir une hauteur, un gué ou une lisière et laisser l'ennemi venir ;
  - armes combinées : les archers usent l'ennemi puis se replient derrière l'infanterie ; cibler les archers adverses ;
  - feinte, fausse retraite, embuscade.
- **Réévaluation pendant la bataille** : le commandant change de plan si une ligne cède, si un flanc s'ouvre ou s'il est lui-même débordé, et il réagit aux manœuvres du joueur.
- **Variété** : pas toujours le même plan sur la même carte. Le hasard est tiré de la graine, pour que le multijoueur reste déterministe.
- **Difficulté** : de l'IA qui choisit un plan simple et réagit tard à celle qui enchaîne feintes et réserves.
- **Outils** : une vue de débogage qui affiche le plan choisi et ses scores ; des essais IA contre IA sur plusieurs cartes et graines, qui donnent le taux de victoire de chaque plan à forces égales et inégales.
- **Moral et déroute, version simple** (avancés ici le 13/12/2026, désactivables, [GDD §5.3](GDD.md#53-comportement-de-lia)) : un moral par escouade, avec quatre états (elle tient, elle vacille, elle fuit, elle se rallie). Il baisse avec les pertes, une attaque de flanc ou de dos, l'encerclement, la mort du capitaine, la fatigue et la vue d'alliés qui fuient ; il remonte près du commandant ou du roi. On le règle en même temps que l'IA stratégique, pour que ses plans en tiennent compte dès le départ (viser une escouade qui vacille, boucher une ligne qui cède, rallier). La signalisation doit être lisible (bannière, cris) et le joueur peut rallier ses hommes. Les fuyards qui sortent de la carte comptent comme éliminés.

**Critères de fin** : à forces égales, une armée bien manœuvrée bat nettement une armée qui fonce tout droit ; on voit à l'écran l'ennemi fixer de front puis frapper un flanc ou le dos, et l'escouade prise à revers vaciller puis fuir ; le joueur peut rallier une escouade qui vacille ; deux parties sur la même carte ne se jouent pas pareil ; le bench « 150 soldats » tient toujours la cible.

## Phase 6 — Son et musique

- Passe audio complète : effets sonores, ambiances, cris et ordres, mixage 3D (distance, occlusion).
- Musique adaptative à trois niveaux (calme, tension, combat).

**Critères de fin** : une bataille jouée les yeux fermés permet de deviner ce qui se passe.

## Phase 7 — Modes de jeu et Faveur du public

- **Faveur du public et sponsors** : barème, paliers, coffres avantageux ou piégés ([GDD §6](GDD.md#6-faveur-du-public-et-sponsors)). **En partie fait (lot `favor`, 14/12/2026)** : le calcul et les paliers, dans la simulation, pour les joueurs et les IA : `UnitFavor`, barème dans `favor_rules.tres`, 12 règles (mort et équipement, tir à la tête, riposte, série, infériorité, peu de PV, long combat ; fuite, loin des combats, ennemi à terre, coup à un allié), compteur de déshonneur, signal `favor_tier_reached`, contre-abus, sérialisation, coût mesuré, affichage de débogage ([TECH §5.7](TECH.md#57-la-faveur-du-public--barème-et-paliers-phase-7-lot-favor)). **Reste** : les coffres eux-mêmes (livraison, contenu, pièges, chances selon Faveur et déshonneur, avec le loot), l'état « à terre » et les commandants (crochets prêts), la direction des coups (`morale-hooks`), la Faveur du joueur qui suit son soldat, la vraie interface (phase 9).
- **Arène 1v1** (carte de l'arène).
- **Hunger Games** : carte de 2 × 2 km, zone qui se resserre, loot dispersé, sponsors.
- **Tournoi** : tableau éliminatoire.
- Menus, déroulement d'une partie (choix du mode, de l'armée, de la carte), écran de fin. Les menus se parcourent entièrement à la manette (focus et navigation), pas seulement à la souris.
- **Générateur de cartes v1** (relief, rivière, forêts, avec une graine).

**Critères de fin** : les 4 modes sont jouables du menu à l'écran de fin ; un coffre piégé a déjà retourné une partie.

## Phase 8 — Fortifications, destruction, construction

- Pièces modulaires destructibles (palissade, barricade, porte, mur en bois), avec 3 états et des débris Jolt.
- Construction par le joueur et les bots : pieux, barricade, pavois.
- **Fossés et tranchées** : modification à chaud du terrain Terrain3D, recalcul local de la collision et du navmesh.
- **Essai godot_voxel** pour la sape et les galeries, dans un volume isolé. On décide ensuite si ça entre dans le jeu.

**Critères de fin** : on fortifie une position avant l'assaut, l'ennemi la détruit, et les bots recalculent leurs chemins.

## Phase 8b — Sièges et mode Siège

Ajoutée le 13/12/2026 à la demande du développeur ([GDD §2](GDD.md#mode-siège)) : faire tomber le roi adverse. Elle s'appuie sur la destruction et la construction de la phase 8, et sur l'IA stratégique de la phase 5b.

- **Château modulaire en pierre** : remparts avec chemin de ronde et créneaux, tours, porte avec herse, donjon. Il se détruit par morceaux (brèches), avec la technique retenue en phase 8.
- **Cités fortifiées** : enceinte, porte, rues et maisons, et un château ou un donjon où se tient le roi.
- **Engins de siège** : bélier sous abri, échelles, tour de siège, trébuchet, mantelets et pavois. La sape aussi, si l'essai voxel de la phase 8 est retenu.
- **Le roi** : une unité à part, protégée par une garde rapprochée. Sa mort termine la partie. Le joueur défenseur peut l'incarner et commander ses troupes en défense comme en attaque ; sinon l'IA le joue.
- **IA de siège**, en attaque comme en défense :
  - attaque : encerclement, approche à couvert, assauts sur plusieurs points à la fois avec des feintes, exploitation des brèches ;
  - défense : garnison des remparts, archers aux créneaux, réserve qui court vers les brèches, sorties contre les engins, repli vers le donjon, garde du roi.
- **Ordres de siège** : prendre les échelles, pousser le bélier, tenir le rempart, faire une sortie, se replier au donjon.
- **Deux variantes** :
  - armée contre château ;
  - deux cités voisines qui peuvent s'attaquer, chaque camp répartissant son armée entre l'assaut et la défense.
- **Victoire** : les assaillants gagnent en tuant le roi ; les défenseurs en anéantissant les assaillants ou en tenant jusqu'à la fin du temps imparti.
- **Durée au choix** : 30 min, 1 h, 2 h, 3 h ou plus. Pour les longues parties : sauvegarde en cours de partie en solo, plafond et nettoyage de ce qui s'accumule (cadavres, flèches plantées, débris), et un essai d'endurance de 3 h sans fuite de mémoire ni perte de performance.
- **Cartes** : une carte de château et une carte à deux cités ; leurs tailles se fixent avec le bench.

**Critères de fin** : les deux variantes se jouent du menu à l'écran de fin ; l'IA prend un château par une vraie manœuvre (brèche, échelles sur plusieurs points, feinte) et sait aussi le défendre ; la chute du roi termine la partie ; le bench tient la cible avec les remparts et les engins.

## Phase 9 — Monde vivant et finitions

- Cycle jour/nuit (Sky3D) et **nuit éclairée par le feu** : torches, lanternes, braseros, cressets, feux de camp (`day-night-weather`, décision du 18/12/2026).
- Plus tard : pluie, boue et brouillard, avec leur effet sur la vue, le tir et le pas (`rain-weather`).
- **Le menu d'options expose les préférences du joueur** (`PlayerPreferences` : sensibilités, inversions, champ de vision, distance et épaule de la caméra, maintien ou bascule du sprint et de l'accroupi, intensité de la secousse) et les enregistre dans `user://` ; il liste aussi les manettes (choix de la manette, filtre des périphériques fantômes sous Linux).
- Options graphiques complètes, sauvegarde des réglages, reconfiguration des touches au **clavier, à la souris et à la manette**, avec la détection des conflits. Les touches affichées à l'écran suivent l'appareil utilisé en dernier (icônes de manette ou touches du clavier).
- Passe de performance et de finition visuelle.
- Envisager la montée de version vers Godot 4.8.x (ou la suivante).

## Phase 10 — Multijoueur

- netfox : un joueur héberge la partie (listen server), puis serveurs dédiés.
- Jusqu'à 5 joueurs, un par armée, avec leurs bots. Prédiction côté client et compensation de latence pour la mêlée.

## Plus tard

Combat directionnel, cavalerie, build Windows, campagne.
