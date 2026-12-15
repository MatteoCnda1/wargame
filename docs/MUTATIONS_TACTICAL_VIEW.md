# Mutations ciblées — lot `tactical-view` (14–15/12/2026)

Méthode : on casse volontairement une ligne du code, on lance la suite `phase3_tactical` (4 fichiers, ~740 vérifications) et on note si elle échoue. Une mutation qui survit montre un test manquant ; on l'ajoute, puis on relance la mutation. Chaque mutation part d'un arbre commité et est annulée (`git checkout`) après la mesure. Le script est dans l'historique de la conversation du lot ; chaque ligne ci-dessous donne le fichier, le changement et le résultat.

| # | Mutation | Fichier | Résultat |
|---|---|---|---|
| M01 | diagonale des triangles inversée (`fx >= 1 - fz`) | `terrain_surface.gd` | tuée (3 échecs : hauteur contre la collision, clic, rayons) |
| M02 | borne de pente des grands sauts réduite à 0,3 × | `terrain_surface.gd` | **survit** (voir ci-dessous) |
| M03 | plus de garde au sol de la caméra | `tactical_camera.gd` | tuée (5) |
| M04 | rotation non multipliée par `delta` | `tactical_camera.gd` | tuée (6) |
| M05 | lissage du déplacement avec un pas fixe | `tactical_camera.gd` | tuée (1) |
| M06 | lissage du zoom avec un pas fixe | `tactical_camera.gd` | tuée (1) |
| M07 | le bras regrandit d'un coup après un mur | `tactical_camera.gd` | tuée (1) |
| M08 | vitesse du curseur non multipliée par `delta` | `tactical_cursor.gd` | tuée (5) |
| M09 | ni zone morte ni courbe sur le stick du curseur | `tactical_cursor.gd` | tuée (5) |
| M10 | l'aimant colle le curseur à l'unité | `tactical_cursor.gd` | tuée (2) |
| M11 | commande toujours du joueur 0 | `tactical_view.gd` | tuée (4) |
| M12 | la caméra de l'unité n'est jamais reprise | `tactical_view.gd` | tuée (5) |
| M13 | le soldat n'est pas tenu en garde dans la vue | `tactical_view.gd` | tuée (4) |
| M14 | l'horloge n'est pas remise | `tactical_view.gd` | tuée (3) |
| M15 | le HUD reste caché | `tactical_view.gd` | tuée (1) |
| M16 | le bouclier n'est pas levé | `player_controller.gd` | tuée (2) |
| M17 | durée de la transition dépendante de l'image | `tactical_view.gd` | tuée (2) |
| M18 | la caméra de l'unité ne redevient pas courante | `tactical_view.gd` | tuée (4) |
| M19 | tous les marqueurs à la couleur de l'armée 0 | `tactical_markers.gd` | tuée (3) |
| M20 | commande : `player_id` et `army_id` échangés dans `to_array` | `tactical_command.gd` | tuée (2) |
| M21 | les morts sont visés et marqués | `tactical_markers.gd` | tuée (2) |
| M22 | la visée ignore la ligne de vue | `map_picker.gd` | **survivait**, tuée après l'ajout de `test_a_unit_behind_a_wall_cannot_be_designated` (2) |
| M23 | le ralenti s'applique aussi à plusieurs joueurs | `tactical_view.gd` | tuée (1) |
| M24 | le zoom ignore le curseur (ancre ignorée) | `tactical_view.gd` | **survivait**, tuée après l'ajout de `test_zoom_goes_to_the_cursor` (1) |

## Mutation M02 (borne de pente des grands sauts), tuée après la relecture

Réduite à 0,3 × sa valeur, M02 survivait : le relief de battle_01 est trop modeste pour que les grands sauts franchissent une arête. Un terrain synthétique la tue : une plaine basse, une rampe de 60 m sur 10 m (pente 6, juste sous la borne de 6,5) et une plaine haute ; 60 rayons lointains (100 à 400 m) et hauts (20 à 100 m) visés sur la rampe doivent tomber sur sa surface à moins d'un millimètre, et avec une borne de 0,3 le test constate que 46 des 60 rayons sautent par-dessus (`test_the_slope_bound_keeps_far_jumps_from_crossing_a_ramp`). M02 : tuée (échec : « worst 24622 mm »). Le test de la borne sur battle_01 (`test_the_slope_bound_covers_the_whole_map`, 5,84 sous 6,5) reste.

## Mutations de la relecture de Fable (15/12/2026)

| # | Mutation | Fichier | Résultat |
|---|---|---|---|
| R1 | `terrain.set_camera(_saved_terrain_camera)` retiré de `_restore_world` | `tactical_view.gd` | tuée (`test_the_terrain_gets_the_unit_camera_back`) |
| R2a | `real_delta := delta` (plus de division par `Engine.time_scale`) | `tactical_view.gd` | tuée (3 échecs : delta réel, transition de 0,75 s réelles à `time_scale` 0,25, déplacement) |
| R2b | `advance` n'appelle plus `_real_delta` | `tactical_view.gd` | tuée (2) |
| R5a | `_input` du contrôleur ne rejette plus les événements pendant le maintien | `player_controller.gd` | tuée (2 : cran de molette compté, clic retenu comme attaque) |
| R5b | le setter de `tactical_hold` ne remet plus `_weapon_steps` à zéro | `player_controller.gd` | tuée (1) |
| R7 | à la sortie, l'horloge revient à 1,0 au lieu de la valeur sauvegardée | `tactical_view.gd` | tuée (1 : « expected 0.5, got 1.0 ») |
| R8a | le setter `player_unit` ne libère plus l'ancien contrôleur | `tactical_view.gd` | tuée (3) |
| R8b | `update_markers` reçoit l'unité libérée sans garde | `tactical_view.gd` | détectée par l'erreur de script du moteur (le test n'échoue pas par une vérification, la suite sort en erreur) |
| R14 | `let_down()` retiré à l'entrée dans la vue | `tactical_view.gd` | tuée (4 : état, tension, flèche tirée) |
| R15 | Tab ignore `menu_open` | `tactical_view.gd` | tuée (3) |
| R4 | la borne du rayon à la boîte du terrain retirée (`enter > leave`) | `terrain_surface.gd` | survit : c'est une optimisation sans effet sur le résultat (mêmes rayons, mêmes points) ; elle est couverte par les mesures de coût de TECH §5.8 |

## Mesure de coût (14/12/2026, portable, machine partagée donc bruitée)

Micro-banc en `--headless` sur battle_01 avec 150 unités greybox (3 passes) : visée complète (rayon sur le terrain, 150 unités projetées, ligne de vue des candidats) 0,32 à 0,51 ms ; `update_units` des marqueurs (150) 0,30 à 0,44 ms ; pas de la caméra 0,03 ms. Soit environ 1 ms par image avec la vue haute, contre 16,7 ms. Ces valeurs n'ont pas été comparées avant/après sur le même poste (la vue n'existait pas avant) ; elles servent de repère.
