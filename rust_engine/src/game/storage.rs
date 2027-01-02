//! Упаковка и распаковка кэшированных чанков (zlib + hex).

use super::*;

pub(super) fn encode_chunk(chunk: (i32, i32), entities: &[Entity], mining: &[MiningProgress],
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

pub(super) fn decode_chunk(chunk: &CachedChunk) -> Result<(Vec<Entity>, Vec<MiningProgress>, Vec<SnowTrack>, Vec<FallenLeaf>), String> {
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

pub(super) fn trim_cached_chunks(cached: &mut Vec<CachedChunk>, cx: i32, cy: i32) {
    if cached.len() <= MAX_CACHED_CHUNKS {
        return;
    }
    cached.sort_by_key(|chunk| ((chunk.x - cx).abs() + (chunk.y - cy).abs(), chunk.x, chunk.y));
    cached.truncate(MAX_CACHED_CHUNKS);
}
