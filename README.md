ффффффффф# Survive (Beta)

🌐 **🇬🇧 English** · [🇷🇺 Русский](README.ru.md) · [🇨🇳 中文](README.zh.md) · [🇯🇵 日本語](README.ja.md) · [🇫🇷 Français](README.fr.md) · [🇪🇸 Español](README.es.md) · [🇩🇪 Deutsch](README.de.md) · [🇮🇹 Italiano](README.it.md) · [🇵🇱 Polski](README.pl.md) · [🇰🇷 한국어](README.ko.md) · [🇸🇦 العربية](README.ar.md)

A desktop survival game built with **CRuby** and **Glimmer DSL for LibUI**. The
interface has a dark emerald theme and custom-drawn panels; the world is rendered
by a **Rust (Magnus) engine** using a Vulkan offscreen renderer with an automatic
Cairo/CPU fallback. Russian is the default interface language.

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz" title="Download for Linux"><img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="56" height="56"></a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip" title="Download for Windows"><img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="56" height="56"></a>
</p>

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz"><img src="https://img.shields.io/badge/Download_for_Linux-x86__64-1f6f43?style=for-the-badge&logo=linux&logoColor=white" alt="Download for Linux"></a>
  &nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip"><img src="https://img.shields.io/badge/Download_for_Windows-x86__64-0078d6?style=for-the-badge&logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyBmaWxsPSIjZmZmZmZmIiByb2xlPSJpbWciIHZpZXdCb3g9IjAgMCAyNCAyNCIgeG1sbnM9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIj48dGl0bGU%2BV2luZG93cyAxMTwvdGl0bGU%2BPHBhdGggZD0iTTAsMEgxMS4zNzdWMTEuMzcySDBaTTEyLjYyMywwSDI0VjExLjM3MkgxMi42MjNaTTAsMTIuNjIzSDExLjM3N1YyNEgwWm0xMi42MjMsMEgyNFYyNEgxMi42MjMiLz48L3N2Zz4%3D&logoColor=white" alt="Download for Windows"></a>
</p>

> [!NOTE]
> **Supported platforms: <img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="20" height="20"> and <img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="20" height="20">.** The portable packages already include the prebuilt Rust engine (the Windows build also ships a portable Ruby 3.3 runtime). Click a button above to download the archive for your system.

## Contents

- [Quick Start](#quick-start)
- [Portable Packages](#portable-packages)
- [Controls](#controls)
- [Gameplay](#gameplay)
  - [Worlds and Modes](#worlds-and-modes)
  - [Gathering, Animals and Food](#gathering-animals-and-food)
  - [Inventory and Crafting](#inventory-and-crafting)
  - [Shears, Wool and Armor](#shears-wool-and-armor)
  - [Campfires, Boats and Travel](#campfires-boats-and-travel)
  - [Mobs and Navigation](#mobs-and-navigation)
  - [Seasons, Weather and Temperature](#seasons-weather-and-temperature)
- [Saving and Persistence](#saving-and-persistence)
- [Rendering and Performance](#rendering-and-performance)
- [Settings and Localization](#settings-and-localization)
- [Platform Support](#platform-support)
- [Development](#development)
- [Environment Variables](#environment-variables)

## Quick Start

### Requirements

- **CRuby 3.3** (MRI). The game does not use JRuby or Java.
- **Rust engine**: bundled for Linux x86_64 at
  `vendor/linux-x86_64/survive_engine.so`, or built locally.
- **Python 3** (optional): trains the mob navigation model in the background.
- **Vulkan** (optional): used for world rendering when available.
- **GTK3 + Cairo** (Linux/BSD): enables the native Cairo drawing path.

### Run

```sh
bash bin/run          # Linux / macOS
bin\run.bat           # Windows
```

The launcher locates CRuby, uses `rust_engine/target/release/` or a matching
prebuilt engine from `vendor/<os>-<arch>/`, and installs missing gems with
Bundler. Supported engines: `survive_engine.so`, `survive_engine.dylib` /
`survive_engine.bundle`, `survive_engine.dll`.

### Build the Rust engine

```sh
bash bin/build-rust-engine        # Linux / macOS
bin\build-rust-engine.bat         # Windows
```

Build dependencies: Rust toolchain (`cargo`), a C compiler/linker
(`build-essential` on Ubuntu/Debian, Xcode CLI tools on macOS, Visual Studio C++
tools on Windows), CRuby development headers and `libclang` (set `LIBCLANG_PATH`
if it is not in a standard location). The script selects CRuby explicitly, uses
a fallback linker if `cc` is missing, remaps source paths to `/build` so the
binary contains no personal paths, and prints installation hints when a compiler
is not available.

### Install Ruby gems manually

```sh
bundle install
# Linux, project-local bundle path used by the launcher:
PATH="/usr/bin:/bin:$PATH" BUNDLE_PATH="$HOME/.local/share/gem/bundle/cruby/3.3.0" \
  /usr/bin/bundle3.3 install
```

## Portable Packages

Create a self-contained folder (with archives) for another PC:

```sh
bash bin/package-release           # Linux / macOS
bin\package-release.bat            # Windows
```

Output:

- `dist/SurviveGame-<os>-<arch>/` — ready-to-copy folder
- `dist/SurviveGame-<os>-<arch>.tar.gz` and `.zip` (Linux/macOS)
- `dist/SurviveGame-windows-<arch>/` and `.zip` (Windows)
- **Desktop apps**: `SurviveGame` (Linux), `SurviveGame.exe` (Windows), `SurviveGame.app` (macOS bundle with `Info.plist`, `AppIcon.icns` and `Contents/MacOS/SurviveGame`).
- **Vendor engines**: `vendor/<os>-<arch>/` stores prebuilt engines for Linux, Windows and macOS; `bin/build-vendor` (`bin\build-vendor.bat` on Windows) refreshes the engine for the current OS, and the `.github/workflows/vendor.yml` CI builds vendor libraries and desktop apps for all platforms.
- **Windows build on Linux**: `bash bin/package-release-windows` cross-builds `dist/SurviveGame-windows-x86_64/` (with the prebuilt `vendor/windows-x86_64/survive_engine.dll`, `SurviveGame.exe`, portable Windows Ruby 3.3 and Windows gems), and `bash bin/run-wine` launches it through Wine. `bash bin/build-rust-engine-windows` rebuilds `vendor/windows-x86_64/survive_engine.dll` on Linux with MinGW-w64 (UCRT).

The package includes the application (`lib`, `assets`, `locales`, `bin`,
tests, README, Gemfile), Rust engine sources, a prebuilt engine in
`vendor/<os>-<arch>/` and the Ruby gems bundle in `vendor/gems/`. IDE/workspace
folders (`.idea`, `.dsh`, `.vscode`, `.gigacode`, `.run`) and
`rust_engine/target` are excluded; the script strips native gem binaries and
fails if any path from the developer's home directory remains. Unpack it
anywhere and run `bash bin/run` (or `bin\run.bat`).

Packages are platform-specific (engine binary and native gems are built for the
target OS/architecture and Ruby ABI). Build each package on that OS:

- **Linux / macOS**: `bash bin/package-release` (macOS copies both `.dylib`
  and `.bundle`, and also looks for gems in `~/.gem/ruby/<abi>`).
- **Windows**: `bin\package-release.bat` collects
  `vendor\windows-<arch>\survive_engine.dll` and Windows gems, then creates a
  ZIP with PowerShell `Compress-Archive`.

## Controls

| Action | Control |
| --- | --- |
| Move (including diagonally) | `WASD` or arrow keys |
| Run | Hold `Alt` |
| Gather / attack / use selected item | Left-click nearby object or mob |
| Place / light / cook / board / eat | Right-click (hold right-click on the player to eat) |
| Open inventory | `E` |
| Select hotbar slot | Click slot or `1`–`9` |
| Eat selected food | `F` |
| Gather nearest bush / mine nearest stone | `I` |
| Craft an axe from available resources | `C` |
| FPS counter (top-left) | always on |
| Zoom out / zoom in (view twice as far at max) | `Z` or mouse wheel |
| Pause menu / controls / worlds list | `Escape` |

Controls can be rebound in the pause menu: select an action and press a Latin
letter or digit; `Escape` cancels. If a key is already assigned, the bindings
are swapped. Arrow keys always remain available for movement. Bindings are saved
to `$XDG_CONFIG_HOME/survive/controls.json` (or
`~/.config/survive/controls.json`).

## Gameplay

### Worlds and Modes

- **World creation**: choose season, month, time of day, day/season durations,
  world type, resource density, friendly/hostile mob density, game mode,
  difficulty, starting structures (unlit campfires near spawn), bonus chest with
  starter items, inventory retention on death, and a world name.
- **Game modes**: Survival, Creative and Adventure. Creative keeps health/hunger
  full, prevents starvation and drowning and hides survival bars (no unlimited
  inventory yet). Adventure disables gathering and hunting but allows
  self-defence.
- **Seed and generation**: a seed determines terrain and resources; separate
  worlds with the same seed have different IDs. The Rust engine generates
  deterministic 8×8 chunks in parallel and keeps a 5×5 active window (up to 256
  cached chunks). Coordinates are limited to ±1,000,000,000 tiles. The gameplay
  map does not yet match the generated PNG preview.
- **World list**: stored in SQLite at `$XDG_DATA_HOME/survive/worlds.sqlite3`
  (or `~/.local/share/survive/worlds.sqlite3`). Deleting a world removes its
  state, cached subchunks and preview files, then compacts the database.

### Gathering, Animals and Food

- Bushes give berries in one click; trees give wood plus an apple after five
  clicks; stones give stone after five clicks (two with a pickaxe). Progress is
  saved.
- Iron ore yields two stone and one iron; an iron pickaxe mines rocks in one
  hit. Holding any axe or pickaxe also increases damage against animals.
- Peaceful animals move once per second, graze, and flee when attacked. Three
  clicks obtain raw meat; shears are used to obtain wool instead. Raw meat
  restores 8 hunger and cooked meat restores 25.
- Eating also restores health proportionally to the hunger restored. A satiated
  player (hunger ≥ 50) in a safe body temperature slowly regenerates health.
- Hunger drops by one point per 40 successful actions (including walking);
  starvation reduces health.

### Inventory and Crafting

Press `E` to open the three-panel overlay:

1. **Recipe book** — click a recipe to fill the 3×3 grid from your slots.
2. **Crafting and inventory** — 3×3 grid, result slot, 27 main slots, hotbar.
3. **Character panel** — player sprite, off-hand slot («ВТОРАЯ РУКА») and four
   armor slots («БРОНЯ»: helmet, chestplate, leggings, boots).

Inventory rules:

- Left-click picks up, places, merges or swaps; right-click picks up half a
  stack or places one item; drag stacks with the left button held.
- Holding right-click while moving over slots places one item per slot.
- The result can be moved to the cursor like any stack (requires an empty
  cursor). Recipes can be shifted and mirrored in the grid.
- Unique items (tools, lighter, shears, each armor piece) exist only once.
- Armor slots accept only their matching piece.
- The inventory, off-hand, grid, selection and cursor are saved. Older layouts
  are migrated (including a legacy single `wool_armor` becoming a chestplate).

Core recipes (3×3 grid; each marked cell consumes one item):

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

The 3×3 crafting grid is available directly in the inventory; there is no
separate crafting table yet. Crafting the boat consumes that oar; craft another
oar and keep it in the inventory to steer the boat.

Coal ore looks like iron ore: mining it with a pickaxe yields coal and stone.
Coal and one plank craft four torches in the crafting grid.

### Shears, Wool and Armor

```text
Iron shears (1, 2 iron ingots):
. . iron
. iron .
. . .
```

Select the shears in the hotbar and left-click an adjacent sheep. Shearing
yields 1–3 wool, scares the animal, does not kill it, switches it to a shorn
sheep sprite (pink skin, thinner body, no wool fluff) and marks it as sheared.
One minute (60 game ticks) later the wool regrows and the sheep can be sheared
again. The regrowth timer is saved with the animal and chunk cache.

Wool armor is a four-piece set (Minecraft-style patterns using wool):

| Piece | Cost | Pattern |
| --- | --- | --- |
| Wool helmet | 5 wool | `XXX / X.X` |
| Wool chestplate | 8 wool | `X.X / XXX / XXX` |
| Wool leggings | 7 wool | `XXX / X.X / X.X` |
| Wool boots | 4 wool | `X.X / X.X` |

The full set costs 24 wool. Each piece is unique, fits only its matching armor
slot and is saved with the inventory.

### Campfires, Boats and Travel

- Place a campfire with right-click on a free adjacent tile. Light it with the
  lighter selected; right-click with raw meat to start cooking. After five
  seconds right-click the fire to collect cooked meat. Cooking advances only
  while the fire is in an active chunk near the player.
- Exploration generates shallow rivers and deeper lakes/oceans. Rivers can be
  crossed on foot; in lakes and oceans the player loses 5 health per second
  outside a boat. Pausing stops this damage.
- Place the boat with right-click on adjacent water, right-click it to board,
  use movement keys on water, and right-click the player to disembark onto a free
  adjacent shore. Frozen water prevents drowning and slows walking by 80%;
  boats retain normal controls.
- A torch selected in the hotbar (or held in the off-hand) burns in the
  player's hand: it lights the way like a campfire with a smaller radius, warms
  the player only slightly (much weaker than a campfire) and keeps hostile mobs at a distance. Using the lighter
  on a lit campfire douses it.
- A tent is crafted from wool as a triangle (three wool in the top row, one in
  the centre and one below) and placed with right-click on an adjacent free
  tile; left-click picks it up again. Right-click on a tent puts the player
  inside and starts sleeping: the screen turns
  completely black (only the top clocks and status bars stay visible on top), the
  clock hands spin quickly through exactly 8 game hours and the player wakes up
  (you can only go to bed after 20:00). The
  player's body temperature is saved at the moment of climbing into the tent and
  stays the same through the sleep. During sleep no new mobs spawn, existing animals and
  hostiles are teleported by the C sleep-shift policy to where they would have
  gone (a single C simulation bounds the cost, so FPS does not drop), and
  hostiles follow the usual dawn rule.

### Mobs and Navigation

- Zombies, skeletons, spiders and vampires appear at night, pursue the player
  and attack in melee. Vampires are the strongest; zombies and skeletons are the
  weakest. Difficulty changes damage; peaceful difficulty prevents hostile
  spawning. Hostiles disappear at dawn or when far enough away.
- Spawning happens only on fully visible, empty land tiles in active chunks at
  least three tiles from the player. Peaceful animals spawn at most once every
  10 seconds (limits 8/12/16 depending on the friendly-mob setting); hostiles
  are limited to 4/6/8 and spawn at most once every 8/5/3 seconds.
- Mob decisions use a small C11 policy module from Rust (local steering, no
  global pathfinding). Each mob has original directional 2D sprites with walk,
  attack, hurt and death frames.
- A background Python 3 process trains a shared navigation model (5×5 maps,
  Dijkstra labels, averaged perceptron). Weights are cached under
  `$XDG_CACHE_HOME/survive/navigation` (or `~/.cache/survive/navigation`), with
  an exclusive lock, atomic replacement and SHA-256 invalidation over the trainer
  and `mob_learning.py`. Rust
  supplies a 9×9 tile view; C searches reachable cells and the ranker picks
  between equal-cost routes. Without a model (or on Python/cache errors) the
  original policy remains active. See `rust_engine/native/NAVIGATION.md`. A second Python script trains the hostile fire-avoidance model (leaving the light of campfires and the player's torch): `rust_engine/native/train_fire_avoidance.py` caches weights under `$XDG_CACHE_HOME/survive/fire_avoidance`; the C policy applies the trained weights and smooths the choice with hysteresis so mobs escape steadily without chaotic jitter.
- Hostile mobs are afraid of fire: they flee from lit campfires and from a
  player holding a torch and never step into the fire-lit area; animals avoid
  lit campfires too. Mob left-facing frames are true horizontal mirrors, so mobs
  stay upright in every direction.

### Seasons, Weather and Temperature

- **Clock**: one game day lasts four minutes. Seasons default to 30 game days
  (three months each); day-part durations are relative weights blended across
  seasons (morning in spring, day in summer, evening in autumn, night in winter).
  The clock, calendar and year (advancing on 1 January) are saved. The game
  pauses in the pause menu or after death; animals and cooking continue while
  the inventory is open.
- **Foliage and precipitation**: each tree has a persistent autumn foliage color
  (yellow, orange or red). Leaves stay green in early September, turn yellow,
  orange and red through October and drop gradually during October; in April
  foliage returns just as gradually and reaches full volume by May. The climate
  keeps a moderate winter (Voronezh-like: cold snowy winters, rainy blooming
  springs, windy dry autumns) and turns summer into a Saudi-like hell: June–August
  are scorching hot (+40…+50 °C) with no rain at all, only blazing sun. Weather is deterministic per seed and game
  day.
- **Canopy snow and fallen leaves**: during snowfall snow also settles on tree
  and bush crowns (and melts there at positive air temperature — faster the warmer it is,
  disappearing instantly at +10 °C and above). Falling leaves are tied to trees in the world rather than to the
  screen; leaves that fall to the ground stay for 4 days, then turn withered
  brown for another 4 days and disappear.
- **Snow**: snow appears only during snowfall (when the air is
  below zero) and builds up gradually, tick by tick — without snowfall the
  ground stays bare (a world started in the snow season — November–April —
  already has snow cover); it melts whenever the air is
  above zero, faster the warmer it is (rain speeds it up too), and at +10 °C
  and above it disappears instantly; in May it is gone.
  Snow is a separate geometric model layer with tiles, shaded drifts and
  footprint trails from the player, animals and hostiles; footprints fade and
  disappear with the melting snow.
- **Temperature**: in winter the air plunges quickly to -20 °C in
  mid-January (1 December and the end of February stay around -5 °C); May and September stay classic (+22 °C on the last day of May and
  on 1 September). On 1 June the air is already +25 °C and rises smoothly but
  fast to +45 °C by July, peaks at +50 °C in mid-July, returns to +25 °C on
  10 August and to +22 °C by 1 September. Overheating now starts at +25 °C
  (used to be +35 °C): after 15 seconds below 0 °C or at +25 °C and above, the
  player takes 2 damage every 5 seconds; creative mode is immune.
- **Wool armor warmth**: each worn piece always adds warmth (helmet +5 °C,
  chestplate +10 °C, leggings +7 °C, boots +3 °C). A full set gives +25 °C and a
  +5 °C comfort floor, and heating speed scales with the set. Because the bonus
  applies at any air temperature, wool armor heats the player above +25 °C
  outside freezing weather and can cause overheating damage; removing it lets
  the body cool down. Shelter is not implemented.
- **Particles**: rain uses dense multi-layer diagonal streaks with varied
  length, speed and opacity; snow uses layered flakes with sway and brighter
  cores. Density scales with window area and the «Частицы» setting and is
  batched into a few Cairo path fills per frame.
- **Sun shadows** follow the clock: sunrise in the east, arc through the south,
  sunset in the west, higher in summer (≈60° in July) and lower in winter (≈30°
  in January). Shadows fade near the horizon, do not overlap, and disappear at
  night. Shadows repeat the silhouette of their object: a mob casts a
  mob-shaped shadow, a tree casts the shadows of its crown and trunk.
- **Night and campfire light**: morning and evening are twilight, night is the
  darkest part of the day. Lit campfires cut a radius of brightness out of the
  night overlay: the area around a fire is as bright as day and darkness
  smoothly returns with distance (the radius is twice the old glow, with no
  coloured spot over the scene). On the Vulkan path the night overlay and the
  campfire light circles are applied by the fragment shader, so a lit campfire
  adds no Cairo work.

## Saving and Persistence

- **Background writes**: after each change the game queues a snapshot for
  background SQLite saving. Pending snapshots are coalesced; **Сохранить и выйти**
  and closing the window wait for the latest snapshot. On save errors the game
  pauses and offers a retry.
- **Chunk storage**: each 8×8 chunk is stored as four 4×4 subchunk rows; only
  changed rows are written in a transaction. Fields such as entities, hostiles,
  mining, fires, boats, drops, water, shoreline and active snow tracks are split
  by subchunk, ordered by a marker and compressed with zlib.
- **Rust chunks**: active entities/mining/snow tracks live in the engine; when a
  chunk leaves the 5×5 active window it is packed into a compressed cached chunk
  (plus sparse `animals`, `iron_ore`, `tree_colors`, `snow_tracks`). Cached chunks
  are split into subchunk records too, so only changed parts are rewritten.
- **Migrations**: older saves without newer fields are migrated on load
  (off-hand and armor slots, legacy single wool armor, snow layer and tracks);
  legacy `world.json` and `game-state.json` saves are imported into SQLite and
  kept as backups. Snow depth, active tracks and cached tracks are persisted
  with the world.
- **Death**: use **Возродиться** to return near the initial spawn with full
  health and hunger. By default inventory drops at the death location and can be
  collected from the same or an adjacent tile (the whole drop must fit, unique
  tools are not duplicated). **Сохранять инвентарь** disables drops; it can be
  set at creation or changed via **Редактировать** along with the world name.

## Rendering and Performance

- **Vulkan path** (Linux/BSD with GTK+Cairo when Vulkan is available): ground
  texture, water/shore/ice cells and alpha-blended sprites are submitted as
  instanced quads, rendered offscreen and blitted once with Cairo. Rain and snow
  particles and falling leaves are GPU instances, night darkness and campfire
  light circles are uniforms of the same shader, so snowfall and lit campfires
  do not change frame cost. Atlas UVs and the static ground layer are cached,
  frame memory is reused, and the snow layer is cached per state/viewport
  between frames.
- **Fallback path**: Cairo/Glimmer rendering on macOS/Windows or without Vulkan;
  gameplay is identical.
- **Culling**: Rust returns conservatively visible entity/drop indices; on
  GTK/Cairo platforms a second pass skips objects fully covered by opaque sprite
  pixels (PNG alpha coverage cached, draw order and animations considered, player
  always retained). Only drawing is filtered.
- **Measured performance**: CPU action throughput ≈5× the original baseline
  (`bin/bench-cpu`); GPU frame cost ≈2.5× faster than the old Cairo sprite path
  (`bin/bench-frame`; Vulkan 0.77 ms + 1.00 ms blit vs 2.48 ms Cairo on the
  reference machine).
- **Statistics**: the FPS counter is always shown in the top-left corner and displays a single FPS number — the real render frame rate (game logic still ticks at 30 Hz).
- **Animation/refresh**: game logic ticks at 30 Hz, while in a world the
  picture is redrawn as fast as the frame cost allows — the top-left FPS counter is
  the real render rate, so optimizations are visible there; static or paused
  screens are not redrawn continuously; weather and leaves refresh at up to
  15 Hz; the snow layer with tracks is vectorized with Numo::NArray when the gem
  is installed (`SURVIVE_NO_NUMO=1` disables it). JIT compilation is enabled
  lazily after a world opens (disable with `SURVIVE_JIT=0`).
- **Resources**: generated trees, ground textures and Cairo surfaces are
  released when leaving a world; spawned sound processes are detached and
  stopped when the game exits.

## Settings and Localization

The settings window (`lib/settings_window.rb`) has General, Graphics, Audio,
Controls, Language and Accessibility sections. Values are stored by
`lib/settings_manager.rb` in `$XDG_CONFIG_HOME/survive/settings.json` (or the
platform config directory) and applied immediately: fullscreen, tooltips,
pause-on-focus-loss, render distance, particles («Минимум»/«Уменьшено»/«Все»),
smooth lighting, master/music/ambience volumes, sensitivity, invert mouse,
auto-jump, subtitles, high contrast, screen shake and language.

- **41 languages** are supported, each in `locales/*-language.json`; names are
  always shown in their own spelling.
- Russian is the default interface language; the game never switches to Spanish
  or another language on its own.
- Locale files contain only native translations. On load, missing keys fall back
  to the Russian source dictionary (English has its own complete dictionary), so
  English never leaks into other languages. `ruby bin/check-locales` validates
  the files.
- Sound effects and ambient loops are played via `lib/sound_player.rb` using the
  platform audio backend.

## Platform Support

`lib/platform.rb` isolates OS detection, native library lookup (`.so`/`.dylib`/
`.dll`, Homebrew paths), config/data/cache directories, executable lookup,
audio backends and engine library naming.

- **Linux/BSD**: GTK/Cairo native drawing path when Cairo is available; Wayland
  desktop entry and `Game.png` window icon are registered automatically.
- **macOS/Windows**: Glimmer/LibUI drawing path. Bundled launchers:
  `bin/run` / `bin/run.bat`, build scripts `bin/build-rust-engine` /
  `bin/build-rust-engine.bat`, packaging `bin/package-release` /
  `bin/package-release.bat`.
- Icons are transparent PNG emoji sprites; native Cairo draws them on GTK,
  other platforms use Glimmer `image` controls.

## Development

### Project Structure

```text
lib/          Ruby game code (session, inventory, rendering, menus, settings)
locales/      JSON localization dictionaries
assets/       sprites, icons, sounds, ground textures
rust_engine/  Rust engine (game logic, chunks, visibility, Vulkan renderer)
bin/          launchers, build/package scripts, benchmarks, sprite builders
test/         Minitest suites (Ruby) and Python navigation tests
```

### Language Boundaries

Each language has one job; game rules never live in the C or Python layers.

| Language | Responsibility | Where |
| --- | --- | --- |
| **Ruby** | Game flow and interface: session state, inventory and items, crafting recipes, menus, settings and localization, save orchestration, input handling, HUD drawing (Cairo/Glimmer), sound playback | `lib/`, `bin/` (Ruby scripts) |
| **Rust** | Game engine: state and rules (`game/mod.rs`), world generation (`game/world.rs`), weather, snow and leaves (`game/weather.rs`), chunk packing (`game/storage.rs`), mob simulation, spawning and sleep fast-forward (`game/ai.rs`), player actions (`game/actions.rs`), engine tests (`game/tests.rs`), Vulkan renderer (`renderer.rs`), visibility culling (`visibility.rs`), Ruby FFI entry points (`lib.rs`) | `rust_engine/src/` |
| **C** | Low-level mob AI only: wander/flee/graze decisions, local Dijkstra navigation and fire avoidance driven by the Python-trained weights, and the stabilisation of that model (light classes, hysteresis). No game rules, no rendering, no simulation loops | `rust_engine/native/mob_ai.c` + `mob_ai.h` |
| **Python** | Offline training only: fits the navigation and fire-avoidance weights and caches them in `$XDG_CACHE_HOME/survive/<model>/model.json`. The shared perceptron, lock, atomic replace and cache invalidation live in `mob_learning.py`; the digest covers the trainer plus that module, so training repeats only when a Python source changes. With a valid cache the Ruby worker installs the weights without starting Python at all (≈0.3 ms instead of spawning the trainer) | `rust_engine/native/mob_learning.py`, `train_navigation.py`, `train_fire_avoidance.py` |

`bin/launcher-windows.c` is the native Windows entry point (`SurviveGame.exe` spawns
`bin\run.bat`); it is packaging infrastructure rather than game logic.

### Build and Test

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

Each `test/*_test.rb` is a standalone Minitest suite. If CRuby was built without
YJIT/RJIT, the JIT helpers fall back to the interpreter and all tests still pass.

### Asset Regeneration

Some sprites can be regenerated from SVG sources:

- `ruby bin/build-animation-frames` — player, animal and shorn `animal_sheared_*`
  sheep frames (requires ImageMagick).
- `ruby bin/build-leaf-sprites` — leaf sprites (ImageMagick).
- `ruby bin/build-season-sprites` — seasonal tree sprites (ChunkyPNG + ImageMagick).
- `ruby bin/build-hostile-sprites` — hostile mob frames (ChunkyPNG).

### Assets and Licenses

Character, animal, object and item sprites are original illustrated 2D artwork.
The ground uses the resized [Aerial Grass Rock](https://polyhaven.com/a/aerial_grass_rock)
texture from Poly Haven ([CC0](https://polyhaven.com/license)).

## Environment Variables

| Variable | Purpose |
| --- | --- |
| `SURVIVE_JIT=0` | Disable lazy YJIT/RJIT enabling |
| `SURVIVE_STARTUP_TIMING=1` | Print Ruby loading / window / first frame timestamps |
| `LIBCLANG_PATH` | Path to LLVM `libclang` when building the engine |
| `RUBY`, `CARGO`, `CC`, `CXX` | Override toolchain binaries in build/launcher scripts |
| `BUNDLE_PATH` | Override the Bundler gem directory |
| `RAYON_NUM_THREADS` | Limit/override Rayon worker threads |
| `WAYLAND_DISPLAY` | Detected on Linux to choose the Wayland window/icon path |
| `GDK_BACKEND` | Under Wayland the game picks X11 (XWayland) to avoid slow rendering with fractional scaling; set `GDK_BACKEND=wayland` to override |
| `SURVIVE_NO_NUMO` | Disable Numo::NArray acceleration of the snow layer (pure Ruby fallback) |
