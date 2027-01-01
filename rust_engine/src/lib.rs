use image::{imageops, ImageFormat, RgbaImage};
use magnus::{function, Error, Object, RArray, RString, Ruby};
use rayon::join;
use rayon::prelude::*;
use sha2::{Digest, Sha256};
use std::fs;
use std::io::Cursor;
use std::path::{Path, PathBuf};
use serde::{Deserialize, Serialize};
use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

mod game;
mod renderer;
mod visibility;

struct FrameCounter {
    started: Instant,
    frames: u32,
    fps: f64,
}

impl FrameCounter {
    fn record(&mut self, now: Instant) -> f64 {
        self.frames = self.frames.saturating_add(1);
        let elapsed = now.duration_since(self.started);
        if elapsed >= Duration::from_secs(1) {
            self.fps = f64::from(self.frames) / elapsed.as_secs_f64();
            self.frames = 0;
            self.started = now;
        }
        self.fps
    }
}

fn frame_counter() -> &'static Mutex<FrameCounter> {
    static COUNTER: OnceLock<Mutex<FrameCounter>> = OnceLock::new();
    COUNTER.get_or_init(|| Mutex::new(FrameCounter {
        started: Instant::now(), frames: 0, fps: 0.0,
    }))
}

fn frame_rate() -> f64 {
    frame_counter().lock().expect("frame counter mutex poisoned").record(Instant::now())
}

fn reset_frame_rate() {
    if let Ok(mut counter) = frame_counter().lock() {
        *counter = FrameCounter { started: Instant::now(), frames: 0, fps: 0.0 };
    }
}

const SEASONS: &[(&str, &[&str])] = &[
    ("Весна", &["Март", "Апрель", "Май"]),
    ("Лето", &["Июнь", "Июль", "Август"]),
    ("Осень", &["Сентябрь", "Октябрь", "Ноябрь"]),
    ("Зима", &["Декабрь", "Январь", "Февраль"]),
];

const SEASON_DEFAULT_DURATION: i64 = 30;
const DAY_PART_DEFAULT_DURATION: i64 = 6;

fn season_names(ruby: &Ruby) -> RArray {
    ruby.ary_from_vec(SEASONS.iter().map(|(name, _)| *name).collect())
}

fn months_for_season(ruby: &Ruby, season: String) -> Result<RArray, Error> {
    let months = SEASONS
        .iter()
        .find_map(|(name, months)| (*name == season).then_some(*months))
        .ok_or_else(|| {
            Error::new(
                ruby.exception_arg_error(),
                format!("unknown season: {season}"),
            )
        })?;

    Ok(ruby.ary_from_vec(months.to_vec()))
}

fn default_month_for_season(ruby: &Ruby, season: String) -> Result<String, Error> {
    SEASONS
        .iter()
        .find_map(|(name, months)| (*name == season).then_some(months[0].to_owned()))
        .ok_or_else(|| {
            Error::new(
                ruby.exception_arg_error(),
                format!("unknown season: {season}"),
            )
        })
}

fn duration_default(period: &str) -> Option<i64> {
    match period {
        "season" => Some(SEASON_DEFAULT_DURATION),
        "day_part" => Some(DAY_PART_DEFAULT_DURATION),
        _ => None,
    }
}

fn clamp_duration(current: i64, delta: i64, maximum: i64) -> i64 {
    current.saturating_add(delta).clamp(0, maximum)
}

fn default_duration(ruby: &Ruby, period: String) -> Result<i64, Error> {
    duration_default(&period).ok_or_else(|| {
        Error::new(
            ruby.exception_arg_error(),
            format!("unknown duration period: {period}"),
        )
    })
}

fn adjust_duration(ruby: &Ruby, period: String, current: i64, delta: i64) -> Result<i64, Error> {
    let default = duration_default(&period).ok_or_else(|| {
        Error::new(
            ruby.exception_arg_error(),
            format!("unknown duration period: {period}"),
        )
    })?;
    let maximum = default * 3;
    Ok(clamp_duration(current, delta, maximum))
}

fn next_option_index(current: &str, options: &[String]) -> Option<usize> {
    if options.is_empty() {
        return None;
    }

    Some(
        options
            .iter()
            .position(|option| option == current)
            .map_or(0, |index| (index + 1) % options.len()),
    )
}

fn cycle_option(ruby: &Ruby, current: String, options: RArray) -> Result<String, Error> {
    let options = options.to_vec::<String>()?;
    let Some(next_index) = next_option_index(&current, &options) else {
        return Err(Error::new(
            ruby.exception_arg_error(),
            "options cannot be empty",
        ));
    };
    Ok(options[next_index].clone())
}

fn image_dimensions(width: u32, height: u32) -> [(u32, u32, u32, u32); 4] {
    let left_width = width / 2;
    let top_height = height / 2;
    [
        (0, 0, left_width, top_height),
        (left_width, 0, width - left_width, top_height),
        (0, top_height, left_width, height - top_height),
        (
            left_width,
            top_height,
            width - left_width,
            height - top_height,
        ),
    ]
}

fn crop_region(image: &RgbaImage, bounds: (u32, u32, u32, u32)) -> RgbaImage {
    let (x, y, width, height) = bounds;
    imageops::crop_imm(image, x, y, width, height).to_image()
}

fn generate_top_left(image: &RgbaImage) -> RgbaImage {
    crop_region(image, image_dimensions(image.width(), image.height())[0])
}

fn generate_top_right(image: &RgbaImage) -> RgbaImage {
    crop_region(image, image_dimensions(image.width(), image.height())[1])
}

fn generate_bottom_left(image: &RgbaImage) -> RgbaImage {
    crop_region(image, image_dimensions(image.width(), image.height())[2])
}

fn generate_bottom_right(image: &RgbaImage) -> RgbaImage {
    crop_region(image, image_dimensions(image.width(), image.height())[3])
}

fn generate_four_quadrants(image: &RgbaImage) -> Result<[RgbaImage; 4], String> {
    let pool = rayon::ThreadPoolBuilder::new()
        .num_threads(worker_threads())
        .build()
        .map_err(|error| format!("failed to create four-worker image pool: {error}"))?;

    Ok(pool.install(|| {
        let (top_left, (top_right, (bottom_left, bottom_right))) = join(
            || generate_top_left(image),
            || {
                join(
                    || generate_top_right(image),
                    || {
                        join(
                            || generate_bottom_left(image),
                            || generate_bottom_right(image),
                        )
                    },
                )
            },
        );

        [top_left, top_right, bottom_left, bottom_right]
    }))
}

fn cache_image(source_path: &Path, cache_dir: &Path) -> Result<PathBuf, String> {
    let source_bytes = fs::read(source_path)
        .map_err(|error| format!("failed to read {}: {error}", source_path.display()))?;
    let cache_key = format!("{:x}", Sha256::digest(&source_bytes));
    let image_cache = cache_dir.join(cache_key);
    let output_path = image_cache.join("complete.png");
    let part_paths: [PathBuf; 4] =
        std::array::from_fn(|index| image_cache.join(format!("part-{index}.png")));

    if output_path.is_file() && part_paths.iter().all(|path| path.is_file()) {
        return Ok(output_path);
    }

    let image = image::load_from_memory(&source_bytes)
        .map_err(|error| format!("failed to decode {}: {error}", source_path.display()))?
        .to_rgba8();
    let quadrants = generate_four_quadrants(&image)?;
    fs::create_dir_all(&image_cache)
        .map_err(|error| format!("failed to create image cache: {error}"))?;

    for (part, path) in quadrants.iter().zip(&part_paths) {
        save_png_atomically(part, path)?;
    }

    let mut combined = RgbaImage::new(image.width(), image.height());
    let bounds = image_dimensions(image.width(), image.height());
    for (part, (x, y, _, _)) in quadrants.iter().zip(bounds) {
        imageops::replace(&mut combined, part, i64::from(x), i64::from(y));
    }
    save_png_atomically(&combined, &output_path)?;

    Ok(output_path)
}

fn save_png_atomically(image: &RgbaImage, path: &Path) -> Result<(), String> {
    let mut encoded = Cursor::new(Vec::new());
    image
        .write_to(&mut encoded, ImageFormat::Png)
        .map_err(|error| format!("failed to encode PNG cache entry: {error}"))?;

    let temporary_path = path.with_extension(format!("tmp-{}", std::process::id()));
    fs::write(&temporary_path, encoded.into_inner())
        .map_err(|error| format!("failed to write image cache: {error}"))?;
    fs::rename(&temporary_path, path).map_err(|error| {
        let _ = fs::remove_file(&temporary_path);
        format!("failed to publish image cache: {error}")
    })
}

fn prepare_image(ruby: &Ruby, source_path: String, cache_dir: String) -> Result<String, Error> {
    cache_image(Path::new(&source_path), Path::new(&cache_dir))
        .map(|path| path.to_string_lossy().into_owned())
        .map_err(|message| Error::new(ruby.exception_runtime_error(), message))
}

#[derive(Deserialize)]
struct WorldSettings {
    seed: String,
    game_mode: String,
    difficulty: String,
    world_type: String,
    season: String,
    month: String,
    start_time: String,
    tree_resources: String,
    food_resources: String,
    mineral_resources: String,
    friendly_mobs: String,
    hostile_mobs: String,
}

#[derive(Serialize)]
struct GeneratedWorld {
    id: String,
    name: String,
    seed: u64,
    chunk_paths: Vec<String>,
    map_path: String,
    character_path: String,
}

// Адаптивное число потоков под любой CPU: доступные ядра без переподписки
// (учитывает RAYON_NUM_THREADS и ограничения cgroups/контейнеров).
fn worker_threads() -> usize {
    if let Ok(value) = std::env::var("RAYON_NUM_THREADS") {
        if let Ok(threads) = value.parse::<usize>() {
            if threads > 0 {
                return threads.min(64);
            }
        }
    }
    std::thread::available_parallelism()
        .map(|threads| threads.get().clamp(1, 32))
        .unwrap_or(4)
}

fn stable_seed(seed: &str) -> u64 {
    let mut hasher = DefaultHasher::new();
    seed.hash(&mut hasher);
    hasher.finish()
}

fn level_for_resource(resource: &str) -> u32 {
    match resource {
        "Мало" => 1,
        "Много" => 3,
        _ => 2,
    }
}

fn generate_chunk(
    seed: u64,
    chunk_index: usize,
    settings: &WorldSettings,
) -> RgbaImage {
    const CHUNK_SIZE: u32 = 128;
    let mut image = RgbaImage::new(CHUNK_SIZE, CHUNK_SIZE);
    let mut chunk_hasher = DefaultHasher::new();
    seed.hash(&mut chunk_hasher);
    chunk_index.hash(&mut chunk_hasher);
    let mut random = chunk_hasher.finish();

    let tree_density = level_for_resource(&settings.tree_resources);
    let food_density = level_for_resource(&settings.food_resources);
    let ore_density = level_for_resource(&settings.mineral_resources);
    let friendly_density = level_for_resource(&settings.friendly_mobs);
    let hostile_density = level_for_resource(&settings.hostile_mobs);

    for y in 0..CHUNK_SIZE {
        for x in 0..CHUNK_SIZE {
            random = random.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            let noise = (random >> 32) as u8;
            let base = match settings.world_type.as_str() {
                "Плоский" => [128, 178, 112, 255],
                "Большие биомы" => {
                    if ((x / 64) + (y / 64)) % 2 == 0 { [90, 155, 92, 255] } else { [142, 188, 112, 255] }
                }
                "Усиленный" => [102 + (noise / 48) as u8, 148 + (noise / 40) as u8, 82, 255],
                _ => [114 + (noise / 20) as u8, 164 + (noise / 24) as u8, 96, 255],
            };
            image.put_pixel(x, y, image::Rgba(base));
        }
    }

    let spawn_chunk = chunk_index == 4;
    if spawn_chunk {
        for dy in -8i32..=8 {
            for dx in -8i32..=8 {
                let x = 64 + dx;
                let y = 64 + dy;
                if x >= 0 && y >= 0 && x < CHUNK_SIZE as i32 && y < CHUNK_SIZE as i32 {
                    image.put_pixel(x as u32, y as u32, image::Rgba([205, 190, 140, 255]));
                }
            }
        }
    }

    if settings.world_type != "Плоский" {
        let resource_value = tree_density + food_density + ore_density;
        let creature_value = friendly_density + hostile_density;
        let cycle = resource_value as usize * 3 + creature_value as usize * 2;
        let density_multiplier = if settings.world_type == "Усиленный" { 2 } else { 1 };
        for feature_index in 0..(cycle * density_multiplier) {
            random = random.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            let fx = (random as u32) % CHUNK_SIZE;
            random = random.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            let fy = (random as u32) % CHUNK_SIZE;
            if spawn_chunk && ((fx as i32 - 64).abs() < 18 && (fy as i32 - 64).abs() < 18) {
                continue;
            }
            let slot = feature_index % cycle;
            let (color, radius) = if slot < tree_density as usize * 3 {
                ([48, 104, 53, 255], 3)
            } else if slot < (tree_density + food_density) as usize * 3 {
                ([230, 95, 61, 255], 2)
            } else if slot < resource_value as usize * 3 {
                ([115, 126, 128, 255], 2)
            } else if slot < resource_value as usize * 3 + friendly_density as usize * 2 {
                ([205, 190, 140, 255], 1)
            } else {
                ([92, 58, 42, 255], 2)
            };
            for dy in -(radius as i32)..=(radius as i32) {
                for dx in -(radius as i32)..=(radius as i32) {
                    let x = fx as i32 + dx;
                    let y = fy as i32 + dy;
                    if x >= 0 && y >= 0 && x < CHUNK_SIZE as i32 && y < CHUNK_SIZE as i32 {
                        image.put_pixel(x as u32, y as u32, image::Rgba(color));
                    }
                }
            }
        }
    }
    image
}

fn generate_character() -> RgbaImage {
    let mut character = RgbaImage::from_pixel(16, 16, image::Rgba([0, 0, 0, 0]));
    for y in 3..7 {
        for x in 5..11 {
            character.put_pixel(x, y, image::Rgba([219, 177, 132, 255]));
        }
    }
    for y in 7..13 {
        for x in 4..12 {
            character.put_pixel(x, y, image::Rgba([82, 143, 96, 255]));
        }
    }
    for x in 5..7 {
        character.put_pixel(x, 13, image::Rgba([65, 74, 82, 255]));
        character.put_pixel(x + 4, 13, image::Rgba([65, 74, 82, 255]));
    }
    character
}

fn generate_world(
    ruby: &Ruby,
    settings_json: String,
    output_dir: String,
    world_name: String,
) -> Result<String, Error> {
    let settings: WorldSettings = serde_json::from_str(&settings_json).map_err(|error| {
        Error::new(ruby.exception_arg_error(), format!("invalid world settings: {error}"))
    })?;
    let seed = stable_seed(&settings.seed);
    let world_directory = Path::new(&output_dir);
    fs::create_dir_all(world_directory).map_err(|error| {
        Error::new(ruby.exception_runtime_error(), format!("failed to create world directory: {error}"))
    })?;

    let pool = rayon::ThreadPoolBuilder::new()
        .num_threads(worker_threads())
        .build()
        .map_err(|error| Error::new(ruby.exception_runtime_error(), format!("failed to create world pool: {error}")))?;
    let chunks: Vec<RgbaImage> = pool.install(|| {
        (0..8)
            .into_par_iter()
            .map(|index| generate_chunk(seed, index, &settings))
            .collect()
    });

    let mut chunk_paths = Vec::new();
    for (index, chunk) in chunks.iter().enumerate() {
        let path = world_directory.join(format!("chunk-{index}.png"));
        save_png_atomically(chunk, &path).map_err(|error| {
            Error::new(ruby.exception_runtime_error(), error)
        })?;
        chunk_paths.push(path.to_string_lossy().into_owned());
    }

    let mut combined = RgbaImage::new(256, 512);
    for (index, chunk) in chunks.iter().enumerate() {
        let column = index % 2;
        let row = index / 2;
        imageops::replace(&mut combined, chunk, column as i64 * 128, row as i64 * 128);
    }
    let map_path = world_directory.join("world-map.png");
    save_png_atomically(&combined, &map_path).map_err(|error| Error::new(ruby.exception_runtime_error(), error))?;

    let character = generate_character();
    let character_path = world_directory.join("character.png");
    save_png_atomically(&character, &character_path).map_err(|error| Error::new(ruby.exception_runtime_error(), error))?;

    let id = format!("{:016x}", seed);
    let result = GeneratedWorld {
        id,
        name: world_name,
        seed,
        chunk_paths,
        map_path: map_path.to_string_lossy().into_owned(),
        character_path: character_path.to_string_lossy().into_owned(),
    };
    serde_json::to_string(&result).map_err(|error| {
        Error::new(ruby.exception_runtime_error(), format!("failed to serialize generated world: {error}"))
    })
}

fn renderer_available() -> bool {
    renderer::available()
}

fn renderer_init(
    ruby: &Ruby,
    width: u32,
    height: u32,
    ground_path: String,
    sprites: Vec<String>,
) -> Result<bool, Error> {
    renderer::init(width, height, &ground_path, sprites)
        .map_err(|error| Error::new(ruby.exception_runtime_error(), error))
}

fn renderer_resize(ruby: &Ruby, width: u32, height: u32) -> Result<bool, Error> {
    renderer::resize(width, height)
        .map_err(|error| Error::new(ruby.exception_runtime_error(), error))
}

// Параметры ночного освещения для GPU-шендера: цвет ночи, сила затемнения и
// плоский список кругов света [x, y, радиус, ...] в пикселях экрана.
fn renderer_set_night(
    ruby: &Ruby,
    red: f64,
    green: f64,
    blue: f64,
    darkness: f64,
    lights: RArray,
) -> Result<bool, Error> {
    let values: Vec<f32> = lights
        .to_vec::<f64>()
        .map_err(|error| Error::new(ruby.exception_runtime_error(), error.to_string()))?
        .into_iter()
        .map(|value| value as f32)
        .collect();
    renderer::set_night_colors([red as f32, green as f32, blue as f32], darkness as f32, &values)
        .map_err(|error| Error::new(ruby.exception_runtime_error(), error))
}

fn renderer_set_vignette(
    ruby: &Ruby,
    red: f64,
    green: f64,
    blue: f64,
    alpha: f64,
    frost: bool,
) -> Result<bool, Error> {
    renderer::set_vignette_colors([red as f32, green as f32, blue as f32], alpha as f32, frost)
        .map_err(|error| Error::new(ruby.exception_runtime_error(), error))
}

fn renderer_set_ui_scale(ruby: &Ruby, scale: f64) -> Result<bool, Error> {
    renderer::set_ui_scale(scale as f32)
        .map_err(|error| Error::new(ruby.exception_runtime_error(), error))
}

fn renderer_frame(ruby: &Ruby, scene: RString) -> Result<Option<RString>, Error> {
    let bytes = unsafe { scene.as_slice() };
    match renderer::frame_visit(bytes, |frame| ruby.str_from_slice(frame)) {
        Ok(Some(output)) => Ok(Some(output)),
        Ok(None) => Ok(None),
        Err(error) => Err(Error::new(ruby.exception_runtime_error(), error)),
    }
}

fn renderer_frame_ptr(ruby: &Ruby, scene: RString) -> Result<Option<u64>, Error> {
    let bytes = unsafe { scene.as_slice() };
    match renderer::frame_ptr(bytes) {
        Ok(Some((pointer, _width, _height))) => Ok(Some(pointer as u64)),
        Ok(None) => Ok(None),
        Err(error) => Err(Error::new(ruby.exception_runtime_error(), error)),
    }
}

fn renderer_dispose(ruby: &Ruby) -> Result<bool, Error> {
    renderer::dispose().map_err(|error| Error::new(ruby.exception_runtime_error(), error))
}

fn renderer_atlas_uvs(ruby: &Ruby) -> Result<String, Error> {
    renderer::atlas_uvs_json().map_err(|error| Error::new(ruby.exception_runtime_error(), error))
}

fn renderer_stats(ruby: &Ruby) -> Result<String, Error> {
    renderer::stats_json().map_err(|error| Error::new(ruby.exception_runtime_error(), error))
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("SurviveEngine")?;
    module.define_singleton_method("season_names", function!(season_names, 0))?;
    module.define_singleton_method("months_for_season", function!(months_for_season, 1))?;
    module.define_singleton_method(
        "default_month_for_season",
        function!(default_month_for_season, 1),
    )?;
    module.define_singleton_method("default_duration", function!(default_duration, 1))?;
    module.define_singleton_method("adjust_duration", function!(adjust_duration, 3))?;
    module.define_singleton_method("cycle_option", function!(cycle_option, 2))?;
    module.define_singleton_method("prepare_image", function!(prepare_image, 2))?;
    module.define_singleton_method("generate_world", function!(generate_world, 3))?;
    module.define_singleton_method("new_game", function!(game::new_game, 1))?;
    module.define_singleton_method("new_configured_game", function!(game::new_configured_game, 2))?;
    module.define_singleton_method("game_action", function!(game::game_action, 2))?;
    module.define_singleton_method("set_navigation_model", function!(game::set_navigation_model, 1))?;
    module.define_singleton_method("set_fire_model", function!(game::set_fire_model, 1))?;
    module.define_singleton_method("compress_chunk_data", function!(game::compress_chunk_data, 1))?;
    module.define_singleton_method("frame_rate", function!(frame_rate, 0))?;
    module.define_singleton_method("reset_frame_rate", function!(reset_frame_rate, 0))?;
    module.define_singleton_method("visible_indices", function!(visibility::visible_indices, 3))?;
    module.define_singleton_method("unoccluded_indices", function!(visibility::unoccluded_indices, 4))?;
    module.define_singleton_method("benchmark", function!(game::benchmark, 1))?;
    module.define_singleton_method("renderer_available?", function!(renderer_available, 0))?;
    module.define_singleton_method("renderer_init", function!(renderer_init, 4))?;
    module.define_singleton_method("renderer_resize", function!(renderer_resize, 2))?;
    module.define_singleton_method("renderer_set_night", function!(renderer_set_night, 5))?;
    module.define_singleton_method("renderer_set_vignette", function!(renderer_set_vignette, 5))?;
    module.define_singleton_method("renderer_set_ui_scale", function!(renderer_set_ui_scale, 1))?;
    module.define_singleton_method("renderer_frame", function!(renderer_frame, 1))?;
    module.define_singleton_method("renderer_frame_ptr", function!(renderer_frame_ptr, 1))?;
    module.define_singleton_method("renderer_dispose", function!(renderer_dispose, 0))?;
    module.define_singleton_method("renderer_atlas_uvs", function!(renderer_atlas_uvs, 0))?;
    module.define_singleton_method("renderer_stats", function!(renderer_stats, 0))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{Rgba, RgbaImage};
    use std::time::{SystemTime, UNIX_EPOCH};

    #[test]
    fn frame_counter_uses_elapsed_time_and_rendered_frames() {
        let now = Instant::now();
        let mut counter = FrameCounter { started: now, frames: 0, fps: 0.0 };
        assert_eq!(counter.record(now + Duration::from_millis(500)), 0.0);
        assert_eq!(counter.record(now + Duration::from_secs(1)), 2.0);
        assert_eq!(counter.record(now + Duration::from_secs(3)), 0.5);
    }

    fn temporary_directory() -> PathBuf {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .expect("system clock should be after UNIX epoch")
            .as_nanos();
        std::env::temp_dir().join(format!("survive-image-test-{}-{nonce}", std::process::id()))
    }

    #[test]
    fn durations_clamp_at_zero_and_three_times_default() {
        assert_eq!(clamp_duration(2, -40, SEASON_DEFAULT_DURATION * 3), 0);
        assert_eq!(
            clamp_duration(
                DAY_PART_DEFAULT_DURATION,
                100,
                DAY_PART_DEFAULT_DURATION * 3
            ),
            DAY_PART_DEFAULT_DURATION * 3
        );
        assert_eq!(clamp_duration(i64::MAX, 1, 90), 90);
    }

    #[test]
    fn first_month_is_season_default() {
        assert_eq!(SEASONS[2].1[0], "Сентябрь");
        assert_eq!(SEASONS[3].1[0], "Декабрь");
    }

    #[test]
    fn option_cycle_wraps_and_recovers_unknown_current_values() {
        let options = vec!["a".to_owned(), "b".to_owned()];
        assert_eq!(next_option_index("a", &options), Some(1));
        assert_eq!(next_option_index("b", &options), Some(0));
        assert_eq!(next_option_index("unknown", &options), Some(0));
        assert_eq!(next_option_index("a", &[]), None);
    }

    #[test]
    fn four_parallel_quadrants_reassemble_to_the_original_pixels() {
        let original = RgbaImage::from_fn(5, 3, |x, y| {
            Rgba([(x * 31) as u8, (y * 67) as u8, (x + y * 5) as u8, 255])
        });

        let quadrants = generate_four_quadrants(&original).unwrap();
        let mut reassembled = RgbaImage::new(original.width(), original.height());
        for (quadrant, (x, y, _, _)) in quadrants
            .iter()
            .zip(image_dimensions(original.width(), original.height()))
        {
            imageops::replace(&mut reassembled, quadrant, i64::from(x), i64::from(y));
        }

        assert_eq!(reassembled, original);
    }

    #[test]
    fn image_cache_writes_four_parts_and_reuses_the_completed_image() {
        let directory = temporary_directory();
        fs::create_dir_all(&directory).expect("temporary directory should be created");
        let source_path = directory.join("source.png");
        let cache_dir = directory.join("cache");
        let original = RgbaImage::from_fn(7, 5, |x, y| {
            Rgba([(x * 19) as u8, (y * 37) as u8, (x + y) as u8, 255])
        });
        original
            .save(&source_path)
            .expect("source image should be written");

        let output_path =
            cache_image(&source_path, &cache_dir).expect("image should be cached successfully");
        let cache_entry = output_path
            .parent()
            .expect("cache entry should have a parent");
        for index in 0..4 {
            assert!(cache_entry.join(format!("part-{index}.png")).is_file());
        }
        assert_eq!(
            image::open(&output_path)
                .expect("cached image should be readable")
                .to_rgba8(),
            original
        );
        assert_eq!(cache_image(&source_path, &cache_dir).unwrap(), output_path);

        fs::remove_dir_all(directory).expect("temporary files should be removed");
    }
}
