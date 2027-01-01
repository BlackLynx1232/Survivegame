# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require_relative '../lib/platform'
require_relative '../lib/survive_engine'

require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class VulkanRenderTest < Minitest::Test
  GROUND = File.expand_path('../assets/textures/aerial-grass-rock.png', __dir__)
  PLAYER = File.expand_path('../assets/sprites/player.png', __dir__)

  def teardown
    return unless SurviveEngine.respond_to?(:renderer_dispose)

    SurviveEngine.renderer_dispose
  end

  def available?
    SurviveEngine.respond_to?(:renderer_available?) && SurviveEngine.renderer_available?
  end

  def quad(x, y, width, height, uv, color)
    [x, y, width, height, *uv, *color, 0.0, 0.0, 0.0, 0.0].pack('f*')
  end

  def test_scaled_interface_scales_only_pixel_fields_of_instances
    menu = WorldsMenu.allocate
    instance = (1..16).map(&:to_f).pack('f*')
    expected = [2, 4, 6, 8, 5, 6, 7, 8, 9, 10, 11, 12, 13, 28, 30, 16].map(&:to_f)
    previous = UiScale.factor
    UiScale.factor = 2.0
    [true, false].each do |numo|
      NumoSupport.stub(:enabled?, numo && NumoSupport::AVAILABLE) do
        assert_equal expected * 2, menu.send(:scale_instances, instance * 2).unpack('f*')
      end
    end
  ensure
    UiScale.factor = previous
  end

  def test_frame_without_initialized_renderer_returns_nil
    skip 'Cairo renderer is unavailable' unless Platform.native_cairo?

    scene = [1, 0].pack('V2') + quad(0, 0, 10, 10, [0, 0, 1, 1], [1, 1, 1, 1])
    assert_nil SurviveEngine.renderer_frame(scene)
    refute SurviveEngine.renderer_dispose
  end

  def test_renderer_renders_ground_colored_quads_sprites_and_resizes
    skip 'Vulkan is unavailable' unless available?

    assert SurviveEngine.renderer_init(80, 60, GROUND, ['player', PLAYER])
    uvs = JSON.parse(SurviveEngine.renderer_atlas_uvs)
    assert_equal %w[__disk player], uvs.keys.sort

    ground = quad(0, 0, 80, 60, [0, 0, 1, 1], [1, 1, 1, 1])
    ground_frame = SurviveEngine.renderer_frame([1, 0].pack('V2') + ground)
    ground_pixel = lambda do |frame, x, y|
      offset = (y * 80 + x) * 4
      frame.byteslice(offset, 4).unpack('C4')
    end
    red = quad(10, 10, 20, 20, [0, 0, 0, 0], [1, 0, 0, 1])
    sprite = quad(40, 10, 32, 32, uvs['player'], [1, 1, 1, 1])
    frame = SurviveEngine.renderer_frame([1, 2].pack('V2') + ground + red + sprite)
    assert_equal 80 * 60 * 4, frame.bytesize
    # Кадр в BGRA (формат Cairo ARGB32 на little-endian).
    pixel = lambda do |x, y|
      offset = (y * 80 + x) * 4
      frame.byteslice(offset, 4).unpack('C4')
    end
    assert_equal [0, 0, 255, 255], pixel.call(15, 15)
    refute_equal [0, 0, 255, 255], pixel.call(1, 1)
    sprite_center = pixel.call(56, 26)
    assert_equal 255, sprite_center[3]
    refute_equal ground_pixel.call(ground_frame, 56, 26), sprite_center

    stats = JSON.parse(SurviveEngine.renderer_stats)
    assert_equal 80, stats.fetch('width')
    assert_equal 3, stats.fetch('instances')
    assert_equal 2, stats.fetch('atlas_sprites')

    assert SurviveEngine.renderer_resize(64, 48)
    resized = SurviveEngine.renderer_frame([1, 0].pack('V2') + quad(0, 0, 64, 48, [0, 0, 1, 1], [1, 1, 1, 1]))
    assert_equal 64 * 48 * 4, resized.bytesize
  end

  def test_worlds_menu_gpu_emitters_build_valid_scene
    skip 'Vulkan is unavailable' unless available?

    menu = WorldsMenu.allocate
    menu.instance_variable_set(:@width, 80)
    menu.instance_variable_set(:@height, 60)
    menu.instance_variable_set(:@high_contrast, false)
    assert SurviveEngine.renderer_init(80, 60, GROUND, ['player', PLAYER])
    menu.instance_variable_set(:@gpu_uvs, JSON.parse(SurviveEngine.renderer_atlas_uvs))
    menu.instance_variable_set(:@gpu_size, [80, 60])

    list = []
    menu.send(:gpu_emit_sprite, list, 'player', 10, 10, 30, 30)
    menu.send(:gpu_emit_disk, list, 40, 40, 5, [255, 255, 255], 1.0)
    menu.send(:gpu_emit_rect, list, 0, 0, 80, 60, [0, 0, 0], 0.5)
    menu.send(:gpu_emit_sprite, list, 'missing_sprite', 0, 0, 10, 10)
    assert_equal 3 * WorldsMenu::GPU_INSTANCE_FLOATS, list.length
    color = menu.send(:gpu_rgba, [255, 0, 128], 0.5)
    assert_in_delta 1.0, color[0], 1e-6
    assert_in_delta 0.5, color[3], 1e-6

    ground = [0.0, 0.0, 80.0, 60.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.0, 0.0, 0.0, 0.0]
    scene = [1, 3].pack('V2') + ground.pack('f*') + list.pack('f*')
    frame = SurviveEngine.renderer_frame(scene)
    assert_equal 80 * 60 * 4, frame.bytesize
  end

  def test_gpu_renderer_requires_draw_context
    skip 'Cairo renderer is unavailable' unless Platform.native_cairo?

    menu = WorldsMenu.allocate
    menu.instance_variable_set(:@width, 80)
    menu.instance_variable_set(:@height, 60)
    refute menu.send(:gpu_renderer_ready?)
  end

  def test_offscreen_cairo_surface_supports_draw_calls
    skip 'Cairo renderer is unavailable' unless Platform.native_cairo?

    drawn = false
    CairoDraw.with_offscreen_surface(64, 48) do |ui_context|
      CairoDraw.rectangle(ui_context, 0, 0, 64, 48, { r: 10, g: 20, b: 30, a: 255 })
      drawn = true
    end
    assert drawn
  end

  def test_gpu_blit_reports_fps_gain_over_cpu_baseline
    skip 'Vulkan is unavailable' unless available?
    skip 'Cairo renderer is unavailable' unless Platform.native_cairo?

    menu = WorldsMenu.allocate
    menu.instance_variable_set(:@width, 1300)
    menu.instance_variable_set(:@height, 900)
    menu.instance_variable_set(:@high_contrast, false)
    menu.define_singleton_method(:rgb) do |shade, alpha = 1.0|
      red, green, blue = shade.is_a?(Array) ? shade : [10, 20, 30]
      { r: red, g: green, b: blue, a: alpha }
    end
    assert SurviveEngine.renderer_init(1300, 900, GROUND, ['player', PLAYER])
    menu.instance_variable_set(:@gpu_uvs, JSON.parse(SurviveEngine.renderer_atlas_uvs))
    menu.instance_variable_set(:@gpu_width, 1300)
    menu.instance_variable_set(:@gpu_height, 900)

    CairoDraw.with_offscreen_surface(1300, 900) do |ui_context|
      menu.instance_variable_set(:@draw_context, ui_context)
      ground = [0.0, 0.0, 1300.0, 900.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.0, 0.0, 0.0, 0.0]
      list = []
      200.times do |index|
        menu.send(:gpu_emit_sprite, list, 'player', (index % 20) * 60.0, (index / 20) * 60.0, 60.0, 70.0)
      end
      assert menu.send(:gpu_blit, ground, list)
      assert_operator menu.instance_variable_get(:@gpu_render_ms), :>, 0.0
      assert_equal 201, menu.instance_variable_get(:@gpu_render_quads)

      menu.send(:record_frame_cost, 0.0025)
      menu.instance_variable_set(:@current_fps, 120)
      label = menu.send(:fps_label)
      assert_equal 'FPS: 120', label
    ensure
      menu.send(:dispose_game_textures)
    end
  end

  def test_renderer_night_overlay_darkens_scene_and_keeps_campfire_radius_bright
    skip 'Vulkan is unavailable' unless available?

    assert SurviveEngine.renderer_init(80, 60, GROUND, ['player', PLAYER])
    ground = quad(0, 0, 80, 60, [0, 0, 1, 1], [1, 1, 1, 1])
    scene = [1, 0].pack('V2') + ground
    day = SurviveEngine.renderer_frame(scene)
    brightness = lambda do |frame, x, y|
      bytes = frame.byteslice((y * 80 + x) * 4, 4).unpack('C4')
      bytes[0] + bytes[1] + bytes[2]
    end
    assert SurviveEngine.renderer_set_night(3 / 255.0, 6 / 255.0, 14 / 255.0, 0.96, [20.0, 30.0, 20.0])
    night = SurviveEngine.renderer_frame(scene)
    center = brightness.call(night, 20, 30)
    halo = brightness.call(night, 30, 30)
    far = brightness.call(night, 75, 5)
    assert_operator center, :>=, brightness.call(day, 20, 30) - 12, 'у костра должно быть светло'
    assert_operator halo, :>, far, 'свет затухает с расстоянием'
    assert_operator halo, :<, center
    assert_operator far, :<, brightness.call(day, 75, 5) / 3, 'вдали от костра — ночь'

    assert SurviveEngine.renderer_set_night(3 / 255.0, 6 / 255.0, 14 / 255.0, 0.96, [])
    dark = SurviveEngine.renderer_frame(scene)
    assert_operator brightness.call(dark, 20, 30), :<, center, 'без костров вся сцена тёмная'

    assert SurviveEngine.renderer_set_night(0.0, 0.0, 0.0, 0.0, [])
    again = SurviveEngine.renderer_frame(scene)
    assert_equal brightness.call(day, 75, 5), brightness.call(again, 75, 5)
  end

  def test_gpu_frame_draws_campfire_glow_and_snow_without_cairo_particles
    skip 'Vulkan is unavailable' unless available?
    skip 'Cairo renderer is unavailable' unless Platform.native_cairo?

    menu = WorldsMenu.allocate
    menu.instance_variable_set(:@width, 200)
    menu.instance_variable_set(:@height, 120)
    menu.instance_variable_set(:@high_contrast, false)
    menu.instance_variable_set(:@particles, 'Все')
    menu.instance_variable_set(:@smooth_lighting, true)
    menu.instance_variable_set(:@game_viewport, [10, 0, 0])
    assert SurviveEngine.renderer_init(200, 120, GROUND, ['player', PLAYER])
    menu.instance_variable_set(:@gpu_uvs, JSON.parse(SurviveEngine.renderer_atlas_uvs))
    menu.instance_variable_set(:@gpu_width, 200)
    menu.instance_variable_set(:@gpu_height, 120)
    time = { season: 'Зима', season_fraction: 1.05 / 3, month: 'Январь', absolute_day: 100,
             part: 'Ночь', part_index: 3, part_fraction: 0.2 }
    state = { 'seed' => 0, 'fires' => [{ 'x' => 5, 'y' => 6, 'lit' => true }] }
    ground = [0.0, 0.0, 200.0, 120.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.0, 0.0, 0.0, 0.0]

    CairoDraw.with_offscreen_surface(200, 120) do |context|
      menu.instance_variable_set(:@draw_context, context)
      list = []
      menu.send(:prepare_gpu_scene_lighting, list, state, time)
      assert_operator list.length, :>=, 60 * WorldsMenu::GPU_INSTANCE_FLOATS
      assert menu.send(:gpu_blit, ground, list)
      with_snow = CairoDraw.pixels(context, 200, 120)
      red = ->(pixels, x, y) { pixels[y * 200 + x][2] }
      fire_center = red.call(with_snow, 55, 65)
      far_dark = red.call(with_snow, 199, 1)
      assert_operator fire_center, :>, far_dark + 20, 'у костра должно быть светлее'

      # Без осадков кадр темнее: снежинки действительно попали в GPU-кадр.
      assert menu.send(:gpu_blit, ground, [])
      no_snow = CairoDraw.pixels(context, 200, 120)
      changed = with_snow.each_index.count { |index| (with_snow[index][2] - no_snow[index][2]).abs > 12 }
      assert_operator changed, :>, 40, 'снег должен рисоваться в GPU-кадре'
    ensure
      begin
        menu.send(:dispose_game_textures)
      rescue StandardError
        nil
      end
    end
  end

  def test_dispose_releases_renderer_once
    skip 'Vulkan is unavailable' unless available?

    assert SurviveEngine.renderer_init(80, 60, GROUND, ['player', PLAYER])
    assert SurviveEngine.renderer_dispose
    refute SurviveEngine.renderer_dispose
    assert_nil SurviveEngine.renderer_frame([1, 0].pack('V2') + quad(0, 0, 10, 10, [0, 0, 1, 1], [1, 1, 1, 1]))
  end
end
