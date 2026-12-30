# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/game_session'
require_relative '../lib/game_inventory_view'
require_relative '../lib/worlds_menu'

class TentSleepTest < Minitest::Test
  def with_session(settings: {}, totals: {})
    Dir.mktmpdir do |dir|
      state = JSON.parse(SurviveEngine.new_game(123))
      state['entities'] = []
      state['hostiles'] = []
      state['fires'] = []
      state['tents'] = []
      totals.each { |item, count| state['inventory'][item] = count }
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      world = { 'id' => '000000000000007b', 'directory' => dir, 'settings' => settings }
      session = GameSession.new(world)
      begin
        yield session, world
      ensure
        begin
          session.close
        rescue IOError
          nil
        end
      end
    end
  end

  def test_tent_recipe_is_wool_triangle_and_crafts_one_tent
    assert_equal({ 0 => 'wool', 1 => 'wool', 2 => 'wool', 4 => 'wool', 7 => 'wool' },
                 InventoryLayout::RECIPES.fetch('tent'))
    assert_equal 1, InventoryLayout::RECIPE_OUTPUTS.fetch('tent')
    with_session(totals: { 'wool' => 6 }) do |session|
      session.fill_recipe('tent')
      assert_equal 'tent', session.craft_result
      assert session.craft_from_grid
      assert_equal 1, session.state.dig('inventory', 'tent')
      assert_equal 1, session.state.dig('inventory', 'wool')
      assert_equal({ 'item' => 'tent', 'count' => 1 }, session.inventory_layout['cursor'])
    end
    with_session(totals: { 'wool' => 4 }) do |session|
      assert_raises(ArgumentError) { session.fill_recipe('tent') }
    end
  end

  def test_tent_sprite_and_label
    assert File.file?(File.expand_path('../assets/sprites/tent.png', __dir__))
    assert_includes WorldsMenu::SPRITE_PATHS.keys, 'tent'
    assert_equal 'Палатка', GameInventoryView::ITEM_LABELS.fetch('tent')
  end

  def test_place_enter_and_sleep_in_tent_fast_forwards_to_morning
    with_session(totals: { 'tent' => 1 }) do |session|
      session.perform('place_tent:17:8')
      tent = session.state.fetch('tents', []).first
      assert_equal [17, 8], [tent['x'], tent['y']]
      assert_equal 0, session.state.dig('inventory', 'tent')
      session.perform('take_tent:17:8')
      assert_equal 1, session.state.dig('inventory', 'tent')
      assert_empty session.state.fetch('tents', [])
      assert_equal 'Палатка собрана.', session.state.fetch('message', '')
      session.perform('place_tent:17:8')
      session.perform('enter_tent:17:8')
      assert session.state.fetch('in_tent', false)
      assert session.state.fetch('tents', []).first.fetch('occupied')
      assert_equal 'Вы забрались в палатку.', session.state.fetch('message', '')

      from = session.state.fetch('world_seconds')
      day = WorldClock::DAY_SECONDS
      to = ((from / day) + 1) * day
      before_ticks = session.state.fetch('ticks')
      session.sleep_in_tent(17, 8, from, to)
      refute session.state.fetch('in_tent', false)
      refute session.state.fetch('tents', []).first.fetch('occupied', false)
      assert_equal to, session.state.fetch('world_seconds')
      assert_operator session.state.fetch('ticks'), :>, before_ticks
      assert_equal 'Вы проснулись.', session.state.fetch('message', '')
      assert_equal 'Утро', session.clock.at(session.state.fetch('world_seconds'))[:part]
    end
  end

  def test_sleeping_moves_animals_fast_without_spawning
    with_session(totals: { 'tent' => 1 }) do |session|
      session.perform('place_tent:17:8')
      session.perform('enter_tent:17:8')
      from = session.state.fetch('world_seconds')
      to = from + WorldClock::DAY_SECONDS
      session.sleep_in_tent(17, 8, from, to)
      assert_empty session.state.fetch('hostiles', [])
      assert_empty session.state.fetch('entities', [])
    end
  end

def test_rmb_places_and_opens_tent_and_lmb_picks_it_up
  with_session(totals: { 'tent' => 1 }) do |session, _world|
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    menu.instance_variable_set(:@game_viewport, [50, 0, 0])
    menu.instance_variable_set(:@game_session, session)
    menu.define_singleton_method(:perform_game_action) { |action| session.perform(action) }
    menu.define_singleton_method(:perform_selected_action) do |action, item|
      session.use_selected_for(action, item)
    end
    slept = []
    menu.define_singleton_method(:begin_sleep) { |tent| slept << [tent['x'], tent['y']] }
    index = session.inventory_layout['slots'].index { |stack| stack && stack['item'] == 'tent' }
    session.select_hotbar(index)
    # ПКМ по пустой соседней клетке ставит палатку.
    assert menu.send(:interact_with_tent, 17 * 50 + 25, 8 * 50 + 25)
    assert_equal [[17, 8]], session.state.fetch('tents', []).map { |tent| tent.values_at('x', 'y') }
    assert_equal 0, session.state.dig('inventory', 'tent')
    # ПКМ по самой палатке уводит игрока спать.
    assert menu.send(:interact_with_tent, 17 * 50 + 25, 8 * 50 + 25)
    assert_equal [[17, 8]], slept
    # ЛКМ по палатке собирает её обратно в инвентарь.
    menu.send(:harvest_at, 17 * 50 + 25, 8 * 50 + 25)
    assert_empty session.state.fetch('tents', [])
    assert_equal 1, session.state.dig('inventory', 'tent')
  end
end

  def test_worlds_menu_sleep_animation_darkens_clock_spins_and_blocks_input
    with_session(settings: { 'season' => 'Осень', 'month' => 'Сентябрь', 'start_time' => 'Ночь' },
                 totals: { 'tent' => 1 }) do |session, _world|
      session.perform('place_tent:17:8')
      menu = WorldsMenu.new
      menu.instance_variable_set(:@width, 800)
      menu.instance_variable_set(:@height, 600)
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.define_singleton_method(:perform_game_action) { |action| session.perform(action) }
      menu.define_singleton_method(:fill_rectangle) { |*| }
      menu.define_singleton_method(:rectangle) { |*, &_| }
      menu.define_singleton_method(:draw_disk) { |*| }
      menu.define_singleton_method(:draw_top_status) { |*| }
      menu.define_singleton_method(:draw_world_clocks) { |*| }

      tent = session.state.fetch('tents', []).first
      menu.send(:begin_sleep, tent)
      sleep_state = menu.instance_variable_get(:@sleep)
      refute_nil sleep_state
      assert_equal :darkening, sleep_state.fetch(:phase)
      assert session.state.fetch('in_tent', false)
      assert_operator menu.send(:sleep_overlay_alpha, sleep_state[:started_at]), :<, 0.2

      # Вход заблокирован на время сна.
      assert_nil menu.handle_click(10, 10, button: 1)
      assert_nil menu.handle_mouse_down(10, 10, 1)
      assert menu.handle_key({ key: 'w', modifiers: [] })

      # После затемнения движок одним разом переводит мир к утру.
      started = sleep_state.fetch(:started_at)
      menu.send(:update_sleep, started + WorldsMenu::SLEEP_DARKEN_DURATION + 0.01)
      assert_equal :spinning, sleep_state.fetch(:phase)
      assert_equal sleep_state.fetch(:to_seconds), session.state.fetch('world_seconds')
      refute session.state.fetch('in_tent', false)
      assert_in_delta WorldsMenu::SLEEP_DARKNESS, menu.send(:sleep_overlay_alpha, started + 1.0), 0.001

      # Стрелки часов летят к утру: отображаемое время между «до» и «после».
      mid = started + WorldsMenu::SLEEP_DARKEN_DURATION + 0.01 + WorldsMenu::SLEEP_SPIN_DURATION / 2
      menu.send(:update_sleep, mid)
      displayed = menu.send(:clock_data, session.state)
      assert_operator displayed[:absolute_day], :>=, session.clock.at(sleep_state[:from_seconds])[:absolute_day]
      assert_operator sleep_state[:display_seconds], :>, sleep_state[:from_seconds]
      assert_operator sleep_state[:display_seconds], :<, sleep_state[:to_seconds]

      wake_start = mid + WorldsMenu::SLEEP_SPIN_DURATION
      menu.send(:update_sleep, wake_start)
      assert_equal :waking, sleep_state.fetch(:phase)
      menu.send(:update_sleep, wake_start + WorldsMenu::SLEEP_WAKE_DURATION + 0.01)
      assert_nil menu.instance_variable_get(:@sleep)
      assert_equal 0.0, menu.send(:sleep_overlay_alpha, mid)
    end
  end

  def test_draw_sleep_overlay_keeps_top_information_visible
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    calls = []
    menu.define_singleton_method(:fill_rectangle) do |x, y, width, height, shade, alpha|
      calls << [:rect, x, y, width, height, shade, alpha]
    end
    menu.define_singleton_method(:draw_top_status) { |_| calls << [:top] }
    menu.define_singleton_method(:draw_world_clocks) { |_| calls << [:clocks] }
    state = { 'seed' => 0, 'world_seconds' => 0 }
    menu.send(:draw_sleep_overlay, state, 1.0)
    assert_empty calls, 'без сна затемнения нет'
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    menu.instance_variable_set(:@sleep, { tent: [1, 1], phase: :spinning, started_at: now,
                                          from_seconds: 0, to_seconds: 240, display_seconds: 0,
                                          fast_forwarded: true })
    menu.send(:draw_sleep_overlay, state, now)
    rect = calls.find { |entry| entry.first == :rect }
    refute_nil rect
    assert_equal [0, 0, 800, 600], rect[1, 4]
    assert_operator rect[6], :>, 0.5
    assert_includes calls, [:top]
    assert_includes calls, [:clocks]
  end

  def test_player_is_hidden_inside_tent_while_sleeping
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    state = { 'seed' => 0, 'x' => 16, 'y' => 8, 'world_seconds' => 0, 'in_tent' => true,
              'entities' => [], 'tents' => [{ 'x' => 17, 'y' => 8 }], 'drops' => [] }
    session = Struct.new(:state, :clock).new(state, WorldClock.new({}))
    menu.instance_variable_set(:@game_session, session)
    sprites = []
    menu.define_singleton_method(:rectangle) { |*args, &_| }
    menu.define_singleton_method(:path) { |&_| }
    menu.define_singleton_method(:fill) { |*| }
    menu.define_singleton_method(:draw_game_sprite) { |kind, *| sprites << kind }
    menu.define_singleton_method(:draw_disk) { |*| }
    menu.define_singleton_method(:draw_game_hud) { |_| }
    menu.define_singleton_method(:draw_world_clocks) { |_| }
    menu.define_singleton_method(:draw_sleep_overlay) { |*| }
    menu.define_singleton_method(:draw_climate_vignette) { |_| }
    menu.define_singleton_method(:draw_world_lighting) { |*, **| }
    menu.define_singleton_method(:cull_occluded_objects) { |entities, drops, *| [entities, drops] }
    menu.send(:draw_game_screen)
    assert_includes sprites, 'tent'
    refute sprites.any? { |sprite| sprite.to_s.start_with?('player_') },
           'игрок внутри палатки не рисуется снаружи'
  end

  def test_tent_remembers_player_temperature_through_sleep
    [12.5, -7.5].each do |temperature|
      with_session(totals: { 'tent' => 1 }) do |session, _world|
        session.perform('place_tent:17:8')
        session.instance_variable_set(:@player_temperature, temperature)
        ambient = session.send(:ambient_temperature)
        refute_in_delta ambient, temperature, 1.0
        # Температура запоминается в момент залезания в палатку.
        session.perform('enter_tent:17:8')
        assert_in_delta temperature, session.instance_variable_get(:@tent_temperature), 1e-6
        from = session.state.fetch('world_seconds')
        to = from + WorldClock::DAY_SECONDS
        session.sleep_in_tent(17, 8, from, to)
        assert_in_delta temperature, session.player_temperature, 1e-6,
                        'сон не сбрасывает температуру игрока к утреннему воздуху'
        assert_nil session.instance_variable_get(:@tent_temperature)
      end
    end
  end

  def test_sleep_screen_is_completely_black_without_world
    assert_equal 1.0, WorldsMenu::SLEEP_DARKNESS
    assert_equal [0, 0, 0], WorldsMenu::SLEEP_SHADE

    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    menu.instance_variable_set(:@screen, :game)
    state = { 'seed' => 0, 'x' => 16, 'y' => 8, 'world_seconds' => 0, 'health' => 100,
              'in_tent' => true, 'entities' => [], 'tents' => [{ 'x' => 17, 'y' => 8 }], 'drops' => [] }
    menu.instance_variable_set(:@game_session, Struct.new(:state, :clock).new(state, WorldClock.new({})))
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    menu.instance_variable_set(:@sleep, { tent: [17, 8], phase: :spinning, started_at: now,
                                          from_seconds: 0, to_seconds: 240, display_seconds: 0,
                                          fast_forwarded: true })
    fills = []
    menu.define_singleton_method(:fill_rectangle) do |x, y, width, height, shade, alpha|
      fills << [x, y, width, height, shade, alpha]
    end
    menu.define_singleton_method(:draw_top_status) { |_| fills << [:top] }
    menu.define_singleton_method(:draw_world_clocks) { |_| fills << [:clocks] }
    menu.define_singleton_method(:draw_game_sprite) { |*| flunk 'мир не должен рисоваться во время сна' }
    menu.define_singleton_method(:draw_disk) { |*| flunk 'мир не должен рисоваться во время сна' }
    menu.send(:draw_game_screen)

    fill = fills.find { |entry| entry.is_a?(Array) }
    refute_nil fill
    assert_equal [0, 0, 800, 600, [0, 0, 0], 1.0], fill, 'экран полностью чёрный без просветов'
    assert_includes fills, [:top]
    assert_includes fills, [:clocks]
  end

  def test_sleep_is_allowed_only_after_twenty_and_lasts_eight_hours
    menu = WorldsMenu.new
    menu.instance_variable_set(:@game_session, Struct.new(:clock).new(WorldClock.new({})))
    before_20 = ((19.5 - 6) / 24.0 * WorldClock::DAY_SECONDS).round
    at_20 = ((20.0 - 6) / 24.0 * WorldClock::DAY_SECONDS).round
    night = ((3.0 - 6 + 24) / 24.0 * WorldClock::DAY_SECONDS).round
    morning = 0
    assert_in_delta 19.5, menu.send(:sleep_hour, before_20), 0.05
    refute menu.send(:sleep_allowed_at?, before_20), 'в 19:30 спать ещё нельзя'
    assert_in_delta 20.0, menu.send(:sleep_hour, at_20), 0.05
    assert menu.send(:sleep_allowed_at?, at_20), 'после 20:00 спать можно'
    assert_in_delta 3.0, menu.send(:sleep_hour, night), 0.05
    assert menu.send(:sleep_allowed_at?, night), 'ночью спать можно'
    assert_in_delta 6.0, menu.send(:sleep_hour, morning), 0.05
    refute menu.send(:sleep_allowed_at?, morning), 'утром спать нельзя'
    assert_equal 8, WorldsMenu::SLEEP_HOURS
    assert_equal 80, menu.send(:sleep_end_seconds, at_20) - at_20, '8 игровых часов = 80 тиков'

    with_session(settings: { 'season' => 'Осень', 'month' => 'Сентябрь', 'start_time' => 'Ночь' },
                 totals: { 'tent' => 1 }) do |session, _world|
      session.perform('place_tent:17:8')
      menu = WorldsMenu.new
      menu.instance_variable_set(:@width, 800)
      menu.instance_variable_set(:@height, 600)
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.define_singleton_method(:perform_game_action) { |action| session.perform(action) }
      tent = session.state.fetch('tents', []).first
      from = session.state.fetch('world_seconds')
      assert menu.send(:sleep_allowed_at?, from), 'ночью можно лечь спать'
      menu.send(:begin_sleep, tent)
      sleep_state = menu.instance_variable_get(:@sleep)
      refute_nil sleep_state
      assert_equal 80, sleep_state[:to_seconds] - from, 'сон длится только 8 игровых часов'
      menu.send(:update_sleep, sleep_state[:started_at] + WorldsMenu::SLEEP_DARKEN_DURATION + 0.01)
      assert_equal from + 80, session.state.fetch('world_seconds')
      elapsed_hours = (session.clock.hour_at(session.state.fetch('world_seconds')) - session.clock.hour_at(from)) % 24
      assert_in_delta 8.0, elapsed_hours, 0.02
    end
  end

  def test_sleep_denied_before_twenty_keeps_player_out_of_tent
    with_session(settings: { 'season' => 'Осень', 'month' => 'Сентябрь', 'start_time' => 'Утро' },
                 totals: { 'tent' => 1 }) do |session, _world|
      session.perform('place_tent:17:8')
      menu = WorldsMenu.new
      menu.instance_variable_set(:@width, 800)
      menu.instance_variable_set(:@height, 600)
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.define_singleton_method(:perform_game_action) { |action| session.perform(action) }
      tent = session.state.fetch('tents', []).first
      refute menu.send(:sleep_allowed_at?, session.state.fetch('world_seconds')), 'утром спать нельзя'
      menu.send(:begin_sleep, tent)
      assert_nil menu.instance_variable_get(:@sleep), 'сон не начинается днём'
      refute session.state.fetch('in_tent', false), 'игрок не забирается в палатку до 20:00'
      locale = menu.instance_variable_get(:@locale)
      assert_equal locale.translate('Спать можно только после 20:00.'),
                   menu.instance_variable_get(:@hint_message)
    end
  end
end
