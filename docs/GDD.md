# Castle Reconquest — Game Design Document

> Version 0.1 — 11/12/2026. Titre du jeu : **Castle Reconquest** (décision du 17/12/2026 ; « Wargame » reste le nom du dépôt et du projet Godot).
> Rédigé à partir du cadrage du 11/12/2026. Les choix faits par défaut, validés le même jour, sont listés à la fin (§14).

## 1. Vision

Un jeu PC de batailles médiévales réalistes. Tu commandes une armée d'une cinquantaine de soldats et tu te bats en personne au milieu d'eux, à la 1re ou à la 3e personne. Plusieurs armées s'affrontent jusqu'à ce qu'il n'en reste qu'une. Le public regarde : les beaux combats rapportent des largages de sponsors, parfois piégés.

**Ambition : un jeu AAA, avec le maximum de réalisme** (décision du 14/12/2026). Gestes, combat, physique et images suivent la réalité et les techniques historiques (tir à l'arc de guerre, escrime, port de l'armure). Les compromis ne viennent que de la performance mesurée ou de la lisibilité, et ils sont écrits. Cela remplace la consigne du 13/12/2026 (« pas trop réaliste, ce n'est pas grave » pour les armes).

**Les trois piliers** (toute fonctionnalité doit servir au moins l'un d'eux) :

1. **Être dans la mêlée.** Un combat à la 1re ou à la 3e personne, lisible, lourd et brutal.
2. **Commander son armée.** Des ordres simples qui changent vraiment l'issue de la bataille, et des soldats IA crédibles.
3. **Le spectacle paie.** La Faveur du public récompense le risque et le style. Les largages créent des retournements.

**Cadre du projet** : un développeur et Claude, sans deadline, sans asset acheté (tout est généré par IA, y compris par Tripo, outil sous abonnement du développeur depuis le 17/12/2026, ou récupéré gratuitement), PC Linux d'abord. Solo contre l'IA d'abord, multijoueur ensuite.

## 2. Modes de jeu

| Priorité | Mode | Armées / équipes | Carte | Victoire |
|---|---|---|---|---|
| **P1** | **Bataille rangée** | 2 à 5 armées | ~1 × 1 km, faite main ou générée | La dernière armée qui a encore des survivants (avec le moral, phase 5b : qui tient encore le terrain, les fuyards sortis de la carte comptent comme éliminés) |
| P2 | Arène | Duel 1 contre 1 (variantes 2v2 plus tard) | Arène d'environ 80 × 50 m | Premier à 0 PV, en 2 manches gagnantes |
| P3 | Hunger Games | 3 à 5 équipes (escouades) | ~2 × 2 km | Dernier en vie. Zone qui se resserre, loot, sponsors |
| P4 | Tournoi | Tableau à élimination | Enchaîne arènes et cartes de bataille | Vainqueur du tableau (duels, mêlées par équipes, batailles) |
| P5 | **Siège** | Armée contre château, ou deux cités voisines | Château, ou deux cités fortifiées | Faire tomber le roi adverse ([détail](#mode-siège)) |

### Budget d'unités

- **Cible : 150 combattants en même temps** sur la carte. C'est la contrainte de performance qui guide toute la technique.
- La taille des armées s'adapte au nombre d'armées : 2 armées → 75 chacune, 3 → 50, 5 → 30.
- **Objectif secondaire : 250 combattants** (5 armées × 50 bots), en réduisant le détail des unités lointaines.
- Multijoueur, plus tard : jusqu'à 5 joueurs humains, un par armée, avec ses bots. Le cadrage parle aussi de « ~10 humains par équipe » : cela relève d'une phase ultérieure, on vérifiera alors ce que permet le budget.

### Mode Siège

Ajouté le 13/12/2026 à la demande du développeur. Il s'appuie sur les fortifications destructibles et se construit en phase 8b ([ROADMAP](ROADMAP.md#phase-8b--sièges-et-mode-siège)).

Le but est de **faire tomber le roi** adverse. Le roi est une unité à part : il se tient dans le donjon ou au cœur de sa cité, avec une garde rapprochée.

**Le roi peut être joué** (décidé le 13/12/2026) : le joueur défenseur l'incarne et donne lui-même les ordres de défense et d'attaque à ses troupes, depuis la vue tactique ou au milieu d'elles sur les remparts, à ses risques. Sinon, c'est l'IA qui joue le roi. Un roi joué par le joueur ne reprend pas un soldat à sa mort : sa mort fait perdre la partie.

- **Armée contre château** : une armée tient un château, l'autre l'assiège. Les assaillants gagnent s'ils tuent le roi. Les défenseurs gagnent s'ils anéantissent les assaillants ou s'ils tiennent jusqu'à la fin du temps imparti (l'armée de secours arrive).
- **Deux cités voisines** : chaque camp a sa cité fortifiée et son roi. Chacun peut attaquer l'autre, mais doit garder assez de monde chez lui : il faut répartir son armée entre l'assaut et la défense. Le premier roi qui tombe fait perdre son camp.

Ce qui fait un vrai siège :
- **en défense** : garnison sur les remparts, archers et arbalétriers aux créneaux, porte et herse, réserve qui court vers la brèche, sorties pour brûler les engins, repli vers le donjon, garde du roi ;
- **en attaque** : approche à couvert (pavois, mantelets), engins de siège (béliers, échelles, tours de siège, trébuchets), sape, assauts sur plusieurs points à la fois, feintes pour attirer la garnison d'un côté, exploitation d'une brèche ;
- **l'IA joue les deux rôles** (§5.3).

Le budget de 150 combattants reste la limite. Les murs permettent de défendre à moins nombreux (*proposition* : 50 défenseurs contre 100 assaillants, à équilibrer).

**Durée** : elle se choisit avant la partie : 30 min, 1 h, 2 h, 3 h ou plus. Les longues parties demandent une sauvegarde en cours de partie (en solo) et un plafond sur ce qui s'accumule (cadavres, flèches plantées, débris).

**Question ouverte**, à trancher avec le bench de la phase 8b : la taille des deux cartes.

## 3. Le joueur

- **Il incarne le commandant de son armée.** C'est un combattant comme les autres, mieux équipé, avec des compétences de commandement.
- **Trois vues**, avec une touche pour passer de l'une à l'autre :
  - **1re personne** : immersion, précision au tir. L'équipement se voit et pèse sur la vue : le bouclier occupe le bas et la gauche de l'écran selon sa taille, et, levé en parade, il cache une grande partie de la vue, tête comprise : c'est son rôle, protéger la tête. Par défaut, la garde de 1re personne garde le bord du bouclier **sous les yeux** (choix du développeur du 13/12/2026, qui remplace la garde couvrante validée le même jour) ; la garde couvrante reste disponible (F10 en démo, préférence du joueur en phase 9). L'épée et la main restent visibles à droite.
  - **3e personne**, caméra à l'épaule : lisibilité de la mêlée.
  - **Vue tactique** : caméra haute pour donner des ordres au clic. Le temps continue de s'écouler, avec un ralenti en option en solo.
- **Mouvements** : marcher, courir (consomme de l'endurance), sauter, s'accroupir, ramasser, interagir. Les montures viendront plus tard.
- **À sa mort**, le joueur prend le contrôle d'un soldat encore vivant de son armée. S'il n'en reste aucun, il passe en vue spectateur.

## 4. Combat

### 4.1 Corps à corps, version 1 (simple)

- Attaque légère (enchaînement de 3 coups), attaque lourde (maintenir le clic, puis relâcher), blocage (avec un bouclier ou l'arme), esquive (pas de côté ou en arrière).
- **Endurance** : les attaques, les blocages encaissés, le sprint et l'esquive la consomment. À zéro, le personnage est vulnérable.
- **Dégâts** = arme × zone touchée (tête, torse, membres) × armure × type de dégât.
- **Types de dégâts** : tranchant, contondant, perforant. Chaque type d'armure résiste différemment à chacun.
- **Collisions entre l'équipement et les corps** : boucliers, armes et corps sont solides les uns pour les autres. Deux boucliers qui se rencontrent font un choc, qui repousse les deux combattants. Aucune tête et aucun membre ne passe à travers un bouclier, ni en 1re ni en 3e personne. Pour l'instant, entre alliés, seuls les corps sont solides : les boucliers voisins peuvent se chevaucher, ce qui divise par cinq le coût d'une formation serrée (décision du 13/12/2026). Le but reste des boucliers solides entre alliés aussi, dès que l'optimisation le permettra.
- **Réactions aux coups** : le combattant touché réagit selon la direction, la zone et la force du coup : il recule, vacille, et son bras est repoussé s'il pare. Une petite poussée physique accompagne la réaction. Un coup bloqué fait aussi réagir celui qui pare, plus fort pour un coup lourd.

- **Parade à l'arme et lames liées** (décidé le 15/12/2026, lot `blade-clash`) : toute arme pare, épée contre épée comme hampe ou fer d'une autre arme, et pas seulement le bouclier. Quand deux lames se rencontrent (deux coups qui se croisent, ou un coup arrêté par l'arme de l'autre), elles restent **liées** un court instant (le *lié* des escrimes médiévales, *Anbinden* chez Liechtenauer). **Le joueur choisit la suite**, en secret et sans aide, parmi quatre voies qui forment **le cycle des maîtres** (décidé le 16/12/2026) : *forcer* bat *tenir* (par le levier, la force du coup et l'endurance) ; *tenir* (ne rien faire, c'est un choix) bat *se dégager* (qui quitte le fer devant un adversaire resté en ligne est touché) ; *se dégager* bat *forcer* (*Durchwechseln*, *Zucken*, *Abnehmen* : on cède à celui qui presse et on frappe ailleurs) ; *rompre* est sûr mais **donne l'initiative** et coûte plus d'endurance. **L'initiative est une avance de temps, pas un coup automatique** (décidé le 17/12/2026) : celui qui a rompu a reculé et doit retrouver ses appuis (0,3 s hors de tempo), l'autre est libre tout de suite et **choisit** : suivre d'un pas et frapper (le *Nachreisen*, « suivre après » : le coup part avancé, le pas le rapproche) ou revenir en garde sans rien perdre. Le joueur garde la main ; l'IA décide selon sa difficulté. Les trois autres voies gagnantes donnent un coup qui porte. **Le temps de décision** : rien n'est résolu avant 0,2 s (le temps de sentir le fer, personne ne gagne par réflexe), la fenêtre dure 0,6 s, et deux choix pris à 0,2 s l'un de l'autre sont simultanés ; un choix pris dans les premiers 0,07 s n'est pas entendu. Les lames de deux alliés ne se lient pas. L'IA choisit selon sa difficulté (elle lit le levier, et la plus lente décide encore à temps). Aucune aide : c'est la maîtrise du joueur.

- **Coups variés, choisis par la direction de la souris** (décidé le 15/12/2026, lot `sword-blows` ; avancé de la version 3). Au moment du clic, la direction du mouvement de la souris (du stick à la manette) choisit le coup ; le clic bref ou maintenu ne règle que sa force (léger ou chargé). Répertoire visé, d'après les maîtres allemands et italiens :
  - les **taillades** des deux côtés : par le haut (*Oberhau*), à l'horizontale (*Mittelhau*) et en remontant (*Unterhau*) ;
  - l'**estoc** (*Stich*), qui vise les défauts de l'armure ;
  - plus tard, la **feinte**, puis les coups de bouclier et de pommeau.

  Il n'y a pas d'indicateur de direction : le joueur lit le geste de l'adversaire. Chaque coup a sa trajectoire de lame cuite, et l'IA choisit ses coups selon sa difficulté. Le bouclier se lève vers un coup haut, dans la simulation comme à l'écran : au repos son bord reste sous les yeux, et il couvre la tête quand le coup vient haut (décision du développeur du 17/12/2026 ; c'est aussi ce qui accorde le bouclier dessiné en 1re personne avec le bouclier qui pare). **Parade directionnelle à l'épée** (décision du développeur du 17/12/2026) : en garde, la direction de la souris (du stick à la manette) place l'épée vers le coup attendu, haut, côté gauche ou droit, bas, pour le recevoir au fort de la lame ; une garde mal placée est emportée. C'est le pendant du bouclier qui suit le coup. L'IA place sa garde selon sa lecture du coup et sa difficulté. La garde fixe actuelle n'en reste que la position de repos, car une garde immobile ne peut pas couvrir les coups verticaux (relecture de `blade-clash` phase B du 17/12/2026). Reste à confirmer au début du lot : la disposition à la manette. Le développeur peut retirer des groupes de coups.

### 4.2 Distance

Implémenté en phase 2b (formes simples, poses provisoires) ; l'architecture est dans [TECH §5.6](TECH.md#56-arc-et-arbalète-phase-2b), les valeurs dans `game/data/ranged/`.

- **Arc long** : l'archer prend d'abord **une flèche dans le sac accroché à sa hanche** et l'**encoche** (1,5 s) ; puis on **tend** la corde en maintenant l'attaque (clic gauche, gâchette droite) pendant 1,6 s ; on la **lâche** en relâchant. Une flèche toutes les 3,6 s environ au mieux (**≈ 17 flèches par minute** en tir rapide, ≈ 12 en visant 1,5 s ; un archer de guerre historique en tirait 6 à 12). La vitesse de la flèche et ses dégâts dépendent de la tension (de 17 m/s environ à 53 m/s corde pleine, dégâts en proportion du carré de la vitesse). **Tenir la corde tendue fatigue** : après 1 s à pleine tension l'endurance baisse, la visée tremble de plus en plus (jusqu'à 3,2 degrés) et, l'endurance épuisée, la flèche part toute seule. Marcher, courir ou être fatigué agrandit le tremblement ; **viser** (clic droit, gâchette gauche) le divise par trois, zoome un peu et amène la caméra **par-dessus l'épaule droite** : la flèche part vers le point que couvre le réticule (de près, la ligne de la flèche passe jusqu'à 0,5 m de la mire à cause du décalage de l'épaule, puis elle la rejoint). On vise vers le haut jusqu'à 75° (arc) et vers le bas jusqu'à 60° ; le buste se penche avec l'arme. Munitions : un carquois de 30 flèches (24 au départ), pas de garde ni d'épée avec l'arc en main.
- **Trajectoire balistique** : gravité et traînée de l'air (équation `dv/dt = g − k·|v|·v`), de sorte qu'une flèche perd environ 17 % de sa vitesse sur 100 m et que la portée maximale est d'environ 205 m. L'arc est **réglé** pour tirer à 28 m à l'endroit visé (32 m pour l'arbalète) : au-delà il faut viser plus haut, en deçà un peu plus bas.
- **Arbalète** : un tir à la tension pleine (60 m/s, 58 de dégâts perforants, 0,45 de pénétration d'armure contre 0,10 pour la flèche, étourdit un instant), puis un **rechargement long** (4 s) qu'un saut, un sprint, une esquive, un chancellement ou un changement d'arme interrompent (il repart de zéro ; l'encochage de l'arc a les mêmes interruptions : un simple coup reçu qui ne fait pas chanceler ne l'arrête pas). Munitions : 24 carreaux au carquois (16 au départ). Pas de garde non plus.
- **Les flèches se plantent** dans le corps (elles suivent l'os touché, y compris sur un cadavre), le bouclier (**un bouclier levé arrête la flèche**, qui s'y plante et le suit ; l'endurance n'est dépensée que si l'on est en garde), le sol et les murs ; **avec l'arc ou l'arbalète en main le bouclier est sur le dos** et arrête les flèches venues de derrière sans rien coûter. Une flèche trop lente (moins de 9 m/s) tombe aux pieds, une unité qui esquive n'est pas touchée et la flèche passe ; **E / X les ramasse** (rend la munition) quand elles sont dans le sol, un mur, un mort ou un bouclier ou un corps allié, mais pas dans un ennemi vivant. 300 flèches plantées au plus : les plus anciennes disparaissent.
- **Changer d'arme** (épée et bouclier, arc, arbalète) : **molette de la souris** ou **RB + croix gauche/droite** à la manette (§11). Le changement prend 0,6 s environ (la garde n'est pas disponible).
- **Un tir allié** blesse : il compte comme un coup allié (`HitInfo.friendly`).
- **L'IA tire aussi** : l'archer garde sa distance, anticipe le déplacement de sa cible, recule ou sort l'épée si on le presse ; la précision dépend de la difficulté (écart type du tir de 3,4 / 1,5 / 0,6 degré). L'épéiste IA court vers un tireur et **lève le bouclier** quand une flèche arrive.

### 4.3 Armes et armures

| Version | Armes |
|---|---|
| V1 | Épée et bouclier, arc, arbalète |
| V2 | Épée longue à deux mains, masse, hache, lance, hallebarde |
| Plus tard | Pique contre la cavalerie, armes de siège |

Les modèles réalistes des armes V1 et V2 et du pavois sont faits dès la phase 2b (décision du 13/12/2026). Le combat avec les armes V2 reste pour la V2. Le bouclier de l'épéiste est modélisé en écu et en rondache ; **les deux restent au choix** (décision du 13/12/2026), en jeu avec l'étape 2 de la phase 2b et dans la composition de l'armée en phase 7.

| Armure | Protection | Coût |
|---|---|---|
| Gambison (tissu matelassé) | Faible, bonne contre le contondant | Aucun |
| Cotte de mailles | Forte contre le tranchant | Un peu d'endurance |
| Plates partielles | Forte, sauf contre le perforant | Moins de vitesse |
| Harnois complet | Très forte | Beaucoup moins de vitesse et d'endurance |

### 4.4 Compétences (couche RPG)

Chaque classe a 2 ou 3 compétences avec un temps de recharge, et certaines coûtent de l'endurance. Elles restent réalistes, sans magie.

| Classe | Compétences V1 |
|---|---|
| Commandant | *Cri de ralliement* (endurance pour les alliés proches), *Bannière* (zone de bonus défensif) |
| Épéiste | *Coup de bouclier* (étourdit), *Charge* (course qui renverse) |
| Archer | *Tir visé* (zoom, dégâts accrus), *Volée* (tir en cloche sur une zone) |
| Arbalétrier | *Pavois* (pose un grand bouclier-abri), *Carreau perforant* |

### 4.5 Mort

La chute dépend du coup mortel : sa direction (de face, de dos, de côté), la zone touchée et sa force choisissent une animation de mort, puis le corps passe en physique de pantin désarticulé (ragdoll) avec la poussée du coup. L'épée échappe à la main et tombe au sol ; le bouclier reste sanglé à l'avant-bras. Rien ne reste suspendu en l'air. Les corps restent sur le terrain (nombre limité), et les armes tombées peuvent être ramassées. Il y a du sang, mais pas de démembrement pour l'instant (§14).

## 5. Armées et IA

### 5.1 Composition

- **Classes V1** : épéiste, archer, arbalétrier. **V2** : piquier, homme d'armes lourd. **Plus tard** : cavalier.
- La composition se choisit avant la bataille, avec des modèles prêts à l'emploi en V1 (équilibrée, archers, infanterie lourde…).
- Chaque armée a un **blason et des couleurs** (bannières, tabards). C'est aussi ce qui permet de reconnaître les camps.

### 5.2 Escouades et ordres

L'armée est découpée en 3 à 5 escouades. On donne les ordres à toute l'armée ou à une escouade, avec des raccourcis clavier ou au clic en vue tactique.

| Ordre | Effet |
|---|---|
| Suivez-moi | L'escouade suit le joueur en formation |
| Tenez la position | Elle tient le point désigné |
| Chargez | Elle attaque l'ennemi le plus proche |
| Attaquez la cible | Elle attaque l'escouade désignée |
| Repli | Elle revient vers le joueur ou un point désigné |
| Formation | Ligne, colonne, cercle, mur de boucliers |
| Tir à volonté / Cessez le tir | Pour les escouades à distance |

### 5.3 Comportement de l'IA

- **Niveau soldat** (arbre de comportement) : garder sa place dans la formation → repérer → engager → combattre (choisir entre attaquer, bloquer et esquiver selon l'adversaire) → se replier si ses PV sont bas.
- **Niveau escouade** : exécute une manœuvre (fixer l'ennemi de front, contourner par un couvert, charger un flanc, se replier en ordre) sans perdre sa formation.
- **Niveau commandant IA : l'IA stratégique** (scores d'utilité ; v0 en phase 3, complète en phase 5b, sièges en phase 8b). **Elle ne fonce jamais simplement dans le tas.** Elle lit le terrain (hauteurs, forêts, rivière et gués, lignes de vue) et le rapport de forces, choisit un plan, répartit ses escouades, puis réévalue pendant la bataille. Les manœuvres visées :
  - **fixer et déborder** : une escouade tient l'ennemi de front pendant qu'une autre frappe son flanc ;
  - **prise à revers** : contourner par la forêt ou un relief pour attaquer de dos, là où le bouclier ne protège pas ;
  - **tenaille** : envelopper par les deux flancs ;
  - **réserve** : garder une escouade en retrait et l'engager au moment décisif, ou là où la ligne cède ;
  - **tenir une position** (hauteur, gué, lisière) et laisser l'ennemi venir ;
  - **armes combinées** : les archers usent l'ennemi puis se replient derrière l'infanterie ; cibler les archers adverses ;
  - **ruses** : feinte, fausse retraite, embuscade en forêt ;
  - **siège** : les tactiques d'attaque et de défense du [mode Siège](#mode-siège).

  Elle ne joue pas toujours le même plan : le choix dépend de la carte, des forces en présence et d'une part de hasard tirée de la graine.
- **Difficulté** : réaction, précision, qualité et finesse des plans du commandant.
- **Moral et déroute** (avancés en phase 5b le 13/12/2026, version simple, désactivables) : un moral par escouade, qui tient, vacille, fuit ou se rallie. Il baisse avec les pertes, une attaque de flanc ou de dos, l'encerclement, la mort du capitaine, la fatigue et la vue d'alliés qui fuient ; il remonte près du commandant ou du roi. C'est ce qui donne leur poids aux prises à revers. Le joueur voit quand une escouade vacille (bannière, cris) et peut la rallier.

## 6. Faveur du public et sponsors

Le public (les Maîtres du jeu dans le mode Hunger Games) regarde la bataille. Chaque combattant accumule de la **Faveur**. Les armées IA en gagnent aussi : c'est une question d'équité.

| Gagne de la Faveur | Perd de la Faveur |
|---|---|
| Tuer un ennemi (bonus si son équipement est supérieur) | Fuir un combat engagé |
| Tir à la tête à l'arc ou à l'arbalète | Rester longtemps loin des combats |
| Parade suivie d'une riposte mortelle | Achever un ennemi déjà à terre (déshonneur) |
| Série de 3 victimes en 10 s | Frapper un allié |
| Tuer un commandant | |
| Gagner un combat en infériorité ou avec peu de PV | |
| Long combat équilibré | |

**Largages** : chaque palier de Faveur déclenche un coffre de sponsor, livré à un point **visible de tous** près du joueur. Il faut aller le chercher, et les ennemis le voient aussi. Le mode de livraison est à choisir (§14).

| Coffre avantageux | Coffre piégé |
|---|---|
| Arme de meilleure qualité | Fumée colorée qui signale ta position à tous |
| Pièce d'armure | Arme fragile qui casse au bout de quelques coups |
| Bandages (soin) | Vin empoisonné (perte de PV lente) |
| Carquois de flèches ou de carreaux | Ruche (zone d'abeilles qui gêne) |
| Renforts (3 à 5 soldats) | Embuscade (un petit groupe hostile apparaît) |
| Vin fortifiant (endurance) | |

- Plus la Faveur est haute, meilleures sont les chances d'un bon coffre. Le déshonneur augmente les chances de piège.
- On ne sait jamais à coup sûr ce que contient un coffre. Des indices, comme le sceau, peuvent aider.

## 7. Loot et inventaire

- On peut ramasser les armes, boucliers et carquois au sol, notamment sur les morts. En mode Hunger Games, il y a aussi des râteliers et des coffres.
- **Inventaire simple** : 1 arme principale, 1 arme secondaire ou bouclier, 1 arme à distance, des munitions, 2 consommables.

## 8. Monde et cartes

### 8.1 Échelles

Un terrain de foot fait 105 × 68 m, soit environ 0,007 km².

| Carte | Taille | Comparaison | Traversée |
|---|---|---|---|
| Arène | ~80 × 50 m | L'arène du Colisée de Rome (83 × 48 m), un peu plus d'un demi-terrain de foot | Quelques secondes |
| **Bataille rangée** | **1 × 1 km = 1 km²** | ~140 terrains de foot | ~12 min à pied, ~4 min en courant |
| Hunger Games | 2 × 2 km = 4 km² | ~560 terrains de foot | ~25 min à pied, ~8 min en courant |
| *Pour comparer* | 8 × 8 km = 64 km² | Taille courante d'une carte de battle royale moderne, faite pour 100 joueurs | — |

En bataille rangée, les combats se concentrent sur 300 à 500 m. Le reste de la carte sert aux manœuvres (contournements, hauteurs, forêts) et au décor jusqu'à l'horizon.

### 8.2 Cartes faites main et cartes générées

- **Faites main** : sculptées et peintes dans l'éditeur, pour les cartes signature.
- **Générées** : relief par bruit et règles (collines, rivières et gués, forêts, hameaux, routes), avec une graine pour pouvoir rejouer une carte.
- **Paysages** : plaine bocagère, forêt, collines, rivière, village. Le château et les cités fortifiées viendront avec le mode Siège (phase 8b).

### 8.3 Fortifications, destruction et construction

Le choix technique est détaillé dans [TECH.md §2.6](TECH.md#26-terrain-destruction-et-voxel).

- **Destructible** : palissades, barricades, portes et murs en bois, puis la pierre avec les sièges.
- **Constructible par le joueur et les bots** : pieux, barricades, pavois, fossés et tranchées creusés dans le terrain. Construire prend du temps.
- **Phase 8b** : sièges (béliers, échelles, tours, trébuchets), murs de pierre et sape (galeries sous les murs), pour le [mode Siège](#mode-siège).

### 8.4 Environnement

Lumière réaliste (soleil, ciel, brume) dès la phase 1. **La nuit viendra avec le feu** : torches portées, lanternes de corne, braseros, cressets sur les murs et feux de camp, dont la lumière vacille et se voit de loin. La pluie, la boue et le brouillard viendront plus tard, à part (décisions du développeur du 18/12/2026).

**Grottes.** Une entrée de grotte se devine plus qu'elle ne s'affiche : une ouverture sombre au pied d'une paroi rocheuse, à moitié cachée par la roche et la végétation, avec de la brume à l'intérieur. Chaque entrée a un style, réglé dans une Resource, pour que chaque carte puisse varier :
- **faille naturelle** : fente dans la paroi, rochers en surplomb, fougères et racines qui pendent ;
- **passage boisé** : vieux cadre de poutres de travers, comme une ancienne mine ;
- **porte encastrée** (prévu) : porte en planches dans une ouverture de rocher, à moitié cachée (repaire, cache) ;
- **falaise et cascade** (prévu) : ouverture au pied d'une grande falaise de roche anguleuse, à côté d'une chute d'eau.

Les images d'inspiration envoyées par l'utilisateur servent pour l'ambiance seulement. On ne reproduit aucun jeu existant, et ces images restent hors du dépôt.

## 9. Direction artistique

- **Réaliste historique**, Bas Moyen Âge (XIVe–XVe siècle) par défaut (§14).
- **Références**, pour l'ambiance et les sensations uniquement : Kingdom Come: Deliverance (rendu), Mordhau et Chivalry 2 (mêlée), Mount & Blade II (commandement), Total War (échelle).
- **Palette** : naturelle et un peu désaturée, lumière rasante, brume. Seules les couleurs héraldiques sont saturées, pour qu'on lise les camps au premier coup d'œil.
- **Lisibilité avant tout** : on doit reconnaître son camp et la classe d'un ennemi à 30 m.
- En attendant les vrais assets, on fait au mieux avec ce qu'on a. Le réalisme reste l'objectif final.

## 10. Audio

- Ambiances (vent, oiseaux, rumeur lointaine de bataille), impacts (métal, bois, chair), cris, ordres criés, tension des arcs.
- Musique adaptative à trois niveaux : calme, tension, combat.
- Sources : packs gratuits (voir [ASSET_PIPELINE.md](ASSET_PIPELINE.md)).

## 11. Contrôles

Le jeu se joue **au clavier-souris ou à la manette**, au choix, avec la même qualité de jeu. On peut changer d'appareil à tout moment, et les touches affichées à l'écran suivent l'appareil utilisé. Au clavier, on utilise les touches physiques : ZQSD sur AZERTY, WASD sur QWERTY. Toutes les commandes sont reconfigurables, au clavier, à la souris et à la manette.

| Action | Clavier-souris (par défaut) |
|---|---|
| Se déplacer | ZQSD / WASD |
| Attaque (maintenir = attaque lourde ; à l'arc : encocher puis tendre, relâcher pour tirer) | Clic gauche |
| Bloquer | Clic droit |
| Esquive | Alt + direction |
| **Au lié** (deux lames liées, [§4](#4-le-combat), TECH §5.13) : forcer / se dégager / rompre | Clic gauche (la touche de l'attaque : on appuie) / Espace (la touche du saut : le pas qui change de ligne) / Alt (la touche de l'esquive : on recule). Trois actions à part, reconfigurables : `bind_force`, `bind_disengage`, `bind_break` |
| Courir / Sauter / S'accroupir | Maj / Espace / Ctrl |
| Ramasser, interagir (reprendre les flèches plantées) | E |
| Changer d'arme (épée et bouclier, arc, arbalète) | Molette de la souris (bas = suivante, haut = précédente) |
| Viser (arc, arbalète ; caméra par-dessus l'épaule en 3e personne) | Clic droit (la même touche que bloquer) |
| Compétences | A, R, F |
| Changer de vue (1re ↔ 3e personne) | V |
| Vue tactique | Tab |
| Choisir une escouade | F1 à F5 |
| Ordres | 1 à 7, ou une roue d'ordres sur la touche C |

**Manette** : disposition **en place** depuis la phase 3 (noms Xbox). Le duel se joue en entier avec elle ; les lignes marquées « sans code » sont déclarées dans l'InputMap et reçoivent leur fonction avec les compétences et les ordres.

**À régler avec le lot `orders`** : la roue d'ordres (LB maintenu + stick droit) et le curseur de la vue tactique (stick droit) se partagent le stick droit. Dans la vue, la roue ne peut donc pas s'ouvrir « sur le stick droit » comme au sol sans prendre le curseur : à trancher à ce moment (par exemple, la roue prend le stick droit tant que LB est tenu, et le curseur reste où il était ; il faut alors que RB, qui tourne la vue avec le même stick, et LB ne se confondent pas). Le déplacement rapide de la vue ne passe plus par le clic du stick gauche (impossible à tenir en inclinant le stick) mais par B maintenu ; B sert aussi à l'esquive au sol, sans conflit dans la vue.

| Action | Manette (par défaut) | Action InputMap | État |
|---|---|---|---|
| Se déplacer | Stick gauche (l'inclinaison règle l'allure : demi-inclinaison = marche) | `move_*` | en place |
| Caméra | Stick droit (vitesse propre, indépendante de l'écran) | `look_*` | en place |
| Attaque (maintenir = attaque lourde) | Gâchette droite | `attack` | en place |
| Bloquer | Gâchette gauche | `block` | en place |
| Esquive | B + direction du stick gauche | `dodge` | en place |
| Au lié : forcer / se dégager / rompre | Gâchette droite / A / B (les touches de l'attaque, du saut et de l'esquive, qui ne servent à rien au lié) | `bind_force` / `bind_disengage` / `bind_break` | en place (lot `blade-clash`) |
| Sauter | A | `jump` | en place |
| Courir (sprint) / S'accroupir | Clic du stick gauche / clic du stick droit | `sprint` / `crouch` | en place |
| Changer de vue (1re ↔ 3e personne) | Y | `toggle_view` | en place |
| Ramasser, interagir (reprendre les flèches plantées) | X | `interact` | en place (phase 2b) |
| Changer d'arme | RB maintenu + croix droite (suivante) / gauche (précédente) | `skill_modifier` + `weapon_next` / `weapon_prev` | en place (phase 2b) |
| Viser (arc, arbalète ; caméra par-dessus l'épaule en 3e personne) | Gâchette gauche (la même que bloquer) | `block` | en place (phase 2b) |
| Compétences | Maintenir la gâchette haute droite (RB), puis X, Y ou B | `skill_modifier`, `skill_1` à `skill_3` | sans code |
| Roue d'ordres | Maintenir la gâchette haute gauche (LB), puis le stick droit | `order_wheel` | sans code |
| Choisir une escouade | Croix directionnelle (haut, droite, bas, gauche = escouades 1 à 4) | `squad_1` à `squad_4` | sans code |
| Vue tactique (monter, descendre) | Bouton Affichage | `tactical_view` | en place (phase 3, [TECH §5.8](TECH.md#58-vue-tactique-phase-3)) |
| Vue tactique : se déplacer / curseur / désigner | Stick gauche / stick droit (curseur virtuel, aimant léger) / A | `move_*` / `look_*` / `tactical_click` | en place (phase 3) |
| Vue tactique : zoom / tourner et incliner / déplacement rapide | Gâchettes droite (avance) et gauche (recule) / RB maintenu + stick droit / B maintenu | `tactical_zoom_in`, `tactical_zoom_out` / `tactical_orbit` / `tactical_boost` | en place (phase 3) |
| Menu / rendre la souris | Bouton Menu | `pause_menu` | en place |

Le clavier garde les mêmes noms d'action : `skill_1` à `skill_3` sont A, R et F de la disposition AZERTY, c'est-à-dire les touches physiques Q, R et F (le A de QWERTY est déjà le déplacement à gauche) ; `squad_1` à `squad_4` sont F1 à F4 et `squad_5` F5 (la croix n'a que quatre directions : la cinquième escouade se choisit au clavier ; les touches 1 à 7 des ordres directs seront déclarées avec les ordres). Trois actions n'ont qu'un côté (quatre avec `squad_5`) : `look_*` n'a pas de liaison clavier-souris (la souris regarde par ses mouvements bruts, pas par une action) ; `walk_toggle` (Verr. Maj) n'a pas d'équivalent manette (l'allure suit l'inclinaison du stick) ; `skill_modifier` n'a pas de touche clavier (une touche par compétence). **Pourquoi la molette et RB + croix pour changer d'arme.** Les touches 1 à 7 sont réservées aux ordres, F1 à F5 aux escouades et la croix aux escouades : aucune touche numérique ni F ne pouvait servir. La molette n'a aucun autre emploi au combat et se fait sans lâcher la visée de la souris ; à la manette, RB est déjà le « modificateur » des compétences (RB + X/Y/B) et on y ajoute la croix, qui seule reste aux escouades (les escouades devront ignorer la croix tant que RB est tenu). Les touches de débogage F6 à F10 (duel de test) et F12 (surcouche de performance) restent des touches brutes du clavier.

Réglages techniques (zone morte, courbe, seuils des gâchettes) : `game/data/input/input_settings.tres`. **Préférences du joueur** (sensibilités, inversions, champ de vision, distance et épaule de la caméra, sprint et accroupi en maintien ou en bascule, secousse) : `game/data/input/player_preferences.tres`, modifiables en direct ; le menu d'options viendra en phase 9. Par défaut, le sprint et l'accroupi se **basculent** à la manette (clic de stick) et se **maintiennent** au clavier. Voir [TECH §5.5](TECH.md#55-entrées-clavier-souris-et-manette-phase-3).

## 12. Progression

Pas de progression entre les parties pour l'instant : chaque partie se joue jusqu'au dernier survivant. Des déblocages de classes ou d'équipement pourront venir plus tard.

## 13. Hors périmètre pour l'instant

Le code réseau (l'architecture est pensée pour le permettre), la cavalerie, les sièges et la sape (prévus en phase 8b), une campagne ou carte stratégique, la pluie et la météo (la nuit et le feu sont prévus en phase 9, §8.4), les builds Windows et consoles, la personnalisation poussée.

## 14. Choix par défaut (validés le 11/12/2026)

| Sujet | Choix retenu | Alternative écartée |
|---|---|---|
| Période | XIVe–XVe siècle (arcs longs, arbalètes, plates, tournois) | XIe–XIIIe siècle (mailles, croisades) |
| Mort du joueur | Il prend le contrôle d'un soldat de son armée | Vue spectateur seulement |
| Vue tactique | Temps réel, ralenti en option en solo | Pause active |
| Faveur pour les IA | Oui (équité) | Réservée aux joueurs |
| Gore | Sang oui, démembrement non | Démembrement |
| Moral et déroute | V2, désactivable (avancé en phase 5b le 13/12/2026, en version simple) | Jamais (les soldats se battent jusqu'à la mort) |
| Livraison des sponsors | Coffre lancé par les Maîtres du jeu (trébuchet) en Hunger Games, chariot ou écuyer en bataille | Le coffre apparaît simplement avec une bannière |
| Composition des armées | Modèles prêts à l'emploi | Budget de points libre |
| Faveur : paliers | Gain unique par partie : un palier atteint ne se perd pas et ne se redéclenche pas (décision du 15/12/2026) | Monnaie à dépenser, palier réarmé après une chute |
| Faveur : portée | La Faveur appartient au soldat (pas au joueur) | Faveur du joueur qui suit d'un soldat à l'autre |
| Faveur : coup sur un allié | −5 conservé ; déshonneur +1 en plus du −25 d'une mort alliée, dans tous les cas, flèches comprises | Pas de déshonneur, ou pénalité réduite |
| Faveur : « gagner un combat » | Tuer. Un système d'**assistance** viendra plus tard (suite à prévoir, non codé) | Récompenser aussi la mise en fuite |
| Faveur : plafonds, crédit posthume, flèches | Comme codé : fenêtres de 60 s, flèche tardive d'un mort non payée, flèches hors engagement, fuite et combat long | — |
| Faveur : seuils | Les seuils dépendent du **nombre de combattants** et du **mode de jeu** ; à régler par mode et par effectif (voir TECH §5.7) | Une seule échelle pour tous les modes |
| Arc et arbalète : mire fixe | Gardée : la flèche croise le réticule à 28 m (arc) et 32 m (arbalète), `zero_distance` ; au-delà ou en deçà, le joueur compense lui-même (décision du 16/12/2026) | Trajectoire brute depuis l'axe, sans réglage de l'arme |
| Réticule : pas de repère de chute | Le réticule du kit d'interface est un plus semi-transparent **sans les trois repères de chute** : rien ne dit au joueur où tombera la flèche au-delà de la mire (décision du 17/12/2026, avec « pas d'aide à la visée ») | Repères de chute gradués sous le plus |
| Interface : kit du développeur | Menus et HUD faits avec le kit `castle-reconquest-ui-v2` (fer noirci, cuir, laiton, braise ; Texturina et EB Garamond) ; fonds du titre et du chargement rendus depuis le jeu (17/12/2026, TECH §5.14) | Interface générique sobre du premier lot `menus` |
| Interface : validations du 17/12/2026 | Le développeur valide les mises en page (titre centré, cartes à vignette, écran de fin) ; le blason **violet** reste celui de la 5ᵉ armée (pas de blason blanc) ; réticule : opacité **0,75** et échelle **0,8** gardées ; HUD : blason et nombre sans nom d'armée, suffisant ; fonds du titre et du chargement : cadrage actuel gardé, **à revoir lors de la passe artistique** | Autre blason, autre opacité, noms d'armées dans le HUD |
| Interface : curseur et invites de touches | Le **curseur de la souris** est celui du kit (point actif sur la pointe, version 2x). Les **invites de touches** (clavier, souris, manette Xbox) sont celles de « Input Prompts » de Kenney (CC0), teintées aux couleurs du kit ; elles remplacent les textes « Échap : retour » dans les menus et le HUD et suivent le dernier périphérique utilisé (clavier et souris, ou manette) (décision du 17/12/2026, TECH §5.14) | Textes seuls ; icônes d'un autre jeu d'icônes |
| Menus : déroulement | Titre → mode → réglages → chargement → partie → fin → revanche ou menu ; pause en partie (reprendre, recommencer, quitter vers le menu, quitter le jeu). Les modes et la carte générée non faits sont visibles et grisés (« à venir ») ; seuls la bataille (carte du gué ou plaine d'essai) et le duel d'entraînement sont jouables (lot `menus`, TECH §5.14) | Cacher ce qui n'est pas fait |
| Menus : fin de partie | Victoire quand il ne reste qu'une armée ; défaite quand plus aucun soldat de l'armée du joueur n'est debout (tant qu'il en reste, il reprend le plus proche, GDD §3) ; à la fin du temps imparti, la règle choisie décide (« survivants » : gagne l'armée qui a le plus de survivants, égalité sinon, seule règle jouable aujourd'hui ; « charge et épuisement » : ligne suivante) ; 2 s de bataille visible avant l'écran de fin | Fin immédiate à la mort du joueur |
| Menus : revanche | **Nouvelle graine à chaque revanche** (décision du 17/12/2026) : les mêmes réglages, une autre bataille ; la graine tirée est écrite sur l'écran de fin, sur le menu de pause et dans les réglages, pour pouvoir rejouer cette partie en la saisissant. « Recommencer » du menu de pause rejoue la même partie, graine comprise ; « Modifier les réglages » garde les réglages et la graine de la partie qui vient de finir | Même graine à chaque revanche (le même combat) |
| Menus : « Recommencer » du menu de pause | **Garde la même graine** (décision du 17/12/2026, 21 h 50) : la même partie rejouée, avec les mêmes soldats placés de la même façon et le même déroulé (test `restart_keeps_the_seed…` dans `test_phase7_menus_determinism.gd`). Seule la **revanche** de l'écran de fin tire une nouvelle graine | Nouvelle graine aussi pour « Recommencer » |
| Menus : fin du temps | « Charge et épuisement » est la règle choisie (17/12/2026) : à la fin du temps, les deux armées chargent et la récupération d'endurance baisse jusqu'à ce qu'une armée tombe (le moral viendra en phase 5b). Elle est préparée dans les réglages (grisée, « à venir ») et se fait dans le lot `sudden-death` ; en attendant, « survivants » reste jouable | Fin sèche au décompte des survivants ; mort subite par zone qui se resserre |
| Placement des armées | Les archers et les arbalétriers sont **sur les ailes**, sur un seul rang (confirmé le 17/12/2026) : les tireurs visent en ligne droite l'ennemi le plus proche, un ami devant eux prend le tir | Archers derrière l'infanterie |
| Menus : réglages d'une bataille | Carte, graine (réglable ou tirée au hasard), armée du joueur et armée adverse (modèles prêts à l'emploi), effectif 6 / 12 / 25 / 50 / 75 par armée (25 par défaut), difficulté facile / normale / difficile, durée illimitée / 10 / 20 / 30 min | Budget de points libre (écarté plus haut) |
| Taille des soldats | 1,72 m en moyenne (squelettes de la fosse de Towton, 1461), environ ±6 cm d'un soldat à l'autre, tirés par graine ; peaux variées (pack MakeHuman CC0 `skins02`) (décision du 16/12/2026) | Une seule taille (1,75 m du corps MPFB2, ou 1,83 m du mannequin) |
| Nature : saison de `battle_01` | Fin de printemps, verte : herbe grasse et dense, trèfle et fleurs, feuillage plein ; herbe sèche en petites plaques sur les crêtes exposées (décision du 17/12/2026, ROADMAP phase 1b) | Été sec ; saison au choix par carte |
| Rendu « cinéma » | Léger en partie (brume, rayons de soleil, halo, flou seulement très loin) ; fort hors partie (écran titre, ralentis, caméra libre) (décision du 17/12/2026) ; le look cinéma à contre-jour, laiteux, est validé tel quel pour la météo normale, les autres ambiances viendront avec les météos de `day-night-weather` (décision du 18/12/2026) | Fort partout ; image nette |
| Titre du jeu | **Castle Reconquest** (décision du 17/12/2026) | « Wargame », titre de travail |
| Assets générés sous abonnement | Permis : Tripo, payé par le développeur depuis le 17/12/2026 (Modèle HD, textures 4K PBR, éclairage supprimé, 1 million de polygones, puis réduction par script) ; aucun asset acheté à l'unité (décision du 17/12/2026) | Rien de payant du tout |
| Parade à l'épée | Directionnelle : la souris (le stick) place la garde vers le coup attendu, reçu au fort de la lame ; l'IA place la sienne selon sa lecture et sa difficulté ; lot `sword-blows`, fait en premier (décision du 17/12/2026) | Garde fixe unique |
| Simulation et corps affiché | La simulation suit le corps de 1,72 m qu'on voit : volumes de touche, hauteur des yeux, départ des flèches, lames cuites et bouclier recalés sur lui (lot `body-resync`, après `blade-clash` et avant `sword-blows`, en quatre étapes : volumes, yeux et tir ; lames et bouclier ; IA dans `duel-ai-retune` ; taille par soldat dans la simulation à part) ; les traces de déterminisme sont réenregistrées une fois (décision du 18/12/2026) | Simulation gardée sur le mannequin de 1,83 m, avec 11 à 22 cm d'écart entre ce qu'on voit et ce qui touche |
| Linge du soldat | Chemise et braies en lin écru, teintées faiblement de la couleur de l'armée (guède, garance) ; la livrée franche viendra avec la cotte d'armes (décision du 18/12/2026) | Chemise et braies teintes en couleur vive de l'armée |
| Morphologie des soldats | Chaque soldat a sa carrure, tirée par graine comme sa taille : taille, musculature, corpulence et proportions (épaules, longueur des membres), dans des bornes plausibles pour des hommes d'armes du XVe siècle (squelettes de Towton : hommes robustes, bras de l'archer plus développé ; peu de corps gras ou chétifs). Comme pour la taille, la simulation suit le corps affiché (volumes de touche, allonge) ; l'effet de la carrure sur le jeu (masse et poussée, endurance, force) se décide au début du lot `body-variety` (demande du développeur du 18/12/2026) | Une seule carrure pour tous (muscle 0,70) |
| Nuit et feu | Des parties de nuit éclairées par le feu : torches portées, lanternes de corne, braseros, cressets, feux de camp ; flammes et fumée réalistes, lumière qui vacille et ombres des flammes ; la pluie, la boue et le brouillard viendront plus tard, dans un lot à part (demandes du développeur du 18/12/2026) | Jour seul |
| État des armures | « D'époque » : harnois en service et entretenu, poli à blanc (ou noirci ou bruni exprès pour les armures de munition), avec une usure de campagne qui varie selon la richesse du soldat (rayures, bosses, rouille légère) ; pas les piqûres profondes d'un objet de musée ; pièces trop abîmées regénérées par Tripo en bon état si besoin (décision du 18/12/2026) | État « musée » des photos (piqûres et rouille de 500 ans) |
