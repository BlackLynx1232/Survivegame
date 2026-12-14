# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class GameViewTest < Minitest::Test
  def test_snow_drifts_are_drawn_once_and_disappear_after_thaw
    menu = WorldsMenu.new
    disks = []
    menu.define_singleton_method(:draw_disk) { |*args| disks << args }
    clock = WorldClock.new('season' => 'Зима', 'month' => 'Январь')
    january = clock.at(clock.initial_seconds)
    snow = Climate.at(january)[:snow]
    menu.send(:draw_seasonal_ground, 0..15, 0..15, 0, 0, 10, january, 0, snow)
    assert_equal 32, disks.length
    assert disks.all? { |disk| disk[3] == [245, 249, 253] }

    disks.clear
    menu.send(:draw_seasonal_ground, 0..15, 0..15, 0, 0, 10, january, 1, snow)
    assert_equal 32, disks.count { |disk| disk[3] == [245, 249, 253] }
    assert_operator disks.length, :>, 32

    disks.clear
    may = clock.at(clock.initial_seconds + 40 * WorldClock::DAY_SECONDS)
    assert_equal 0, Climate.at(may)[:snow]
    menu.send(:draw_seasonal_ground, 0..15, 0..15, 0, 0, 10, may, 0, Climate.at(may)[:snow])
    assert_empty disks
  end

  def test_ambient_redraws_are_limited_and_stop_when_paused
    menu = WorldsMenu.new
    clock = WorldClock.new('season' => 'Зима', 'month' => 'Январь')
    state = { 'world_seconds' => clock.initial_seconds, 'seed' => 0, 'entities' => [] }
    canvas = Struct.new(:redraws) do
      def queue_redraw_all
        self.redraws += 1
      end
    end.new(0)
    menu.canvas = canvas
    menu.instance_variable_set(:@screen, :game)
    menu.instance_variable_set(:@game_session, Struct.new(:state, :clock).new(state, clock))
    climate = Climate.at(clock.at(state.fetch('world_seconds')), state.fetch('seed'))
    assert_equal :snow, climate[:weather]
    30.times { |index| menu.send(:update_ambient_animation, index / 30.0) }
    assert_operator canvas.redraws, :>, 1
    assert_operator canvas.redraws, :<=, 15
    menu.instance_variable_set(:@game_overlay, :pause)
    menu.send(:update_ambient_animation, 2.0)
    paused_redraws = canvas.redraws
    menu.send(:update_ambient_animation, 3.0)
    assert_equal paused_redraws, canvas.redraws
  end

  def test_water_and_shore_are_filled_in_one_path_per_color
    menu = WorldsMenu.new
    state = { 'x' => 0, 'y' => 0, 'entities' => [],
              'water' => [[0, 0, 1], [1, 0, 1]], 'shoreline' => [[1, 0, 1, 0xffff]] }
    menu.instance_variable_set(:@width, 100)
    menu.instance_variable_set(:@height, 100)
    menu.instance_variable_set(:@game_session, Struct.new(:state).new(state))
    paths = []
    current = nil
    menu.define_singleton_method(:path) do |&block|
      current = []
      instance_eval(&block)
    end
    menu.define_singleton_method(:rectangle) { |*args, &block| current << args if current }
    menu.define_singleton_method(:rgb) { |color, *| color }
    menu.define_singleton_method(:fill) { |color| paths << [color, current.dup] }
    menu.define_singleton_method(:draw_game_sprite) { |*args| }
    menu.define_singleton_method(:draw_game_hud) { |_| }
    menu.send(:draw_game_screen)

    water_paths = paths.select { |color, _| color == [57, 141, 159] }
    assert_equal 1, water_paths.length
    assert_equal 17, water_paths.first.last.length
  end

  def test_creative_mode_hides_survival_bars
    Dir.mktmpdir do |dir|
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      state = JSON.parse(SurviveEngine.new_game(123))
      state['world_rules'] = { 'game_mode' => 'Творческий' }
      menu.instance_variable_set(:@width, 800)
      menu.instance_variable_set(:@height, 600)
      menu.instance_variable_set(:@game_session, Struct.new(:inventory_layout).new(InventoryLayout.empty))
      labels = []
      menu.define_singleton_method(:draw_status_bar) { |label, *| labels << label }
      menu.define_singleton_method(:draw_inventory_slot) { |*args, **kwargs| }
      menu.define_singleton_method(:register_target) { |*args| }
      menu.define_singleton_method(:draw_text) { |*args, **kwargs| }
      menu.send(:draw_game_hud, state)
      assert_empty labels
      state['world_rules']['game_mode'] = 'Выживание'
      menu.send(:draw_game_hud, state)
      assert_equal %w[Здоровье Сытость], labels
    end
  end

  def test_clock_hands_reflect_unequal_day_and_season_lengths
    Dir.mktmpdir do |dir|
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      clock = WorldClock.new('day_durations' => { 'Утро' => 3, 'День' => 9 },
                             'season_durations' => { 'Весна' => 9, 'Лето' => 30 })
      menu.instance_variable_set(:@game_session, Struct.new(:clock).new(clock))
      faces = []
      menu.define_singleton_method(:draw_clock_face) { |*args| faces << args }
      menu.define_singleton_method(:draw_text) { |*args, **kwargs| }
      menu.send(:draw_world_clocks, { 'world_seconds' => 9 * 240 + 15 })
      assert_in_delta 15.0 / 240, faces[0][3], 0.001
      assert_equal clock.at(9 * 240 + 15)[:part_weights], faces[0][4]
      assert_in_delta 0.25, faces[1].last, 0.001
    end
  end

  def test_animation_frames_exist_and_contain_distinct_art
    frames = WorldsMenu::ANIMATED_SPRITES.to_h do |name|
      [name, ChunkyPNG::Image.from_file(WorldsMenu::SPRITE_PATHS.fetch(name))]
    end
    frames.each_value { |image| assert image.pixels.any? { |pixel| ChunkyPNG::Color.a(pixel).positive? } }
    %w[player_down player_up player_left player_right animal_left animal_right].each do |prefix|
      refute_equal frames.fetch("#{prefix}_walk1").pixels, frames.fetch("#{prefix}_walk2").pixels
    end
    refute_equal frames.fetch('animal_right_graze1').pixels, frames.fetch('animal_right_graze2').pixels
    refute_equal frames.fetch('player_down_idle').pixels, frames.fetch('player_up_idle').pixels
    refute_equal frames.fetch('animal_right_idle').pixels, frames.fetch('animal_left_idle').pixels
  end

  def test_clock_sectors_are_larger_round_paths_without_dark_background
    Dir.mktmpdir do |dir|
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      points = []
      disks = []
      menu.define_singleton_method(:path) { |&block| instance_eval(&block) }
      menu.define_singleton_method(:figure) { |*_, &block| instance_eval(&block) }
      menu.define_singleton_method(:line) { |*args| points << args }
      menu.define_singleton_method(:closed) { |_| }
      menu.define_singleton_method(:fill) { |_| }
      menu.define_singleton_method(:rgb) { |color, *| color }
      menu.define_singleton_method(:draw_disk) { |*args| disks << args }
      menu.send(:draw_clock_face, 48, 47, [[1], [2], [3], [4]], 0.5, [0.1, 0.2, 0.3, 0.4])
      assert_operator points.length, :>=, 128
      points.each { |x, y| assert_in_delta 35, Math.hypot(x - 48, y - 47), 0.0001 }
      assert disks.all? { |disk| disk[2] == 1.3 }
    end
  end

  def test_each_hostile_has_distinct_directional_animation_frames
    %w[zombie skeleton spider vampire].each do |kind|
      frames = %w[idle walk1 walk2 attack hurt death].to_h do |pose|
        image = ChunkyPNG::Image.from_file(WorldsMenu::SPRITE_PATHS.fetch("#{kind}_right_#{pose}"))
        assert image.pixels.any? { |pixel| ChunkyPNG::Color.a(pixel).positive? }
        [pose, image]
      end
      assert_equal frames.length, frames.values.map(&:pixels).uniq.length, kind
      left = ChunkyPNG::Image.from_file(WorldsMenu::SPRITE_PATHS.fetch("#{kind}_left_walk1"))
      assert_equal frames.fetch('walk1').flip_horizontally.pixels, left.pixels
    end
  end

  def test_camera_keeps_player_centered_at_world_edges
    Dir.mktmpdir do |dir|
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      state = { 'x' => 0, 'y' => 0, 'entities' => [] }
      session = Struct.new(:state).new(state)
      menu.instance_variable_set(:@game_session, session)
      sprites = []
      menu.define_singleton_method(:rectangle) { |*args, &block| }
      menu.define_singleton_method(:path) { |&block| }
      menu.define_singleton_method(:draw_game_sprite) { |*args| sprites << args }
      menu.define_singleton_method(:draw_game_hud) { |_| }
      [[800, 480], [1300, 900]].each do |width, height|
        menu.instance_variable_set(:@width, width)
        menu.instance_variable_set(:@height, height)
        [[0, 0], [16, 8], [31, 15]].each do |x, y|
          state['x'], state['y'] = x, y
          sprites.clear
          menu.send(:draw_game_screen)
          player = sprites.find { |sprite| sprite[0].start_with?('player_') }
          refute_nil player
          tile = [width / 18.0, height / 11.0, 35].max
          assert_in_delta width / 2.0, player[1] + player[3] / 2, 0.001
          assert_in_delta height / 2.0 - tile * 0.86, player[2], 0.001
        end
      end
    end
  end

  def test_status_bars_proportionally_represent_values
    Dir.mktmpdir do |dir|
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      rectangles = []
      menu.define_singleton_method(:rectangle) { |*args, &block| rectangles << args }
      menu.define_singleton_method(:draw_text) { |*args, **opts| }
      menu.send(:draw_status_bar, 'Здоровье', 25, 10, 10, 204, [1, 2, 3])
      assert_in_delta 50, rectangles.last[2], 0.001
      rectangles.clear
      menu.send(:draw_status_bar, 'Здоровье', 0, 10, 10, 204, [1, 2, 3])
      assert_equal 2, rectangles.length
    end
  end

  def test_campfire_displays_cooking_and_ready_meat
    Dir.mktmpdir do |dir|
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      state = { 'x' => 0, 'y' => 0, 'entities' => [],
                'fires' => [{ 'x' => 1, 'y' => 0, 'lit' => true, 'cooking' => nil }] }
      menu.instance_variable_set(:@game_session, Struct.new(:state).new(state))
      menu.instance_variable_set(:@width, 800)
      menu.instance_variable_set(:@height, 600)
      sprites = []
      menu.define_singleton_method(:rectangle) { |*args, &block| }
      menu.define_singleton_method(:path) { |&block| }
      menu.define_singleton_method(:draw_game_sprite) { |*args| sprites << args.first }
      menu.define_singleton_method(:draw_game_hud) { |_| }
      { nil => nil, 3 => 'raw_meat', 0 => 'cooked_meat' }.each do |remaining, expected|
        state['fires'][0]['cooking'] = remaining
        sprites.clear
        menu.send(:draw_game_screen)
        assert_includes sprites, 'campfire_lit'
        assert_equal [expected].compact, sprites & %w[raw_meat cooked_meat]
      end
    end
  end

  def test_inventory_interaction_moves_and_splits_stacks_without_advancing_world
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['inventory']['wood'] = 7
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.define_singleton_method(:rectangle) { |*args, &block| }
      menu.define_singleton_method(:path) { |&block| }
      menu.define_singleton_method(:draw_disk) { |*args| }
      menu.define_singleton_method(:draw_game_sprite) { |*args| }
      menu.define_singleton_method(:draw_text) { |*args, **opts| }

      assert menu.handle_key(key: 'e')
      menu.handle_key_up(key: 'e')
      menu.draw(area_width: 800, area_height: 600)
      targets = menu.instance_variable_get(:@hit_targets)
      from = targets.find { |t| t[:inventory_slot] == ['slots', 0] }
      to = targets.find { |t| t[:inventory_slot] == ['slots', 1] }
      menu.handle_mouse_down(from[:x] + 10, from[:y] + 10, 1)
      menu.handle_mouse_up(to[:x] + 10, to[:y] + 10, 1)
      assert_nil session.inventory_layout.fetch('slots')[0]
      assert_equal 7, session.inventory_layout.fetch('slots')[1].fetch('count')
      menu.draw(area_width: 800, area_height: 600)
      menu.handle_mouse_up(to[:x] + 10, to[:y] + 10, 3)
      assert_equal 3, session.inventory_layout.fetch('slots')[1].fetch('count')
      assert_equal 4, session.inventory_layout.fetch('cursor').fetch('count')
      menu.handle_key(key: 'd')
      assert_equal state.fetch('turn'), session.state.fetch('turn')
      menu.handle_key(key: 'e')
      assert_nil menu.instance_variable_get(:@game_overlay)
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_hotbar_selection_eats_from_the_selected_stack
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['hunger'] = 40
      state['inventory']['apples'] = 2
      state['inventory']['berries'] = 2
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)

      assert menu.handle_key(key: 'f')
      assert_equal 1, session.state.dig('inventory', 'apples')
      assert_equal 2, session.state.dig('inventory', 'berries')
      assert menu.handle_key(key: '2')
      assert menu.handle_key(key: 'f')
      assert_equal 1, session.state.dig('inventory', 'berries')
    end
  end
end
