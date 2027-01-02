//! Действия игрока: разбор команды и применение к состоянию игры.

use super::*;

// Failed actions, including failures while loading chunks, must leave the input unchanged.
pub(super) fn action(game: &mut Game, command: &str) -> Result<(), String> {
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

pub(super) fn target_position(action: &str) -> Result<(i32, i32), String> {
    let mut parts = action.split(':');
    let _ = parts.next();
    let x = parts.next().and_then(|v| v.parse::<i32>().ok()).ok_or("invalid target position")?;
    let y = parts.next().and_then(|v| v.parse::<i32>().ok()).ok_or("invalid target position")?;
    if parts.next().is_some() { return Err("invalid target position".into()); }
    Ok((x, y))
}

pub(super) fn within_reach(game: &Game, x: i32, y: i32) -> bool {
    (i64::from(x) - i64::from(game.x)).abs() + (i64::from(y) - i64::from(game.y)).abs() <= 1
}

pub(super) fn adjacent(game: &Game, x: i32, y: i32) -> bool {
    (i64::from(x) - i64::from(game.x)).abs() + (i64::from(y) - i64::from(game.y)).abs() == 1
}

pub(super) fn apply_action(game: &mut Game, action: &str) -> Result<(), String> {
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
                boat_can_move(dx, dy, game.inventory.oar > 0, water_at(game, nx, ny) != 0, occupied)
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
