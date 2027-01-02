//! Тесты движка игры: правила, генерация, ИИ, сохранения.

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

// Игровые правила, перенесённые из C в движок: ход в лодке и симуляция сна.
#[test]
fn boat_rule_requires_oar_water_and_free_tile() {
    assert!(boat_can_move(1, 0, true, true, false));
    assert!(boat_can_move(-1, 1, true, true, false));
    assert!(!boat_can_move(1, 0, false, true, false));
    assert!(!boat_can_move(1, 0, true, false, false));
    assert!(!boat_can_move(1, 0, true, true, true));
    assert!(!boat_can_move(0, 0, true, true, false));
    assert!(!boat_can_move(2, 0, true, true, false));
    assert!(!boat_can_move(i32::MIN, 0, true, true, false));
}

// Поведение совпадает с прежней C-реализацией survive_mob_sleep_shift:
// проверки перенесены из native/test_mob_ai.c вместе с кодом.
#[test]
fn sleep_shift_keeps_previous_policy_behaviour() {
    let open = [1u8; 81];
    let mut boxed = [0u8; 81];
    boxed[SLEEP_SHIFT_CENTER as usize] = 1;
    assert_eq!(mob_sleep_shift(&open, 3, 0, 0, 7, true), SLEEP_SHIFT_CENTER);
    assert_eq!(mob_sleep_shift(&boxed, 3, 0, 200, 7, true), SLEEP_SHIFT_CENTER);
    let first = mob_sleep_shift(&open, 3, 2, 120, 99, false);
    assert_eq!(first, mob_sleep_shift(&open, 3, 2, 120, 99, false));
    assert!((0..81).contains(&first));
    assert!((0..81).contains(&mob_sleep_shift(&open, 2, 0, u32::MAX, 5, true)));
    assert!(mob_sleep_shift(&open, 4, 0, 40, 11, true) % 9 - 4 >= 1);
    boxed[(SLEEP_SHIFT_CENTER + 1) as usize] = 1;
    assert_eq!(mob_sleep_shift(&boxed, 1, 0, 20, 3, true), SLEEP_SHIFT_CENTER + 1);
}
