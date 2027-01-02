# Survive (Beta)

🌐 [🇬🇧 English](README.md) · [🇷🇺 Русский](README.ru.md) · [🇨🇳 中文](README.zh.md) · [🇯🇵 日本語](README.ja.md) · [🇫🇷 Français](README.fr.md) · [🇪🇸 Español](README.es.md) · [🇩🇪 Deutsch](README.de.md) · **🇮🇹 Italiano** · [🇵🇱 Polski](README.pl.md) · [🇰🇷 한국어](README.ko.md) · [🇸🇦 العربية](README.ar.md)

> Traduzione italiana della documentazione inglese. Comandi, percorsi e nomi dei file restano invariati.

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz" title="Scarica per Linux"><img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="56" height="56"></a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip" title="Scarica per Windows"><img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="56" height="56"></a>
</p>

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz"><img src="https://img.shields.io/badge/Scarica_per_Linux-x86__64-1f6f43?style=for-the-badge&logo=linux&logoColor=white" alt="Scarica per Linux"></a>
  &nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip"><img src="https://img.shields.io/badge/Scarica_per_Windows-x86__64-0078d6?style=for-the-badge&logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyBmaWxsPSIjZmZmZmZmIiByb2xlPSJpbWciIHZpZXdCb3g9IjAgMCAyNCAyNCIgeG1sbnM9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIj48dGl0bGU%2BV2luZG93cyAxMTwvdGl0bGU%2BPHBhdGggZD0iTTAsMEgxMS4zNzdWMTEuMzcySDBaTTEyLjYyMywwSDI0VjExLjM3MkgxMi42MjNaTTAsMTIuNjIzSDExLjM3N1YyNEgwWm0xMi42MjMsMEgyNFYyNEgxMi42MjMiLz48L3N2Zz4%3D&logoColor=white" alt="Scarica per Windows"></a>
</p>

> [!NOTE]
> **Piattaforme supportate: <img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="20" height="20"> e <img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="20" height="20">.** I pacchetti portatili includono già il motore Rust precompilato (la versione Windows include anche un runtime Ruby 3.3 portatile). Fai clic su un pulsante qui sopra per scaricare l’archivio per il tuo sistema.

## Indice

- [Avvio rapido](#avvio-rapido)
- [Pacchetti portatili](#pacchetti-portatili)
- [Comandi](#comandi)
- [Gameplay](#gameplay)
- [Salvataggio e persistenza](#salvataggio-e-persistenza)
- [Rendering e prestazioni](#rendering-e-prestazioni)
- [Impostazioni e localizzazione](#impostazioni-e-localizzazione)
- [Supporto piattaforme](#supporto-piattaforme)
- [Sviluppo](#sviluppo)
- [Variabili d'ambiente](#variabili-dambiente)

## Avvio rapido

**Requisiti**

- **CRuby 3.3** (MRI), senza JRuby o Java.
- **Motore Rust**: incluso per Linux x86_64 in `vendor/linux-x86_64/survive_engine.so` o compilato in locale.
- **Python 3** (opzionale): addestra in background il modello di navigazione dei mob.
- **Vulkan** (opzionale): rendering del mondo su GPU.
- **GTK3 + Cairo** (Linux/BSD): percorso nativo Cairo.

**Avvio**

```sh
bash bin/run          # Linux / macOS
bin\run.bat           # Windows
```

Il launcher trova CRuby, usa il motore in `rust_engine/target/release/` o uno precompilato in `vendor/<os>-<arch>/` e installa le gem mancanti con Bundler. Libreria: `survive_engine.so`, `survive_engine.dylib`/`.bundle`, `survive_engine.dll`.

**Compilare il motore**

```sh
bash bin/build-rust-engine        # Linux / macOS
bin\build-rust-engine.bat         # Windows
```

Servono Rust (`cargo`), compilatore/linker C (`build-essential` su Ubuntu/Debian, Xcode CLI tools su macOS, Visual Studio C++ tools su Windows), header CRuby e `libclang` (`LIBCLANG_PATH` se non standard). Lo script seleziona CRuby, ripiega su un altro linker se manca `cc`, rimappa i percorsi sorgente su `/build` (nessun percorso personale nel binario) e mostra istruzioni se manca un compilatore.

**Installare le gem Ruby**

```sh
bundle install
PATH="/usr/bin:/bin:$PATH" BUNDLE_PATH="$HOME/.local/share/gem/bundle/cruby/3.3.0" \
  /usr/bin/bundle3.3 install
```

## Pacchetti portatili

```sh
bash bin/package-release           # Linux / macOS
bin\package-release.bat            # Windows
```

Risultato:

- `dist/SurviveGame-<os>-<arch>/` — cartella pronta da copiare;
- `dist/SurviveGame-<os>-<arch>.tar.gz` e `.zip` (Linux/macOS);
- `dist/SurviveGame-windows-<arch>/` e `.zip` (Windows).
- **Applicazioni desktop**: `SurviveGame` (Linux), `SurviveGame.exe` (Windows), `SurviveGame.app` (bundle macOS con `Info.plist`, `AppIcon.icns` e `Contents/MacOS/SurviveGame`).
- **Motori vendorizzati**: `vendor/<os>-<arch>/` contiene i motori precompilati per Linux, Windows e macOS; `bin/build-vendor` (`bin\build-vendor.bat` su Windows) aggiorna il motore del sistema corrente e la CI `.github/workflows/vendor.yml` compila motori e applicazioni per tutte le piattaforme.
- **Build Windows su Linux**: `bash bin/package-release-windows` compila `dist/SurviveGame-windows-x86_64/` (motore precompilato `vendor/windows-x86_64/survive_engine.dll`, `SurviveGame.exe`, Ruby 3.3 portatile per Windows e gem Windows) e `bash bin/run-wine` lo avvia tramite Wine. `bash bin/build-rust-engine-windows` ricompila `vendor/windows-x86_64/survive_engine.dll` su Linux con MinGW-w64 (UCRT).

Il pacchetto contiene l'app (`lib`, `assets`, `locales`, `bin`, test, README, Gemfile), sorgenti Rust, motore precompilato in `vendor/<os>-<arch>/` e gem Ruby in `vendor/gems/`. Le cartelle IDE (`.idea`, `.dsh`, `.vscode`, `.gigacode`, `.run`) e `rust_engine/target` sono escluse; lo script ripulisce le estensioni native e fallisce se restano percorsi della home dello sviluppatore. Estrarre ovunque e avviare `bash bin/run` (o `bin\run.bat`).

I pacchetti sono specifici per piattaforma (motore e gem native compilate per OS/architettura e ABI Ruby di destinazione): su Linux/macOS `bash bin/package-release`; su Windows `bin\package-release.bat` raccoglie `vendor\windows-<arch>\survive_engine.dll` e le gem Windows e crea lo ZIP con PowerShell.

## Comandi

| Azione | Tasto |
| --- | --- |
| Muoversi (anche in diagonale) | `WASD` o frecce |
| Correre | Tenere `Alt` |
| Raccogliere / attaccare / usare | Clic sinistro su oggetto o mob vicino |
| Posare / accendere / cucinare / salire in barca / mangiare | Clic destro (tenere sul giocatore per mangiare) |
| Aprire inventario | `E` |
| Selezionare hotbar | Clic o `1`–`9` |
| Mangiare il cibo selezionato | `F` |
| Raccogliere cespuglio / estrarre pietra più vicini | `I` |
| Creare un'ascia con le risorse disponibili | `C` |
| Contatore FPS (angolo in alto a sinistra) | sempre attivo |
| Zoom della camera (vista ×2 al massimo) | `Z` o rotellina del mouse |
| Pausa / controlli / elenco mondi | `Escape` |

I tasti si riassegnano nel menu di pausa (scegliere l'azione e premere lettera latina o cifra; `Escape` annulla). Se il tasto è occupato, le assegnazioni si scambiano. Le frecce restano sempre per il movimento. File: `$XDG_CONFIG_HOME/survive/controls.json` (o `~/.config/survive/controls.json`).

## Gameplay

### Mondi e modalità

- **Creazione**: stagione, mese, ora, durate giorno/stagione, tipo di mondo, densità risorse/animali/nemici, modalità, difficoltà, strutture iniziali (falò spenti), cassa bonus, conserva inventario alla morte, nome del mondo.
- **Modalità**: Sopravvivenza, Creativa, Avventura. In Creativa salute e fame restano piene, niente fame/annega-mento/danno climatico, barre nascoste (nessun inventario infinito). In Avventura raccolta e caccia disattivate ma difesa consentita.
- **Seed e generazione**: il seed determina terreno e risorse; mondi con lo stesso seed hanno ID diversi. Rust genera chunk 8×8 in parallelo, tiene una finestra attiva 5×5 (fino a 256 chunk in cache); coordinate ±1.000.000.000. La mappa di gioco non corrisponde ancora all'anteprima PNG.
- **Elenco mondi**: SQLite `$XDG_DATA_HOME/survive/worlds.sqlite3` (o `~/.local/share/survive/worlds.sqlite3`). Eliminando un mondo si rimuovono stato, subchunk e anteprime e si compatta il DB.

### Raccolta, animali e cibo

- Cespuglio: 1 clic per bacche; albero: 5 clic per legno e mela; pietra: 5 clic (2 con piccone). I progressi vengono salvati.
- Il minerale di ferro dà 2 pietre e 1 ferro; il piccone di ferro estrae in 1 colpo. Ascia e piccone aumentano anche i danni contro gli animali.
- Gli animali pacifici si muovono una volta al secondo, pascolano e fuggono se attaccati. 3 clic danno carne cruda; le cesoie danno lana. Carne cruda: 8 fame, cotta: 25.
- Mangiare cura anche in proporzione alla fame recuperata. Con fame ≥ 50 e temperatura corporea sicura la salute rigenera lentamente.
- La fame cala di 1 ogni 40 azioni riuscite (incluso camminare); la fame a zero toglie salute.

### Inventario e crafting

`E` apre tre pannelli: libro ricette, griglia 3×3 + inventario, pannello personaggio (sprite, mano secondaria «ВТОРАЯ РУКА», quattro slot armatura «БРОНЯ»: elmo, corazza, pantaloni, stivali).

- Clic sinistro: prendi, posa, unisci, scambia; clic destro: metà pila o un oggetto; trascina tenendo il sinistro.
- Tenendo il clic destro e muovendosi si posa un oggetto in ogni slot attraversato.
- Il risultato si sposta come una pila normale (serve cursore vuoto); le ricette si possono spostare e specchiare.
- Oggetti unici (strumenti, accendino, cesoie, pezzi d'armatura) esistono in un solo esemplare; ogni slot armatura accetta solo il pezzo corrispondente.
- Inventario, mano secondaria, griglia, selezione e cursore vengono salvati; i layout vecchi migrano (`wool_armor` → corazza).

Ricette base (griglia 3×3; ogni simbolo consuma un oggetto):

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

Nessun banco di lavoro separato per ora. La barca consuma il remo alla creazione: creane un altro per governarla.

Il minerale di carbone è simile a quello di ferro: estraendolo con il piccone si ottengono carbone e pietra. Un carbone e una tavola creano quattro torce nella griglia di crafting.

### Cesoie, lana e armatura

```text
Iron shears (1, 2 iron ingots):
. . iron
. iron .
. . .
```

Seleziona le cesoie nella hotbar e fai clic sinistro su una pecora adiacente: 1–3 lana, l'animale si spaventa senza morire, viene marcato tosato e passa allo sprite tosato (pelle rosa, corpo più sottile, senza lana). Dopo un minuto (60 tick) la lana ricresce; il timer viene salvato con l'animale e la cache del chunk.

L'armatura di lana è un set di 4 pezzi (schemi in stile Minecraft):

| Pezzo | Costo | Schema |
| --- | --- | --- |
| Elmo | 5 lana | `XXX / X.X` |
| Corazza | 8 lana | `X.X / XXX / XXX` |
| Pantaloni | 7 lana | `XXX / X.X / X.X` |
| Stivali | 4 lana | `X.X / X.X` |

Set completo: 24 lana. Ogni pezzo è unico, va solo nel suo slot e viene salvato.

### Falò, barche e viaggio

- Posiziona un falò con clic destro su una casella libera adiacente. L'accendino lo accende; la carne cruda avvia la cottura, pronta dopo 5 s e raccolta con clic destro. La cottura avanza solo in un chunk attivo vicino al giocatore.
- L'esplorazione genera fiumi, laghi e oceani in modo deterministico. I fiumi si attraversano a piedi; in laghi/oceani si perdono 5 salute/s senza barca. La pausa ferma il danno.
- Posiziona la barca con clic destro sull'acqua adiacente, clic destro sulla barca per salire, tasti di movimento per remare, clic destro sul giocatore per sbarcare su una riva libera. L'acqua ghiacciata evita l'annegamento e rallenta la camminata dell'80%; la barca mantiene i comandi normali.
- Una torcia selezionata nella barra rapida (o nella mano secondaria) brucia nella mano del giocatore: illumina la strada come un falò con raggio minore, riscalda solo un poco (molto meno di un falò) e tiene lontani i mob ostili. L'accendino spegne un falò acceso.
- La tenda si fabbrica con lana a triangolo (tre lane nella riga superiore, una al centro e una sotto) e si posiziona con clic destro su una casella vicina libera; il clic sinistro la raccoglie. Il clic destro su una tenda fa entrare il giocatore e avvia il sonno: lo schermo diventa completamente nero (sul nero restano visibili solo orologio e barre di stato in alto), le lancette corrono veloci per esattamente 8 ore di gioco e il giocatore si sveglia (si può andare a dormire solo dopo le 20:00). La temperatura corporea viene salvata nell'istante in cui si entra nella tenda e resta invariata durante il sonno. Durante il sonno non compaiono nuovi mob; animali e ostili esistenti vengono teletrasportati dalla politica C del sonno dove sarebbero finiti (una sola simulazione C, nessun calo di FPS); gli ostili spariscono all'alba secondo le regole abituali.

### Mob e navigazione

- Zombie, scheletri, ragni e vampiri appaiono di notte, inseguono e attaccano in mischia. I vampiri sono i più forti, zombie e scheletri i più deboli. La difficoltà cambia i danni; la modalità pacifica blocca i nemici. Scompaiono all'alba o se lontani.
- Lo spawn avviene solo su caselle di terra vuote e visibili nei chunk attivi, ad almeno 3 caselle dal giocatore. Animali: al massimo uno ogni 10 s (limite 8/12/16); nemici: limite 4/6/8, intervallo 8/5/3 s.
- Le decisioni dei mob vengono da un piccolo modulo C11 (schivata locale, niente pathfinding globale), convalidato da Rust. Sprite 2D direzionali originali (cammino, attacco, danno, morte).
- Un processo Python 3 in background addestra un modello di navigazione condiviso (mappe 5×5, etichette Dijkstra, percettrone mediato). Pesi in cache in `$XDG_CACHE_HOME/survive/navigation` (o `~/.cache/survive/navigation`), con lock esclusivo, sostituzione atomica e SHA-256 di trainer e `mob_learning.py`. Rust fornisce la vista 9×9, C cerca le caselle raggiungibili, il ranker sceglie tra percorsi di pari costo. Senza modello resta la politica originale. Vedi `rust_engine/native/NAVIGATION.md`. Un secondo script Python addestra il modello di evitamento del fuoco per i mob ostili (uscire dalla luce di falò e torcia del giocatore): `rust_engine/native/train_fire_avoidance.py` salva i pesi in `$XDG_CACHE_HOME/survive/fire_avoidance`, e la politica C applica i pesi addestrati e leviga la scelta con isteresi così i mob escono dalla luce senza scatti caotici.
- I mob ostili temono il fuoco: fuggono dai falò accesi e dal giocatore con una torcia e non entrano mai nella zona illuminata; anche gli animali evitano i falò accesi. I fotogrammi rivolti a sinistra sono veri specchi orizzontali, quindi i mob restano sempre dritti.

### Stagioni, meteo e temperatura

- **Orologio**: un giorno = 4 minuti; stagione predefinita 30 giorni (3 mesi); la durata delle parti del giorno è un peso che varia con la stagione (mattina in primavera, giorno d'estate, sera d'autunno, notte d'inverno). Orologio, calendario e anno (avança il 1º gennaio) vengono salvati. La pausa ferma il mondo; animali e cottura proseguono a inventario aperto.
- **Fogliame e precipitazioni**: ogni albero ha un colore autunnale fisso (giallo, arancio, rosso). A inizio settembre le foglie sono ancora verdi, verso ottobre ingialliscono e arrossano e cadono gradualmente in ottobre; in aprile tornano altrettanto gradualmente e a maggio il fogliame è pieno. L'inverno resta moderato (tipo Voronež: inverni freddi e nevosi, primavere piovose e fiorite, autunni ventosi e secchi), ma l'estate diventa estrema come in Arabia Saudita: da giugno ad agosto nessuna pioggia, solo sole rovente (+40…+50 °C). Meteo deterministico per seed e giorno.
- **Neve sulle chiome e foglie cadute**: durante le nevicate la neve si posa anche sulle chiome di alberi e cespugli (si scioglie quando la temperatura dell'aria è sopra zero, tanto più in fretta quanto più fa caldo, e sparisce subito a +10 °C e oltre). La caduta delle foglie è legata agli alberi del mondo, non allo schermo; le foglie cadute a terra restano 4 giorni, poi 4 giorni appassite e marroni e spariscono.
- **Neve**: la neve compare solo durante le nevicate (con temperatura sotto zero) e si accumula poco a poco, tick dopo tick; senza nevicate il terreno resta sgombro (un mondo iniziato nella stagione della neve — novembre–aprile — ha già la neve); si scioglie con temperatura dell'aria positiva, più in fretta quanto più fa caldo (la pioggia accelera ancora) e a +10 °C o più sparisce subito; a maggio è sparita. La neve è un livello geometrico separato (piastrelle azzurre, cumuli ombreggiati, impronte di giocatore, animali e nemici); le impronte svaniscono e spariscono con il disgelo.
- **Temperatura**: d'inverno l'aria precipita rapidamente a -20 °C a metà gennaio (il 1 dicembre e la fine di febbraio restano intorno a -5 °C); maggio e settembre restano classici (+22 °C l'ultimo giorno di maggio e il 1 settembre). Il 1 giugno l'aria è già a +25 °C e sale dolcemente ma in fretta fino a +45 °C a inizio luglio, tocca +50 °C a metà luglio, torna a +25 °C il 10 agosto e a +22 °C il 1 settembre. Il surriscaldamento ora inizia già a +25 °C (prima +35 °C): dopo 15 s sotto 0 °C o da +25 °C in su si subiscono 2 danni ogni 5 s; Creativa è immune.
- **Armatura di lana**: ogni pezzo aggiunge sempre calore (elmo +5 °C, corazza +10 °C, pantaloni +7 °C, stivali +3 °C). Il set completo dà +25 °C e un minimo di comfort +5 °C; la velocità di riscaldamento cresce col set. Il bonus vale a ogni temperatura: fuori dal gelo l'armatura surriscalda oltre +25 °C causando danni; togliendola il corpo si raffredda. Nessun riparo.
- **Particelle**: pioggia in dense strisce diagonali multistrato con lunghezza/velocità/opacità variabili; neve in fiocchi sovrapposti di dimensioni diverse con oscillazione e nucleo luminoso nei vicini. La densità scala con l'area della finestra e l'impostazione «Частицы» ed è disegnata in pochi riempimenti di tracciati Cairo.
- **Ombre del sole**: sorgere a est, arco verso sud, tramonto a ovest; più alte d'estate (≈60° in luglio), più basse d'inverno (≈30° in gennaio). Sfumano all'orizzonte, non si sovrappongono e spariscono di notte. Le ombre ripetono la sagoma del proprio oggetto: un mob proietta un'ombra della sua forma, un albero quella di chioma e tronco.
- **Notte e luce del falò**: mattina e sera sono crepuscolo, la notte è il momento più buio. Un falò acceso ritaglia un raggio di luminosità nell'oscurità notturna: attorno al fuoco è chiaro come di giorno e l'oscurità torna gradualmente con la distanza (raggio doppio rispetto a prima, senza macchia colorata sulla scena). Nel percorso Vulkan l'oscurità notturna e i cerchi di luce dei falò li calcola lo shader di frammenti, quindi un falò acceso non aggiunge lavoro Cairo.

## Salvataggio e persistenza

- **Scrittura in background**: ogni modifica accoda uno snapshot verso SQLite; gli snapshot in attesa vengono uniti. «Сохранить и выйти» e la chiusura attendono l'ultimo snapshot. In caso di errore il gioco va in pausa e propone di riprovare.
- **Chunk**: un chunk 8×8 è salvato in quattro righe di subchunk 4×4; solo le righe cambiate vengono scritte in una transazione. I campi (entities, hostiles, mining, fires, boats, drops, water, shoreline, impronte neve attive) sono divisi per subchunk, ordinati da un marcatore e compressi con zlib.
- **Cache Rust**: entità/mining/impronte attivi vivono nel motore; quando un chunk esce dalla finestra 5×5 viene compresso nella cache (con `animals`, `iron_ore`, `tree_colors`, `snow_tracks`). Anche la cache è divisa in subchunk, quindi si riscrivono solo le parti cambiate.
- **Migrazioni**: i vecchi salvataggi migrano al caricamento (mano secondaria e armatura, vecchio `wool_armor`, neve e impronte); i vecchi `world.json`/`game-state.json` vengono importati in SQLite e tenuti come backup.
- **Morte**: «Возродиться» riporta vicino allo spawn con salute e fame piene. Per default l'inventario cade sul posto e si raccoglie dalla stessa casella o da una adiacente (serve spazio per tutto il drop, gli oggetti unici non si duplicano). «Сохранять инвентарь» disattiva il drop; impostabile alla creazione o con «Редактировать».

## Rendering e prestazioni

- **Percorso Vulkan** (Linux/BSD con GTK+Cairo e Vulkan): suolo, acqua/riva/ghiaccio e sprite inviati come quad istanziati, renderizzati offscreen e blittati con una sola chiamata Cairo. Gocce di pioggia, fiocchi e foglie cadute sono anch'essi istanze GPU, e l'oscurità notturna con i cerchi di luce dei falò sono uniform dello stesso shader: né la neve né un falò acceso cambiano il costo per frame. UV dell'atlante e strati statici in cache, memoria frame riusata, strato neve in cache per stato/viewport.
- **Fallback**: Cairo/Glimmer su macOS/Windows o senza Vulkan; gameplay identico.
- **Culling**: Rust restituisce indici conservativi di entità/drop visibili; su GTK/Cairo un secondo passaggio salta oggetti coperti da pixel opachi (cache alpha PNG, ordine di disegno, animazioni; giocatore sempre mantenuto). Si filtra solo il disegno.
- **Misure**: throughput CPU ≈5× la base (`bin/bench-cpu`); frame GPU ≈2,5× più veloce del vecchio percorso Cairo (`bin/bench-frame`: Vulkan 0,77 ms + 1,00 ms blit contro Cairo 2,48 ms).
- **Statistiche**: il contatore FPS è sempre mostrato in alto a sinistra con un unico valore FPS — la velocità reale di rendering (la logica di gioco resta a 30 Hz).
- **Animazione**: la logica di gioco avanza a 30 Hz, ma in un mondo l'immagine viene ridisegnata il più velocemente consentito dal costo del frame — gli FPS in alto a sinistra sono la vera velocità di rendering, quindi le ottimizzazioni si vedono lì; schermate statiche/in pausa non ridisegnate di continuo; meteo e foglie fino a 15 Hz; lo strato di neve con le impronte è vettorializzato con Numo::NArray se il gem è installato (`SURVIVE_NO_NUMO=1` lo disattiva). Il JIT si attiva pigramente dopo l'apertura di un mondo (`SURVIVE_JIT=0` per disattivare).
- **Risorse**: texture, superfici Cairo e sprite liberati all'uscita dal mondo; processi audio scollegati e fermati alla chiusura.

## Impostazioni e localizzazione

La finestra impostazioni (`lib/settings_window.rb`) ha Generale, Grafica, Audio, Comandi, Lingua e Accessibilità. `lib/settings_manager.rb` salva in `$XDG_CONFIG_HOME/survive/settings.json` (o cartella di piattaforma) e applica subito: schermo intero, suggerimenti, pausa su perdita focus, distanza di rendering, particelle («Минимум»/«Уменьшено»/«Все»), luce morbida, volumi, sensibilità, inverti mouse, salto automatico, sottotitoli, alto contrasto, scuotimento schermo e lingua.

- **41 lingue** in `locales/*-language.json`, nomi sempre nella grafia originale.
- La lingua predefinita è il russo; il gioco non passa mai da solo allo spagnolo o ad altre lingue.
- I file contengono solo traduzioni native; le chiavi mancanti ricadono sul dizionario russo (l'inglese ha il proprio completo), quindi l'inglese non trapela nelle altre lingue. Verifica: `ruby bin/check-locales`.
- Suoni e ambienti riprodotti da `lib/sound_player.rb` tramite il backend audio della piattaforma.

## Supporto piattaforme

`lib/platform.rb` isola rilevamento OS, ricerca librerie (`.so`/`.dylib`/`.dll`, Homebrew), cartelle config/dati/cache, ricerca eseguibili, backend audio e nome della libreria motore.

- **Linux/BSD**: percorso nativo GTK/Cairo se Cairo è presente; icona `Game.png` e voce desktop Wayland registrate automaticamente.
- **macOS/Windows**: percorso Glimmer/LibUI. Launcher `bin/run` / `bin/run.bat`; build `bin/build-rust-engine` / `.bat`; pacchetti `bin/package-release` / `.bat`.
- Icone: PNG emoji trasparenti, disegnate da Cairo su GTK o tramite `image` Glimmer altrove.

## Sviluppo

```text
lib/          codice Ruby del gioco (sessione, inventario, rendering, menu, impostazioni)
locales/      dizionari JSON di localizzazione
assets/       sprite, icone, suoni, texture del suolo
rust_engine/  motore Rust (logica, chunk, visibilità, renderer Vulkan)
bin/          launcher, build/pacchetti, benchmark, generatori di asset
test/         suite Minitest (Ruby) e test Python di navigazione
```

**Confini tra linguaggi**

Ogni linguaggio ha un solo compito; le regole di gioco non vivono mai nei livelli C o Python.

| Linguaggio | Responsabilità | Dove |
| --- | --- | --- |
| **Ruby** | Flusso di gioco e interfaccia: stato della sessione, inventario e oggetti, ricette, menu, impostazioni e localizzazione, orchestrazione del salvataggio, input, disegno dell'HUD (Cairo/Glimmer), riproduzione dei suoni | `lib/`, `bin/` (script Ruby) |
| **Rust** | Motore di gioco: stato e regole (`game/mod.rs`), generazione del mondo (`game/world.rs`), meteo, neve e foglie (`game/weather.rs`), impacchettamento dei chunk (`game/storage.rs`), simulazione dei mob, spawn e avanzamento del sonno (`game/ai.rs`), azioni del giocatore (`game/actions.rs`), test del motore (`game/tests.rs`), renderer Vulkan (`renderer.rs`), culling di visibilità (`visibility.rs`), punti di ingresso FFI per Ruby (`lib.rs`) | `rust_engine/src/` |
| **C** | Solo IA dei mob a basso livello: decisioni di vagare/fuggire/pascolare, navigazione locale con Dijkstra ed evitamento del fuoco con i pesi addestrati in Python, e la stabilizzazione di quel modello (classi di luce, isteresi). Nessuna regola di gioco, nessun rendering, nessun ciclo di simulazione | `rust_engine/native/mob_ai.c` + `mob_ai.h` |
| **Python** | Solo addestramento offline: calcola i pesi di navigazione e di evitamento del fuoco e li mette in cache in `$XDG_CACHE_HOME/survive/<model>/model.json`. Percettrone condiviso, lock, sostituzione atomica e invalidazione della cache stanno in `mob_learning.py`; il digest copre trainer e modulo, quindi si riaddestra solo se cambia del codice Python. Con una cache valida il worker Ruby installa i pesi senza avviare Python (≈0,3 ms invece di lanciare il trainer) | `rust_engine/native/mob_learning.py`, `train_navigation.py`, `train_fire_avoidance.py` |

`bin/launcher-windows.c` è il punto di ingresso nativo per Windows (`SurviveGame.exe` avvia `bin\run.bat`); è infrastruttura di packaging, non logica di gioco.

**Build e test**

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

Ogni `test/*_test.rb` è una suite Minitest indipendente. Su CRuby senza YJIT/RJIT gli helper JIT ricadono nell'interprete e i test passano comunque.

**Rigenerare gli asset**

- `ruby bin/build-animation-frames` — frame di giocatore, animali e pecore tosate `animal_sheared_*` (ImageMagick).
- `ruby bin/build-leaf-sprites` — foglie (ImageMagick).
- `ruby bin/build-season-sprites` — alberi stagionali (ChunkyPNG + ImageMagick).
- `ruby bin/build-hostile-sprites` — frame dei nemici (ChunkyPNG).

Gli sprite di personaggio, animali, oggetti e item sono illustrazioni 2D originali. Il suolo usa la texture ridimensionata [Aerial Grass Rock](https://polyhaven.com/a/aerial_grass_rock) di Poly Haven ([CC0](https://polyhaven.com/license)).

## Variabili d'ambiente

| Variabile | Scopo |
| --- | --- |
| `SURVIVE_JIT=0` | Disattiva l'attivazione pigra di YJIT/RJIT |
| `SURVIVE_STARTUP_TIMING=1` | Stampa i tempi di caricamento Ruby / finestra / primo frame |
| `LIBCLANG_PATH` | Percorso di `libclang` per compilare il motore |
| `RUBY`, `CARGO`, `CC`, `CXX` | Sovrascrivi le toolchain usate dagli script |
| `BUNDLE_PATH` | Sovrascrivi la cartella gem di Bundler |
| `RAYON_NUM_THREADS` | Limita i thread Rayon |
| `WAYLAND_DISPLAY` | Rilevato su Linux per il percorso finestra/icona Wayland |
| `GDK_BACKEND` | Con Wayland il gioco sceglie X11 (XWayland) per evitare un rendering lento con il ridimensionamento frazionario; `GDK_BACKEND=wayland` annulla la scelta |
| `SURVIVE_NO_NUMO` | Disattiva l'accelerazione Numo::NArray dello strato di neve (torna a Ruby puro) |
