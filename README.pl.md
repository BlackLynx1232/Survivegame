# Survive (Beta)

🌐 [🇬🇧 English](README.md) · [🇷🇺 Русский](README.ru.md) · [🇨🇳 中文](README.zh.md) · [🇯🇵 日本語](README.ja.md) · [🇫🇷 Français](README.fr.md) · [🇪🇸 Español](README.es.md) · [🇩🇪 Deutsch](README.de.md) · [🇮🇹 Italiano](README.it.md) · **🇵🇱 Polski** · [🇰🇷 한국어](README.ko.md) · [🇸🇦 العربية](README.ar.md)

> Polskie tłumaczenie dokumentacji angielskiej. Polecenia, ścieżki i nazwy plików pozostają bez zmian.

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz" title="Pobierz dla Linux"><img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="56" height="56"></a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip" title="Pobierz dla Windows"><img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="56" height="56"></a>
</p>

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz"><img src="https://img.shields.io/badge/Pobierz_dla_Linux-x86__64-1f6f43?style=for-the-badge&logo=linux&logoColor=white" alt="Pobierz dla Linux"></a>
  &nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip"><img src="https://img.shields.io/badge/Pobierz_dla_Windows-x86__64-0078d6?style=for-the-badge&logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyBmaWxsPSIjZmZmZmZmIiByb2xlPSJpbWciIHZpZXdCb3g9IjAgMCAyNCAyNCIgeG1sbnM9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIj48dGl0bGU%2BV2luZG93cyAxMTwvdGl0bGU%2BPHBhdGggZD0iTTAsMEgxMS4zNzdWMTEuMzcySDBaTTEyLjYyMywwSDI0VjExLjM3MkgxMi42MjNaTTAsMTIuNjIzSDExLjM3N1YyNEgwWm0xMi42MjMsMEgyNFYyNEgxMi42MjMiLz48L3N2Zz4%3D&logoColor=white" alt="Pobierz dla Windows"></a>
</p>

> [!NOTE]
> **Obsługiwane platformy: <img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="20" height="20"> i <img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="20" height="20">.** Pakiety przenośne zawierają już skompilowany silnik Rust (wersja dla Windows ma też przenośny runtime Ruby 3.3). Kliknij przycisk powyżej, aby pobrać archiwum dla swojego systemu.

## Spis treści

- [Szybki start](#szybki-start)
- [Pakiety przenośne](#pakiety-przenośne)
- [Sterowanie](#sterowanie)
- [Rozgrywka](#rozgrywka)
- [Zapis i trwałość](#zapis-i-trwałość)
- [Renderowanie i wydajność](#renderowanie-i-wydajność)
- [Ustawienia i lokalizacja](#ustawienia-i-lokalizacja)
- [Wsparcie platform](#wsparcie-platform)
- [Rozwój](#rozwój)
- [Zmienne środowiskowe](#zmienne-środowiskowe)

## Szybki start

**Wymagania**

- **CRuby 3.3** (MRI), bez JRuby i Javy.
- **Silnik Rust**: dla Linux x86_64 dołączony w `vendor/linux-x86_64/survive_engine.so` lub zbudowany lokalnie.
- **Python 3** (opcjonalnie): trenowanie modelu nawigacji mobów w tle.
- **Vulkan** (opcjonalnie): renderowanie świata na GPU.
- **GTK3 + Cairo** (Linux/BSD): natywna ścieżka rysowania Cairo.

**Uruchomienie**

```sh
bash bin/run          # Linux / macOS
bin\run.bat           # Windows
```

Launcher znajduje CRuby, używa silnika z `rust_engine/target/release/` lub gotowego z `vendor/<os>-<arch>/` i doinstalowuje brakujące gemy przez Bundler. Biblioteka: `survive_engine.so`, `survive_engine.dylib`/`.bundle`, `survive_engine.dll`.

**Budowa silnika**

```sh
bash bin/build-rust-engine        # Linux / macOS
bin\build-rust-engine.bat         # Windows
```

Wymaga Rusta (`cargo`), kompilatora/linkera C (`build-essential` w Ubuntu/Debian, Xcode CLI tools w macOS, Visual Studio C++ tools w Windows), nagłówków CRuby i `libclang` (`LIBCLANG_PATH` gdy poza standardową ścieżką). Skrypt wybiera CRuby, używa innego linkera gdy brak `cc`, remapuje ścieżki źródłowe na `/build` (brak prywatnych ścieżek w binarce) i wypisuje wskazówki instalacji, gdy brak kompilatora.

**Ręczna instalacja gemów**

```sh
bundle install
PATH="/usr/bin:/bin:$PATH" BUNDLE_PATH="$HOME/.local/share/gem/bundle/cruby/3.3.0" \
  /usr/bin/bundle3.3 install
```

## Pakiety przenośne

```sh
bash bin/package-release           # Linux / macOS
bin\package-release.bat            # Windows
```

Wynik:

- `dist/SurviveGame-<os>-<arch>/` — gotowy folder;
- `dist/SurviveGame-<os>-<arch>.tar.gz` i `.zip` (Linux/macOS);
- `dist/SurviveGame-windows-<arch>/` i `.zip` (Windows).
- **Aplikacje desktopowe**: `SurviveGame` (Linux), `SurviveGame.exe` (Windows), `SurviveGame.app` (pakiet macOS z `Info.plist`, `AppIcon.icns` i `Contents/MacOS/SurviveGame`).
- **Vendor silników**: `vendor/<os>-<arch>/` przechowuje gotowe silniki dla Linux, Windows i macOS; `bin/build-vendor` (`bin\build-vendor.bat` w Windows) odświeża silnik bieżącego systemu, a CI `.github/workflows/vendor.yml` buduje silniki i aplikacje dla wszystkich platform.
- **Wersja Windows na Linux**: `bash bin/package-release-windows` buduje `dist/SurviveGame-windows-x86_64/` (gotowy `vendor/windows-x86_64/survive_engine.dll`, `SurviveGame.exe`, przenośny Windows Ruby 3.3 i gem-y Windows), a `bash bin/run-wine` uruchamia go przez Wine. `bash bin/build-rust-engine-windows` przebudowuje `vendor/windows-x86_64/survive_engine.dll` na Linux z MinGW-w64 (UCRT).

Pakiet zawiera aplikację (`lib`, `assets`, `locales`, `bin`, testy, README, Gemfile), źródła Rusta, gotowy silnik w `vendor/<os>-<arch>/` i gemy Ruby w `vendor/gems/`. Foldery IDE (`.idea`, `.dsh`, `.vscode`, `.gigacode`, `.run`) oraz `rust_engine/target` są pomijane; skrypt czyści rozszerzenia natywne i przerywa pracę, jeśli zostaną ścieżki katalogu domowego dewelopera. Po rozpakowaniu w dowolnym miejscu uruchom `bash bin/run` (lub `bin\run.bat`).

Pakiety są zależne od platformy (silnik i natywne gemy budowane dla docelowego systemu/architektury i ABI Ruby): Linux/macOS `bash bin/package-release`; Windows `bin\package-release.bat` zbiera `vendor\windows-<arch>\survive_engine.dll` i gemy Windows, a potem tworzy ZIP przez PowerShell.

## Sterowanie

| Akcja | Klawisz |
| --- | --- |
| Ruch (także po przekątnej) | `WASD` lub strzałki |
| Bieg | Przytrzymaj `Alt` |
| Zbieranie / atak / użycie | Lewy klik na pobliskim obiekcie lub mobie |
| Postaw / zapal / gotuj / wsiądź do łodzi / jedz | Prawy klik (przytrzymaj na graczu, by jeść) |
| Otwórz ekwipunek | `E` |
| Wybierz hotbar | Klik lub `1`–`9` |
| Zjedz wybrane jedzenie | `F` |
| Zbierz najbliższy krzak / wykop najbliższy kamień | `I` |
| Wytwórz topór z dostępnych surowców | `C` |
| Licznik FPS (lewy górny róg) | zawsze włączony |
| Zoom kamery (widok ×2 na maksimum) | `Z` lub kółko myszy |
| Pauza / sterowanie / lista światów | `Escape` |

Klawisze można przypisać w menu pauzy (wybierz akcję i naciśnij literę łacińską lub cyfrę; `Escape` anuluje). Zajęte klawisze są zamieniane. Strzałki zawsze pozostają do ruchu. Plik: `$XDG_CONFIG_HOME/survive/controls.json` (lub `~/.config/survive/controls.json`).

## Rozgrywka

### Światy i tryby

- **Tworzenie świata**: pora roku, miesiąc, pora dnia, długość dnia/sezonu, typ świata, gęstość surowców/zwierząt/wrogów, tryb gry, trudność, początkowe struktury (niezapalone ogniska), skrzynia bonusowa, zachowanie ekwipunku po śmierci, nazwa świata.
- **Tryby**: Przetrwanie, Kreatywny, Przygoda. Kreatywny ma pełne zdrowie i głód, brak głodu, utonięcia i obrażeń klimatycznych, ukryte paski (brak nieskończonego ekwipunku). Przygoda blokuje zbieranie i polowanie, pozwala na obronę.
- **Seed i generacja**: seed wyznacza teren i surowce; światy z tym samym seedem mają różne ID. Rust generuje równolegle chunki 8×8, utrzymuje okno aktywne 5×5 (do 256 chunków w cache); współrzędne ±1 000 000 000. Mapa gry nie odpowiada jeszcze podglądowi PNG.
- **Lista światów**: SQLite `$XDG_DATA_HOME/survive/worlds.sqlite3` (lub `~/.local/share/survive/worlds.sqlite3`). Usunięcie świata kasuje stan, podchunki i podglądy oraz kompaktuje bazę.

### Zbieranie, zwierzęta i jedzenie

- Krzak daje jagody za 1 klik; drzewo daje drewno i jabłko za 5 klików; kamień za 5 klików (2 z kilofem). Postęp jest zapisywany.
- Ruda żelaza daje 2 kamienie i 1 żelazo; żelazny kilof wydobywa w 1 uderzeniu. Topór/kilof zwiększają też obrażenia zadawane zwierzętom.
- Pokojowe zwierzęta ruszają się raz na sekundę, pasą się i uciekają po ataku. 3 kliki dają surowe mięso; nożyce dają wełnę. Surowe mięso: 8 głodu, pieczone: 25.
- Jedzenie leczy także proporcjonalnie do odzyskanego głodu. Przy głodzie ≥ 50 i bezpiecznej temperaturze ciała zdrowie powoli się regeneruje.
- Głód spada o 1 co 40 udanych akcji (także chód); głód odbiera zdrowie.

### Ekwipunek i wytwarzanie

`E` otwiera trzy panele: książkę receptur, siatkę 3×3 + ekwipunek oraz panel postaci (sprite, druga ręka «ВТОРАЯ РУКА», cztery sloty zbroi «БРОНЯ»: hełm, napierśnik, spodnie, buty).

- Lewy klik: podnieś, odłóż, połącz, zamień; prawy klik: pół stosu lub jeden przedmiot; przeciąganie z przytrzymanym lewym.
- Przytrzymanie prawego klika i ruch po slotach kładzie po jednym przedmiocie w każdym slocie.
- Wynik wytwarzania przenosi się jak zwykły stos (potrzebny pusty kursor); receptury można przesuwać i odbijać.
- Unikalne przedmioty (narzędzia, zapalniczka, nożyce, części zbroi) występują tylko raz; każdy slot zbroi przyjmuje tylko swoją część.
- Ekwipunek, druga ręka, siatka, wybór i kursor są zapisywane; stare układy migrują (stare `wool_armor` → napierśnik).

Podstawowe receptury (siatka 3×3; każdy znak zużywa jeden przedmiot):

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

Nie ma jeszcze osobnego stołu rzemieślniczego. Budowa łodzi zużywa wiosło: zrób kolejne do sterowania.

Ruda węgla wygląda jak ruda żelaza: wykopana kilofem daje węgiel i kamień. Węgiel i jedna deska tworzą w siatce rzemiosła cztery pochodnie.

### Nożyce, wełna i zbroja

```text
Iron shears (1, 2 iron ingots):
. . iron
. iron .
. . .
```

Wybierz nożyce w hotbarze i kliknij lewym przyciskiem sąsiednią owcę: wypada 1–3 wełny, zwierzę boi się, ale nie ginie, zostaje oznaczone jako ostrzyżone i zmienia sprite na ostrzyżony (różowa skóra, cieńsze ciało, bez wełny). Po minucie (60 tickach) wełna odrasta; timer jest zapisywany z animalem i cache chunka.

Zbroja wełniana to zestaw 4 części (wzory w stylu Minecraft):

| Część | Koszt | Wzór |
| --- | --- | --- |
| Hełm | 5 wełny | `XXX / X.X` |
| Napierśnik | 8 wełny | `X.X / XXX / XXX` |
| Spodnie | 7 wełny | `XXX / X.X / X.X` |
| Buty | 4 wełny | `X.X / X.X` |

Pełny zestaw: 24 wełny. Każda część jest unikalna, pasuje tylko do swojego slotu i jest zapisywana.

### Ogniska, łodzie i podróż

- Postaw ognisko prawym klikiem na wolnym sąsiednim polu. Zapalniczka je rozpala; surowe mięso zaczyna pieczenie, gotowe po 5 s i odbierane prawym klikiem. Pieczenie postępuje tylko w aktywnym chunku blisko gracza.
- Eksploracja generuje deterministycznie rzeki, jeziora i oceany. Rzeki przekracza się pieszo; w jeziorach/oceanach traci się 5 zdrowia/s bez łodzi. Pauza zatrzymuje obrażenia.
- Łódź stawiasz prawym klikiem na sąsiedniej wodzie, prawym klikiem na niej wsiadasz, klawisze ruchu sterują, prawym klikiem na graczu wysiadasz na wolny brzeg. Zamarznięta woda chroni przed utonięciem i spowalnia chód o 80%; łódź działa normalnie.
- Pochodnia wybrana na pasku (lub w drugiej ręce) płonie w dłoni gracza: oświetla drogę jak ognisko, ale z mniejszym promieniem, grzeje tylko lekko (znacznie słabiej niż ognisko) i odstrasza wrogie moby. Zapalniczka gasi rozpalone ognisko.
- Namiot tworzy się z wełny w trójkąt (trzy wełny w górnym rzędzie, po jednej w środku i pod spodem) i stawia prawym przyciskiem na wolnym sąsiednim polu; lewy przycisk go zbiera. Prawy przycisk na namiocie wprowadza gracza do środka i zaczyna sen: ekran staje się całkowicie czarny (na czerni widoczne zostają tylko zegar i paski stanu u góry), wskazówki zegara szybko biegną przez dokładnie 8 godzin gry i gracz się budzi (spać można iść dopiero po 20:00). Temperatura ciała jest zapisywana w chwili wejścia do namiotu i pozostaje taka sama przez sen. Podczas snu nowe moby się nie pojawiają; istniejące zwierzęta i wrogowie są teleportowani przez C-politykę snu tam, gdzie by trafili (jedna symulacja C, bez spadku FPS); rano wrogowie znikają według zwykłych zasad.

### Moby i nawigacja

- Zombie, szkielety, pająki i wampiry pojawiają się nocą, ścigają i atakują w walce wręcz. Wampiry są najsilniejsze, zombie i szkielety najsłabsze. Trudność zmienia obrażenia; pokojowa blokuje wrogów. Znikają o świcie lub daleko od gracza.
- Spawn tylko na całkowicie widocznych, pustych polach lądu w aktywnych chunkach, co najmniej 3 pola od gracza. Zwierzęta: najwyżej jedno co 10 s (limit 8/12/16); wrogowie: limit 4/6/8, interwał 8/5/3 s.
- Decyzje mobów pochodzą z małego modułu C11 (unikanie lokalne, brak globalnego pathfindingu), walidowane i stosowane przez Rust. Oryginalne kierunkowe sprite 2D (chód, atak, obrażenia, śmierć).
- Proces Python 3 w tle trenuje wspólny model nawigacji (mapy 5×5, etykiety Dijkstry, uśredniony perceptron). Wagi w cache `$XDG_CACHE_HOME/survive/navigation` (lub `~/.cache/survive/navigation`) z blokadą wyłączną, atomową podmianą i SHA-256 trenera oraz `mob_learning.py`. Rust daje widok 9×9, C szuka osiągalnych pól, ranker wybiera trasy o równym koszcie. Bez modelu działa stara polityka. Szczegóły: `rust_engine/native/NAVIGATION.md`. Drugi skrypt Python trenuje model unikania ognia dla wrogich mobów (wyjście ze światła ognisk i pochodni gracza): `rust_engine/native/train_fire_avoidance.py` zapisuje wagi w `$XDG_CACHE_HOME/survive/fire_avoidance`, a polityka C używa gotowych wag i wygładza wybór histerezą, żeby moby wychodziły ze światła bez chaotycznych szarpnięć.
- Wrogie moby boją się ognia: uciekają przed rozpalonymi ogniskami i graczem z pochodnią i nigdy nie wchodzą w oświetloną strefę; zwierzęta też omijają rozpalone ogniska. Lewe klatki mobów to prawdziwe lustro poziome, więc moby nie chodzą do góry nogami.

### Pory roku, pogoda i temperatura

- **Zegar**: dzień gry = 4 minuty; sezon domyślnie 30 dni (3 miesiące); długości części dnia to wagi zmieniające się z porą roku (ranek wiosną, dzień latem, wieczór jesienią, noc zimą). Zegar, kalendarz i rok (od 1 stycznia) są zapisywane. Pauza zatrzymuje świat; zwierzęta i pieczenie działają przy otwartym ekwipunku.
- **Liście i opady**: każde drzewo ma stały kolor jesienny (żółty, pomarańczowy, czerwony). Na początku września liście są jeszcze zielone, w październiku żółkną i czerwienieją i stopniowo opadają; w kwietniu liście wracają równie stopniowo i do maja odzyskują pełną objętość. Zima pozostaje umiarkowana (typ woroneski: mroźne śnieżne zimy, deszczowe kwitnące wiosny, wietrzne suche jesienie), ale lato staje się ekstremalne jak w Arabii Saudyjskiej: od czerwca do sierpnia ani kropli deszczu, tylko palące słońce (+40…+50 °C). Pogoda zależy od seeda i dnia.
- **Śnieg na koronach i opadłe liście**: podczas opadów śnieg osadza się też na koronach drzew i krzewów (topi się przy dodatniej temperaturze powietrza, tym szybciej, im cieplej, a przy +10 °C i wyżej znika natychmiast). Opadanie liści jest powiązane z drzewami w świecie, a nie z ekranem; liście, które spadną na ziemię, leżą 4 dni, potem przez kolejne 4 dni są zwiędłe i brązowe, po czym znikają.
- **Śnieg**: śnieg pojawia się tylko podczas opadów (przy temperaturze poniżej zera) i narasta po trochu, tik po tiku; bez opadów ziemia pozostaje bez śniegu (świat rozpoczęty w porze śnieżnej — listopad–kwiecień — ma już śnieg); topi się przy dodatniej temperaturze powietrza, tym szybciej, im cieplej (deszcz przyspiesza jeszcze bardziej), a przy +10 °C i wyżej znika natychmiast; w maju znika. Śnieg to osobna warstwa geometryczna (jasnoniebieskie kafle, ociosane zaspy z cieniami, ślady gracza, zwierząt i wrogów); ślady bledną i znikają przy topnieniu.
- **Temperatura**: zimą powietrze gwałtownie spada do -20 °C w połowie stycznia (1 grudnia i koniec lutego pozostają około -5 °C); maj i wrzesień pozostają klasyczne (+22 °C w ostatnim dniu maja i 1 września). 1 czerwca powietrze ma już +25 °C i łagodnie, ale szybko rośnie do +45 °C na początek lipca, osiąga +50 °C w połowie lipca, 10 sierpnia wraca do +25 °C, a 1 września do +22 °C. Przegrzanie zaczyna się już od +25 °C (wcześniej +35 °C): po 15 s poniżej 0 °C lub od +25 °C gracz dostaje 2 obrażenia co 5 s; tryb kreatywny jest odporny.
- **Zbroja wełniana**: każda część zawsze dodaje ciepło (hełm +5 °C, napierśnik +10 °C, spodnie +7 °C, buty +3 °C). Pełny zestaw daje +25 °C i minimum komfortu +5 °C, tempo nagrzewania rośnie z zestawem. Bonus działa przy każdej temperaturze: poza mrozem zbroja przegrzewa powyżej +25 °C i rani; zdjęcie jej pozwala się ochłodzić. Brak schronień.
- **Cząsteczki**: deszcz jako gęste wielowarstwowe ukośne smugi o różnej długości/szybkości/przezroczystości; śnieg jako warstwowe płatki różnej wielkości z kołysaniem i jasnym rdzeniem dla bliskich. Gęstość skaluje się z powierzchnią okna i ustawieniem «Частицы», rysowana w kilku wypełnieniach ścieżek Cairo.
- **Cienie słońca**: wschód na wschodzie, łuk przez południe, zachód na zachodzie; wyżej latem (≈60° w lipcu), niżej zimą (≈30° w styczniu). Znikają przy horyzoncie, nie nakładają się i nie występują nocą. Cienie powtarzają sylwetkę swojego obiektu: mob rzuca cień w swoim kształcie, a drzewo — korony i pnia.
- **Noc i światło ogniska**: rano i wieczorem panuje zmierzch, noc jest najciemniejszą częścią doby. Rozpalone ognisko wycina w nocnym przyciemnieniu promień jasności: wokół ognia jest jasno jak w dzień, a z odległością ciemność płynnie powraca (promień dwa razy większy niż wcześniej, bez kolorowej plamy na scenie). W ścieżce Vulkan nocne przyciemnienie i koła światła ognisk liczy shader fragmentów, więc rozpalone ognisko nie dodaje pracy Cairo.

## Zapis i trwałość

- **Zapis w tle**: każda zmiana kolejkuje migawkę do SQLite; oczekujące migawki są łączone. «Сохранить и выйти» i zamknięcie okna czekają na ostatnią migawkę. Przy błędzie gra pauzuje i proponuje ponowienie.
- **Chunki**: chunk 8×8 to cztery wiersze podchunków 4×4; zapisywane są tylko zmienione wiersze w jednej transakcji. Pola (entities, hostiles, mining, fires, boats, drops, water, shoreline, aktywne ślady śniegu) są dzielone na podchunki, porządkowane markerem i kompresowane zlib.
- **Cache Rust**: aktywne encje/wydobycie/ślady śniegu żyją w silniku; chunk wychodzący z okna 5×5 trafia do skompresowanego cache (z `animals`, `iron_ore`, `tree_colors`, `snow_tracks`). Cache też jest dzielony na podchunki, więc przepisywane są tylko zmienione części.
- **Migracje**: stare zapisy migrują przy ładowaniu (druga ręka i sloty zbroi, stare `wool_armor`, warstwa śniegu i ślady); stare `world.json`/`game-state.json` są importowane do SQLite i zachowane jako kopie.
- **Śmierć**: «Возродиться» wraca blisko spawnu z pełnym zdrowiem i głodem. Domyślnie ekwipunek wypada na miejscu śmierci i podnosi się z tego samego lub sąsiedniego pola (trzeba mieć miejsce na cały stos, unikalne narzędzia nie są duplikowane). «Сохранять инвентарь» wyłącza wypadanie; ustawiane przy tworzeniu lub przez «Редактировать».

## Renderowanie i wydajność

- **Ścieżka Vulkan** (Linux/BSD z GTK+Cairo i Vulkanem): ziemia, woda/brzeg/lód i sprite'y wysyłane jako instancjonowane quady, renderowane offscreen i blitowane jednym wywołaniem Cairo. Krople deszczu, płatki śniegu i spadające liście to też instancje GPU, a nocne przyciemnienie i koła światła ognisk to uniformy tego samego shadera — opad śniegu i rozpalone ognisko nie zmieniają kosztu klatki. UV atlasu i warstwy statyczne są cachowane, pamięć ramki reużywana, warstwa śniegu cachowana per stan/viewport.
- **Fallback**: Cairo/Glimmer na macOS/Windows lub bez Vulkanu; rozgrywka bez zmian.
- **Culling**: Rust zwraca konserwatywne indeksy widocznych encji/dropów; na GTK/Cairo druga passa pomija obiekty całkowicie zakryte nieprzezroczystymi pikselami sprite'ów (cache alfa PNG, kolejność rysowania, animacje; gracz zawsze widoczny). Filtrowane jest tylko rysowanie.
- **Pomiary**: przepustowość CPU ≈5× bazy (`bin/bench-cpu`); klatka GPU ≈2,5× szybsza niż stara ścieżka Cairo (`bin/bench-frame`: Vulkan 0,77 ms + 1,00 ms blit kontra Cairo 2,48 ms).
- **Statystyki**: licznik FPS jest zawsze widoczny w lewym górnym rogu i pokazuje jedną wartość FPS — rzeczywistą prędkość renderowania (logika gry nadal tyka z 30 Hz).
- **Animacja**: logika gry tyka z 30 Hz, ale w świecie obraz jest przerysowywany tak szybko, jak pozwala koszt klatki — FPS w lewym górnym rogu to rzeczywista prędkość renderowania, więc optymalizacje są tam widoczne; statyczne ekrany i pauza nie są ciągle przerysowywane; pogoda i liście do 15 Hz; warstwa śniegu ze śladami jest wektoryzowana przez Numo::NArray, jeśli gem jest zainstalowany (`SURVIVE_NO_NUMO=1` wyłącza). JIT włącza się leniwie po otwarciu świata (`SURVIVE_JIT=0` wyłącza).
- **Zasoby**: tekstury, powierzchnie Cairo i sprite'y zwalniane po wyjściu ze świata; procesy dźwiękowe odłączane i zatrzymywane przy zamknięciu gry.

## Ustawienia i lokalizacja

Okno ustawień (`lib/settings_window.rb`) ma sekcje Ogólne, Grafika, Audio, Sterowanie, Język i Dostępność. `lib/settings_manager.rb` zapisuje wartości w `$XDG_CONFIG_HOME/survive/settings.json` (lub katalogu platformy) i stosuje od razu: pełny ekran, podpowiedzi, pauza po utracie fokusu, zasięg rysowania, cząsteczki («Минимум»/«Уменьшено»/«Все»), miękkie światło, głośności, czułość, odwrócenie myszy, auto-skok, napisy, wysoki kontrast, wstrząs ekranu i język.

- **41 języków** w `locales/*-language.json`, nazwy zawsze w oryginalnym zapisie.
- Domyślny język interfejsu to rosyjski; gra nigdy sama nie przełącza się na hiszpański ani inny.
- Pliki językowe zawierają tylko natywne tłumaczenia; brakujące klucze wracają do słownika rosyjskiego (angielski ma własny kompletny), więc angielski nie przecieka do innych języków. Walidacja: `ruby bin/check-locales`.
- Dźwięki i tło odtwarza `lib/sound_player.rb` przez backend audio platformy.

## Wsparcie platform

`lib/platform.rb` izoluje wykrywanie systemu, wyszukiwanie bibliotek (`.so`/`.dylib`/`.dll`, Homebrew), katalogi konfiguracji/danych/cache, wyszukiwanie plików wykonywalnych, backendy audio i nazwę biblioteki silnika.

- **Linux/BSD**: natywna ścieżka GTK/Cairo gdy Cairo jest dostępne; ikona `Game.png` i wpis Wayland rejestrowane automatycznie.
- **macOS/Windows**: ścieżka Glimmer/LibUI. Launchery `bin/run` / `bin/run.bat`; budowa `bin/build-rust-engine` / `.bat`; pakowanie `bin/package-release` / `.bat`.
- Ikony: przezroczyste PNG emoji, rysowane przez Cairo na GTK lub przez `image` Glimmer gdzie indziej.

## Rozwój

```text
lib/          kod Ruby gry (sesja, ekwipunek, render, menu, ustawienia)
locales/      słowniki JSON lokalizacji
assets/       sprite'y, ikony, dźwięki, tekstury ziemi
rust_engine/  silnik Rust (logika, chunki, widoczność, renderer Vulkan)
bin/          launchery, budowa/pakowanie, benchmarki, generatory assetów
test/         zestawy Minitest (Ruby) i testy Python nawigacji
```

**Granice między językami**

Każdy język ma jedno zadanie; reguły gry nigdy nie trafiają do warstwy C ani Pythona.

| Język | Odpowiedzialność | Gdzie |
| --- | --- | --- |
| **Ruby** | Przebieg gry i interfejs: stan sesji, ekwipunek i przedmioty, receptury, menu, ustawienia i lokalizacja, obsługa zapisu, wejście, rysowanie HUD (Cairo/Glimmer), odtwarzanie dźwięku | `lib/`, `bin/` (skrypty Ruby) |
| **Rust** | Silnik gry: stan i reguły (`game/mod.rs`), generowanie świata (`game/world.rs`), pogoda, śnieg i liście (`game/weather.rs`), pakowanie chunków (`game/storage.rs`), symulacja mobów, spawn i przewijanie snu (`game/ai.rs`), akcje gracza (`game/actions.rs`), testy silnika (`game/tests.rs`), renderer Vulkan (`renderer.rs`), odcinanie niewidocznego (`visibility.rs`), punkty wejścia FFI dla Ruby (`lib.rs`) | `rust_engine/src/` |
| **C** | Tylko niskopoziomowe AI mobów: decyzje o wędrowaniu/ucieczce/pasieniu, lokalna nawigacja Dijkstrą i unikanie ognia z wagami wytrenowanymi w Pythonie oraz stabilizacja tego modelu (klasy światła, histereza). Bez reguł gry, renderowania i pętli symulacji | `rust_engine/native/mob_ai.c` + `mob_ai.h` |
| **Python** | Tylko trening offline: wyznacza wagi nawigacji i unikania ognia i zapisuje je w `$XDG_CACHE_HOME/survive/<model>/model.json`. Wspólny perceptron, blokada, atomowa podmiana i unieważnianie cache są w `mob_learning.py`; skrót obejmuje trener i ten moduł, więc trening powtarza się tylko po zmianie kodu Pythona. Przy poprawnym cache worker Ruby ustawia wagi bez uruchamiania Pythona (≈0,3 ms zamiast startu trenera) | `rust_engine/native/mob_learning.py`, `train_navigation.py`, `train_fire_avoidance.py` |

`bin/launcher-windows.c` to natywny punkt wejścia Windows (`SurviveGame.exe` uruchamia `bin\run.bat`); to infrastruktura pakowania, nie logika gry.

**Budowa i testy**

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

Każdy `test/*_test.rb` to samodzielny zestaw Minitest. Na CRuby bez YJIT/RJIT pomocniki JIT wracają do interpretera, a testy przechodzą.

**Regeneracja assetów**

- `ruby bin/build-animation-frames` — klatki gracza, zwierząt i ostrzyżonych owiec `animal_sheared_*` (ImageMagick).
- `ruby bin/build-leaf-sprites` — liście (ImageMagick).
- `ruby bin/build-season-sprites` — sezonowe drzewa (ChunkyPNG + ImageMagick).
- `ruby bin/build-hostile-sprites` — klatki wrogów (ChunkyPNG).

Sprite'y postaci, zwierząt, obiektów i przedmiotów to oryginalne ilustracje 2D. Ziemia używa przeskalowanej tekstury [Aerial Grass Rock](https://polyhaven.com/a/aerial_grass_rock) z Poly Haven ([CC0](https://polyhaven.com/license)).

## Zmienne środowiskowe

| Zmienna | Znaczenie |
| --- | --- |
| `SURVIVE_JIT=0` | Wyłącza leniwe włączanie YJIT/RJIT |
| `SURVIVE_STARTUP_TIMING=1` | Wypisuje czasy ładowania Ruby / okna / pierwszej klatki |
| `LIBCLANG_PATH` | Ścieżka do `libclang` przy budowie silnika |
| `RUBY`, `CARGO`, `CC`, `CXX` | Nadpisanie narzędzi używanych przez skrypty |
| `BUNDLE_PATH` | Nadpisanie katalogu gemów Bundlera |
| `RAYON_NUM_THREADS` | Ograniczenie wątków Rayon |
| `WAYLAND_DISPLAY` | Wykrywane w Linuxie dla ścieżki okna/ikony Wayland |
| `GDK_BACKEND` | W sesji Wayland gra wybiera X11 (XWayland), aby uniknąć wolnego renderowania przy skalowaniu ułamkowym; `GDK_BACKEND=wayland` to zmienia |
| `SURVIVE_NO_NUMO` | Wyłącz przyspieszenie warstwy śniegu przez Numo::NArray (powrót do czystego Ruby) |
