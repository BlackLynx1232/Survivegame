# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'
require_relative '../lib/locale_catalog'

class ShearingArmorTest < Minitest::Test
  ARMOR_PIECES = %w[wool_helmet wool_chestplate wool_leggings wool_boots].freeze

  def with_session(totals: {}, entities: [], settings: nil)
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      world['settings'] = settings if settings
      state = JSON.parse(SurviveEngine.new_game(123))
      state['inventory'].merge!(totals)
      state['entities'] = entities
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      begin
        yield session, world, dir
      ensure
        begin
          session.close
        rescue IOError
          nil
        end
      end
    end
  end

  def with_game(totals: {}, entities: [])
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['inventory'].merge!(totals)
      state['entities'] = entities
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.define_singleton_method(:rectangle) { |*args, &block| }
      menu.define_singleton_method(:path) { |&block| }
      menu.define_singleton_method(:draw_game_sprite) { |*args| }
      menu.define_singleton_method(:draw_text) { |*args, **kwargs| }
      menu.draw(area_width: 800, area_height: 600)
      begin
        yield menu, session, world
      ensure
        begin
          session.close
        rescue IOError
          nil
        end
      end
    end
  end

  def armor_state(session, pieces)
    state = JSON.parse(JSON.generate(session.state))
    layout = InventoryLayout.empty
    ARMOR_PIECES.each { |item| state['inventory'][item] = 0 }
    pieces.each do |item|
      layout['armor'][InventoryLayout::ARMOR_SLOT_ITEMS.index(item)] = { 'item' => item, 'count' => 1 }
      state['inventory'][item] = 1
    end
    state['inventory_layout'] = layout
    InventoryLayout.validate!(layout, state.fetch('inventory'))
    state
  end

  def test_shears_are_crafted_from_two_iron_ingots
    game = JSON.parse(SurviveEngine.new_game(123))
    game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), 'craft_shears'))
    assert_equal 0, game.dig('inventory', 'shears')
    assert_equal 'Для ножниц нужны 2 слитка железа.', game.fetch('message')

    game['inventory']['iron'] = 2
    game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), 'craft_shears'))
    assert_equal 1, game.dig('inventory', 'shears')
    assert_equal 0, game.dig('inventory', 'iron')
    assert_equal 'Созданы ножницы.', game.fetch('message')

    game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), 'craft_shears'))
    assert_equal 1, game.dig('inventory', 'shears')
    assert_equal 'Ножницы уже созданы.', game.fetch('message')
  end

  def test_shears_recipe_in_book_crafts_item_into_inventory
    with_session(totals: { 'iron' => 2 }) do |session, world|
      session.fill_recipe('shears')
      assert_equal 'shears', session.craft_result
      assert session.craft_from_grid
      assert_equal({ 'item' => 'shears', 'count' => 1 }, session.inventory_layout['cursor'])
      assert session.inventory_click('slots', 0, button: :left)
      assert_equal 1, session.state.dig('inventory', 'shears')
      assert_equal 0, session.state.dig('inventory', 'iron')
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_wool_armor_set_recipes_match_minecraft_shapes
    expected = {
      'wool_helmet' => [[0, 1, 2, 3, 5], 5],
      'wool_chestplate' => [[0, 2, 3, 4, 5, 6, 7, 8], 8],
      'wool_leggings' => [[0, 1, 2, 3, 5, 6, 8], 7],
      'wool_boots' => [[0, 2, 3, 5], 4]
    }
    expected.each do |item, (cells, cost)|
      recipe = InventoryLayout::RECIPES.fetch(item)
      assert_equal cells, recipe.keys.sort, "unexpected recipe shape for #{item}"
      assert recipe.values.all? { |ingredient| ingredient == 'wool' }
      assert_equal cost, recipe.size
      assert_equal 1, InventoryLayout::RECIPE_OUTPUTS.fetch(item)
      assert_includes InventoryLayout::ARMOR_SLOT_ITEMS, item
    end
    assert_equal 24, expected.values.sum { |_, cost| cost }
    assert_equal InventoryLayout::ARMOR_SLOT_ITEMS, ARMOR_PIECES
  end

  def test_wool_set_craft_messages_and_costs
    game = JSON.parse(SurviveEngine.new_game(123))
    messages = {
      'craft_wool_helmet' => ['Для шерстяного шлема нужно 5 шерсти.', 'Создан шерстяной шлем.', 'Шерстяной шлем уже создан.'],
      'craft_wool_chestplate' => ['Для шерстяного нагрудника нужно 8 шерсти.', 'Создан шерстяной нагрудник.', 'Шерстяной нагрудник уже создан.'],
      'craft_wool_leggings' => ['Для шерстяных штанов нужно 7 шерсти.', 'Созданы шерстяные штаны.', 'Шерстяные штаны уже созданы.'],
      'craft_wool_boots' => ['Для шерстяных ботинок нужно 4 шерсти.', 'Созданы шерстяные ботинки.', 'Шерстяные ботинки уже созданы.']
    }
    messages.each do |command, (missing, created, already)|
      game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), command))
      assert_equal missing, game.fetch('message')
      assert_equal 0, game.dig('inventory', command.delete_prefix('craft_'))
    end
    game['inventory']['wool'] = 24
    messages.each do |command, (_missing, created, already)|
      item = command.delete_prefix('craft_')
      game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), command))
      assert_equal created, game.fetch('message')
      assert_equal 1, game.dig('inventory', item)
      game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), command))
      assert_equal already, game.fetch('message')
    end
    assert_equal 0, game.dig('inventory', 'wool')
  end

  def test_full_wool_armor_set_is_crafted_and_worn_in_matching_slots
    with_session(totals: { 'wool' => 24 }) do |session, world|
      ARMOR_PIECES.each_with_index do |item, index|
        session.fill_recipe(item)
        assert_equal item, session.craft_result
        assert session.craft_from_grid
        assert_equal({ 'item' => item, 'count' => 1 }, session.inventory_layout['cursor'])
        assert session.inventory_click('armor', index, button: :left)
        assert_equal({ 'item' => item, 'count' => 1 }, session.inventory_layout['armor'][index])
      end
      assert_equal 0, session.state.dig('inventory', 'wool')
      assert_in_delta 25.0, session.send(:wool_armor_warmth_bonus), 0.001
      assert session.send(:wool_armor_full_set?)
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_wool_armor_is_unique_and_second_craft_is_not_offered
    with_session(totals: { 'wool' => 10 }) do |session, _world|
      session.fill_recipe('wool_helmet')
      assert session.craft_from_grid
      assert session.inventory_click('slots', 10, button: :left)
      assert_equal 1, session.state.dig('inventory', 'wool_helmet')
      assert_equal 5, session.state.dig('inventory', 'wool')
      session.fill_recipe('wool_helmet')
      assert_nil session.craft_result
      refute session.craft_from_grid
    end
  end

  def test_armor_slots_accept_only_the_matching_piece
    with_session(totals: { 'wood' => 5 }) do |session, _world|
      assert session.inventory_click('slots', 0, button: :left)
      assert_equal({ 'item' => 'wood', 'count' => 5 }, session.inventory_layout['cursor'])
      refute session.inventory_click('armor', 0, button: :left)
      assert_equal({ 'item' => 'wood', 'count' => 5 }, session.inventory_layout['cursor'])
      assert_nil session.inventory_layout['armor'][0]
      assert_raises(ArgumentError) { session.inventory_click('armor', 4, button: :left) }
    end
    with_session(totals: { 'wool_boots' => 1 }) do |session, _world|
      slot = session.inventory_layout['slots'].index { |stack| stack && stack['item'] == 'wool_boots' }
      assert session.inventory_click('slots', slot, button: :left)
      # Ботинки не кладутся в слот нагрудника, но кладутся в свой слот.
      refute session.inventory_click('armor', 1, button: :left)
      assert_equal({ 'item' => 'wool_boots', 'count' => 1 }, session.inventory_layout['cursor'])
      assert session.inventory_click('armor', 3, button: :left)
      assert_equal({ 'item' => 'wool_boots', 'count' => 1 }, session.inventory_layout['armor'][3])
      refute session.send(:wool_armor_full_set?)
      assert_in_delta 3.0, session.send(:wool_armor_warmth_bonus), 0.001
    end
  end

  def test_legacy_layout_gets_armor_slots_on_load
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      layout = InventoryLayout.from_totals(state.fetch('inventory'))
      layout.delete('armor')
      state['inventory_layout'] = layout
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      begin
        assert_equal [nil, nil, nil, nil], session.inventory_layout['armor']
        assert_equal [nil], session.inventory_layout['offhand']
        refute session.inventory_click('slots', 0, button: :left)
      ensure
        session.close
      end
    end
  end

  def test_legacy_single_wool_armor_migrates_to_chestplate
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      legacy_items = %w[wood stone apples berries axe pickaxe planks campfire lighter raw_meat
                        cooked_meat oar boat iron iron_axe iron_pickaxe chest shears wool wool_armor]
      state['inventory'] = legacy_items.to_h { |item| [item, item == 'wool_armor' ? 1 : 0] }
      layout = InventoryLayout.empty
      layout['armor'][2] = { 'item' => 'wool_armor', 'count' => 1 }
      state['inventory_layout'] = layout
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      begin
        assert_equal 1, session.state.dig('inventory', 'wool_chestplate')
        refute session.state.fetch('inventory').key?('wool_armor')
        assert_nil session.inventory_layout['armor'][2]
        assert_equal({ 'item' => 'wool_chestplate', 'count' => 1 }, session.inventory_layout['armor'][1])
        assert_equal session.state, GameSession.new(world).state
      ensure
        begin
          session.close
        rescue IOError
          nil
        end
      end
    end
  end

  def test_wool_set_warms_player_in_winter_and_speeds_heating
    settings = { 'season' => 'Зима', 'month' => 'Январь' }
    with_session(settings: settings) do |session, _world|
      ambient = session.send(:ambient_temperature)
      assert_operator ambient, :<, GameSession::WOOL_ARMOR_COMFORT_TEMPERATURE
      assert_in_delta ambient, session.send(:campfire_warmth_target, session.state, ambient), 0.001

      # Частичный сет греет слабее полного и без гарантии комфорта +5 °C.
      session.instance_variable_set(:@state, armor_state(session, ['wool_helmet']))
      partial_target = session.send(:campfire_warmth_target, session.state, ambient)
      assert_in_delta ambient + 5.0, partial_target, 0.001
      session.instance_variable_set(:@player_temperature, ambient)
      session.send(:update_player_temperature!, session.state)
      assert_in_delta GameSession::PLAYER_HEAT_RATE * 1.2, session.player_temperature - ambient, 0.001

      # Полный сет: суммарное тепло по частям, комфортный минимум +5 °C
      # и двойная скорость согревания.
      session.instance_variable_set(:@state, armor_state(session, ARMOR_PIECES))
      target = session.send(:campfire_warmth_target, session.state, ambient)
      assert_in_delta [ambient + GameSession::WOOL_ARMOR_WARMTH_BONUS,
                       GameSession::WOOL_ARMOR_COMFORT_TEMPERATURE].max, target, 0.001
      assert_operator target, :>=, GameSession::WOOL_ARMOR_COMFORT_TEMPERATURE
      session.instance_variable_set(:@player_temperature, ambient)
      session.send(:update_player_temperature!, session.state)
      assert_in_delta GameSession::PLAYER_HEAT_RATE * 2, session.player_temperature - ambient, 0.001
    end
  end

  def test_wool_armor_heats_outside_freezing_and_overheats_in_warm_weather
    settings = { 'season' => 'Осень', 'month' => 'Октябрь' }
    with_session(settings: settings) do |session, _world|
      ambient = session.send(:ambient_temperature)
      assert_operator ambient, :>=, 0
      assert_operator ambient, :<, Climate::OVERHEAT_TEMPERATURE

      # Без брони температура остаётся на уровне воздуха.
      assert_in_delta ambient, session.send(:campfire_warmth_target, session.state, ambient), 0.001
      20.times { session.perform('tick') }
      assert_equal 100, session.state.fetch('health')
      assert_in_delta ambient, session.player_temperature, 3.0

      # Даже частичный сет греет выше температуры воздуха вне мороза.
      partial_state = armor_state(session, ['wool_boots'])
      partial_target = session.send(:campfire_warmth_target, partial_state, ambient)
      assert_operator partial_target, :>, ambient
      assert_in_delta ambient + 3.0, partial_target, 0.001
      session.instance_variable_set(:@state, partial_state)
      session.instance_variable_set(:@player_temperature, ambient)
      session.send(:update_player_temperature!, partial_state)
      assert_operator session.player_temperature, :>, ambient

      # Полный сет вне мороза поднимает температуру выше порога перегрева +25 °C.
      full_state = armor_state(session, ARMOR_PIECES)
      full_target = session.send(:campfire_warmth_target, full_state, ambient)
      assert_operator full_target, :>=, Climate::OVERHEAT_TEMPERATURE
      session.instance_variable_set(:@state, full_state)
      session.instance_variable_set(:@player_temperature, ambient)
      30.times { session.perform('tick') }
      assert_operator session.player_temperature, :>=, Climate::OVERHEAT_TEMPERATURE
      assert_equal 'Вы перегреваетесь!', session.state.fetch('message')
      assert_operator session.state.fetch('health'), :<, 100

      # После снятия брони персонаж остывает обратно до температуры воздуха.
      bare_state = armor_state(session, [])
      session.instance_variable_set(:@state, bare_state)
      200.times { session.send(:update_player_temperature!, session.state) }
      assert_in_delta ambient, session.player_temperature, 1.0
    end
  end

  def test_wool_armor_warmth_combines_with_campfire
    settings = { 'season' => 'Зима', 'month' => 'Январь' }
    with_session(settings: settings) do |session, _world|
      ambient = session.send(:ambient_temperature)
      state = armor_state(session, ARMOR_PIECES)
      state['fires'] = [{ 'x' => state.fetch('x') + 1, 'y' => state.fetch('y'), 'lit' => true,
                          'cooking' => nil }]
      target = session.send(:campfire_warmth_target, state, ambient)
      assert_operator target, :>=, GameSession::CAMPFIRE_COMFORT_TEMPERATURE
    end
  end

  def test_inventory_overlay_shows_character_panel_with_armor_slots
    with_game(totals: { 'wool_chestplate' => 1 }) do |menu, session, _world|
      slot = session.inventory_layout['slots'].index { |stack| stack && stack['item'] == 'wool_chestplate' }
      session.inventory_click('slots', slot, button: :left)
      session.inventory_click('armor', 1, button: :left)
      texts = []
      menu.define_singleton_method(:draw_text) { |content, *args, **kwargs| texts << content }
      menu.handle_key(key: 'e')
      menu.draw(area_width: 800, area_height: 600)
      targets = menu.instance_variable_get(:@hit_targets)
      armor_targets = targets.filter_map { |target| target[:inventory_slot] }.select { |area, _| area == 'armor' }
      assert_equal [0, 1, 2, 3], armor_targets.map(&:last).sort
      assert targets.any? { |target| target[:inventory_slot] == ['offhand', 0] }
      ['Игрок', 'ВТОРАЯ РУКА', 'БРОНЯ'].each { |label| assert_includes texts, label }
      assert_equal({ 'item' => 'wool_chestplate', 'count' => 1 }, session.inventory_layout['armor'][1])
    end
  end

  def test_shearing_animal_requires_shears_and_yields_wool_once
    animal = { 'kind' => 'animal', 'x' => 17, 'y' => 8 }
    with_session(totals: { 'shears' => 1 }, entities: [animal]) do |session, world|
      session.perform('shear:17:8')
      assert_equal 'Получена шерсть.', session.state.fetch('message')
      wool = session.state.dig('inventory', 'wool')
      assert_operator wool, :>=, 1
      entity = session.state.fetch('entities').first
      assert_equal true, entity.fetch('sheared')
      assert_operator entity.fetch('sheared_ticks'), :>, 0

      session.perform('shear:17:8')
      assert_equal 'Овца уже острижена.', session.state.fetch('message')
      assert_equal wool, session.state.dig('inventory', 'wool')
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_shearing_without_shears_is_rejected
    animal = { 'kind' => 'animal', 'x' => 17, 'y' => 8 }
    with_session(entities: [animal]) do |session, _world, dir|
      before = File.binread(File.join(dir, 'game-state.json'))
      assert_raises(ArgumentError) { session.perform('shear:17:8') }
      assert_equal 0, session.state.dig('inventory', 'wool')
      refute session.state.fetch('entities').first['sheared']
      assert_equal before, File.binread(File.join(dir, 'game-state.json'))
    end
  end

  def test_sheared_wool_regrows_after_time_in_session
    animal = { 'kind' => 'animal', 'x' => 17, 'y' => 8 }
    with_session(totals: { 'shears' => 1 }, entities: [animal]) do |session, _world|
      session.perform('shear:17:8')
      target = session.state.fetch('entities').first
      assert_equal true, target.fetch('sheared')
      id = target.fetch('id')
      59.times { session.perform('tick') }
      still = session.state.fetch('entities').find { |entity| entity['id'] == id }
      assert_equal true, still.fetch('sheared')
      assert_equal 1, still.fetch('sheared_ticks')
      session.perform('tick')
      grown = session.state.fetch('entities').find { |entity| entity['id'] == id }
      refute grown['sheared']
      assert_equal 0, grown.fetch('sheared_ticks', 0)
    end
  end

  def test_sheared_sheep_uses_shorn_sprites
    frames = WorldsMenu::ANIMATED_SPRITES.grep(/\Aanimal_sheared_/)
    assert_equal 12, frames.length
    frames.each do |frame|
      path = WorldsMenu::SPRITE_PATHS.fetch(frame)
      assert File.file?(path), "missing sheared sheep frame: #{path}"
    end
    normal = ChunkyPNG::Image.from_file(WorldsMenu::SPRITE_PATHS.fetch('animal_right_idle'))
    shorn = ChunkyPNG::Image.from_file(WorldsMenu::SPRITE_PATHS.fetch('animal_sheared_right_idle'))
    refute_equal normal.pixels, shorn.pixels

    menu = WorldsMenu.new
    assert_equal 'animal_right_idle', menu.mob_sprite({ 'kind' => 'animal', 'id' => 1, 'x' => 0, 'y' => 0 })
    assert_equal 'animal_sheared_right_idle',
                 menu.mob_sprite({ 'kind' => 'animal', 'id' => 1, 'x' => 0, 'y' => 0, 'sheared' => true })
  end

  def test_click_with_shears_shears_animal_instead_of_attacking
    animal = { 'kind' => 'animal', 'x' => 17, 'y' => 8 }
    with_game(totals: { 'shears' => 1 }, entities: [animal]) do |menu, session, _world|
      tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
      played = []
      SoundPlayer.stub(:play, ->(*args, **_options) { played << args }) do
        menu.handle_click(map_x + 17.5 * tile, map_y + 8.5 * tile)
      end
      assert_includes played.flatten, :mob_animal_hurt
      entity = session.state.fetch('entities').first
      refute_nil entity, 'овца не должна исчезать при стрижке'
      assert_equal true, entity.fetch('sheared')
      assert_equal 'animal_sheared_right_idle', menu.mob_sprite(entity)
      assert_operator session.state.dig('inventory', 'wool'), :>=, 1
      assert_equal 0, session.state.dig('inventory', 'raw_meat')
      assert_equal 'Получена шерсть.', session.state.fetch('message')
    end
  end

  def test_new_locale_keys_are_translated_without_english_leaks
    english = LocaleCatalog.new(language: 'English')
    spanish = LocaleCatalog.new(language: 'Español')
    japanese = LocaleCatalog.new(language: '日本語')

    assert_equal 'Shears', english.translate('Ножницы')
    assert_equal 'Wool', english.translate('Шерсть')
    assert_equal 'Wool helmet', english.translate('Шерстяной шлем')
    assert_equal 'Wool chestplate', english.translate('Шерстяной нагрудник')
    assert_equal 'Wool leggings', english.translate('Шерстяные штаны')
    assert_equal 'Wool boots', english.translate('Шерстяные ботинки')
    assert_equal 'ARMOR', english.translate('БРОНЯ')
    assert_equal 'Obtained wool.', english.translate('Получена шерсть.')
    assert_equal 'Crafted a wool helmet.', english.translate('Создан шерстяной шлем.')

    assert_equal 'Tijeras de esquilar', spanish.translate('Ножницы')
    assert_equal 'Lana', spanish.translate('Шерсть')
    assert_equal 'Casco de lana', spanish.translate('Шерстяной шлем')
    assert_equal 'Peto de lana', spanish.translate('Шерстяной нагрудник')
    assert_equal 'Pantalones de lana', spanish.translate('Шерстяные штаны')
    assert_equal 'Botas de lana', spanish.translate('Шерстяные ботинки')
    assert_equal 'ARMADURA', spanish.translate('БРОНЯ')
    assert_equal 'La oveja ya está esquilada.', spanish.translate('Овца уже острижена.')
    refute_equal english.translate('Получена шерсть.'), spanish.translate('Получена шерсть.')

    assert_equal 'Шерстяной шлем', japanese.translate('Шерстяной шлем')
    refute_equal english.translate('Шерстяной шлем'), japanese.translate('Шерстяной шлем')
  end
end
