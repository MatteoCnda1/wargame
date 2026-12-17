# Castle Reconquest (dépôt wargame) — instructions projet

Jeu PC de batailles médiévales réalistes (Godot 4). Un développeur et Claude, sans deadline.

**Ambition AAA : le maximum de réalisme** (décision du développeur, 14/12/2026). Combat, animation, physique, IA, son et images visent le niveau d'un jeu AAA. Quand réalisme et simplicité s'opposent, on choisit le réalisme ; seules la performance mesurée ou la lisibilité peuvent l'interdire, et on le dit au développeur. Les gestes et l'équipement suivent les techniques historiques du XIVe–XVe siècle (GDD §1 et §9). Le greybox reste la méthode : on prouve le geste et les règles avec des formes simples, mais le geste lui-même doit déjà être juste. Les relectures jugent aussi le réalisme à ce niveau.

## Documents de référence (à lire avant de travailler sur une phase)
- `docs/GDD.md` — le jeu (modes, combat, armées, Faveur et sponsors). Les choix par défaut, validés, sont au §14.
- `docs/TECH.md` — stack figée, architecture, budget de performance, risques.
- `docs/ASSET_PIPELINE.md` — génération et import des assets, registre des licences.
- `docs/ROADMAP.md` — phases et critères de fin. Toujours savoir dans quelle phase on est.
- `docs/WORK_PLAN.md` — lots de travail et leurs dépendances. Le prochain lot se choisit parmi les prêts (`python3 -I tools/work_plan.py`), un seul par zone ; mettre la table à jour à chaque lot démarré, fusionné ou décidé.

## Langue
- Répondre à l'utilisateur en français. Les docs sont en français.
- Code, noms de fichiers, identifiants et commentaires en anglais.

## Stack figée (ne pas changer de version sans accord)
Godot 4.7.2-stable (Forward+), Jolt (intégré), Terrain3D 1.1.0, LimboAI 1.8.1 (GDExtension), EffekseerForGodot4 1.80.7. Navigation via le NavigationServer3D de Godot (Recast).

## Jamais de fenêtre sur l'écran de l'utilisateur
Il travaille sur la même machine. Tout se lance en headless ou hors écran :
- Import : `godot --headless --path . --import`
- Tests : `godot --headless --path . --script res://tests/run_tests.gd` (code de sortie 1 en cas d'échec)
- Suite complète d'un commit : `tools/run_suite.sh [filtres]` la lance sur le PC n4 (4 emplacements en parallèle, priorité basse, seul le travail commité part), et en local derrière `flock /tmp/wargame-suite.lock` si n4 est éteint (TECH §3)
- Captures d'images : `tools/render_offscreen.sh capture <res://scene.tscn> <dossier> [images] [fps]` (Xvnc virtuel + GPU NVIDIA)
- Lancement de vérification : `tools/render_offscreen.sh run <res://scene.tscn> [images]`, puis chercher `SCRIPT ERROR` / `ERROR` dans le log
- Le FPS mesuré sur l'écran virtuel ne veut rien dire (il est plafonné par la copie vers Xvnc) : la performance se mesure dans le moteur.
- Godot est installé dans `~/.local/opt/godot-4.7.2/`, avec la commande `godot` dans `~/.local/bin`.
- Extension C++ (`game/native/`, bibliothèques en Git LFS) : `git lfs pull` pour exécuter le jeu ou les tests ; sans elle `run_tests.gd` s'arrête en code 1 avec un message.
- Après un changement de branche qui touche le C++ (nouvelle classe ou nouveau `.gdextension`), refaire `godot --headless --path . --import`.
- `git submodule update --init native/godot-cpp` seulement pour compiler (`tools/build_native.sh`, compétence `godot-cpp`).

## Règles de code
- GDScript avec typage statique partout. Pas de C#. C++ (GDExtension) pour le cœur de la simulation (décidé le 14/12/2026, phase 3, TECH §2.1) et pour les autres points chauds mesurés au profiler.
- Une seule scène `Unit` pour le joueur et les bots, avec un contrôleur interchangeable.
- Préparer le multi : toute action passe par une commande ; la logique tourne dans `_physics_process` ; le visuel, le son et l'UI réagissent à des signaux ; `player_id` et `army_id` partout ; aléatoire avec graine.
- Équilibrage dans des Resources `.tres` (`game/data/`), pas de valeurs en dur dans le code.
- Toute fonctionnalité qui touche aux unités se mesure avec le bench « 150 soldats » (à partir de la phase 3).
- D'abord des formes simples (greybox) : on prouve le gameplay avant de produire les assets.

## Relecture croisée entre IA
- Aucune IA ne valide son propre travail. Un changement de Claude, de Codex ou de Gemini est relu par une IA d'un **autre fournisseur** avant d'être fusionné dans la branche de phase. On fait aussi une relecture complète à chaque fin de phase.
- La marche à suivre (qui relit qui, brief type, tri des remarques) est dans la compétence `cross-review` (`.claude/skills/cross-review/SKILL.md`). Chaque relecture est notée dans `docs/REVIEWS.md`.
- Des tâches bien délimitées (shader, import d'assets, outil) peuvent être confiées à Codex ou Gemini pour économiser la session Claude.

## Règles d'assets
- Aucun asset acheté. Un outil de génération sous abonnement payé par le développeur est permis si ses conditions lui laissent les droits sur ce qu'il génère (Tripo depuis le 17/12/2026). Chaque asset ajouté a sa ligne dans `assets/LICENSES.md` (pour un modèle généré : outil, date, image de départ et sa licence).
- Licences non commerciales (NC) permises, audio compris : le jeu n'est pas vendu (décision du développeur, 16/12/2026). Chaque asset NC est marqué « NC » dans `assets/LICENSES.md`, pour pouvoir le remplacer si le jeu était un jour vendu. Pas de licence ND (sans modification) pour un asset qu'on retouche.
- Pas de Hunyuan3D (licence non valable dans l'UE).
- Binaires dans Git LFS ; sources brutes (générations IA, .blend de travail) hors du dépôt.
