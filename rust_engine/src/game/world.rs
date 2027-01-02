//! Генерация мира: биомы, вода, ресурсы, чанки и стартовое состояние.

use super::*;

pub(super) fn noise(seed: u64, x: i32, y: i32) -> u64 {
    let mut n = seed ^ (x as u64).wrapping_mul(0x9e3779b97f4a7c15)
        ^ (y as u64).wrapping_mul(0xbf58476d1ce4e5b9);
    n ^= n >> 30;
    n = n.wrapping_mul(0xbf58476d1ce4e5b9);
    n ^= n >> 27;
    n = n.wrapping_mul(0x94d049bb133111eb);
    n ^ (n >> 31)
}

pub(super) fn assign_tree_colors(game: &mut Game) {
    for tree in game.entities.iter_mut().filter(|e| e.kind == EntityKind::Tree && e.autumn_color.is_none()) {
        tree.autumn_color = Some(match noise(game.seed ^ 0x746e_635f_6175_7475, tree.x, tree.y) % 3 {
            0 => AutumnColor::Yellow, 1 => AutumnColor::Orange, _ => AutumnColor::Red,
        });
    }
}

// Classification is coordinate based: independent chunk workers agree at borders.
// 0=land, 1=shallow river, 2=lake, 3=ocean.
pub(super) fn legacy_terrain(seed: u64, x: i32, y: i32) -> u8 {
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

pub(super) fn terrain(seed: u64, x: i32, y: i32) -> u8 {
    let old = legacy_terrain(seed, x, y);
    if old >= 2 { return old; }
    if (x - 16).abs() <= 20 && (y - 8).abs() <= 20 { return 0; }
    let bend = (f64::from(x) / 90.0).sin() * 9.0 + (f64::from(x) / 37.0).sin() * 2.0;
    let line = (f64::from(y) - f64::from(x) / 4.0 - bend + (seed % 113) as f64)
        .rem_euclid(160.0);
    if line < 6.0 { 1 } else { 0 }
}

pub(super) fn water_at(game: &Game, x: i32, y: i32) -> u8 {
    let chunk = chunk_of(x, y);
    if game.legacy_land.as_ref().is_some_and(|land| land.contains(&chunk)) {
        0
    } else if game.legacy_water.as_ref().is_some_and(|water| water.contains(&chunk)) {
        legacy_terrain(game.seed, x, y)
    } else {
        configured_terrain(game.seed, x, y, game.world_rules.as_ref())
    }
}

pub(super) fn configured_terrain(seed: u64, x: i32, y: i32, rules: Option<&WorldRules>) -> u8 {
    match rules.map(|r| r.world_type.as_str()) {
        Some("Плоский") => 0,
        // Большие биомы: обычный рельеф, увеличенный в 2 раза.
        Some("Большие биомы") => terrain(seed, 16 + (x - 16).div_euclid(2), 8 + (y - 8).div_euclid(2)),
        _ => terrain(seed, x, y),
    }
}

pub(super) fn generated_entity(seed: u64, x: i32, y: i32, rules: Option<&WorldRules>) -> Option<EntityKind> {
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

pub(super) fn initial_game(seed: u64) -> Result<Game, String> {
    initial_game_with_rules(seed, None)
}

pub(super) fn initial_game_with_rules(seed: u64, rules: Option<WorldRules>) -> Result<Game, String> {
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

pub(super) fn migrate_terrain(game: &mut Game) {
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

pub(super) fn generate_nearby(game: &mut Game) -> Result<(), String> {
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
