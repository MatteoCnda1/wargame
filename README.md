<img src="assets/icon.svg" width="64" height="64" alt="">

# wargame

Jeu PC de batailles médiévales réalistes entre armées (Godot 4.7, Terrain3D, Jolt, LimboAI, Effekseer).

- [Game Design Document](docs/GDD.md)
- [Architecture technique](docs/TECH.md)
- [Pipeline d'assets](docs/ASSET_PIPELINE.md)
- [Plan d'action](docs/ROADMAP.md)

## Développement

Godot 4.7.2 (`godot` dans le PATH). Rien ne s'ouvre à l'écran : tout se lance en headless ou hors écran.

```sh
godot --headless --path . --import                                # import (après un clone ou de nouveaux assets)
godot --headless --path . --script res://tests/run_tests.gd       # tests (code de sortie 1 si échec)
tools/render_offscreen.sh capture res://tests/sandbox/sandbox.tscn /tmp/frames 60   # captures PNG
tools/render_offscreen.sh run res://tests/sandbox/sandbox.tscn 300                 # lancement de vérification
```

Pour jouer soi-même à la scène de test : ouvrir le projet dans l'éditeur et lancer (F5). Clic droit maintenu pour regarder, ZQSD/WASD pour bouger, E/A pour monter/descendre, F12 pour l'overlay de performance.
