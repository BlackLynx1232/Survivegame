# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/sun_shadow'
require_relative '../lib/worlds_menu'

class SunShadowTest < Minitest::Test
  WEIGHTS = [0.25, 0.25, 0.25, 0.25].freeze
  DAYLIGHT = 0.75

  def time_at(progress, season: 'Лето', extra: {})
    { season: season, day_fraction: DAYLIGHT * progress, part_weights: WEIGHTS }.merge(extra)
  end

  def shadow_instance(menu, progress, extra: {})
    sun = SunShadow.state(time_at(progress, extra: extra))
    list = []
    menu.send(:draw_sprite_shadow, true, list, 100.0, 100.0, 40.0, 60.0, sun)
    list
  end

  def test_no_shadow_without_time_or_at_night
    assert_nil SunShadow.state(nil)
    assert_nil SunShadow.state({})
    assert_nil SunShadow.state(season: 'Лето', day_fraction: 0.80, part_weights: WEIGHTS)
    assert_nil SunShadow.state(season: 'Лето', day_fraction: DAYLIGHT, part_weights: WEIGHTS)
  end

  def test_sun_azimuth_and_shadow_direction_rotate_through_the_day
    morning = SunShadow.state(time_at(0.25))
    noon = SunShadow.state(time_at(0.5))
    evening = SunShadow.state(time_at(0.75))

    assert_in_delta Math::PI * 0.25, morning[:azimuth], 1e-6
    assert_in_delta Math::PI * 0.5, noon[:azimuth], 1e-6
    assert_in_delta Math::PI * 0.75, evening[:azimuth], 1e-6

    assert_operator morning[:shadow_dx], :<, -0.5
    assert_in_delta 0.0, noon[:shadow_dx], 1e-6
    assert_in_delta(-1.0, noon[:shadow_dy], 1e-6)
    assert_operator evening[:shadow_dx], :>, 0.5
  end

  def test_shadow_is_shortest_at_noon_and_longest_toward_horizon
    morning = SunShadow.state(time_at(0.08))
    noon = SunShadow.state(time_at(0.5))
    evening = SunShadow.state(time_at(0.92))

    assert_operator noon[:elevation], :>, morning[:elevation]
    assert_operator noon[:length], :<, morning[:length]
    assert_operator noon[:length], :<, evening[:length]
    assert_operator noon[:alpha], :>, morning[:alpha]
    assert_operator noon[:length], :<=, SunShadow::MAX_LENGTH
    assert_operator morning[:alpha], :>, 0.0
    assert_operator morning[:alpha], :<, 0.32 * SunShadow::OPACITY_SCALE
  end

  def test_shadows_are_sixty_percent_more_invisible
    noon = SunShadow.state(time_at(0.5))
    # Полдень: (0.10 + 0.22 * 1.0) * 0.4 = 0.128 против прежних 0.32.
    assert_in_delta 0.128, noon[:alpha], 1e-6
    assert_in_delta 0.4, SunShadow::OPACITY_SCALE, 1e-9
  end

  def test_shadows_change_gradually_and_continuously
    previous = nil
    101.times do |step|
      state = SunShadow.state(time_at(step / 101.0))
      refute_nil state
      if previous
        assert_operator (state[:shadow_dx] - previous[:shadow_dx]).abs, :<, 0.05
        assert_operator (state[:shadow_dy] - previous[:shadow_dy]).abs, :<, 0.05
        assert_operator (state[:length] - previous[:length]).abs, :<, 0.25
      end
      previous = state
    end
  end

  def test_mid_season_sun_heights
    assert_in_delta 60.0, SunShadow.max_elevation(month: 'Июль'), 1e-6
    assert_in_delta 45.0, SunShadow.max_elevation(month: 'Апрель'), 1e-6
    assert_in_delta 45.0, SunShadow.max_elevation(month: 'Октябрь'), 1e-6
    assert_in_delta 30.0, SunShadow.max_elevation(month: 'Январь'), 1e-6
  end

  def test_symmetric_month_sun_heights
    %w[Май Сентябрь].each { |m| assert_in_delta 52.5, SunShadow.max_elevation(month: m), 1e-6 }
    %w[Март Ноябрь].each { |m| assert_in_delta 37.5, SunShadow.max_elevation(month: m), 1e-6 }
    assert_in_delta SunShadow.max_elevation(month: 'Июнь'), SunShadow.max_elevation(month: 'Август'), 1e-6
    assert_in_delta SunShadow.max_elevation(month: 'Декабрь'), SunShadow.max_elevation(month: 'Февраль'), 1e-6
    assert_in_delta SunShadow.max_elevation(month: 'Май'), SunShadow.max_elevation(month: 'Сентябрь'), 1e-6
    assert_in_delta SunShadow.max_elevation(month: 'Март'), SunShadow.max_elevation(month: 'Ноябрь'), 1e-6
  end

  def test_sun_height_is_continuous_over_the_year_with_july_peak
    peak = 4.5 / 12
    assert_in_delta 60.0, SunShadow.max_elevation(year_fraction: peak), 1e-6
    assert_in_delta 30.0, SunShadow.max_elevation(year_fraction: peak + 0.5), 1e-6
    assert_in_delta 45.0, SunShadow.max_elevation(year_fraction: peak + 0.25), 1e-6
    [0.02, 0.05, 0.1, 0.2].each do |delta|
      assert_in_delta SunShadow.max_elevation(year_fraction: peak + delta),
                      SunShadow.max_elevation(year_fraction: peak - delta), 1e-6
    end
    previous = nil
    (0..120).each do |step|
      value = SunShadow.max_elevation(year_fraction: step / 120.0)
      assert_operator (value - previous).abs, :<, 2.0 if previous
      previous = value
    end
  end

  def test_seasonal_shadow_length_follows_sun_height
    noon = SunShadow.state(time_at(0.5))
    assert_in_delta noon[:max_elevation], noon[:sun_height], 1e-6
    winter = SunShadow.state(time_at(0.5, extra: { month: 'Январь' }))
    summer = SunShadow.state(time_at(0.5, extra: { month: 'Июль' }))
    assert_in_delta 60.0, summer[:max_elevation], 1e-6
    assert_in_delta 30.0, winter[:max_elevation], 1e-6
    assert_operator winter[:length], :>, summer[:length]

    morning_winter = SunShadow.state(time_at(0.15, extra: { month: 'Январь' }))
    assert_operator morning_winter[:length], :>, winter[:length]
  end

  def test_shadow_size_grows_toward_horizon_and_vanishes_at_night
    menu = WorldsMenu.allocate
    menu.instance_variable_set(:@gpu_uvs, { '__disk' => [0.0, 0.0, 0.0, 0.0] })
    dawn = shadow_instance(menu, 0.07)
    noon = shadow_instance(menu, 0.5)
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS, dawn.length
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS, noon.length
    _, _, dawn_w, _dawn_h = dawn.first(4)
    _, _, noon_w, _noon_h = noon.first(4)
    assert_operator dawn_w, :>, noon_w * 1.3, 'у горизонта тень шире и длиннее'

    x, y, width, height, _u0, _v0, _u1, _v1, red, green, blue, alpha, rotation = noon.first(13)
    assert_operator alpha, :>, 0.0
    assert_operator alpha, :<=, 0.128 + 1e-6
    assert_operator red, :<, 0.1
    assert_operator green, :<, 0.1
    assert_operator blue, :<, 0.15
    refute_equal 0.0, rotation
    assert_operator height, :<, width, 'тень плоская (эллипс)'
    # Тень близко к объекту: смещение меньше четверти высоты спрайта в полдень.
    offset = Math.hypot((x + width / 2.0) - (100.0 + 20.0), (y + height / 2.0) - (100.0 + 60.0 * 0.86))
    assert_operator offset, :<, 60.0 * 0.25

    night_sun = SunShadow.state(season: 'Лето', day_fraction: 0.9, part_weights: WEIGHTS)
    assert_nil night_sun
    night_list = []
    menu.send(:draw_sprite_shadow, true, night_list, 100.0, 100.0, 40.0, 60.0, night_sun)
    assert_empty night_list
  end

  def test_overlapping_shadows_are_all_drawn
    menu = WorldsMenu.allocate
    menu.instance_variable_set(:@gpu_uvs, { '__disk' => [0.0, 0.0, 0.0, 0.0] })
    sun = SunShadow.state(time_at(0.5))
    list = []
    assert menu.send(:draw_sprite_shadow, true, list, 100.0, 100.0, 40.0, 60.0, sun)
    # Второй объект рядом: его тень тоже рисуется — иначе часть предметов без тени.
    assert menu.send(:draw_sprite_shadow, true, list, 104.0, 102.0, 40.0, 60.0, sun)
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS * 2, list.length
    assert menu.send(:draw_sprite_shadow, true, list, 500.0, 100.0, 40.0, 60.0, sun)
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS * 3, list.length
  end

  def test_cairo_ellipse_draws_on_offscreen_surface
    skip 'Cairo renderer is Linux-specific' unless RUBY_PLATFORM.include?('linux')

    drawn = false
    CairoDraw.with_offscreen_surface(64, 48) do |ui_context|
      CairoDraw.ellipse(ui_context, 32.0, 24.0, 12.0, 5.0, 0.4, { r: 8, g: 12, b: 22, a: 0.3 })
      drawn = true
    end
    assert drawn
  end

  def time_from_clock(season, month)
    clock = WorldClock.new('season' => season, 'month' => month)
    clock.at(clock.initial_seconds)
  end

  def gpu_shadow_menu(sprites)
    menu = WorldsMenu.allocate
    uvs = { '__disk' => [0.0, 0.0, 1.0, 1.0] }
    sprites.each_with_index { |name, index| uvs[name] = [index * 0.05, 0.0, index * 0.05 + 0.05, 0.1] }
    menu.instance_variable_set(:@gpu_uvs, uvs)
    menu.instance_variable_set(:@sun_shadow, SunShadow.state(time_at(0.5)))
    menu
  end

  def test_mob_shadow_repeats_its_sprite_silhouette
    menu = gpu_shadow_menu(%w[animal_right_idle])
    entity = { 'id' => 3, 'kind' => 'animal', 'sheared' => false, 'grazing' => false, 'x' => 5, 'y' => 5 }
    list = []
    assert menu.send(:draw_entity_shadow, true, list, entity, 100.0, 100.0, 48.0, 1.0, nil)
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS, list.length
    x, y, width, height, u0, v0, u1, v1, red, green, blue, alpha, rotation, shear_x, shear_y, silhouette = list
    assert_equal [0.0, 0.0, 0.05, 0.1], [u0, v0, u1, v1], 'форма тени берётся из спрайта моба'
    assert_equal 1.0, silhouette, 'инстанс помечен как силуэт'
    assert_equal 0.0, rotation, 'силуэт не поворачивается, а сдвигается'
    assert_in_delta 8 / 255.0, red, 1e-3
    assert_in_delta 12 / 255.0, green, 1e-3
    assert_in_delta 22 / 255.0, blue, 1e-3
    assert_operator alpha, :>, 0.0

    sprite_height = 48.0 * 1.05
    assert_in_delta sprite_height * WorldsMenu::SHADOW_FLATTEN, height, 1e-4
    assert_in_delta 100.0 - 48.0 * 0.05 + sprite_height - height, y, 1e-4, 'низ тени на основании моба'
    assert_operator shear_y, :<, -1.0, 'в полдень тень уходит на север'
    assert_in_delta 0.0, shear_x, 1e-4
    assert_operator x, :>, 0.0
  end

  def test_entity_shadow_shear_follows_the_sun
    entity = { 'kind' => 'stone', 'x' => 5, 'y' => 5 }
    menu = gpu_shadow_menu(%w[stone])
    list = []
    menu.send(:draw_entity_shadow, true, list, entity, 100.0, 100.0, 48.0, 0.0, nil)
    noon_shear = Math.hypot(list[13], list[14])

    morning = gpu_shadow_menu(%w[stone])
    morning.instance_variable_set(:@sun_shadow, SunShadow.state(time_at(0.1)))
    morning_list = []
    morning.send(:draw_entity_shadow, true, morning_list, entity, 100.0, 100.0, 48.0, 0.0, nil)
    assert_operator morning_list[13], :<, 0.0, 'утром тень уходит на запад'
    assert_operator Math.hypot(morning_list[13], morning_list[14]), :>, noon_shear, 'у горизонта тень длиннее'

    evening = gpu_shadow_menu(%w[stone])
    evening.instance_variable_set(:@sun_shadow, SunShadow.state(time_at(0.9)))
    evening_list = []
    evening.send(:draw_entity_shadow, true, evening_list, entity, 100.0, 100.0, 48.0, 0.0, nil)
    assert_operator evening_list[13], :>, 0.0, 'вечером тень уходит на восток'
  end

  def test_tree_shadow_copies_trunk_and_foliage_layers
    entity = { 'kind' => 'tree', 'autumn_color' => 'yellow', 'x' => 5, 'y' => 5 }
    menu = gpu_shadow_menu(%w[tree_bare tree tree_autumn_yellow tree_spring])
    uvs = menu.instance_variable_get(:@gpu_uvs)
    list = []
    assert menu.send(:draw_entity_shadow, true, list, entity, 100.0, 100.0, 48.0, 1.0, time_from_clock('Лето', 'Июль'))
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS * 2, list.length, 'ствол и крона дают две тени'
    assert_equal uvs['tree_bare'], list[4, 4], 'первая тень — ствол'
    assert_equal uvs['tree'], list[WorldsMenu::GPU_INSTANCE_FLOATS + 4, 4], 'вторая тень — крона'
    assert_equal 1.0, list[15]
    assert_equal 1.0, list[WorldsMenu::GPU_INSTANCE_FLOATS + 15]

    winter = gpu_shadow_menu(%w[tree_bare tree tree_autumn_yellow tree_spring])
    winter_list = []
    assert winter.send(:draw_entity_shadow, true, winter_list, entity, 100.0, 100.0, 48.0, 1.0, time_from_clock('Зима', 'Январь'))
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS, winter_list.length, 'зимой у дерева только ствол'
    assert_equal uvs['tree_bare'], winter_list[4, 4]
  end

  def test_player_shadow_uses_current_player_sprite
    menu = gpu_shadow_menu(%w[player_down_idle player_dead])
    menu.instance_variable_set(:@game_session, Struct.new(:state).new({ 'health' => 5 }))
    entity = { 'kind' => 'player', 'x' => 5, 'y' => 5 }
    list = []
    assert menu.send(:draw_entity_shadow, true, list, entity, 100.0, 100.0, 48.0, 0.0, nil)
    assert_equal [0.0, 0.0, 0.05, 0.1], list[4, 4], 'тень игрока — его собственный спрайт'
  end

  def test_overlapping_entity_shadows_are_all_drawn
    menu = gpu_shadow_menu(%w[stone])
    entity = { 'kind' => 'stone', 'x' => 5, 'y' => 5 }
    list = []
    assert menu.send(:draw_entity_shadow, true, list, entity, 100.0, 100.0, 48.0, 0.0, nil)
    assert menu.send(:draw_entity_shadow, true, list, entity, 102.0, 101.0, 48.0, 0.0, nil)
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS * 2, list.length, 'обе перекрывающиеся тени нарисованы'
    assert menu.send(:draw_entity_shadow, true, list, entity, 600.0, 100.0, 48.0, 0.0, nil)
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS * 3, list.length
  end

  def test_dense_forest_draws_shadow_for_every_tree
    menu = gpu_shadow_menu(%w[tree_bare tree])
    entities = Array.new(5) { |index| { 'kind' => 'tree', 'autumn_color' => 'yellow', 'x' => 100 + index, 'y' => 100 } }
    list = []
    entities.each_with_index do |entity, index|
      assert menu.send(:draw_entity_shadow, true, list, entity, 100.0 + index * 48.0, 100.0, 48.0, 0.0, time_from_clock('Лето', 'Июль')),
             "у дерева #{index} должна быть тень"
    end
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS * 2 * entities.length, list.length
  end

  def test_drop_shadow_uses_item_sprite
    menu = gpu_shadow_menu(%w[wood])
    drop = { 'x' => 2.0, 'y' => 3.0, 'items' => { 'wood' => 1 } }
    list = []
    assert menu.send(:draw_drop_shadow, true, list, drop, 48.0, 0.0, 0.0)
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS, list.length
    assert_equal [0.0, 0.0, 0.05, 0.1], list[4, 4], 'тень дропа берёт спрайт предмета'
    assert_equal 1.0, list[15], 'инстанс помечен как силуэт'
    assert_equal 0.0, list[12]
    night = gpu_shadow_menu(%w[wood])
    night.instance_variable_set(:@sun_shadow, nil)
    night_list = []
    refute night.send(:draw_drop_shadow, true, night_list, drop, 48.0, 0.0, 0.0)
    assert_empty night_list
  end

  def test_glimmer_shadow_sprite_uses_sprite_alpha_and_flattening
    Dir.mktmpdir do |dir|
      menu = WorldsMenu.allocate
      menu.instance_variable_set(:@shadow_sprite_cache_dir, File.join(dir, 'shadow-sprites'))
      path = menu.send(:shadow_sprite_file, 'player')
      assert path && File.file?(path), 'PNG-силуэт должен создаваться'
      source = ChunkyPNG::Image.from_file(WorldsMenu::SPRITE_PATHS.fetch('player'))
      shadow = ChunkyPNG::Image.from_file(path)
      assert_equal source.width, shadow.width
      assert_equal [(source.height * WorldsMenu::SHADOW_FLATTEN).round, 1].max, shadow.height
      transparent = 0
      colored = 0
      shadow.height.times do |y|
        shadow.width.times do |x|
          pixel = shadow[x, y]
          alpha = ChunkyPNG::Color.a(pixel)
          if alpha.zero?
            transparent += 1
          else
            colored += 1
            assert_equal [8, 12, 22], [ChunkyPNG::Color.r(pixel), ChunkyPNG::Color.g(pixel), ChunkyPNG::Color.b(pixel)]
            assert_operator alpha, :<=, (255 * WorldsMenu::SHADOW_SPRITE_OPACITY).round
          end
        end
      end
      assert_operator colored, :>, 100, 'силуэт должен быть виден'
      assert_operator transparent, :>, 0, 'углы спрайта прозрачны — это силуэт, а не прямоугольник'
      assert_equal path, menu.send(:shadow_sprite_file, 'player'), 'файл кэшируется и переиспользуется'
    end
  end

  def test_shaders_support_silhouette_color_and_shear
    root = File.expand_path('..', __dir__)
    vert = File.read(File.join(root, 'rust_engine', 'shaders', 'quad.vert.wgsl'), encoding: 'UTF-8')
    frag = File.read(File.join(root, 'rust_engine', 'shaders', 'quad.frag.wgsl'), encoding: 'UTF-8')
    assert_includes vert, '@location(4) shadow: vec3<f32>'
    assert_includes vert, 'shadow.x * lift'
    assert_includes frag, 'in.silhouette > 0.5'
    assert_includes frag, 'rgb = in.color.rgb'
  end

  def test_cairo_silhouette_shadow_repeats_sprite_alpha
    skip 'Cairo renderer is Linux-specific' unless RUBY_PLATFORM.include?('linux')
    skip 'Cairo is unavailable' unless Platform.native_cairo? && Platform.cairo_library

    texture = GroundTexture.new(WorldsMenu::SPRITE_PATHS.fetch('player'))
    pixels = nil
    CairoDraw.with_offscreen_surface(96, 96) do |ui_context|
      texture.draw_shadow(ui_context, 16.0, 16.0, 64.0, 64.0,
                          color: [8, 12, 22], opacity: 0.5, flatten: 0.3, shear_x: 12.0, shear_y: 0.0)
      pixels = CairoDraw.pixels(ui_context, 96, 96)
    end
    texture.dispose

    visible = pixels.select { |_b, _g, _r, a| a.positive? }
    assert_operator visible.length, :>, 100, 'тень игрока должна быть видна'
    assert_operator visible.length, :<, 1100, 'тень — силуэт, а не прямоугольник во всю высоту спрайта'
    # Верхняя часть кадра пустая: спрайт сплющен к основанию.
    assert_equal 0, pixels[10 * 96 + 40][3], 'выше сплющенного силуэта тени нет'
    # Самый тёмный канал — синий (цвет тени [8, 12, 22]).
    sample = visible.max_by { |_b, _g, _r, a| a }
    assert_operator sample[0], :>=, sample[2], 'цвет тени синеватый'
  end
end
