# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require 'glimmer-dsl-libui'
require_relative '../lib/vignette_cache'
require_relative '../lib/worlds_menu'

# Рамки перегрева/замерзания: создаются один раз, сохраняются на диск и
# автоматически загружаются при следующих запусках и новых мирах.
class VignetteCacheTest < Minitest::Test
  HEAT = [246, 93, 29].freeze
  COLD = [171, 222, 247].freeze

  def setup
    @dir = Dir.mktmpdir
    VignetteCache.reset_memory!
    VignetteCache.cache_dir = File.join(@dir, 'vignette')
  end

  def teardown
    VignetteCache.reset_memory!
    VignetteCache.instance_variable_set(:@cache_dir, nil)
    FileUtils.remove_entry(@dir) if @dir && File.directory?(@dir)
  end

  def test_frame_is_created_once_and_loaded_from_disk_after_restart
    created = VignetteCache.frame(200, 120, HEAT, false)
    refute_nil created
    assert_equal :created, created[:source], 'первый раз рамка создаётся'
    path = VignetteCache.frame_file(200, 120, HEAT, false)
    assert File.file?(path), 'рамка сохранена в дисковый кэш'
    assert_same created, VignetteCache.frame(200, 120, HEAT, false), 'в памяти та же рамка'
    stamp = File.mtime(path)

    # Имитация перезапуска игры или нового мира: память пуста, файл на диске.
    VignetteCache.reset_memory!
    loaded = VignetteCache.frame(200, 120, HEAT, false)
    assert_equal :disk, loaded[:source], 'рамка загружена из кэша без пересоздания'
    assert_equal stamp, File.mtime(path), 'файл кэша не переписывался'
  end

  def test_frame_variants_are_cached_separately
    heat = VignetteCache.frame(160, 100, HEAT, false)
    frost = VignetteCache.frame(160, 100, COLD, true)
    wider = VignetteCache.frame(200, 100, HEAT, false)
    assert_equal :created, heat[:source]
    assert_equal :created, frost[:source]
    assert_equal :created, wider[:source]
    assert_equal 3, VignetteCache.memory_keys.uniq.length
    [
      [160, 100, HEAT, false],
      [160, 100, COLD, true],
      [200, 100, HEAT, false]
    ].each do |width, height, color, frost|
      path = VignetteCache.frame_file(width, height, color, frost)
      assert File.file?(path), "ожидался файл кэша #{path}"
      assert_operator File.size(path), :<, width * height * 4, 'рамка сжата на диске'
    end
  end

  def test_corrupt_cache_file_is_rebuilt
    VignetteCache.frame(120, 90, HEAT, false)
    path = VignetteCache.frame_file(120, 90, HEAT, false)
    File.binwrite(path, 'broken-cache')
    VignetteCache.reset_memory!

    rebuilt = VignetteCache.frame(120, 90, HEAT, false)
    assert_equal :created, rebuilt[:source], 'битый файл кэша пересоздаётся'

    VignetteCache.reset_memory!
    assert_equal :disk, VignetteCache.frame(120, 90, HEAT, false)[:source], 'исправленный кэш читается с диска'
  end

  def test_paint_applies_strength_and_only_touches_edges
    skip 'native Cairo is unavailable' unless Platform.native_cairo?

    CairoDraw.with_offscreen_surface(200, 120) do |context|
      CairoDraw.rectangle(context, 0, 0, 200, 120, { r: 255, g: 255, b: 255, a: 1.0 })
      assert VignetteCache.paint(context, 200, 120, HEAT, 0.75, false)
      pixels = CairoDraw.pixels(context, 200, 120)
      center = pixels[60 * 200 + 100]
      edge = pixels[60 * 200 + 2]
      assert_equal [255, 255, 255, 255], center, 'центр экрана не затронут'
      assert_operator edge[0], :<, 240, 'край окрашен в цвет перегрева'

      CairoDraw.rectangle(context, 0, 0, 200, 120, { r: 255, g: 255, b: 255, a: 1.0 })
      VignetteCache.paint(context, 200, 120, HEAT, 0.4, false)
      weak = CairoDraw.pixels(context, 200, 120)[60 * 200 + 2]
      assert_operator weak[0], :>, edge[0], 'меньшая сила эффекта даёт более слабый окрас'
    end
  end

  def test_cache_dir_defaults_under_app_cache
    VignetteCache.instance_variable_set(:@cache_dir, nil)
    assert_equal File.join(Platform.app_cache_dir, 'vignette'), VignetteCache.cache_dir
  end

  def test_scenarios_and_new_world_reuse_cached_frame_from_disk
    skip 'native Cairo is unavailable' unless Platform.native_cairo?

    menu = worlds_menu(30)
    path = VignetteCache.frame_file(200, 120, HEAT, false)
    CairoDraw.with_offscreen_surface(200, 120) do |context|
      menu.instance_variable_set(:@draw_context, context)
      menu.send(:draw_climate_vignette, menu_state(30))
      assert_equal :created, VignetteCache.frame(200, 120, HEAT, false)[:source]
      assert File.file?(path)
      stamp = File.mtime(path)

      # Следующий сценарий (другая сила эффекта) — рамка из памяти.
      CairoDraw.rectangle(context, 0, 0, 200, 120, { r: 255, g: 255, b: 255, a: 1.0 })
      menu.send(:draw_climate_vignette, menu_state(50))
      assert_equal stamp, File.mtime(path)

      # «Новый мир» / перезапуск игры: память пуста, рамка берётся с диска.
      VignetteCache.reset_memory!
      other = worlds_menu(50)
      other.instance_variable_set(:@draw_context, context)
      CairoDraw.rectangle(context, 0, 0, 200, 120, { r: 255, g: 255, b: 255, a: 1.0 })
      other.send(:draw_climate_vignette, menu_state(50))
      assert_equal :disk, VignetteCache.frame(200, 120, HEAT, false)[:source]
      assert_equal stamp, File.mtime(path), 'рамка появилась из кэша без пересоздания'
      pixels = CairoDraw.pixels(context, 200, 120)
      assert_equal [255, 255, 255, 255], pixels[60 * 200 + 100], 'центр не затронут'
      assert_operator pixels[60 * 200 + 2][0], :<, 240, 'рамка отрисована'
    end
  end

  def menu_state(exposure)
    { 'seed' => 0, 'world_seconds' => 240 * 100, 'climate_exposure' => exposure }
  end

  def worlds_menu(exposure)
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 200)
    menu.instance_variable_set(:@height, 120)
    menu.instance_variable_set(:@screen, :game)
    state = menu_state(exposure)
    menu.instance_variable_set(:@game_session,
                               Struct.new(:state, :player_temperature, :clock)
                                 .new(state, 40.0, WorldClock.new({})))
    menu
  end
end
