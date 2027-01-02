//! ИИ мобов: тик существ, спавн, преследование, сон и вызовы C-политик.

use super::*;

// Клетка в зоне страха у горящего костра: животные и враждебные мобы
// не заходят в неё (враждебные ещё и убегают от игрока с факелом).
pub(super) fn near_lit_campfire(game: &Game, x: i32, y: i32) -> bool {
    game.campfires.iter().any(|fire| fire.lit &&
        (x - fire.x).abs().max((y - fire.y).abs()) <= CAMPFIRE_FEAR_RADIUS)
}

// Источники страха враждебных мобов: (x, y, радиус) — горящие костры и
// игрок с зажжённым факелом.
pub(super) fn hostile_threats(game: &Game) -> Vec<(i32, i32, i32)> {
    let mut threats: Vec<(i32, i32, i32)> = game.campfires.iter().filter(|fire| fire.lit)
        .map(|fire| (fire.x, fire.y, CAMPFIRE_FEAR_RADIUS)).collect();
    if game.player_torch {
        threats.push((game.x, game.y, TORCH_FEAR_RADIUS));
    }
    threats
}

pub(super) fn feared_tile(threats: &[(i32, i32, i32)], x: i32, y: i32) -> bool {
    threats.iter().any(|&(tx, ty, radius)| (x - tx).abs().max((y - ty).abs()) <= radius)
}

// Вектор до ближайшего источника страха: (угроза_x - моб_x, угроза_y - моб_y,
// радиус света). Выбор направления по этому вектору делает C-политика
// survive_hostile_fire_decide с обученной в Python моделью.
pub(super) fn nearest_threat_vector(threats: &[(i32, i32, i32)], x: i32, y: i32)
    -> Option<(i32, i32, i32)> {
    threats.iter()
        .min_by_key(|&&(tx, ty, _)| {
            let dx = (x - tx).abs();
            let dy = (y - ty).abs();
            (dx + dy, dx.max(dy))
        })
        .map(|&(tx, ty, radius)| (tx - x, ty - y, radius))
}

pub(super) fn animal_destination(game: &Game, active: &HashSet<(i32, i32)>, x: i32, y: i32,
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

pub(super) fn learned_direction(game: &Game, active: &HashSet<(i32, i32)>, x: i32, y: i32,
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

pub(super) fn choose_wander_target(game: &Game, active: &HashSet<(i32, i32)>, id: u64,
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

pub(super) fn tick(game: &mut Game) -> Result<(), String> {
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

pub(super) fn spawnable_positions(game: &Game, active: &HashSet<(i32, i32)>, context: &SpawnContext) -> Vec<(i32, i32)> {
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

pub(super) fn spawn_friendly(game: &mut Game, active: &HashSet<(i32, i32)>) {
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

pub(super) fn tick_hostiles(game: &mut Game, active: &HashSet<(i32, i32)>, weights: &[f64; 8]) -> Result<(), String> {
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
pub(super) fn fast_forward_sleep(game: &mut Game, steps: u64) {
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
pub(super) fn melt_snow_during_sleep(game: &mut Game, steps: u64) {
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

// Позиция моба после пропущенных тиков: один проход симуляции по локальной
// карте 9x9 вместо потиковой работы движка. Симуляция не использует обученных
// весов, поэтому это оптимизация движка на Rust, а не C-политика ИИ.
pub(super) fn sleep_shift_position(game: &Game, active: &HashSet<(i32, i32)>, occupied: &HashSet<(i32, i32)>,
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
    tiles[SLEEP_SHIFT_CENTER as usize] = 1;
    let cell = mob_sleep_shift(&tiles, game.x - x, game.y - y, steps,
                               (seed & 0xffff_ffff) as u32, pursue);
    if (0..81).contains(&cell) && tiles[cell as usize] != 0 {
        let ox = cell % 9 - 4;
        let oy = cell / 9 - 4;
        if let (Some(nx), Some(ny)) = (x.checked_add(ox), y.checked_add(oy)) {
            return (nx, ny);
        }
    }
    (x, y)
}

// xorshift32: детерминированный генератор для симуляции сна (питомец не нужен).
pub(super) fn sleep_shift_random(state: &mut u32) -> u32 {
    let mut x = *state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *state = if x == 0 { 1 } else { x };
    *state
}

// Быстрый прогон движения моба на пропущенных тиках сна: враждебные тянутся к
// палатке (pursue), животные бродят. Возвращает клетку локальной карты 9x9
// (40 — центр, то есть моб остался на месте).
pub(super) fn mob_sleep_shift(tiles: &[u8; 81], dx_player: i32, dy_player: i32,
                   steps: u32, seed: u32, pursue: bool) -> i32 {
    let mut state = if seed == 0 { 1 } else { seed };
    let (mut lx, mut ly) = (0i32, 0i32);
    for _ in 0..steps.min(SLEEP_SHIFT_MAX_STEPS) {
        let rnd = sleep_shift_random(&mut state);
        let mut moved = false;
        if pursue && rnd % 4 != 0 {
            let mut best_distance = i64::MAX;
            let mut best = 0usize;
            for i in 1..=8u32 {
                let direction = ((i - 1).wrapping_add(rnd >> 8) % 8 + 1) as usize;
                let (nx, ny) = (lx + DIRECTIONS[direction].0, ly + DIRECTIONS[direction].1);
                if nx < -4 || nx > 4 || ny < -4 || ny > 4 { continue; }
                if tiles[((ny + 4) * 9 + nx + 4) as usize] == 0 { continue; }
                let adx = (i64::from(dx_player) - i64::from(nx)).abs();
                let ady = (i64::from(dy_player) - i64::from(ny)).abs();
                let distance = adx.max(ady) * 2 + adx + ady;
                if distance < best_distance {
                    best_distance = distance;
                    best = direction;
                }
            }
            if best != 0 {
                lx += DIRECTIONS[best].0;
                ly += DIRECTIONS[best].1;
                moved = true;
            }
        }
        if !moved {
            for _ in 0..8 {
                let direction = (sleep_shift_random(&mut state) % 8 + 1) as usize;
                let (nx, ny) = (lx + DIRECTIONS[direction].0, ly + DIRECTIONS[direction].1);
                if nx >= -4 && nx <= 4 && ny >= -4 && ny <= 4 &&
                   tiles[((ny + 4) * 9 + nx + 4) as usize] != 0 {
                    lx = nx;
                    ly = ny;
                    break;
                }
            }
        }
    }
    (ly + 4) * 9 + lx + 4
}

// Телепортация мобов на утро: каждый моб сдвигается C-симуляцией на число
// пропущенных тиков (животные бродят, враждебные тянутся к палатке), при
// этом последовательно обновляется занятость клеток, чтобы никто не слипся.
pub(super) fn sleep_shift_mobs(game: &mut Game, steps: u64) {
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
