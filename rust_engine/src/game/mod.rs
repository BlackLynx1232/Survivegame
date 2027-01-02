use magnus::{Error, Ruby};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::io::{Read, Write};
use std::sync::{OnceLock, RwLock};
use flate2::{Compression, read::ZlibDecoder, write::ZlibEncoder};

mod weather;
mod storage;
mod world;
use weather::*;
use storage::*;
use world::*;

mod ai;
mod actions;
use ai::*;
use actions::*;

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

// В C живёт только низкоуровневая логика ИИ (rust_engine/native/mob_ai.c):
// решения мобов, локальная навигация и избегание огня с весами, обученными
// в Python. Игровые правила и массовая симуляция остаются в Rust.
extern "C" {
    fn survive_mob_decide(dx_player: i32, dy_player: i32, scared: u32, random: u32) -> i32;
    fn survive_mob_graze(scared: u32, random: u32) -> i32;
    fn survive_hostile_decide(dx_player: i32, dy_player: i32, passable: u32, random: u32) -> i32;
    fn survive_hostile_fire_decide(dx: i32, dy: i32, radius: i32, prev_dir: i32,
        passable: u32, weights: *const f64, random: u32) -> i32;
    fn survive_navigation_decide(tiles: *const u8, goal_x: i32, goal_y: i32,
        weights: *const f64, passable: u32, random: u32) -> i32;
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

// Правило хода в лодке — игровое правило движка (нужны вёсла, вода под целью
// и свободная клетка), поэтому живёт в Rust, а не в C-модуле ИИ.
fn boat_can_move(dx: i32, dy: i32, has_oar: bool, water: bool, occupied: bool) -> bool {
    has_oar && water && !occupied &&
        (-1..=1).contains(&dx) && (-1..=1).contains(&dy) && (dx != 0 || dy != 0)
}


#[cfg(test)]
thread_local! {
    static GENERATE_NEARBY_CALLS: std::cell::Cell<usize> = const { std::cell::Cell::new(0) };
}





fn assign_animal_ids(game: &mut Game) -> Result<(), String> {
    for animal in game.entities.iter_mut().filter(|e| e.kind == EntityKind::Animal && e.id.is_none()) {
        let next = game.next_animal_id.checked_add(1).ok_or("animal id overflow")?;
        animal.id = Some(game.next_animal_id);
        game.next_animal_id = next;
    }
    Ok(())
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
















const SLEEP_SHIFT_CENTER: i32 = 40;
const SLEEP_SHIFT_MAX_STEPS: u32 = 4096;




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
mod tests;
