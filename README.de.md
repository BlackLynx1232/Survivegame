# Survive (Beta)

🌐 [🇬🇧 English](README.md) · [🇷🇺 Русский](README.ru.md) · [🇨🇳 中文](README.zh.md) · [🇯🇵 日本語](README.ja.md) · [🇫🇷 Français](README.fr.md) · [🇪🇸 Español](README.es.md) · **🇩🇪 Deutsch** · [🇮🇹 Italiano](README.it.md) · [🇵🇱 Polski](README.pl.md) · [🇰🇷 한국어](README.ko.md) · [🇸🇦 العربية](README.ar.md)

> Deutsche Übersetzung der englischen Dokumentation. Befehle, Pfade und Dateinamen bleiben unverändert.

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz" title="Download für Linux"><img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="56" height="56"></a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip" title="Download für Windows"><img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="56" height="56"></a>
</p>

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz"><img src="https://img.shields.io/badge/Download_f%C3%BCr_Linux-x86__64-1f6f43?style=for-the-badge&logo=linux&logoColor=white" alt="Download für Linux"></a>
  &nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip"><img src="https://img.shields.io/badge/Download_f%C3%BCr_Windows-x86__64-0078d6?style=for-the-badge&logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyBmaWxsPSIjZmZmZmZmIiByb2xlPSJpbWciIHZpZXdCb3g9IjAgMCAyNCAyNCIgeG1sbnM9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIj48dGl0bGU%2BV2luZG93cyAxMTwvdGl0bGU%2BPHBhdGggZD0iTTAsMEgxMS4zNzdWMTEuMzcySDBaTTEyLjYyMywwSDI0VjExLjM3MkgxMi42MjNaTTAsMTIuNjIzSDExLjM3N1YyNEgwWm0xMi42MjMsMEgyNFYyNEgxMi42MjMiLz48L3N2Zz4%3D&logoColor=white" alt="Download für Windows"></a>
</p>

> [!NOTE]
> **Unterstützte Plattformen: <img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="20" height="20"> und <img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="20" height="20">.** Die portablen Pakete enthalten bereits die vorkompilierte Rust-Engine (die Windows-Version bringt zusätzlich eine portable Ruby-3.3-Runtime mit). Klicke oben auf eine Schaltfläche, um das Archiv für dein System herunterzuladen.

## Inhalt

- [Schnellstart](#schnellstart)
- [Tragbare Pakete](#tragbare-pakete)
- [Steuerung](#steuerung)
- [Gameplay](#gameplay)
- [Speichern und Persistenz](#speichern-und-persistenz)
- [Rendering und Leistung](#rendering-und-leistung)
- [Einstellungen und Lokalisierung](#einstellungen-und-lokalisierung)
- [Plattformunterstützung](#plattformunterstützung)
- [Entwicklung](#entwicklung)
- [Umgebungsvariablen](#umgebungsvariablen)

## Schnellstart

**Voraussetzungen**

- **CRuby 3.3** (MRI), kein JRuby/Java.
- **Rust-Engine**: für Linux x86_64 unter `vendor/linux-x86_64/survive_engine.so` enthalten oder lokal gebaut.
- **Python 3** (optional): trainiert im Hintergrund das Mob-Navigationsmodell.
- **Vulkan** (optional): Welt-Rendering auf der GPU.
- **GTK3 + Cairo** (Linux/BSD): nativer Cairo-Zeichenweg.

**Starten**

```sh
bash bin/run          # Linux / macOS
bin\run.bat           # Windows
```

Der Launcher findet CRuby, nutzt `rust_engine/target/release/` oder eine vorgebaute Engine aus `vendor/<os>-<arch>/` und installiert fehlende Gems mit Bundler. Bibliothek: `survive_engine.so`, `survive_engine.dylib`/`.bundle`, `survive_engine.dll`.

**Engine bauen**

```sh
bash bin/build-rust-engine        # Linux / macOS
bin\build-rust-engine.bat         # Windows
```

Benötigt Rust (`cargo`), C-Compiler/Linker (`build-essential` unter Ubuntu/Debian, Xcode CLI Tools unter macOS, Visual Studio C++ Tools unter Windows), CRuby-Header und `libclang` (`LIBCLANG_PATH` bei abweichendem Pfad). Das Skript wählt CRuby explizit, weicht auf einen anderen Linker aus, wenn `cc` fehlt, mappt Quellpfade auf `/build` (keine persönlichen Pfade im Binary) und nennt Installationshinweise, wenn ein Compiler fehlt.

**Ruby-Gems installieren**

```sh
bundle install
PATH="/usr/bin:/bin:$PATH" BUNDLE_PATH="$HOME/.local/share/gem/bundle/cruby/3.3.0" \
  /usr/bin/bundle3.3 install
```

## Tragbare Pakete

```sh
bash bin/package-release           # Linux / macOS
bin\package-release.bat            # Windows
```

Ergebnis:

- `dist/SurviveGame-<os>-<arch>/` — fertiger Ordner;
- `dist/SurviveGame-<os>-<arch>.tar.gz` und `.zip` (Linux/macOS);
- `dist/SurviveGame-windows-<arch>/` und `.zip` (Windows).
- **Desktop-Anwendungen**: `SurviveGame` (Linux), `SurviveGame.exe` (Windows), `SurviveGame.app` (macOS-Bundle mit `Info.plist`, `AppIcon.icns` und `Contents/MacOS/SurviveGame`).
- **Vendor-Engines**: `vendor/<os>-<arch>/` enthält vorgebaute Engines für Linux, Windows und macOS; `bin/build-vendor` (`bin\build-vendor.bat` unter Windows) erneuert die Engine des aktuellen Systems, und die CI `.github/workflows/vendor.yml` baut Engines und Apps für alle Plattformen.
- **Windows-Build unter Linux**: `bash bin/package-release-windows` baut `dist/SurviveGame-windows-x86_64/` (vorgebaute `vendor/windows-x86_64/survive_engine.dll`, `SurviveGame.exe`, portables Windows-Ruby 3.3 und Windows-Gems) und `bash bin/run-wine` startet es über Wine. `bash bin/build-rust-engine-windows` baut `vendor/windows-x86_64/survive_engine.dll` unter Linux mit MinGW-w64 (UCRT) neu.

Enthalten sind App (`lib`, `assets`, `locales`, `bin`, Tests, README, Gemfile), Rust-Quellen, vorgebaute Engine in `vendor/<os>-<arch>/` und Ruby-Gems in `vendor/gems/`. IDE-/Werkzeugordner (`.idea`, `.dsh`, `.vscode`, `.gigacode`, `.run`) und `rust_engine/target` fehlen; das Skript entfernt Pfade aus nativen Erweiterungen und bricht ab, wenn Entwickler-Home-Pfade übrig bleiben. Nach dem Entpacken an beliebiger Stelle `bash bin/run` (oder `bin\run.bat`) starten.

Pakete sind plattformspezifisch (Engine und native Gems werden für Ziel-OS/Architektur und Ruby-ABI gebaut): Linux/macOS `bash bin/package-release`; Windows `bin\package-release.bat` sammelt `vendor\windows-<arch>\survive_engine.dll` und Windows-Gems und erstellt ein ZIP per PowerShell.

## Steuerung

| Aktion | Taste |
| --- | --- |
| Bewegen (inkl. diagonal) | `WASD` oder Pfeiltasten |
| Laufen | `Alt` halten |
| Sammeln / Angreifen / Benutzen | Linksklick auf Objekt oder Mob in Reichweite |
| Platzieren / Anzünden / Kochen / Einsteigen / Essen | Rechtsklick (auf Spieler halten zum Essen) |
| Inventar öffnen | `E` |
| Hotbar wählen | Klick oder `1`–`9` |
| Gewähltes Essen essen | `F` |
| Nächsten Busch sammeln / Stein abbauen | `I` |
| Axt aus vorhandenen Ressourcen bauen | `C` |
| FPS-Anzeige (oben links) | immer an |
| Kamera-Zoom (maximal doppelte Sichtweite) | `Z` oder Mausrad |
| Pause / Steuerung / Weltliste | `Escape` |

Tasten werden im Pausemenü neu belegt (Aktion wählen, lateinischen Buchstaben oder Ziffer drücken; `Escape` bricht ab). Bei belegter Taste werden die Belegungen getauscht. Pfeiltasten bleiben immer für Bewegung verfügbar. Datei: `$XDG_CONFIG_HOME/survive/controls.json` (oder `~/.config/survive/controls.json`).

## Gameplay

### Welten und Modi

- **Welterstellung**: Jahreszeit, Monat, Tageszeit, Tages-/Saisonlängen, Welttyp, Ressourcen-/Tier-/Gegnerdichte, Spielmodus, Schwierigkeit, Startstrukturen (unangezündete Lagerfeuer), Bonustruhe, Inventar bei Tod behalten, Weltname.
- **Modi**: Überleben, Kreativ, Abenteuer. Kreativ hält Gesundheit/Hunger voll, verhindert Verhungern, Ertrinken und Klimaschaden, versteckt Statusleisten (noch kein unendliches Inventar). Abenteuer verbietet Sammeln/Jagen, erlaubt Selbstverteidigung.
- **Seed und Generierung**: Seed bestimmt Gelände/Ressourcen; gleicher Seed, andere Welt-IDs. Rust generiert 8×8-Chunks parallel, hält ein 5×5-Fenster (bis 256 gecachte Chunks); Koordinaten ±1.000.000.000. Die Spielkarte entspricht noch nicht der PNG-Vorschau.
- **Weltliste**: SQLite `$XDG_DATA_HOME/survive/worlds.sqlite3` (oder `~/.local/share/survive/worlds.sqlite3`). Löschen entfernt Zustand, Subchunks und Vorschauen und kompaktiert die DB.

### Sammeln, Tiere und Nahrung

- Busch: 1 Klick Beeren; Baum: 5 Klicks Holz + Apfel; Stein: 5 Klicks (2 mit Spitzhacke). Fortschritt wird gespeichert.
- Eisenerz gibt 2 Stein + 1 Eisen; Eisenspitzhacke baut in 1 Hieb ab. Axt/Spitzhacke erhöhen auch Schaden gegen Tiere.
- Friedliche Tiere bewegen sich einmal pro Sekunde, grasen und fliehen bei Angriff. 3 Klicks geben rohes Fleisch; Scheren geben Wolle. Rohes Fleisch: 8 Hunger, gekochtes: 25.
- Essen heilt proportional zum wiederhergestellten Hunger. Bei Hunger ≥ 50 und sicherer Körpertemperatur regeneriert Gesundheit langsam.
- Hunger sinkt um 1 pro 40 erfolgreiche Aktionen (inkl. Laufen); Hunger entzieht Gesundheit.

### Inventar und Handwerk

`E` öffnet drei Bereiche: Rezeptbuch, 3×3-Raster + Inventar, Charakterbereich (Sprite, Zweithand «ВТОРАЯ РУКА», vier Rüstungsslots «БРОНЯ»: Helm, Brustpanzer, Hose, Stiefel).

- Linksklick: nehmen, legen, zusammenführen, tauschen; Rechtsklick: halber Stapel oder ein Item; mit linkem Knopf ziehen.
- Rechtsklick halten und über Slots fahren legt je ein Item ab.
- Ergebnis wandert wie ein normaler Stapel auf den Cursor (leerer Cursor nötig); Rezepte sind verschieb- und spiegelbar.
- Einzigartige Items (Werkzeuge, Feuerzeug, Schere, Rüstungsteile) nur einmal; jeder Rüstungsslot akzeptiert nur sein Teil.
- Inventar, Zweithand, Raster, Auswahl und Cursor werden gespeichert; alte Layouts migrieren (altes `wool_armor` → Brustpanzer).

Basisrezepte (3×3; jedes Symbol verbraucht ein Item):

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

Noch keine separate Werkbank. Das Boot verbraucht das Ruder beim Bau – baue ein weiteres zum Steuern.

Kohleerz sieht wie Eisenerz aus: Mit der Spitzhacke abgebaut liefert es Kohle und Stein. Kohle und ein Brett ergeben im Crafting-Raster vier Fackeln.

### Schere, Wolle und Rüstung

```text
Iron shears (1, 2 iron ingots):
. . iron
. iron .
. . .
```

Schere in der Hotbar wählen, benachbartes Schaf linksklicken: 1–3 Wolle, Tier wird erschreckt, bleibt am Leben, gilt als geschoren und erhält ein geschorenes Sprite (rosa Haut, dünnerer Körper, ohne Wolle). Nach einer Minute (60 Ticks) wächst Wolle nach; Timer wird mit Tier und Chunk-Cache gespeichert.

Wollrüstung ist ein vierteiliges Set (Minecraft-Muster):

| Teil | Kosten | Muster |
| --- | --- | --- |
| Helm | 5 Wolle | `XXX / X.X` |
| Brustpanzer | 8 Wolle | `X.X / XXX / XXX` |
| Hose | 7 Wolle | `XXX / X.X / X.X` |
| Stiefel | 4 Wolle | `X.X / X.X` |

Volles Set: 24 Wolle. Jedes Teil ist einzigartig, passt nur in seinen Slot und wird gespeichert.

### Lagerfeuer, Boote und Reisen

- Lagerfeuer per Rechtsklick auf freies Nachbarfeld. Feuerzeug entzündet; rohes Fleisch startet Kochen, nach 5 s fertig und per Rechtsklick entnehmbar. Kochen läuft nur in einem aktiven Chunk nahe dem Spieler.
- Erkundung erzeugt deterministisch Flüsse, Seen und Ozeane. Flüsse sind zu Fuß passierbar; in Seen/Ozeanen verliert man ohne Boot 5 Gesundheit/s. Pause stoppt den Schaden.
- Boot per Rechtsklick auf angrenzendes Wasser setzen, Rechtsklick darauf steigt ein, Bewegungstasten rudern, Rechtsklick auf Spieler landt an freiem Ufer. Gefrorenes Wasser verhindert Ertrinken und bremst Laufen um 80 %, Boote bleiben normal steuerbar.
- Eine in der Hotbar (oder in der Zweithand) gewählte Fackel brennt in der Hand des Spielers: Sie leuchtet den Weg wie ein Lagerfeuer mit kleinerem Radius, wärmt nur leicht (viel schwächer als ein Lagerfeuer) und hält feindliche Mobs fern. Das Feuerzeug löscht ein brennendes Lagerfeuer.
- Ein Zelt wird aus Wolle als Dreieck gefertigt (drei Wolle in der oberen Reihe, je eine in der Mitte und darunter) und per Rechtsklick auf ein freies Nachbarfeld gestellt; Linksklick sammelt es wieder ein. Rechtsklick auf ein Zelt bringt den Spieler hinein und startet den Schlaf: Der Bildschirm wird vollständig schwarz (auf dem Schwarz bleiben nur Uhr und Statusleisten oben sichtbar), die Uhrzeiger laufen schnell genau 8 Spielstunden weiter und der Spieler erwacht (ins Bett gehen kann man erst nach 20:00). Die Körpertemperatur wird beim Einsteigen ins Zelt gespeichert und bleibt während des Schlafs erhalten. Während des Schlafs spawnen keine neuen Mobs; vorhandene Tiere und Gegner werden von der C-Schlaf-Politik dorthin teleportiert, wo sie ohne Schlaf gelandet wären (eine einzige C-Simulation hält die FPS stabil); Gegner verschwinden am Morgen nach den üblichen Regeln.

### Mobs und Navigation

- Zombies, Skelette, Spinnen und Vampire erscheinen nachts, verfolgen und greifen im Nahkampf an. Vampire sind am stärksten, Zombies/Skelette am schwächsten. Schwierigkeit ändert Schaden; friedlich verhindert Gegner. Bei Sonnenaufgang oder zu großer Entfernung verschwinden sie.
- Spawn nur auf voll sichtbaren, freien Landfeldern in aktiven Chunks, mindestens 3 Felder vom Spieler. Tiere max. eines alle 10 s (Limit 8/12/16); Gegner Limit 4/6/8, Intervall 8/5/3 s.
- Mob-Entscheidungen kommen aus kleinem C11-Modul (lokales Ausweichen, kein globales Pathfinding), Rust prüft und wendet an. Originale gerichtete 2D-Sprites (Gehen, Angriff, Treffer, Tod).
- Hintergrund-Python-3 trainiert ein gemeinsames Navigationsmodell (5×5-Karten, Dijkstra-Labels, gemittelter Perzeptron). Gewichte im Cache `$XDG_CACHE_HOME/survive/navigation` (oder `~/.cache/survive/navigation`) mit exklusivem Lock, atomarem Ersetzen und SHA-256 über Trainer und `mob_learning.py`. Rust liefert 9×9-Sicht, C sucht erreichbare Zellen, der Ranker wählt gleich teure Wege. Ohne Modell bleibt alte Politik aktiv. Siehe `rust_engine/native/NAVIGATION.md`. Ein zweites Python-Skript trainiert das Feuervermeidungsmodell für feindliche Mobs (Verlassen des Lichts von Lagerfeuern und der Spielerfackel): `rust_engine/native/train_fire_avoidance.py` cacht Gewichte unter `$XDG_CACHE_HOME/survive/fire_avoidance`; die C-Politik wendet die fertigen Gewichte an und glättet die Wahl mit Hysterese, damit Mobs ruhig aus dem Licht fliehen.
- Feindliche Mobs fürchten Feuer: Sie fliehen vor brennenden Lagerfeuern und vor einem Spieler mit Fackel und betreten die beleuchtete Zone nicht; auch Tiere meiden brennende Lagerfeuer. Die linken Mob-Frames sind echte horizontale Spiegelbilder, daher stehen Mobs in jede Richtung aufrecht.

### Jahreszeiten, Wetter und Temperatur

- **Uhr**: ein Spieltag = 4 Minuten; Saison standardmäßig 30 Tage (3 Monate); Tagesabschnitt-Längen sind saisonal weich gemischte Gewichte (Morgen im Frühling, Tag im Sommer, Abend im Herbst, Nacht im Winter). Uhr, Kalender und Jahr (ab 1. Januar) werden gespeichert. Pause stoppt die Welt; Tiere und Kochen laufen bei offenem Inventar weiter.
- **Laub und Niederschlag**: jeder Baum hat eine feste Herbstfarbe (gelb, orange, rot). Anfang September ist das Laub noch grün, färbt sich zum Oktober gelb und rot und fällt im Oktober schrittweise; im April kehrt es ebenso allmählich zurück und ist bis Mai wieder voll. Der Winter bleibt gemäßigt (Typ Woronesch: kalte schneereiche Winter, regnerische blühende Frühlinge, windige trockene Herbste), doch der Sommer wird extrem wie in Saudi-Arabien: von Juni bis August fällt kein Tropfen Regen, nur brütende Sonne (+40…+50 °C). Wetter deterministisch je Seed und Tag.
- **Kronschnee und Falllaub**: Bei Schneefall setzt sich Schnee auch auf Baum- und Buschkronen (bei positiver Lufttemperatur taut er dort, umso schneller je wärmer es ist, und verschwindet bei +10 °C und mehr sofort). Der Laubfall hängt an den Bäumen der Welt statt am Bildschirm; auf den Boden gefallene Blätter liegen 4 Tage, sind weitere 4 Tage welk-braun und verschwinden dann.
- **Schnee**: Schnee erscheint nur bei Schneefall (bei Lufttemperatur unter null) und wächst allmählich Tick für Tick; ohne Schneefall bleibt der Boden schneefrei (eine in der Schneezeit — November bis April — gestartete Welt hat bereits Schnee); bei positiver Lufttemperatur schmilzt er, je wärmer desto schneller (Regen beschleunigt zusätzlich), und ab +10 °C verschwindet er sofort; im Mai ist er weg. Schnee ist eine eigene geometrische Modellebene (Kacheln, schattierte Wehen, Fußspuren von Spieler, Tieren und Gegnern); Spuren verblassen und verschwinden beim Tauen.
- **Temperatur**: im Winter fällt die Luft schnell auf -20 °C Mitte Januar (1. Dezember und Ende Februar bleiben bei etwa -5 °C); Mai und September bleiben klassisch (+22 °C am letzten Maitag und am 1. September). Am 1. Juni ist die Luft bereits bei +25 °C und steigt sanft, aber schnell bis Anfang Juli auf +45 °C, erreicht Mitte Juli +50 °C, kehrt am 10. August auf +25 °C und am 1. September auf +22 °C zurück. Überhitzung beginnt jetzt schon bei +25 °C (früher +35 °C): nach 15 s unter 0 °C oder ab +25 °C nimmt der Spieler alle 5 s 2 Schaden; Kreativ ist immun.
- **Wollrüstung**: jedes Teil addiert stets Wärme (Helm +5 °C, Brust +10 °C, Hose +7 °C, Stiefel +3 °C). Volles Set +25 °C und Komfort-Untergrenze +5 °C, Aufwärmrate steigt mit dem Set. Bonus gilt bei jeder Lufttemperatur: außerhalb von Frost überhitzt Rüstung über +25 °C; Ausziehen kühlt den Körper. Kein Schutzraum.
- **Partikel**: Regen als dichte mehrschichtige diagonale Streifen mit variierter Länge/Tempo/Deckkraft; Schnee als geschichtete Flocken verschiedener Größe mit Schweben und hellem Kern bei nahen. Dichte skaliert mit Fensterfläche und Einstellung «Частицы»; Zeichnung in wenigen Cairo-Pfadfüllungen.
- **Sonnenschatten**: Aufgang im Osten, Bogen über Süden, Untergang im Westen; höher im Sommer (≈60° Juli), tiefer im Winter (≈30° Januar). Schatten verblassen am Horizont, überlappen nicht und verschwinden nachts. Schatten wiederholen die Silhouette ihres Objekts: ein Mob wirft einen mobförmigen Schatten, ein Baum den von Krone und Stamm.
- **Nacht und Lagerfeuerlicht**: Morgen und Abend sind Dämmerung, die Nacht ist die dunkelste Zeit. Ein brennendes Lagerfeuer schneidet einen Helligkeitsradius aus der Nachtdunkelheit: rund ums Feuer ist es so hell wie am Tag, und mit der Entfernung kehrt die Dunkelheit sanft zurück (Radius doppelt so groß wie früher, ohne farbigen Fleck über der Szene). Im Vulkan-Pfad berechnen der Fragment-Shader die Nachtdunkelheit und die Lichtkreise der Feuer, daher kostet ein brennendes Lagerfeuer keine zusätzliche Cairo-Arbeit.

## Speichern und Persistenz

- **Hintergrundschreiben**: jede Änderung reiht einen Snapshot zur SQLite-Speicherung ein; ausstehende Snaps werden zusammengeführt. «Сохранить и выйти» und Fensterschließen warten auf den letzten Snapshot. Bei Fehlern pausiert das Spiel und bietet Wiederholung an.
- **Chunks**: 8×8-Chunk = vier Zeilen aus 4×4-Subchunks; nur geänderte Zeilen werden in einer Transaktion geschrieben. Felder (entities, hostiles, mining, fires, boats, drops, water, shoreline, aktive Schneespuren) werden nach Subchunks geteilt, per Marker geordnet und mit zlib komprimiert.
- **Rust-Cache**: aktive Entities/Mining/Schneespuren liegen in der Engine; verlässt ein Chunk das 5×5-Fenster, wird er komprimiert gecacht (inkl. `animals`, `iron_ore`, `tree_colors`, `snow_tracks`). Auch der Cache wird in Subchunks geteilt; nur Geändertes wird neu geschrieben.
- **Migrationen**: alte Spielstände migrieren beim Laden (Zweithand und Rüstungsslots, altes `wool_armor`, Schneeschicht und Spuren); alte `world.json`/`game-state.json` werden nach SQLite importiert und als Backup behalten.
- **Tod**: «Возродиться» bringt nahe Spawn mit voller Gesundheit/Hunger zurück. Standardmäßig fällt Inventar am Todesort und wird auf gleichem oder angrenzendem Feld aufgesammelt (Platz für gesamten Drop nötig, einzigartige Werkzeuge werden nicht dupliziert). «Сохранять инвентарь» deaktiviert Drops; einstellbar bei Erstellung oder über «Редактировать».

## Rendering und Leistung

- **Vulkan-Pfad** (Linux/BSD mit GTK+Cairo und Vulkan): Boden, Wasser/Ufer/Eis und Sprites als instanzierte Quads, Offscreen gerendert und mit einem Cairo-Aufruf geblittet. Regentropfen, Schneeflocken und Falllaub sind ebenfalls GPU-Instanzen, Nachtdunkelheit und Lichtkreise der Feuer sind Uniforms desselben Shaders – Schneefall und brennende Lagerfeuer ändern die Framekosten nicht. Atlas-UVs und statische Schichten gecacht, Frame-Speicher wiederverwendet, Schneeschicht pro Zustand/Viewport gecacht.
- **Fallback**: Cairo/Glimmer unter macOS/Windows oder ohne Vulkan; Gameplay bleibt gleich.
- **Culling**: Rust liefert konservative Indizes sichtbarer Entities/Drops; unter GTK/Cairo überspringt ein zweiter Durchgang Objekte, die vollständig von opaken Sprite-Pixeln verdeckt sind (PNG-Alpha-Cache, Zeichenreihenfolge, Animationen; Spieler bleibt). Nur die Zeichenliste wird gefiltert.
- **Messungen**: CPU-Durchsatz ≈5× Basis (`bin/bench-cpu`); GPU-Frame ≈2,5× schneller als alter Cairo-Pfad (`bin/bench-frame`: Vulkan 0,77 ms + 1,00 ms Blit vs. Cairo 2,48 ms).
- **Statistik**: Die FPS-Anzeige ist immer oben links sichtbar und zeigt einen einzigen FPS-Wert — die echte Renderrate (die Spiellogik tickt weiter mit 30 Hz).
- **Animation**: Die Spiellogik tickt mit 30 Hz, in einer Welt wird das Bild aber so schnell neu gezeichnet, wie es die Frame-Kosten erlauben — die FPS-Zahl oben links ist die echte Renderrate, Optimierungen sind dort sichtbar; statische/Pausen-Bildschirme werden nicht ständig neu gezeichnet; Wetter/Blätter bis 15 Hz; die Schneeschicht mit Spuren ist mit Numo::NArray vektorisiert, wenn das Gem installiert ist (`SURVIVE_NO_NUMO=1` deaktiviert). JIT wird nach Öffnen einer Welt faul aktiviert (`SURVIVE_JIT=0` deaktiviert).
- **Ressourcen**: Texturen, Cairo-Oberflächen und Sprites werden beim Verlassen einer Welt freigegeben; Sound-Prozesse werden beim Beenden getrennt und gestoppt.

## Einstellungen und Lokalisierung

Das Einstellungsfenster (`lib/settings_window.rb`) hat Allgemein, Grafik, Audio, Steuerung, Sprache und Barrierefreiheit. `lib/settings_manager.rb` speichert in `$XDG_CONFIG_HOME/survive/settings.json` (oder Plattform-Konfigordner) und wendet sofort an: Vollbild, Hinweise, Pause bei Fokusverlust, Sichtweite, Partikel («Минимум»/«Уменьшено»/«Все»), weiches Licht, Lautstärken, Empfindlichkeit, Maus invertieren, Auto-Sprung, Untertitel, hoher Kontrast, Bildschirmwackeln und Sprache.

- **41 Sprachen** in `locales/*-language.json`, Namen stets in eigener Schrift.
- Standardsprache ist Russisch; das Spiel wechselt nie von selbst zu Spanisch oder anderen Sprachen.
- Sprachdateien enthalten nur native Übersetzungen; fehlende Schlüssel fallen auf das russische Wörterbuch zurück (Englisch hat ein eigenes vollständiges), sodass kein Englisch in andere Sprachen leckt. Prüfung: `ruby bin/check-locales`.
- Soundeffekte und Ambience über `lib/sound_player.rb` und den Audio-Backend der Plattform.

## Plattformunterstützung

`lib/platform.rb` kapselt OS-Erkennung, Bibliothekssuche (`.so`/`.dylib`/`.dll`, Homebrew), Konfig-/Daten-/Cache-Ordner, Programmsuche, Audio-Backends und Engine-Bibliotheksnamen.

- **Linux/BSD**: nativer GTK/Cairo-Pfad mit Cairo; `Game.png`-Icon und Wayland-Desktop-Eintrag automatisch registriert.
- **macOS/Windows**: Glimmer/LibUI-Pfad. Launcher `bin/run` / `bin/run.bat`; Build `bin/build-rust-engine` / `.bat`; Paketierung `bin/package-release` / `.bat`.
- Icons: transparente PNG-Emoji-Sprites, unter GTK per Cairo, sonst über Glimmer `image`.

## Entwicklung

```text
lib/          Ruby-Spielcode (Session, Inventar, Rendering, Menüs, Einstellungen)
locales/      JSON-Lokalisierungsdateien
assets/       Sprites, Icons, Sounds, Bodentexturen
rust_engine/  Rust-Engine (Logik, Chunks, Sichtbarkeit, Vulkan-Renderer)
bin/          Launcher, Build/Paketierung, Benchmarks, Asset-Generatoren
test/         Minitest-Suiten (Ruby) und Python-Navigationstests
```

**Sprachgrenzen**

Jede Sprache hat genau eine Aufgabe; Spielregeln liegen nie in der C- oder Python-Schicht.

| Sprache | Verantwortung | Wo |
| --- | --- | --- |
| **Ruby** | Spielablauf und Oberfläche: Sitzungszustand, Inventar und Items, Rezepte, Menüs, Einstellungen und Lokalisierung, Speicher-Orchestrierung, Eingabe, HUD-Zeichnung (Cairo/Glimmer), Soundwiedergabe | `lib/`, `bin/` (Ruby-Skripte) |
| **Rust** | Spiel-Engine: Zustand und Regeln (`game/mod.rs`), Weltgenerierung (`game/world.rs`), Wetter, Schnee und Laub (`game/weather.rs`), Chunk-Packung (`game/storage.rs`), Mob-Simulation, Spawn und Schlaf-Vorspulen (`game/ai.rs`), Spieleraktionen (`game/actions.rs`), Engine-Tests (`game/tests.rs`), Vulkan-Renderer (`renderer.rs`), Sichtbarkeits-Culling (`visibility.rs`), Ruby-FFI-Einstiegspunkte (`lib.rs`) | `rust_engine/src/` |
| **C** | Nur Low-Level-Mob-KI: Entscheidungen zu Umherstreifen/Flucht/Weiden, lokale Dijkstra-Navigation und Feuervermeidung mit den in Python trainierten Gewichten sowie die Glättung dieses Modells (Lichtklassen, Hysterese). Keine Spielregeln, kein Rendering, keine Simulationsschleifen | `rust_engine/native/mob_ai.c` + `mob_ai.h` |
| **Python** | Nur Offline-Training: ermittelt die Gewichte für Navigation und Feuervermeidung und legt sie unter `$XDG_CACHE_HOME/survive/<model>/model.json` ab. Gemeinsames Perzeptron, Sperre, atomares Ersetzen und Cache-Invalidierung liegen in `mob_learning.py`; der Digest umfasst Trainer und dieses Modul, daher wird nur bei geändertem Python-Quellcode neu trainiert. Bei gültigem Cache setzt der Ruby-Worker die Gewichte ein, ohne Python zu starten (≈0,3 ms statt Trainerstart) | `rust_engine/native/mob_learning.py`, `train_navigation.py`, `train_fire_avoidance.py` |

`bin/launcher-windows.c` ist der native Einstiegspunkt für Windows (`SurviveGame.exe` startet `bin\run.bat`); es ist Paketierungs-Infrastruktur und keine Spiellogik.

**Build und Tests**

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

Jede `test/*_test.rb` ist eine eigenständige Minitest-Suite. Auf CRuby ohne YJIT/RJIT fallen JIT-Helfer auf den Interpreter zurück, Tests bestehen weiterhin.

**Assets neu erzeugen**

- `ruby bin/build-animation-frames` — Spieler-, Tier- und geschorene `animal_sheared_*`-Schafframes (ImageMagick).
- `ruby bin/build-leaf-sprites` — Blätter (ImageMagick).
- `ruby bin/build-season-sprites` — saisonale Bäume (ChunkyPNG + ImageMagick).
- `ruby bin/build-hostile-sprites` — Gegnerframes (ChunkyPNG).

Charakter-, Tier-, Objekt- und Item-Sprites sind eigene 2D-Illustrationen. Boden nutzt die skalierte [Aerial Grass Rock](https://polyhaven.com/a/aerial_grass_rock)-Textur von Poly Haven ([CC0](https://polyhaven.com/license)).

## Umgebungsvariablen

| Variable | Zweck |
| --- | --- |
| `SURVIVE_JIT=0` | Faules Aktivieren von YJIT/RJIT deaktivieren |
| `SURVIVE_STARTUP_TIMING=1` | Zeiten für Ruby-Laden / Fenster / ersten Frame ausgeben |
| `LIBCLANG_PATH` | Pfad zu `libclang` beim Engine-Build |
| `RUBY`, `CARGO`, `CC`, `CXX` | Toolchain-Binaries in Skripten überschreiben |
| `BUNDLE_PATH` | Bundler-Gem-Verzeichnis überschreiben |
| `RAYON_NUM_THREADS` | Rayon-Threads begrenzen |
| `WAYLAND_DISPLAY` | Unter Linux für Wayland-Fenster/Icon-Pfad erkannt |
| `GDK_BACKEND` | Unter Wayland wählt das Spiel X11 (XWayland), um langsames Rendern bei fraktionaler Skalierung zu vermeiden; `GDK_BACKEND=wayland` überschreibt das |
| `SURVIVE_NO_NUMO` | Numo::NArray-Beschleunigung der Schneeschicht abschalten (reiner Ruby-Pfad) |
