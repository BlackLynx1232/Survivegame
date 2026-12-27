# Survive (Bêta)

🌐 [🇬🇧 English](README.md) · [🇷🇺 Русский](README.ru.md) · [🇨🇳 中文](README.zh.md) · [🇯🇵 日本語](README.ja.md) · **🇫🇷 Français** · [🇪🇸 Español](README.es.md) · [🇩🇪 Deutsch](README.de.md) · [🇮🇹 Italiano](README.it.md) · [🇵🇱 Polski](README.pl.md) · [🇰🇷 한국어](README.ko.md) · [🇸🇦 العربية](README.ar.md)

> Traduction française de la documentation anglaise. Les commandes, chemins et noms de fichiers restent inchangés.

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
| Superposition de stats (FPS, GPU, JIT) | `F3` |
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

### Mobs et navigation

- Zombies, squelettes, araignées et vampires apparaissent la nuit, poursuivent et attaquent au corps à corps. Les vampires sont les plus forts, zombies et squelettes les plus faibles. La difficulté change les dégâts ; le mode paisible empêche l'apparition des hostiles. Ils disparaissent à l'aube ou loin du joueur.
- Apparition uniquement sur des cases de terre vides et visibles dans les chunks actifs, à au moins 3 cases du joueur. Animaux : au plus un toutes les 10 s (limite 8/12/16) ; hostiles : limite 4/6/8, intervalle 8/5/3 s.
- Les décisions des mobs viennent d'un petit module C11 (évitement local, pas de pathfinding global), vérifié et appliqué par Rust. Sprites 2D directionnels originaux (marche, attaque, dégâts, mort).
- Un processus Python 3 en arrière-plan entraîne un modèle de navigation partagé (cartes 5×5, labels Dijkstra, perceptron moyenné). Poids en cache dans `$XDG_CACHE_HOME/survive/navigation` (ou `~/.cache/survive/navigation`), avec verrou exclusif, remplacement atomique et SHA-256 du script. Rust fournit une vue 9×9, C cherche les cases accessibles, le classifieur choisit entre chemins de même coût. Sans modèle, l'ancienne politique reste active. Voir `rust_engine/native/NAVIGATION.md`.

### Saisons, météo et température

- **Horloge** : un jour = 4 minutes ; saison par défaut 30 jours (3 mois) ; durées des périodes = poids variant en douceur selon la saison (matin au printemps, jour en été, soir en automne, nuit en hiver). Horloge, calendrier et année (incrémentée le 1er janvier) sont sauvegardés. La pause arrête le monde ; animaux et cuisson continuent inventaire ouvert.
- **Feuillage et précipitations** : chaque arbre a une couleur d'automne fixe (jaune, orange, rouge). Pluie fréquente en mars–avril ; neige en décembre et janvier, pas en février. Météo déterministe selon seed et jour.
- **Neige** : en décembre la neige tombe sans tenir ; en janvier–février une couche dense recouvre le sol (elle s'accumule lors des chutes de janvier) ; en mars–avril elle fond activement (plus vite sous la pluie) ; en mai elle a disparu. La neige est un calque géométrique à part (dalles bleu clair, congères ombrées, traces du joueur, des animaux et des hostiles) ; les traces s'estompent puis disparaissent avec la fonte.
- **Température** : air et corps varient de -35 °C à mi-janvier à 45 °C à mi-juillet. Après 15 s sous 0 °C ou au-dessus de 35 °C, le joueur prend 2 dégâts toutes les 5 s ; le mode Créatif est immunisé.
- **Armure en laine** : chaque pièce ajoute toujours de la chaleur (casque +5 °C, plastron +10 °C, jambières +7 °C, bottes +3 °C). L'ensemble donne +25 °C et un plancher de confort +5 °C, la vitesse de réchauffement croît avec l'ensemble. Le bonus s'applique à toute température : hors gel, l'armure fait dépasser +35 °C et provoque une surchauffe ; la retirer laisse le corps refroidir. Pas d'abri.
- **Particules** : pluie en traînées diagonales multicouches denses, longueurs/vitesses/opacités variées ; neige en flocons superposés de tailles différentes, oscillants, avec cœur lumineux pour les proches. Densité selon la surface de la fenêtre et le réglage « Частицы », dessinée en quelques remplissages de chemins Cairo.
- **Ombres du soleil** : lever à l'est, arc par le sud, coucher à l'ouest ; plus haut en été (≈60° en juillet), plus bas en hiver (≈30° en janvier). Elles s'estompent près de l'horizon, ne se chevauchent pas et disparaissent la nuit.

## Sauvegarde et persistance

- **Écriture en arrière-plan** : chaque changement met un instantané en file vers SQLite ; les instantanés en attente sont fusionnés. « Сохранить и выйти » et la fermeture attendent le dernier instantané. En cas d'erreur, le jeu met en pause et propose de réessayer.
- **Chunks** : un chunk 8×8 est stocké en quatre lignes de sous-chunks 4×4 ; seules les lignes modifiées sont écrites dans une transaction. Les champs (entities, hostiles, mining, fires, boats, drops, water, shoreline, traces de neige actives) sont répartis par sous-chunk, ordonnés par marqueur et compressés en zlib.
- **Cache Rust** : entités/minage/traces actifs vivent dans le moteur ; un chunk sortant de la fenêtre 5×5 est compressé dans le cache (avec `animals`, `iron_ore`, `tree_colors`, `snow_tracks`). Le cache est aussi découpé en sous-chunks, seules les parties modifiées sont réécrites.
- **Migrations** : les anciennes sauvegardes migrent au chargement (main secondaire et armure, ancien `wool_armor`, neige et traces) ; les anciens `world.json`/`game-state.json` sont importés dans SQLite et conservés en sauvegarde.
- **Mort** : « Возродиться » ramène près du spawn avec santé et faim pleines. Par défaut l'inventaire tombe sur place et se ramasse sur la même case ou une case adjacente (il faut la place pour tout le tas, les outils uniques ne se dupliquent pas). « Сохранять инвентарь » désactive le dépôt ; réglable à la création ou via « Редактировать ».

## Rendu et performances

- **Chemin Vulkan** (Linux/BSD avec GTK+Cairo et Vulkan) : sol, eau/berge/glace et sprites envoyés en quads instanciés, rendus hors écran puis blittés en un appel Cairo. UV de l'atlas et calques statiques en cache, mémoire de frame réutilisée, calque de neige mis en cache par état/viewport.
- **Repli** : Cairo/Glimmer sous macOS/Windows ou sans Vulkan ; le gameplay reste identique.
- **Culling** : Rust renvoie des indices conservateurs d'entités/drops visibles ; sur GTK/Cairo, une seconde passe ignore les objets entièrement couverts par des pixels opaques (cache alpha PNG, ordre de dessin, animations ; joueur toujours conservé). Seul le dessin est filtré.
- **Mesures** : débit CPU ≈5× la base (`bin/bench-cpu`) ; frame GPU ≈2,5× plus rapide que l'ancien chemin Cairo (`bin/bench-frame` : Vulkan 0,77 ms + 1,00 ms blit contre Cairo 2,48 ms).
- **Stats** : masquées par défaut, `F3` les bascule : FPS de redraw, temps de frame lissé, temps GPU et gain FPS vs CPU, état JIT (YJIT/RJIT ou interpréteur), FPS du moteur.
- **Animation** : minuterie jusqu'à 30 Hz ; écrans statiques/en pause non redessinés en continu ; météo et feuilles jusqu'à 15 Hz. Le JIT est activé paresseusement après ouverture d'un monde (`SURVIVE_JIT=0` pour désactiver).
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
