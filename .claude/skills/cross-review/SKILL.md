---
name: cross-review
description: >
  Cross-AI review for the wargame project: work done by one AI (Claude, Codex or
  Gemini) is reviewed by an AI from another provider before it is merged into the
  phase branch. Use when a delegate returns its work, after Claude commits game
  code, at the end of a phase, or when the user asks for a review.
---

# Relecture croisée entre IA

Règle du projet : **aucune IA ne valide son propre travail.** Avant d'être fusionné dans la branche de phase, un changement est relu par un modèle d'un **autre fournisseur** que celui qui l'a écrit. On attrape ainsi les angles morts propres à chaque modèle, et on économise la session Claude, puisque les relectures de Codex et de Gemini ne la consomment pas.

## Qui relit qui

| Auteur | Relecteur par défaut | Alternative |
|---|---|---|
| Claude (Opus, Sonnet) | Codex (`gpt-6-luna`, effort `high`) | Gemini (`gemini-4-hydrogen`, `high`) |
| Codex | Gemini | Claude Fable 5.2, pour une logique difficile |
| Gemini | Codex | Claude Fable 5.2 |
| Fin de phase (tout le diff de la phase) | Claude Fable 5.2 (effort `high`) | Codex |

- Jamais le même fournisseur que l'auteur.
- Si un relecteur échoue faute de quota (Gemini a un quota individuel limité), passer à l'alternative de la même ligne et noter la substitution dans `docs/REVIEWS.md`.
- Si Codex et Gemini sont tous deux indisponibles (quota, panne), tout passe sur Claude : l'implémentation et les relectures. La relecture est alors faite par un **autre modèle Claude** que l'auteur : Fable 5.2 relit Opus ou Sonnet, et Opus relit Fable. Note-le aussi dans `docs/REVIEWS.md`.
- Les modèles disponibles changent. Vérifie avec `orchestrator_capabilities` avant de lancer une relecture.

## Quand

- **Délégué qui rend son travail** : relecture **avant** de fusionner sa branche.
- **Travail de Claude** : une relecture par fonctionnalité terminée et commitée (on regroupe les commits d'une même fonctionnalité), avant de passer à la suivante.
- **Fin de phase** : relecture complète du diff de la phase, avant de cocher la phase dans `docs/ROADMAP.md`.
- **Docs seules ou petit correctif évident** (une ou deux lignes) : pas de relecture.

## Comment lancer une relecture

Une relecture, c'est un `delegate_task` avec `role: "review"` et `isolation: "worktree"`, lancé depuis la branche qui contient le travail. Il ne faut pas créer le checkout à la main. Le brief doit se suffire à lui-même, car le relecteur n'a pas l'historique. Modèle :

```
Relecture d'un changement du projet wargame (Godot 4.7.2). Tu relis, tu ne corriges pas.

Ce qui est relu : <git diff A..B, ou la branche X comparée à Y>. Auteur : <modèle>.
But du changement : <le brief d'origine, ou un résumé de 3 à 5 lignes>.

Lis d'abord CLAUDE.md, puis les docs qui concernent le changement (docs/TECH.md, ROADMAP.md, ASSET_PIPELINE.md).

Points à vérifier :
1. Exactitude : le code fait ce que dit le but, y compris les cas limites (bords de carte, NaN, tableaux vides, divisions par zéro) et le déterminisme (même graine, même résultat).
2. Règles du projet : GDScript typé, réglages dans des .tres, pas de fenêtre à l'écran, licences dans assets/LICENSES.md (NC permis s'il y est marqué « NC », pas de ND pour un asset retouché), pas d'asset acheté (Tripo, sous abonnement du développeur, est permis ; sa ligne de licence cite l'image de départ).
3. Tests : ils couvrent le changement et passent : godot --headless --path . --script res://tests/run_tests.gd
4. Performance, si le rendu ou la carte change. Bench :
   flock /tmp/wargame-gpu.lock env RESOLUTION=320x180 tools/render_offscreen.sh run res://tests/bench/battle_01_bench.tscn 100000 -- --graphics low
   Compare avec les chiffres de docs/TECH.md §3.
5. Visuel, si le changement se voit. Captures :
   flock /tmp/wargame-gpu.lock env RESOLUTION=1280x720 tools/render_offscreen.sh run <tour.tscn> 5000 -- --out <dossier> --only <vues> --graphics low|high
   Regarde les images et juge ce que verrait un joueur : défauts, artefacts, raccords.
6. Windows, si le changement touche au code ou aux assets : `WINDOWS_PC=n4 tools/windows_pc.sh suite <branche>` (la suite complète dans un emplacement à soi, en parallèle des autres agents ; commit non poussé accepté ; code 3 si n4 ne répond pas, 4 si la suite n.a pas pu y démarrer). Sur le portable, `tools/run_suite.sh [filtres...]` lance la suite du `HEAD` sur n4 et ne se rabat sur la suite locale (sous `flock /tmp/wargame-suite.lock`) que si n4 ne répond pas ou ne peut pas la lancer (codes 3 et 4). `sync` puis `tests` (une seule copie, un utilisateur à la fois) restent possibles. Ensuite, si le rendu change : `tools/windows_pc.sh bench low high`.

Contraintes :
- Jamais de fenêtre sur l'écran de l'utilisateur.
- Préfixe chaque lancement GPU par flock /tmp/wargame-gpu.lock.
- Si la carte doit être reconstruite pour vérifier, fais-le dans ton worktree sans rien commiter.
- Ne modifie aucun fichier du dépôt.

Rapport : une liste de remarques, des plus graves aux moins graves. Pour chacune :
- gravité : bloquant, important ou mineur ;
- fichier:ligne ;
- le scénario concret qui casse, et ce qui se passe ;
- une piste de correction.
Termine par un verdict : « à fusionner », « à fusionner après corrections » ou « à refaire ». Ne signale que ce que tu as vérifié. Les doutes vont dans une section à part.
```

- Les images et les journaux vont dans `/tmp/claude-1000/-home-matteo--t3-projects-wargame/<session>/scratchpad/reviews/<sujet>/`, ou à défaut dans un dossier temporaire indiqué dans le brief.
- Plusieurs relectures peuvent tourner en parallèle : le verrou `flock` sérialise l'accès au GPU.

## Après la relecture

1. **Trier** chaque remarque : valable, déjà connue, ou rejetée. Une remarque rejetée doit avoir sa raison.
2. **Corriger** les remarques valables. Les petites, Claude les corrige lui-même. Les grosses repartent chez l'auteur, dans un nouveau `delegate_task` qui contient les remarques.
3. Si les corrections touchent la logique, faire une **contre-relecture courte** par le même relecteur, dans un nouveau `delegate_task`, centrée sur les corrections.
4. **Noter** la relecture dans `docs/REVIEWS.md` : une ligne avec la date, le sujet, l'auteur, le relecteur, le verdict, le nombre de remarques corrigées et rejetées, et la raison des rejets importants.
5. **Fusionner**, ou garder le commit. Le message de commit des corrections cite la relecture (« review fixes (Codex) »).
