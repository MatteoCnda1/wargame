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

## Mutation survivante : M02

La borne de pente (`slope_limit`) ne sert qu'aux grands sauts du lancer de rayon, loin du sol. Réduite à 0,3 × sa valeur, aucun test ne change de résultat : sur battle_01 le relief ne dépasse guère 15 m de dénivelé et un saut n'est jamais assez grand pour franchir une arête. J'ai ajouté `test_rays_at_steep_relief_from_afar` (301 rayons visés sur les triangles les plus raides, de 25 à 260 m et de 2 à 90 m de haut, comparés à la physique : écart maximal 0,3 mm), qui a aussi attrapé un défaut du test lui-même (des rochers posés sur le terrain cachent le sol aux rayons de la physique ; ces points sont écartés), mais il ne tue pas M02. Ce que la borne protège est donc couvert **par un autre test** : `test_the_slope_bound_covers_the_whole_map` vérifie que la valeur réglée (6,5) est au-dessus du triangle le plus raide de la carte (5,84). Une carte plus haute et plus raide demanderait un test de rayons qui franchissent de vrais dénivelés de plusieurs dizaines de mètres.

## Mesure de coût (14/12/2026, portable, machine partagée donc bruitée)

Micro-banc en `--headless` sur battle_01 avec 150 unités greybox (3 passes) : visée complète (rayon sur le terrain, 150 unités projetées, ligne de vue des candidats) 0,32 à 0,51 ms ; `update_units` des marqueurs (150) 0,30 à 0,44 ms ; pas de la caméra 0,03 ms. Soit environ 1 ms par image avec la vue haute, contre 16,7 ms. Ces valeurs n'ont pas été comparées avant/après sur le même poste (la vue n'existait pas avant) ; elles servent de repère.
