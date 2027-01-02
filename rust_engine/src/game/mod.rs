use magnus::{Error, Ruby};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::io::{Read, Write};
use std::sync::{OnceLock, RwLock};
use flate2::{Compression, read::ZlibDecoder, write::ZlibEncoder};

const CHUNK: i32 = 8;
const VIEW_RADIUS: i32 = 2;
const COORDINATE_LIMIT: i32 = 1_000_000_000;
const HUNGER_ACTION_INTERVAL: u64 = 40;
const MAX_HOSTILES: usize = 8;
const HOSTILE_SPAWN_INTERVAL: u64 = 5;
// Кэш покинутых чанков ограничен: иначе исследование мира бесконечно растит состояние.
const MAX_CACHED_CHUNKS: usize = 256;
// Снежный покров: накопление во время снегопада и таяние по температуре воздуха.
// Таяние идёт только при положительной температуре и ускоряется с каждым
// градусом тепла: при +10 °C и выше снег тает моментально.
const SNOW_FALL_ACCUMULATION: f32 = 0.003;
const SNOW_MELT_RATE: f32 = 0.0016;
const SNOW_RAIN_MELT_FACTOR: f32 = 1.8;
const SNOW_INSTANT_MELT_TEMPERATURE: i32 = 10;
const SNOW_TRACK_VISIBLE_DEPTH: f32 = 0.12;
const MAX_SNOW_TRACKS: usize = 400;
const SNOW_TRACK_LIFETIME: u64 = 180;
// Остриженная овца отращивает шерсть через минуту игровых тиков (1 тик = 1 секунда).
const WOOL_REGROW_TICKS: u8 = 60;
// Мобы боятся огня: враждебные не входят в радиус страха у горящих костров
// и убегают от игрока с зажжённым факелом; животные тоже обходят костры.
const CAMPFIRE_FEAR_RADIUS: i32 = 4;
const TORCH_FEAR_RADIUS: i32 = 4;
// Снег на кронах деревьев/кустов и опавшие листья (1 игровой день = 240 тиков).
const CANOPY_SNOW_FALL: f32 = 0.012;
const CANOPY_SNOW_MELT: f32 = 0.004;
const TICKS_PER_DAY: u64 = 240;
const FALLEN_LEAF_FRESH_TICKS: u64 = 4 * TICKS_PER_DAY;
const FALLEN_LEAF_WITHERED_TICKS: u64 = 4 * TICKS_PER_DAY;
const MAX_FALLEN_LEAVES: usize = 400;
// Максимум пропускаемых тиков сна (более суток) — защита от мусорного ввода.
const MAX_SLEEP_TICKS: u32 = 100_000;
// Перегрев начинается уже с +25 °C (раньше было +35 °C).
const OVERHEAT_TEMPERATURE: i32 = 25;

#[derive(Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Debug)]
#[serde(rename_all = "lowercase")]
enum HostileKind { Zombie, Skeleton, Spider, Vampire }

impl HostileKind {
    fn health(self) -> u8 {
        match self { Self::Zombie | Self::Skeleton => 3, Self::Spider => 5, Self::Vampire => 9 }
    }
    fn damage(self) -> u32 {
        match self { Self::Zombie | Self::Skeleton => 3, Self::Spider => 5, Self::Vampire => 9 }
    }
}

#[derive(Clone, Serialize, Deserialize)]
struct Hostile {
    id: u64,
    kind: HostileKind,
    x: i32,
    y: i32,
    health: u8,
    // Направление прошлого шага (0 — не двигался): сглаживает уход от огня.
    #[serde(default, skip_serializing_if = "is_zero")]
    last_dir: u8,
}

#[derive(Clone, Deserialize)]
struct SpawnContext {
    night: bool,
    min_x: i32, min_y: i32, max_x: i32, max_y: i32,
    difficulty: Difficulty,
    density: HostileDensity,
}

#[derive(Clone, Deserialize, Default)]
struct ClimateContext {
    // Температура тела игрока: по ней определяются переохлаждение и перегрев.
    temperature: i32,
    // Температура воздуха: по ней тает снег (в теле она может быть иной, например у костра).
    #[serde(default)]
    ambient_temperature: i32,
    frozen: bool,
    #[serde(default)]
    snow_target: f32,
    #[serde(default)]
    snowing: bool,
    #[serde(default)]
    snow_clears: bool,
    #[serde(default)]
    rain: bool,
    // Интенсивность листопада 0..1 (сентябрь–ноябрь): рождает опавшие листья.
    #[serde(default)]
    leaf_fall: f32,
}

// Снежный покров хранится в движке: скаляр глубины и следы по клеткам,
// которые при выгрузке чанка уходят в сжатый кэш чанка (как mining/дропы).
#[derive(Clone, Serialize, Deserialize, Default)]
struct SnowState {
    #[serde(default)]
    depth: f32,
}

#[derive(Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Debug)]
struct SnowTrack {
    x: i32,
    y: i32,
    d: u8,
    k: u8,
    t: u64,
    o: u8,
}

// Направления следов: 0 right, 1 left, 2 down, 3 up и диагонали 4..7.
fn snow_direction_code(dx: i32, dy: i32) -> u8 {
    match (dx.signum(), dy.signum()) {
        (1, 0) => 0, (-1, 0) => 1, (0, 1) => 2, (0, -1) => 3,
        (1, 1) => 4, (-1, 1) => 5, (1, -1) => 6, _ => 7,
    }
}

fn record_snow_track(game: &mut Game, x: i32, y: i32, dx: i32, dy: i32, kind: u8) {
    if game.snow.depth < SNOW_TRACK_VISIBLE_DEPTH || water_at(game, x, y) != 0 {
        return;
    }
    if dx == 0 && dy == 0 { return; }
    let time = game.ticks;
    game.snow_tracks.retain(|track| !(track.x == x && track.y == y));
    game.snow_tracks.push(SnowTrack {
        x, y, d: snow_direction_code(dx, dy), k: kind, t: time,
        o: ((x + y).rem_euclid(2)) as u8,
    });
    if game.snow_tracks.len() > MAX_SNOW_TRACKS {
        let excess = game.snow_tracks.len() - MAX_SNOW_TRACKS;
        game.snow_tracks.drain(0..excess);
    }
}

fn prune_snow_tracks(game: &mut Game) {
    if game.snow.depth <= 0.02 {
        game.snow_tracks.clear();
        return;
    }
    let ticks = game.ticks;
    game.snow_tracks.retain(|track| ticks.saturating_sub(track.t) <= SNOW_TRACK_LIFETIME);
    if game.snow_tracks.len() > MAX_SNOW_TRACKS {
        let excess = game.snow_tracks.len() - MAX_SNOW_TRACKS;
        game.snow_tracks.drain(0..excess);
    }
}

// Восстановление нескольких чанков из кэша может принести больше следов (или
// опавших листьев), чем допустимо держать активными. Раньше проверка состояния
// отклоняла такие сохранения («invalid snow state»), и игра переставала
// принимать любые действия. Оставляем самые свежие записи.
fn cap_snow_tracks(game: &mut Game) {
    if game.snow_tracks.len() <= MAX_SNOW_TRACKS {
        return;
    }
    game.snow_tracks.sort_by_key(|track| track.t);
    let excess = game.snow_tracks.len() - MAX_SNOW_TRACKS;
    game.snow_tracks.drain(0..excess);
}

fn cap_fallen_leaves(game: &mut Game) {
    if game.fallen_leaves.len() <= MAX_FALLEN_LEAVES {
        return;
    }
    game.fallen_leaves.sort_by_key(|leaf| leaf.born);
    let excess = game.fallen_leaves.len() - MAX_FALLEN_LEAVES;
    game.fallen_leaves.drain(0..excess);
}

fn update_snow_depth(game: &mut Game, climate: &ClimateContext) -> Result<(), String> {
    if !climate.snow_target.is_finite() || !(0.0..=1.0).contains(&climate.snow_target) {
        return Err("invalid snow target".into());
    }
    let ambient = climate.ambient_temperature;
    game.snow.depth = if climate.snow_clears || ambient >= SNOW_INSTANT_MELT_TEMPERATURE {
        0.0
    } else if ambient > 0 {
        // Чем выше положительная температура, тем быстрее тает снег;
        // дождь ускоряет таяние ещё сильнее.
        let factor = if climate.rain { SNOW_RAIN_MELT_FACTOR } else { 1.0 };
        let melted = game.snow.depth - SNOW_MELT_RATE * ambient as f32 * factor;
        melted.max(0.0)
    } else if climate.snowing {
        // Без снегопада снег не появляется: покров растёт понемногу
        // только во время снегопада.
        (game.snow.depth + SNOW_FALL_ACCUMULATION).min(1.0)
    } else {
        game.snow.depth
    }
    .clamp(0.0, 1.0);
    Ok(())
}

// Снег на кронах деревьев и кустов: накапливается в снегопад и тает при
// положительной температуре тем быстрее, чем теплее воздух.
fn update_canopy_snow(game: &mut Game, climate: &ClimateContext) {
    let ambient = climate.ambient_temperature;
    for entity in game.entities.iter_mut()
        .filter(|e| matches!(e.kind, EntityKind::Tree | EntityKind::Bush)) {
        entity.snow = if climate.snow_clears || ambient >= SNOW_INSTANT_MELT_TEMPERATURE {
            0.0
        } else if ambient > 0 {
            (entity.snow - CANOPY_SNOW_MELT * ambient as f32).max(0.0)
        } else if climate.snowing {
            (entity.snow + CANOPY_SNOW_FALL).min(1.0)
        } else {
            entity.snow.clamp(0.0, 1.0)
        };
        if !climate.snowing && entity.snow < 0.002 {
            entity.snow = 0.0;
        }
    }
}

// Опавшие листья: во время листопада появляются на земле рядом с деревьями,
// 4 дня остаются свежими, следующие 4 дня лежат жухлыми и исчезают.
fn update_fallen_leaves(game: &mut Game, climate: &ClimateContext) {
    let ticks = game.ticks;
    let lifetime = FALLEN_LEAF_FRESH_TICKS + FALLEN_LEAF_WITHERED_TICKS;
    game.fallen_leaves.retain(|leaf| ticks.saturating_sub(leaf.born) < lifetime);
    if climate.leaf_fall <= 0.0 {
        return;
    }
    let active: HashSet<_> = game.generated_chunks.iter().copied().collect();
    let trees: Vec<Entity> = game.entities.iter()
        .filter(|e| e.kind == EntityKind::Tree && active.contains(&chunk_of(e.x, e.y)))
        .cloned().collect();
    if trees.is_empty() {
        return;
    }
    let chance = (climate.leaf_fall.clamp(0.0, 1.0) * 150.0) as u64;
    let random = noise(game.seed ^ ticks ^ 0x6c65_6166, game.x, game.y);
    if random % 1000 >= chance {
        return;
    }
    let tree = &trees[((random >> 12) as usize) % trees.len()];
    let dx = ((random >> 20) % 3) as i32 - 1;
    let dy = ((random >> 24) % 3) as i32 - 1;
    let (x, y) = (tree.x + dx, tree.y + dy);
    if x.abs_diff(0) > COORDINATE_LIMIT as u32 || y.abs_diff(0) > COORDINATE_LIMIT as u32 ||
        water_at(game, x, y) != 0 || !active.contains(&chunk_of(x, y)) {
        return;
    }
    let color = tree.autumn_color.unwrap_or(AutumnColor::Yellow);
    game.fallen_leaves.retain(|leaf| (leaf.x, leaf.y) != (x, y));
    game.fallen_leaves.push(FallenLeaf { x, y, color, born: ticks });
    if game.fallen_leaves.len() > MAX_FALLEN_LEAVES {
        let excess = game.fallen_leaves.len() - MAX_FALLEN_LEAVES;
        game.fallen_leaves.drain(0..excess);
    }
}

#[derive(Clone, Copy, Deserialize)]
enum Difficulty {
    #[serde(rename = "Мирная")] Peaceful,
    #[serde(rename = "Лёгкая")] Easy,
    #[serde(rename = "Нормальная")] Normal,
    #[serde(rename = "Сложная")] Hard,
}

#[derive(Clone, Copy, Deserialize)]
enum HostileDensity {
    #[serde(rename = "Мало")] Low,
    #[serde(rename = "Обычно")] Normal,
    #[serde(rename = "Много")] High,
}

extern "C" {
    fn survive_mob_decide(dx_player: i32, dy_player: i32, scared: u32, random: u32) -> i32;
    fn survive_mob_graze(scared: u32, random: u32) -> i32;
    fn survive_hostile_decide(dx_player: i32, dy_player: i32, passable: u32, random: u32) -> i32;
    fn survive_hostile_fire_decide(dx: i32, dy: i32, radius: i32, prev_dir: i32,
        passable: u32, weights: *const f64, random: u32) -> i32;
    fn survive_mob_sleep_shift(tiles: *const u8, dx_player: i32, dy_player: i32,
        steps: u32, seed: u32, pursue: u32) -> i32;
    fn survive_navigation_decide(tiles: *const u8, goal_x: i32, goal_y: i32,
        weights: *const f64, passable: u32, random: u32) -> i32;
    fn survive_boat_can_move(dx: i32, dy: i32, has_oar: u32, water: u32, occupied: u32) -> i32;
}

static NAVIGATION_MODEL: OnceLock<RwLock<Option<[f64; 8]>>> = OnceLock::new();
const DEFAULT_NAVIGATION_WEIGHTS: [f64; 8] =
    [5.831189, 4.399809, -0.397546, -0.787944, -0.431677, -13.123958, 0.834763, -0.629557];
const DIRECTIONS: [(i32, i32); 9] = [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1),
    (-1, -1), (1, -1), (-1, 1), (1, 1)];

pub fn set_navigation_model(ruby: &Ruby, json: String) -> Result<(), Error> {
    let invalid = || Error::new(ruby.exception_arg_error(), "invalid navigation model");
    let model = if json.is_empty() {
        None
    } else {
        if json.len() > 1024 { return Err(invalid()); }
        let weights: [f64; 8] = serde_json::from_str(&json).map_err(|_| invalid())?;
        if weights.iter().any(|w| !w.is_finite() || w.abs() > 10000.0) { return Err(invalid()); }
        Some(weights)
    };
    *NAVIGATION_MODEL.get_or_init(|| RwLock::new(None)).write().map_err(|_| invalid())? = model;
    Ok(())
}

fn navigation_model() -> Option<[f64; 8]> {
    *NAVIGATION_MODEL.get_or_init(|| RwLock::new(None)).read().ok()?
}

// Модель избегания огня обучается в rust_engine/native/train_fire_avoidance.py;
// значения ниже — результат её обучения для работы без Python-кэша.
static FIRE_MODEL: OnceLock<RwLock<Option<[f64; 8]>>> = OnceLock::new();
const DEFAULT_FIRE_WEIGHTS: [f64; 8] =
    [4.97494, 1.007917, -0.98881, 0.0, 1.007917, 1.010298, 0.999524, -0.99619];

fn store_fire_model(model: Option<[f64; 8]>) -> Result<(), ()> {
    *FIRE_MODEL.get_or_init(|| RwLock::new(None)).write().map_err(|_| ())? = model;
    Ok(())
}

pub fn set_fire_model(ruby: &Ruby, json: String) -> Result<(), Error> {
    let invalid = || Error::new(ruby.exception_arg_error(), "invalid fire avoidance model");
    let model = if json.is_empty() {
        None
    } else {
        if json.len() > 1024 { return Err(invalid()); }
        let weights: [f64; 8] = serde_json::from_str(&json).map_err(|_| invalid())?;
        if weights.iter().any(|w| !w.is_finite() || w.abs() > 10000.0) { return Err(invalid()); }
        Some(weights)
    };
    store_fire_model(model).map_err(|_| invalid())?;
    Ok(())
}

fn fire_model() -> Option<[f64; 8]> {
    *FIRE_MODEL.get_or_init(|| RwLock::new(None)).read().ok()?
}

// Validate the C movement policy result at the FFI boundary.
// Validate both the displacement and the untrusted result at the FFI boundary.
fn mob_direction(dx: i64, dy: i64, scared: u32, random: u32) -> Option<(i32, i32)> {
    let dx = i32::try_from(dx).ok()?;
    let dy = i32::try_from(dy).ok()?;
    if scared > 5 { return None; }
    let decision = unsafe { survive_mob_decide(dx, dy, scared, random) };
    match decision {
        0 => Some((0, 0)), 1 => Some((-1, 0)), 2 => Some((1, 0)),
        3 => Some((0, -1)), 4 => Some((0, 1)),
        5 => Some((-1, -1)), 6 => Some((1, -1)),
        7 => Some((-1, 1)), 8 => Some((1, 1)), _ => None,
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
enum EntityKind {
    Tree,
    Bush,
    Stone,
    Animal,
    #[serde(rename = "iron_ore")]
    IronOre,
    #[serde(rename = "coal_ore")]
    CoalOre,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
enum AutumnColor { Yellow, Orange, Red }

#[derive(Clone, Serialize, Deserialize)]
struct Entity {
    kind: EntityKind,
    x: i32,
    y: i32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    autumn_color: Option<AutumnColor>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    id: Option<u64>,
    #[serde(default = "full_animal_health", skip_serializing_if = "is_full_animal_health")]
    health: u8,
    #[serde(default, skip_serializing_if = "is_zero")]
    scared: u8,
    #[serde(default, skip_serializing_if = "is_false")]
    grazing: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    wander: Option<(i32, i32)>,
    #[serde(default, skip_serializing_if = "is_zero")]
    wander_ticks: u8,
    #[serde(default, skip_serializing_if = "is_false")]
    sheared: bool,
    #[serde(default, skip_serializing_if = "is_zero")]
    sheared_ticks: u8,
    // Корова — то же дружелюбное животное с тем же ИИ, что и овца.
    #[serde(default, skip_serializing_if = "is_false")]
    cow: bool,
    // Снег на кроне (0..1) — только у деревьев и кустов.
    #[serde(default, skip_serializing_if = "is_zero_f32")]
    snow: f32,
}

fn full_animal_health() -> u8 { 3 }
fn is_full_animal_health(health: &u8) -> bool { *health == 3 }
fn is_zero(value: &u8) -> bool { *value == 0 }
fn is_false(value: &bool) -> bool { !value }
fn is_zero_f32(value: &f32) -> bool { *value == 0.0 }

impl Entity {
    fn new(kind: EntityKind, x: i32, y: i32) -> Self {
        Self { kind, x, y, autumn_color: None, id: None, health: 3, scared: 0, grazing: false,
               wander: None, wander_ticks: 0, sheared: false, sheared_ticks: 0, cow: false, snow: 0.0 }
    }
}

// Опавший лист на земле: свежий жёлтый/оранжевый/красный, через 4 дня
// становится жухлым коричневым и ещё через 4 дня исчезает.
#[derive(Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Debug)]
struct FallenLeaf {
    x: i32,
    y: i32,
    color: AutumnColor,
    born: u64,
}

#[derive(Clone, Default, Serialize, Deserialize)]
struct Inventory {
    wood: u32,
    stone: u32,
    apples: u32,
    berries: u32,
    axe: u32,
    #[serde(default)]
    pickaxe: u32,
    #[serde(default)]
    planks: u32,
    #[serde(default)]
    campfire: u32,
    #[serde(default)]
    lighter: u32,
    #[serde(default)]
    raw_meat: u32,
    #[serde(default)]
    cooked_meat: u32,
    #[serde(default)]
    oar: u32,
    #[serde(default)]
    boat: u32,
    #[serde(default)]
    iron: u32,
    #[serde(default)]
    iron_axe: u32,
    #[serde(default)]
    iron_pickaxe: u32,
    #[serde(default)]
    chest: u32,
    #[serde(default)]
    shears: u32,
    #[serde(default)]
    wool: u32,
    #[serde(default)]
    wool_helmet: u32,
    #[serde(default)]
    wool_chestplate: u32,
    #[serde(default)]
    wool_leggings: u32,
    #[serde(default)]
    wool_boots: u32,
    #[serde(default)]
    coal: u32,
    #[serde(default)]
    torch: u32,
    #[serde(default)]
    tent: u32,
    #[serde(default)]
    bucket: u32,
    #[serde(default)]
    milk_bucket: u32,
    #[serde(default)]
    leather: u32,
    #[serde(default)]
    bag: u32,
}

#[derive(Clone, Serialize, Deserialize)]
struct Game {
    version: u8,
    seed: u64,
    x: i32,
    y: i32,
    health: u32,
    hunger: u32,
    turn: u64,
    inventory: Inventory,
    entities: Vec<Entity>,
    message: String,
    #[serde(default)]
    generated_chunks: Vec<(i32, i32)>,
    #[serde(default)]
    mining: Vec<MiningProgress>,
    #[serde(default)]
    cached_chunks: Vec<CachedChunk>,
    #[serde(default, rename = "fires")]
    campfires: Vec<Campfire>,
    #[serde(default)]
    chests: Vec<Chest>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    tents: Vec<Tent>,
    #[serde(default, skip_serializing_if = "is_false")]
    in_tent: bool,
    #[serde(default, skip_serializing)]
    sleep_ticks: u32,
    #[serde(default)]
    ticks: u64,
    #[serde(default = "first_animal_id")]
    next_animal_id: u64,
    #[serde(default)]
    legacy_land: Option<Vec<(i32, i32)>>,
    #[serde(default)]
    water: Vec<(i32, i32, u8)>,
    #[serde(default)]
    shoreline: Vec<(i32, i32, u8, u16)>,
    #[serde(default)]
    legacy_water: Option<Vec<(i32, i32)>>,
    #[serde(default)]
    boats: Vec<Boat>,
    #[serde(default)]
    in_boat: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    world_rules: Option<WorldRules>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    hostiles: Vec<Hostile>,
    #[serde(default = "first_animal_id", skip_serializing_if = "is_first_id")]
    next_hostile_id: u64,
    #[serde(default, skip_serializing)]
    spawn_context: Option<SpawnContext>,
    #[serde(default, skip_serializing)]
    climate_context: Option<ClimateContext>,
    #[serde(default, skip_serializing_if = "is_zero_u16")]
    climate_exposure: u16,
    #[serde(default)]
    snow: SnowState,
    #[serde(default)]
    snow_tracks: Vec<SnowTrack>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    fallen_leaves: Vec<FallenLeaf>,
    // Игрок держит зажжённый факел (передаётся Ruby на каждом действии,
    // не сохраняется): его огонь отпугивает враждебных мобов.
    #[serde(default, skip_serializing)]
    player_torch: bool,
}

fn is_first_id(id: &u64) -> bool { *id == 1 }
fn is_zero_u16(value: &u16) -> bool { *value == 0 }

#[derive(Clone, Serialize, Deserialize)]
struct WorldRules {
    game_mode: String,
    world_type: String,
    tree_resources: String,
    food_resources: String,
    mineral_resources: String,
    friendly_mobs: String,
}

impl WorldRules {
    fn validate(&self) -> Result<(), String> {
        if !["Выживание", "Творческий", "Приключение"].contains(&self.game_mode.as_str()) ||
            !["Обычный", "Плоский", "Большие биомы", "Усиленный"].contains(&self.world_type.as_str()) ||
            [&self.tree_resources, &self.food_resources, &self.mineral_resources, &self.friendly_mobs]
                .iter().any(|v| !["Мало", "Обычно", "Много"].contains(&v.as_str())) {
            return Err("invalid world generation settings".into());
        }
        Ok(())
    }
}

#[derive(Clone, Serialize, Deserialize)]
struct Boat {
    x: i32,
    y: i32,
}

#[derive(Clone, Serialize, Deserialize)]
struct AnimalState {
    id: u64,
    health: u8,
    scared: u8,
    #[serde(default, skip_serializing_if = "is_false")]
    grazing: bool,
    #[serde(default, skip_serializing_if = "is_false")]
    sheared: bool,
    #[serde(default, skip_serializing_if = "is_zero")]
    sheared_ticks: u8,
    #[serde(default, skip_serializing_if = "is_false")]
    cow: bool,
}

fn first_animal_id() -> u64 { 1 }

#[derive(Clone, Serialize, Deserialize)]
struct Campfire {
    x: i32,
    y: i32,
    lit: bool,
    // None=empty, Some(1..=5)=seconds remaining, Some(0)=ready.
    cooking: Option<u8>,
}

#[derive(Clone, Serialize, Deserialize)]
struct Chest {
    x: i32,
    y: i32,
    #[serde(default)]
    items: BTreeMap<String, u32>,
}

#[derive(Clone, Serialize, Deserialize)]
struct Tent {
    x: i32,
    y: i32,
    #[serde(default, skip_serializing_if = "is_false")]
    occupied: bool,
}

fn valid_chest_item(item: &str) -> bool {
    matches!(item, "wood" | "stone" | "apples" | "berries" | "axe" | "pickaxe" |
        "planks" | "campfire" | "lighter" | "raw_meat" | "cooked_meat" | "oar" |
        "boat" | "iron" | "iron_axe" | "iron_pickaxe" | "chest" | "shears" |
        "wool" | "wool_helmet" | "wool_chestplate" | "wool_leggings" | "wool_boots" |
        "coal" | "torch" | "tent" | "bucket" | "milk_bucket" | "leather" | "bag")
}

fn valid_chest_count(item: &str, count: u32) -> bool {
    count > 0 && count <= 1_000_000 &&
        (!matches!(item, "axe" | "pickaxe" | "lighter" | "iron_axe" | "iron_pickaxe" |
            "shears" | "wool_helmet" | "wool_chestplate" | "wool_leggings" |
            "wool_boots" | "bag") || count == 1)
}

#[derive(Clone, Serialize, Deserialize)]
struct MiningProgress {
    x: i32,
    y: i32,
    hits: u8,
}

#[derive(Clone, Serialize, Deserialize)]
struct CachedChunk {
    x: i32,
    y: i32,
    data: String,
    // Same order as animal records in data; absent in legacy saves.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    animals: Vec<AnimalState>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    iron_ore: Vec<u8>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    coal_ore: Vec<u8>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    tree_colors: Vec<(u8, AutumnColor)>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    snow_tracks: Vec<SnowTrack>,
    // Снег на кронах: (локальная клетка, 0..255).
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    canopy_snow: Vec<(u8, u8)>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    fallen_leaves: Vec<FallenLeaf>,
}

fn chunk_of(x: i32, y: i32) -> (i32, i32) {
    (x.div_euclid(CHUNK), y.div_euclid(CHUNK))
}

fn encode_chunk(chunk: (i32, i32), entities: &[Entity], mining: &[MiningProgress],
                snow_tracks: &[SnowTrack], fallen_leaves: &[FallenLeaf]) -> Result<CachedChunk, String> {
    let mut bytes = Vec::new();
    let ordinary = entities.iter().filter(|entity| !matches!(entity.kind, EntityKind::IronOre | EntityKind::CoalOre));
    bytes.extend_from_slice(&(u32::try_from(ordinary.clone().count()).map_err(|_| "too many entities")?).to_le_bytes());
    for entity in ordinary {
        let kind = match entity.kind {
            EntityKind::Tree => 0, EntityKind::Bush => 1, EntityKind::Stone => 2, EntityKind::Animal => 3,
            EntityKind::IronOre | EntityKind::CoalOre => unreachable!(),
        };
        let local = (entity.y.rem_euclid(CHUNK) * CHUNK + entity.x.rem_euclid(CHUNK)) as u8;
        bytes.push((kind << 6) | local);
    }
    bytes.extend_from_slice(&(u32::try_from(mining.len()).map_err(|_| "too many mining records")?).to_le_bytes());
    for progress in mining {
        bytes.push((progress.y.rem_euclid(CHUNK) * CHUNK + progress.x.rem_euclid(CHUNK)) as u8);
        bytes.push(progress.hits);
    }
    let mut encoder = ZlibEncoder::new(Vec::new(), Compression::fast());
    encoder.write_all(&bytes).map_err(|e| format!("chunk compression failed: {e}"))?;
    let compressed = encoder.finish().map_err(|e| format!("chunk compression failed: {e}"))?;
    let data = compressed.iter().map(|b| format!("{b:02x}")).collect();
    let animals = entities.iter().filter(|e| e.kind == EntityKind::Animal).map(|e| {
        Ok(AnimalState { id: e.id.ok_or("animal missing id")?, health: e.health, scared: e.scared,
                         grazing: e.grazing, sheared: e.sheared, sheared_ticks: e.sheared_ticks, cow: e.cow })
    }).collect::<Result<Vec<_>, &str>>().map_err(str::to_string)?;
    let iron_ore = entities.iter().filter(|e| e.kind == EntityKind::IronOre)
        .map(|e| (e.y.rem_euclid(CHUNK) * CHUNK + e.x.rem_euclid(CHUNK)) as u8).collect();
    let coal_ore = entities.iter().filter(|e| e.kind == EntityKind::CoalOre)
        .map(|e| (e.y.rem_euclid(CHUNK) * CHUNK + e.x.rem_euclid(CHUNK)) as u8).collect();
    let tree_colors = entities.iter().filter(|e| e.kind == EntityKind::Tree).filter_map(|e|
        e.autumn_color.map(|color| ((e.y.rem_euclid(CHUNK) * CHUNK + e.x.rem_euclid(CHUNK)) as u8, color))).collect();
    let snow_tracks = snow_tracks.iter().filter(|track| chunk_of(track.x, track.y) == chunk)
        .copied().collect();
    let canopy_snow = entities.iter()
        .filter(|e| matches!(e.kind, EntityKind::Tree | EntityKind::Bush) && e.snow > 0.0)
        .map(|e| ((e.y.rem_euclid(CHUNK) * CHUNK + e.x.rem_euclid(CHUNK)) as u8,
                  (e.snow.clamp(0.0, 1.0) * 255.0).round() as u8))
        .collect();
    let fallen_leaves = fallen_leaves.iter().filter(|leaf| chunk_of(leaf.x, leaf.y) == chunk)
        .copied().collect();
    Ok(CachedChunk { x: chunk.0, y: chunk.1, data, animals, iron_ore, coal_ore, tree_colors,
                     snow_tracks, canopy_snow, fallen_leaves })
}

fn decode_chunk(chunk: &CachedChunk) -> Result<(Vec<Entity>, Vec<MiningProgress>, Vec<SnowTrack>, Vec<FallenLeaf>), String> {
    if chunk.data.len() % 2 != 0 || chunk.data.len() > 2_000_000 {
        return Err("invalid cached chunk encoding".into());
    }
    let compressed: Vec<u8> = chunk.data.as_bytes().chunks_exact(2).map(|pair| {
        let digit = |b: u8| (b as char).to_digit(16).ok_or("invalid cached chunk encoding");
        Ok((digit(pair[0])? * 16 + digit(pair[1])?) as u8)
    }).collect::<Result<_, &str>>().map_err(str::to_string)?;
    let mut bytes = Vec::new();
    ZlibDecoder::new(compressed.as_slice()).take(1_000_001).read_to_end(&mut bytes)
        .map_err(|e| format!("chunk decompression failed: {e}"))?;
    if bytes.len() > 1_000_000 || bytes.len() < 8 {
        return Err("invalid cached chunk size".into());
    }
    let count = u32::from_le_bytes(bytes[..4].try_into().unwrap()) as usize;
    let end = 4usize.checked_add(count).filter(|&n| n + 4 <= bytes.len()).ok_or("invalid cached entity count")?;
    let mut entities = Vec::with_capacity(count);
    // Дедубликация по координатам: одна клетка чанка — не больше одной записи,
    // поэтому записи data, iron_ore и coal_ore делят общее множество позиций.
    let mut seen_positions = HashSet::new();
    for &record in &bytes[4..end] {
        let kind = [EntityKind::Tree, EntityKind::Bush, EntityKind::Stone, EntityKind::Animal][(record >> 6) as usize];
        let position = record & 63;
        if !seen_positions.insert(position) { return Err("duplicate cached entity position".into()); }
        let local = i32::from(position);
        entities.push(Entity::new(kind, chunk.x * CHUNK + local % CHUNK, chunk.y * CHUNK + local / CHUNK));
    }
    for &local in &chunk.iron_ore {
        if local >= 64 { return Err("invalid cached iron ore position".into()); }
        if !seen_positions.insert(local) { return Err("duplicate cached entity position".into()); }
        entities.push(Entity::new(EntityKind::IronOre, chunk.x * CHUNK + i32::from(local % 8),
                                  chunk.y * CHUNK + i32::from(local / 8)));
    }
    for &local in &chunk.coal_ore {
        if local >= 64 { return Err("invalid cached coal ore position".into()); }
        if !seen_positions.insert(local) { return Err("duplicate cached entity position".into()); }
        entities.push(Entity::new(EntityKind::CoalOre, chunk.x * CHUNK + i32::from(local % 8),
                                  chunk.y * CHUNK + i32::from(local / 8)));
    }
    let mut colored = HashSet::new();
    for &(local, color) in &chunk.tree_colors {
        if local >= 64 || !colored.insert(local) { return Err("invalid cached tree color position".into()); }
        let x = chunk.x * CHUNK + i32::from(local % 8);
        let y = chunk.y * CHUNK + i32::from(local / 8);
        let tree = entities.iter_mut().find(|e| e.kind == EntityKind::Tree && e.x == x && e.y == y)
            .ok_or("cached tree color has no tree")?;
        tree.autumn_color = Some(color);
    }
    let mut snowy = HashSet::new();
    for &(local, amount) in &chunk.canopy_snow {
        if local >= 64 || !snowy.insert(local) { return Err("invalid cached canopy snow position".into()); }
        let x = chunk.x * CHUNK + i32::from(local % 8);
        let y = chunk.y * CHUNK + i32::from(local / 8);
        let target = entities.iter_mut()
            .find(|e| matches!(e.kind, EntityKind::Tree | EntityKind::Bush) && e.x == x && e.y == y)
            .ok_or("cached canopy snow has no tree or bush")?;
        target.snow = f32::from(amount) / 255.0;
    }
    let count_animals = entities.iter().filter(|e| e.kind == EntityKind::Animal).count();
    if !chunk.animals.is_empty() && count_animals != chunk.animals.len() {
        return Err("invalid cached animal count".into());
    }
    for (entity, state) in entities.iter_mut().filter(|e| e.kind == EntityKind::Animal).zip(&chunk.animals) {
        if state.id == 0 || !(1..=3).contains(&state.health) || state.scared > 5 ||
            state.sheared_ticks > WOOL_REGROW_TICKS || (state.cow && state.sheared) {
            return Err("invalid cached animal state".into());
        }
        entity.cow = state.cow;
        entity.id = Some(state.id);
        entity.health = state.health;
        entity.scared = state.scared;
        entity.grazing = state.grazing;
        entity.sheared = state.sheared;
        // Старые сохранения могли хранить sheared без таймера отрастания.
        entity.sheared_ticks = if state.sheared {
            if state.sheared_ticks == 0 { WOOL_REGROW_TICKS } else { state.sheared_ticks }
        } else { 0 };
    }
    let mining_count = u32::from_le_bytes(bytes[end..end + 4].try_into().unwrap()) as usize;
    if end + 4 + mining_count * 2 != bytes.len() {
        return Err("invalid cached mining count".into());
    }
    let mut mining = Vec::with_capacity(mining_count);
    let mut mined_positions = HashSet::with_capacity(mining_count);
    for pair in bytes[end + 4..].chunks_exact(2) {
        if pair[0] >= 64 || !(1..=4).contains(&pair[1]) {
            return Err("invalid cached mining record".into());
        }
        if !mined_positions.insert(pair[0]) { return Err("duplicate cached mining position".into()); }
        let local = i32::from(pair[0]);
        let x = chunk.x * CHUNK + local % CHUNK;
        let y = chunk.y * CHUNK + local / CHUNK;
        if !entities.iter().any(|e| matches!(e.kind, EntityKind::Tree | EntityKind::Stone | EntityKind::IronOre | EntityKind::CoalOre) && e.x == x && e.y == y) {
            return Err("cached mining record has no mineable entity".into());
        }
        mining.push(MiningProgress { x, y, hits: pair[1] });
    }
    let mut track_positions = HashSet::new();
    for track in &chunk.snow_tracks {
        if track.d > 7 || track.k > 1 || track.o > 1 || chunk_of(track.x, track.y) != (chunk.x, chunk.y) ||
            !track_positions.insert((track.x, track.y)) {
            return Err("invalid cached snow track".into());
        }
    }
    let mut leaf_positions = HashSet::new();
    for leaf in &chunk.fallen_leaves {
        if leaf.x.abs_diff(0) > COORDINATE_LIMIT as u32 + 32 ||
            leaf.y.abs_diff(0) > COORDINATE_LIMIT as u32 + 32 ||
            chunk_of(leaf.x, leaf.y) != (chunk.x, chunk.y) || !leaf_positions.insert((leaf.x, leaf.y)) {
            return Err("invalid cached fallen leaf".into());
        }
    }
    Ok((entities, mining, chunk.snow_tracks.clone(), chunk.fallen_leaves.clone()))
}

fn noise(seed: u64, x: i32, y: i32) -> u64 {
    let mut n = seed ^ (x as u64).wrapping_mul(0x9e3779b97f4a7c15)
        ^ (y as u64).wrapping_mul(0xbf58476d1ce4e5b9);
    n ^= n >> 30;
    n = n.wrapping_mul(0xbf58476d1ce4e5b9);
    n ^= n >> 27;
    n = n.wrapping_mul(0x94d049bb133111eb);
    n ^ (n >> 31)
}

fn assign_tree_colors(game: &mut Game) {
    for tree in game.entities.iter_mut().filter(|e| e.kind == EntityKind::Tree && e.autumn_color.is_none()) {
        tree.autumn_color = Some(match noise(game.seed ^ 0x746e_635f_6175_7475, tree.x, tree.y) % 3 {
            0 => AutumnColor::Yellow, 1 => AutumnColor::Orange, _ => AutumnColor::Red,
        });
    }
}

// Classification is coordinate based: independent chunk workers agree at borders.
// 0=land, 1=shallow river, 2=lake, 3=ocean.
fn legacy_terrain(seed: u64, x: i32, y: i32) -> u8 {
    if (x - 16).abs() <= 20 && (y - 8).abs() <= 20 { return 0; }
    let ocean_x = x.div_euclid(384);
    let ocean_y = y.div_euclid(384);
    for cy in ocean_y - 1..=ocean_y + 1 {
        for cx in ocean_x - 1..=ocean_x + 1 {
            let n = noise(seed ^ 0x7cea, cx, cy);
            if n % 5 == 0 {
                let center_x = i64::from(cx) * 384 + 192 + ((n >> 8) % 65) as i64 - 32;
                let center_y = i64::from(cy) * 384 + 192 + ((n >> 16) % 65) as i64 - 32;
                let dx = i64::from(x) - center_x;
                let dy = i64::from(y) - center_y;
                if dx * dx + dy * dy < 150 * 150 { return 3; }
            }
        }
    }
    let lx = x.div_euclid(128);
    let ly = y.div_euclid(128);
    for cy in ly - 1..=ly + 1 {
        for cx in lx - 1..=lx + 1 {
            let n = noise(seed ^ 0x1a4e, cx, cy);
            if n % 3 == 0 {
                let center_x = i64::from(cx) * 128 + 64 + ((n >> 8) % 41) as i64 - 20;
                let center_y = i64::from(cy) * 128 + 64 + ((n >> 16) % 41) as i64 - 20;
                let dx = i64::from(x) - center_x;
                let dy = i64::from(y) - center_y;
                if dx * dx * 4 + dy * dy * 9 < 48 * 48 { return 2; }
            }
        }
    }
    let bend = ((i64::from(x).div_euclid(96) % 4) - 2) * 3;
    let river_line = i64::from(y) - i64::from(x).div_euclid(4) - bend;
    if (river_line + (seed % 113) as i64).rem_euclid(160) < 6 { 1 } else { 0 }
}

fn terrain(seed: u64, x: i32, y: i32) -> u8 {
    let old = legacy_terrain(seed, x, y);
    if old >= 2 { return old; }
    if (x - 16).abs() <= 20 && (y - 8).abs() <= 20 { return 0; }
    let bend = (f64::from(x) / 90.0).sin() * 9.0 + (f64::from(x) / 37.0).sin() * 2.0;
    let line = (f64::from(y) - f64::from(x) / 4.0 - bend + (seed % 113) as f64)
        .rem_euclid(160.0);
    if line < 6.0 { 1 } else { 0 }
}

fn water_at(game: &Game, x: i32, y: i32) -> u8 {
    let chunk = chunk_of(x, y);
    if game.legacy_land.as_ref().is_some_and(|land| land.contains(&chunk)) {
        0
    } else if game.legacy_water.as_ref().is_some_and(|water| water.contains(&chunk)) {
        legacy_terrain(game.seed, x, y)
    } else {
        configured_terrain(game.seed, x, y, game.world_rules.as_ref())
    }
}

fn configured_terrain(seed: u64, x: i32, y: i32, rules: Option<&WorldRules>) -> u8 {
    match rules.map(|r| r.world_type.as_str()) {
        Some("Плоский") => 0,
        // Большие биомы: обычный рельеф, увеличенный в 2 раза.
        Some("Большие биомы") => terrain(seed, 16 + (x - 16).div_euclid(2), 8 + (y - 8).div_euclid(2)),
        _ => terrain(seed, x, y),
    }
}

fn generated_entity(seed: u64, x: i32, y: i32, rules: Option<&WorldRules>) -> Option<EntityKind> {
    // Плоский мир: без деревьев, кустов, камней и руд (животные спавнятся отдельно).
    if rules.is_some_and(|r| r.world_type == "Плоский") {
        return None;
    }
    let amplified = rules.is_some_and(|r| r.world_type == "Усиленный");
    // Усиленный мир: биомы гуще — вероятность ресурсов и существ выше в 1.5 раза.
    let roll = noise(seed, x, y) % 100;
    let roll = if amplified { roll * 2 / 3 } else { roll };
    let kind = match roll {
        0..=7 => EntityKind::Tree, 8..=12 => EntityKind::Bush, 13..=16 => EntityKind::Stone,
        17..=18 => EntityKind::Animal, 19..=20 => EntityKind::IronOre, 21..=22 => EntityKind::CoalOre,
        _ => {
            let rules = rules?;
            let extra = noise(seed ^ 0x4ab7, x, y) % 100;
            let extra = if amplified { extra * 2 / 3 } else { extra };
            match extra {
                0..=3 if rules.tree_resources == "Много" => EntityKind::Tree,
                4..=6 if rules.food_resources == "Много" => EntityKind::Bush,
                7..=8 if rules.mineral_resources == "Много" => EntityKind::Stone,
                9 if rules.mineral_resources == "Много" => EntityKind::IronOre,
                10 if rules.friendly_mobs == "Много" => EntityKind::Animal,
                11 if rules.mineral_resources == "Много" => EntityKind::CoalOre,
                _ => return None,
            }
        }
    };
    if let Some(rules) = rules {
        let level = match kind {
            EntityKind::Tree => &rules.tree_resources, EntityKind::Bush => &rules.food_resources,
            EntityKind::Stone | EntityKind::IronOre | EntityKind::CoalOre => &rules.mineral_resources,
            EntityKind::Animal => &rules.friendly_mobs,
        };
        if level == "Мало" && noise(seed ^ 0x9182, x, y) % 2 == 0 { return None; }
    }
    Some(kind)
}

fn initial_game(seed: u64) -> Result<Game, String> {
    initial_game_with_rules(seed, None)
}

fn initial_game_with_rules(seed: u64, rules: Option<WorldRules>) -> Result<Game, String> {
    // Each chunk owns an exclusive 8x8 rectangle; workers never mutate shared tiles.
    let chunks: Vec<Vec<Entity>> = (0..8)
        .into_par_iter()
        .map(|index| {
            let origin_x = (index % 4) * CHUNK;
            let origin_y = (index / 4) * CHUNK;
            let mut entities = Vec::new();
            for y in origin_y..origin_y + CHUNK {
                for x in origin_x..origin_x + CHUNK {
                    if (x - 16).abs() <= 1 && (y - 8).abs() <= 1 {
                        continue;
                    }
                    let Some(kind) = generated_entity(seed, x, y, rules.as_ref()) else { continue };
                    if kind == EntityKind::Animal { continue; }
                    entities.push(Entity::new(kind, x, y));
                }
            }
            entities
        })
        .collect();
    let mut game = Game {
        version: 1,
        seed,
        x: 16,
        y: 8,
        health: 100,
        hunger: 100,
        turn: 0,
        inventory: Inventory::default(),
        entities: chunks.into_iter().flatten().collect(),
        message: String::new(),
        generated_chunks: (0..8).map(|index| (index % 4, index / 4)).collect(),
        mining: Vec::new(),
        cached_chunks: Vec::new(),
        campfires: Vec::new(),
        chests: Vec::new(),
        tents: Vec::new(),
        in_tent: false,
        sleep_ticks: 0,
        ticks: 0,
        next_animal_id: 1,
        legacy_land: Some((0..8).map(|index| (index % 4, index / 4)).collect()),
        water: Vec::new(),
        shoreline: Vec::new(),
        legacy_water: Some(Vec::new()),
        boats: Vec::new(),
        in_boat: false,
        world_rules: rules,
        hostiles: Vec::new(),
        next_hostile_id: 1,
        spawn_context: None,
        climate_context: None,
        climate_exposure: 0,
        snow: SnowState::default(),
        snow_tracks: Vec::new(),
        fallen_leaves: Vec::new(),
        player_torch: false,
    };
    generate_nearby(&mut game)?;
    Ok(game)
}

fn migrate_terrain(game: &mut Game) {
    if game.version == 1 && game.generated_chunks.is_empty() {
        game.generated_chunks = (0..8).map(|index| (index % 4, index / 4)).collect();
    }
    if game.legacy_land.is_none() {
        game.legacy_land = Some(game.generated_chunks.iter().copied()
            .chain(game.cached_chunks.iter().map(|chunk| (chunk.x, chunk.y))).collect());
    }
    if game.legacy_water.is_none() {
        let land = game.legacy_land.as_ref().unwrap();
        game.legacy_water = Some(game.generated_chunks.iter().copied()
            .chain(game.cached_chunks.iter().map(|chunk| (chunk.x, chunk.y)))
            .filter(|chunk| !land.contains(chunk)).collect());
    }
}

// --- Геометрия коллизий ---
// Коллизия привязана к геометрии спрайтов (те же прямоугольники в долях
// тайла, что при отрисовке), а не ко всему квадрату тайла. Движение игрока
// и лодки проверяется пересечением формы игрока со swept-траекторией и
// формами препятствий.
#[derive(Clone, Copy)]
struct CollisionBox {
    x: f64,
    y: f64,
    width: f64,
    height: f64,
}

impl CollisionBox {
    fn from_tile(origin_x: i32, origin_y: i32, local: [f64; 4]) -> Self {
        Self {
            x: f64::from(origin_x) + local[0],
            y: f64::from(origin_y) + local[1],
            width: local[2],
            height: local[3],
        }
    }

    fn expanded(self, margin_x: f64, margin_y: f64) -> Self {
        Self {
            x: self.x - margin_x,
            y: self.y - margin_y,
            width: self.width + margin_x * 2.0,
            height: self.height + margin_y * 2.0,
        }
    }

    fn center(self) -> (f64, f64) {
        (self.x + self.width / 2.0, self.y + self.height / 2.0)
    }
}

// Геометрия коллизий получена из альфа-силуэтов спрайтов (нижняя опорная
// часть 28% высоты изображения) и переведена в локальные координаты тайла по
// тем же прямоугольникам отрисовки, что использует рендер.
// player.png: rect [-0.05, -0.36, 1.1, 1.35], bbox alpha [0.156, 0.724, 0.844, 0.974]
const PLAYER_COLLISION_LOCAL: [f64; 4] = [0.1216, 0.6174, 0.7568, 0.3375];
// boat.png: rect [-0.1, -0.05, 1.2, 1.05], bbox alpha [0.164, 0.727, 0.844, 0.898]
const BOAT_COLLISION_LOCAL: [f64; 4] = [0.0968, 0.7134, 0.8160, 0.1796];
// bush.png: rect [-0.1, -0.05, 1.2, 1.05], bbox alpha [0.138, 0.721, 0.906, 0.950]
const BUSH_COLLISION_LOCAL: [f64; 4] = [0.0656, 0.7071, 0.9216, 0.2405];
// stone.png / iron_ore.png: rect [-0.1, -0.05, 1.2, 1.05], bbox alpha [0.125, 0.721, 0.894, 0.929]
const STONE_COLLISION_LOCAL: [f64; 4] = [0.0500, 0.7071, 0.9228, 0.2184];
// campfire.png / campfire_lit.png: rect [-0.1, -0.05, 1.2, 1.05], bbox alpha [0.086, 0.727, 0.922, 0.922]
const FIRE_COLLISION_LOCAL: [f64; 4] = [0.0032, 0.7134, 1.0032, 0.2048];
// chest.png: rect [-0.1, -0.05, 1.2, 1.05], bbox alpha [0.125, 0.727, 0.891, 0.938]
const CHEST_COLLISION_LOCAL: [f64; 4] = [0.0500, 0.7134, 0.9192, 0.2216];
// animal_right_idle.png: rect [-0.1, -0.05, 1.2, 1.05], bbox alpha [0.15, 0.725, 0.869, 0.938]
const ANIMAL_COLLISION_LOCAL: [f64; 4] = [0.0800, 0.7113, 0.8628, 0.2237];
// zombie_right_idle.png: rect [-0.1, -0.05, 1.2, 1.05], bbox alpha [0.156, 0.724, 0.844, 0.974]
const HOSTILE_COLLISION_LOCAL: [f64; 4] = [0.0872, 0.7102, 0.8256, 0.2625];
// tree.png: rect [-0.2, -0.65, 1.4, 1.7], bbox alpha основания [0.214, 0.723, 0.781, 0.964]
const TREE_COLLISION_LOCAL: [f64; 4] = [0.0996, 0.5791, 0.7938, 0.4097];

fn entity_collision_local(kind: EntityKind) -> [f64; 4] {
    match kind {
        // У дерева коллизия — опорная часть ствола, а не вся крона.
        EntityKind::Tree => TREE_COLLISION_LOCAL,
        EntityKind::Bush => BUSH_COLLISION_LOCAL,
        EntityKind::Stone | EntityKind::IronOre | EntityKind::CoalOre => STONE_COLLISION_LOCAL,
        EntityKind::Animal => ANIMAL_COLLISION_LOCAL,
    }
}

fn boxes_overlap(a: CollisionBox, b: CollisionBox) -> bool {
    a.x < b.x + b.width && a.x + a.width > b.x &&
        a.y < b.y + b.height && a.y + a.height > b.y
}

// Пересечение отрезка (движение центра игрока за шаг) с прямоугольником.
fn segment_hits_box(start: (f64, f64), end: (f64, f64), rect: CollisionBox) -> bool {
    let dx = end.0 - start.0;
    let dy = end.1 - start.1;
    let mut t0 = 0.0f64;
    let mut t1 = 1.0f64;
    for (origin, delta, min, max) in [
        (start.0, dx, rect.x, rect.x + rect.width),
        (start.1, dy, rect.y, rect.y + rect.height),
    ] {
        if delta.abs() < 1e-9 {
            if origin < min || origin > max {
                return false;
            }
            continue;
        }
        let mut enter = (min - origin) / delta;
        let mut exit = (max - origin) / delta;
        if enter > exit {
            std::mem::swap(&mut enter, &mut exit);
        }
        t0 = t0.max(enter);
        t1 = t1.min(exit);
        if t0 > t1 {
            return false;
        }
    }
    true
}

fn any_blocker(
    game: &Game,
    ignore_boat: Option<(i32, i32)>,
    mut predicate: impl FnMut(CollisionBox) -> bool,
) -> bool {
    game.entities.iter().any(|entity| {
        predicate(CollisionBox::from_tile(entity.x, entity.y, entity_collision_local(entity.kind)))
    }) || game.hostiles.iter().any(|mob| {
        predicate(CollisionBox::from_tile(mob.x, mob.y, HOSTILE_COLLISION_LOCAL))
    }) || game.campfires.iter().any(|fire| {
        predicate(CollisionBox::from_tile(fire.x, fire.y, FIRE_COLLISION_LOCAL))
    }) || game.boats.iter().any(|boat| {
        ignore_boat != Some((boat.x, boat.y)) &&
            predicate(CollisionBox::from_tile(boat.x, boat.y, BOAT_COLLISION_LOCAL))
    }) || game.chests.iter().any(|chest| {
        predicate(CollisionBox::from_tile(chest.x, chest.y, CHEST_COLLISION_LOCAL))
    })
}

fn collides_at(game: &Game, local: [f64; 4], x: i32, y: i32, ignore_boat: Option<(i32, i32)>) -> bool {
    let candidate = CollisionBox::from_tile(x, y, local);
    any_blocker(game, ignore_boat, |blocker| boxes_overlap(candidate, blocker))
}

// Проверяет, что форма игрока при движении из (from_x, from_y) в (to_x, to_y)
// не пересекает геометрию ни одного препятствия.
fn movement_blocked(game: &Game, from_x: i32, from_y: i32, to_x: i32, to_y: i32, local: [f64; 4]) -> bool {
    let start = CollisionBox::from_tile(from_x, from_y, local).center();
    let end = CollisionBox::from_tile(to_x, to_y, local).center();
    let half_width = local[2] / 2.0;
    let half_height = local[3] / 2.0;
    any_blocker(game, None, |blocker| {
        segment_hits_box(start, end, blocker.expanded(half_width, half_height))
    })
}

fn generate_nearby(game: &mut Game) -> Result<(), String> {
    #[cfg(test)]
    GENERATE_NEARBY_CALLS.with(|calls| calls.set(calls.get() + 1));
    assign_animal_ids(game)?;
    assign_tree_colors(game);
    migrate_terrain(game);
    let cx = game.x.div_euclid(CHUNK);
    let cy = game.y.div_euclid(CHUNK);
    let desired: Vec<_> = (-VIEW_RADIUS..=VIEW_RADIUS)
        .flat_map(|dy| (-VIEW_RADIUS..=VIEW_RADIUS).map(move |dx| (cx + dx, cy + dy)))
        .collect();
    let wanted: HashSet<_> = desired.iter().copied().collect();
    // Быстрый путь: окно чанков и сущности уже в нужном состоянии, поэтому
    // пересчёт воды/береговой линии даст тот же результат, что и раньше.
    if game.version >= 2
        && game.generated_chunks.len() == desired.len()
        && desired.iter().all(|chunk| game.generated_chunks.contains(chunk))
        && game.entities.iter().all(|entity| wanted.contains(&chunk_of(entity.x, entity.y)))
        && game.mining.iter().all(|record| wanted.contains(&chunk_of(record.x, record.y)))
        && game.snow_tracks.iter().all(|track| wanted.contains(&chunk_of(track.x, track.y)))
        && game.fallen_leaves.iter().all(|leaf| wanted.contains(&chunk_of(leaf.x, leaf.y)))
        && game.cached_chunks.iter().all(|entry| !wanted.contains(&(entry.x, entry.y)))
    {
        return Ok(());
    }
    let mut existing: HashSet<_> = game.generated_chunks.iter().copied().collect();
    let mut retiring: BTreeMap<(i32, i32), (Vec<Entity>, Vec<MiningProgress>, Vec<SnowTrack>, Vec<FallenLeaf>)> = BTreeMap::new();
    for &chunk in &game.generated_chunks {
        if !wanted.contains(&chunk) {
            retiring.entry(chunk).or_default();
        }
    }
    let mut active = Vec::new();
    for entity in std::mem::take(&mut game.entities) {
        let chunk = chunk_of(entity.x, entity.y);
        if wanted.contains(&chunk) {
            active.push(entity);
        } else {
            retiring.entry(chunk).or_default().0.push(entity);
        }
    }
    game.entities = active;
    let mut active_mining = Vec::new();
    for record in std::mem::take(&mut game.mining) {
        let chunk = chunk_of(record.x, record.y);
        if wanted.contains(&chunk) {
            active_mining.push(record);
        } else {
            retiring.entry(chunk).or_default().1.push(record);
        }
    }
    game.mining = active_mining;
    let mut active_tracks = Vec::new();
    for track in std::mem::take(&mut game.snow_tracks) {
        let chunk = chunk_of(track.x, track.y);
        if wanted.contains(&chunk) {
            active_tracks.push(track);
        } else {
            retiring.entry(chunk).or_default().2.push(track);
        }
    }
    game.snow_tracks = active_tracks;
    let mut active_leaves = Vec::new();
    for leaf in std::mem::take(&mut game.fallen_leaves) {
        let chunk = chunk_of(leaf.x, leaf.y);
        if wanted.contains(&chunk) {
            active_leaves.push(leaf);
        } else {
            retiring.entry(chunk).or_default().3.push(leaf);
        }
    }
    game.fallen_leaves = active_leaves;
    game.generated_chunks.retain(|chunk| wanted.contains(chunk));
    for (chunk, (mut entities, mut mining, mut snow_tracks, mut fallen_leaves)) in retiring {
        if let Some(index) = game.cached_chunks.iter().position(|entry| (entry.x, entry.y) == chunk) {
            let entry = game.cached_chunks.remove(index);
            let (mut prior_entities, mut prior_mining, prior_tracks, prior_leaves) = decode_chunk(&entry)?;
            for animal in prior_entities.iter_mut().filter(|e| e.kind == EntityKind::Animal && e.id.is_none()) {
                let next = game.next_animal_id.checked_add(1).ok_or("animal id overflow")?;
                animal.id = Some(game.next_animal_id);
                game.next_animal_id = next;
            }
            // Дедубликация по координатам: живые записи важнее старых из кэша.
            entities.append(&mut prior_entities);
            deduplicate_entities(&mut entities);
            mining.append(&mut prior_mining);
            deduplicate_mining(&mut mining);
            snow_tracks.extend(prior_tracks);
            deduplicate_tracks(&mut snow_tracks);
            fallen_leaves.extend(prior_leaves);
            deduplicate_leaves(&mut fallen_leaves);
        }
        game.cached_chunks.push(encode_chunk(chunk, &entities, &mining, &snow_tracks, &fallen_leaves)?);
        existing.remove(&chunk);
    }
    let mut cached = Vec::new();
    for entry in std::mem::take(&mut game.cached_chunks) {
        let chunk = (entry.x, entry.y);
        if wanted.contains(&chunk) {
            if existing.contains(&chunk) { return Err("duplicate active chunk".into()); }
            let (entities, mining, snow_tracks, fallen_leaves) = decode_chunk(&entry)?;
            game.entities.extend(entities);
            deduplicate_entities(&mut game.entities);
            game.mining.extend(mining);
            deduplicate_mining(&mut game.mining);
            game.snow_tracks.extend(snow_tracks);
            deduplicate_tracks(&mut game.snow_tracks);
            game.fallen_leaves.extend(fallen_leaves);
            deduplicate_leaves(&mut game.fallen_leaves);
            game.generated_chunks.push(chunk);
            existing.insert(chunk);
        } else {
            cached.push(entry);
        }
    }
    game.cached_chunks = cached;
    trim_cached_chunks(&mut game.cached_chunks, cx, cy);
    let missing: Vec<_> = desired.into_iter().filter(|chunk| !existing.contains(chunk)).collect();
    let chunks: Vec<_> = missing.par_iter().map(|&(cx, cy)| {
        let mut entities = Vec::new();
        for y in cy * CHUNK..cy * CHUNK + CHUNK {
            for x in cx * CHUNK..cx * CHUNK + CHUNK {
                if (x - 16).abs() <= 1 && (y - 8).abs() <= 1 {
                    continue;
                }
                if water_at(game, x, y) != 0 { continue; }
                let Some(kind) = generated_entity(game.seed, x, y, game.world_rules.as_ref()) else { continue };
                if kind == EntityKind::Animal { continue; }
                entities.push(Entity::new(kind, x, y));
            }
        }
        entities
    }).collect();
    game.generated_chunks.extend(missing);
    game.entities.extend(chunks.into_iter().flatten());
    deduplicate_entities(&mut game.entities);
    assign_tree_colors(game);
    game.water = game.generated_chunks.iter().flat_map(|&(cx, cy)|
        (cy * CHUNK..cy * CHUNK + CHUNK).flat_map(move |y|
            (cx * CHUNK..cx * CHUNK + CHUNK).map(move |x| (x, y))))
        .filter_map(|(x, y)| {
            let kind = water_at(game, x, y);
            (kind != 0).then_some((x, y, kind))
        }).collect();
    let mut tile_types = HashMap::new();
    for &(cx, cy) in &game.generated_chunks {
        for y in cy * CHUNK - 1..=cy * CHUNK + CHUNK {
            for x in cx * CHUNK - 1..=cx * CHUNK + CHUNK {
                tile_types.entry((x, y)).or_insert_with(|| water_at(game, x, y));
            }
        }
    }
    let mut shore = Vec::new();
    for &(cx, cy) in &game.generated_chunks {
        for y in cy * CHUNK..cy * CHUNK + CHUNK {
            for x in cx * CHUNK..cx * CHUNK + CHUNK {
                let center = tile_types[&(x, y)];
                if (-1..=1).all(|dy| (-1..=1).all(|dx| tile_types[&(x + dx, y + dy)] == center)) {
                    continue;
                }
                let mut masks = [0u16; 4];
                for sy in 0..4 {
                    for sx in 0..4 {
                        let fx = (sx as f64 + 0.5) / 4.0 - 0.5;
                        let fy = (sy as f64 + 0.5) / 4.0 - 0.5;
                        let dx = if fx < 0.0 { -1 } else { 1 };
                        let dy = if fy < 0.0 { -1 } else { 1 };
                        let ax = fx.abs();
                        let ay = fy.abs();
                        let mut weights = [0.0f64; 4];
                        for (tx, ty, weight) in [(0, 0, (1.0-ax)*(1.0-ay)), (dx, 0, ax*(1.0-ay)),
                            (0, dy, (1.0-ax)*ay), (dx, dy, ax*ay)] {
                            weights[tile_types[&(x + tx, y + ty)] as usize] += weight;
                        }
                        let kind = (0..4).max_by(|a, b| weights[*a].total_cmp(&weights[*b])).unwrap();
                        if kind != 0 { masks[kind] |= 1 << (sy * 4 + sx); }
                    }
                }
                for kind in 1..4 {
                    if masks[kind] != 0 { shore.push((x, y, kind as u8, masks[kind])); }
                }
                if masks[1] == 0 && masks[2] == 0 && masks[3] == 0 {
                    shore.push((x, y, 0, 0));
                }
            }
        }
    }
    game.shoreline = shore;
    // Кэш чанков мог добавить следы/листья сверх лимитов — подрезаем до
    // валидного состояния, чтобы следующие действия не отклонялись.
    cap_snow_tracks(game);
    cap_fallen_leaves(game);
    assign_animal_ids(game)?;
    game.version = 2;
    Ok(())
}

#[cfg(test)]
thread_local! {
    static GENERATE_NEARBY_CALLS: std::cell::Cell<usize> = const { std::cell::Cell::new(0) };
}

fn trim_cached_chunks(cached: &mut Vec<CachedChunk>, cx: i32, cy: i32) {
    if cached.len() <= MAX_CACHED_CHUNKS {
        return;
    }
    cached.sort_by_key(|chunk| ((chunk.x - cx).abs() + (chunk.y - cy).abs(), chunk.x, chunk.y));
    cached.truncate(MAX_CACHED_CHUNKS);
}

// Failed actions, including failures while loading chunks, must leave the input unchanged.
fn action(game: &mut Game, command: &str) -> Result<(), String> {
    let mut next = game.clone();
    if let Some(rules) = &next.world_rules { rules.validate()?; }
    let creative = next.world_rules.as_ref().is_some_and(|r| r.game_mode == "Творческий");
    if creative {
        next.health = 100;
        next.hunger = 100;
    }
    apply_action(&mut next, command)?;
    if creative {
        next.health = 100;
        next.hunger = 100;
    }
    *game = next;
    Ok(())
}

fn target_position(action: &str) -> Result<(i32, i32), String> {
    let mut parts = action.split(':');
    let _ = parts.next();
    let x = parts.next().and_then(|v| v.parse::<i32>().ok()).ok_or("invalid target position")?;
    let y = parts.next().and_then(|v| v.parse::<i32>().ok()).ok_or("invalid target position")?;
    if parts.next().is_some() { return Err("invalid target position".into()); }
    Ok((x, y))
}

fn within_reach(game: &Game, x: i32, y: i32) -> bool {
    (i64::from(x) - i64::from(game.x)).abs() + (i64::from(y) - i64::from(game.y)).abs() <= 1
}

fn assign_animal_ids(game: &mut Game) -> Result<(), String> {
    for animal in game.entities.iter_mut().filter(|e| e.kind == EntityKind::Animal && e.id.is_none()) {
        let next = game.next_animal_id.checked_add(1).ok_or("animal id overflow")?;
        animal.id = Some(game.next_animal_id);
        game.next_animal_id = next;
    }
    Ok(())
}

fn adjacent(game: &Game, x: i32, y: i32) -> bool {
    (i64::from(x) - i64::from(game.x)).abs() + (i64::from(y) - i64::from(game.y)).abs() == 1
}

// Дедубликация по координатам: одна клетка — одна запись, первая запись
// сохраняется (живые данные важнее старых записей из кэша чанков).
fn deduplicate_entities(entities: &mut Vec<Entity>) {
    let mut seen = HashSet::new();
    entities.retain(|entity| seen.insert((entity.x, entity.y)));
}

fn deduplicate_mining(records: &mut Vec<MiningProgress>) {
    let mut seen = HashSet::new();
    records.retain(|record| seen.insert((record.x, record.y)));
}

fn deduplicate_tracks(tracks: &mut Vec<SnowTrack>) {
    let mut seen = HashSet::new();
    tracks.retain(|track| seen.insert((track.x, track.y)));
}

fn deduplicate_leaves(leaves: &mut Vec<FallenLeaf>) {
    let mut seen = HashSet::new();
    leaves.retain(|leaf| seen.insert((leaf.x, leaf.y)));
}

// Лечение старых сейвов: дубли по координатам среди сущностей, прогресса добычи,
// снежных следов и опавших листьев отбрасываются до проверки состояния.
fn deduplicate_game(game: &mut Game) {
    deduplicate_entities(&mut game.entities);
    deduplicate_mining(&mut game.mining);
    deduplicate_tracks(&mut game.snow_tracks);
    deduplicate_leaves(&mut game.fallen_leaves);
}

fn validate_metadata(game: &Game) -> Result<(), String> {
    if game.hostiles.len() > MAX_HOSTILES || game.next_hostile_id == 0 {
        return Err("invalid hostile count".into());
    }
    let mut hostile_ids = HashSet::new();
    let mut hostile_positions = HashSet::new();
    for mob in &game.hostiles {
        if mob.id == 0 || mob.id >= game.next_hostile_id || !hostile_ids.insert(mob.id) ||
            mob.health == 0 || mob.health > mob.kind.health() || mob.last_dir > 8 ||
            mob.x.abs_diff(0) > COORDINATE_LIMIT as u32 || mob.y.abs_diff(0) > COORDINATE_LIMIT as u32 ||
            !hostile_positions.insert((mob.x, mob.y)) {
            return Err("invalid hostile state".into());
        }
    }
    let mut ids = HashSet::new();
    let mut entity_positions = HashSet::new();
    if game.next_animal_id == 0 { return Err("invalid next animal id".into()); }
    for entity in &game.entities {
        if !entity_positions.insert((entity.x, entity.y)) {
            return Err("duplicate entity coordinates".into());
        }
        if entity.kind == EntityKind::Animal {
            if !(1..=3).contains(&entity.health) || entity.scared > 5 || entity.wander_ticks > 64 ||
                entity.sheared_ticks > WOOL_REGROW_TICKS || (!entity.sheared && entity.sheared_ticks != 0) ||
                (entity.cow && entity.sheared) ||
                entity.wander.is_some_and(|(wx, wy)| wx.abs_diff(0) > COORDINATE_LIMIT as u32 ||
                    wy.abs_diff(0) > COORDINATE_LIMIT as u32) ||
                entity.id.is_some_and(|id| id == 0 || id >= game.next_animal_id || !ids.insert(id)) {
                return Err("invalid animal state".into());
            }
        } else if entity.id.is_some() || entity.health != 3 || entity.scared != 0 || entity.grazing ||
                  entity.wander.is_some() || entity.wander_ticks != 0 || entity.sheared ||
                  entity.sheared_ticks != 0 || entity.cow {
            return Err("invalid non-animal state".into());
        }
        if !entity.snow.is_finite() || !(0.0..=1.0).contains(&entity.snow) ||
            (!matches!(entity.kind, EntityKind::Tree | EntityKind::Bush) && entity.snow != 0.0) {
            return Err("invalid entity snow".into());
        }
    }
    for animal in game.cached_chunks.iter().flat_map(|chunk| &chunk.animals) {
        if !(1..=3).contains(&animal.health) || animal.scared > 5 ||
            animal.sheared_ticks > WOOL_REGROW_TICKS ||
            animal.id == 0 || animal.id >= game.next_animal_id || !ids.insert(animal.id) {
            return Err("invalid animal state".into());
        }
    }
    let mut mining_positions = HashSet::new();
    for record in &game.mining {
        if !mining_positions.insert((record.x, record.y)) {
            return Err("duplicate mining coordinates".into());
        }
    }
    let mut positions = HashSet::new();
    for fire in &game.campfires {
        if fire.x.abs_diff(0) > COORDINATE_LIMIT as u32 ||
            fire.y.abs_diff(0) > COORDINATE_LIMIT as u32 ||
            !positions.insert((fire.x, fire.y)) ||
            fire.cooking.is_some_and(|remaining| remaining > 5 || !fire.lit) {
            return Err("invalid campfire state".into());
        }
    }
    for boat in &game.boats {
        if boat.x.abs_diff(0) > COORDINATE_LIMIT as u32 ||
            boat.y.abs_diff(0) > COORDINATE_LIMIT as u32 ||
            !positions.insert((boat.x, boat.y)) || water_at(game, boat.x, boat.y) == 0 {
            return Err("invalid boat state".into());
        }
    }
    for chest in &game.chests {
        if chest.x.abs_diff(0) > COORDINATE_LIMIT as u32 ||
            chest.y.abs_diff(0) > COORDINATE_LIMIT as u32 ||
            !positions.insert((chest.x, chest.y)) ||
            chest.items.iter().any(|(item, &count)| !valid_chest_item(item) || !valid_chest_count(item, count)) {
            return Err("invalid chest state".into());
        }
    }
    for tent in &game.tents {
        if tent.x.abs_diff(0) > COORDINATE_LIMIT as u32 ||
            tent.y.abs_diff(0) > COORDINATE_LIMIT as u32 ||
            !positions.insert((tent.x, tent.y)) {
            return Err("invalid tent state".into());
        }
    }
    let occupied_tents: Vec<&Tent> = game.tents.iter().filter(|tent| tent.occupied).collect();
    if game.in_tent {
        if occupied_tents.len() != 1 || !adjacent(game, occupied_tents[0].x, occupied_tents[0].y) {
            return Err("invalid tent occupancy".into());
        }
    } else if !occupied_tents.is_empty() {
        return Err("invalid tent occupancy".into());
    }
    if game.in_boat && !game.boats.iter().any(|b| (b.x, b.y) == (game.x, game.y)) {
        return Err("occupied boat not found".into());
    }
    if !game.snow.depth.is_finite() || !(0.0..=1.0).contains(&game.snow.depth) ||
        game.snow_tracks.len() > MAX_SNOW_TRACKS {
        return Err("invalid snow state".into());
    }
    let mut snow_positions = HashSet::new();
    for track in &game.snow_tracks {
        if track.x.abs_diff(0) > COORDINATE_LIMIT as u32 + 32 ||
            track.y.abs_diff(0) > COORDINATE_LIMIT as u32 + 32 ||
            track.d > 7 || track.k > 1 || track.o > 1 ||
            !snow_positions.insert((track.x, track.y)) {
            return Err("invalid snow track".into());
        }
    }
    if game.fallen_leaves.len() > MAX_FALLEN_LEAVES {
        return Err("invalid fallen leaves count".into());
    }
    let mut leaf_positions = HashSet::new();
    for leaf in &game.fallen_leaves {
        if leaf.x.abs_diff(0) > COORDINATE_LIMIT as u32 ||
            leaf.y.abs_diff(0) > COORDINATE_LIMIT as u32 ||
            leaf.born > game.ticks || !leaf_positions.insert((leaf.x, leaf.y)) {
            return Err("invalid fallen leaf".into());
        }
    }
    Ok(())
}

// Клетка в зоне страха у горящего костра: животные и враждебные мобы
// не заходят в неё (враждебные ещё и убегают от игрока с факелом).
fn near_lit_campfire(game: &Game, x: i32, y: i32) -> bool {
    game.campfires.iter().any(|fire| fire.lit &&
        (x - fire.x).abs().max((y - fire.y).abs()) <= CAMPFIRE_FEAR_RADIUS)
}

// Источники страха враждебных мобов: (x, y, радиус) — горящие костры и
// игрок с зажжённым факелом.
fn hostile_threats(game: &Game) -> Vec<(i32, i32, i32)> {
    let mut threats: Vec<(i32, i32, i32)> = game.campfires.iter().filter(|fire| fire.lit)
        .map(|fire| (fire.x, fire.y, CAMPFIRE_FEAR_RADIUS)).collect();
    if game.player_torch {
        threats.push((game.x, game.y, TORCH_FEAR_RADIUS));
    }
    threats
}

fn feared_tile(threats: &[(i32, i32, i32)], x: i32, y: i32) -> bool {
    threats.iter().any(|&(tx, ty, radius)| (x - tx).abs().max((y - ty).abs()) <= radius)
}

// Вектор до ближайшего источника страха: (угроза_x - моб_x, угроза_y - моб_y,
// радиус света). Выбор направления по этому вектору делает C-политика
// survive_hostile_fire_decide с обученной в Python моделью.
fn nearest_threat_vector(threats: &[(i32, i32, i32)], x: i32, y: i32)
    -> Option<(i32, i32, i32)> {
    threats.iter()
        .min_by_key(|&&(tx, ty, _)| {
            let dx = (x - tx).abs();
            let dy = (y - ty).abs();
            (dx + dy, dx.max(dy))
        })
        .map(|&(tx, ty, radius)| (tx - x, ty - y, radius))
}

fn animal_destination(game: &Game, active: &HashSet<(i32, i32)>, x: i32, y: i32,
    dx: i32, dy: i32) -> Option<(i32, i32)> {
    if dx == 0 && dy == 0 { return None; }
    let (nx, ny) = (x.checked_add(dx)?, y.checked_add(dy)?);
    if nx.abs_diff(0) > COORDINATE_LIMIT as u32 || ny.abs_diff(0) > COORDINATE_LIMIT as u32 ||
        !active.contains(&chunk_of(nx, ny)) || (nx, ny) == (game.x, game.y) ||
        game.entities.iter().any(|e| (e.x, e.y) == (nx, ny)) ||
        game.hostiles.iter().any(|e| (e.x, e.y) == (nx, ny)) ||
        game.campfires.iter().any(|f| (f.x, f.y) == (nx, ny)) ||
        game.boats.iter().any(|b| (b.x, b.y) == (nx, ny)) ||
        game.chests.iter().any(|c| (c.x, c.y) == (nx, ny)) ||
        game.tents.iter().any(|t| (t.x, t.y) == (nx, ny)) ||
        water_at(game, nx, ny) != 0 {
        return None;
    }
    Some((nx, ny))
}

fn learned_direction(game: &Game, active: &HashSet<(i32, i32)>, x: i32, y: i32,
    goal: (i64, i64), flee: bool, random: u32, weights: &[f64; 8]) -> Option<(i32, i32)> {
    const RADIUS: i32 = 4;
    const SIZE: i32 = 2 * RADIUS + 1;
    let goal_x = goal.0.clamp(i64::from(i32::MIN), i64::from(i32::MAX)) as i32;
    let goal_y = goal.1.clamp(i64::from(i32::MIN), i64::from(i32::MAX)) as i32;
    if goal_x == 0 && goal_y == 0 { return None; }
    let mut occupied: HashSet<_> = game.entities.iter().map(|e| (e.x, e.y)).collect();
    occupied.extend(game.hostiles.iter().map(|e| (e.x, e.y)));
    occupied.extend(game.campfires.iter().map(|e| (e.x, e.y)));
    occupied.extend(game.boats.iter().map(|e| (e.x, e.y)));
    occupied.extend(game.chests.iter().map(|e| (e.x, e.y)));
    occupied.extend(game.tents.iter().map(|e| (e.x, e.y)));
    occupied.insert((game.x, game.y));
    let mut tiles = [0u8; (SIZE * SIZE) as usize];
    tiles[(RADIUS * SIZE + RADIUS) as usize] = 1;
    for dy in -RADIUS..=RADIUS {
        for dx in -RADIUS..=RADIUS {
            if (dx, dy) == (0, 0) { continue; }
            let (Some(nx), Some(ny)) = (x.checked_add(dx), y.checked_add(dy)) else { continue };
            if nx.abs_diff(0) <= COORDINATE_LIMIT as u32 &&
                ny.abs_diff(0) <= COORDINATE_LIMIT as u32 &&
                active.contains(&chunk_of(nx, ny)) && !occupied.contains(&(nx, ny)) &&
                water_at(game, nx, ny) == 0 {
                tiles[((dy + RADIUS) * SIZE + dx + RADIUS) as usize] = 1;
            }
        }
    }
    let mut passable = 0u32;
    for (d, &(dx, dy)) in DIRECTIONS.iter().enumerate().skip(1) {
        if tiles[((dy + RADIUS) * SIZE + dx + RADIUS) as usize] == 0 { continue; }
        if flee {
            let before = goal.0.abs() + goal.1.abs();
            let after = (goal.0 - i64::from(dx)).abs() + (goal.1 - i64::from(dy)).abs();
            if after >= before { continue; }
        }
        passable |= 1 << d;
    }
    let d = unsafe { survive_navigation_decide(tiles.as_ptr(), goal_x, goal_y,
        weights.as_ptr(), passable, random) };
    if !(1..=8).contains(&d) || passable & (1 << d) == 0 { return None; }
    let (dx, dy) = DIRECTIONS[d as usize];
    animal_destination(game, active, x, y, dx, dy).map(|_| (dx, dy))
}

fn choose_wander_target(game: &Game, active: &HashSet<(i32, i32)>, id: u64,
    x: i32, y: i32) -> Option<(i32, i32)> {
    let occupied: HashSet<(i32, i32)> = game.entities.iter()
        .filter(|e| !(e.x == x && e.y == y)).map(|e| (e.x, e.y))
        .chain(game.hostiles.iter().map(|e| (e.x, e.y)))
        .chain(game.campfires.iter().map(|e| (e.x, e.y)))
        .chain(game.boats.iter().map(|e| (e.x, e.y)))
        .chain(game.chests.iter().map(|e| (e.x, e.y)))
        .chain(game.tents.iter().map(|e| (e.x, e.y)))
        .chain(std::iter::once((game.x, game.y)))
        .collect();
    for attempt in 0..12u64 {
        let salt = game.ticks.wrapping_mul(0x9e37_79b9_7f4a_7c15)
            ^ attempt.wrapping_mul(0xbf58_476d_1ce4_e5b9);
        let random = noise(game.seed ^ id ^ 0x51a7_2c3d_9b1f ^ salt, x, y);
        let direction = ((random % 8) + 1) as usize;
        let distance = 3 + ((random >> 8) % 5) as i32;
        let (dx, dy) = DIRECTIONS[direction];
        let Some(tx) = x.checked_add(dx * distance) else { continue; };
        let Some(ty) = y.checked_add(dy * distance) else { continue; };
        if tx.abs_diff(0) > COORDINATE_LIMIT as u32 || ty.abs_diff(0) > COORDINATE_LIMIT as u32 { continue; }
        if !active.contains(&chunk_of(tx, ty)) || water_at(game, tx, ty) != 0 || occupied.contains(&(tx, ty)) ||
            near_lit_campfire(game, tx, ty) { continue; }
        return Some((tx, ty));
    }
    None
}

fn tick(game: &mut Game) -> Result<(), String> {
    game.ticks = game.ticks.wrapping_add(1);
    let creative = game.world_rules.as_ref().is_some_and(|r| r.game_mode == "Творческий");
    let frozen = game.climate_context.as_ref().is_some_and(|c| c.frozen);
    if let Some(climate) = game.climate_context.clone() {
        if !(-100..=100).contains(&climate.temperature) {
            return Err("invalid climate temperature".into());
        }
        if !(-100..=100).contains(&climate.ambient_temperature) {
            return Err("invalid ambient temperature".into());
        }
        if !creative && (climate.temperature < 0 || climate.temperature >= OVERHEAT_TEMPERATURE) {
            game.climate_exposure = if game.climate_exposure >= 60_000 { 59_996 } else { game.climate_exposure + 1 };
            if game.climate_exposure >= 15 && game.climate_exposure % 5 == 0 {
                game.health = game.health.saturating_sub(2);
                game.message = if climate.temperature < 0 { "Вы замерзаете!".into() } else { "Вы перегреваетесь!".into() };
            }
        } else {
            game.climate_exposure = 0;
        }
        update_snow_depth(game, &climate)?;
        update_canopy_snow(game, &climate);
        update_fallen_leaves(game, &climate);
    }
    prune_snow_tracks(game);
    if !creative && !frozen && !game.in_boat && water_at(game, game.x, game.y) >= 2 {
        game.health = game.health.saturating_sub(5);
        game.message = if game.health == 0 { "Персонаж утонул.".into() } else { "Вы тонете!".into() };
    } else if game.message == "Вы тонете!" {
        game.message.clear();
    }
    let active: HashSet<_> = game.generated_chunks.iter().copied().collect();
    let model = navigation_model();
    let weights = model.unwrap_or(DEFAULT_NAVIGATION_WEIGHTS);
    for fire in &mut game.campfires {
        if active.contains(&chunk_of(fire.x, fire.y)) {
            if let Some(remaining) = &mut fire.cooking {
                *remaining = remaining.saturating_sub(1);
            }
        }
    }
    for i in 0..game.entities.len() {
        let animal = game.entities[i].clone();
        if animal.kind != EntityKind::Animal || !active.contains(&chunk_of(animal.x, animal.y)) { continue; }
        // Шерсть у остриженной овцы постепенно отрастает обратно.
        if game.entities[i].sheared {
            let remaining = game.entities[i].sheared_ticks;
            if remaining <= 1 {
                game.entities[i].sheared = false;
                game.entities[i].sheared_ticks = 0;
            } else {
                game.entities[i].sheared_ticks = remaining - 1;
            }
        }
        let (x, y) = (animal.x, animal.y);
        let scared = animal.scared;
        let grazing = unsafe { survive_mob_graze(u32::from(scared), noise(game.seed ^ game.ticks ^ 0x4a2d, x, y) as u32) } == 1;
        game.entities[i].grazing = grazing;
        if grazing { continue; }
        let random = noise(game.seed ^ game.ticks, x, y) as u32;
        let old_direction = mob_direction(i64::from(game.x) - i64::from(x),
            i64::from(game.y) - i64::from(y), u32::from(scared), random);
        let mut wander = animal.wander;
        let mut wander_ticks = animal.wander_ticks;
        if scared > 0 {
            wander = None;
            wander_ticks = 0;
        } else {
            let arrived = wander == Some((x, y));
            if wander.is_none() || arrived || wander_ticks == 0 {
                wander = animal.id.and_then(|id| choose_wander_target(game, &active, id, x, y));
                wander_ticks = if wander.is_some() { 16 } else { 0 };
            } else {
                wander_ticks = wander_ticks.saturating_sub(1);
            }
        }
        let goal = if scared > 0 {
            (i64::from(x) - i64::from(game.x), i64::from(y) - i64::from(game.y))
        } else if let Some((tx, ty)) = wander {
            (i64::from(tx) - i64::from(x), i64::from(ty) - i64::from(y))
        } else {
            (0, 0)
        };
        let direction = if goal != (0, 0) {
            learned_direction(game, &active, x, y, goal, scared > 0, random, &weights)
                .or(if scared > 0 { old_direction } else { None })
        } else { None };
        game.entities[i].scared = scared.saturating_sub(1);
        if let Some((dx, dy)) = direction {
            let mut destination = animal_destination(game, &active, x, y, dx, dy);
            if destination.is_none() && scared > 0 && dx != 0 && dy != 0 {
                destination = animal_destination(game, &active, x, y, dx, 0)
                    .or_else(|| animal_destination(game, &active, x, y, 0, dy));
            }
            // If the policy's preferred flee axis is blocked, try the other
            // axis only when it also increases distance from the player.
            if destination.is_none() && scared > 0 && (dx != 0 || dy != 0) {
                let alternate = if dx != 0 {
                    (0, (i64::from(y) - i64::from(game.y)).signum() as i32)
                } else {
                    ((i64::from(x) - i64::from(game.x)).signum() as i32, 0)
                };
                destination = animal_destination(game, &active, x, y, alternate.0, alternate.1);
            }
            // Животные обходят зону страха у горящего костра.
            if destination.is_some_and(|(nx, ny)| near_lit_campfire(game, nx, ny)) {
                destination = None;
                wander = None;
                wander_ticks = 0;
            }
            if let Some((nx, ny)) = destination {
                game.entities[i].x = nx;
                game.entities[i].y = ny;
                record_snow_track(game, nx, ny, nx - x, ny - y, 1);
            }
        }
        game.entities[i].wander = wander;
        game.entities[i].wander_ticks = wander_ticks;
    }
    spawn_friendly(game, &active);
    tick_hostiles(game, &active, &weights)
}

fn spawnable_positions(game: &Game, active: &HashSet<(i32, i32)>, context: &SpawnContext) -> Vec<(i32, i32)> {
    let min_x = context.min_x.max(game.x.saturating_sub(8)).max(-COORDINATE_LIMIT);
    let max_x = context.max_x.min(game.x.saturating_add(8)).min(COORDINATE_LIMIT);
    let min_y = context.min_y.max(game.y.saturating_sub(5)).max(-COORDINATE_LIMIT);
    let max_y = context.max_y.min(game.y.saturating_add(5)).min(COORDINATE_LIMIT);
    if min_x > max_x || min_y > max_y { return Vec::new(); }
    let mut candidates = Vec::new();
    for y in min_y..=max_y {
        for x in min_x..=max_x {
            let distance = (x - game.x).abs().max((y - game.y).abs());
            if distance < 3 || !active.contains(&chunk_of(x, y)) || water_at(game, x, y) != 0 ||
                game.entities.iter().any(|e| (e.x, e.y) == (x, y)) ||
                game.hostiles.iter().any(|e| (e.x, e.y) == (x, y)) ||
                game.campfires.iter().any(|e| (e.x, e.y) == (x, y)) ||
                game.boats.iter().any(|e| (e.x, e.y) == (x, y)) ||
                game.chests.iter().any(|e| (e.x, e.y) == (x, y)) ||
                game.tents.iter().any(|e| (e.x, e.y) == (x, y)) { continue; }
            candidates.push((x, y));
        }
    }
    candidates
}

fn spawn_friendly(game: &mut Game, active: &HashSet<(i32, i32)>) {
    let Some(context) = game.spawn_context.as_ref() else { return };
    if game.health == 0 || game.ticks % 10 != 0 || game.next_animal_id == u64::MAX { return; }
    let limit = match game.world_rules.as_ref().map(|rules| rules.friendly_mobs.as_str()) {
        Some("Мало") => 8, Some("Много") => 16, _ => 12,
    };
    // Лимит считается по активному окну, как и у враждебных мобов: животные из
    // кэшированных чанков остаются в мире, но не занимают лимит навсегда — иначе
    // далёкие коровы, которых игрок не убивает, навсегда запрещали бы появление
    // новых коров рядом с ним, пока овцы продолжали бы появляться.
    let (cows, sheep) = game.entities.iter().filter(|e| e.kind == EntityKind::Animal).map(|e| e.cow)
        .fold((0, 0), |(cows, sheep), cow| if cow { (cows + 1, sheep) } else { (cows, sheep + 1) });
    // У коров свой лимит (половина овечьего) поверх него, поэтому они появляются
    // и в мирах, где овец уже максимум.
    let (cows_allowed, sheep_allowed) = (cows < limit / 2, sheep < limit);
    if !cows_allowed && !sheep_allowed { return; }
    let candidates = spawnable_positions(game, active, context);
    if candidates.is_empty() { return; }
    let random = noise(game.seed ^ game.ticks ^ 0x7f31, game.x, game.y);
    let (x, y) = candidates[random as usize % candidates.len()];
    let mut animal = Entity::new(EntityKind::Animal, x, y);
    animal.cow = cows_allowed &&
        (!sheep_allowed || noise(game.seed ^ game.ticks ^ 0x2c0d, x, y) % 2 == 0);
    animal.id = Some(game.next_animal_id);
    game.next_animal_id += 1;
    game.entities.push(animal);
}

fn tick_hostiles(game: &mut Game, active: &HashSet<(i32, i32)>, weights: &[f64; 8]) -> Result<(), String> {
    let Some(context) = game.spawn_context.clone() else { return Ok(()) };
    if !context.night || matches!(context.difficulty, Difficulty::Peaceful) {
        game.hostiles.clear();
        return Ok(());
    }
    if game.health == 0 { return Ok(()); }
    game.hostiles.retain(|mob| active.contains(&chunk_of(mob.x, mob.y)) &&
        (i64::from(mob.x) - i64::from(game.x)).abs() <= 20 &&
        (i64::from(mob.y) - i64::from(game.y)).abs() <= 20);
    let creative = game.world_rules.as_ref().is_some_and(|r| r.game_mode == "Творческий");
    let threats = hostile_threats(game);
    let fire_weights = fire_model().unwrap_or(DEFAULT_FIRE_WEIGHTS);
    for index in 0..game.hostiles.len() {
        let mob = &game.hostiles[index];
        let (x, y, id, last_dir) = (mob.x, mob.y, mob.id, mob.last_dir);
        let directions = [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1),
                          (-1, -1), (1, -1), (-1, 1), (1, 1)];
        let mut legal = 0u32;
        for (direction, &(dx, dy)) in directions.iter().enumerate().skip(1) {
            if animal_destination(game, active, x, y, dx, dy).is_some() {
                legal |= 1 << direction;
            }
        }
        let random = noise(game.seed ^ game.ticks ^ id, x, y) as u32;
        // Мобы боятся огня: уход из освещённой зоны (костёр или факел игрока)
        // выбирает обученная в Python модель, а C-политика применяет её веса
        // и сглаживает шаги, чтобы не было хаотичных рывков.
        if let Some((tx, ty, radius)) = nearest_threat_vector(&threats, x, y) {
            if tx.abs().max(ty.abs()) <= radius {
                let decision = unsafe {
                    survive_hostile_fire_decide(tx, ty, radius, i32::from(last_dir),
                                                 legal, fire_weights.as_ptr(), random)
                };
                if (1..=8).contains(&decision) && legal & (1 << decision) != 0 {
                    let (mx, my) = directions[decision as usize];
                    let (nx, ny) = animal_destination(game, active, x, y, mx, my)
                        .ok_or("hostile fire escape selected blocked destination")?;
                    game.hostiles[index].x = nx;
                    game.hostiles[index].y = ny;
                    game.hostiles[index].last_dir = decision as u8;
                    record_snow_track(game, nx, ny, nx - x, ny - y, 1);
                } else {
                    game.hostiles[index].last_dir = 0;
                }
                continue;
            }
        }
        // Вне огня — обычное преследование; в освещённую зону не заходим.
        let mut passable = 0u32;
        for (direction, &(dx, dy)) in directions.iter().enumerate().skip(1) {
            if let Some((nx, ny)) = animal_destination(game, active, x, y, dx, dy) {
                if !feared_tile(&threats, nx, ny) {
                    passable |= 1 << direction;
                }
            }
        }
        let dx = game.x - x;
        let dy = game.y - y;
        let fallback = unsafe { survive_hostile_decide(dx, dy, passable, random) };
        let learned = if dx.abs() + dy.abs() > 1 {
            learned_direction(game, active, x, y,
                (i64::from(dx), i64::from(dy)), false, random, weights)
                .and_then(|step| DIRECTIONS.iter().position(|&d| d == step))
                .map(|d| d as i32)
        } else { None };
        let mut decision = learned.unwrap_or(fallback);
        if decision != 9 && decision != 0 && (1..=8).contains(&decision) && (passable & (1 << decision)) == 0 {
            // Ученик предложил шаг в зону страха — берём безопасное запасное решение.
            let safe = unsafe { survive_hostile_decide(dx, dy, passable, random) };
            decision = if safe == 9 || safe == 0 || ((1..=8).contains(&safe) && (passable & (1 << safe)) != 0) {
                safe
            } else {
                0
            };
        }
        if decision == 9 && dx.abs() + dy.abs() == 1 {
            if !creative {
                let damage = game.hostiles[index].kind.damage();
                let damage = match context.difficulty {
                    Difficulty::Easy => (damage + 1) / 2,
                    Difficulty::Hard => damage * 3 / 2,
                    Difficulty::Normal | Difficulty::Peaceful => damage,
                };
                game.health = game.health.saturating_sub(damage);
                game.message = "Вас атакует ночной моб!".into();
            }
        } else if decision == 0 {
            game.hostiles[index].last_dir = 0;
            continue;
        } else if (1..=8).contains(&decision) && passable & (1 << decision) != 0 {
            let (mx, my) = directions[decision as usize];
            let (nx, ny) = animal_destination(game, active, x, y, mx, my)
                .ok_or("hostile AI selected blocked destination")?;
            game.hostiles[index].x = nx;
            game.hostiles[index].y = ny;
            game.hostiles[index].last_dir = decision as u8;
            record_snow_track(game, nx, ny, nx - x, ny - y, 1);
        } else {
            return Err("invalid hostile AI decision".into());
        }
    }
    let (limit, interval) = match context.density {
        HostileDensity::Low => (4, 8),
        HostileDensity::Normal => (6, HOSTILE_SPAWN_INTERVAL),
        HostileDensity::High => (MAX_HOSTILES, 3),
    };
    if game.health == 0 || game.hostiles.len() >= limit || game.ticks % interval != 0 ||
        context.min_x > context.max_x || context.min_y > context.max_y {
        return Ok(());
    }
    let candidates: Vec<(i32, i32)> = spawnable_positions(game, active, &context)
        .into_iter().filter(|&(x, y)| !feared_tile(&threats, x, y)).collect();
    if candidates.is_empty() || game.next_hostile_id == u64::MAX { return Ok(()); }
    let random = noise(game.seed ^ game.ticks, game.x, game.y);
    let (x, y) = candidates[random as usize % candidates.len()];
    let kind = [HostileKind::Zombie, HostileKind::Skeleton, HostileKind::Spider, HostileKind::Vampire]
        [((random >> 32) % 4) as usize];
    game.hostiles.push(Hostile { id: game.next_hostile_id, kind, x, y, health: kind.health(), last_dir: 0 });
    game.next_hostile_id += 1;
    Ok(())
}

// Пропуск времени сна: без потиковой симуляции, мобы телепортируются в C.
fn fast_forward_sleep(game: &mut Game, steps: u64) {
    if steps > 0 {
        game.ticks = game.ticks.wrapping_add(steps);
        let meals = steps / HUNGER_ACTION_INTERVAL;
        game.hunger = game.hunger.saturating_sub(u32::try_from(meals).unwrap_or(u32::MAX));
        let active: HashSet<_> = game.generated_chunks.iter().copied().collect();
        let decrement = u8::try_from(steps.min(255)).unwrap_or(255);
        for fire in &mut game.campfires {
            if active.contains(&chunk_of(fire.x, fire.y)) {
                if let Some(remaining) = &mut fire.cooking {
                    *remaining = remaining.saturating_sub(decrement);
                }
            }
        }
        for animal in game.entities.iter_mut().filter(|e| e.kind == EntityKind::Animal) {
            if animal.sheared {
                let remaining = animal.sheared_ticks.saturating_sub(decrement);
                if remaining == 0 {
                    animal.sheared = false;
                    animal.sheared_ticks = 0;
                } else {
                    animal.sheared_ticks = remaining;
                }
            }
            animal.grazing = false;
            animal.wander = None;
            animal.wander_ticks = 0;
        }
        sleep_shift_mobs(game, steps);
        melt_snow_during_sleep(game, steps);
    }
    game.climate_exposure = 0;
}

// Сон пропускает много тиков разом, поэтому снег тает по той же
// температурной модели, что и при обычном ходе времени.
fn melt_snow_during_sleep(game: &mut Game, steps: u64) {
    let Some(climate) = game.climate_context.clone() else { return };
    let ambient = climate.ambient_temperature;
    let ticks = steps as f32;
    if climate.snow_clears || ambient >= SNOW_INSTANT_MELT_TEMPERATURE {
        game.snow.depth = 0.0;
        for entity in game.entities.iter_mut()
            .filter(|e| matches!(e.kind, EntityKind::Tree | EntityKind::Bush)) {
            entity.snow = 0.0;
        }
    } else if ambient > 0 {
        let factor = if climate.rain { SNOW_RAIN_MELT_FACTOR } else { 1.0 };
        game.snow.depth = (game.snow.depth - SNOW_MELT_RATE * ambient as f32 * factor * ticks).max(0.0);
        let canopy = CANOPY_SNOW_MELT * ambient as f32 * ticks;
        for entity in game.entities.iter_mut()
            .filter(|e| matches!(e.kind, EntityKind::Tree | EntityKind::Bush)) {
            entity.snow = (entity.snow - canopy).max(0.0);
        }
    }
    prune_snow_tracks(game);
}

// Позиция моба после пропущенных тиков: один вызов C-симуляции по локальной
// карте 9x9 вместо потиковой работы движка.
fn sleep_shift_position(game: &Game, active: &HashSet<(i32, i32)>, occupied: &HashSet<(i32, i32)>,
                         x: i32, y: i32, seed: u64, pursue: bool, steps: u32) -> (i32, i32) {
    let mut tiles = [0u8; 81];
    for dy in -4..=4 {
        for dx in -4..=4 {
            let (Some(nx), Some(ny)) = (x.checked_add(dx), y.checked_add(dy)) else { continue };
            if nx.abs_diff(0) > COORDINATE_LIMIT as u32 || ny.abs_diff(0) > COORDINATE_LIMIT as u32 { continue; }
            if !active.contains(&chunk_of(nx, ny)) || water_at(game, nx, ny) != 0 { continue; }
            if (nx, ny) == (game.x, game.y) || occupied.contains(&(nx, ny)) { continue; }
            tiles[((dy + 4) * 9 + dx + 4) as usize] = 1;
        }
    }
    tiles[40] = 1;
    let cell = unsafe {
        survive_mob_sleep_shift(tiles.as_ptr(), game.x - x, game.y - y, steps,
                                (seed & 0xffff_ffff) as u32, u32::from(pursue))
    };
    if (0..81).contains(&cell) && tiles[cell as usize] != 0 {
        let ox = cell % 9 - 4;
        let oy = cell / 9 - 4;
        if let (Some(nx), Some(ny)) = (x.checked_add(ox), y.checked_add(oy)) {
            return (nx, ny);
        }
    }
    (x, y)
}

// Телепортация мобов на утро: каждый моб сдвигается C-симуляцией на число
// пропущенных тиков (животные бродят, враждебные тянутся к палатке), при
// этом последовательно обновляется занятость клеток, чтобы никто не слипся.
fn sleep_shift_mobs(game: &mut Game, steps: u64) {
    let active: HashSet<_> = game.generated_chunks.iter().copied().collect();
    let simulated = u32::try_from(steps).unwrap_or(u32::MAX);
    let mut occupied: HashSet<(i32, i32)> = game.entities.iter().map(|e| (e.x, e.y))
        .chain(game.hostiles.iter().map(|m| (m.x, m.y)))
        .chain(game.campfires.iter().map(|f| (f.x, f.y)))
        .chain(game.boats.iter().map(|b| (b.x, b.y)))
        .chain(game.chests.iter().map(|c| (c.x, c.y)))
        .chain(game.tents.iter().map(|t| (t.x, t.y)))
        .chain(std::iter::once((game.x, game.y)))
        .collect();
    let mut moves: Vec<(usize, i32, i32)> = Vec::new();
    for (index, entity) in game.entities.iter().enumerate() {
        if entity.kind != EntityKind::Animal || !active.contains(&chunk_of(entity.x, entity.y)) { continue; }
        let (x, y) = (entity.x, entity.y);
        occupied.remove(&(x, y));
        let seed = noise(game.seed ^ (index as u64) ^ 0x736c_6565, x, y);
        let (nx, ny) = sleep_shift_position(game, &active, &occupied, x, y, seed, false, simulated);
        occupied.insert((nx, ny));
        moves.push((index, nx, ny));
    }
    for (index, nx, ny) in moves {
        game.entities[index].x = nx;
        game.entities[index].y = ny;
    }
    let mut moves: Vec<(usize, i32, i32)> = Vec::new();
    for (index, mob) in game.hostiles.iter().enumerate() {
        if !active.contains(&chunk_of(mob.x, mob.y)) { continue; }
        let (x, y) = (mob.x, mob.y);
        occupied.remove(&(x, y));
        let seed = noise(game.seed ^ mob.id ^ 0x736c_6565, x, y);
        let (nx, ny) = sleep_shift_position(game, &active, &occupied, x, y, seed, true, simulated);
        occupied.insert((nx, ny));
        moves.push((index, nx, ny));
    }
    for (index, nx, ny) in moves {
        game.hostiles[index].x = nx;
        game.hostiles[index].y = ny;
        game.hostiles[index].last_dir = 0;
    }
}

fn apply_action(game: &mut Game, action: &str) -> Result<(), String> {
    if ![1, 2].contains(&game.version) || (game.version == 2 && game.generated_chunks.is_empty()) ||
        game.health > 100 || game.hunger > 100 ||
        game.x.abs_diff(0) > COORDINATE_LIMIT as u32 || game.y.abs_diff(0) > COORDINATE_LIMIT as u32 ||
        game.generated_chunks.iter().any(|&(x, y)| x.abs_diff(0) > COORDINATE_LIMIT as u32 / 8 + 4 || y.abs_diff(0) > COORDINATE_LIMIT as u32 / 8 + 4) ||
        game.cached_chunks.iter().any(|c| c.x.abs_diff(0) > COORDINATE_LIMIT as u32 / 8 + 4 || c.y.abs_diff(0) > COORDINATE_LIMIT as u32 / 8 + 4) ||
        game.entities.iter().any(|e| e.x.abs_diff(0) > COORDINATE_LIMIT as u32 + 32 || e.y.abs_diff(0) > COORDINATE_LIMIT as u32 + 32 ||
            (e.kind != EntityKind::Tree && e.autumn_color.is_some())) ||
        game.mining.iter().any(|m| m.hits == 0 || m.hits >= 5 ||
            !game.entities.iter().any(|e| matches!(e.kind, EntityKind::Tree | EntityKind::Stone | EntityKind::IronOre | EntityKind::CoalOre) && e.x == m.x && e.y == m.y)) {
        return Err("invalid or unsupported game save".into());
    }
    let mut unique = HashSet::new();
    if game.generated_chunks.iter().any(|c| !unique.insert(*c)) ||
        game.cached_chunks.iter().any(|c| !unique.insert((c.x, c.y))) {
        return Err("duplicate chunk coordinates".into());
    }
    migrate_terrain(game);
    deduplicate_game(game);
    // Старые сохранения с остриженной овцой без таймера получают полный срок отрастания.
    for entity in game.entities.iter_mut().filter(|entity| entity.kind == EntityKind::Animal) {
        if entity.sheared && entity.sheared_ticks == 0 {
            entity.sheared_ticks = WOOL_REGROW_TICKS;
        } else if !entity.sheared {
            entity.sheared_ticks = 0;
        }
    }
    validate_metadata(game)?;
    if action == "inspect" {
        // Validate unloaded records too; ordinary ticks need not decompress the world.
        for chunk in &game.cached_chunks { decode_chunk(chunk)?; }
    }
    generate_nearby(game)?;
    if action == "inspect" {
        return Ok(());
    }
    if action == "respawn" {
        if game.health != 0 { return Err("player is alive".into()); }
        game.in_boat = false;
        game.x = 16;
        game.y = 8;
        generate_nearby(game)?;
        let spawn = (0i32..=15).flat_map(|r| (-r..=r).flat_map(move |dy|
            (-r..=r).filter(move |dx| dx.abs().max(dy.abs()) == r).map(move |dx| (16 + dx, 8 + dy))))
            .find(|&(x, y)| water_at(game, x, y) == 0 &&
                !game.entities.iter().any(|e| (e.x, e.y) == (x, y)) &&
                !game.hostiles.iter().any(|e| (e.x, e.y) == (x, y)) &&
                !game.campfires.iter().any(|f| (f.x, f.y) == (x, y)) &&
                !game.boats.iter().any(|b| (b.x, b.y) == (x, y)) &&
                !game.chests.iter().any(|c| (c.x, c.y) == (x, y)) &&
                !game.tents.iter().any(|t| (t.x, t.y) == (x, y)))
            .ok_or("no safe spawn position")?;
        (game.x, game.y) = spawn;
        game.health = 100;
        game.hunger = 100;
        game.climate_exposure = 0;
        game.in_tent = false;
        for tent in &mut game.tents { tent.occupied = false; }
        game.message = "Вы возродились.".into();
        generate_nearby(game)?;
        return Ok(());
    }
    if game.health == 0 {
        game.message = "Персонаж погиб. Вернитесь к списку миров.".into();
        return Ok(());
    }
    if action == "tick" {
        tick(game)?;
        return Ok(());
    }
    let hostile_target = (action.starts_with("attack:") || action.starts_with("attack_")) &&
        target_position(action).ok().is_some_and(|pos| game.hostiles.iter().any(|mob| (mob.x, mob.y) == pos));
    if game.world_rules.as_ref().is_some_and(|r| r.game_mode == "Приключение") &&
        (action == "gather" || action.starts_with("harvest:") || action.starts_with("mine") ||
         ((action.starts_with("attack:") || action.starts_with("attack_")) && !hostile_target)) {
        return Err("Добыча ресурсов недоступна в режиме приключения.".into());
    }

    let mut advance = true;
    let mut moved = false;
    match action {
        "up" | "down" | "left" | "right" | "up_left" | "up_right" | "down_left" | "down_right" => {
            if game.in_tent { return Err("you are inside the tent".into()); }
            let (dx, dy) = match action {
                "up" => (0, -1), "down" => (0, 1),
                "left" => (-1, 0), "right" => (1, 0),
                "up_left" => (-1, -1), "up_right" => (1, -1),
                "down_left" => (-1, 1), _ => (1, 1),
            };
            let nx = game.x.checked_add(dx).ok_or("world coordinate overflow")?;
            let ny = game.y.checked_add(dy).ok_or("world coordinate overflow")?;
            if nx.abs_diff(0) > COORDINATE_LIMIT as u32 || ny.abs_diff(0) > COORDINATE_LIMIT as u32 {
                return Err("world coordinate limit reached".into());
            }
            let allowed = if game.in_boat {
                let occupied = collides_at(game, BOAT_COLLISION_LOCAL, nx, ny, Some((game.x, game.y)));
                (unsafe { survive_boat_can_move(dx, dy, u32::from(game.inventory.oar > 0),
                    u32::from(water_at(game, nx, ny) != 0), u32::from(occupied)) }) == 1
            } else {
                !movement_blocked(game, game.x, game.y, nx, ny, PLAYER_COLLISION_LOCAL)
            };
            if allowed {
                let old_chunk = chunk_of(game.x, game.y);
                if game.in_boat {
                    let boat = game.boats.iter_mut().find(|b| (b.x, b.y) == (game.x, game.y))
                        .ok_or("occupied boat not found")?;
                    boat.x = nx;
                    boat.y = ny;
                }
                game.x = nx;
                game.y = ny;
                moved = true;
                record_snow_track(game, nx, ny, dx, dy, 0);
                if chunk_of(nx, ny) != old_chunk {
                    generate_nearby(game)?;
                }
            } else {
                advance = false;
            }
        }
        "gather" => {
            let index = game.entities.iter().position(|e| {
                (e.kind == EntityKind::Bush || e.kind == EntityKind::Stone) &&
                    (i64::from(e.x) - i64::from(game.x)).abs() + (i64::from(e.y) - i64::from(game.y)).abs() <= 1
            });
            if let Some(index) = index {
                let entity = game.entities.remove(index);
                match entity.kind {
                    EntityKind::Bush => {
                        game.inventory.berries = game.inventory.berries.checked_add(3).ok_or("berries overflow")?;
                        game.message = "Собраны ягоды.".into();
                    }
                    EntityKind::Stone => {
                        game.inventory.stone = game.inventory.stone.checked_add(2).ok_or("stone overflow")?;
                        game.mining.retain(|m| m.x != entity.x || m.y != entity.y);
                        game.message = "Собран камень.".into();
                    }
                    _ => return Err("invalid gather target".into()),
                }
            } else {
                game.message = "Рядом нет ресурсов.".into();
                advance = false;
            }
        }
        "eat" | "eat_berries" | "eat_apples" => {
            if action != "eat_apples" && game.inventory.berries > 0 {
                game.inventory.berries -= 1;
                game.hunger = (game.hunger + 12).min(100);
                game.message = "Съедены ягоды.".into();
            } else if action != "eat_berries" && game.inventory.apples > 0 {
                game.inventory.apples -= 1;
                game.hunger = (game.hunger + 20).min(100);
                game.message = "Съедено яблоко.".into();
            } else {
                game.message = "Нет еды в инвентаре.".into();
                advance = false;
            }
        }
        "eat_raw_meat" | "eat_cooked_meat" => {
            let (food, amount) = if action == "eat_raw_meat" {
                (&mut game.inventory.raw_meat, 8)
            } else {
                (&mut game.inventory.cooked_meat, 25)
            };
            if *food == 0 { return Err("food not owned".into()); }
            *food -= 1;
            game.hunger = (game.hunger + amount).min(100);
            game.message = "Еда съедена.".into();
        }
        "craft_planks" => {
            if game.inventory.wood < 1 { return Err("not enough wood".into()); }
            game.inventory.planks = game.inventory.planks.checked_add(4).ok_or("planks overflow")?;
            game.inventory.wood -= 1;
        }
        "craft_campfire" => {
            if game.inventory.planks < 3 || game.inventory.stone < 2 { return Err("not enough resources".into()); }
            game.inventory.campfire = game.inventory.campfire.checked_add(1).ok_or("campfire overflow")?;
            game.inventory.planks -= 3;
            game.inventory.stone -= 2;
        }
        "craft_lighter" => {
            if game.inventory.lighter > 0 { return Err("lighter already owned".into()); }
            if game.inventory.planks < 1 || game.inventory.stone < 1 { return Err("not enough resources".into()); }
            game.inventory.lighter = game.inventory.lighter.checked_add(1).ok_or("lighter overflow")?;
            game.inventory.planks -= 1;
            game.inventory.stone -= 1;
        }
        "craft_iron_axe" | "craft_iron_pickaxe" => {
            let (iron, wood, owned) = if action == "craft_iron_axe" {
                (2, 3, game.inventory.iron_axe)
            } else {
                (3, 2, game.inventory.iron_pickaxe)
            };
            if owned > 0 { return Err("iron tool already owned".into()); }
            if game.inventory.iron < iron || game.inventory.wood < wood {
                return Err("not enough resources".into());
            }
            game.inventory.iron -= iron;
            game.inventory.wood -= wood;
            if action == "craft_iron_axe" { game.inventory.iron_axe = 1; }
            else { game.inventory.iron_pickaxe = 1; }
        }
        "craft_oar" => {
            if game.inventory.planks < 2 { return Err("not enough planks".into()); }
            game.inventory.oar = game.inventory.oar.checked_add(1).ok_or("oar overflow")?;
            game.inventory.planks -= 2;
        }
        "craft_boat" => {
            if game.inventory.planks < 5 || game.inventory.oar < 1 { return Err("not enough resources".into()); }
            game.inventory.boat = game.inventory.boat.checked_add(1).ok_or("boat overflow")?;
            game.inventory.planks -= 5;
            game.inventory.oar -= 1;
        }
        "craft_chest" => {
            if game.inventory.planks < 8 { return Err("not enough planks".into()); }
            game.inventory.chest = game.inventory.chest.checked_add(1).ok_or("chest overflow")?;
            game.inventory.planks -= 8;
        }
        // Факелы: уголь + доска — четыре штуки, как в Minecraft.
        "craft_torch" => {
            if game.inventory.coal < 1 || game.inventory.planks < 1 { return Err("not enough resources".into()); }
            game.inventory.torch = game.inventory.torch.checked_add(4).ok_or("torch overflow")?;
            game.inventory.coal -= 1;
            game.inventory.planks -= 1;
        }
        // Палатка: пять шерсти треугольником (3 сверху, 1 в центре, 1 снизу).
        "craft_tent" => {
            if game.inventory.wool < 5 { return Err("not enough wool".into()); }
            game.inventory.tent = game.inventory.tent.checked_add(1).ok_or("tent overflow")?;
            game.inventory.wool -= 5;
        }
        _ if action.starts_with("place_boat:") => {
            let (x, y) = target_position(action)?;
            if !adjacent(game, x, y) || water_at(game, x, y) == 0 || game.in_boat ||
                game.entities.iter().any(|e| (e.x, e.y) == (x, y)) ||
                game.hostiles.iter().any(|e| (e.x, e.y) == (x, y)) ||
                game.campfires.iter().any(|f| (f.x, f.y) == (x, y)) ||
                game.boats.iter().any(|b| (b.x, b.y) == (x, y)) ||
                game.chests.iter().any(|c| (c.x, c.y) == (x, y)) ||
                game.tents.iter().any(|t| (t.x, t.y) == (x, y)) {
                return Err("boat placement unavailable".into());
            }
            if game.inventory.boat == 0 { return Err("boat not owned".into()); }
            game.inventory.boat -= 1;
            game.boats.push(Boat { x, y });
        }
        _ if action.starts_with("board_boat:") => {
            let (x, y) = target_position(action)?;
            if game.in_boat || !adjacent(game, x, y) ||
                !game.boats.iter().any(|b| (b.x, b.y) == (x, y)) {
                return Err("boat boarding unavailable".into());
            }
            game.x = x;
            game.y = y;
            game.in_boat = true;
        }
        "leave_boat" => {
            if !game.in_boat { return Err("not in boat".into()); }
            let target = [(0, -1), (-1, 0), (1, 0), (0, 1)].into_iter().filter_map(|(dx, dy)|
                Some((game.x.checked_add(dx)?, game.y.checked_add(dy)?))).find(|&(x, y)|
                x.abs_diff(0) <= COORDINATE_LIMIT as u32 && y.abs_diff(0) <= COORDINATE_LIMIT as u32 &&
                water_at(game, x, y) == 0 && !game.entities.iter().any(|e| (e.x, e.y) == (x, y)) &&
                !game.hostiles.iter().any(|e| (e.x, e.y) == (x, y)) &&
                !game.campfires.iter().any(|f| (f.x, f.y) == (x, y)) &&
                !game.boats.iter().any(|b| (b.x, b.y) == (x, y)) &&
                !game.chests.iter().any(|c| (c.x, c.y) == (x, y)) &&
                !game.tents.iter().any(|t| (t.x, t.y) == (x, y)))
                .ok_or("no free shore next to boat")?;
            game.x = target.0;
            game.y = target.1;
            game.in_boat = false;
        }
        _ if action.starts_with("attack:") || action.starts_with("attack_axe:") ||
             action.starts_with("attack_pickaxe:") || action.starts_with("attack_iron_axe:") ||
             action.starts_with("attack_iron_pickaxe:") => {
            let (x, y) = target_position(action)?;
            let damage = if action.starts_with("attack_iron_axe:") {
                if game.inventory.iron_axe == 0 { return Err("iron axe not owned".into()); }
                3
            } else if action.starts_with("attack_iron_pickaxe:") {
                if game.inventory.iron_pickaxe == 0 { return Err("iron pickaxe not owned".into()); }
                2
            } else if action.starts_with("attack_axe:") {
                if game.inventory.axe == 0 { return Err("axe not owned".into()); }
                2
            } else if action.starts_with("attack_pickaxe:") {
                if game.inventory.pickaxe == 0 { return Err("pickaxe not owned".into()); }
                2
            } else { 1 };
            if !adjacent(game, x, y) { return Err("animal is out of reach".into()); }
            if let Some(index) = game.hostiles.iter().position(|mob| (mob.x, mob.y) == (x, y)) {
                if game.hostiles[index].health <= damage { game.hostiles.remove(index); }
                else { game.hostiles[index].health -= damage; }
            } else {
                let index = game.entities.iter().position(|e| e.kind == EntityKind::Animal && (e.x, e.y) == (x, y))
                    .ok_or("animal not found")?;
                let health = game.entities[index].health;
                if health <= damage {
                    let animal = game.entities.remove(index);
                    game.inventory.raw_meat = game.inventory.raw_meat.checked_add(1).ok_or("raw meat overflow")?;
                    if animal.cow {
                        game.inventory.leather = game.inventory.leather.checked_add(2).ok_or("leather overflow")?;
                    }
                } else {
                    game.entities[index].health -= damage;
                    game.entities[index].scared = 5;
                    game.entities[index].grazing = false;
                }
            }
        }
        _ if action.starts_with("place_fire:") => {
            let (x, y) = target_position(action)?;
            if !adjacent(game, x, y) { return Err("fire position is out of reach".into()); }
            if x.abs_diff(0) > COORDINATE_LIMIT as u32 || y.abs_diff(0) > COORDINATE_LIMIT as u32 {
                return Err("world coordinate limit reached".into());
            }
            if game.inventory.campfire == 0 { return Err("campfire not owned".into()); }
            if water_at(game, x, y) != 0 || game.entities.iter().any(|e| (e.x, e.y) == (x, y)) ||
                game.hostiles.iter().any(|e| (e.x, e.y) == (x, y)) ||
                game.campfires.iter().any(|f| (f.x, f.y) == (x, y)) ||
                game.boats.iter().any(|b| (b.x, b.y) == (x, y)) ||
                game.chests.iter().any(|c| (c.x, c.y) == (x, y)) ||
                game.tents.iter().any(|t| (t.x, t.y) == (x, y)) {
                return Err("fire position is occupied".into());
            }
            game.inventory.campfire -= 1;
            game.campfires.push(Campfire { x, y, lit: false, cooking: None });
        }
        _ if action.starts_with("place_chest:") => {
            let (x, y) = target_position(action)?;
            if !adjacent(game, x, y) { return Err("chest position is out of reach".into()); }
            if x.abs_diff(0) > COORDINATE_LIMIT as u32 || y.abs_diff(0) > COORDINATE_LIMIT as u32 {
                return Err("world coordinate limit reached".into());
            }
            if game.inventory.chest == 0 { return Err("chest not owned".into()); }
            if water_at(game, x, y) != 0 || game.entities.iter().any(|e| (e.x, e.y) == (x, y)) ||
                game.hostiles.iter().any(|e| (e.x, e.y) == (x, y)) ||
                game.campfires.iter().any(|f| (f.x, f.y) == (x, y)) ||
                game.boats.iter().any(|b| (b.x, b.y) == (x, y)) ||
                game.chests.iter().any(|c| (c.x, c.y) == (x, y)) ||
                game.tents.iter().any(|t| (t.x, t.y) == (x, y)) {
                return Err("chest position is occupied".into());
            }
            game.inventory.chest -= 1;
            game.chests.push(Chest { x, y, items: BTreeMap::new() });
        }
        _ if action.starts_with("place_tent:") => {
            let (x, y) = target_position(action)?;
            if !adjacent(game, x, y) { return Err("tent position is out of reach".into()); }
            if x.abs_diff(0) > COORDINATE_LIMIT as u32 || y.abs_diff(0) > COORDINATE_LIMIT as u32 {
                return Err("world coordinate limit reached".into());
            }
            if game.inventory.tent == 0 { return Err("tent not owned".into()); }
            if water_at(game, x, y) != 0 || game.entities.iter().any(|e| (e.x, e.y) == (x, y)) ||
                game.hostiles.iter().any(|e| (e.x, e.y) == (x, y)) ||
                game.campfires.iter().any(|f| (f.x, f.y) == (x, y)) ||
                game.tents.iter().any(|t| (t.x, t.y) == (x, y)) ||
                game.boats.iter().any(|b| (b.x, b.y) == (x, y)) ||
                game.chests.iter().any(|c| (c.x, c.y) == (x, y)) {
                return Err("tent position is occupied".into());
            }
            game.inventory.tent -= 1;
            game.tents.push(Tent { x, y, occupied: false });
        }
        _ if action.starts_with("take_tent:") => {
            let (x, y) = target_position(action)?;
            if !adjacent(game, x, y) { return Err("tent is out of reach".into()); }
            let index = game.tents.iter().position(|t| (t.x, t.y) == (x, y))
                .ok_or("tent not found")?;
            if game.tents[index].occupied || game.in_tent { return Err("tent is occupied".into()); }
            game.tents.remove(index);
            game.inventory.tent = game.inventory.tent.checked_add(1).ok_or("tent overflow")?;
            game.message = "Палатка собрана.".into();
        }
        _ if action.starts_with("enter_tent:") => {
            let (x, y) = target_position(action)?;
            if !adjacent(game, x, y) { return Err("tent is out of reach".into()); }
            if game.in_tent { return Err("already inside the tent".into()); }
            let index = game.tents.iter().position(|t| (t.x, t.y) == (x, y))
                .ok_or("tent not found")?;
            if game.tents[index].occupied { return Err("tent is occupied".into()); }
            game.tents[index].occupied = true;
            game.in_tent = true;
            game.message = "Вы забрались в палатку.".into();
        }
        _ if action.starts_with("sleep:") => {
            let (x, y) = target_position(action)?;
            if !game.in_tent { return Err("not inside the tent".into()); }
            if !adjacent(game, x, y) { return Err("tent is out of reach".into()); }
            let index = game.tents.iter().position(|t| (t.x, t.y) == (x, y) && t.occupied)
                .ok_or("tent not found")?;
            let steps = u64::from(game.sleep_ticks.min(MAX_SLEEP_TICKS));
            fast_forward_sleep(game, steps);
            game.tents[index].occupied = false;
            game.in_tent = false;
            game.message = "Вы проснулись.".into();
        }
        _ if action.starts_with("light_fire:") || action.starts_with("cook_fire:") ||
             action.starts_with("take_fire:") || action.starts_with("douse_fire:") => {
            let (x, y) = target_position(action)?;
            if !adjacent(game, x, y) { return Err("fire is out of reach".into()); }
            let i = game.campfires.iter().position(|f| (f.x, f.y) == (x, y)).ok_or("fire not found")?;
            if action.starts_with("light_fire:") {
                if game.inventory.lighter == 0 { return Err("lighter not owned".into()); }
                if game.campfires[i].lit { return Err("fire already lit".into()); }
                game.campfires[i].lit = true;
                game.message = "Костёр зажжён.".into();
            } else if action.starts_with("douse_fire:") {
                if game.inventory.lighter == 0 { return Err("lighter not owned".into()); }
                if !game.campfires[i].lit { return Err("fire is not lit".into()); }
                game.campfires[i].lit = false;
                game.campfires[i].cooking = None;
                game.message = "Костёр потушен.".into();
            } else if action.starts_with("cook_fire:") {
                if !game.campfires[i].lit || game.campfires[i].cooking.is_some() {
                    return Err("fire is not ready to cook".into());
                }
                if game.inventory.raw_meat == 0 { return Err("raw meat not owned".into()); }
                game.inventory.raw_meat -= 1;
                game.campfires[i].cooking = Some(5);
            } else {
                if game.campfires[i].cooking != Some(0) { return Err("food is not ready".into()); }
                game.inventory.cooked_meat = game.inventory.cooked_meat.checked_add(1).ok_or("cooked meat overflow")?;
                game.campfires[i].cooking = None;
            }
        }
        "craft_shears" => {
            if game.inventory.shears > 0 {
                game.message = "Ножницы уже созданы.".into();
                advance = false;
            } else if game.inventory.iron >= 2 {
                game.inventory.iron -= 2;
                game.inventory.shears = 1;
                game.message = "Созданы ножницы.".into();
            } else {
                game.message = "Для ножниц нужны 2 слитка железа.".into();
                advance = false;
            }
        }
        "craft_wool_helmet" | "craft_wool_chestplate" | "craft_wool_leggings" | "craft_wool_boots" => {
            let (cost, owned, created, already, missing) = match action {
                "craft_wool_helmet" => (5, game.inventory.wool_helmet,
                    "Создан шерстяной шлем.", "Шерстяной шлем уже создан.",
                    "Для шерстяного шлема нужно 5 шерсти."),
                "craft_wool_chestplate" => (8, game.inventory.wool_chestplate,
                    "Создан шерстяной нагрудник.", "Шерстяной нагрудник уже создан.",
                    "Для шерстяного нагрудника нужно 8 шерсти."),
                "craft_wool_leggings" => (7, game.inventory.wool_leggings,
                    "Созданы шерстяные штаны.", "Шерстяные штаны уже созданы.",
                    "Для шерстяных штанов нужно 7 шерсти."),
                _ => (4, game.inventory.wool_boots,
                    "Созданы шерстяные ботинки.", "Шерстяные ботинки уже созданы.",
                    "Для шерстяных ботинок нужно 4 шерсти."),
            };
            if owned > 0 {
                game.message = already.into();
                advance = false;
            } else if game.inventory.wool >= cost {
                game.inventory.wool -= cost;
                match action {
                    "craft_wool_helmet" => game.inventory.wool_helmet = 1,
                    "craft_wool_chestplate" => game.inventory.wool_chestplate = 1,
                    "craft_wool_leggings" => game.inventory.wool_leggings = 1,
                    _ => game.inventory.wool_boots = 1,
                }
                game.message = created.into();
            } else {
                game.message = missing.into();
                advance = false;
            }
        }
        "craft" => {
            if game.inventory.axe > 0 {
                game.message = "Топор уже создан.".into();
                advance = false;
            } else if game.inventory.wood >= 3 && game.inventory.stone >= 2 {
                game.inventory.wood -= 3;
                game.inventory.stone -= 2;
                game.inventory.axe = 1;
                game.message = "Создан каменный топор: теперь дерево даёт больше древесины.".into();
            } else {
                game.message = "Для топора нужны 3 древесины и 2 камня.".into();
                advance = false;
            }
        }
        "craft_pickaxe" => {
            if game.inventory.pickaxe > 0 {
                game.message = "Кирка уже создана.".into();
                advance = false;
            } else if game.inventory.stone >= 3 && game.inventory.wood >= 2 {
                game.inventory.stone -= 3;
                game.inventory.wood -= 2;
                game.inventory.pickaxe = 1;
                game.message = "Создана каменная кирка.".into();
            } else {
                game.message = "Для кирки нужны 3 камня и 2 древесины.".into();
                advance = false;
            }
        }
        _ if action.starts_with("milk:") => {
            let (x, y) = target_position(action)?;
            if !adjacent(game, x, y) { return Err("cow is out of reach".into()); }
            if game.inventory.bucket == 0 { return Err("bucket not owned".into()); }
            if !game.entities.iter().any(|e| e.kind == EntityKind::Animal && e.cow && (e.x, e.y) == (x, y)) {
                return Err("cow not found".into());
            }
            game.inventory.milk_bucket = game.inventory.milk_bucket.checked_add(1).ok_or("milk overflow")?;
            game.inventory.bucket -= 1;
            game.message = "Корову подоили.".into();
        }
        "drink_milk" => {
            if game.inventory.milk_bucket == 0 { return Err("milk not owned".into()); }
            game.inventory.bucket = game.inventory.bucket.checked_add(1).ok_or("bucket overflow")?;
            game.inventory.milk_bucket -= 1;
            game.hunger = (game.hunger + 10).min(100);
            game.message = "Молоко выпито.".into();
        }
        "craft_bucket" => {
            if game.inventory.iron < 3 { return Err("not enough iron".into()); }
            game.inventory.bucket = game.inventory.bucket.checked_add(1).ok_or("bucket overflow")?;
            game.inventory.iron -= 3;
            game.message = "Создано ведро.".into();
        }
        "craft_bag" => {
            if game.inventory.bag > 0 {
                game.message = "Сумка уже создана.".into();
                advance = false;
            } else if game.inventory.leather >= 6 {
                game.inventory.leather -= 6;
                game.inventory.bag = 1;
                game.message = "Создана сумка.".into();
            } else {
                game.message = "Для сумки нужно 6 кожи.".into();
                advance = false;
            }
        }
        // Стрижка овцы (животного) ножницами: даёт шерсть, животное становится стриженым.
        _ if action.starts_with("shear:") => {
            let (x, y) = target_position(action)?;
            if !adjacent(game, x, y) { return Err("animal is out of reach".into()); }
            if game.inventory.shears == 0 { return Err("shears not owned".into()); }
            let index = game.entities.iter()
                .position(|e| e.kind == EntityKind::Animal && !e.cow && e.x == x && e.y == y)
                .ok_or("animal not found")?;
            if game.entities[index].sheared {
                game.message = "Овца уже острижена.".into();
                advance = false;
            } else {
                let amount = 1 + (game.entities[index].id.unwrap_or(1) % 3) as u32;
                game.inventory.wool = game.inventory.wool.checked_add(amount).ok_or("wool overflow")?;
                game.entities[index].sheared = true;
                game.entities[index].sheared_ticks = WOOL_REGROW_TICKS;
                game.entities[index].scared = 5;
                game.entities[index].grazing = false;
                game.message = "Получена шерсть.".into();
            }
        }
        // Harvest yields three berries, matching the existing gather action.
        _ if action.starts_with("harvest:") => {
            let (x, y) = target_position(action)?;
            if !within_reach(game, x, y) { return Err("bush is out of reach".into()); }
            let index = game.entities.iter().position(|e| e.kind == EntityKind::Bush && e.x == x && e.y == y)
                .ok_or("bush not found")?;
            let berries = game.inventory.berries.checked_add(3).ok_or("berries overflow")?;
            game.inventory.berries = berries;
            game.entities.remove(index);
            game.message = "Собраны ягоды.".into();
        }
        // The caller selects mine_pickaxe only for a selected hotbar pickaxe;
        // the engine verifies ownership but does not store hotbar selection.
        _ if action.starts_with("mine:") || action.starts_with("mine_pickaxe:") || action.starts_with("mine_iron_pickaxe:") => {
            let iron_pickaxe = action.starts_with("mine_iron_pickaxe:");
            let use_pickaxe = action.starts_with("mine_pickaxe:") || iron_pickaxe;
            if iron_pickaxe && game.inventory.iron_pickaxe == 0 {
                return Err("iron pickaxe not owned".into());
            }
            if !iron_pickaxe && use_pickaxe && game.inventory.pickaxe == 0 {
                return Err("pickaxe not owned".into());
            }
            let (x, y) = target_position(action)?;
            if !within_reach(game, x, y) { return Err("target is out of reach".into()); }
            let index = game.entities.iter().position(|e| matches!(e.kind, EntityKind::Tree | EntityKind::Stone | EntityKind::IronOre | EntityKind::CoalOre) && e.x == x && e.y == y)
                .ok_or("mineable entity not found")?;
            let kind = game.entities[index].kind;
            let progress = game.mining.iter().position(|m| m.x == x && m.y == y);
            let hits = progress.map_or(1, |i| game.mining[i].hits + 1);
            let required = if matches!(kind, EntityKind::Stone | EntityKind::IronOre | EntityKind::CoalOre) && iron_pickaxe { 1 }
                else if matches!(kind, EntityKind::Stone | EntityKind::IronOre | EntityKind::CoalOre) && use_pickaxe { 2 } else { 5 };
            if hits >= required {
                if kind == EntityKind::Tree {
                    game.inventory.wood = game.inventory.wood.checked_add(if game.inventory.axe > 0 || game.inventory.iron_axe > 0 { 4 } else { 2 }).ok_or("wood overflow")?;
                    game.inventory.apples = game.inventory.apples.checked_add(1).ok_or("apple overflow")?;
                    game.message = "Получены древесина и яблоко.".into();
                } else {
                    // A completed stone always yields two stone, as in gather.
                    game.inventory.stone = game.inventory.stone.checked_add(2).ok_or("stone overflow")?;
                    if kind == EntityKind::IronOre {
                        game.inventory.iron = game.inventory.iron.checked_add(1).ok_or("iron overflow")?;
                        game.message = "Собран камень.".into();
                    } else if kind == EntityKind::CoalOre {
                        game.inventory.coal = game.inventory.coal.checked_add(1).ok_or("coal overflow")?;
                        game.message = "Добыт уголь.".into();
                    } else {
                        game.message = "Собран камень.".into();
                    }
                }
                game.entities.remove(index);
                if let Some(i) = progress { game.mining.remove(i); }
            } else if let Some(i) = progress {
                game.mining[i].hits = hits;
            } else {
                game.mining.push(MiningProgress { x, y, hits });
            }
        }
        _ => return Err(format!("unknown action: {action}")),
    }
    if advance {
        game.turn = game.turn.saturating_add(1);
        if game.turn % HUNGER_ACTION_INTERVAL == 0 {
            game.hunger = game.hunger.saturating_sub(1);
        }
        if game.hunger == 0 {
            game.health = game.health.saturating_sub(2);
        }
        // Movement has already updated the active window if its center changed.
        // Other actions may change position (e.g. boarding or leaving a boat).
        if !moved { generate_nearby(game)?; }
    }
    Ok(())
}

pub fn new_game(ruby: &Ruby, seed: u64) -> Result<String, Error> {
    let game = initial_game(seed).map_err(|e| Error::new(ruby.exception_runtime_error(), e))?;
    serde_json::to_string(&game)
        .map_err(|e| Error::new(ruby.exception_runtime_error(), e.to_string()))
}

pub fn new_configured_game(ruby: &Ruby, seed: u64, settings: String) -> Result<String, Error> {
    let rules: WorldRules = serde_json::from_str(&settings)
        .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))?;
    rules.validate().map_err(|e| Error::new(ruby.exception_arg_error(), e))?;
    let game = initial_game_with_rules(seed, Some(rules))
        .map_err(|e| Error::new(ruby.exception_runtime_error(), e))?;
    serde_json::to_string(&game).map_err(|e| Error::new(ruby.exception_runtime_error(), e.to_string()))
}

pub fn compress_chunk_data(ruby: &Ruby, data: String) -> Result<String, Error> {
    if data.len() % 2 != 0 || data.len() > 2_000_000 {
        return Err(Error::new(ruby.exception_arg_error(), "invalid chunk data"));
    }
    let bytes = data.as_bytes().chunks_exact(2).map(|pair| {
        let digit = |b: u8| (b as char).to_digit(16).ok_or("invalid chunk data");
        Ok((digit(pair[0])? * 16 + digit(pair[1])?) as u8)
    }).collect::<Result<Vec<_>, &str>>()
        .map_err(|error| Error::new(ruby.exception_arg_error(), error))?;
    let mut encoder = ZlibEncoder::new(Vec::new(), Compression::fast());
    encoder.write_all(&bytes).map_err(|e| Error::new(ruby.exception_runtime_error(), e.to_string()))?;
    let compressed = encoder.finish().map_err(|e| Error::new(ruby.exception_runtime_error(), e.to_string()))?;
    Ok(compressed.iter().map(|b| format!("{b:02x}")).collect())
}

// Ищет ключи верхнего уровня JSON-объекта без построения промежуточного дерева.
fn json_has_top_level_keys(state: &str, keys: &[&str]) -> Vec<bool> {
    let bytes = state.as_bytes();
    let mut found = vec![false; keys.len()];
    let mut i = 0;
    while i < bytes.len() && bytes[i] != b'{' {
        i += 1;
    }
    if i >= bytes.len() {
        return found;
    }
    i += 1;
    while i < bytes.len() {
        while i < bytes.len() && bytes[i].is_ascii_whitespace() {
            i += 1;
        }
        if i >= bytes.len() || bytes[i] == b'}' {
            break;
        }
        if bytes[i] == b',' {
            i += 1;
            continue;
        }
        if bytes[i] != b'"' {
            break;
        }
        let key_start = i + 1;
        i += 1;
        while i < bytes.len() && bytes[i] != b'"' {
            if bytes[i] == b'\\' {
                i += 1;
            }
            i += 1;
        }
        if i >= bytes.len() {
            break;
        }
        let key = &state[key_start..i];
        i += 1;
        for (index, expected) in keys.iter().enumerate() {
            if key == *expected {
                found[index] = true;
            }
        }
        while i < bytes.len() && bytes[i].is_ascii_whitespace() {
            i += 1;
        }
        if i < bytes.len() && bytes[i] == b':' {
            i += 1;
        }
        while i < bytes.len() && bytes[i].is_ascii_whitespace() {
            i += 1;
        }
        let mut depth = 0usize;
        let mut in_string = false;
        let mut escaped = false;
        while i < bytes.len() {
            let byte = bytes[i];
            if in_string {
                if escaped {
                    escaped = false;
                } else if byte == b'\\' {
                    escaped = true;
                } else if byte == b'"' {
                    in_string = false;
                    if depth == 0 {
                        i += 1;
                        break;
                    }
                }
            } else {
                match byte {
                    b'"' => in_string = true,
                    b'{' | b'[' => depth += 1,
                    b'}' | b']' => {
                        if depth == 0 {
                            break;
                        }
                        depth -= 1;
                        if depth == 0 {
                            i += 1;
                            break;
                        }
                    }
                    b',' if depth == 0 => break,
                    _ => {}
                }
            }
            i += 1;
        }
    }
    found
}

fn parse_game_state(state: &str) -> Result<Game, String> {
    let game: Game = serde_json::from_str(state)
        .map_err(|e| format!("invalid game save: {e}"))?;
    if game.version == 2 {
        let found = json_has_top_level_keys(state, &["cached_chunks", "mining"]);
        if !found[0] || !found[1] {
            return Err("invalid game save: missing chunk data".into());
        }
    }
    Ok(game)
}

pub fn game_action(ruby: &Ruby, state: String, command: String) -> Result<String, Error> {
    let mut game = parse_game_state(&state).map_err(|e| Error::new(ruby.exception_arg_error(), e))?;
    action(&mut game, &command).map_err(|e| Error::new(ruby.exception_arg_error(), e))?;
    serde_json::to_string(&game)
        .map_err(|e| Error::new(ruby.exception_runtime_error(), e.to_string()))
}

const BENCHMARK_COMMANDS: &[&str] = &[
    "right", "right", "right", "right", "right", "right", "right", "right", "right", "right",
    "left", "left", "left", "left", "left", "left", "left", "left", "left", "left",
    "tick",
];

// Same end-to-end path Ruby uses through game_action: parse state, act, serialize.
fn apply_command_roundtrip(state: &str, command: &str) -> Result<String, String> {
    let mut game = parse_game_state(state)?;
    action(&mut game, command)?;
    serde_json::to_string(&game).map_err(|e| e.to_string())
}

pub fn benchmark(ruby: &Ruby, iterations: u64) -> Result<String, Error> {
    let iterations = iterations.clamp(1, 10_000);
    let fail = |message: String| Error::new(ruby.exception_runtime_error(), message);
    let game = initial_game(42).map_err(&fail)?;
    let mut state = serde_json::to_string(&game).map_err(|e| fail(e.to_string()))?;
    for _ in 0..2 {
        for command in BENCHMARK_COMMANDS {
            state = apply_command_roundtrip(&state, command).map_err(&fail)?;
        }
    }
    let started = std::time::Instant::now();
    for _ in 0..iterations {
        for command in BENCHMARK_COMMANDS {
            state = apply_command_roundtrip(&state, command).map_err(&fail)?;
        }
    }
    let seconds = started.elapsed().as_secs_f64();
    let actions = iterations * BENCHMARK_COMMANDS.len() as u64;
    let result = serde_json::json!({
        "actions": actions,
        "seconds": seconds,
        "actions_per_second": actions as f64 / seconds,
        "state_bytes": state.len(),
    });
    Ok(result.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn collision_uses_sprite_geometry_instead_of_whole_tile() {
        let mut game = initial_game(42).unwrap();
        game.entities.clear();
        game.hostiles.clear();
        game.campfires.clear();
        game.boats.clear();
        game.chests.clear();
        game.entities.push(Entity::new(EntityKind::Tree, 17, 8));
        // Столкновение с деревом происходит ровно по геометрии ствола.
        assert!(movement_blocked(&game, 16, 8, 17, 8, PLAYER_COLLISION_LOCAL));
        assert!(!movement_blocked(&game, 16, 8, 16, 9, PLAYER_COLLISION_LOCAL));
        // Формы меньше тайла и не перекрывают соседние клетки.
        let tree = CollisionBox::from_tile(17, 8, entity_collision_local(EntityKind::Tree));
        let player = CollisionBox::from_tile(16, 8, PLAYER_COLLISION_LOCAL);
        assert!(!boxes_overlap(player, tree));
        assert!(tree.width < 1.0 && tree.height < 1.0);
        assert!(player.width < 1.0 && player.height < 1.0);
        // Диагональный шаг рядом с препятствием проверяется по траектории.
        game.entities.clear();
        game.entities.push(Entity::new(EntityKind::Stone, 17, 8));
        assert!(collides_at(&game, PLAYER_COLLISION_LOCAL, 17, 8, None));
        assert!(!collides_at(&game, PLAYER_COLLISION_LOCAL, 17, 9, None));
        // Ступень в свободную клетку рядом с камнем разрешена геометрией.
        assert!(!movement_blocked(&game, 16, 9, 16, 8, PLAYER_COLLISION_LOCAL));
    }

    #[test]
    fn shears_wool_and_wool_armor_set_crafting_and_shearing() {
        let mut game = initial_game(42).unwrap();
        game.entities.clear();
        game.entities.push(Entity::new(EntityKind::Animal, 17, 8));
        game.next_animal_id = 3;
        game.entities[0].id = Some(2);
        game.inventory.iron = 2;
        action(&mut game, "craft_shears").unwrap();
        assert_eq!((game.inventory.iron, game.inventory.shears), (0, 1));
        // Повторный крафт не тратит ресурсы и не двигает ход.
        let turn = game.turn;
        action(&mut game, "craft_shears").unwrap();
        assert_eq!((game.inventory.shears, game.turn), (1, turn));
        action(&mut game, "shear:17:8").unwrap();
        assert!(game.entities[0].sheared);
        assert_eq!(game.entities[0].sheared_ticks, WOOL_REGROW_TICKS);
        // id=2 => 1 + 2 % 3 = 3 шерсти.
        assert_eq!(game.inventory.wool, 3);
        assert_eq!(game.message, "Получена шерсть.");
        let turn = game.turn;
        action(&mut game, "shear:17:8").unwrap();
        assert_eq!(game.inventory.wool, 3);
        assert_eq!(game.message, "Овца уже острижена.");
        assert_eq!(game.turn, turn);
        // Нехватка шерсти: сообщение без списания и хода.
        action(&mut game, "craft_wool_helmet").unwrap();
        assert_eq!(game.message, "Для шерстяного шлема нужно 5 шерсти.");
        assert_eq!((game.inventory.wool, game.inventory.wool_helmet), (3, 0));
        assert_eq!(game.turn, turn);
        // Полный сет: шлем 5, нагрудник 8, штаны 7, ботинки 4 (как в Minecraft).
        game.inventory.wool = 30;
        for (command, created) in [
            ("craft_wool_helmet", "Создан шерстяной шлем."),
            ("craft_wool_chestplate", "Создан шерстяной нагрудник."),
            ("craft_wool_leggings", "Созданы шерстяные штаны."),
            ("craft_wool_boots", "Созданы шерстяные ботинки."),
        ] {
            action(&mut game, command).unwrap();
            assert_eq!(game.message, created);
        }
        assert_eq!(game.inventory.wool, 6);
        assert_eq!((game.inventory.wool_helmet, game.inventory.wool_chestplate), (1, 1));
        assert_eq!((game.inventory.wool_leggings, game.inventory.wool_boots), (1, 1));
        let turn = game.turn;
        action(&mut game, "craft_wool_helmet").unwrap();
        assert_eq!(game.message, "Шерстяной шлем уже создан.");
        assert_eq!((game.inventory.wool, game.turn), (6, turn));
        // Стрижка нестриженой овцы без ножниц невозможна.
        game.entities.push(Entity::new(EntityKind::Animal, 15, 8));
        game.entities.last_mut().unwrap().id = Some(1);
        game.inventory.shears = 0;
        assert!(action(&mut game, "shear:15:8").is_err());
    }

    #[test]
    fn sheared_wool_regrows_after_time_and_survives_chunk_cache() {
        let mut game = initial_game(42).unwrap();
        game.entities.clear();
        game.entities.push(Entity::new(EntityKind::Animal, 17, 8));
        game.next_animal_id = 3;
        game.entities[0].id = Some(2);
        game.inventory.shears = 1;
        action(&mut game, "shear:17:8").unwrap();
        assert!(game.entities[0].sheared);
        // Состояние таймера сохраняется в кэше чанка.
        let chunk = encode_chunk((2, 1), &game.entities, &game.mining, &game.snow_tracks, &game.fallen_leaves).unwrap();
        assert_eq!(chunk.animals.iter().map(|a| a.sheared_ticks).collect::<Vec<_>>(), vec![WOOL_REGROW_TICKS]);
        let (decoded, _, decoded_tracks, _) = decode_chunk(&chunk).unwrap();
        assert!(decoded_tracks.is_empty());
        assert_eq!(decoded.iter().filter(|e| e.kind == EntityKind::Animal)
            .map(|e| (e.sheared, e.sheared_ticks)).collect::<Vec<_>>(), vec![(true, WOOL_REGROW_TICKS)]);
        // Шерсть не отрастает раньше срока.
        for _ in 0..(WOOL_REGROW_TICKS - 1) {
            action(&mut game, "tick").unwrap();
        }
        let animal = game.entities.iter().find(|e| e.kind == EntityKind::Animal && e.id == Some(2)).unwrap();
        assert!(animal.sheared);
        assert_eq!(animal.sheared_ticks, 1);
        action(&mut game, "tick").unwrap();
        let animal = game.entities.iter().find(|e| e.kind == EntityKind::Animal && e.id == Some(2)).unwrap();
        assert!(!animal.sheared);
        assert_eq!(animal.sheared_ticks, 0);
        // Овца снова даёт шерсть после отрастания.
        let wool = game.inventory.wool;
        let pos = (animal.x, animal.y);
        game.x = pos.0 - 1;
        game.y = pos.1;
        action(&mut game, &format!("shear:{}:{}", pos.0, pos.1)).unwrap();
        assert_eq!(game.message, "Получена шерсть.");
        assert!(game.inventory.wool > wool);
        // Старое сохранение с sheared без таймера получает полный срок.
        let mut legacy = initial_game(42).unwrap();
        legacy.entities.clear();
        legacy.entities.push(Entity::new(EntityKind::Animal, 17, 8));
        legacy.next_animal_id = 3;
        legacy.entities[0].id = Some(2);
        legacy.entities[0].sheared = true;
        legacy.entities[0].sheared_ticks = 0;
        action(&mut legacy, "inspect").unwrap();
        assert_eq!(legacy.entities[0].sheared_ticks, WOOL_REGROW_TICKS);
    }

    #[test]
    fn snow_accumulates_melts_tracks_footprints_and_survives_chunk_cache() {
        let mut game = initial_game(42).unwrap();
        game.entities.clear();
        game.hostiles.clear();
        // Январь: без снегопада снег не появляется, даже если сезонная цель выше.
        game.snow.depth = 0.0;
        game.climate_context = Some(ClimateContext {
            temperature: -10, ambient_temperature: -10, frozen: false, snow_target: 0.85, snowing: false,
            ..ClimateContext::default()
        });
        action(&mut game, "tick").unwrap();
        assert_eq!(game.snow.depth, 0.0, "без снегопада снег не появляется");
        // Во время снегопада покров растёт понемногу, а не рывком до сезонной цели.
        game.climate_context.as_mut().unwrap().snowing = true;
        action(&mut game, "tick").unwrap();
        assert!((game.snow.depth - SNOW_FALL_ACCUMULATION).abs() < 0.0001);
        game.snow.depth = 0.5;
        action(&mut game, "tick").unwrap();
        assert!((game.snow.depth - (0.5 + SNOW_FALL_ACCUMULATION)).abs() < 0.0001);
        assert!(game.snow.depth < 0.55, "за один тик снег накапливается по чуть-чуть");
        // Шаг игрока по снегу оставляет след (kind=0), моб — kind=1.
        game.snow.depth = 1.0;
        action(&mut game, "right").unwrap();
        assert_eq!((game.x, game.y), (17, 8));
        let player_track = game.snow_tracks.iter().find(|t| (t.x, t.y) == (17, 8)).unwrap();
        assert_eq!((player_track.k, player_track.d), (0, 0));
        record_snow_track(&mut game, 18, 8, 0, -1, 1);
        let mob_track = game.snow_tracks.iter().find(|t| (t.x, t.y) == (18, 8)).unwrap();
        assert_eq!((mob_track.k, mob_track.d), (1, 3));

        // Следы уходят в кэш чанка и возвращаются при возврате к чанку.
        game.x = -24;
        game.y = 8;
        generate_nearby(&mut game).unwrap();
        let cached = game.cached_chunks.iter().find(|c| (c.x, c.y) == (2, 1)).unwrap();
        assert_eq!(cached.snow_tracks.len(), 2);
        assert!(game.snow_tracks.is_empty());
        game.x = 16;
        game.y = 8;
        generate_nearby(&mut game).unwrap();
        assert_eq!(game.snow_tracks.iter().map(|t| (t.x, t.y)).collect::<Vec<_>>(),
                   vec![(17, 8), (18, 8)]);

        // Положительная температура: дождь ускоряет таяние, скорость растёт с теплом.
        game.snow.depth = 0.7;
        game.climate_context = Some(ClimateContext {
            temperature: 5, ambient_temperature: 5, frozen: false, snow_target: 0.45, rain: true,
            ..ClimateContext::default()
        });
        action(&mut game, "tick").unwrap();
        assert!((game.snow.depth - (0.7 - SNOW_MELT_RATE * 5.0 * SNOW_RAIN_MELT_FACTOR)).abs() < 0.001);

        // Чем теплее воздух, тем быстрее тает снег: +9 °C быстрее, чем +2 °C.
        game.snow.depth = 0.7;
        game.climate_context = Some(ClimateContext {
            temperature: 2, ambient_temperature: 2, frozen: false, snow_target: 0.45,
            ..ClimateContext::default()
        });
        action(&mut game, "tick").unwrap();
        let cool_melt = 0.7 - game.snow.depth;
        game.snow.depth = 0.7;
        game.climate_context.as_mut().unwrap().ambient_temperature = 9;
        action(&mut game, "tick").unwrap();
        let warm_melt = 0.7 - game.snow.depth;
        assert!((cool_melt - SNOW_MELT_RATE * 2.0).abs() < 0.001);
        assert!((warm_melt - SNOW_MELT_RATE * 9.0).abs() < 0.001);
        assert!(warm_melt > cool_melt * 4.0);

        // При +10 °C и выше снег тает моментально.
        for ambient in [SNOW_INSTANT_MELT_TEMPERATURE, 20] {
            game.snow.depth = 1.0;
            game.climate_context = Some(ClimateContext {
                temperature: ambient, ambient_temperature: ambient, frozen: false, snow_target: 0.45,
                ..ClimateContext::default()
            });
            action(&mut game, "tick").unwrap();
            assert_eq!(game.snow.depth, 0.0, "при +{ambient} °C снег тает сразу");
        }

        // На морозе снег не тает, даже если сезонная цель ниже текущей глубины.
        game.snow.depth = 0.7;
        game.climate_context = Some(ClimateContext {
            temperature: -5, ambient_temperature: -5, frozen: false, snow_target: 0.3,
            ..ClimateContext::default()
        });
        action(&mut game, "tick").unwrap();
        assert_eq!(game.snow.depth, 0.7);

        // Старые следы истекают, а в декабре/мае снег и следы очищаются полностью.
        game.snow.depth = 1.0;
        game.ticks = 1000;
        prune_snow_tracks(&mut game);
        assert!(game.snow_tracks.is_empty());
        record_snow_track(&mut game, 17, 8, 1, 0, 0);
        game.climate_context = Some(ClimateContext {
            temperature: -10, ambient_temperature: -10, frozen: false, snow_target: 0.0, snow_clears: true,
            ..ClimateContext::default()
        });
        action(&mut game, "tick").unwrap();
        assert_eq!(game.snow.depth, 0.0);
        assert!(game.snow_tracks.is_empty());
    }

    #[test]
    fn restoring_cached_chunks_caps_snow_tracks_and_leaves() {
        let mut game = initial_game(42).unwrap();
        game.entities.clear();
        game.hostiles.clear();
        game.campfires.clear();
        game.boats.clear();
        game.chests.clear();
        game.tents.clear();
        game.snow.depth = 1.0;
        game.ticks = 10;

        // Игрок в чанке (2,1): активное окно — чанки x 0..=4, y -1..=3.
        (game.x, game.y) = (23, 8);
        generate_nearby(&mut game).unwrap();
        game.entities.clear();
        game.mining.clear();
        let mut active_tracks = Vec::new();
        for index in 0..350 {
            let x = index % 40;
            let y = -8 + index / 40;
            active_tracks.push(SnowTrack { x, y, d: 0, k: 0, t: 0, o: ((x + y).rem_euclid(2)) as u8 });
        }
        game.snow_tracks = active_tracks;
        let mut active_leaves = Vec::new();
        for index in 0..150 {
            let x = index % 40;
            let y = -8 + index / 40;
            active_leaves.push(FallenLeaf { x, y, color: AutumnColor::Yellow, born: 0 });
        }
        game.fallen_leaves = active_leaves;

        // Соседний столбец чанков x=5 попадёт в окно при шаге вправо.
        for cy in -1..=3 {
            let mut chunk_tracks = Vec::new();
            for local in 0..50 {
                let x = 5 * CHUNK + local % CHUNK;
                let y = cy * CHUNK + local / CHUNK;
                chunk_tracks.push(SnowTrack { x, y, d: 1, k: 1, t: 5, o: 0 });
            }
            let mut chunk_leaves = Vec::new();
            for local in 0..64 {
                let x = 5 * CHUNK + local % CHUNK;
                let y = cy * CHUNK + local / CHUNK;
                chunk_leaves.push(FallenLeaf { x, y, color: AutumnColor::Red, born: 5 });
            }
            game.cached_chunks.push(encode_chunk((5, cy), &[], &[], &chunk_tracks, &chunk_leaves).unwrap());
        }

        // Игрок перешёл в чанк (3,1), но окно ещё старое: первое же действие
        // восстановит чанки x=5, и следов/листьев станет больше лимита.
        (game.x, game.y) = (24, 8);
        action(&mut game, "inspect").unwrap();
        assert_eq!(game.snow_tracks.len(), MAX_SNOW_TRACKS);
        assert_eq!(game.fallen_leaves.len(), MAX_FALLEN_LEAVES);
        assert_eq!(game.snow_tracks.iter().filter(|track| track.t == 5).count(), 250);
        assert_eq!(game.fallen_leaves.iter().filter(|leaf| leaf.born == 5).count(), 320);
        assert!(validate_metadata(&game).is_ok(), "восстановление чанков не должно ломать состояние");
        // Следующее действие больше не отклоняется «invalid snow state».
        action(&mut game, "inspect").unwrap();
    }

    #[test]
    fn canopy_snow_accumulates_on_trees_and_melts_in_spring() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        let mut game = initial_game_with_rules(42, Some(rules)).unwrap();
        game.entities = vec![Entity::new(EntityKind::Tree, 17, 8), Entity::new(EntityKind::Bush, 18, 8),
                             Entity::new(EntityKind::Stone, 19, 8)];
        game.climate_context = Some(ClimateContext { temperature: -10, ambient_temperature: -10,
            frozen: false, snow_target: 0.85, snowing: true, ..ClimateContext::default() });
        for _ in 0..10 { action(&mut game, "tick").unwrap(); }
        assert!(game.entities[0].snow > 0.1, "снег должен копиться на дереве");
        assert!(game.entities[1].snow > 0.1, "снег должен копиться на кусте");
        assert_eq!(game.entities[2].snow, 0.0, "камень снег не удерживает");
        let peak = game.entities[0].snow;
        // Без осадков снег на кронах держится.
        game.climate_context.as_mut().unwrap().snowing = false;
        for _ in 0..5 { action(&mut game, "tick").unwrap(); }
        assert_eq!(game.entities[0].snow, peak);
        // На морозе снег на кронах не тает.
        game.climate_context.as_mut().unwrap().ambient_temperature = -1;
        game.climate_context.as_mut().unwrap().snow_target = 0.7;
        for _ in 0..5 { action(&mut game, "tick").unwrap(); }
        assert_eq!(game.entities[0].snow, peak, "на морозе снег на кронах держится");
        // При положительной температуре снег на кронах тает, и тем быстрее, чем теплее.
        game.climate_context.as_mut().unwrap().ambient_temperature = 2;
        for _ in 0..5 { action(&mut game, "tick").unwrap(); }
        assert!(game.entities[0].snow < peak, "в тепле снег на кронах тает");
        assert!(game.entities[1].snow < peak);
        // При +10 °C и выше снега на кронах не остаётся сразу.
        game.climate_context = Some(ClimateContext { temperature: 15, ambient_temperature: 15, frozen: false,
            snow_target: 0.0, ..ClimateContext::default() });
        action(&mut game, "tick").unwrap();
        assert_eq!((game.entities[0].snow, game.entities[1].snow), (0.0, 0.0));
    }

    #[test]
    fn fallen_leaves_spawn_in_autumn_age_to_withered_and_expire() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        let mut game = initial_game_with_rules(42, Some(rules)).unwrap();
        game.entities = vec![Entity::new(EntityKind::Tree, 17, 8)];
        game.entities[0].autumn_color = Some(AutumnColor::Red);
        game.climate_context = Some(ClimateContext { temperature: 10, frozen: false, leaf_fall: 1.0,
            ..ClimateContext::default() });
        for _ in 0..80 { action(&mut game, "tick").unwrap(); }
        assert!(!game.fallen_leaves.is_empty(), "в листопад появляются опавшие листья");
        assert!(game.fallen_leaves.iter().all(|leaf| leaf.color == AutumnColor::Red));
        assert!(game.fallen_leaves.iter().all(|leaf| (leaf.x - 17).abs() <= 1 && (leaf.y - 8).abs() <= 1));
        let born = game.fallen_leaves[0].born;
        // Через 4 дня лист становится жухлым (коричневым), но ещё лежит.
        game.ticks = born + FALLEN_LEAF_FRESH_TICKS + 1;
        game.climate_context.as_mut().unwrap().leaf_fall = 0.0;
        action(&mut game, "tick").unwrap();
        assert!(!game.fallen_leaves.is_empty(), "жухлые листья ещё лежат");
        // Ещё через 4 дня листья исчезают.
        game.ticks = born + FALLEN_LEAF_FRESH_TICKS + FALLEN_LEAF_WITHERED_TICKS + 200;
        action(&mut game, "tick").unwrap();
        assert!(game.fallen_leaves.is_empty(), "старые листья исчезают");
    }

    #[test]
    fn canopy_snow_and_fallen_leaves_survive_chunk_cache() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        let mut game = initial_game_with_rules(42, Some(rules)).unwrap();
        game.entities = vec![Entity::new(EntityKind::Tree, 17, 8), Entity::new(EntityKind::Bush, 18, 8)];
        game.entities[0].snow = 0.5;
        game.entities[1].snow = 0.25;
        game.entities[0].autumn_color = Some(AutumnColor::Orange);
        game.fallen_leaves.push(FallenLeaf { x: 17, y: 9, color: AutumnColor::Orange, born: 0 });
        game.x = -100;
        game.y = -100;
        action(&mut game, "inspect").unwrap();
        assert!(game.cached_chunks.iter().any(|c| !c.canopy_snow.is_empty() && !c.fallen_leaves.is_empty()));
        game = serde_json::from_str(&serde_json::to_string(&game).unwrap()).unwrap();
        game.x = 16;
        game.y = 8;
        action(&mut game, "inspect").unwrap();
        let tree = game.entities.iter().find(|e| e.kind == EntityKind::Tree && (e.x, e.y) == (17, 8)).unwrap();
        let bush = game.entities.iter().find(|e| e.kind == EntityKind::Bush && (e.x, e.y) == (18, 8)).unwrap();
        assert!((tree.snow - 0.5).abs() < 0.01);
        assert!((bush.snow - 0.25).abs() < 0.01);
        assert_eq!(game.fallen_leaves, vec![FallenLeaf { x: 17, y: 9, color: AutumnColor::Orange, born: 0 }]);
    }

    #[test]
    fn tent_crafting_placement_pickup_and_sleep_fast_forward() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        let mut game = initial_game_with_rules(42, Some(rules)).unwrap();
        game.entities.clear();
        game.hostiles.clear();
        game.campfires.clear();
        game.boats.clear();
        game.chests.clear();
        game.tents.clear();
        game.inventory.wool = 6;
        action(&mut game, "craft_tent").unwrap();
        assert_eq!((game.inventory.wool, game.inventory.tent), (1, 1));
        action(&mut game, "place_tent:17:8").unwrap();
        assert_eq!((game.inventory.tent, game.tents.len()), (0, 1));
        assert_eq!((game.tents[0].x, game.tents[0].y, game.tents[0].occupied), (17, 8, false));
        action(&mut game, "take_tent:17:8").unwrap();
        assert_eq!((game.inventory.tent, game.tents.len()), (1, 0));
        assert_eq!(game.message, "Палатка собрана.");
        action(&mut game, "place_tent:17:8").unwrap();
        action(&mut game, "enter_tent:17:8").unwrap();
        assert!(game.in_tent);
        assert!(game.tents[0].occupied);
        assert_eq!(game.message, "Вы забрались в палатку.");
        assert!(action(&mut game, "right").is_err(), "в палатке нельзя ходить");
        game.sleep_ticks = 240;
        action(&mut game, "sleep:17:8").unwrap();
        assert!(!game.in_tent);
        assert!(!game.tents[0].occupied);
        assert_eq!(game.ticks, 240);
        assert_eq!(game.hunger, 94);
        assert_eq!(game.message, "Вы проснулись.");
    }

    #[test]
    fn sleeping_melts_snow_by_air_temperature() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        let mut game = initial_game_with_rules(42, Some(rules)).unwrap();
        game.entities.clear();
        game.hostiles.clear();
        game.campfires.clear();
        game.climate_context = Some(ClimateContext {
            temperature: 5, ambient_temperature: 5, frozen: false, snow_target: 0.0,
            ..ClimateContext::default()
        });
        game.snow.depth = 0.9;
        game.sleep_ticks = 120;
        game.inventory.tent = 1;
        action(&mut game, "place_tent:17:8").unwrap();
        action(&mut game, "enter_tent:17:8").unwrap();
        action(&mut game, "sleep:17:8").unwrap();
        let expected = (0.9 - SNOW_MELT_RATE * 5.0 * 120.0).max(0.0);
        assert!((game.snow.depth - expected).abs() < 0.001, "за тёплую ночь снег тает");

        // На морозе за ночь снег не тает.
        game.climate_context.as_mut().unwrap().ambient_temperature = -5;
        game.climate_context.as_mut().unwrap().temperature = -5;
        game.snow.depth = 0.9;
        game.sleep_ticks = 120;
        action(&mut game, "enter_tent:17:8").unwrap();
        action(&mut game, "sleep:17:8").unwrap();
        assert_eq!(game.snow.depth, 0.9);

        // При +10 °C и выше снег исчезает моментально.
        game.climate_context.as_mut().unwrap().ambient_temperature = 10;
        game.climate_context.as_mut().unwrap().temperature = 10;
        game.sleep_ticks = 120;
        action(&mut game, "enter_tent:17:8").unwrap();
        action(&mut game, "sleep:17:8").unwrap();
        assert_eq!(game.snow.depth, 0.0);
    }

    #[test]
    fn sleeping_moves_animals_with_c_shift_and_spawns_nothing() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        let mut game = initial_game_with_rules(42, Some(rules)).unwrap();
        game.entities.clear();
        game.hostiles.clear();
        game.campfires.clear();
        game.boats.clear();
        game.chests.clear();
        game.tents.clear();
        game.entities.push(Entity::new(EntityKind::Animal, 18, 8));
        game.entities[0].id = Some(1);
        game.next_animal_id = 2;
        game.inventory.tent = 1;
        action(&mut game, "place_tent:17:8").unwrap();
        action(&mut game, "enter_tent:17:8").unwrap();
        game.sleep_ticks = 240;
        let before = (game.entities[0].x, game.entities[0].y);
        action(&mut game, "sleep:17:8").unwrap();
        assert_ne!((game.entities[0].x, game.entities[0].y), before);
        assert_eq!(game.entities.len(), 1, "во сне новые мобы не появляются");
        assert!(game.hostiles.is_empty());
        assert_eq!(game.entities[0].id, Some(1));
    }

    #[test]
    fn cached_chunks_are_bounded_around_player() {
        let mut cached: Vec<CachedChunk> = (0..300)
            .map(|index| CachedChunk {
                x: index, y: 0, data: String::new(),
                animals: Vec::new(), iron_ore: Vec::new(), coal_ore: Vec::new(), tree_colors: Vec::new(), snow_tracks: Vec::new(),
                canopy_snow: Vec::new(), fallen_leaves: Vec::new(),
            })
            .collect();
        trim_cached_chunks(&mut cached, 150, 0);
        assert_eq!(cached.len(), MAX_CACHED_CHUNKS);
        assert!(cached.iter().all(|chunk| (chunk.x - 150).abs() <= 128));
        assert!(cached.iter().any(|chunk| chunk.x == 150));
        let mut small: Vec<CachedChunk> = (0..5)
            .map(|index| CachedChunk {
                x: index, y: 0, data: String::new(),
                animals: Vec::new(), iron_ore: Vec::new(), coal_ore: Vec::new(), tree_colors: Vec::new(), snow_tracks: Vec::new(),
                canopy_snow: Vec::new(), fallen_leaves: Vec::new(),
            })
            .collect();
        trim_cached_chunks(&mut small, 0, 0);
        assert_eq!(small.len(), 5);
    }

    // Reproduce the original three generation passes for a successful move.
    fn reference_move(game: &mut Game, dx: i32, dy: i32) {
        generate_nearby(game).unwrap();
        if game.in_boat {
            let boat = game.boats.iter_mut().find(|b| (b.x, b.y) == (game.x, game.y)).unwrap();
            boat.x += dx;
            boat.y += dy;
        }
        game.x += dx;
        game.y += dy;
        generate_nearby(game).unwrap();
        game.turn = game.turn.saturating_add(1);
        if game.turn % HUNGER_ACTION_INTERVAL == 0 {
            game.hunger = game.hunger.saturating_sub(1);
        }
        if game.hunger == 0 {
            game.health = game.health.saturating_sub(2);
        }
        generate_nearby(game).unwrap();
    }

    fn assert_move_matches_reference(game: &Game, command: &str, dx: i32, dy: i32, calls: usize) -> Game {
        let mut expected = game.clone();
        reference_move(&mut expected, dx, dy);
        let mut actual = game.clone();
        GENERATE_NEARBY_CALLS.with(|count| count.set(0));
        action(&mut actual, command).unwrap();
        GENERATE_NEARBY_CALLS.with(|count| assert_eq!(count.get(), calls, "{command}"));
        assert_eq!(serde_json::to_value(&actual).unwrap(), serde_json::to_value(&expected).unwrap());
        actual
    }

    #[test]
    fn movement_generation_matches_original_across_chunks_and_loaded_states() {
        let shoreline = (-300i32..-100).flat_map(|y| (-300i32..-100).map(move |x| (x, y)))
            .find(|&(x, y)| x.rem_euclid(CHUNK) != CHUNK - 1 &&
                terrain(42, x, y) != terrain(42, x + 1, y)).unwrap();
        for (x, y, command, dx, dy, legacy, calls) in [
            (17, 9, "right", 1i32, 0, true, 1),
            (-1, -1, "right", 1, 0, false, 2),
            (-8, -8, "left", -1, 0, false, 2),
            (7, 7, "down_right", 1, 1, false, 2),
            (shoreline.0, shoreline.1, "right", 1, 0, false, 1),
        ] {
            let mut game = initial_game(42).unwrap();
            (game.x, game.y) = (x, y);
            generate_nearby(&mut game).unwrap();
            game.entities.clear();
            game.mining.clear();
            game.cached_chunks.clear();
            // Exercise initial normalization of an id-less animal and an
            // out-of-window entity with mining progress.
            game.entities.push(Entity::new(EntityKind::Animal, x, y + 2));
            let outside = (x.div_euclid(CHUNK) + 3 * dx.signum()) * CHUNK + 3;
            game.entities.push(Entity::new(EntityKind::Stone, outside, y));
            game.mining.push(MiningProgress { x: outside, y, hits: 2 });
            game.water.clear();
            game.shoreline.clear();
            game.turn = HUNGER_ACTION_INTERVAL - 1;
            game.hunger = 1;
            if legacy {
                game.legacy_land = None;
                game.legacy_water = None;
            }
            // The public API deserializes each action; do not rely on transient state.
            let loaded: Game = serde_json::from_str(&serde_json::to_string(&game).unwrap()).unwrap();
            let actual = assert_move_matches_reference(&loaded, command, dx, dy, calls);
            assert_eq!(actual.entities.iter().find(|e| e.kind == EntityKind::Animal).unwrap().id, Some(1));
            assert_eq!((actual.hunger, actual.health), (0, 98));
            if (x, y) == shoreline {
                assert!(!actual.water.is_empty());
                assert!(!actual.shoreline.is_empty());
            }
            if calls == 2 {
                assert!(actual.mining.iter().any(|m| (m.x, m.y, m.hits) == (outside, y, 2)));
                assert!(actual.entities.iter().any(|e| e.kind == EntityKind::Stone && (e.x, e.y) == (outside, y)));
            }
        }
    }

    #[test]
    fn boat_movement_and_cache_failures_keep_existing_semantics() {
        let (x, y) = (-300i32..-100).flat_map(|y| (-300i32..-100).map(move |x| (x, y)))
            .find(|&(x, y)| x.rem_euclid(CHUNK) == CHUNK - 1 &&
                terrain(42, x, y) != 0 && terrain(42, x + 1, y) != 0).unwrap();
        let mut game = initial_game(42).unwrap();
        (game.x, game.y) = (x, y);
        generate_nearby(&mut game).unwrap();
        game.entities.clear();
        game.mining.clear();
        game.boats.push(Boat { x, y });
        game.in_boat = true;
        game.inventory.oar = 1;
        let moved = assert_move_matches_reference(&game, "right", 1, 0, 2);
        assert_eq!((moved.boats[0].x, moved.boats[0].y), (x + 1, y));

        let mut game = initial_game(42).unwrap();
        (game.x, game.y) = (7, 8);
        generate_nearby(&mut game).unwrap();
        game.entities.clear();
        game.mining.clear();
        game.cached_chunks.retain(|c| (c.x, c.y) != (3, 1));
        game.cached_chunks.push(CachedChunk {
            x: 3, y: 1, data: "bad".into(), animals: Vec::new(), iron_ore: Vec::new(), coal_ore: Vec::new(), tree_colors: Vec::new(),
            snow_tracks: Vec::new(), canopy_snow: Vec::new(), fallen_leaves: Vec::new(),
        });
        game.entities.push(Entity::new(EntityKind::Stone, 8, 8));
        GENERATE_NEARBY_CALLS.with(|count| count.set(0));
        action(&mut game, "right").unwrap();
        GENERATE_NEARBY_CALLS.with(|count| assert_eq!(count.get(), 1));
        assert_eq!((game.x, game.y, game.turn), (7, 8, 0));
        game.entities.clear();
        GENERATE_NEARBY_CALLS.with(|count| count.set(0));
        assert_rejected_unchanged(&mut game, "right");
        GENERATE_NEARBY_CALLS.with(|count| assert_eq!(count.get(), 2));
        // Inspect still validates corrupt chunks outside the active window.
        assert_rejected_unchanged(&mut game, "inspect");
    }

    fn configured_rules() -> WorldRules {
        WorldRules {
            game_mode: "Выживание".into(), world_type: "Обычный".into(),
            tree_resources: "Обычно".into(), food_resources: "Обычно".into(),
            mineral_resources: "Обычно".into(), friendly_mobs: "Обычно".into(),
        }
    }

    #[test]
    fn learned_navigation_obeys_world_geometry_and_flee_safety() {
        let mut game = initial_game(42).unwrap();
        game.entities.clear();
        game.campfires.clear();
        game.boats.clear();
        game.hostiles.clear();
        let active: HashSet<_> = game.generated_chunks.iter().copied().collect();
        let weights = [5.831189, 4.399809, -0.397546, -0.787944, -0.431677, -13.123958, 0.834763, -0.629557];
        game.entities.push(Entity::new(EntityKind::Stone, 11, 8));
        let step = learned_direction(&game, &active, 10, 8, (6, 0), false, 0, &weights).unwrap();
        assert_ne!(step, (1, 0));
        assert!(animal_destination(&game, &active, 10, 8, step.0, step.1).is_some());
        let flee = learned_direction(&game, &active, 10, 8, (-6, 0), true, 0, &weights).unwrap();
        assert!((-6_i64 - i64::from(flee.0)).abs() + i64::from(flee.1).abs() < 6);
        assert_eq!(learned_direction(&game, &active, 10, 8, (0, 0), false, 0, &weights), None);
        for &(dx, dy) in DIRECTIONS.iter().skip(1) {
            game.entities.push(Entity::new(EntityKind::Stone, 10 + dx, 8 + dy));
        }
        assert_eq!(learned_direction(&game, &active, 10, 8, (5, 0), false, 0, &weights), None);
    }

    #[test]
    fn learned_navigation_reaches_player_around_u_wall() {
        let mut game = initial_game(42).unwrap();
        game.entities.clear();
        game.campfires.clear();
        game.boats.clear();
        game.hostiles.clear();
        (game.x, game.y) = (13, 8);
        for y in 6..=10 {
            game.entities.push(Entity::new(EntityKind::Stone, 11, y));
        }
        for x in 8..11 {
            for y in [6, 10] {
                game.entities.push(Entity::new(EntityKind::Stone, x, y));
            }
        }
        let active: HashSet<_> = game.generated_chunks.iter().copied().collect();
        let weights = [5.831189, 4.399809, -0.397546, -0.787944, -0.431677, -13.123958, 0.834763, -0.629557];
        let (mut x, mut y) = (10, 8);
        let mut visited = HashSet::new();
        for random in 0..20 {
            if (game.x - x).abs() + (game.y - y).abs() == 1 { break; }
            assert!(visited.insert((x, y)), "navigation loop at {x},{y}");
            let step = learned_direction(&game, &active, x, y,
                (i64::from(game.x - x), i64::from(game.y - y)), false, random, &weights)
                .expect("reachable player");
            (x, y) = animal_destination(&game, &active, x, y, step.0, step.1).unwrap();
        }
        assert_eq!((game.x - x).abs() + (game.y - y).abs(), 1);
    }

    #[test]
    fn learned_navigation_uses_real_water_and_active_chunk_boundaries() {
        let mut game = initial_game(42).unwrap();
        let (x, y) = (-300..300).flat_map(|y| (-300..300).map(move |x| (x, y)))
            .find(|&(x, y)| terrain(42, x, y) == 0 && terrain(42, x + 1, y) != 0 &&
                terrain(42, x, y - 1) == 0 && terrain(42, x, y + 1) == 0).unwrap();
        (game.x, game.y) = (x, y);
        generate_nearby(&mut game).unwrap();
        game.entities.clear();
        game.campfires.clear();
        game.boats.clear();
        game.hostiles.clear();
        let active: HashSet<_> = game.generated_chunks.iter().copied().collect();
        assert_ne!(water_at(&game, x + 1, y), 0);
        let weights = [5.831189, 4.399809, -0.397546, -0.787944, -0.431677, -13.123958, 0.834763, -0.629557];
        let (dx, dy) = learned_direction(&game, &active, x, y, (8, 0), false, 0, &weights).unwrap();
        assert_ne!((dx, dy), (1, 0));
        assert_eq!(water_at(&game, x + dx, y + dy), 0);
        assert_eq!(learned_direction(&game, &HashSet::new(), x, y,
            (8, 0), false, 0, &weights), None);
    }

    #[test]
    fn climate_exposure_damage_and_creative_immunity() {
            let mut game = initial_game(42).unwrap();
            game.climate_context = Some(ClimateContext { temperature: -30, frozen: true, ..ClimateContext::default() });
            for _ in 0..14 { action(&mut game, "tick").unwrap(); }
            assert_eq!(game.health, 100);
            action(&mut game, "tick").unwrap();
            assert_eq!(game.health, 98);
            for _ in 0..45 { action(&mut game, "tick").unwrap(); }
            assert_eq!(game.health, 80);
            action(&mut game, "tick").unwrap();
            assert_eq!(game.health, 80);
            game.climate_context = Some(ClimateContext { temperature: 20, frozen: false, ..ClimateContext::default() });
            action(&mut game, "tick").unwrap();
            assert_eq!(game.climate_exposure, 0);
            game.climate_context = Some(ClimateContext { temperature: 45, frozen: false, ..ClimateContext::default() });
            for _ in 0..15 { action(&mut game, "tick").unwrap(); }
            assert_eq!(game.health, 78);
            let mut rules = configured_rules();
            rules.game_mode = "Творческий".into();
            game.world_rules = Some(rules);
            action(&mut game, "tick").unwrap();
            assert_eq!(game.health, 100);
            assert_eq!(game.climate_exposure, 0);
    }

    #[test]
    fn overheat_starts_at_twenty_five_degrees() {
        let mut game = initial_game(42).unwrap();
        game.climate_context = Some(ClimateContext { temperature: 24, frozen: false, ..ClimateContext::default() });
        for _ in 0..20 { action(&mut game, "tick").unwrap(); }
        assert_eq!(game.climate_exposure, 0, "при +24 °C перегрева ещё нет");
        assert_eq!(game.health, 100);
        game.climate_context = Some(ClimateContext { temperature: 25, frozen: false, ..ClimateContext::default() });
        for _ in 0..15 { action(&mut game, "tick").unwrap(); }
        assert_eq!(game.climate_exposure, 15, "с +25 °C начинается перегрев");
        assert_eq!(game.health, 98);
        assert_eq!(game.message, "Вы перегреваетесь!");
    }

    #[test]
    fn frozen_lakes_do_not_drown_players() {
            let mut game = initial_game(42).unwrap();
            let (x, y) = (-400..400).flat_map(|y| (-400..400).map(move |x| (x, y)))
                .find(|&(x, y)| terrain(42, x, y) >= 2).unwrap();
            game.x = x;
            game.y = y;
            generate_nearby(&mut game).unwrap();
            game.climate_context = Some(ClimateContext { temperature: -20, frozen: true, ..ClimateContext::default() });
            action(&mut game, "tick").unwrap();
            assert_eq!(game.health, 100);
            game.climate_context.as_mut().unwrap().frozen = false;
            action(&mut game, "tick").unwrap();
            assert_eq!(game.health, 95);
    }

    fn hostile_context(night: bool) -> SpawnContext {
        SpawnContext { night, min_x: 19, max_x: 19, min_y: 8, max_y: 8,
            difficulty: Difficulty::Normal, density: HostileDensity::Normal }
    }

    #[test]
    fn c_hostile_policy_attacks_selects_open_routes_and_handles_extreme_offsets() {
        assert_eq!(unsafe { survive_hostile_decide(1, 0, 0, 0) }, 9);
        assert_eq!(unsafe { survive_hostile_decide(0, -1, 0, 0) }, 9);
        assert_eq!(unsafe { survive_hostile_decide(0, 0, 0, 0) }, 0);
        assert_eq!(unsafe { survive_hostile_decide(5, 0, 0, 0) }, 0);
        assert_eq!(unsafe { survive_hostile_decide(5, 0, 1 << 2, 0) }, 2);
        assert_eq!(unsafe { survive_hostile_decide(5, 0, 1 << 3, 0) }, 3);
        assert_eq!(unsafe { survive_hostile_decide(i32::MIN, i32::MAX, 1 << 5, 0) }, 5);
    }

    #[test]
    fn all_hostile_kinds_pursue_and_avoid_obstacles() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        let base = initial_game_with_rules(42, Some(rules)).unwrap();
        for kind in [HostileKind::Zombie, HostileKind::Skeleton, HostileKind::Spider, HostileKind::Vampire] {
            let mut game = base.clone();
            game.entities.retain(|e| !((17..=20).contains(&e.x) && (6..=10).contains(&e.y)));
            game.entities.push(Entity::new(EntityKind::Stone, 18, 8));
            game.hostiles.push(Hostile { id: 1, kind, x: 19, y: 8, health: kind.health(), last_dir: 0 });
            game.next_hostile_id = 2;
            game.spawn_context = Some(hostile_context(true));
            action(&mut game, "tick").unwrap();
            let mob = &game.hostiles[0];
            assert_ne!((mob.x, mob.y), (19, 8), "{kind:?} did not move");
            assert_ne!((mob.x, mob.y), (18, 8), "{kind:?} crossed the stone");
            assert_ne!((mob.x, mob.y), (game.x, game.y));
        }
    }

    #[test]
    fn planned_hostiles_navigate_u_wall_then_attack() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        let mut base = initial_game_with_rules(42, Some(rules)).unwrap();
        base.entities.clear();
        base.campfires.clear();
        base.boats.clear();
        (base.x, base.y) = (13, 8);
        for y in 6..=10 { base.entities.push(Entity::new(EntityKind::Stone, 11, y)); }
        for x in 8..11 {
            for y in [6, 10] { base.entities.push(Entity::new(EntityKind::Stone, x, y)); }
        }
        base.spawn_context = Some(hostile_context(true));
        base.next_hostile_id = 2;
        base.ticks = 1;
        let active: HashSet<_> = base.generated_chunks.iter().copied().collect();
        let weights = [5.831189, 4.399809, -0.397546, -0.787944, -0.431677, -13.123958, 0.834763, -0.629557];
        for kind in [HostileKind::Zombie, HostileKind::Skeleton, HostileKind::Spider, HostileKind::Vampire] {
            let mut game = base.clone();
            game.hostiles.push(Hostile { id: 1, kind, x: 10, y: 8, health: kind.health(), last_dir: 0 });
            let mut positions = HashSet::new();
            for _ in 0..20 {
                if game.health < 100 { break; }
                let mob = &game.hostiles[0];
                assert!(positions.insert((mob.x, mob.y)), "{kind:?} looped");
                tick_hostiles(&mut game, &active, &weights).unwrap();
            }
            assert_eq!(game.health, 100 - kind.damage(), "{kind:?} did not attack");
        }
    }

    #[test]
    fn hostile_spawn_is_bounded_visible_and_independent_of_animals() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        let mut game = initial_game_with_rules(42, Some(rules)).unwrap();
        game.entities.clear();
        game.ticks = 4;
        game.spawn_context = Some(hostile_context(true));
        action(&mut game, "tick").unwrap();
        assert_eq!(game.hostiles.len(), 1);
        assert_eq!((game.hostiles[0].x, game.hostiles[0].y), (19, 8));
        assert!(!serde_json::to_string(&game).unwrap().contains("spawn_context"));
        let restored: Game = serde_json::from_str(&serde_json::to_string(&game).unwrap()).unwrap();
        assert_eq!(restored.hostiles[0].id, game.hostiles[0].id);

        game.spawn_context = Some(hostile_context(false));
        action(&mut game, "tick").unwrap();
        assert!(game.hostiles.is_empty());
        game.ticks = 4;
        game.spawn_context = None;
        action(&mut game, "tick").unwrap();
        assert!(game.hostiles.is_empty());
    }

    #[test]
    fn hostile_attack_damage_difficulty_creative_and_adventure() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        rules.game_mode = "Приключение".into();
        let mut game = initial_game_with_rules(42, Some(rules)).unwrap();
        game.entities.retain(|e| (e.x, e.y) != (17, 8));
        game.hostiles.push(Hostile { id: 1, kind: HostileKind::Vampire, x: 17, y: 8, health: 9, last_dir: 0 });
        game.next_hostile_id = 2;
        game.spawn_context = Some(hostile_context(true));
        action(&mut game, "tick").unwrap();
        assert_eq!(game.health, 91);
        action(&mut game, "attack:17:8").unwrap();
        assert_eq!(game.hostiles[0].health, 8);
        game.spawn_context.as_mut().unwrap().difficulty = Difficulty::Peaceful;
        action(&mut game, "tick").unwrap();
        assert!(game.hostiles.is_empty());
    }

    #[test]
    fn hostile_damage_respects_difficulty_and_creative_mode() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        let mut base = initial_game_with_rules(42, Some(rules)).unwrap();
        base.entities.retain(|e| (e.x, e.y) != (17, 8));
        base.hostiles.push(Hostile { id: 1, kind: HostileKind::Zombie, x: 17, y: 8, health: 3, last_dir: 0 });
        base.next_hostile_id = 2;
        for (difficulty, expected) in [(Difficulty::Easy, 98), (Difficulty::Normal, 97), (Difficulty::Hard, 96)] {
            let mut game = base.clone();
            game.spawn_context = Some(SpawnContext { difficulty, ..hostile_context(true) });
            action(&mut game, "tick").unwrap();
            assert_eq!(game.health, expected);
        }
        base.world_rules.as_mut().unwrap().game_mode = "Творческий".into();
        base.spawn_context = Some(hostile_context(true));
        action(&mut base, "tick").unwrap();
        assert_eq!(base.health, 100);
    }

    #[test]
    fn hostile_population_has_hard_limit() {
        let mut game = initial_game(42).unwrap();
        game.entities.clear();
        game.hostiles = (0..MAX_HOSTILES).map(|i| Hostile {
            id: i as u64 + 1, kind: HostileKind::Zombie,
            x: game.x + 3 + i as i32, y: game.y + 3, health: 3, last_dir: 0
        }).collect();
        game.next_hostile_id = MAX_HOSTILES as u64 + 1;
        game.spawn_context = Some(SpawnContext { density: HostileDensity::High, ..hostile_context(true) });
        game.ticks = 2;
        action(&mut game, "tick").unwrap();
        assert!(game.hostiles.len() <= MAX_HOSTILES);
    }

    #[test]
    fn peaceful_animals_spawn_only_in_view_with_a_population_limit() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        rules.friendly_mobs = "Мало".into();
        let mut game = initial_game_with_rules(42, Some(rules)).unwrap();
        assert!(!game.entities.iter().any(|e| e.kind == EntityKind::Animal));
        game.entities.clear();
        game.ticks = 9;
        game.spawn_context = Some(hostile_context(false));
        action(&mut game, "tick").unwrap();
        let animals: Vec<_> = game.entities.iter().filter(|e| e.kind == EntityKind::Animal).collect();
        assert_eq!(animals.len(), 1);
        assert_eq!((animals[0].x, animals[0].y), (19, 8));
        assert!(animals[0].id.is_some());
        game.spawn_context.as_mut().unwrap().min_x = 20;
        game.ticks = 19;
        action(&mut game, "tick").unwrap();
        assert_eq!(game.entities.iter().filter(|e| e.kind == EntityKind::Animal).count(), 1);
    }

    // Коровы в кэшированных чанках не занимают лимит: иначе после прогулки по
    // миру новые коровы рядом с игроком перестали бы появляться, а овцы — нет,
    // потому что овец игрок убивает, а коров нет.
    #[test]
    fn cached_cows_do_not_block_new_cows_near_the_player() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        let mut game = initial_game_with_rules(42, Some(rules)).unwrap();
        game.entities.clear();
        game.next_animal_id = 1;
        let view = |game: &Game| SpawnContext {
            night: false, min_x: game.x - 5, max_x: game.x + 5,
            min_y: game.y - 4, max_y: game.y + 4,
            difficulty: Difficulty::Peaceful, density: HostileDensity::Normal,
        };
        let animals = |game: &Game| game.entities.iter().filter(|e| e.kind == EntityKind::Animal).count();
        let cows = |game: &Game| game.entities.iter().filter(|e| e.kind == EntityKind::Animal && e.cow).count();
        let mut ticks = 9;
        let run = |game: &mut Game, ticks: &mut u64| {
            for _ in 0..200 {
                game.ticks = *ticks;
                *ticks += 10;
                game.health = 100;
                game.spawn_context = Some(view(game));
                action(game, "tick").unwrap();
            }
        };
        run(&mut game, &mut ticks);
        assert_eq!((cows(&game), animals(&game)), (6, 18), "у игрока заполнены оба лимита");
        // Игрок уходит далеко: чанки с животными уходят в кэш.
        game.x += 48;
        generate_nearby(&mut game).unwrap();
        assert_eq!(animals(&game), 0, "в активном окне животных нет");
        let cached_cows: usize = game.cached_chunks.iter()
            .map(|chunk| chunk.animals.iter().filter(|animal| animal.cow).count()).sum();
        assert_eq!(cached_cows, 6, "коровы сохранены в кэшированных чанках");
        // Рядом с игроком снова появляются и коровы, и овцы.
        run(&mut game, &mut ticks);
        assert_eq!((cows(&game), animals(&game)), (6, 18), "коровы снова заполняют свой лимит");
    }

    #[test]
    fn adventure_mode_disallows_resource_gathering_without_changing_save() {
        let mut rules = configured_rules();
        rules.game_mode = "Приключение".into();
        let mut game = initial_game_with_rules(42, Some(rules)).unwrap();
        game.entities.retain(|e| (e.x, e.y) != (17, 8));
        game.entities.push(Entity::new(EntityKind::Tree, 17, 8));
        for cmd in ["gather", "mine:17:8", "mine_pickaxe:17:8", "harvest:17:8", "attack:17:8"] {
            let before = serde_json::to_string(&game).unwrap();
            assert!(action(&mut game, cmd).is_err());
            assert_eq!(before, serde_json::to_string(&game).unwrap());
        }
        action(&mut game, "tick").unwrap();
    }

    #[test]
    fn generation_settings_change_density_and_terrain_deterministically() {
        let mut low = configured_rules();
        let mut high = configured_rules();
        low.tree_resources = "Мало".into();
        high.tree_resources = "Много".into();
        let count = |rules: &WorldRules| (-80..80).flat_map(|y| (-80..80).map(move |x| (x, y)))
            .filter(|&(x, y)| generated_entity(42, x, y, Some(rules)) == Some(EntityKind::Tree)).count();
        assert!(count(&low) < count(&configured_rules()));
        assert!(count(&configured_rules()) < count(&high));
        let mut flat = configured_rules();
        flat.world_type = "Плоский".into();
        assert!((-100..100).all(|x| configured_terrain(42, x, 80, Some(&flat)) == 0));
        assert!(generated_entity(42, 17, 8, Some(&flat)).is_none());
        let mut large = configured_rules();
        large.world_type = "Большие биомы".into();
        assert!((-100..100).any(|x| configured_terrain(42, x, 80, Some(&large)) != terrain(42, x, 80)));
        let mut amplified = configured_rules();
        amplified.world_type = "Усиленный".into();
        assert!((-100..100).all(|x| configured_terrain(42, x, 80, Some(&amplified)) == terrain(42, x, 80)));
        assert!(count(&amplified) > count(&configured_rules()));
    }

    #[test]
    fn creative_survives_drowning_and_starvation() {
        let mut rules = configured_rules();
        rules.game_mode = "Творческий".into();
        let mut game = initial_game_with_rules(42, Some(rules)).unwrap();
        let (x, y) = (-400..400).flat_map(|y| (-400..400).map(move |x| (x, y)))
            .find(|&(x, y)| terrain(42, x, y) >= 2).unwrap();
        game.x = x;
        game.y = y;
        action(&mut game, "inspect").unwrap();
        game.health = 1;
        game.hunger = 0;
        action(&mut game, "tick").unwrap();
        assert_eq!((game.health, game.hunger), (100, 100));
        let mut restored: Game = serde_json::from_str(&serde_json::to_string(&game).unwrap()).unwrap();
        action(&mut restored, "tick").unwrap();
        assert_eq!((restored.health, restored.hunger), (100, 100));
    }

    #[test]
    fn hunger_decreases_every_forty_successful_actions_on_land_and_in_water() {
        let mut game = initial_game(42).unwrap();
        let water = (-200..200).flat_map(|y| (-200..200).map(move |x| (x, y)))
            .find(|&(x, y)| terrain(42, x, y) == 1 && terrain(42, x + 1, y) == 1 &&
                !game.legacy_land.as_ref().unwrap().contains(&chunk_of(x, y)) &&
                !game.legacy_land.as_ref().unwrap().contains(&chunk_of(x + 1, y)))
            .unwrap();
        for (x, y) in [(16, 8), water] {
            game.x = x;
            game.y = y;
            action(&mut game, "inspect").unwrap();
            game.entities.retain(|e| ![(x, y), (x + 1, y)].contains(&(e.x, e.y)));
            game.hunger = 100;
            game.turn = 0;
            for step in 0..HUNGER_ACTION_INTERVAL - 1 {
                action(&mut game, if step % 2 == 0 { "right" } else { "left" }).unwrap();
            }
            assert_eq!(game.turn, 39);
            assert_eq!(game.hunger, 100);
            game = serde_json::from_str(&serde_json::to_string(&game).unwrap()).unwrap();
            action(&mut game, "left").unwrap();
            assert_eq!((game.turn, game.hunger), (40, 99));
        }
    }

    #[test]
    fn idle_ticks_and_blocked_movement_do_not_consume_hunger() {
        let mut game = game_with_target(EntityKind::Tree);
        for _ in 0..HUNGER_ACTION_INTERVAL * 2 {
            action(&mut game, "tick").unwrap();
            action(&mut game, "right").unwrap();
        }
        assert_eq!((game.turn, game.hunger, game.health), (0, 100, 100));
    }

    #[test]
    fn iron_ore_mining_and_cache_round_trip() {
        let mut game = initial_game(42).unwrap();
        game.entities.retain(|e| (e.x, e.y) != (17, 8));
        game.entities.push(Entity::new(EntityKind::IronOre, 17, 8));
        action(&mut game, "mine:17:8").unwrap();
        game.x = -100;
        game.y = -100;
        action(&mut game, "inspect").unwrap();
        game = serde_json::from_str(&serde_json::to_string(&game).unwrap()).unwrap();
        game.x = 16;
        game.y = 8;
        action(&mut game, "inspect").unwrap();
        assert!(game.entities.iter().any(|e| e.kind == EntityKind::IronOre && (e.x, e.y) == (17, 8)));
        assert_eq!(game.mining.iter().find(|m| (m.x, m.y) == (17, 8)).unwrap().hits, 1);
        for _ in 0..4 { action(&mut game, "mine:17:8").unwrap(); }
        assert_eq!((game.inventory.iron, game.inventory.stone), (1, 2));
    }

    #[test]
    fn coal_ore_mining_cache_round_trip_and_torch_crafting() {
        let mut game = initial_game(42).unwrap();
        game.entities.retain(|e| (e.x, e.y) != (17, 8));
        game.entities.push(Entity::new(EntityKind::CoalOre, 17, 8));
        game.inventory.pickaxe = 1;
        game.x = -100;
        game.y = -100;
        action(&mut game, "inspect").unwrap();
        game = serde_json::from_str(&serde_json::to_string(&game).unwrap()).unwrap();
        game.x = 16;
        game.y = 8;
        action(&mut game, "inspect").unwrap();
        assert!(game.entities.iter().any(|e| e.kind == EntityKind::CoalOre && (e.x, e.y) == (17, 8)));
        action(&mut game, "mine_pickaxe:17:8").unwrap();
        action(&mut game, "mine_pickaxe:17:8").unwrap();
        assert_eq!((game.inventory.coal, game.inventory.stone), (1, 2));
        assert_eq!(game.message, "Добыт уголь.");
        assert!(!game.entities.iter().any(|e| e.kind == EntityKind::CoalOre && (e.x, e.y) == (17, 8)));
        game.inventory.planks = 1;
        action(&mut game, "craft_torch").unwrap();
        assert_eq!((game.inventory.coal, game.inventory.planks, game.inventory.torch), (0, 0, 4));
        assert_rejected_unchanged(&mut game, "craft_torch");
    }

    #[test]
    fn campfire_ignition_and_dousing_toggle_safely() {
        let mut game = initial_game(42).unwrap();
        game.entities.retain(|e| (e.x, e.y) != (17, 8));
        game.campfires.clear();
        game.campfires.push(Campfire { x: 17, y: 8, lit: false, cooking: None });
        game.inventory.lighter = 1;
        action(&mut game, "light_fire:17:8").unwrap();
        assert!(game.campfires[0].lit);
        assert_eq!(game.message, "Костёр зажжён.");
        assert_rejected_unchanged(&mut game, "light_fire:17:8");
        game.inventory.raw_meat = 1;
        action(&mut game, "cook_fire:17:8").unwrap();
        assert_eq!(game.campfires[0].cooking, Some(5));
        action(&mut game, "douse_fire:17:8").unwrap();
        assert!(!game.campfires[0].lit);
        assert_eq!(game.campfires[0].cooking, None);
        assert_eq!(game.message, "Костёр потушен.");
        assert_rejected_unchanged(&mut game, "douse_fire:17:8");
        action(&mut game, "light_fire:17:8").unwrap();
        assert!(game.campfires[0].lit);
    }

    #[test]
    fn hostiles_flee_lit_campfires_and_lit_torch() {
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        let mut base = initial_game_with_rules(42, Some(rules)).unwrap();
        base.entities.clear();
        base.campfires.clear();
        base.boats.clear();
        (base.x, base.y) = (10, 8);
        base.spawn_context = Some(hostile_context(true));
        base.next_hostile_id = 2;
        base.ticks = 1;
        let active: HashSet<_> = base.generated_chunks.iter().copied().collect();
        let weights = DEFAULT_NAVIGATION_WEIGHTS;

        // Моб в зоне страха у костра убегает и больше не входит в неё.
        let mut guarded = base.clone();
        guarded.campfires.push(Campfire { x: 11, y: 8, lit: true, cooking: None });
        guarded.hostiles.push(Hostile { id: 1, kind: HostileKind::Zombie, x: 14, y: 8, health: 3, last_dir: 0 });
        for _ in 0..4 { tick_hostiles(&mut guarded, &active, &weights).unwrap(); }
        let mob = &guarded.hostiles[0];
        assert!((mob.x - 11).abs().max((mob.y - 8).abs()) > CAMPFIRE_FEAR_RADIUS, "моб должен убежать от костра");
        for _ in 0..30 {
            tick_hostiles(&mut guarded, &active, &weights).unwrap();
            let mob = &guarded.hostiles[0];
            assert!((mob.x - 11).abs().max((mob.y - 8).abs()) > CAMPFIRE_FEAR_RADIUS, "моб не входит в зону костра");
        }
        assert_eq!(guarded.health, 100, "у костра игрок в безопасности");

        // Зажжённый факел в руках заставляет мобов убегать.
        let mut torch = base.clone();
        torch.player_torch = true;
        torch.hostiles.push(Hostile { id: 1, kind: HostileKind::Zombie, x: 13, y: 8, health: 3, last_dir: 0 });
        let distance = |game: &Game| {
            let mob = &game.hostiles[0];
            (mob.x - game.x).abs().max((mob.y - game.y).abs())
        };
        let before = distance(&torch);
        tick_hostiles(&mut torch, &active, &weights).unwrap();
        assert!(distance(&torch) > before, "моб должен убегать от факела");
        for _ in 0..10 { tick_hostiles(&mut torch, &active, &weights).unwrap(); }
        assert!(distance(&torch) > TORCH_FEAR_RADIUS);
        assert_eq!(torch.health, 100);

        // Без огня тот же моб снова преследует игрока и атакует.
        let mut plain = base.clone();
        plain.hostiles.push(Hostile { id: 1, kind: HostileKind::Zombie, x: 12, y: 8, health: 3, last_dir: 0 });
        for _ in 0..5 { tick_hostiles(&mut plain, &active, &weights).unwrap(); }
        assert!(plain.health < 100, "без огня моб должен атаковать");
    }

    #[test]
    fn hostile_fire_escape_uses_model_and_does_not_oscillate() {
        // C-политика с обученной в Python моделью уводит из света ровно.
        let weights = DEFAULT_FIRE_WEIGHTS;
        let d = unsafe { survive_hostile_fire_decide(-2, 0, 4, 0, 0x1fe, weights.as_ptr(), 0) };
        assert_eq!(d, 6, "модель уводит по диагонали вправо-вверх от костра слева");
        let kept = unsafe { survive_hostile_fire_decide(-2, 0, 4, 2, 0x1fe, weights.as_ptr(), 0) };
        assert_eq!(kept, 2, "прошлое направление того же класса света сохраняется");
        assert_eq!(unsafe { survive_hostile_fire_decide(-2, 0, 4, 0, 0, weights.as_ptr(), 0) }, 0);

        // В мире: моб в зоне костра уходит монотонно, без рывков назад.
        let mut rules = configured_rules();
        rules.world_type = "Плоский".into();
        let mut game = initial_game_with_rules(42, Some(rules)).unwrap();
        game.entities.clear();
        game.campfires.clear();
        game.boats.clear();
        (game.x, game.y) = (10, 8);
        game.campfires.push(Campfire { x: 11, y: 8, lit: true, cooking: None });
        game.hostiles.push(Hostile { id: 1, kind: HostileKind::Zombie, x: 14, y: 8, health: 3, last_dir: 0 });
        game.spawn_context = Some(hostile_context(true));
        game.next_hostile_id = 2;
        game.ticks = 1;
        let active: HashSet<_> = game.generated_chunks.iter().copied().collect();
        let weights = DEFAULT_NAVIGATION_WEIGHTS;
        let mut distances = Vec::new();
        for _ in 0..6 {
            tick_hostiles(&mut game, &active, &weights).unwrap();
            let mob = &game.hostiles[0];
            distances.push((mob.x - 11).abs().max((mob.y - 8).abs()));
        }
        assert!(distances.windows(2).all(|pair| pair[1] >= pair[0]),
                "уход от костра должен быть без рывков: {distances:?}");
        assert!(distances.last().unwrap() > &CAMPFIRE_FEAR_RADIUS);
        assert_eq!(game.health, 100);
    }

    #[test]
    fn animals_choose_wander_targets_outside_campfire_fear_zone() {
        let mut game = initial_game(42).unwrap();
        game.entities.clear();
        game.campfires.clear();
        game.campfires.push(Campfire { x: 16, y: 8, lit: true, cooking: None });
        let active: HashSet<_> = game.generated_chunks.iter().copied().collect();
        for id in 1..60u64 {
            if let Some((x, y)) = choose_wander_target(&game, &active, id, 20, 8) {
                assert!(!near_lit_campfire(&game, x, y), "животное выбрало цель у костра");
            }
        }
    }

    #[test]
    fn respawn_avoids_occupied_spawn_and_is_atomic_when_no_space_exists() {
        let mut game = initial_game(42).unwrap();
        game.health = 0;
        game.hunger = 0;
        game.entities.retain(|e| (e.x, e.y) != (16, 8));
        game.entities.push(Entity::new(EntityKind::Tree, 16, 8));
        action(&mut game, "respawn").unwrap();
        assert_ne!((game.x, game.y), (16, 8));
        assert_eq!((game.health, game.hunger), (100, 100));
        assert_eq!(water_at(&game, game.x, game.y), 0);
        assert!(!game.entities.iter().any(|e| (e.x, e.y) == (game.x, game.y)));
        assert!(action(&mut game, "respawn").is_err());

        game.health = 0;
        for y in -7..=23 {
            for x in 1..=31 {
                game.entities.push(Entity::new(EntityKind::Tree, x, y));
            }
        }
        let before = serde_json::to_string(&game).unwrap();
        assert!(action(&mut game, "respawn").is_err());
        assert_eq!(serde_json::to_string(&game).unwrap(), before);
    }

    fn game_with_target(kind: EntityKind) -> Game {
        let mut game = initial_game(42).unwrap();
        game.entities.retain(|e| (e.x, e.y) != (17, 8));
        game.entities.push(Entity::new(kind, 17, 8));
        game
    }

    #[test]
    fn harvest_targets_bush_once_and_yields_three_berries() {
        let mut game = game_with_target(EntityKind::Bush);
        action(&mut game, "harvest:17:8").unwrap();
        assert_eq!(game.inventory.berries, 3);
        assert_eq!(game.turn, 1);
        assert!(!game.entities.iter().any(|e| (e.x, e.y) == (17, 8)));
        let saved = serde_json::to_string(&game).unwrap();
        assert!(action(&mut game, "harvest:17:8").is_err());
        assert_eq!(serde_json::to_string(&game).unwrap(), saved);
    }

    #[test]
    fn stone_mining_requires_five_hits_by_hand_or_two_with_pickaxe() {
        for (pickaxe, command, required) in [(0, "mine:17:8", 5), (1, "mine:17:8", 5), (1, "mine_pickaxe:17:8", 2)] {
            let mut game = game_with_target(EntityKind::Stone);
            game.inventory.pickaxe = pickaxe;
            for hit in 1..required {
                action(&mut game, command).unwrap();
                assert_eq!(game.mining[0].hits, hit);
                assert_eq!(game.inventory.stone, 0);
                assert!(game.entities.iter().any(|e| e.kind == EntityKind::Stone && (e.x, e.y) == (17, 8)));
            }
            action(&mut game, command).unwrap();
            assert_eq!(game.inventory.stone, 2);
            assert!(game.mining.is_empty());
            assert!(!game.entities.iter().any(|e| (e.x, e.y) == (17, 8)));
            assert_eq!(game.turn, u64::from(required));
        }
    }

    #[test]
    fn pickaxe_applies_to_existing_stone_progress_without_affecting_trees() {
        let mut game = game_with_target(EntityKind::Stone);
        for _ in 0..3 { action(&mut game, "mine:17:8").unwrap(); }
        game.inventory.pickaxe = 1;
        action(&mut game, "mine_pickaxe:17:8").unwrap();
        assert_eq!(game.inventory.stone, 2);
        assert!(game.mining.is_empty());

        let mut game = game_with_target(EntityKind::Stone);
        game.inventory.pickaxe = 1;
        action(&mut game, "mine_pickaxe:17:8").unwrap();
        action(&mut game, "mine:17:8").unwrap();
        assert_eq!(game.mining[0].hits, 2);
        assert_eq!(game.inventory.stone, 0);
        action(&mut game, "mine_pickaxe:17:8").unwrap();
        assert_eq!(game.inventory.stone, 2);

        for axe in [0, 1] {
            let mut game = game_with_target(EntityKind::Tree);
            game.inventory.axe = axe;
            game.inventory.pickaxe = 1;
            for _ in 0..4 { action(&mut game, "mine_pickaxe:17:8").unwrap(); }
            assert_eq!(game.inventory.wood, 0);
            action(&mut game, "mine_pickaxe:17:8").unwrap();
            assert_eq!(game.inventory.wood, if axe == 1 { 4 } else { 2 });
            assert_eq!(game.inventory.apples, 1);
        }
    }

    #[test]
    fn craft_pickaxe_requires_resources_and_is_limited_to_one() {
        let mut game = game_with_target(EntityKind::Stone);
        game.inventory.stone = 3;
        game.inventory.wood = 1;
        action(&mut game, "craft_pickaxe").unwrap();
        assert_eq!((game.inventory.stone, game.inventory.wood, game.inventory.pickaxe, game.turn), (3, 1, 0, 0));
        game.inventory.wood = 2;
        action(&mut game, "craft_pickaxe").unwrap();
        assert_eq!((game.inventory.stone, game.inventory.wood, game.inventory.pickaxe, game.turn), (0, 0, 1, 1));
        game.inventory.stone = 3;
        game.inventory.wood = 2;
        action(&mut game, "craft_pickaxe").unwrap();
        assert_eq!((game.inventory.stone, game.inventory.wood, game.inventory.pickaxe, game.turn), (3, 2, 1, 1));

        game.inventory.wood = 3;
        action(&mut game, "craft").unwrap();
        assert_eq!((game.inventory.stone, game.inventory.wood, game.inventory.axe), (1, 0, 1));
    }

    #[test]
    fn legacy_inventory_and_tree_progress_survive_active_and_cached_saves() {
        let mut game = game_with_target(EntityKind::Tree);
        for _ in 0..4 { action(&mut game, "mine:17:8").unwrap(); }
        for cached in [false, true] {
            let mut saved_game = game.clone();
            if cached {
                saved_game.x = -100;
                saved_game.y = -100;
                action(&mut saved_game, "inspect").unwrap();
            }
            let mut json = serde_json::to_value(&saved_game).unwrap();
            json["inventory"].as_object_mut().unwrap().remove("pickaxe");
            let mut restored: Game = serde_json::from_value(json).unwrap();
            assert_eq!(restored.inventory.pickaxe, 0);
            restored.x = 16;
            restored.y = 8;
            action(&mut restored, "mine:17:8").unwrap();
            assert_eq!((restored.inventory.wood, restored.inventory.apples), (2, 1));
            assert!(restored.mining.is_empty());
        }
    }

    #[test]
    fn stone_progress_survives_cache_and_legacy_gather_removes_it() {
        let mut game = game_with_target(EntityKind::Stone);
        action(&mut game, "mine:17:8").unwrap();
        game.x = -100;
        game.y = -100;
        action(&mut game, "inspect").unwrap();
        let mut game: Game = serde_json::from_str(&serde_json::to_string(&game).unwrap()).unwrap();
        game.x = 16;
        game.y = 8;
        action(&mut game, "inspect").unwrap();
        assert_eq!(game.mining[0].hits, 1);
        for _ in 0..4 { action(&mut game, "mine:17:8").unwrap(); }
        assert_eq!(game.inventory.stone, 2);

        let mut game = game_with_target(EntityKind::Stone);
        action(&mut game, "mine:17:8").unwrap();
        game.entities.retain(|e| (e.x, e.y) == (17, 8) || !within_distance_one(e.x, e.y, 16, 8));
        action(&mut game, "gather").unwrap();
        assert_eq!(game.inventory.stone, 2);
        assert!(game.mining.is_empty());
        action(&mut game, "inspect").unwrap();
    }

    fn within_distance_one(x: i32, y: i32, px: i32, py: i32) -> bool {
        (i64::from(x) - i64::from(px)).abs() + (i64::from(y) - i64::from(py)).abs() <= 1
    }

    #[test]
    fn invalid_actions_and_overflows_are_atomic() {
        let mut game = game_with_target(EntityKind::Bush);
        for command in ["harvest:17", "harvest:17:8:0", "harvest:18:8", "mine:17:8", "mine:bad:8", "mine:18:8", "mine_pickaxe:17:8", "unknown"] {
            let before = serde_json::to_string(&game).unwrap();
            assert!(action(&mut game, command).is_err(), "{command}");
            assert_eq!(serde_json::to_string(&game).unwrap(), before, "{command}");
        }
        game.inventory.berries = u32::MAX;
        let before = serde_json::to_string(&game).unwrap();
        assert!(action(&mut game, "harvest:17:8").is_err());
        assert_eq!(serde_json::to_string(&game).unwrap(), before);

        let mut game = game_with_target(EntityKind::Tree);
        game.mining.push(MiningProgress { x: 17, y: 8, hits: 4 });
        game.inventory.apples = u32::MAX;
        let before = serde_json::to_string(&game).unwrap();
        assert!(action(&mut game, "mine:17:8").is_err());
        assert_eq!(serde_json::to_string(&game).unwrap(), before);

        let mut game = game_with_target(EntityKind::Stone);
        let before = serde_json::to_string(&game).unwrap();
        assert!(action(&mut game, "mine_pickaxe:17:8").is_err());
        assert_eq!(serde_json::to_string(&game).unwrap(), before);
        game.mining.push(MiningProgress { x: 17, y: 8, hits: 4 });
        game.inventory.stone = u32::MAX;
        let before = serde_json::to_string(&game).unwrap();
        assert!(action(&mut game, "mine:17:8").is_err());
        assert_eq!(serde_json::to_string(&game).unwrap(), before);
    }

    #[test]
    fn compressed_chunk_round_trip_preserves_entities_and_progress() {
        let chunk = (-4, 3);
        let entities: Vec<_> = (0..64).map(|pos| {
            let mut entity = Entity::new(
                [EntityKind::Tree, EntityKind::Bush, EntityKind::Stone, EntityKind::Animal][pos % 4],
                chunk.0 * CHUNK + (pos % 8) as i32, chunk.1 * CHUNK + (pos / 8) as i32);
            if entity.kind == EntityKind::Animal { entity.id = Some(pos as u64 + 1); }
            entity
        }).collect();
        let mining = vec![MiningProgress { x: -32, y: 24, hits: 3 }];
        let encoded = encode_chunk(chunk, &entities, &mining, &[], &[]).unwrap();
        assert!(encoded.data.len() < serde_json::to_string(&entities).unwrap().len());
        let (restored, restored_mining, _, _) = decode_chunk(&encoded).unwrap();
        assert_eq!(serde_json::to_string(&entities).unwrap(), serde_json::to_string(&restored).unwrap());
        assert_eq!(serde_json::to_string(&mining).unwrap(), serde_json::to_string(&restored_mining).unwrap());
    }

    #[test]
    fn leaving_and_reentering_restores_changed_and_empty_chunks() {
        let mut game = initial_game(123).unwrap();
        game.entities.retain(|e| chunk_of(e.x, e.y) != (2, 1));
        game.entities.push(Entity::new(EntityKind::Tree, 17, 8));
        game.mining.push(MiningProgress { x: 17, y: 8, hits: 4 });
        game.entities.retain(|e| chunk_of(e.x, e.y) != (0, 0));
        game.x = -100;
        game.y = -100;
        action(&mut game, "inspect").unwrap();
        assert_eq!(game.generated_chunks.len(), 25);
        assert!(game.cached_chunks.iter().any(|c| (c.x, c.y) == (2, 1)));
        assert!(game.entities.iter().all(|e| (e.x.div_euclid(CHUNK) + 13).abs() <= VIEW_RADIUS &&
            (e.y.div_euclid(CHUNK) + 13).abs() <= VIEW_RADIUS));
        let saved = serde_json::to_string(&game).unwrap();
        let mut game: Game = serde_json::from_str(&saved).unwrap();
        game.x = 16;
        game.y = 8;
        action(&mut game, "inspect").unwrap();
        assert_eq!(game.generated_chunks.len(), 25);
        assert!(!game.entities.iter().any(|e| chunk_of(e.x, e.y) == (0, 0)));
        assert_eq!(game.entities.iter().filter(|e| chunk_of(e.x, e.y) == (2, 1)).count(), 1);
        assert_eq!(game.mining[0].hits, 4);
        action(&mut game, "mine:17:8").unwrap();
        assert_eq!(game.inventory.wood, 2);
        assert_eq!(game.inventory.apples, 1);
    }

    #[test]
    fn legacy_state_is_migrated_without_regenerating_old_chunks() {
        let mut game = initial_game(8).unwrap();
        game.version = 1;
        game.cached_chunks.clear();
        game.entities.retain(|e| chunk_of(e.x, e.y) != (0, 0));
        game.x = 80;
        game.y = 80;
        action(&mut game, "inspect").unwrap();
        assert_eq!(game.version, 2);
        game.x = 16;
        game.y = 8;
        action(&mut game, "inspect").unwrap();
        assert!(!game.entities.iter().any(|e| chunk_of(e.x, e.y) == (0, 0)));
    }

    #[test]
    fn corrupted_or_duplicate_cache_is_rejected() {
        let mut game = initial_game(3).unwrap();
        game.x = -100;
        game.y = -100;
        action(&mut game, "inspect").unwrap();
        let entry = game.cached_chunks.iter_mut().find(|c| (c.x, c.y) == (2, 1)).unwrap();
        entry.data = "bad".into();
        game.x = 16;
        game.y = 8;
        assert!(action(&mut game, "inspect").is_err());

        let mut game = initial_game(3).unwrap();
        game.generated_chunks.push(game.generated_chunks[0]);
        assert!(action(&mut game, "inspect").is_err());
    }

    #[test]
    fn duplicate_coordinates_are_deduplicated_on_load() {
        let mut game = initial_game(42).unwrap();
        let sample = game.entities[0].clone();
        game.entities.push(sample.clone());
        let unique_entities = game.entities.len() - 1;
        game.mining.push(MiningProgress { x: sample.x, y: sample.y, hits: 1 });
        game.mining.push(MiningProgress { x: sample.x, y: sample.y, hits: 2 });
        // Дубли по координатам лечатся при загрузке: одна клетка — одна запись.
        action(&mut game, "inspect").unwrap();
        assert_eq!(game.entities.len(), unique_entities, "дубль сущности отброшен");
        let mut positions = HashSet::new();
        assert!(game.entities.iter().all(|entity| positions.insert((entity.x, entity.y))));
        assert_eq!(game.mining.len(), 1, "дубль прогресса добычи отброшен");
        assert_eq!(game.mining[0].hits, 1, "сохраняется первая запись");
    }

    #[test]
    fn validate_metadata_rejects_duplicate_entity_and_mining_coordinates() {
        let mut game = initial_game(42).unwrap();
        assert!(validate_metadata(&game).is_ok());
        let duplicate = game.entities[0].clone();
        game.entities.push(duplicate);
        assert_eq!(validate_metadata(&game).unwrap_err(), "duplicate entity coordinates");

        let mut game = initial_game(42).unwrap();
        let entity = game.entities[0].clone();
        game.mining.push(MiningProgress { x: entity.x, y: entity.y, hits: 1 });
        game.mining.push(MiningProgress { x: entity.x, y: entity.y, hits: 2 });
        assert_eq!(validate_metadata(&game).unwrap_err(), "duplicate mining coordinates");
    }

    #[test]
    fn decode_chunk_rejects_duplicate_positions() {
        let mut game = initial_game(42).unwrap();
        let chunk = (2, 1);
        let entities: Vec<Entity> = game.entities.iter()
            .filter(|entity| chunk_of(entity.x, entity.y) == chunk).cloned().collect();
        assert!(!entities.is_empty());
        let mut duplicates = entities.clone();
        duplicates.push(entities[0].clone());
        let encoded = encode_chunk(chunk, &duplicates, &[], &[], &[]).unwrap();
        assert_eq!(decode_chunk(&encoded).err().as_deref(), Some("duplicate cached entity position"));

        let mut target = entities.iter().find(|entity| entity.kind != EntityKind::Animal)
            .expect("в чанке есть обычная сущность").clone();
        target.kind = EntityKind::Stone;
        let mining = vec![MiningProgress { x: target.x, y: target.y, hits: 1 },
                          MiningProgress { x: target.x, y: target.y, hits: 2 }];
        let encoded = encode_chunk(chunk, &[target], &mining, &[], &[]).unwrap();
        assert_eq!(decode_chunk(&encoded).err().as_deref(), Some("duplicate cached mining position"));
    }

    #[test]
    fn tent_tile_blocks_placement_and_movement() {
        let mut game = initial_game(42).unwrap();
        game.entities.retain(|entity| !within_distance_one(entity.x, entity.y, 16, 8));
        game.inventory.tent = 1;
        game.inventory.campfire = 1;
        game.inventory.chest = 1;
        action(&mut game, "place_tent:17:8").unwrap();
        assert_rejected_unchanged(&mut game, "place_fire:17:8");
        assert_rejected_unchanged(&mut game, "place_chest:17:8");
        let active: HashSet<_> = game.generated_chunks.iter().copied().collect();
        assert!(animal_destination(&game, &active, 17, 9, 0, -1).is_none(),
                "животное не заходит на клетку палатки");
    }

    fn assert_rejected_unchanged(game: &mut Game, command: &str) {
        let before = serde_json::to_string(game).unwrap();
        assert!(action(game, command).is_err(), "{command}");
        assert_eq!(serde_json::to_string(game).unwrap(), before, "{command}");
    }

    #[test]
    fn recipes_eating_and_failures_are_atomic() {
        let mut game = initial_game(42).unwrap();
        for cmd in ["craft_planks", "craft_campfire", "craft_lighter", "eat_raw_meat", "eat_cooked_meat"] {
            assert_rejected_unchanged(&mut game, cmd);
        }
        game.inventory.wood = 1;
        game.inventory.stone = 3;
        action(&mut game, "craft_planks").unwrap();
        assert_eq!((game.inventory.wood, game.inventory.planks), (0, 4));
        action(&mut game, "craft_campfire").unwrap();
        action(&mut game, "craft_lighter").unwrap();
        assert_eq!((game.inventory.planks, game.inventory.stone, game.inventory.campfire, game.inventory.lighter), (0, 0, 1, 1));
        game.inventory.planks = 1;
        game.inventory.stone = 1;
        assert_rejected_unchanged(&mut game, "craft_lighter");
        game.inventory.raw_meat = 1;
        game.inventory.cooked_meat = 1;
        game.hunger = 30;
        // Keep this test away from the hunger decrement boundary.
        game.turn = 0;
        action(&mut game, "eat_raw_meat").unwrap();
        assert_eq!(game.hunger, 38);
        action(&mut game, "eat_cooked_meat").unwrap();
        assert_eq!(game.hunger, 63);
        game.inventory.planks = 7;
        assert_rejected_unchanged(&mut game, "craft_chest");
        game.inventory.planks = 8;
        action(&mut game, "craft_chest").unwrap();
        assert_eq!((game.inventory.planks, game.inventory.chest), (0, 1));
        game.inventory.planks = u32::MAX;
        game.inventory.wood = 1;
        assert_rejected_unchanged(&mut game, "craft_planks");
    }

    #[test]
    fn fire_workflow_ticks_json_and_atomic_failures() {
        let mut game = initial_game(42).unwrap();
        game.entities.retain(|e| (e.x, e.y) != (17, 8));
        game.inventory.campfire = 1;
        assert_rejected_unchanged(&mut game, "place_fire:16:8");
        assert_rejected_unchanged(&mut game, "place_fire:18:8");
        action(&mut game, "place_fire:17:8").unwrap();
        assert_rejected_unchanged(&mut game, "place_fire:17:8");
        assert_rejected_unchanged(&mut game, "light_fire:17:8");
        assert_rejected_unchanged(&mut game, "cook_fire:17:8");
        game.inventory.lighter = 1;
        action(&mut game, "light_fire:17:8").unwrap();
        assert_rejected_unchanged(&mut game, "light_fire:17:8");
        assert_rejected_unchanged(&mut game, "cook_fire:17:8");
        game.inventory.raw_meat = 1;
        action(&mut game, "cook_fire:17:8").unwrap();
        assert_rejected_unchanged(&mut game, "cook_fire:17:8");
        assert_rejected_unchanged(&mut game, "take_fire:17:8");
        let turn = game.turn;
        let hunger = game.hunger;
        for remaining in (0..5).rev() {
            action(&mut game, "tick").unwrap();
            assert_eq!(game.campfires[0].cooking, Some(remaining));
            assert_eq!(game.turn, turn);
            assert_eq!(game.hunger, hunger);
        }
        assert_eq!(game.ticks, 5);
        let json = serde_json::to_value(&game).unwrap();
        assert_eq!(json["fires"][0], serde_json::json!({"x":17,"y":8,"lit":true,"cooking":0}));
        game.inventory.cooked_meat = u32::MAX;
        assert_rejected_unchanged(&mut game, "take_fire:17:8");
        game.inventory.cooked_meat = 0;
        action(&mut game, "take_fire:17:8").unwrap();
        assert_eq!(game.inventory.cooked_meat, 1);
        assert_eq!(game.campfires[0].cooking, None);
        assert_rejected_unchanged(&mut game, "take_fire:17:8");
    }

    #[test]
    fn grazing_stops_animal_and_is_interrupted_by_attack() {
        let mut game = game_with_target(EntityKind::Animal);
        game.entities.retain(|e| e.kind != EntityKind::Animal || (e.x, e.y) == (17, 8));
        let tick = (1..=1000).find(|&n|
            unsafe { survive_mob_graze(0, noise(game.seed ^ n ^ 0x4a2d, 17, 8) as u32) } == 1
        ).unwrap();
        game.ticks = tick - 1;
        action(&mut game, "tick").unwrap();
        let animal = game.entities.iter().find(|e| e.kind == EntityKind::Animal).unwrap();
        assert!(animal.grazing);
        assert_eq!((animal.x, animal.y), (17, 8));
        let encoded = encode_chunk((2, 1), &[animal.clone()], &[], &[], &[]).unwrap();
        let decoded = decode_chunk(&encoded).unwrap();
        assert!(decoded.0[0].grazing);
        action(&mut game, "attack:17:8").unwrap();
        let animal = game.entities.iter().find(|e| e.kind == EntityKind::Animal).unwrap();
        assert!(!animal.grazing);
        assert_eq!(animal.scared, 5);
    }

    #[test]
    fn animal_attack_flee_stable_id_and_chunk_cache() {
        let mut game = game_with_target(EntityKind::Animal);
        game.entities.retain(|e| e.kind != EntityKind::Animal || (e.x, e.y) == (17, 8));
        game.entities.retain(|e| (e.x, e.y) != (18, 8));
        assert_rejected_unchanged(&mut game, "attack:16:8");
        assert_rejected_unchanged(&mut game, "attack:18:8");
        action(&mut game, "attack:17:8").unwrap();
        let animal = game.entities.iter().find(|e| e.kind == EntityKind::Animal).unwrap();
        let id = animal.id.unwrap();
        assert_eq!((animal.health, animal.scared), (2, 5));
        let player_health = game.health;
        action(&mut game, "tick").unwrap();
        let animal = game.entities.iter().find(|e| e.id == Some(id)).unwrap();
        assert_eq!((animal.x, animal.y, animal.health, animal.scared), (18, 8, 2, 4));
        game.x = -100;
        game.y = -100;
        action(&mut game, "inspect").unwrap();
        for _ in 0..6 { action(&mut game, "tick").unwrap(); }
        let saved = serde_json::to_string(&game).unwrap();
        let mut game: Game = serde_json::from_str(&saved).unwrap();
        game.x = 17;
        game.y = 8;
        action(&mut game, "inspect").unwrap();
        let animal = game.entities.iter().find(|e| e.id == Some(id)).unwrap();
        assert_eq!((animal.x, animal.y, animal.health, animal.scared), (18, 8, 2, 4));
        action(&mut game, "attack:18:8").unwrap();
        action(&mut game, "attack:18:8").unwrap();
        assert_eq!(game.inventory.raw_meat, 1);
        assert_eq!(game.health, player_health);
        assert!(!game.entities.iter().any(|e| e.id == Some(id)));
        assert_rejected_unchanged(&mut game, "attack:18:8");
    }

    #[test]
    fn inactive_fire_is_saved_but_not_simulated() {
        let mut game = initial_game(7).unwrap();
        game.campfires.push(Campfire { x: 17, y: 8, lit: true, cooking: Some(5) });
        game.x = -100;
        game.y = -100;
        action(&mut game, "inspect").unwrap();
        for _ in 0..6 { action(&mut game, "tick").unwrap(); }
        assert_eq!(game.campfires[0].cooking, Some(5));
        let mut game: Game = serde_json::from_str(&serde_json::to_string(&game).unwrap()).unwrap();
        game.x = 16;
        game.y = 8;
        action(&mut game, "tick").unwrap();
        assert_eq!(game.campfires[0].cooking, Some(4));
    }

    #[test]
    fn legacy_cached_animals_get_ids_without_changing_chunk_bytes() {
        let mut animal = Entity::new(EntityKind::Animal, 17, 8);
        animal.id = Some(1);
        let encoded = encode_chunk((2, 1), &[animal.clone()], &[], &[], &[]).unwrap();
        animal.health = 1;
        animal.scared = 5;
        let damaged = encode_chunk((2, 1), &[animal], &[], &[], &[]).unwrap();
        assert_eq!(encoded.data, damaged.data);
        let mut legacy = damaged.clone();
        legacy.animals.clear();
        let (old_entities, _, _, _) = decode_chunk(&legacy).unwrap();
        assert_eq!((old_entities[0].id, old_entities[0].health, old_entities[0].scared), (None, 3, 0));
        let (entities, _, _, _) = decode_chunk(&damaged).unwrap();
        assert_eq!((entities[0].id, entities[0].health, entities[0].scared), (Some(1), 1, 5));
    }

    #[test]
    fn blocked_flee_and_invalid_metadata_are_safe() {
        let mut game = game_with_target(EntityKind::Animal);
        game.entities.retain(|e| (e.x, e.y) != (18, 8));
        game.entities.push(Entity::new(EntityKind::Stone, 18, 8));
        action(&mut game, "attack:17:8").unwrap();
        let id = game.entities.iter().find(|e| (e.x, e.y) == (17, 8)).unwrap().id;
        action(&mut game, "tick").unwrap();
        let animal = game.entities.iter().find(|e| e.id == id).unwrap();
        assert_eq!((animal.x, animal.y, animal.scared), (17, 8, 4));
        game.campfires.push(Campfire { x: 17, y: 9, lit: false, cooking: Some(2) });
        assert_rejected_unchanged(&mut game, "inspect");
    }

    #[test]
    fn scared_animal_uses_other_flee_axis_when_preferred_axis_is_blocked() {
        let mut game = initial_game(42).unwrap();
        game.entities.retain(|e| e.kind != EntityKind::Animal &&
            ![(17, 9), (18, 9), (17, 10), (18, 10)].contains(&(e.x, e.y)));
        let mut animal = Entity::new(EntityKind::Animal, 17, 9);
        animal.scared = 5;
        game.entities.push(animal);
        game.entities.push(Entity::new(EntityKind::Stone, 18, 9));
        game.entities.push(Entity::new(EntityKind::Stone, 18, 10));
        action(&mut game, "inspect").unwrap();
        let id = game.entities.iter().find(|e| e.kind == EntityKind::Animal).unwrap().id;
        action(&mut game, "craft_planks").unwrap_err();
        assert_eq!((game.entities.iter().find(|e| e.id == id).unwrap().x,
                    game.entities.iter().find(|e| e.id == id).unwrap().y), (17, 9));
        game.inventory.wood = 1;
        action(&mut game, "craft_planks").unwrap();
        assert_eq!((game.entities.iter().find(|e| e.id == id).unwrap().x,
                    game.entities.iter().find(|e| e.id == id).unwrap().y), (17, 9));
        action(&mut game, "tick").unwrap();
        let animal = game.entities.iter().find(|e| e.id == id).unwrap();
        assert_eq!((animal.x, animal.y, animal.scared), (17, 10, 4));
    }

    #[test]
    fn legacy_defaults_and_unloaded_cache_validation() {
        let mut game = initial_game(44).unwrap();
        game.x = -100;
        game.y = -100;
        action(&mut game, "inspect").unwrap();
        let mut json = serde_json::to_value(&game).unwrap();
        for field in ["fires", "ticks", "next_animal_id"] { json.as_object_mut().unwrap().remove(field); }
        for field in ["planks", "campfire", "lighter", "raw_meat", "cooked_meat"] {
            json["inventory"].as_object_mut().unwrap().remove(field);
        }
        for entity in json["entities"].as_array_mut().unwrap() {
            entity.as_object_mut().unwrap().remove("id");
        }
        for chunk in json["cached_chunks"].as_array_mut().unwrap() {
            chunk.as_object_mut().unwrap().remove("animals");
        }
        let mut restored: Game = serde_json::from_value(json).unwrap();
        action(&mut restored, "inspect").unwrap();
        assert!(restored.campfires.is_empty());
        assert!(restored.entities.iter().filter(|e| e.kind == EntityKind::Animal).all(|e| e.id.is_some()));
        restored.cached_chunks[0].data = "bad".into();
        assert_rejected_unchanged(&mut restored, "inspect");
    }

    #[test]
    fn occupied_fire_placement_and_meat_overflow_do_not_lose_items() {
        for kind in [EntityKind::Tree, EntityKind::Stone, EntityKind::Bush, EntityKind::Animal] {
            let mut game = game_with_target(kind);
            game.inventory.campfire = 1;
            assert_rejected_unchanged(&mut game, "place_fire:17:8");
        }
        let mut game = game_with_target(EntityKind::Animal);
        action(&mut game, "attack:17:8").unwrap();
        action(&mut game, "attack:17:8").unwrap();
        game.inventory.raw_meat = u32::MAX;
        assert_rejected_unchanged(&mut game, "attack:17:8");
    }

    #[test]
    fn player_cannot_walk_into_entities_or_campfires() {
        for kind in [EntityKind::Tree, EntityKind::Stone, EntityKind::Bush, EntityKind::Animal] {
            let mut game = game_with_target(kind);
            let before = (game.x, game.y, game.turn, game.hunger);
            action(&mut game, "right").unwrap();
            assert_eq!((game.x, game.y, game.turn, game.hunger), before);
        }
        let mut game = initial_game(42).unwrap();
        game.entities.clear();
        game.campfires.push(Campfire { x: 17, y: 8, lit: true, cooking: None });
        let before = (game.x, game.y, game.turn, game.hunger);
        action(&mut game, "right").unwrap();
        assert_eq!((game.x, game.y, game.turn, game.hunger), before);
        game.campfires.clear();
        action(&mut game, "right").unwrap();
        assert_eq!((game.x, game.y), (17, 8));
    }

    #[test]
    fn terrain_has_rivers_lakes_and_oceans_and_legacy_chunks_remain_land() {
        let seed = 42;
        let mut counts = [0usize; 4];
        for y in -450..450 {
            for x in -450..450 {
                counts[terrain(seed, x, y) as usize] += 1;
            }
        }
        assert!(counts.iter().all(|count| *count > 100), "{counts:?}");
        let mut game = initial_game(seed).unwrap();
        let original: Vec<_> = game.generated_chunks.iter().copied()
            .chain(game.cached_chunks.iter().map(|c| (c.x, c.y))).collect();
        game.legacy_land = None;
        action(&mut game, "inspect").unwrap();
        assert!(original.iter().all(|chunk| game.legacy_land.as_ref().unwrap().contains(chunk)));
        game.x = 400;
        game.y = 400;
        action(&mut game, "inspect").unwrap();
        assert!(original.iter().all(|chunk| water_at(&game, chunk.0 * CHUNK, chunk.1 * CHUNK) == 0));
        let saved = serde_json::to_string(&game).unwrap();
        let mut loaded: Game = serde_json::from_str(&saved).unwrap();
        action(&mut loaded, "inspect").unwrap();
        assert_eq!(game.water, loaded.water);
        let water_tile = (-400..400).flat_map(|y| (-400..400).map(move |x| (x, y)))
            .find(|&(x, y)| terrain(seed, x, y) >= 2).unwrap();
        loaded.x = water_tile.0;
        loaded.y = water_tile.1;
        action(&mut loaded, "inspect").unwrap();
        assert!(water_at(&loaded, water_tile.0, water_tile.1) >= 2);
        loaded.legacy_land = None;
        action(&mut loaded, "inspect").unwrap();
        assert_eq!(water_at(&loaded, water_tile.0, water_tile.1), 0);
        loaded.x = -400;
        loaded.y = -400;
        action(&mut loaded, "inspect").unwrap();
        loaded.x = water_tile.0;
        loaded.y = water_tile.1;
        action(&mut loaded, "inspect").unwrap();
        assert_eq!(water_at(&loaded, water_tile.0, water_tile.1), 0);
    }

    #[test]
    fn drowning_river_boat_and_oar_work_across_saves() {
        let mut game = initial_game(42).unwrap();
        let mut shore = None;
        'outer: for y in -400..400 {
            for x in -400..400 {
                if terrain(game.seed, x, y) == 0 && terrain(game.seed, x + 1, y) >= 2 &&
                    terrain(game.seed, x + 2, y) >= 2 {
                    shore = Some((x, y));
                    break 'outer;
                }
            }
        }
        let (x, y) = shore.unwrap();
        game.x = x;
        game.y = y;
        action(&mut game, "inspect").unwrap();
        game.entities.clear();
        game.inventory.planks = 9;
        action(&mut game, "craft_oar").unwrap();
        action(&mut game, "craft_boat").unwrap();
        action(&mut game, "craft_oar").unwrap();
        assert_eq!((game.inventory.planks, game.inventory.boat, game.inventory.oar), (0, 1, 1));
        action(&mut game, &format!("place_boat:{}:{y}", x + 1)).unwrap();
        assert_eq!(game.inventory.boat, 0);
        action(&mut game, &format!("board_boat:{}:{y}", x + 1)).unwrap();
        assert!(game.in_boat);
        let health = game.health;
        action(&mut game, "tick").unwrap();
        assert_eq!(game.health, health);
        game.inventory.oar = 0;
        action(&mut game, "right").unwrap();
        assert_eq!(game.x, x + 1);
        game.inventory.oar = 1;
        action(&mut game, "right").unwrap();
        assert_eq!((game.x, game.boats[0].x), (x + 2, x + 2));
        action(&mut game, "left").unwrap();
        let mut game: Game = serde_json::from_str(&serde_json::to_string(&game).unwrap()).unwrap();
        action(&mut game, "inspect").unwrap();
        assert!(game.in_boat);
        action(&mut game, "leave_boat").unwrap();
        assert!(!game.in_boat);
        assert_eq!(water_at(&game, game.x, game.y), 0);
        assert_eq!((game.x - (x + 1)).abs() + (game.y - y).abs(), 1);
        game.x = x + 2;
        game.y = y;
        action(&mut game, "tick").unwrap();
        assert_eq!(game.health, health - 5);
        let (rx, ry) = (-400..400).flat_map(|y| (-400..400).map(move |x| (x, y)))
            .find(|&(x, y)| terrain(42, x, y) == 1).unwrap();
        game.x = rx;
        game.y = ry;
        let health = game.health;
        action(&mut game, "tick").unwrap();
        assert_eq!(game.health, health);
    }

    #[test]
    fn diagonal_player_movement_uses_sprite_geometry() {
        let mut game = initial_game(42).unwrap();
        game.entities.clear();
        game.entities.push(Entity::new(EntityKind::Stone, 17, 8));
        // Геометрия камня перекрывает диагональную траекторию — шаг блокируется.
        let turn = game.turn;
        action(&mut game, "up_right").unwrap();
        assert_eq!((game.x, game.y, game.turn), (16, 8, turn));
        // Без камня диагональ в свободную клетку разрешена.
        game.entities.clear();
        action(&mut game, "up_right").unwrap();
        assert_eq!((game.x, game.y), (17, 7));
        // Целевая клетка занята кустом — шаг в неё невозможен по геометрии.
        game.entities.push(Entity::new(EntityKind::Bush, 18, 6));
        let turn = game.turn;
        action(&mut game, "up_right").unwrap();
        assert_eq!((game.x, game.y, game.turn), (17, 7, turn));
    }

    #[test]
    fn old_water_chunks_remain_unchanged_when_terrain_algorithm_changes() {
        let mut game = initial_game(42).unwrap();
        let point = (-500..500).flat_map(|y| (-500..500).map(move |x| (x, y)))
            .find(|&(x, y)| legacy_terrain(42, x, y) != terrain(42, x, y)).unwrap();
        game.x = point.0;
        game.y = point.1;
        action(&mut game, "inspect").unwrap();
        game.legacy_water = None;
        action(&mut game, "inspect").unwrap();
        assert_eq!(water_at(&game, point.0, point.1), legacy_terrain(42, point.0, point.1));
        game.x = 700;
        game.y = 700;
        action(&mut game, "inspect").unwrap();
        let mut game: Game = serde_json::from_str(&serde_json::to_string(&game).unwrap()).unwrap();
        game.x = point.0;
        game.y = point.1;
        action(&mut game, "inspect").unwrap();
        assert_eq!(water_at(&game, point.0, point.1), legacy_terrain(42, point.0, point.1));
    }

    #[test]
    fn legacy_boat_is_validated_against_original_water() {
        let mut game = initial_game(42).unwrap();
        let (x, y) = (-500..500).flat_map(|y| (-500..500).map(move |x| (x, y)))
            .find(|&(x, y)| legacy_terrain(42, x, y) == 1 && terrain(42, x, y) == 0).unwrap();
        game.x = x;
        game.y = y;
        action(&mut game, "inspect").unwrap();
        game.legacy_water = None;
        game.boats.push(Boat { x, y });
        game.in_boat = true;
        action(&mut game, "inspect").unwrap();
        assert!(game.in_boat);
        assert_eq!(water_at(&game, x, y), 1);
    }

    #[test]
    fn shoreline_masks_round_water_boundaries() {
        let mut game = initial_game(42).unwrap();
        let point = (-500..500).flat_map(|y| (-500..500).map(move |x| (x, y)))
            .find(|&(x, y)| terrain(42, x, y) >= 2).unwrap();
        game.x = point.0;
        game.y = point.1;
        action(&mut game, "inspect").unwrap();
        assert!(game.shoreline.iter().any(|&(_, _, kind, mask)| kind > 0 && mask != u16::MAX));
    }

    #[test]
    fn movement_rejects_unloaded_chunk_and_fire_collision() {
        let mut game = initial_game(42).unwrap();
        game.entities.clear();
        game.campfires.push(Campfire { x: 17, y: 8, lit: false, cooking: None });
        let active: HashSet<_> = game.generated_chunks.iter().copied().collect();
        assert!(animal_destination(&game, &active, 18, 8, -1, 0).is_none());
        let outside_x = (game.x.div_euclid(CHUNK) + VIEW_RADIUS + 1) * CHUNK;
        assert!(animal_destination(&game, &active, outside_x - 1, 8, 1, 0).is_none());
    }
}
