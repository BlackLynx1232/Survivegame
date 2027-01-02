//! Погода, снег, следы и листва: правила изменения состояния мира.

use super::*;

// Направления следов: 0 right, 1 left, 2 down, 3 up и диагонали 4..7.
pub(super) fn snow_direction_code(dx: i32, dy: i32) -> u8 {
    match (dx.signum(), dy.signum()) {
        (1, 0) => 0, (-1, 0) => 1, (0, 1) => 2, (0, -1) => 3,
        (1, 1) => 4, (-1, 1) => 5, (1, -1) => 6, _ => 7,
    }
}

pub(super) fn record_snow_track(game: &mut Game, x: i32, y: i32, dx: i32, dy: i32, kind: u8) {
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

pub(super) fn prune_snow_tracks(game: &mut Game) {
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
pub(super) fn cap_snow_tracks(game: &mut Game) {
    if game.snow_tracks.len() <= MAX_SNOW_TRACKS {
        return;
    }
    game.snow_tracks.sort_by_key(|track| track.t);
    let excess = game.snow_tracks.len() - MAX_SNOW_TRACKS;
    game.snow_tracks.drain(0..excess);
}

pub(super) fn cap_fallen_leaves(game: &mut Game) {
    if game.fallen_leaves.len() <= MAX_FALLEN_LEAVES {
        return;
    }
    game.fallen_leaves.sort_by_key(|leaf| leaf.born);
    let excess = game.fallen_leaves.len() - MAX_FALLEN_LEAVES;
    game.fallen_leaves.drain(0..excess);
}

pub(super) fn update_snow_depth(game: &mut Game, climate: &ClimateContext) -> Result<(), String> {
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
pub(super) fn update_canopy_snow(game: &mut Game, climate: &ClimateContext) {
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
pub(super) fn update_fallen_leaves(game: &mut Game, climate: &ClimateContext) {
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
