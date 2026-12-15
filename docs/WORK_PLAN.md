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
**En cours ou en relecture** (0) : aucun

**Prêts à démarrer, zone libre** (27), du plus prioritaire (chemin critique) au moins prioritaire :

| Lot | Zone | Taille | Priorité |
|---|---|---|---|
| `tick-budget` Budget par tick : décision espacée, animation au LOD, solveur de contacts (3.2) | sim | L | 26 |
| `unit-scene` Une seule scène d'unité ; duel et classes sortent de `tests/` (3.4) | sim | M | 24 |
| `destruction` Pièces destructibles en bois à trois états, débris Jolt | sim | L | 16 |
| `blender-tools` Blender 5.x, MPFB2 et le skill Blender | assets | S | 15 |
| `siege-models` Engins de siège modélisés par script : bélier, échelles, tour, trébuchet, mantelet | assets | M | 14 |
| `sketchfab-import` Intégrer les 10 modèles Sketchfab retenus : échelle, allègement, LOD, licences, crédits | assets | M | 10 |
| `weapons-in-hand` Épée et bouclier réalistes sur le mannequin, écu ou rondache au choix (collision et garde suivent le bouclier) (2b, étape 2) | visuel | M | 10 |
| `loot` Ramasser armes, boucliers et carquois ; inventaire simple | sim | M | 8 |
| `menus` Menus et déroulement d'une partie, écran de fin, navigation à la manette | ui | M | 6 |
| `ai-tools-n4` Forge, ComfyUI avec CHORD, TRELLIS.2 sur le PC fixe (12 Go) | assets | M | 4 |
| `ambience` Ambiances (vent, oiseaux, rivière, forêt), mixage 3D et occlusion | audio | M | 4 |
| `blade-clash` Parade à l'arme et lames liées (décision du développeur du 15/12/2026, GDD §4) : toute arme pare (épée contre épée, hampe, fer), contact lame contre lame balayé sur les lames cuites ; **lié** avec choix du joueur (forcer, se dégager, rompre), levier fort contre faible, force du coup, endurance ; IA selon la difficulté ; un coup s'arrête au premier obstacle (bouclier, arme, corps) au lieu de continuer sur la cible voisine ; étincelles et son par signaux | sim | L | 4 |
| `day-night-weather` Jour et nuit, météo (pluie, brouillard, boue) | carte | M | 4 |
| `music` Musique adaptative (calme, tension, combat), sous licence libre | audio | M | 4 |
| `vfx` Effets Effekseer (étincelles, sang, poussière, éclats), ralenti à l'impact | visuel | M | 4 |
| `armor-damage` Armures et types de dégâts | sim | M | 2 |
| `carried-shield-zones` Bouclier porté sans garde et zones touchées : aujourd'hui 77 à 86 % des coups légers au corps tombent sur les bras (×0,6), à travers le bouclier porté ; un écu au bras arrête la lame qui le rencontre, mais il faut alors pouvoir le contourner (jambes, tête, côté de l'épée) : à décider avec le développeur, lié aux directions d'attaque (relecture de `baked-blades` du 15/12/2026) | sim | M | 2 |
| `trenches` Fossés et tranchées : terrain, collision et navmesh modifiés en jeu | carte | M | 2 |
| `voxel-trial` Essai godot_voxel pour la sape, dans un volume isolé | outils | M | 2 |
| `war-bow-anchor` Ancrage du grand arc de guerre à l'oreille : allonge d'environ 0,75 m au lieu de 0,43 m, inclinaison de la tête vers la corde, `muzzle_offset` et volume de tête recalés (limite la plus visible relevée à la relecture d'`archer-stance` du 15/12/2026) | sim, visuel | M | 2 |
| `aim-camera-high` Cadrage de la visée vers le haut à la 3ᵉ personne : la caméra passe aujourd'hui sous l'épaule (−0,23 m à +15°, −0,8 m à +40°) comme une caméra orbitale ; le tir haut est courant pour un archer, cadrage AAA à trouver (pivot, recul, décalage selon l'élévation), tête toujours visible et réticule dégagé (relecture d'`aim-camera-head` du 15/12/2026) | visuel | S | 1 |
| `duel-ai-retune` Réétalonner l'IA de duel après les lames cuites : la part de coups défendus mesure aujourd'hui le temps passé en garde (51 / 59 / 56 % en facile / normal / difficile au lieu de 13 / 24 / 40 %) ; recaler `guard_stance_*`, `preferred_distance`, la réaction, et rétablir des écarts stricts entre difficultés (relecture de `baked-blades` du 15/12/2026) | sim | S | 1 |
| `full-tres` Toutes les valeurs d'équilibrage écrites dans les `.tres` (3.7) | outils | S | 1 |
| `limb-zones` Zones de dégâts des avant-bras et des tibias (3.5) | sim | S | 1 |
| `physics-interp` Interpolation de physique (3.8) | visuel | S | 1 |
| `ragdoll-settle` Chute des pantins réaliste : certains corps restent 2 à 3 s en équilibre sur un genou avant de basculer (vu à la relecture du 14/12/2026) ; mesurer la distribution des temps de pose et des poses finales, régler articulations, amortissements et poussée de mort | visuel | S | 1 |
| `windows-build` Build Windows (export) | outils | S | 1 |

**Prêts, mais leur zone est occupée** (0) : aucun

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
| `weapons-in-hand` | Épée et bouclier réalistes sur le mannequin, écu ou rondache au choix (collision et garde suivent le bouclier) (2b, étape 2) | 2b | `weapon-models`, `ranged`, `shield-choice`, `aim-shield-fade`, `archer-stance` | visuel | M | à faire |
| `blender-tools` | Blender 5.x, MPFB2 et le skill Blender | 4 | — | assets | S | à faire |
| `mpfb2-body` | Corps MPFB2 seul sur le squelette actuel, animations rejouées (2b, étape 4) | 2b | `blender-tools` | assets | M | à faire |
| `baked-blades` | Trajectoires de lame cuites, indépendantes du niveau de détail, et mêlée sur les zones de coup de simulation créées pour les projectiles en 2b (3.1) | 3 | `ranged` | sim | M | fait |
| `duel-ai-retune` | Réétalonner l'IA de duel après les lames cuites : la part de coups défendus mesure aujourd'hui le temps passé en garde (51 / 59 / 56 % en facile / normal / difficile au lieu de 13 / 24 / 40 %) ; recaler `guard_stance_*`, `preferred_distance`, la réaction, et rétablir des écarts stricts entre difficultés (relecture de `baked-blades` du 15/12/2026) | 3 | `baked-blades` | sim | S | à faire |
| `blade-clash` | Parade à l'arme et lames liées (décision du développeur du 15/12/2026, GDD §4) : toute arme pare (épée contre épée, hampe, fer), contact lame contre lame balayé sur les lames cuites ; **lié** avec choix du joueur (forcer, se dégager, rompre), levier fort contre faible, force du coup, endurance ; IA selon la difficulté ; un coup s'arrête au premier obstacle (bouclier, arme, corps) au lieu de continuer sur la cible voisine ; étincelles et son par signaux | 3 | `baked-blades` | sim | L | à faire |
| `carried-shield-zones` | Bouclier porté sans garde et zones touchées : aujourd'hui 77 à 86 % des coups légers au corps tombent sur les bras (×0,6), à travers le bouclier porté ; un écu au bras arrête la lame qui le rencontre, mais il faut alors pouvoir le contourner (jambes, tête, côté de l'épée) : à décider avec le développeur, lié aux directions d'attaque (relecture de `baked-blades` du 15/12/2026) | 3 | `baked-blades` | sim | M | à faire |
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
| `better-trees` | Arbres de meilleure qualité (MTree, feuilles scannées) | 1b | `blender-tools` | assets | M | à faire |
| `map-props` | Objets médiévaux sur la carte : tentes, charrettes, tonneaux, palissades, clôtures | 1b | `sketchfab-import` | carte | M | à faire |
| `dream-loop` | Boucles de rendu sur 5 points de vue de référence | 1b | `ai-tools-n4` | carte | M | à faire |
| `impostors` | Impostors des arbres lointains (quand le bench le justifiera) | 1b | `bench-150` | carte | M | reporté |
| `rig-retarget` | Rig et reciblage des animations V1 sur le corps MPFB2 | 4 | `mpfb2-body` | visuel | L | à faire |
| `swordsman` | Épéiste complet : deux armures, tabard et blason par armée | 4 | `rig-retarget`, `weapons-in-hand`, `sketchfab-import`, `bench-150` | assets | L | à faire |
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
| `ambience` | Ambiances (vent, oiseaux, rivière, forêt), mixage 3D et occlusion | 6 | — | audio | M | à faire |
| `music` | Musique adaptative (calme, tension, combat), sous licence libre | 6 | — | audio | M | à faire |
| `voice-orders` | Cris et ordres à la voix | 6 | `orders` | audio | M | à faire |
| `audio-pass` | Passe audio complète sur les vrais soldats | 6 | `real-soldiers`, `ambience`, `music`, `voice-orders` | audio | M | à faire |
| `menus` | Menus et déroulement d'une partie, écran de fin, navigation à la manette | 7 | — | ui | M | à faire |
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
