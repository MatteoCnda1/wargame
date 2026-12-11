# Journal des relectures croisées

Chaque changement est relu par une IA d'un autre fournisseur que son auteur avant d'être fusionné ([.claude/skills/cross-review/SKILL.md](../.claude/skills/cross-review/SKILL.md)). Une ligne par relecture.

| Date | Sujet | Auteur | Relecteur | Verdict | Corrigées / rejetées | Notes |
|---|---|---|---|---|---|---|
| 11/12/2026 | Phase 1 complète (carte, navmesh, végétation) | Claude Opus 5.5 | Claude Fable 5.2 | Après corrections | 13 / 0 (3 reportées) | Reportées : identifiants du `.tscn` qui changent à chaque reconstruction, bench avec 2 variantes par espèce, test de toutes les entrées de grotte |
| 11/12/2026 | Phase 1b : érosion, textures d'érosion, rochers sur les pentes (`e9e6dc9`, `574ae79`) | Claude Opus 5.5 | Codex gpt-6-luna | À garder après corrections | 1 / 0 | `cell_size` décimal tronqué : passé en entier. Doute non reproduit : le nettoyage du navmesh pourrait retirer un petit polygone de liaison à une arête triple (1 seul cas sur la carte, chemins vérifiés). Bench bas 7,8 ms. |
| 11/12/2026 | Ciel procédural, nuages, LUT (`e39fa63`, `adfc38b`) | Gemini 4 Hydrogen | Codex gpt-6-luna | À fusionner après corrections | 1 / 0 | Nuages étirés en bandes à l'horizon (couche plane projetée à plus de 100 km) : projection sur un dôme courbé et fondu dans la brume, corrigé par Claude (auteur sans quota). Surcoût mesuré : < 0,3 ms en bas, ≈ +0,5 ms en haut. |
| 11/12/2026 | Contre-relecture : dôme courbé des nuages (`268b3bf`) | Claude Opus 5.5 | Codex gpt-6-luna | Correction validée | 0 / 0 | Restent de légères bandes tout près de l'horizon, atténuées par la brume (mineur, accepté). Bench bas 7,9 ms avec le ciel. |
