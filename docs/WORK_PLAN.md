# Wargame — Plan des travaux (lots et dépendances)

> Créé le 13/12/2026 à la demande du développeur : on n'attend plus la fin d'une phase pour commencer ce qui n'en dépend pas.
> La [ROADMAP](ROADMAP.md) garde les phases, leur contenu et leurs critères de fin. Ce document découpe ce contenu en **lots**, et pour chacun indique les lots dont il dépend vraiment.

## Comment ça marche

1. **Un lot démarre dès que tous les lots dont il dépend sont faits** (fusionnés dans la branche de travail), quelle que soit sa phase. Une phase se clôt quand ses lots sont faits et ses critères de fin atteints. Un lot d'une phase lointaine peut donc être fait tôt.
2. **Un seul lot à la fois par zone** (un lot peut toucher plusieurs zones, séparées par des virgules ; l'outil met à part les lots prêts dont une zone est occupée). La zone dit quels fichiers un lot touche : deux lots de la même zone se marcheraient dessus à la fusion. Les zones :
   - `sim` : unité, combat, résolveur ;
   - `visuel` : mannequin, animations, caméra ;
   - `ia` : soldats, escouades, commandant ;
   - `ui` : menus, interface, vue tactique ;
   - `carte` : terrain, végétation, cartes ;
   - `audio` ;
   - `assets` : modèles faits par script, imports ;
   - `jeu` : modes et règles ;
   - `réseau` ;
   - `outils` : tests, outils ;
   - `toi` : une décision ou une action du développeur.
3. **Combien de lots en parallèle.** Deux lots d'implémentation en même temps, trois si l'un d'eux ne touche que des assets ou ne tourne que sur le PC fixe. C'est un compromis avec « la qualité avant la quantité » : chaque lot garde sa relecture par une autre IA avant la fusion, et les relectures complètes restent pour les gros lots de gameplay.
4. **Dans quel ordre.** Parmi les lots prêts, on prend d'abord le plus prioritaire. La priorité est la plus longue chaîne de travail qui attend ce lot, pondérée par la taille (S = 1, M = 2, L = 4, XL = 8) : c'est le chemin critique. À priorité proche, la phase la plus proche passe d'abord : la phase 3 porte le plus gros risque technique (150 soldats dans le budget). Ensuite vient ce que le développeur a envie de voir.
5. **Les vraies limites restent** :
   - le quota hebdomadaire (arrêt à 75 %) ;
   - la carte graphique du portable, partagée par tous les rendus (verrou `/tmp/wargame-gpu.lock`) ;
   - le PC fixe, seulement quand il est allumé ;
   - les décisions du développeur.

**États** :
- `fait`, `en cours`, `relecture`, `à faire` ;
- `décision` : le développeur doit trancher ;
- `reporté` : volontairement remis à plus tard.

L'état « prêt » n'est pas écrit à la main : l'outil le calcule.

**Outil** : `python3 -I tools/work_plan.py`.
- Sans option, il vérifie la table (dépendances inconnues, doublons, cycles) et liste les lots prêts.
- `--update` réécrit le bloc « Où on en est » ci-dessous.
- `--png <fichier>` dessine le graphe des dépendances.

On met la table à jour à chaque lot démarré, fusionné ou décidé.

## Où on en est

<!-- ready:start -->
**En cours ou en relecture** (4) : `weapons-in-hand` (visuel), `blade-clash` (sim), `ambience` (audio), `menus` (ui)

**Prêts à démarrer, zone libre** (18), du plus prioritaire (chemin critique) au moins prioritaire :

| Lot | Zone | Taille | Priorité |
|---|---|---|---|
| `mpfb2-body` Corps MPFB2 seul sur le squelette actuel, animations rejouées (2b, étape 4) ; taille de base 1,72 m, environ ±6 cm par soldat tirés par graine, peaux variées avec le pack CC0 `skins02` (décisions du 16/12/2026, GDD §14) ; à reprendre de la relecture de `blender-tools` : carrure d'homme d'armes (muscle 0,65 à 0,75), longueur du bras à vérifier sur le maillage, niveaux de détail et atlas (34 000 triangles, six matériaux) | assets | M | 14 |
| `siege-models` Engins de siège modélisés par script : bélier, échelles, tour, trébuchet, mantelet | assets | M | 14 |
| `museum-refs` Références des musées en accès ouvert (Met API v1.1, Cleveland, Rijksmuseum, Smithsonian ; CC0 vérifié objet par objet) : script qui cherche armes, armures, casques et boucliers de 1300 à 1500, tableau et planches d'images hors dépôt ; des références seulement, car il n'existe presque aucun scan 3D de la période (recherche du 16/12/2026) | outils | S | 13 |
| `sketchfab-import` Intégrer les 10 modèles Sketchfab retenus : échelle, allègement, LOD, licences, crédits | assets | M | 10 |
| `nature-light` Lumière et atmosphère au niveau des références du 17/12/2026 : éclairage global, brouillard volumétrique et rayons de soleil, ombres douces, occlusion ambiante, transmission de la lumière dans les feuilles et l'herbe, tonemapping AgX et étalonnage, anticrénelage temporel contre le scintillement de l'herbe ; rendu « cinéma » léger en partie et fort hors partie (écran titre, ralentis, caméra libre) ; captures aux cadrages des références ; bench des 150 soldats sur n4 (haut) et le portable (bas) | carte | M | 6 |
| `freemocap-trial` Essai de capture de mouvement à la maison avec FreeMoCap (AGPL, outil hors dépôt), avec le développeur : 2 à 3 caméras à 60 images/s, gestes d'escrime rapides ; mesurer tremblements, glissement des pieds et mains cachées ; il n'y a pas d'export BVH, donc les points 3D seront reciblés par notre script | outils | S | 5 |
| `nature-sources` Recherche des sources pour une nature réaliste (cible du 17/12/2026, ROADMAP phase 1b) : plantes, buissons et arbres scannés ou générés d'Europe de l'Ouest (graminées, trèfle, fleurs, mousse, litière, fougère, noisetier, ronce, aubépine, prunellier, sureau, chêne, hêtre, charme, frêne, bouleau, pin) ; CC0, CC BY ou NC marqué, jamais ND pour un fichier retouché, rien de payant, pas de Megascans (licence limitée à Unreal), pas de Hunyuan3D ; générateurs (EZ-Tree, MTree, nœuds de géométrie Blender) ; protocole de scan de feuilles à plat pour le développeur ; tableau des licences vérifiées et jeu conseillé | assets | S | 5 |
| `pbr-textures-pack` Matériaux CC0 choisis dans ambientCG, Poly Haven, cgbookcase et 3DTextures.me (cuir, bois, tissu, fer, pierre), importés avec leurs lignes au registre ; ShareTextures refusé, car ses conditions interdisent la redistribution (recherche du 16/12/2026) | assets | S | 5 |
| `ai-tools-n4` Forge, ComfyUI avec CHORD, TRELLIS.2 sur le PC fixe (12 Go) | assets | M | 4 |
| `day-night-weather` Jour et nuit, météo (pluie, brouillard, boue) | carte | M | 4 |
| `eztree-trial` Essai d'EZ-Tree (MIT, écorces CC0) : arbres avec niveaux de détail exportés en GLB par Chromium sans fenêtre, mesurés au bench, comparés à MTree | assets | S | 3 |
| `photogrammetry-n4` Photogrammétrie avec Meshroom 2025.1 (MPL-2.0, CUDA) sans interface sur le PC fixe ; protocole de prise de vue au téléphone avec Open Camera (exposition, balance des blancs et mise au point verrouillées) ; objets mats seulement : écorce, souches, cuir, bois | outils | M | 2 |
| `trenches` Fossés et tranchées : terrain, collision et navmesh modifiés en jeu | carte | M | 2 |
| `voxel-trial` Essai godot_voxel pour la sape, dans un volume isolé | outils | M | 2 |
| `full-tres` Toutes les valeurs d'équilibrage écrites dans les `.tres` (3.7) | outils | S | 1 |
| `ranged-line-of-fire` L'IA de tir regarde sa ligne de tir : trouvé par `menus` le 17/12/2026, sur `battle_01` les deux commandants étaient tués d'un trait à la tête dans la première seconde par leur propre arbalétrier posté derrière eux (`RangedAIController` ne voit pas les amis sur la trajectoire) ; tireurs mis sur les ailes en attendant ; l'arbalète ne tire pas à travers un ami, l'arc peut tirer en cloche par-dessus les rangs comme les archers en arrière d'une ligne (pratique historique), sinon il se déplace ou attend ; test : aucun trait ne touche un ami sur `battle_01` | ia | S | 1 |
| `unit-churn-crash` Godot avorte (`SIGABRT`, sans message) après environ 5 500 unités créées puis libérées dans un même processus, déjà avant `blade-clash` (contre-relecture du 16/12/2026) : trouver la fuite ou la ressource épuisée (RID, nœuds orphelins, physique, C++) ; une longue partie avec beaucoup de morts et de renforts y arriverait ; test de charge | outils | S | 1 |
| `windows-build` Build Windows (export) | outils | S | 1 |

**Prêts, mais leur zone est occupée** (14) : `tick-budget` (sim, 26), `unit-scene` (sim, 24), `destruction` (sim, 16), `loot` (sim, 8), `acestep-trial` (audio, 5), `vfx` (visuel, 4), `armor-damage` (sim, 2), `carried-shield-zones` (sim, 2), `war-bow-anchor` (sim, visuel, 2), `aim-camera-high` (visuel, 1), `duel-ai-retune` (sim, 1), `limb-zones` (sim, 1), `physics-interp` (visuel, 1), `ragdoll-settle` (visuel, 1)

**Décisions attendues** : aucune
<!-- ready:end -->

## Les lots

Les numéros entre parenthèses renvoient aux tâches de la ROADMAP. La colonne « Dépend de » ne liste que les dépendances réelles. Un lot qui touche les mêmes fichiers qu'un autre sans en avoir besoin n'en dépend pas : la règle des zones suffit à les séparer.

| Id | Lot | Phase | Dépend de | Zone | Taille | État |
|---|---|---|---|---|---|---|
| `weapon-models` | Armes réalistes modélisées par script (16 modèles) | 2b | — | assets | M | fait |
| `ranged` | Arc et arbalète en formes simples, joueur et IA (fusionné le 14/12/2026 dans `3633c9f`) | 2b | — | sim, visuel, ia | L | fait |
| `fp-guard` | Garde 1re personne « bord sous les yeux » par défaut | 2b | — | visuel | S | fait |
| `shield-choice` | Écu ou rondache : les deux restent au choix (décidé le 13/12/2026) | 2b | — | toi | S | fait |
| `aim-shield-fade` | Bouclier porté dans le dos transparent quand le joueur vise à l'épaule (décidé le 14/12/2026 : il cachait le quart bas-gauche de l'écran), aussi pour les shaders des armes réalistes (fusionné le 14/12/2026 ; sortie rapide du shader des armes à mesurer au lot `weapons-in-hand`) | 2b | `ranged` | visuel | S | fait |
| `archer-stance` | Archer de profil, selon le tir au grand arc de guerre : buste tourné quand l'arc est levé, encochage l'arc baissé, ancrage à l'oreille ou à la mâchoire ; bras qui ne traversent plus le corps (test de non-traversée, remarque du développeur du 14/12/2026) ; torsion calculée dans la simulation, bouclier porté et zones de coup qui suivent le buste (décidé le 14/12/2026) | 2b | `ranged` | sim, visuel | M | fait |
| `weapons-in-hand` | Épée et bouclier réalistes sur le mannequin, écu ou rondache au choix (collision et garde suivent le bouclier) (2b, étape 2) | 2b | `weapon-models`, `ranged`, `shield-choice`, `aim-shield-fade`, `archer-stance` | visuel | M | relecture |
| `shield-enarmes` | Bouclier sanglé et pose de portage avancée (relecture de `weapons-in-hand` du 16/12/2026) : l'avant-bras passe dans la sangle (`ArmStrap`) et la main tient la poignée (`Grip`), comme pour un écu du XIVe–XVe siècle (GDD §4.5) ; sangle des modèles à replacer (aujourd'hui 14 et 28 cm sous la poignée) ; nouvelle pose de portage, main devant la poitrine, coude sous l'épaule, bouclier incliné ; `ShieldStance`, volumes de touche, coups recuits, condensé ; saut de 52° de l'avant-bras gauche en 1re personne ; pose à valider par le développeur ; de la contre-relecture du 17/12/2026 : en 1re personne la poignée est dessinée sans main (le bouclier passe par-dessus le poing), la tenue sanglée demande deux points (coude et poing) et un nouveau pôle du coude pour l'écu | 2b | `weapons-in-hand` | sim, visuel, assets | M | à faire |
| `blender-tools` | Blender 5.x, MPFB2 et le skill Blender | 4 | — | assets | S | fait |
| `mpfb2-body` | Corps MPFB2 seul sur le squelette actuel, animations rejouées (2b, étape 4) ; taille de base 1,72 m, environ ±6 cm par soldat tirés par graine, peaux variées avec le pack CC0 `skins02` (décisions du 16/12/2026, GDD §14) ; à reprendre de la relecture de `blender-tools` : carrure d'homme d'armes (muscle 0,65 à 0,75), longueur du bras à vérifier sur le maillage, niveaux de détail et atlas (34 000 triangles, six matériaux) | 2b | `blender-tools` | assets | M | à faire |
| `baked-blades` | Trajectoires de lame cuites, indépendantes du niveau de détail, et mêlée sur les zones de coup de simulation créées pour les projectiles en 2b (3.1) | 3 | `ranged` | sim | M | fait |
| `duel-ai-retune` | Réétalonner l'IA de duel après les lames cuites : la part de coups défendus mesure aujourd'hui le temps passé en garde (51 / 59 / 56 % en facile / normal / difficile au lieu de 13 / 24 / 40 %) ; recaler `guard_stance_*`, `preferred_distance`, la réaction, et rétablir des écarts stricts entre difficultés (relecture de `baked-blades` du 15/12/2026) ; tenir compte de l'épée réelle plus courte (allonge −12 %, `preferred_distance` 2,0 et `close_in_distance` 3,2 inchangés) et du lié : temps de lecture et garde à l'épée seule de l'IA (relectures de `weapons-in-hand` et `blade-clash` du 16/12/2026) | 3 | `baked-blades` | sim | S | à faire |
| `blade-clash` | Parade à l'arme et lames liées (décision du développeur du 15/12/2026, GDD §4) : toute arme pare (épée contre épée, hampe, fer), contact lame contre lame balayé sur les lames cuites ; **lié** avec choix du joueur (forcer, se dégager, rompre), levier fort contre faible, force du coup, endurance ; IA selon la difficulté ; un coup s'arrête au premier obstacle (bouclier, arme, corps) au lieu de continuer sur la cible voisine ; étincelles et son par signaux ; relecture complète et contre-relecture faites, corrections vérifiées le 17/12/2026 (`35cf289`) ; reste la phase B après la fusion de `weapons-in-hand` (fusion de la branche de phase, §5.11 renuméroté, parade au fort de la lame, garde contre la parade par-derrière) | 3 | `baked-blades` | sim | L | relecture |
| `carried-shield-zones` | Bouclier porté sans garde et zones touchées : aujourd'hui 77 à 86 % des coups légers au corps tombent sur les bras (×0,6), à travers le bouclier porté ; un écu au bras arrête la lame qui le rencontre, mais il faut alors pouvoir le contourner (jambes, tête, côté de l'épée) : à décider avec le développeur, lié aux directions d'attaque (relecture de `baked-blades` du 15/12/2026) | 3 | `baked-blades` | sim | M | à faire |
| `shield-durability` | Le bouclier n'est plus invincible (demande du développeur du 15/12/2026) : points de vie par bouclier dans son `.tres` (écu, rondache, pavois), usure selon la force et le type du coup (une hache fend le bois, une masse l'ébranle, les flèches plantées comptent), états visibles (fissuré, fendu) puis bouclier brisé qui tombe en morceaux ; le soldat continue sans bouclier ; lié au lot `destruction` (bois à trois états) | 3 | `weapons-in-hand` | sim | M | à faire |
| `guard-stamina` | On ne pare plus à l'infini (demande du développeur du 15/12/2026) : chaque parade (bouclier ou arme) coûte de l'endurance selon la force du coup et le levier, régénération plus lente en garde ; à zéro, la garde casse (déséquilibre, garde indisponible un temps) ; jauge visible pour le joueur ; mesurer d'abord pourquoi la parade paraît infinie aujourd'hui (coût, régénération, garde tenue à zéro) ; IA recalée avec `duel-ai-retune` | 3 | `blade-clash` | sim | M | à faire |
| `guard-coverage` | Trous de la garde levée trouvés à la relecture de `weapons-in-hand` (16/12/2026), déjà présents avant ce lot : un coup lourd de face à 0,7 m contre une garde levée ne donne ni parade ni touche ; les coups légers côté bouclier entre 105 et 165° touchent le torse malgré la garde ; trouver la cause dans le balayage et les volumes, tests par angle et distance ; contre-relecture de `weapons-in-hand` du 17/12/2026 : à ±15°, 3 des 4 parades perdues viennent de la rondache réelle, plus étroite de 16 mm (pas de l'épée) ; le coup lourd à 0,7 m côté bouclier à 150° reste touché à la tête sans explication | 3 | `weapons-in-hand` | sim | S | à faire |
| `win-trace-parity` | Le duel à l'épée diverge entre Linux et Windows (n4 `751510f6…`, Linux `6ff8e050…` ; déjà sur la base : `32ed549c…` contre `e776bc54…`, premier écart au tick 42, un ulp sur z) : trouver l'opération en cause et la faire passer par `EngineMath` ou le C++, test de parité sur n4 ; indispensable au multijoueur (relecture de `weapons-in-hand` du 16/12/2026) | 3 | `weapons-in-hand` | sim | M | à faire |
| `weapons-gpu-bench` | Refaire le banc GPU des armes : celui du portable était limité par le processeur (150 soldats au LOD 0, GPU à 17–26 %) ; simulation figée ou vraie répartition des niveaux de détail, mesure sur n4 ; isoler le surcoût du bouclier visible sur le portable ; sur n4 les modèles coûtent +0,05 à +0,09 ms et le fondu `ALPHA` rien (relecture de `weapons-in-hand` du 16/12/2026) | 3 | `weapons-in-hand` | outils | S | à faire |
| `unit-churn-crash` | Godot avorte (`SIGABRT`, sans message) après environ 5 500 unités créées puis libérées dans un même processus, déjà avant `blade-clash` (contre-relecture du 16/12/2026) : trouver la fuite ou la ressource épuisée (RID, nœuds orphelins, physique, C++) ; une longue partie avec beaucoup de morts et de renforts y arriverait ; test de charge | 3 | — | outils | S | à faire |
| `ranged-line-of-fire` | L'IA de tir regarde sa ligne de tir : trouvé par `menus` le 17/12/2026, sur `battle_01` les deux commandants étaient tués d'un trait à la tête dans la première seconde par leur propre arbalétrier posté derrière eux (`RangedAIController` ne voit pas les amis sur la trajectoire) ; tireurs mis sur les ailes en attendant ; l'arbalète ne tire pas à travers un ami, l'arc peut tirer en cloche par-dessus les rangs comme les archers en arrière d'une ligne (pratique historique), sinon il se déplace ou attend ; test : aucun trait ne touche un ami sur `battle_01` | 3 | `ranged` | ia | S | à faire |
| `sword-blows` | Coups variés choisis par la direction de la souris au clic (décision du développeur du 15/12/2026, GDD §4 ; avancé de la version 3) : taillades par le haut, horizontale et remontante des deux côtés (*Oberhau*, *Mittelhau*, *Unterhau*), estoc aux défauts de l'armure, puis feinte, coups de bouclier et de pommeau ; le clic ne règle que la force ; un `BakedBlow` par coup ; pas d'indicateur de direction ; l'IA choisit ses coups selon la difficulté ; à confirmer au départ : parade directionnelle et manette ; lié à `carried-shield-zones` (contourner le bouclier) et `duel-ai-retune` ; garde du bouclier qui suit le coup : bord sous les yeux au repos, levée vers un coup haut dans la simulation et à l'écran, ce qui supprime l'écart entre le bouclier dessiné et le solide en 1re personne (décision du 17/12/2026) ; de `blade-clash` : figer les forces du coup déjà arrivé (`BladeContact`) ; après une rupture, la lame de celui qui a rompu n'arrête plus le coup qui le poursuit (*Nachreisen*) même s'il a retrouvé sa garde : à revoir avec les forces figées | 3 | `blade-clash`, `weapons-in-hand` | sim, visuel | L | à faire |
| `on2-costs` | Coûts en O(n²) : `_threat_near` (grille des attaquants, −1,3 ms par tick à 150), `stamina_changed` (une fois par pas) (3.3) ; fusionné le 14/12/2026 dans `cc3d7e5` | 3 | `ranged` | sim, visuel | S | fait |
| `tick-budget` | Budget par tick : décision espacée, animation au LOD, solveur de contacts (3.2) | 3 | `baked-blades`, `on2-costs` | sim | L | à faire |
| `cpp-setup` | Mise en place du C++ (GDExtension, godot-cpp 4.7) : compilation Linux et Windows, une première fonction portée avec ses tests (fusionné le 14/12/2026 dans `a7434d9` : géométrie de la perception de duel, identique au bit près) | 3 | — | outils | S | fait |
| `cpp-win-parity` | Écart C++ / GDScript sous Windows (17 cas sur 67 605 au dernier bit, vu sur n4 le 14/12/2026) : cause (`atan2` de l'UCRT ≠ celui du moteur, 93 sur 100 000), corrigé en appelant celui du moteur (`EngineMath`, 0 écart, +21 ns sous Windows) ; règle de calcul pour `sim-cpp` dans TECH §2.1, gardée par le lint et par le contrôle des imports des bibliothèques (`check_native_imports.sh`) ; `windows_pc.sh` rend le code de ce qu'il lance | 3 | `cpp-setup` | outils | S | fait |
| `sim-cpp` | Cœur de la simulation en C++, en monde de simulation à tableaux (une boucle pour tous les soldats, les nœuds n'affichent que) : tick d'unité et combat, trajet des lames, contacts, perception et décision de l'IA, projectiles ; coût du déplacement mesuré ; mêmes tests GDScript (3.10) | 3 | `cpp-setup`, `cpp-win-parity`, `tick-budget` | sim | L | à faire |
| `sim-threads` | Simulation sur plusieurs cœurs : perception, décision, lames et contacts en parallèle, fusion dans un ordre fixe, mesures 6 et 12 cœurs (3.11) | 3 | `sim-cpp` | sim | M | à faire |
| `crowd-vat` | Foules animées par la carte graphique : animations en textures (VAT) et `MultiMesh` au-delà d'une distance, transition vers le squelette (3.12) | 3 | `tick-budget` | visuel | L | à faire |
| `unit-scene` | Une seule scène d'unité ; duel et classes sortent de `tests/` (3.4) | 3 | `ranged` | sim | M | à faire |
| `limb-zones` | Zones de dégâts des avant-bras et des tibias (3.5) | 3 | `ranged` | sim | S | à faire |
| `determinism-win` | Déterminisme Linux / Windows comparé tick par tick (3.6) | 3 | — | outils | S | fait |
| `full-tres` | Toutes les valeurs d'équilibrage écrites dans les `.tres` (3.7) | 3 | `ranged` | outils | S | à faire |
| `physics-interp` | Interpolation de physique (3.8) | 3 | `ranged` | visuel | S | à faire |
| `n4-test-slots` | Suites de tests complètes lancées sur n4 (24 fils, 64 Go) en plusieurs exemplaires à la fois, une copie du dépôt par emplacement, en priorité basse pour ne pas gêner le développeur (demandé le 14/12/2026 : cinq agents se partagent les 14 Go du portable ; fusionné le 14/12/2026, `tools/run_suite.sh`) | 3 | — | outils | S | fait |
| `flaky-ragdoll-test` | Test fragile des pantins (3.9) : cause trouvée (temps de pose selon le tick global du coup), test corrigé ; fusionné le 14/12/2026 dans `cc3d7e5` | 3 | — | outils | S | fait |
| `ragdoll-settle` | Chute des pantins réaliste : certains corps restent 2 à 3 s en équilibre sur un genou avant de basculer (vu à la relecture du 14/12/2026) ; mesurer la distribution des temps de pose et des poses finales, régler articulations, amortissements et poussée de mort | 5 | — | visuel | S | à faire |
| `war-bow-anchor` | Ancrage du grand arc de guerre à l'oreille : allonge d'environ 0,75 m au lieu de 0,43 m, inclinaison de la tête vers la corde, `muzzle_offset` et volume de tête recalés (limite la plus visible relevée à la relecture d'`archer-stance` du 15/12/2026) | 2b | `archer-stance` | sim, visuel | M | à faire |
| `aim-camera-head` | Visée à l'arc et à l'arbalète en 3ᵉ personne : caméra décalée par-dessus l'épaule droite, à côté de la tête, comme les jeux AAA à la 3ᵉ personne ; la tête n'est plus réduite ni rendue transparente (refusé par le développeur le 15/12/2026) et ne recouvre jamais le réticule ; la flèche part de l'arc vers le point sous le réticule (parallaxe corrigée côté commande) ; défaut vu par le développeur le 15/12/2026 (« la tête est rentrée dans le corps ») | 2b | `archer-stance` | visuel | S | fait |
| `aim-camera-high` | Cadrage de la visée vers le haut à la 3ᵉ personne : la caméra passe aujourd'hui sous l'épaule (−0,23 m à +15°, −0,8 m à +40°) comme une caméra orbitale ; le tir haut est courant pour un archer, cadrage AAA à trouver (pivot, recul, décalage selon l'élévation), tête toujours visible et réticule dégagé (relecture d'`aim-camera-head` du 15/12/2026) | 2b | `aim-camera-head` | visuel | S | à faire |
| `hit-volumes-rest-pose` | Les volumes de touche suivent la pose affichée : angle de repos des épaules (environ 37° dans l'animation de repos) dans `HitVolumeProfile` en plus de la torsion, mesure absolue du solide du bouclier contre le bouclier affiché ; écart actuel d'environ 10 à 12 cm à l'épaule (relecture d'`archer-stance` du 15/12/2026) ; change l'équilibre de la mêlée, donc mesures avant/après | 3 | `archer-stance` | sim | S | fait |
| `soldier-ai` | Soldat IA, arbre LimboAI : repérer, engager, combattre, repli | 3 | `unit-scene` | ia | L | à faire |
| `squads` | Escouades, formations (ligne, colonne, cercle, mur de boucliers), chemin par escouade | 3 | `unit-scene` | ia | L | à faire |
| `tactical-view` | Vue tactique : caméra haute, clic sur la carte, curseur au stick ; démarré le 14/12/2026 en parallèle à la demande du développeur (ne touche pas aux fichiers de `archer-stance`) | 3 | — | ui, visuel | M | fait |
| `orders` | Ordres : raccourcis, roue d'ordres (souris et stick), ordres en vue tactique | 3 | `squads`, `tactical-view` | ui | M | à faire |
| `morale-hooks` | Direction des coups (face, flanc, dos) et pertes par escouade | 3 | `squads` | sim | S | à faire |
| `commander-v0` | Commandant IA v0 : tenir, attaquer de front, déborder | 3 | `orders`, `soldier-ai` | ia | M | à faire |
| `bench-150` | Bench 150 soldats avec IA, niveaux de détail de l'IA et des animations | 3 | `sim-cpp`, `sim-threads`, `soldier-ai` | sim | M | à faire |
| `battle-v0` | Bataille rangée v0 : 75 contre 75, reprise d'un soldat à la mort | 3 | `commander-v0`, `bench-150` | jeu | M | à faire |
| `ai-tools-n4` | Forge, ComfyUI avec CHORD, TRELLIS.2 sur le PC fixe (12 Go) | 4 | — | assets | M | à faire |
| `sketchfab-choice` | Choisir les modèles Sketchfab à garder : casques (bassinet, chapel de fer, salade), gambison, maille, armure de chevalier, tente, charrette, tonneaux, palissade ; les armes restent les nôtres (tranché le 14/12) | 4 | — | toi | S | fait |
| `sketchfab-import` | Intégrer les 10 modèles Sketchfab retenus : échelle, allègement, LOD, licences, crédits | 4 | `sketchfab-choice` | assets | M | à faire |
| `museum-refs` | Références des musées en accès ouvert (Met API v1.1, Cleveland, Rijksmuseum, Smithsonian ; CC0 vérifié objet par objet) : script qui cherche armes, armures, casques et boucliers de 1300 à 1500, tableau et planches d'images hors dépôt ; des références seulement, car il n'existe presque aucun scan 3D de la période (recherche du 16/12/2026) | 4 | — | outils | S | à faire |
| `scripted-armour` | Armure de plates modélisée par script Blender comme les armes (harnois et bassinet vers 1400–1450, d'après `museum-refs`), plaques articulées sur le squelette MPFB2, maille par shader ; TRELLIS.2 reste pour les objets organiques (piste du développeur du 16/12/2026) | 4 | `blender-tools`, `mpfb2-body`, `museum-refs` | assets | L | à faire |
| `pbr-textures-pack` | Matériaux CC0 choisis dans ambientCG, Poly Haven, cgbookcase et 3DTextures.me (cuir, bois, tissu, fer, pierre), importés avec leurs lignes au registre ; ShareTextures refusé, car ses conditions interdisent la redistribution (recherche du 16/12/2026) | 4 | — | assets | S | à faire |
| `freemocap-trial` | Essai de capture de mouvement à la maison avec FreeMoCap (AGPL, outil hors dépôt), avec le développeur : 2 à 3 caméras à 60 images/s, gestes d'escrime rapides ; mesurer tremblements, glissement des pieds et mains cachées ; il n'y a pas d'export BVH, donc les points 3D seront reciblés par notre script | 4 | `blender-tools` | outils | S | à faire |
| `fencing-capture` | Capturer les gardes et les coups des traités (Liechtenauer, Fiore) avec FreeMoCap, script points 3D vers squelette, clips pour `sword-blows` et les animations du combat | 4 | `freemocap-trial`, `rig-retarget` | assets, outils | L | à faire |
| `bandai-locomotion` | Recibler les mouvements de Bandai Namco Research (jeux 1 et 2, CC BY-NC 4.0, mention NC) sur notre squelette : marche, course, pas de côté et styles (fatigué, blessé…) pour varier la foule ; leurs rares gestes de combat ne servent pas | 4 | `rig-retarget` | assets | M | à faire |
| `photogrammetry-n4` | Photogrammétrie avec Meshroom 2025.1 (MPL-2.0, CUDA) sans interface sur le PC fixe ; protocole de prise de vue au téléphone avec Open Camera (exposition, balance des blancs et mise au point verrouillées) ; objets mats seulement : écorce, souches, cuir, bois | 4 | — | outils | M | à faire |
| `eztree-trial` | Essai d'EZ-Tree (MIT, écorces CC0) : arbres avec niveaux de détail exportés en GLB par Chromium sans fenêtre, mesurés au bench, comparés à MTree | 1b | — | assets | S | à faire |
| `better-trees` | Arbres de meilleure qualité (MTree, feuilles scannées) ; cible visuelle du 17/12/2026 (ROADMAP phase 1b) : essences d'Europe tempérée (chêne, hêtre, charme, frêne, bouleau, pin sylvestre, aulne au bord de l'eau), écorces et feuilles scannées, feuillage translucide au contre-jour, niveaux de détail | 1b | `blender-tools`, `eztree-trial`, `nature-sources` | assets | M | à faire |
| `nature-sources` | Recherche des sources pour une nature réaliste (cible du 17/12/2026, ROADMAP phase 1b) : plantes, buissons et arbres scannés ou générés d'Europe de l'Ouest (graminées, trèfle, fleurs, mousse, litière, fougère, noisetier, ronce, aubépine, prunellier, sureau, chêne, hêtre, charme, frêne, bouleau, pin) ; CC0, CC BY ou NC marqué, jamais ND pour un fichier retouché, rien de payant, pas de Megascans (licence limitée à Unreal), pas de Hunyuan3D ; générateurs (EZ-Tree, MTree, nœuds de géométrie Blender) ; protocole de scan de feuilles à plat pour le développeur ; tableau des licences vérifiées et jeu conseillé | 1b | — | assets | S | à faire |
| `nature-light` | Lumière et atmosphère au niveau des références du 17/12/2026 : éclairage global, brouillard volumétrique et rayons de soleil, ombres douces, occlusion ambiante, transmission de la lumière dans les feuilles et l'herbe, tonemapping AgX et étalonnage, anticrénelage temporel contre le scintillement de l'herbe ; rendu « cinéma » léger en partie et fort hors partie (écran titre, ralentis, caméra libre) ; captures aux cadrages des références ; bench des 150 soldats sur n4 (haut) et le portable (bas) | 1b | — | carte | M | à faire |
| `ground-cover` | Herbe et couvre-sol réalistes (cible du 17/12/2026) : prairie de fin de printemps dense, graminées courtes et hautes en touffes, trèfle et fleurs (pâquerette, bouton d'or, pissenlit, plantain), mousse, litière et brindilles en sous-bois, pierres à moitié enterrées, bords de chemin ; shader d'herbe avec ombre au pied, transmission, variation de teinte et vent ; textures du sol accordées à l'herbe et fondu au loin ; herbe sèche en petites plaques sur les crêtes ; bench | 1b | `nature-sources`, `nature-light`, `pbr-textures-pack` | carte, assets | L | à faire |
| `shrubs-hedges` | Buissons et haies réalistes (cible du 17/12/2026) : buissons feuillus denses en lisière et en haie (noisetier, ronce, aubépine, prunellier, sureau, cornouiller), sous-bois de fougères et de ronces ; effet sur le déplacement à décider (une ronce gêne la marche) ; bench | 1b | `nature-sources`, `nature-light` | carte, assets | M | à faire |
| `image-quality-study` | Étude de la qualité d'image AAA (demande du développeur du 17/12/2026) : ray tracing (ce que Godot 4.7.2 expose : pipelines de ray tracing du RenderingDevice, éclairage global, réflexions, ombres), SDFGI et ses successeurs, réflexions, upscaling (FSR, DLSS, XeSS par extension, licences), flou de mouvement, ombres de contact, effets de lentille ; coût mesuré sur n4 avec 150 soldats ; ce qui demanderait de changer de version du moteur est signalé, pas fait (stack figée) | 9 | `nature-light` | outils | S | à faire |
| `map-props` | Objets médiévaux sur la carte : tentes, charrettes, tonneaux, palissades, clôtures | 1b | `sketchfab-import` | carte | M | à faire |
| `dream-loop` | Boucles de rendu sur 5 points de vue de référence | 1b | `ai-tools-n4` | carte | M | à faire |
| `impostors` | Impostors des arbres lointains (quand le bench le justifiera) | 1b | `bench-150` | carte | M | reporté |
| `rig-retarget` | Rig et reciblage des animations V1 sur le corps MPFB2 | 4 | `mpfb2-body` | visuel | L | à faire |
| `swordsman` | Épéiste complet : deux armures, tabard et blason par armée | 4 | `rig-retarget`, `weapons-in-hand`, `sketchfab-import`, `bench-150`, `scripted-armour` | assets | L | à faire |
| `real-soldiers` | Les vrais soldats remplacent les formes simples dans la bataille | 4 | `swordsman`, `battle-v0` | visuel | M | à faire |
| `vfx` | Effets Effekseer (étincelles, sang, poussière, éclats), ralenti à l'impact | 5 | `ranged` | visuel | M | à faire |
| `loot` | Ramasser armes, boucliers et carquois ; inventaire simple | 5 | `ranged` | sim | M | à faire |
| `armor-damage` | Armures et types de dégâts | 5 | `ranged` | sim | M | à faire |
| `skills-v1` | Compétences V1 | 5 | `unit-scene` | sim | L | à faire |
| `ranged-squads` | Archers et arbalétriers en escouade : volées, tir à volonté | 5 | `squads`, `soldier-ai` | ia | M | à faire |
| `ranged-anims` | Vraies animations de tir à l'arc et à l'arbalète | 5 | `rig-retarget` | visuel | M | à faire |
| `ranged-soldiers` | Archer et arbalétrier : modèles et équipements | 5 | `swordsman` | assets | M | à faire |
| `mixed-battle` | Bataille mixte lisible : épéistes, archers, arbalétriers | 5 | `ranged-squads`, `vfx`, `battle-v0` | jeu | M | à faire |
| `terrain-analysis` | Lecture du terrain : hauteurs, couverts, gués, lignes de vue (cartes d'influence), conçue avec son premier client, le commandant | 5b | `squads` | ia | M | à faire |
| `morale` | Moral et déroute, version simple | 5b | `morale-hooks`, `commander-v0` | ia | M | à faire |
| `strategic-ai` | IA stratégique : fixer et déborder, revers, tenaille, réserve, armes combinées, ruses | 5b | `commander-v0`, `terrain-analysis`, `ranged-squads`, `morale`, `battle-v0` | ia | L | à faire |
| `ambience` | Ambiances (vent, oiseaux, rivière, forêt), mixage 3D et occlusion ; écoute du développeur le 17/12/2026 : niveaux, retour des oiseaux en 2 min 25 s et étouffement validés ; **corbeaux sur les morts et chevaux à ajouter dans ce lot** (sa décision) | 6 | — | audio | M | relecture |
| `acestep-trial` | Essai d'ACE-Step 1.5 (MIT, code et poids) sur le PC fixe, en serveur sans interface : musiques calme, tension et combat, comparées à des enregistrements libres de musique médiévale, avant le lot `music` | 6 | — | audio | S | à faire |
| `music` | Musique adaptative (calme, tension, combat), sous licence libre | 6 | `acestep-trial` | audio | M | à faire |
| `voice-orders` | Cris et ordres à la voix | 6 | `orders` | audio | M | à faire |
| `audio-pass` | Passe audio complète sur les vrais soldats ; remplacer le claquement d'ailes synthétique de l'envol des oiseaux par un vrai enregistrement (développeur, 17/12/2026 : « c'est mieux, mais OK pour l'instant ») | 6 | `real-soldiers`, `ambience`, `music`, `voice-orders` | audio | M | à faire |
| `menus` | Menus et déroulement d'une partie, écran de fin, navigation à la manette ; décisions du 17/12/2026 : revanche avec une **nouvelle graine**, effectifs de 6 à 75 par armée pour l'instant (plus à terme) | 7 | — | ui | M | relecture |
| `ui-art-brief` | Direction artistique de l'interface (blasons, cadres, fond de titre, HUD, références) : le développeur la crée et la fournit (17/12/2026) ; livrée le 17/12/2026 : kit « Castle Reconquest » v2 (fer noirci, cuir, laiton, braise pour le focus ; polices Texturina et EB Garamond, OFL), rangé hors dépôt dans `scratchpad/ui_pack/` jusqu'à son intégration | 7 | — | toi | S | fait |
| `ui-art` | Appliquer la direction artistique du développeur aux menus et au HUD : thème, polices, blasons, cadres, fond de titre ; kit v2 du développeur (PNG 1× et 2×, marges des 9 tranches, palette, blasons des 5 armées) ; fonds d'écran, de chargement et vignettes rendus depuis le jeu sous ses voiles ; fait par l'auteur de `menus` juste après les corrections de sa relecture, puisque ce sont les mêmes fichiers | 7 | `menus`, `ui-art-brief` | ui | M | à faire |
| `arena` | Mode Arène 1 contre 1 : carte, deux manches gagnantes | 7 | `unit-scene` | jeu | M | à faire |
| `map-generator` | Générateur de cartes v1 : relief, rivière, forêts, graine (commencé le 14/12/2026 sur `t3/map-generator`, mis en pause le soir même pour garder le quota de la semaine aux relectures ; reprise après le 16/12/2026, notes dans `scratchpad/reports/2026-12-14/generateur_cartes/REPRISE.md`) | 7 | — | carte | L | reporté |
| `favor` | Faveur du public : barème et paliers | 7 | — | jeu | M | fait |
| `sponsor-chests` | Coffres des sponsors, avantageux ou piégés | 7 | `favor`, `loot` | jeu | M | à faire |
| `hunger-games` | Mode Hunger Games : 2 × 2 km, zone qui se resserre, loot | 7 | `map-generator`, `squads`, `soldier-ai`, `sponsor-chests`, `menus` | jeu | L | à faire |
| `tournament` | Mode Tournoi | 7 | `arena`, `battle-v0`, `menus` | jeu | M | à faire |
| `destruction` | Pièces destructibles en bois à trois états, débris Jolt | 8 | — | sim | L | à faire |
| `trenches` | Fossés et tranchées : terrain, collision et navmesh modifiés en jeu | 8 | — | carte | M | à faire |
| `voxel-trial` | Essai godot_voxel pour la sape, dans un volume isolé | 8 | — | outils | M | à faire |
| `building` | Construction par le joueur et les bots : pieux, barricades, pavois | 8 | `destruction`, `soldier-ai`, `orders` | sim | M | à faire |
| `siege-models` | Engins de siège modélisés par script : bélier, échelles, tour, trébuchet, mantelet | 8b | `weapon-models` | assets | M | à faire |
| `castle` | Château modulaire en pierre, destructible par brèches | 8b | `destruction` | assets | L | à faire |
| `cities` | Cités fortifiées | 8b | `castle` | carte | L | à faire |
| `siege-engines` | Engins utilisables : pousser le bélier, monter aux échelles, tirer au trébuchet | 8b | `siege-models`, `destruction`, `unit-scene` | sim | L | à faire |
| `save-game` | Sauvegarde en cours de partie (solo) | 8b | `battle-v0` | outils | M | à faire |
| `siege-ai` | IA de siège, en attaque et en défense | 8b | `strategic-ai`, `castle`, `siege-engines` | ia | L | à faire |
| `siege-mode` | Mode Siège : roi et sa garde (joué ou IA), ordres de siège, deux variantes, durée au choix, essai de 3 h | 8b | `siege-ai`, `cities`, `menus`, `save-game` | jeu | L | à faire |
| `day-night-weather` | Jour et nuit, météo (pluie, brouillard, boue) | 9 | — | carte | M | à faire |
| `options-menu` | Menu d'options : préférences, graphismes, touches au clavier, à la souris et à la manette | 9 | `menus` | ui | M | à faire |
| `polish-pass` | Passe de performance et de finition visuelle | 9 | `options-menu`, `day-night-weather` | visuel | M | à faire |
| `godot-48` | Passage à Godot 4.8 (avec l'accord du développeur) | 9 | — | outils | M | reporté |
| `net-trial` | Essai réseau tôt : le duel en LAN entre deux instances sans fenêtre (addon netfox : accord du développeur) | 10 | `unit-scene` | réseau | M | décision |
| `multiplayer` | Multijoueur : hôte, jusqu'à 5 joueurs, prédiction et compensation | 10 | `net-trial`, `battle-v0` | réseau | XL | à faire |
| `windows-build` | Build Windows (export) | + | — | outils | S | à faire |
