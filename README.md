# Survive

Desktop game menu built with CRuby and Glimmer DSL for LibUI. Its custom-drawn
interface uses a dark emerald theme, gray buttons, and styled world/settings
panels.

The Rust engine is a Magnus native extension. It owns season/month metadata,
option cycling, duration bounds, and logo image preparation. Rayon generates
the four logo quadrants in separate parallel tasks; the quadrants are cached
under `~/.cache/survive/images` (or `$XDG_CACHE_HOME`) and stitched back into
the original image. The GTK/Cairo renderer displays the cached logo and PNG
emoji assets without Glimmer's slow pixel-by-pixel canvas image path. Build
the extension once after cloning or changing Rust sources:

```sh
bash bin/build-rust-engine
```

The normal launcher does not compile Rust, so opening the app does not incur a
build step. A Rust toolchain and CRuby development headers are required to
build the extension, along with `libclang` for Magnus/rb-sys binding generation.
The build script explicitly selects `/usr/bin/ruby` and checks common LLVM
locations for `libclang`, so another Ruby on `PATH` cannot accidentally build
the extension against an incompatible ABI. If `libclang` is elsewhere, set
`LIBCLANG_PATH` when building; Debian-based systems can install it with the
`libclang-dev` package.

Run the engine tests after building:

```sh
/usr/bin/ruby test/survive_engine_test.rb
/usr/bin/ruby test/worlds_menu_icons_test.rb
PATH="/usr/bin:/bin:$PATH" RUBY=/usr/bin/ruby cargo test --manifest-path rust_engine/Cargo.toml
```

The **Играть** button opens the worlds screen. Season, month, time-of-day,
duration, resource, and gameplay options are interactive. World saving and
generation are implemented through the Rust engine. **Создать мир** builds
eight independent 128×128 chunks in parallel, combines them into a 256×512
preview map, and stores pixel-character and map assets in the world directory.
The world list and game states are stored in SQLite at
`$XDG_DATA_HOME/survive/worlds.sqlite3` (or
`~/.local/share/survive/worlds.sqlite3`); preview assets remain in
`survive/worlds`.
Deleting a world removes its SQLite state and cached subchunks, generated
preview files, then compacts the database. Legacy import markers are retained
to prevent deleted worlds from being reimported. The shared
menu-logo cache is independent of worlds and is retained.

Select a world and press **Играть** to open the initial playable prototype.
Move with WASD or the arrow keys, including diagonally; hold Alt to run.
Left-click a nearby bush once for berries,
a tree five times for wood and an apple, or a stone five times for stone.
A pickaxe selected in the hotbar reduces stone mining to two clicks. Mining
progress is hidden and saved. I gathers the nearest bush or mines the nearest
stone using the same rules; C crafts an axe directly from available resources.
Trees, bushes, stones, animals, and campfires block movement. Peaceful animals move independently once
per second and flee after being attacked; left-click an adjacent animal three
times to obtain raw meat. Animals occasionally stop to graze; being attacked
interrupts grazing. Hunger decreases with actions, and starvation reduces
health.

When a world opens, a background Python 3 process prepares a shared mob
navigation model; Python uses only its standard library and runs at reduced
priority. The trainer generates seeded 5×5 obstacle/terrain maps, labels
actions with least-cost Dijkstra paths and learns a six-weight linear action
ranker using an averaged perceptron. Its JSON weights are cached under
`$XDG_CACHE_HOME/survive/navigation` (or `~/.cache/survive/navigation`).
The directory must be private to the user. An exclusive lock prevents concurrent
trainers; atomic replacement and the SHA-256 of the training script invalidate
stale models. Training happens once per script version, not on each tick.

The Ruby session loads validated data after training without rebuilding the
engine. Rust supplies a 9×9 view of actual active tiles and occupied positions;
C searches reachable cells using Dijkstra, and the learned ranker chooses
between equally costly routes. All current traversable game terrain has equal
cost (water is impassable), though training also includes costly terrain.
Hostiles still attack adjacent players, animals graze, wander and flee, and
Rust rechecks destinations and fleeing direction. Until a model is ready, or
if Python, cache access or validation fails, the original policy remains
active and errors are logged to stderr. The bounded local search can get stuck
behind large obstacles and does not learn from individual games. Python's
vision features are used during training; the live tile view is built by Rust.
See `rust_engine/native/NAVIGATION.md`. To verify training and cache behavior:

```sh
python3 test/mob_navigation_test.py
/usr/bin/ruby test/mob_navigation_worker_test.rb
/usr/bin/ruby test/mob_navigation_integration_test.rb
```

The Rust simulation generates deterministic 8×8 chunks in parallel using
Rayon as the player travels, including in negative coordinates. Already
generated chunks and their changes remain in the world save, so harvested
trees do not reappear after revisiting or restarting. The engine retains a
5×5 active area around the player; other visited chunks are packed as
type-and-local-coordinate records and compressed in the save, including
partial tree harvesting. Older saves migrate when opened. Coordinates are
limited to ±1,000,000,000 tiles. The compressed cache is still held in the
game state and rewritten with it, so long explorations increase save times
and memory usage. Generation currently uses CPU threads, not the GPU. The gameplay map
does not yet match the generated PNG preview.
The view fills the window and follows the player. Press Escape to pause, resume, open control
settings, or return to the worlds list. While paused, game actions do not
advance the simulation. Animals and cooking continue while the inventory is
open, but stop while paused, outside the world, or after the game is closed.

Movement remains tile-based for collision and simulation, but the camera and
character interpolate between tiles; holding a movement key continues walking.
Before sorting world objects for drawing, Ruby sends the current viewport and
interpolated positions to Rust. Rust returns a conservative set of visible
entity and dropped-item indices, including a margin for sprite overhang and
rasterization. On Linux, a second conservative Rust pass can also skip objects
fully covered by later-drawn opaque sprite pixels. It caches PNG alpha coverage,
accounts for sprite filtering, animation and draw order, and retains the player.
Seasonal trees use only their opaque bare-tree layer as an occluder; the full
tree remains the target when testing whether it is hidden. Drops are drawn
after entities and therefore cannot be hidden behind them. Transparent or
uncertain coverage is drawn. Other platforms retain viewport culling only.
Only the draw list is filtered; simulation, interactions and saves remain
unchanged. Weather and terrain retain their existing render paths.
The character, animals, objects and inventory items are original illustrated
2D sprites, not 3D models. The ground uses the resized
[Aerial Grass Rock](https://polyhaven.com/a/aerial_grass_rock) texture from
Poly Haven ([CC0](https://polyhaven.com/license)). On Linux the images use
Cairo via the bundled libui-ng GTK context; non-Linux platforms use a
simplified ground rendering.

New worlds use the chosen seed for deterministic terrain and resource
generation; separate worlds with the same seed have different IDs. World type
changes water generation, and resource and friendly animal settings change
their density. Existing worlds retain their original generation. Creative
mode prevents starvation and drowning and hides health and hunger bars; it
does not yet provide an unlimited-item inventory.

The world clock advances while the world is running, including with inventory
open, and pauses in the pause menu or after death. A game day takes four
minutes; the four day-part settings are relative weights, while season lengths
are measured in game days (30 by default, divided into three months). Day-part
weights blend gradually across the seasons, favouring morning in spring,
day in summer, evening in autumn and night in winter; world settings still
influence the proportions. The clock's coloured sectors reflect those weights.
The
chosen day part starts halfway through that part. The time and season clocks
and calendar are saved with the world. The year starts at zero and advances
on 1 January, including for worlds starting in winter.

The seasonal climate changes foliage, fallen leaves, snow and ice gradually.
Each tree has one persistent autumn foliage color: yellow, orange or red.
New trees receive a stable color derived from the world seed and coordinates;
older saves are assigned colors on loading. Colors are stored with trees in
active and cached chunks and remain unchanged when revisiting or reopening a world.
Precipitation is deterministic per world seed and game day: rain is common in
March and April, and snow falls in December and January but not February.
Snow and ice persist through February and melt in March. Frozen water prevents
drowning and slows walking by 80%; boats retain their normal controls. Air and
player temperatures are identical, varying smoothly from -35 °C in mid-January
to 45 °C in mid-July. Mid-month temperatures match in December/February,
November/March, October/April, September/May and August/June; temperatures
mirror around the January and July peaks rather than being constant all month.
After 15 seconds below 0 °C or above 35 °C, the player
takes two damage every five seconds; exposure is saved and resets in safe
temperatures or on respawn. Creative mode is immune. Clothing and shelter
do not yet affect temperature. On Linux tree foliage layers blend gradually;
on other platforms they switch when the effect reaches half strength. Falling
and ground leaves use original textured sprites, with wind-driven movement and
rotation on Linux. Regenerate those sprites with `ruby bin/build-leaf-sprites`
(requires ImageMagick). Regenerate tree sprites with `ruby bin/build-season-sprites` (requires ChunkyPNG and
ImageMagick). Adventure mode
disables resource gathering and hunting but permits self-defence. Structures
and bonus chests are not implemented.

Zombies, skeletons, spiders and vampires appear at night, pursue the player
and attack at close range. Vampires have the most health and deal the most
damage; zombies and skeletons are the weakest. Left-click an adjacent enemy
to attack, including with an axe or pickaxe. Difficulty changes damage;
peaceful difficulty prevents hostile spawning. Creative players take no
damage. Hostiles disappear at dawn or when sufficiently far away.
The C mob policy chooses attacks or a step toward the player from the
neighbouring passable cells, including diagonal steps and local detours;
Rust checks collisions, damage and the C decision. This is local steering,
not global pathfinding. Each enemy has original 2D directional sprites with
walking, attack, damage and death frames.

The Rust simulation only spawns creatures on fully visible, empty land tiles
in active chunks and at least three tiles from the player. It attempts to add
at most one peaceful animal every ten seconds, with a world-wide limit of
8, 12 or 16 depending on the friendly-mob setting. Hostile settings limit
enemies to 4, 6 or 8 and spawn at most one every 8, 5 or 3 seconds,
respectively. Existing animals in older saves are retained even if their
population exceeds the new limit. Saved enemies and animals are stored in
their SQLite subchunks. The enemy sprites can be regenerated with
`ruby bin/build-hostile-sprites` (requires ChunkyPNG).

The camera keeps the character centered. Health and hunger are shown as bars
and numbers. Hunger decreases by one point per 40 successful actions, including
walking or moving through water; standing still does not consume hunger.
Press E to open the inventory. Left-click to pick up, place,
merge or swap stacks; right-click to pick up half a stack or place one item.
Click once to attach a stack to the cursor and click another slot to place it,
or drag it while holding the left button. The crafting result can be moved
the same way; taking it requires an empty cursor. The bottom row is the hotbar: click
a slot or press 1–9 to select it. Place an item in the off-hand slot for
additional storage; when the selected hotbar item is not food, food in the
off hand can be eaten. Hold right-click on the character for one second to
eat from the selected food stack or off hand. Holding continues eating until
released or full. F consumes the selected hotbar food immediately.
When carrying a stack on the cursor, hold right-click and move across inventory
or crafting slots to place one item in each eligible slot. Recipes can be
shifted within the grid and mirrored horizontally.
Opening the inventory blocks player movement and world interactions, but
does not pause animals or cooking. The inventory, off hand, crafting
grid, selected slot and carried stack are saved with the world.

The recipe book next to the grid shows the available patterns across pages. Clicking a recipe fills
the grid from inventory slots when enough materials and room are available;
any current grid contents are returned to those slots first. Take the result
to craft it. The stone axe recipe uses a 3×3 grid:

```text
stone stone .
wood  wood  .
.     wood  .
```

The stone pickaxe recipe is:

```text
stone stone stone
.     wood  .
.     wood  .
```

Iron-bearing rocks appear in newly generated areas. Mining one gives two stone
and one iron. An iron axe uses the same pattern as the stone axe, replacing
stone with iron; an iron pickaxe uses the stone pickaxe pattern with iron.
Iron pickaxes mine rocks in one hit. Holding an axe or pickaxe also increases
damage against animals. The small FPS counter in the upper-left corner counts
actual rendered game frames using Rust's monotonic clock.
The animation timer runs at up to 30 Hz; static or paused screens are not
redrawn continuously. Rain, snowfall and falling leaves refresh at up to
15 Hz when the world is running. Snowfall ends after January, while settled
snow persists through February and gradually melts in spring.

Each marked cell consumes one item. Only one axe and one pickaxe can be
owned at a time. The 3×3 crafting grid is available directly in the inventory;
there is no separate crafting table or armor yet. The world simulation
remains a prototype, not a full Minecraft-style survival system.

The recipe book also contains planks (one wood yields four planks), a campfire
(three planks and two stones), and a lighter (one plank and one stone).
Select a campfire in the hotbar and right-click a free adjacent tile to place it.
Right-click the campfire with the lighter selected to light it; right-click it
with raw meat selected to start cooking. After five seconds, right-click the
fire to collect the cooked meat, regardless of the selected item. Eat it using
the normal held-food controls. Raw meat restores 8 hunger and cooked meat
restores 25. Fires and their cooking progress are saved with the world.
Meat shown over a fire changes appearance when it is ready. Cooking only
advances while the fire is in an active chunk near the player.

Mob decisions use a small C11 policy module called from Rust; it has no heap,
pointers or mutable global state. Rust validates and applies its decisions.
The C tests use address and undefined-behavior sanitizers, but C and the FFI
boundary do not provide Rust's memory-safety guarantees. The Rust build needs
a C compiler and archiver in addition to the documented Ruby and Rust tools.

Exploration generates shallow rivers and deeper lakes and oceans deterministically
in Rust. Rivers can be crossed on foot; in lakes and oceans the player loses
5 health per second outside a boat. Pausing stops this damage. Existing visited
chunks remain land when an old save is migrated; water appears only in newly
generated chunks.

The recipe book contains an oar (two planks in a vertical line) and a boat
(five planks in a U shape with an oar in the top-left cell). Crafting the boat
consumes that oar: craft another and keep it in the inventory to steer. Select
the boat and right-click adjacent water to place it; right-click it to board.
Use the movement keys on water, and right-click the character to disembark
onto a free adjacent shore. The boat persists in the world. The C module checks
boat movement inputs; Rust validates terrain, collision, state and persistence.

In the pause menu, select a control and press a Latin letter or digit to
rebind it; Escape cancels the selection. If a key is already assigned, the
two assignments are swapped. Arrow keys always remain available for movement.
If a digit is assigned to another action, that binding takes precedence over
the corresponding hotbar shortcut.
Bindings are saved in `$XDG_CONFIG_HOME/survive/controls.json` (or
`~/.config/survive/controls.json`) and apply to all worlds. Game state,
including player, inventory, animals, chunks and campfires, is queued for
background SQLite saving after each change. Pending snapshots can be combined;
**Сохранить и выйти** and closing the window wait for the latest snapshot to
finish. On a save error the game pauses and offers a retry after the underlying
problem is resolved. Pending changes can be lost if the process or computer
stops unexpectedly before the write completes. Each 8×8 game chunk is stored
as four independent 4×4 subchunk rows;
only changed rows are written, together with global player state in one
transaction. This includes unloaded chunks, terrain, mining, animals, boats,
campfires and dropped items. Loading or unloading a chunk may rewrite its
subchunks because the engine uses different active and cached representations.
The background writer still processes complete snapshots in atomic transactions;
it only writes changed rows and coalesces queued updates. The Ruby/Rust interface
also processes a complete snapshot, so simulation and serialization are not
fully incremental. Existing SQLite snapshots are migrated after successful validation.
Player and animal sprites animate walking and other actions; animal positions
are interpolated independently between world ticks. Collision and interaction
rules still use the authoritative grid positions. Animation frames can be
regenerated from the SVG artwork with `ruby bin/build-animation-frames`
(requires ImageMagick).
If saving fails, the window stays open. Older `world.json` and
`game-state.json` saves are imported into SQLite and retained as backups;
subsequent updates are stored only in SQLite. On death, use **Возродиться**
to return to a free, dry position near the initial spawn with full health and
hunger, or save and leave from the death screen. By default, including in
older worlds without this setting, inventory is dropped at the death location:
click the dropped items from the same or an adjacent tile to collect them.
Collection requires room for the entire drop and cannot duplicate unique tools.
Drops persist across saves and further deaths. The **Сохранять инвентарь**
checkbox prevents drops on death; it can be set during world creation or changed,
along with the world name, through **Редактировать** in the world list.
World generation settings cannot be changed after creation.

The settings screen is implemented in `lib/settings_window.rb` as a separate
Ruby component with Minecraft-inspired General, Graphics, Audio, Controls,
Language, and Accessibility sections. Its controls are an interactive UI
scaffold; game-wide settings persistence and applying video/audio/gameplay
options are not connected yet. The Language section opens a scrollable,
single-column language list with a vertical scrollbar; scrolling the mouse
wheel moves the list up or down. It supports 41
languages: Russian, English, Spanish, French, German, Chinese, Italian,
Japanese, Korean, Arabic, Polish, Ukrainian, Belarusian, Portuguese, Romanian,
Hungarian, Swedish, Norwegian, Danish, Finnish, Icelandic, Vietnamese, Thai,
Indonesian, Malay, Filipino, Khmer, Lao, Burmese, Bulgarian, Serbian, Dutch,
Irish, Uzbek, Kyrgyz, Tajik, Turkmen, Armenian, Georgian, Azerbaijani, and
Persian. Language names stay in their own spelling regardless of the selected
interface language. Each language has a JSON file in `locales/`; files load on
demand and are cached in memory. Translations not yet present in a language
file fall back to English. The **Главное меню** button returns to the main
screen without closing the application.

Run from the project directory:

```sh
bash bin/run
```

The launcher uses the system CRuby (`/usr/bin/ruby`, Ruby 3.3) and installs
the Bundler-managed gems in the user's directory
(`~/.local/share/gem/bundle/cruby/3.3.0`). Install dependencies after cloning
or changing the Gemfile with:

```sh
PATH="/usr/bin:/bin:$PATH" BUNDLE_PATH="$HOME/.local/share/gem/bundle/cruby/3.3.0" \
  /usr/bin/bundle3.3 install
```

This project uses Glimmer DSL for LibUI and CRuby; it does not require JRuby or
Java. The interface is drawn on a LibUI canvas to retain its themed appearance
across platforms.

Button and setting icons are transparent PNG emoji sprites. On Linux they are
painted on the GTK/Cairo canvas using native Cairo calls; other platforms use
Glimmer's `image` control (backed by ChunkyPNG).

On Linux, `Game.png` is applied to the GTK window. In Wayland sessions the app
also registers a desktop entry under `$XDG_DATA_HOME/applications` so KDE and
other desktop environments can resolve its taskbar icon.

To print timestamps for Ruby loading, window creation, and the first rendered
frame:

```sh
SURVIVE_STARTUP_TIMING=1 bash bin/run
```
