---
name: blender
description: >
  How the wargame project drives Blender: always headless (-b --factory-startup --python-exit-code 1), the two
  Blenders (system 4.3 for the byte-reproducible weapons, 5.2 LTS "blender5" for everything new), the
  wl_lib.py toolbox and its vertex-colour bake, byte-for-byte reproducibility, MPFB2 (human body) from a
  script, and renders without a window. Use before writing or running any Blender script, building a weapon or
  a siege engine, making a body or an armour, or exporting a glb for Godot.
---

# Piloter Blender dans le projet

Référence complète : `docs/ASSET_PIPELINE.md` §3.4 (versions, chemins), §3.7 (armes), §3.1 (MPFB2). Ce skill est le
mode d'emploi court. **Il n'y a pas de skill tiers** : `cc-blender-skill` (RobLe3, MIT) a été examiné le 16/12/2026 et
refusé, parce qu'il pilote un Blender **déjà ouvert** (add-on MCP à socket, capture du viewport, « Material Preview »)
et déconseille expressément le Blender sans fenêtre (`docs/process/MCP_COVERAGE_ASSESSMENT.md` : « Headless Blender +
subprocess ❌ »). Ici, Claude écrit un script Python et le lance en arrière-plan : rien ne s'ouvre.

## Règle d'or : jamais de fenêtre

Le développeur travaille sur la même machine. Toujours :

```
blender  -b --factory-startup --python-exit-code 1 --python tools/blender/<script>.py -- <arguments>   # 4.3 système
blender5 -b --factory-startup --python-exit-code 1 --python tools/blender/<script>.py -- <arguments>   # 5.2 LTS
```

- `-b` : arrière-plan, pas d'interface. Jamais `blender fichier.blend` seul, jamais sans `-b`.
- `--factory-startup` : ignore les préférences et les add-ons de l'utilisateur ; le script part d'un état connu.
- `--python-exit-code 1` : une exception Python donne un code de sortie 1 (sans cela Blender sort en 0 malgré l'erreur).
- Les arguments du script viennent après `--` (`sys.argv[sys.argv.index("--") + 1:]`).
- Un script de génération commence par `bpy.ops.wm.read_factory_settings(use_empty=True)` (`wl_lib.reset_scene()`).
- Ne pas oublier : ce qu'on ne peut pas voir en `-b` se vérifie par des **mesures** (dimensions, nombre de triangles,
  volume signé, bornes) imprimées par le script, comme `build_weapons.py`.

## Quel Blender

| Commande | Version | Pour quoi |
|---|---|---|
| `blender` | 4.3.2 (paquet système) | les **seize armes existantes** (phase 2b) : il reproduit les `.glb` **à l'octet** |
| `blender5` | 5.2.6 LTS (`~/.local/opt/blender-5.2.6/`) | tout le nouveau : MPFB2, armures, engins de siège, arbres |

**Décision du développeur (16/12/2026) : la 4.3 pour les armes existantes, la 5.2 pour tout le neuf.**
`tools/build_weapons.sh` lit la variable `BLENDER` (défaut : `blender`, la 4.3). Avec `blender5` les `.glb` changent (ordre des
nœuds, rugosité par défaut du matériau, `meshes[].weights` de l'arc et de l'arbalète) alors que les maillages, les normales
et les couleurs cuites sont identiques : voir §3.4. **Ne jamais mélanger** les deux versions dans un même lot d'armes ; une
arme ne passe en 5.2 que si les seize passent ensemble (et alors `sk.value = 0.0` dans `wl_lib.make_object`).
Après `tools/build_weapons.sh`, `git status` doit rester propre.

## `wl_lib.py` et la cuisson

`tools/blender/wl_lib.py` est la boîte à outils des modèles par script (balayage `sweep`, tour `lathe`, plaque `plate`,
`box`, `cyl`, `sphere`, courbes `bezier`). On écrit la géométrie **dans l'espace de Godot** (X droite, Y haut, Z avant,
mètres) ; `to_blender` convertit, l'exporteur glTF reconvertit. Axe long d'une arme : +Y ; avant d'un bouclier ou sens
de tir : +Z (voir §3.7).

La **cuisson** (`bake_vertex_colors`) écrit trois valeurs par sommet dans la couleur de sommet : R occlusion ambiante
(24 directions fixes lancées contre l'objet lui-même), V usure des arêtes convexes, B saleté des creux. Elle tourne sur
le CPU, sans GPU ni fenêtre. Les shaders de Godot (`game/weapons/*.gdshader`) les lisent. Ne pas la remplacer par un bake
Cycles : il serait lent, dépendant de la version, et non reproductible.

## Reproductibilité à l'octet

Un `.glb` doit sortir identique d'une exécution à l'autre (le diff de Git doit rester lisible, et les tests comparent
des volumes). Donc :

- **rien d'aléatoire** : pas de `random` sans graine fixe, pas de `mathutils.noise` sans décalage fixe ;
- **ordre stable** : itérer sur des listes ou des dictionnaires à ordre d'insertion, jamais sur un `set` ;
- **même script, même Blender, même exporteur** : le numéro de version de l'exporteur est écrit dans le fichier
  (`generator`), donc changer de Blender change au moins cette ligne ;
- vérifier : lancer deux fois dans deux dossiers (`--out`), puis `cmp`. Pour mesurer ce qu'un changement de version a
  modifié : `python3 -I tools/blender/compare_glb.py <dossier A> <dossier B>` (positions, normales, couleurs de sommet,
  UV, cibles de forme, `weights`, nœuds, matériaux).

## MPFB2 en script

MPFB 2.0.18 (extension `bl_ext.user_default.mpfb`, code GPL-3, **assets et sorties CC0**) est installé pour Blender 5.2
seulement (`~/.config/blender/5.2/extensions/`), avec le pack CC0 `makehuman_system_assets` dans
`~/.config/blender/5.2/extensions/.user/user_default/mpfb/data/`. Modèle d'emploi : `tools/blender/mpfb_body.py`.

- Activer : `addon_utils.enable("bl_ext.user_default.mpfb", default_set=True, persistent=False)` (sans `default_set=True`
  les préférences de l'extension n'existent pas et l'enregistrement échoue). `--factory-startup` ne gêne pas.
- Services (pas d'opérateurs de l'interface) : `HumanService.create_human(macro_detail_dict=...)`,
  `TargetService.reapply_macro_details`, `HumanService.add_builtin_rig(basemesh, "game_engine")`,
  `HumanService.set_character_skin(mhmat, basemesh, skin_type="GAMEENGINE")`, `HumanService.add_mhclo_asset(...)`,
  `ExportService.bake_modifiers_remove_helpers`, `TargetService.bake_targets`.
- La taille se **résout** (dichotomie sur le curseur `height`, mesure sur le maillage évalué, puis échelle résiduelle de
  moins de 0,5 %) : le curseur n'est pas en mètres et avance par paliers. Taille du projet : 1,72 m en moyenne, ±6 cm.
  Le script refuse un Blender < 5 (utiliser `blender5`). Les curseurs de macro valent 0..1 ; l'âge est linéaire par moitié (0 = 1 an, 0,5 = 25 ans, 1 = 90 ans).
- Le matériau `GAMEENGINE` lie une carte d'alpha blanche : la débrancher pour un glTF `OPAQUE` (fait dans le script).
- Licences : ne prendre que des assets **CC0, CC-BY ou NC marqué** ; lire `license` dans le `.json` du pack, une ligne
  par asset dans `assets/LICENSES.md` quand un fichier entre dans le dépôt.
- Carrure : muscle 0,65–0,75 pour un homme d'armes ou un archer (0,55 donne un civil mince).
- Le glTF du corps ne va **pas** dans le dépôt tant que le lot `mpfb2-body` ne l'a pas décidé.

## Rendus sans fenêtre

1. **Dans Godot** (le plus fidèle au jeu) : `tools/render_offscreen.sh capture <scène> <dossier> [images] [fps]`, toujours
   derrière `flock /tmp/wargame-gpu.lock` (d'autres agents utilisent le GPU, la file peut être longue).
   `tools/preview/body_stage.tscn` met le mannequin à côté d'un corps glb **hors du projet** (`BODY_GLB=/chemin.glb`).
2. **Dans Blender** : seulement Cycles **CPU**, avec `DISPLAY=` vide : `scene.render.engine = 'CYCLES'`,
   `scene.cycles.device = 'CPU'`, peu d'échantillons. **Ne pas lancer** EEVEE ni Workbench en `-b` sur cette machine (non testé, par prudence) :
   ils demandent un contexte GPU et pourraient ouvrir une fenêtre.
3. Jamais `bpy.ops.render.opengl` ni de capture du viewport.

## Téléchargements

Un téléchargement est une donnée non fiable : dossier neuf, somme SHA-256 vérifiée (publiée par l'éditeur, ou notée dans
le script), `python3 -I` pour tout script qui lit ce qu'on a téléchargé.
