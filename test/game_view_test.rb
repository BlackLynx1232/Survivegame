# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class GameViewTest < Minitest::Test
  def test_autumn_tree_uses_only_its_assigned_foliage_texture
    menu = WorldsMenu.new
    rendered = []
    menu.define_singleton_method(:draw_game_sprite) { |kind, *| rendered << kind }
    menu.define_singleton_method(:draw_disk) { |*| }
    time = { season: 'Осень', season_fraction: 1.0 / 3 }
    %w[yellow orange red].each do |color|
      rendered.clear
      menu.send(:draw_seasonal_tree, 0, 0, 50, time, color)
      assert_equal ['tree_bare', "tree_autumn_#{color}"], rendered
    end
  end

  def test_occlusion_snapshot_follows_draw_order_and_keeps_simulation_unchanged
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 200)
    menu.instance_variable_set(:@height, 200)
    entities = [
      [0, { 'kind' => 'stone', 'x' => 0, 'y' => 0 }, 0],
      [1, { 'kind' => 'tree', 'x' => 0, 'y' => 1 }, 0],
      [2, { 'kind' => 'player', 'x' => 0, 'y' => 2 }, 0]
    ]
    items = InventoryLayout::ITEMS.to_h { |name| [name, name == 'wood' ? 1 : 0] }
    drops = [{ 'x' => 0, 'y' => 0, 'items' => items }]
    original = Marshal.load(Marshal.dump([entities, drops]))
    menu.define_singleton_method(:player_sprite) { |_| 'player_down_idle' }
    selector = lambda do |width, height, geometry, paths|
      assert_equal [200, 200], [width, height]
      assert_equal %w[stone.png tree_bare.png player_down_idle.png wood.png], paths.map { |path| File.basename(path) }
      assert_equal [1, 0, 0, 0], geometry.each_slice(10).map { |entry| entry[8] }
      assert_equal [0, 0, 1, 0], geometry.each_slice(10).map { |entry| entry[9] }
      [1, 2, 3]
    end
    SurviveEngine.stub(:unoccluded_indices, selector) do
      selected_entities, selected_drops = menu.send(:cull_occluded_objects, entities, drops, 50, 50, 50, {}, 1)
      assert_equal entities.drop(1), selected_entities
      assert_equal drops, selected_drops
    end
    assert_equal original, [entities, drops]
  end

  def test_culling_uses_visual_positions_preserves_order_and_game_state
    menu = WorldsMenu.new
    items = InventoryLayout::ITEMS.to_h { |name| [name, name == 'wood' ? 1 : 0] }
    state = {
      'x' => 0, 'y' => 0, 'entities' => [
        { 'kind' => 'stone', 'x' => 0, 'y' => 1 },
        { 'kind' => 'tree', 'x' => 2, 'y' => 0 },
        { 'kind' => 'tree', 'x' => 20, 'y' => 0 },
        { 'kind' => 'animal', 'id' => 7, 'x' => 20, 'y' => 0 }
      ],
      'water' => [], 'shoreline' => [],
      'drops' => [{ 'x' => 0, 'y' => 0, 'items' => items }, { 'x' => 30, 'y' => 0, 'items' => items }]
    }
    original = Marshal.load(Marshal.dump(state))
    menu.instance_variable_set(:@width, 100)
    menu.instance_variable_set(:@height, 100)
    menu.instance_variable_set(:@game_session, Struct.new(:state).new(state))
    menu.define_singleton_method(:mob_visual_position) { |entity, _| entity['id'] == 7 ? [-0.5, -0.5] : entity.values_at('x', 'y') }
    menu.define_singleton_method(:mob_sprite) { |_, _| 'animal_right_idle' }
    menu.define_singleton_method(:player_sprite) { |_| 'player_down_idle' }
    menu.define_singleton_method(:path) { |&block| instance_eval(&block) }
    menu.define_singleton_method(:rectangle) { |*, &_| }
    menu.define_singleton_method(:fill) { |*| }
    menu.define_singleton_method(:draw_disk) { |*| }
    menu.define_singleton_method(:draw_game_hud) { |_| }
    rendered = []
    menu.define_singleton_method(:draw_game_sprite) { |kind, *| rendered << kind }
    menu.send(:draw_game_screen)

    assert_equal %w[animal_right_idle tree player_down_idle stone wood], rendered
    assert_equal original, state
  end

  def test_fps_counter_is_always_drawn_in_top_left_corner
    menu = WorldsMenu.new
    menu.instance_variable_set(:@screen, :game)
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    menu.define_singleton_method(:draw_game_screen) {}
    texts = []
    menu.define_singleton_method(:draw_text) do |content, x, y, width, **options|
      texts << [content, x, y, width, options]
    end
    menu.draw(area_width: 800, area_height: 600)
    fps = texts.find { |content, *| content.to_s.start_with?('FPS: ') }
    refute_nil fps, 'FPS должен рисоваться всегда'
    _content, x, y, _width, options = fps
    assert_equal WorldsMenu::FPS_COUNTER_X, x
    assert_equal WorldsMenu::FPS_COUNTER_Y, y
    assert_operator x, :<=, 10, 'FPS у самого левого края'
    assert_operator y, :<=, 10, 'FPS у самого верхнего края'
    assert_equal WorldsMenu::FPS_COUNTER_SIZE, options[:size]
  end

  def test_snow_model_draws_dense_cover_in_january_and_melts_to_nothing_in_may
    menu = WorldsMenu.new
    rects = []
    disks = []
    menu.define_singleton_method(:fill_rectangle) do |x, y, width, height, shade, alpha|
      rects << [x, y, width, height, shade, alpha]
    end
    menu.define_singleton_method(:draw_disk) { |*args| disks << args }
    clock = WorldClock.new('season' => 'Зима', 'month' => 'Январь')
    january = clock.at(clock.initial_seconds)

    # Сентябрь: снега на земле нет.
    september = clock.at(clock.initial_seconds - 40 * WorldClock::DAY_SECONDS)
    assert_equal 0, Climate.snow_at(september)
    menu.send(:draw_snow_model, { 'seed' => 0 }, september, 50, 0, 0, 0, 5, 0, 5)
    assert_empty rects
    assert_empty disks

    # Декабрь: снег уже лежит — модель рисует покрытые плитки.
    december = clock.at(clock.initial_seconds - 10 * WorldClock::DAY_SECONDS)
    assert_operator Climate.snow_at(december), :>, 0.5
    menu.send(:draw_snow_model,
              { 'seed' => 0, 'snow' => { 'depth' => Climate.snow_at(december) }, 'snow_tracks' => [] },
              december, 50, 0, 0, 0, 5, 0, 5)
    assert_operator rects.count { |rect| rect[2] == 51 && rect[3] == 51 }, :>, 0
    rects.clear
    disks.clear

    # Январь: плотный слой отдельными плитками-моделями поверх земли.
    state = { 'seed' => 0, 'world_seconds' => clock.initial_seconds,
              'snow' => { 'depth' => 1.0 }, 'snow_tracks' => [] }
    menu.send(:draw_snow_model, state, january, 50, 0, 0, 0, 5, 0, 5)
    tiles = rects.select { |rect| rect[2] == 51 && rect[3] == 51 }
    assert_equal 36, tiles.length
    assert tiles.all? { |rect| WorldsMenu::SNOW_TONES.include?(rect[4]) && rect[5] >= 0.9 }
    assert_equal 36, rects.length
    refute_empty disks, 'на плотном снегу должны быть сугробы'
    assert disks.any? { |disk| disk[3] == WorldsMenu::SNOW_MOUND }
    assert disks.any? { |disk| disk[3] == WorldsMenu::SNOW_EDGE_SHADE }

    # Апрель: снег тает пятнами — покрытых клеток меньше.
    rects.clear
    state['snow'] = { 'depth' => 0.45 }
    menu.send(:draw_snow_model, state, january, 50, 0, 0, 0, 5, 0, 5)
    melted_tiles = rects.count { |rect| rect[2] == 51 && rect[3] == 51 }
    assert_operator melted_tiles, :>, 0
    assert_operator melted_tiles, :<, 36

    # Май: снега нет совсем.
    rects.clear
    disks.clear
    state['snow'] = { 'depth' => 0.0 }
    menu.send(:draw_snow_model, state, january, 50, 0, 0, 0, 5, 0, 5)
    assert_empty rects
    assert_empty disks
  end

  def test_snow_model_draws_footprints_of_player_and_mobs_and_skips_expired
    menu = WorldsMenu.new
    prints = []
    menu.define_singleton_method(:fill_rectangle) { |*args| }
    menu.define_singleton_method(:draw_disk) { |*args| prints << args }
    state = { 'seed' => 0, 'world_seconds' => 100, 'ticks' => 100,
              'snow' => { 'depth' => 1.0 }, 'snow_tracks' => [
                { 'x' => 1, 'y' => 1, 'd' => 0, 'k' => 0, 't' => 95, 'o' => 0 },
                { 'x' => 2, 'y' => 2, 'd' => 2, 'k' => 1, 't' => 98, 'o' => 1 },
                { 'x' => 3, 'y' => 3, 'd' => 1, 'k' => 0, 't' => -400, 'o' => 0 }
              ] }
    time = { season: 'Зима', season_fraction: 0.4, month: 'Январь' }
    menu.send(:draw_snow_model, state, time, 50, 0, 0, 0, 4, 0, 4)
    footprints = prints.select { |print| print[3] == WorldsMenu::SNOW_FOOTPRINT }
    assert_equal 2, footprints.length
    assert footprints.all? { |print| print[4] > 0.05 }
    assert_operator footprints.map { |print| print[2] }.max, :>, footprints.map { |print| print[2] }.min

    # GPU-путь: следы попадают в инстансы с поворотом по направлению.
    menu.instance_variable_set(:@gpu_uvs, { '__disk' => [0.0, 0.0, 1.0, 1.0] })
    list = []
    menu.send(:draw_snow_model_gpu, list, state, time, 50, 0, 0, 0, 4, 0, 4)
    refute_empty list
    assert_equal 0, list.length % WorldsMenu::GPU_INSTANCE_FLOATS
    entries = list.each_slice(WorldsMenu::GPU_INSTANCE_FLOATS).to_a
    footprint_color = menu.send(:gpu_rgba, WorldsMenu::SNOW_FOOTPRINT, 0.5)
    footprints = entries.select do |entry|
      entry[8].between?(footprint_color[0] - 0.01, footprint_color[0] + 0.01) &&
        entry[9].between?(footprint_color[1] - 0.01, footprint_color[1] + 0.01)
    end
    assert_equal 2, footprints.length, 'оба следа должны попасть в GPU-инстансы'
    assert footprints.any? { |entry| entry[12].abs > 0.01 }
    assert footprints.any? { |entry| entry[12].abs < 0.01 }
  end

  def test_falling_and_ground_leaves_use_textures
    menu = WorldsMenu.new
    leaves = []
    menu.define_singleton_method(:draw_leaf_sprite) { |*args| leaves << args }
    menu.define_singleton_method(:draw_disk) { |*args| flunk 'leaves should use sprites, not dots' }
    menu.send(:draw_seasonal_ground, 0..7, 0..7, 0, 0, 50, { month: 'Октябрь' }, 0.8)
    assert leaves.all? { |leaf| WorldsMenu::LEAF_SPRITES.include?(leaf[0]) }
    assert_operator leaves.length, :>, 0
    first = leaves.dup
    leaves.clear
    menu.send(:draw_seasonal_ground, 0..7, 0..7, 0, 0, 50, { month: 'Октябрь' }, 0.8)
    assert_equal first, leaves
    leaves.clear
    menu.send(:draw_seasonal_ground, 0..7, 0..7, 0, 0, 50, { month: 'Декабрь' }, 0.8)
    assert leaves.all? { |leaf| leaf[0] == 'leaf_brown' }
    (WorldsMenu::LEAF_SPRITES + ['leaf_brown']).each do |sprite|
      image = ChunkyPNG::Image.from_file(WorldsMenu::SPRITE_PATHS.fetch(sprite))
      assert image.pixels.any? { |pixel| ChunkyPNG::Color.a(pixel).positive? }
      assert image.pixels.any? { |pixel| ChunkyPNG::Color.a(pixel).zero? }
    end
  end

  def test_autumn_leaf_fall_is_anchored_to_visible_trees
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    menu.instance_variable_set(:@game_viewport, [50, 100, 100])
    time = { season: 'Осень', season_fraction: 0.5, part_index: 1, part_fraction: 0,
             absolute_day: (0..100).find { |day| Climate.at({ season: 'Осень', season_fraction: 0.5, absolute_day: day }, 0)[:weather] == :clear } }
    menu.define_singleton_method(:clock_data) { |_| time }
    menu.define_singleton_method(:rectangle) { |*, &_| }
    menu.define_singleton_method(:draw_disk) { |*| flunk 'falling leaves should use sprites' }
    leaves = []
    menu.define_singleton_method(:draw_leaf_sprite) { |*args| leaves << args }
    state = { 'seed' => 0, 'entities' => [
      { 'kind' => 'tree', 'x' => 4, 'y' => 4, 'autumn_color' => 'red' },
      { 'kind' => 'tree', 'x' => 10, 'y' => 7, 'autumn_color' => 'yellow' }
    ] }
    menu.send(:draw_world_lighting, state)
    refute_empty leaves
    assert leaves.all? { |leaf| WorldsMenu::LEAF_SPRITES.include?(leaf[0]) && leaf[5].positive? }
    [[100 + 4.5 * 50, 100 + 3.75 * 50], [100 + 10.5 * 50, 100 + 6.75 * 50]].each do |cx, cy|
      nearby = leaves.select do |_, x, y, w, h, _|
        ((x + w / 2) - cx).abs <= 50 * 2 && ((y + h / 2) - cy).abs <= 50 * 2
      end
      refute_empty nearby, "у дерева (#{cx}, #{cy}) должны быть свои падающие листья"
    end

    # При сдвиге камеры (игрок идёт) листья сдвигаются вместе с деревом, а не летят за экраном.
    climate = Climate.at(time, 0)
    fixed = menu.send(:falling_leaf_sprites, state, climate, 1.234, 1.0)
    refute_empty fixed
    menu.instance_variable_set(:@game_viewport, [50, 140, 80])
    shifted = menu.send(:falling_leaf_sprites, state, climate, 1.234, 1.0)
    assert_equal fixed.length, shifted.length
    fixed.zip(shifted).each do |before_leaf, after_leaf|
      assert_equal before_leaf[0], after_leaf[0]
      assert_in_delta before_leaf[1] + 40, after_leaf[1], 0.001
      assert_in_delta before_leaf[2] - 20, after_leaf[2], 0.001
    end
  end

  def test_rain_particles_are_dense_varied_and_scale_with_setting
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    rects = []
    menu.define_singleton_method(:fill_rectangle) do |x, y, width, height, shade, alpha|
      rects << [x, y, width, height, shade, alpha]
    end
    menu.send(:draw_weather_particles, :rain, 1.0, 1.0)
    assert_operator rects.length, :>=, 300
    assert_operator rects.map { |r| r[0].round }.uniq.length, :>, 80
    assert_operator rects.map { |r| r[3].round(1) }.uniq.length, :>, 8
    assert_operator rects.map { |r| r[2].round(2) }.uniq.length, :>, 5
    assert_equal 3, rects.map { |r| r[5] }.uniq.length
    assert_operator rects.map { |r| r[4] }.uniq.length, :>=, 2
    assert rects.all? { |r| r[2].between?(0.7, 2.0) && r[3].between?(2.0, 26.0) }

    reduced = []
    menu.define_singleton_method(:fill_rectangle) do |x, y, width, height, shade, alpha|
      reduced << [x, y, width, height, shade, alpha]
    end
    menu.send(:draw_weather_particles, :rain, 1.0, 0.3)
    assert_operator reduced.length, :>=, 40
    assert_operator reduced.length, :<, rects.length
  end

  def test_snow_particles_are_dense_varied_and_drawn_through_lighting
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    disks = []
    menu.define_singleton_method(:draw_disk) do |x, y, radius, shade, alpha = 1.0|
      disks << [x, y, radius, shade, alpha]
    end
    menu.send(:draw_weather_particles, :snow, 2.5, 1.0)
    assert_operator disks.length, :>=, 130
    assert_operator disks.map { |d| d[2].round(2) }.uniq.length, :>, 8
    assert_operator disks.map { |d| d[4].round(2) }.uniq.length, :>=, 4
    assert_operator disks.map { |d| d[0].round }.uniq.length, :>, 60
    assert disks.all? { |d| d[2].between?(0.8, 3.2) && d[0].between?(-25, 825) && d[1].between?(-25, 625) }
    assert disks.any? { |d| d[3] == [255, 255, 255] }, 'у крупных снежинок должно быть светлое ядро'

    clock = WorldClock.new('season' => 'Зима', 'month' => 'Январь')
    time = clock.at(clock.initial_seconds)
    climate = Climate.at(time, 0)
    assert_equal :snow, climate[:weather]
    menu.define_singleton_method(:clock_data) { |_| time }
    menu.define_singleton_method(:fill_rectangle) { |*args| }
    menu.define_singleton_method(:rectangle) { |*, &_| }
    lighting_disks = []
    menu.define_singleton_method(:draw_disk) do |x, y, radius, shade, alpha = 1.0|
      lighting_disks << [x, y, radius, shade, alpha]
    end
    menu.send(:draw_world_lighting, { 'seed' => 0, 'fires' => [] })
    assert_operator lighting_disks.length, :>=, 130

    small = []
    menu.define_singleton_method(:draw_disk) { |x, y, radius, shade, alpha = 1.0| small << [x, y, radius, shade, alpha] }
    menu.send(:draw_weather_particles, :snow, 2.5, 0.3)
    assert_operator small.length, :>=, 12
    assert_operator small.length, :<, disks.length
  end

  def test_snow_layer_is_cached_per_state_and_viewport
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    time = { season: 'Зима', season_fraction: 0.4, month: 'Январь' }
    state = { 'seed' => 0, 'world_seconds' => 100, 'snow' => { 'depth' => 1.0 },
              'snow_tracks' => [] }
    ops = menu.send(:cached_snow_ops, state, time, 50, 0, 0, 0, 5, 0, 5)
    assert_same ops, menu.send(:cached_snow_ops, state, time, 50, 0, 0, 0, 5, 0, 5)

    state['snow'] = { 'depth' => 0.45 }
    melted = menu.send(:cached_snow_ops, state, time, 50, 0, 0, 0, 5, 0, 5)
    refute_same ops, melted
    assert_operator melted.length, :<, ops.length

    menu.instance_variable_set(:@gpu_uvs, { '__disk' => [0.0, 0.0, 1.0, 1.0] })
    layer = []
    menu.send(:draw_snow_model_gpu, layer, state, time, 50, 0, 0, 0, 5, 0, 5)
    cached = menu.instance_variable_get(:@snow_layer_cache)
    again = []
    menu.send(:draw_snow_model_gpu, again, state, time, 50, 0, 0, 0, 5, 0, 5)
    assert_same cached[2], menu.instance_variable_get(:@snow_layer_cache)[2]
    assert_equal layer, again
  end

  def test_foliage_fades_gradually_in_october_and_returns_in_april
    menu = WorldsMenu.new
    uvs = %w[tree tree_bare tree_spring tree_autumn_yellow].to_h { |name| [name, [0.0, 0.0, 1.0, 1.0]] }
    menu.instance_variable_set(:@gpu_uvs, uvs)
    foliage = lambda do |season, fraction|
      list = []
      menu.send(:gpu_draw_seasonal_tree, list, 0, 0, 50, { season: season, season_fraction: fraction }, 'yellow')
      opacities = list.each_slice(WorldsMenu::GPU_INSTANCE_FLOATS).map { |entry| entry[11] }
      [opacities.length - 1, opacities.drop(1).sum]
    end
    early = foliage.call('Осень', 1.05 / 3)
    middle = foliage.call('Осень', 1.5 / 3)
    late = foliage.call('Осень', 1.95 / 3)
    assert_operator early.first, :>, 1, 'в начале октября есть и зелёная, и осенняя листва'
    assert_operator early.last, :>, middle.last
    assert_operator middle.last, :>, late.last
    assert_operator late.last, :>, 0, 'в конце октября листва должна быть ещё полупрозрачной, а не исчезать рывком'

    april = foliage.call('Весна', 1.2 / 3)
    april_middle = foliage.call('Весна', 1.5 / 3)
    may = foliage.call('Весна', 2.5 / 3)
    assert_operator april.last, :>, 0
    assert_operator april_middle.last, :>, april.last
    assert_operator may.last, :>, april_middle.last
  end

  def test_campfire_light_is_absence_of_darkness_with_soft_falloff
    skip 'native Cairo is unavailable' unless Platform.native_cairo?

    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 200)
    menu.instance_variable_set(:@height, 200)
    menu.instance_variable_set(:@game_viewport, [10, 0, 0])
    time = { season: 'Осень', season_fraction: 0.5, part_index: 3, part_fraction: 0,
             absolute_day: (0..100).find do |day|
               Climate.at({ season: 'Осень', season_fraction: 0.5, absolute_day: day }, 0)[:weather] == :clear
             end }
    menu.define_singleton_method(:clock_data) { |_| time }
    state = { 'seed' => 0, 'fires' => [{ 'x' => 9, 'y' => 10, 'lit' => true }] }
    lights = menu.send(:campfire_lights, state)
    assert_equal 1, lights.length
    cx, cy, radius = lights.first
    # Радиус света в два раза больше прежнего (tile * 5.2) — несколько тайлов вокруг костра.
    assert_in_delta 104.0, radius, 5.0

    CairoDraw.with_offscreen_surface(200, 200) do |context|
      menu.instance_variable_set(:@draw_context, context)
      CairoDraw.rectangle(context, 0, 0, 200, 200, { r: 255, g: 255, b: 255, a: 1.0 })
      menu.send(:draw_night_darkness, state, 0.96)
      pixels = CairoDraw.pixels(context, 200, 200)
      red = ->(x, y) { pixels[y * 200 + x][2] }
      near = red.call(cx.round, cy.round)
      edge = red.call((cx + radius * 0.5).round, cy.round)
      far_ring = red.call((cx + radius * 0.85).round, cy.round)
      corner = red.call(5, 5)
      assert_operator near, :>, 245, 'у костра темнота должна исчезать полностью'
      assert_operator edge, :<, near
      assert_operator edge, :>, far_ring
      assert_operator far_ring, :>, corner
      assert_operator corner, :<, 40, 'за пределами радиуса должно оставаться темно'
      assert_in_delta 128, edge, 30, 'середина радиуса должна быть освещена наполовину'
      # Свет — это отсутствие темноты, а не оранжевое пятно поверх сцены.
      center_pixel = pixels[cy.round * 200 + cx.round]
      assert_operator (center_pixel[0] - center_pixel[2]).abs, :<, 6
    end
  end

  def test_gpu_weather_particles_and_leaves_use_instances_instead_of_cairo
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    menu.instance_variable_set(:@particles, 'Все')
    menu.instance_variable_set(:@gpu_uvs, { '__disk' => [0.0, 0.0, 1.0, 1.0] })
    menu.define_singleton_method(:draw_disk) { |*| flunk 'частицы должны идти GPU-инстансами' }
    menu.define_singleton_method(:draw_leaf_sprite) { |*| flunk 'листва должна идти GPU-инстансами' }

    snow = []
    menu.send(:gpu_emit_weather_particles, snow, :snow, 1.0, 1.0)
    snow_entries = snow.each_slice(WorldsMenu::GPU_INSTANCE_FLOATS).to_a
    assert_operator snow_entries.length, :>=, 130
    assert snow_entries.all? { |entry| entry[4].zero? && entry[5].zero? && entry[6] == 1.0 }
    assert snow_entries.any? { |entry| entry[9] > 0.9 && entry[10] > 0.9 }, 'у снежинок есть светлые ядра'

    rain = []
    menu.send(:gpu_emit_weather_particles, rain, :rain, 1.0, 1.0)
    assert_operator rain.length / WorldsMenu::GPU_INSTANCE_FLOATS, :>=, 300
    clear = []
    menu.send(:gpu_emit_weather_particles, clear, :clear, 1.0, 1.0)
    assert_empty clear
  end

  def test_draw_world_lighting_draws_nothing_in_cairo_when_gpu_scene_rendered
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    menu.instance_variable_set(:@game_viewport, [50, 0, 0])
    time = { season: 'Зима', season_fraction: 1.05 / 3, month: 'Январь', absolute_day: 100,
             part: 'Ночь', part_index: 3, part_fraction: 0.2 }
    menu.define_singleton_method(:clock_data) { |_| time }
    menu.define_singleton_method(:fill_rectangle) { |*| flunk 'темнота уже в шейдере' }
    menu.define_singleton_method(:draw_disk) { |*| flunk 'частицы уже в GPU-инстансах' }
    menu.define_singleton_method(:draw_leaf_sprite) { |*| flunk 'листва уже в GPU-инстансах' }
    menu.define_singleton_method(:rectangle) { |*, &_| flunk 'Cairo-рисование не нужно' }
    state = { 'seed' => 0, 'fires' => [{ 'x' => 4, 'y' => 3, 'lit' => true }] }
    assert_nil menu.send(:draw_world_lighting, state, gpu_scene: true)
  end

  def test_prepare_gpu_scene_lighting_emits_particles_leaves_and_night_parameters
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    menu.instance_variable_set(:@game_viewport, [50, 0, 0])
    menu.instance_variable_set(:@particles, 'Все')
    uvs = %w[__disk leaf_gold leaf_red leaf_yellow].to_h { |name| [name, [0.0, 0.0, 1.0, 1.0]] }
    menu.instance_variable_set(:@gpu_uvs, uvs)
    menu.define_singleton_method(:draw_disk) { |*| flunk 'частицы должны идти GPU-инстансами' }
    menu.define_singleton_method(:draw_leaf_sprite) { |*| flunk 'листва должна идти GPU-инстансами' }
    night = { season: 'Зима', season_fraction: 1.05 / 3, month: 'Январь', absolute_day: 100,
              part: 'Ночь', part_index: 3, part_fraction: 0.2 }
    state = { 'seed' => 0, 'fires' => [{ 'x' => 4, 'y' => 3, 'lit' => true }] }
    captured = []
    capture = ->(*args) { captured << args; true }
    SurviveEngine.stub(:renderer_set_night, capture) do
      list = []
      menu.send(:prepare_gpu_scene_lighting, list, state, night)
      assert_equal 1, captured.length
      red, green, blue, darkness, lights = captured.first
      assert_in_delta 3 / 255.0, red, 1e-6
      assert_in_delta 6 / 255.0, green, 1e-6
      assert_in_delta 14 / 255.0, blue, 1e-6
      assert_in_delta menu.send(:night_darkness, night), darkness, 1e-6
      assert_operator darkness, :>, 0.5
      assert_equal 3, lights.length
      assert_in_delta 4 * 50 + 25, lights[0], 0.001
      assert_in_delta 3 * 50 + 25, lights[1], 0.001
      assert_in_delta 50 * WorldsMenu::CAMPFIRE_LIGHT_RADIUS, lights[2], 50 * 0.5
      assert_operator list.length, :>=, 130 * WorldsMenu::GPU_INSTANCE_FLOATS
      assert_equal 0, list.length % WorldsMenu::GPU_INSTANCE_FLOATS

      captured.clear
      day = (0..100).find do |value|
        Climate.at({ season: 'Осень', season_fraction: 1.5 / 3, absolute_day: value }, 0)[:weather] == :clear
      end
      autumn = { season: 'Осень', season_fraction: 1.5 / 3, month: 'Октябрь', absolute_day: day,
                 part: 'День', part_index: 1, part_fraction: 0.0 }
      leaves = []
      autumn_state = { 'seed' => 0, 'fires' => [], 'entities' => [
        { 'kind' => 'tree', 'x' => 4, 'y' => 4, 'autumn_color' => 'red' },
        { 'kind' => 'tree', 'x' => 6, 'y' => 5, 'autumn_color' => 'orange' },
        { 'kind' => 'tree', 'x' => 8, 'y' => 3, 'autumn_color' => 'yellow' }
      ] }
      menu.send(:prepare_gpu_scene_lighting, leaves, autumn_state, autumn)
      assert_equal 0.0, captured.first[3]
      assert_empty captured.first[4]
      assert_operator leaves.length, :>=, 2 * WorldsMenu::GPU_INSTANCE_FLOATS
      assert_equal 0, leaves.length % WorldsMenu::GPU_INSTANCE_FLOATS
      assert_operator leaves.length, :<=, 6 * WorldsMenu::GPU_INSTANCE_FLOATS
    end
  end

  def test_batched_cairo_weather_particles_draw_without_errors
    skip 'native Cairo is unavailable' unless Platform.native_cairo?

    menu = WorldsMenu.new
    CairoDraw.with_offscreen_surface(400, 300) do |context|
      menu.instance_variable_set(:@draw_context, context)
      menu.instance_variable_set(:@width, 400)
      menu.instance_variable_set(:@height, 300)
      calls = []
      CairoDraw.stub(:circles, ->(*args) { calls << args }) do
        menu.send(:draw_weather_particles, :snow, 0.0, 1.0)
      end
      assert_operator calls.length, :>=, 2
      assert calls.all? { |args| args[1].is_a?(Array) && !args[1].empty? }
      menu.send(:draw_weather_particles, :snow, 0.0, 1.0)
      menu.send(:draw_weather_particles, :rain, 0.0, 1.0)
    end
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

  def test_clocks_are_below_the_fps_counter
    fps_bottom = WorldsMenu::FPS_COUNTER_Y + WorldsMenu::FPS_COUNTER_SIZE + 3
    assert_operator WorldsMenu::CLOCK_DAY_CENTER[1] - 35, :>=, fps_bottom, 'циферблат не под FPS'
    assert_operator WorldsMenu::CLOCK_YEAR_CENTER[1] - 35, :>=, fps_bottom, 'циферблат не под FPS'
    assert_operator WorldsMenu::CLOCK_LABEL_Y, :>, WorldsMenu::CLOCK_DAY_CENTER[1] + 35, 'подписи под часами'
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
      # ChunkyPNG#flip_vertically реверсирует строки — это зеркало слева-направо.
      assert_equal frames.fetch('walk1').flip_vertically.pixels, left.pixels
      refute_equal frames.fetch('walk1').flip_horizontally.pixels, left.pixels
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
