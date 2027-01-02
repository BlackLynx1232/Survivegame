# Survive (Bêta)

🌐 [🇬🇧 English](README.md) · [🇷🇺 Русский](README.ru.md) · [🇨🇳 中文](README.zh.md) · [🇯🇵 日本語](README.ja.md) · **🇫🇷 Français** · [🇪🇸 Español](README.es.md) · [🇩🇪 Deutsch](README.de.md) · [🇮🇹 Italiano](README.it.md) · [🇵🇱 Polski](README.pl.md) · [🇰🇷 한국어](README.ko.md) · [🇸🇦 العربية](README.ar.md)

> Traduction française de la documentation anglaise. Les commandes, chemins et noms de fichiers restent inchangés.

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz" title="Télécharger pour Linux"><img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="56" height="56"></a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip" title="Télécharger pour Windows"><img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="56" height="56"></a>
</p>

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz"><img src="https://img.shields.io/badge/T%C3%A9l%C3%A9charger_pour_Linux-x86__64-1f6f43?style=for-the-badge&logo=linux&logoColor=white" alt="Télécharger pour Linux"></a>
  &nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip"><img src="https://img.shields.io/badge/T%C3%A9l%C3%A9charger_pour_Windows-x86__64-0078d6?style=for-the-badge&logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyBmaWxsPSIjZmZmZmZmIiByb2xlPSJpbWciIHZpZXdCb3g9IjAgMCAyNCAyNCIgeG1sbnM9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIj48dGl0bGU%2BV2luZG93cyAxMTwvdGl0bGU%2BPHBhdGggZD0iTTAsMEgxMS4zNzdWMTEuMzcySDBaTTEyLjYyMywwSDI0VjExLjM3MkgxMi42MjNaTTAsMTIuNjIzSDExLjM3N1YyNEgwWm0xMi42MjMsMEgyNFYyNEgxMi42MjMiLz48L3N2Zz4%3D&logoColor=white" alt="Télécharger pour Windows"></a>
</p>

> [!NOTE]
> **Plateformes prises en charge : <img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="20" height="20"> et <img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="20" height="20">.** Les paquets portables contiennent déjà le moteur Rust précompilé (la version Windows inclut aussi un runtime Ruby 3.3 portable). Cliquez sur un bouton ci-dessus pour télécharger l’archive correspondant à votre système.

## Sommaire

- [Démarrage rapide](#démarrage-rapide)
- [Paquets portables](#paquets-portables)
- [Commandes](#commandes)
- [Gameplay](#gameplay)
- [Sauvegarde et persistance](#sauvegarde-et-persistance)
- [Rendu et performances](#rendu-et-performances)
- [Réglages et localisation](#réglages-et-localisation)
- [Support des plateformes](#support-des-plateformes)
- [Développement](#développement)
- [Variables d'environnement](#variables-denvironnement)

## Démarrage rapide

**Prérequis**

- **CRuby 3.3** (MRI), sans JRuby ni Java.
- **Moteur Rust** : fourni pour Linux x86_64 dans `vendor/linux-x86_64/survive_engine.so`, ou compilé localement.
- **Python 3** (facultatif) : entraîne le modèle de navigation des mobs en arrière-plan.
- **Vulkan** (facultatif) : rendu du monde sur GPU.
- **GTK3 + Cairo** (Linux/BSD) : chemin de rendu natif Cairo.

**Lancement**

```sh
bash bin/run          # Linux / macOS
bin\run.bat           # Windows
```

Le lanceur trouve CRuby, utilise le moteur de `rust_engine/target/release/` ou un moteur précompilé de `vendor/<os>-<arch>/`, et installe les gems manquants via Bundler. Bibliothèque : `survive_engine.so`, `survive_engine.dylib`/`.bundle`, `survive_engine.dll`.

**Compiler le moteur**

```sh
bash bin/build-rust-engine        # Linux / macOS
bin\build-rust-engine.bat         # Windows
```

Il faut Rust (`cargo`), un compilateur/linker C (`build-essential` sous Ubuntu/Debian, Xcode CLI tools sous macOS, Visual Studio C++ tools sous Windows), les en-têtes CRuby et `libclang` (`LIBCLANG_PATH` si hors chemin standard). Le script sélectionne CRuby, bascule vers un linker disponible si `cc` manque, remappe les chemins vers `/build` (aucun chemin personnel dans le binaire) et affiche les commandes d'installation si un compilateur manque.

**Installer les gems Ruby**

```sh
bundle install
PATH="/usr/bin:/bin:$PATH" BUNDLE_PATH="$HOME/.local/share/gem/bundle/cruby/3.3.0" \
  /usr/bin/bundle3.3 install
```

## Paquets portables

```sh
bash bin/package-release           # Linux / macOS
bin\package-release.bat            # Windows
```

Sortie :

- `dist/SurviveGame-<os>-<arch>/` — dossier prêt à copier ;
- `dist/SurviveGame-<os>-<arch>.tar.gz` et `.zip` (Linux/macOS) ;
- `dist/SurviveGame-windows-<arch>/` et `.zip` (Windows).
- **Applications de bureau** : `SurviveGame` (Linux), `SurviveGame.exe` (Windows), `SurviveGame.app` (paquet macOS avec `Info.plist`, `AppIcon.icns` et `Contents/MacOS/SurviveGame`).
- **Moteurs vendorisés** : `vendor/<os>-<arch>/` contient les moteurs précompilés pour Linux, Windows et macOS ; `bin/build-vendor` (`bin\build-vendor.bat` sous Windows) actualise le moteur de l'OS courant, et la CI `.github/workflows/vendor.yml` construit les moteurs et applications pour toutes les plateformes.
- **Version Windows sur Linux** : `bash bin/package-release-windows` construit `dist/SurviveGame-windows-x86_64/` (moteur précompilé `vendor/windows-x86_64/survive_engine.dll`, `SurviveGame.exe`, Ruby 3.3 portable pour Windows et gems Windows), et `bash bin/run-wine` la lance via Wine. `bash bin/build-rust-engine-windows` reconstruit `vendor/windows-x86_64/survive_engine.dll` sous Linux avec MinGW-w64 (UCRT).

Le paquet contient l'application (`lib`, `assets`, `locales`, `bin`, tests, README, Gemfile), les sources Rust, un moteur précompilé dans `vendor/<os>-<arch>/` et les gems Ruby dans `vendor/gems/`. Les dossiers d'IDE (`.idea`, `.dsh`, `.vscode`, `.gigacode`, `.run`) et `rust_engine/target` sont exclus ; le script nettoie les extensions natives et échoue si un chemin du répertoire personnel du développeur subsiste. Décompressez n'importe où puis lancez `bash bin/run` (ou `bin\run.bat`).

Les paquets sont propres à chaque plateforme (moteur et gems natifs compilés pour l'OS/architecture et l'ABI Ruby cible) : sous Linux/macOS, exécutez `bash bin/package-release` ; sous Windows, `bin\package-release.bat` crée `vendor\windows-<arch>\survive_engine.dll`, collecte les gems Windows et produit un ZIP via PowerShell.

## Commandes

| Action | Touche |
| --- | --- |
| Se déplacer (diagonales incluses) | `WASD` ou flèches |
| Courir | Maintenir `Alt` |
| Récolter / attaquer / utiliser | Clic gauche sur un objet ou mob proche |
| Poser / allumer / cuire / monter en bateau / manger | Clic droit (maintenir sur le joueur pour manger) |
| Ouvrir l'inventaire | `E` |
| Choisir la barre rapide | Clic ou `1`–`9` |
| Manger la nourriture sélectionnée | `F` |
| Récolter le buisson / miner la pierre le plus proche | `I` |
| Fabriquer une hache avec les ressources disponibles | `C` |
| Compteur FPS (coin supérieur gauche) | toujours affiché |
| Zoom de la caméra (vue ×2 au maximum) | `Z` ou molette de la souris |
| Pause / commandes / liste des mondes | `Escape` |

Les touches se réassignent dans le menu pause (choisir une action puis appuyer sur une lettre latine ou un chiffre ; `Escape` annule). Si la touche est déjà prise, les deux affectations s'échangent. Les flèches restent toujours disponibles pour le déplacement. Fichier : `$XDG_CONFIG_HOME/survive/controls.json` (ou `~/.config/survive/controls.json`).

## Gameplay

### Mondes et modes

- **Création** : saison, mois, heure, durées jour/saison, type de monde, densité des ressources et mobs, mode, difficulté, structures initiales (feux non allumés), coffre bonus, conservation de l'inventaire à la mort et nom du monde.
- **Modes** : Survie, Créatif, Aventure. En Créatif, santé et faim restent pleines, pas de famine ni noyade ni dégâts climatiques, barres masquées (pas encore d'inventaire infini). En Aventure, récolte et chasse sont désactivées mais l'autodéfense reste possible.
- **Seed et génération** : le seed détermine terrain et ressources ; deux mondes du même seed ont des ID différents. Le moteur Rust génère des chunks 8×8 en parallèle, garde une fenêtre active 5×5 (jusqu'à 256 chunks en cache) ; coordonnées ±1 000 000 000. La carte de jeu ne correspond pas encore à l'aperçu PNG.
- **Liste des mondes** : SQLite `$XDG_DATA_HOME/survive/worlds.sqlite3` (ou `~/.local/share/survive/worlds.sqlite3`). Supprimer un monde efface état, sous-chunks et aperçus puis compacte la base.

### Récolte, animaux et nourriture

- Buisson : 1 clic pour des baies ; arbre : 5 clics pour bois et pomme ; pierre : 5 clics (2 avec pioche). La progression est sauvegardée.
- Le minerai de fer donne 2 pierres et 1 fer ; la pioche en fer extrait en 1 coup. Hache et pioche augmentent aussi les dégâts contre les animaux.
- Les animaux paisibles bougent une fois par seconde, broutent et fuient quand on les attaque. 3 clics donnent de la viande crue ; les cisailles donnent de la laine. Viande crue : 8 faim, cuite : 25.
- Manger soigne proportionnellement à la faim restaurée. Avec faim ≥ 50 et température corporelle sûre, la santé régénère lentement.
- La faim baisse de 1 tous les 40 actions réussies (marche incluse) ; la famine réduit la santé.

### Inventaire et artisanat

`E` ouvre un overlay à trois panneaux : livre de recettes, grille 3×3 + inventaire, panneau personnage (sprite, main secondaire « ВТОРАЯ РУКА », quatre emplacements d'armure « БРОНЯ » : casque, plastron, jambières, bottes).

- Clic gauche : prendre, poser, fusionner, échanger ; clic droit : moitié d'un pile ou poser un objet ; maintenir le clic gauche pour glisser.
- Maintenir clic droit en déplaçant place un objet par emplacement traversé.
- Le résultat d'artisanat se déplace comme un pile classique (curseur vide requis) ; les recettes peuvent être décalées et inversées.
- Objets uniques (outils, briquet, cisailles, pièces d'armure) : un seul exemplaire. Chaque emplacement d'armure n'accepte que sa pièce.
- Inventaire, main secondaire, grille, sélection et curseur sont sauvegardés. Les anciennes dispositions migrent (ancien `wool_armor` → plastron).

Recettes de base (grille 3×3, chaque symbole consomme un objet) :

```text
Stone axe (1 axe)      Stone pickaxe (1 pickaxe)    Iron versions
stone stone .          stone stone stone            replace stone with iron
wood  wood  .          .     wood  .                 in the same pattern
.     wood  .          .     wood  .
```

```text
Planks (4)      Campfire (1)          Lighter (1)    Oar (1)          Boat (1)
wood  .  .      stone . stone         stone  .  .    .  planks .      oar    .  .
.     .  .      .     .     .         planks .  .    .  planks .      planks .  planks
.     .  .      planks planks planks  .      .  .    .  .      .      planks planks planks
```

Pas encore d'établi séparé. Le bateau consomme la rame lors de sa fabrication : fabriquez-en une autre pour barrer.

Le minerai de charbon ressemble au minerai de fer : extrait à la pioche, il donne du charbon et de la pierre. Du charbon et une planche donnent quatre torches dans la grille d'artisanat.

### Cisailles, laine et armure

```text
Iron shears (1, 2 iron ingots):
. . iron
. iron .
. . .
```

Sélectionnez les cisailles dans la barre rapide et clic gauche sur un mouton adjacent : 1–3 laines, l'animal est effrayé sans mourir, marqué tondu et passe au sprite tondu (peau rose, corps plus fin, sans laine). Au bout d'une minute (60 ticks), la laine repousse ; le minuteur est sauvegardé avec l'animal et le cache du chunk.

L'armure en laine est un ensemble de quatre pièces (motifs façon Minecraft) :

| Pièce | Coût | Motif |
| --- | --- | --- |
| Casque | 5 laines | `XXX / X.X` |
| Plastron | 8 laines | `X.X / XXX / XXX` |
| Jambières | 7 laines | `XXX / X.X / X.X` |
| Bottes | 4 laines | `X.X / X.X` |

Ensemble complet : 24 laines. Chaque pièce est unique, ne va que dans son emplacement et est sauvegardée.

### Feux, bateaux et voyage

- Poser un feu par clic droit sur une case libre adjacente. Le briquet l'allume ; la viande crue lance la cuisson, prête après 5 s et récupérée par clic droit. La cuisson n'avance que dans un chunk actif proche du joueur.
- L'exploration génère rivières, lacs et océans de manière déterministe. Les rivières se traversent à pied ; dans les lacs/océans, le joueur perd 5 PV/s hors bateau. La pause arrête les dégâts.
- Poser le bateau par clic droit sur l'eau adjacente, clic droit dessus pour monter, touches de déplacement pour ramer, clic droit sur le joueur pour débarquer sur une berge libre. L'eau gelée empêche la noyade et ralentit la marche de 80 %, le bateau garde ses contrôles.
- Une torche sélectionnée dans la barre rapide (ou tenue en main secondaire) brûle dans la main du joueur : elle éclaire le chemin comme un feu de camp avec un rayon plus petit, réchauffe légèrement (bien moins qu'un feu de camp) et tient les mobs hostiles à distance. Le briquet éteint un feu de camp allumé.
- Une tente se fabrique en laine en triangle (trois laines sur la rangée du haut, une au centre et une en dessous) et se pose par clic droit sur une case voisine libre ; le clic gauche la ramasse. Le clic droit sur une tente fait entrer le joueur et commence le sommeil : l'écran devient complètement noir (sur le fond noir ne restent visibles que l'horloge et les barres d'état du haut), les aiguilles de l'horloge tournent vite pendant exactement 8 heures de jeu et le joueur se réveille (on ne peut se coucher qu'après 20:00). La température corporelle est enregistrée au moment d'entrer dans la tente et reste inchangée pendant le sommeil. Pendant le sommeil, aucun mob n'apparaît ; les animaux et hostiles existants sont téléportés par la politique C de sommeil là où ils auraient fini (une seule simulation C, aucun impact sur les FPS) ; les hostiles disparaissent au matin selon les règles habituelles.

### Mobs et navigation

- Zombies, squelettes, araignées et vampires apparaissent la nuit, poursuivent et attaquent au corps à corps. Les vampires sont les plus forts, zombies et squelettes les plus faibles. La difficulté change les dégâts ; le mode paisible empêche l'apparition des hostiles. Ils disparaissent à l'aube ou loin du joueur.
- Apparition uniquement sur des cases de terre vides et visibles dans les chunks actifs, à au moins 3 cases du joueur. Animaux : au plus un toutes les 10 s (limite 8/12/16) ; hostiles : limite 4/6/8, intervalle 8/5/3 s.
- Les décisions des mobs viennent d'un petit module C11 (évitement local, pas de pathfinding global), vérifié et appliqué par Rust. Sprites 2D directionnels originaux (marche, attaque, dégâts, mort).
- Un processus Python 3 en arrière-plan entraîne un modèle de navigation partagé (cartes 5×5, labels Dijkstra, perceptron moyenné). Poids en cache dans `$XDG_CACHE_HOME/survive/navigation` (ou `~/.cache/survive/navigation`), avec verrou exclusif, remplacement atomique et SHA-256 de l'entraîneur et de `mob_learning.py`. Rust fournit une vue 9×9, C cherche les cases accessibles, le classifieur choisit entre chemins de même coût. Sans modèle, l'ancienne politique reste active. Voir `rust_engine/native/NAVIGATION.md`. Un second script Python entraîne le modèle d'évitement du feu pour les mobs hostiles (sortir de la lumière des feux de camp et de la torche du joueur) : `rust_engine/native/train_fire_avoidance.py` met les poids en cache dans `$XDG_CACHE_HOME/survive/fire_avoidance` ; la politique C applique les poids entraînés et lisse le choix par hystérésis pour que les mobs quittent la lumière calmement.
- Les mobs hostiles craignent le feu : ils fuient les feux de camp allumés et le joueur portant une torche et n'entrent jamais dans la zone éclairée ; les animaux évitent aussi les feux allumés. Les images des mobs tournées vers la gauche sont de vrais miroirs horizontaux, ils restent donc toujours à l'endroit.

### Saisons, météo et température

- **Horloge** : un jour = 4 minutes ; saison par défaut 30 jours (3 mois) ; durées des périodes = poids variant en douceur selon la saison (matin au printemps, jour en été, soir en automne, nuit en hiver). Horloge, calendrier et année (incrémentée le 1er janvier) sont sauvegardés. La pause arrête le monde ; animaux et cuisson continuent inventaire ouvert.
- **Feuillage et précipitations** : chaque arbre a une couleur d'automne fixe (jaune, orange, rouge). Début septembre le feuillage reste vert, jaunit et rougit vers octobre puis tombe progressivement en octobre ; en avril il revient tout aussi progressivement et retrouve son volume complet en mai. L'hiver reste modéré (type Voronej : hivers froids et neigeux, printemps pluvieux et fleuris, automnes venteux et secs), mais l'été devient extrême comme en Arabie saoudite : de juin à août, aucune pluie, seulement un soleil brûlant (+40…+50 °C). Météo déterministe selon seed et jour.
- **Neige sur les cimes et feuilles mortes** : lors des chutes de neige, la neige se pose aussi sur les cimes des arbres et des buissons (elle y fond dès que la température de l'air est positive, d'autant plus vite qu'il fait chaud, et disparaît instantanément à +10 °C et au-delà). La chute des feuilles est liée aux arbres du monde et non à l'écran ; les feuilles tombées au sol restent 4 jours, puis restent flétries et brunes 4 jours de plus avant de disparaître.
- **Neige** : elle n'apparaît que lors des chutes de neige (par température négative) et s'accumule peu à peu, tick après tick ; sans chute de neige, le sol reste nu (un monde commencé en saison des neiges — novembre–avril — a déjà de la neige) ; elle fond dès que la température de l'air est positive, plus vite quand il fait plus chaud (la pluie accélère encore) ; à +10 °C et au-delà elle disparaît instantanément ; en mai elle a disparu. La neige est un calque géométrique à part (dalles bleu clair, congères ombrées, traces du joueur, des animaux et des hostiles) ; les traces s'estompent puis disparaissent avec la fonte.
- **Température** : en hiver l'air chute rapidement à -20 °C à mi-janvier (le 1er décembre et la fin février restent autour de -5 °C) ; mai et septembre restent classiques (+22 °C le dernier jour de mai et le 1er septembre). Le 1er juin l'air est déjà à +25 °C et monte doucement mais vite jusqu'à +45 °C début juillet, culmine à +50 °C à mi-juillet, revient à +25 °C le 10 août et à +22 °C le 1er septembre. La surchauffe commence désormais à +25 °C (avant : +35 °C) : après 15 s sous 0 °C ou à +25 °C et plus, le joueur prend 2 dégâts toutes les 5 s ; le mode Créatif est immunisé.
- **Armure en laine** : chaque pièce ajoute toujours de la chaleur (casque +5 °C, plastron +10 °C, jambières +7 °C, bottes +3 °C). L'ensemble donne +25 °C et un plancher de confort +5 °C, la vitesse de réchauffement croît avec l'ensemble. Le bonus s'applique à toute température : hors gel, l'armure fait dépasser +25 °C et provoque une surchauffe ; la retirer laisse le corps refroidir. Pas d'abri.
- **Particules** : pluie en traînées diagonales multicouches denses, longueurs/vitesses/opacités variées ; neige en flocons superposés de tailles différentes, oscillants, avec cœur lumineux pour les proches. Densité selon la surface de la fenêtre et le réglage « Частицы », dessinée en quelques remplissages de chemins Cairo.
- **Ombres du soleil** : lever à l'est, arc par le sud, coucher à l'ouest ; plus haut en été (≈60° en juillet), plus bas en hiver (≈30° en janvier). Elles s'estompent près de l'horizon, ne se chevauchent pas et disparaissent la nuit. Les ombres reprennent la silhouette de leur objet : un mob projette une ombre à sa forme, un arbre celle de sa couronne et de son tronc.
- **Nuit et lumière du feu de camp** : le matin et le soir sont un crépuscule, la nuit est le moment le plus sombre. Un feu de camp allumé découpe un rayon de luminosité dans l'assombrissement nocturne : autour du feu il fait clair comme en plein jour, et l'obscurité revient doucement avec la distance (rayon deux fois plus grand qu'avant, sans tache colorée sur la scène). Sur le chemin Vulkan, l'assombrissement nocturne et les disques de lumière des feux sont calculés par le shader de fragments : allumer un feu n'ajoute aucun travail Cairo.

## Sauvegarde et persistance

- **Écriture en arrière-plan** : chaque changement met un instantané en file vers SQLite ; les instantanés en attente sont fusionnés. « Сохранить и выйти » et la fermeture attendent le dernier instantané. En cas d'erreur, le jeu met en pause et propose de réessayer.
- **Chunks** : un chunk 8×8 est stocké en quatre lignes de sous-chunks 4×4 ; seules les lignes modifiées sont écrites dans une transaction. Les champs (entities, hostiles, mining, fires, boats, drops, water, shoreline, traces de neige actives) sont répartis par sous-chunk, ordonnés par marqueur et compressés en zlib.
- **Cache Rust** : entités/minage/traces actifs vivent dans le moteur ; un chunk sortant de la fenêtre 5×5 est compressé dans le cache (avec `animals`, `iron_ore`, `tree_colors`, `snow_tracks`). Le cache est aussi découpé en sous-chunks, seules les parties modifiées sont réécrites.
- **Migrations** : les anciennes sauvegardes migrent au chargement (main secondaire et armure, ancien `wool_armor`, neige et traces) ; les anciens `world.json`/`game-state.json` sont importés dans SQLite et conservés en sauvegarde.
- **Mort** : « Возродиться » ramène près du spawn avec santé et faim pleines. Par défaut l'inventaire tombe sur place et se ramasse sur la même case ou une case adjacente (il faut la place pour tout le tas, les outils uniques ne se dupliquent pas). « Сохранять инвентарь » désactive le dépôt ; réglable à la création ou via « Редактировать ».

## Rendu et performances

- **Chemin Vulkan** (Linux/BSD avec GTK+Cairo et Vulkan) : sol, eau/berge/glace et sprites envoyés en quads instanciés, rendus hors écran puis blittés en un appel Cairo. Gouttes de pluie, flocons et feuilles mortes sont aussi des instances GPU, et l'assombrissement nocturne avec les cercles de lumière des feux sont des uniformes du même shader : la neige et un feu allumé ne changent pas le coût d'une image. UV de l'atlas et calques statiques en cache, mémoire de frame réutilisée, calque de neige mis en cache par état/viewport.
- **Repli** : Cairo/Glimmer sous macOS/Windows ou sans Vulkan ; le gameplay reste identique.
- **Culling** : Rust renvoie des indices conservateurs d'entités/drops visibles ; sur GTK/Cairo, une seconde passe ignore les objets entièrement couverts par des pixels opaques (cache alpha PNG, ordre de dessin, animations ; joueur toujours conservé). Seul le dessin est filtré.
- **Mesures** : débit CPU ≈5× la base (`bin/bench-cpu`) ; frame GPU ≈2,5× plus rapide que l'ancien chemin Cairo (`bin/bench-frame` : Vulkan 0,77 ms + 1,00 ms blit contre Cairo 2,48 ms).
- **Stats** : le compteur FPS est toujours affiché en haut à gauche avec une seule valeur FPS — la vitesse réelle de rendu (la logique du jeu reste à 30 Hz).
- **Animation** : la logique du jeu tourne à 30 Hz, mais dans un monde l'image est redessinée aussi vite que le coût de la frame le permet — les FPS affichés en haut à gauche sont la vitesse réelle de rendu, les optimisations y sont donc visibles ; écrans statiques/en pause non redessinés en continu ; météo et feuilles jusqu'à 15 Hz ; la couche de neige avec traces est vectorisée avec Numo::NArray si le gem est installé (`SURVIVE_NO_NUMO=1` pour désactiver). Le JIT est activé paresseusement après ouverture d'un monde (`SURVIVE_JIT=0` pour désactiver).
- **Ressources** : textures, surfaces Cairo et sprites libérés en quittant un monde ; processus audio détachés et arrêtés à la fermeture.

## Réglages et localisation

La fenêtre de réglages (`lib/settings_window.rb`) comporte Général, Graphismes, Audio, Commandes, Langue et Accessibilité. `lib/settings_manager.rb` stocke les valeurs dans `$XDG_CONFIG_HOME/survive/settings.json` (ou le dossier de la plateforme) et les applique aussitôt : plein écran, astuces, pause à la perte de focus, distance de rendu, particules (« Минимум »/« Уменьшено »/« Все »), éclairage lissé, volumes, sensibilité, inversion souris, saut auto, sous-titres, contraste élevé, tremblement d'écran et langue.

- **41 langues** dans `locales/*-language.json`, noms toujours affichés dans leur écriture d'origine.
- La langue par défaut est le russe ; le jeu ne passe jamais seul à l'espagnol ou une autre langue.
- Les fichiers de langue ne contiennent que des traductions natives ; les clés manquantes retombent sur le dictionnaire russe (l'anglais a son dictionnaire complet), l'anglais ne fuit donc pas dans les autres langues. Vérification : `ruby bin/check-locales`.
- Sons et ambiances joués par `lib/sound_player.rb` via le backend audio de la plateforme.

## Support des plateformes

`lib/platform.rb` isole détection d'OS, recherche de bibliothèques (`.so`/`.dylib`/`.dll`, Homebrew), dossiers config/données/cache, recherche d'exécutables, backends audio et nom de la bibliothèque moteur.

- **Linux/BSD** : chemin natif GTK/Cairo si Cairo présent ; icône `Game.png` et entrée bureau Wayland enregistrées automatiquement.
- **macOS/Windows** : chemin Glimmer/LibUI. Lanceurs `bin/run` / `bin/run.bat` ; build `bin/build-rust-engine` / `.bat` ; paquets `bin/package-release` / `.bat`.
- Icônes : PNG emoji transparents, dessinés par Cairo sur GTK, via `image` Glimmer ailleurs.

## Développement

```text
lib/          code Ruby du jeu (session, inventaire, rendu, menus, réglages)
locales/      dictionnaires JSON de localisation
assets/       sprites, icônes, sons, textures de sol
rust_engine/  moteur Rust (logique, chunks, visibilité, rendu Vulkan)
bin/          lanceurs, build/paquets, benchmarks, générateurs d'assets
test/         suites Minitest (Ruby) et tests Python de navigation
```

**Frontières entre langages**

Chaque langage a une seule tâche ; les règles du jeu ne vivent jamais dans les couches C ou Python.

| Langage | Responsabilité | Où |
| --- | --- | --- |
| **Ruby** | Déroulement du jeu et interface : état de la session, inventaire et objets, recettes, menus, réglages et localisation, orchestration de la sauvegarde, entrées, dessin du HUD (Cairo/Glimmer), lecture des sons | `lib/`, `bin/` (scripts Ruby) |
| **Rust** | Moteur de jeu : état et règles (`game/mod.rs`), génération du monde (`game/world.rs`), météo, neige et feuilles (`game/weather.rs`), empaquetage des chunks (`game/storage.rs`), simulation des mobs, apparition et avance du sommeil (`game/ai.rs`), actions du joueur (`game/actions.rs`), tests du moteur (`game/tests.rs`), rendu Vulkan (`renderer.rs`), culling de visibilité (`visibility.rs`), points d'entrée FFI pour Ruby (`lib.rs`) | `rust_engine/src/` |
| **C** | Uniquement l'IA bas niveau des mobs : décisions errer/fuir/brouter, navigation locale par Dijkstra et évitement du feu avec les poids entraînés en Python, et la stabilisation de ce modèle (classes de lumière, hystérésis). Aucune règle de jeu, aucun rendu, aucune boucle de simulation | `rust_engine/native/mob_ai.c` + `mob_ai.h` |
| **Python** | Uniquement l'entraînement hors ligne : calcule les poids de navigation et d'évitement du feu et les met en cache dans `$XDG_CACHE_HOME/survive/<model>/model.json`. Le perceptron partagé, le verrou, le remplacement atomique et l'invalidation du cache sont dans `mob_learning.py` ; le digest couvre l'entraîneur et ce module, l'entraînement ne reprend donc que si un source Python change. Avec un cache valide, le worker Ruby installe les poids sans lancer Python (≈0,3 ms au lieu de démarrer l'entraîneur) | `rust_engine/native/mob_learning.py`, `train_navigation.py`, `train_fire_avoidance.py` |

`bin/launcher-windows.c` est le point d'entrée natif Windows (`SurviveGame.exe` lance `bin\run.bat`) ; c'est de l'infrastructure de packaging, pas de la logique de jeu.

**Build et tests**

```sh
bash bin/build-rust-engine
PATH="/usr/bin:/bin:$PATH" RUBY=/usr/bin/ruby \
  cargo test --release --manifest-path rust_engine/Cargo.toml

bash bin/check-locales
GEM_PATH="$HOME/.local/share/gem/ruby/3.3.0:$HOME/.local/share/gem/bundle/ruby/3.3.0" \
  /usr/bin/ruby test/shearing_armor_test.rb

/usr/bin/ruby bin/bench-cpu
/usr/bin/ruby bin/bench-frame
python3 test/mob_navigation_test.py
```

Chaque `test/*_test.rb` est une suite Minitest autonome. Sur CRuby sans YJIT/RJIT, les aides JIT retombent sur l'interpréteur et les tests passent.

**Régénération des assets**

- `ruby bin/build-animation-frames` — frames du joueur, des animaux et des moutons tondus `animal_sheared_*` (ImageMagick).
- `ruby bin/build-leaf-sprites` — feuilles (ImageMagick).
- `ruby bin/build-season-sprites` — arbres saisonniers (ChunkyPNG + ImageMagick).
- `ruby bin/build-hostile-sprites` — frames des hostiles (ChunkyPNG).

Sprites personnage, animaux, objets et items : illustrations 2D originales. Le sol utilise la texture [Aerial Grass Rock](https://polyhaven.com/a/aerial_grass_rock) redimensionnée de Poly Haven ([CC0](https://polyhaven.com/license)).

## Variables d'environnement

| Variable | Rôle |
| --- | --- |
| `SURVIVE_JIT=0` | Désactiver l'activation paresseuse de YJIT/RJIT |
| `SURVIVE_STARTUP_TIMING=1` | Afficher les temps de chargement Ruby / fenêtre / première frame |
| `LIBCLANG_PATH` | Chemin de `libclang` pour compiler le moteur |
| `RUBY`, `CARGO`, `CC`, `CXX` | Remplacer les outils utilisés par les scripts |
| `BUNDLE_PATH` | Remplacer le dossier de gems Bundler |
| `RAYON_NUM_THREADS` | Limiter les threads Rayon |
| `WAYLAND_DISPLAY` | Détecté sous Linux pour le chemin fenêtre/icône Wayland |
| `GDK_BACKEND` | Sous Wayland, le jeu choisit X11 (XWayland) pour éviter un rendu lent avec la mise à l'échelle fractionnaire ; `GDK_BACKEND=wayland` annule ce choix |
| `SURVIVE_NO_NUMO` | Désactiver l'accélération Numo::NArray de la couche de neige (retour au Ruby pur) |
