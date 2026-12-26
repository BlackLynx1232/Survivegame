# frozen_string_literal: true

require 'minitest/autorun'
require 'glimmer-dsl-libui'
require_relative '../lib/survive_engine'

if RUBY_PLATFORM.include?('linux')
  require 'fiddle'
  require 'fiddle/import'
  require_relative '../lib/ground_texture'
  require_relative '../lib/png_emoji_icons'
  require_relative '../lib/sound_player'
  require_relative '../lib/worlds_menu'

  module LeakTestCairo
    extend Fiddle::Importer
    dlload 'libcairo.so.2'
    extern 'void* cairo_image_surface_create(int, int, int)'
    extern 'void* cairo_create(void*)'
    extern 'void cairo_destroy(void*)'
    extern 'void cairo_surface_destroy(void*)'
  end
end

class MemoryLeakTest < Minitest::Test
  SPRITE = File.expand_path('../assets/sprites/player.png', __dir__)
  ICON = File.expand_path('../assets/icons/play.png', __dir__)

  def test_ground_texture_dispose_releases_cairo_resources_once
    skip 'Cairo renderer is Linux-specific' unless RUBY_PLATFORM.include?('linux')

    baseline = GroundTexture.live_count
    texture = GroundTexture.new(SPRITE)
    assert_equal baseline + 1, GroundTexture.live_count
    refute texture.disposed?

    # Создаём масштабированные кэши, чтобы dispose освободил и их.
    surface = LeakTestCairo.cairo_image_surface_create(0, 32, 32)
    context = LeakTestCairo.cairo_create(surface)
    ui_context = Fiddle::Pointer.malloc(Fiddle::SIZEOF_VOIDP)
    ui_context[0, Fiddle::SIZEOF_VOIDP] = [context.to_i].pack('J')
    texture.draw_object(ui_context, 0, 0, 20, 20)
    texture.draw_object(ui_context, 0, 0, 30, 30)
    assert_equal 2, texture.instance_variable_get(:@scaled_surfaces).length

    assert texture.dispose
    assert texture.disposed?
    assert_equal baseline, GroundTexture.live_count
    refute texture.dispose, 'повторный dispose должен быть безопасным no-op'
    assert_equal baseline, GroundTexture.live_count
    # После освобождения рисование не должно обращаться к уничтоженным указателям.
    texture.draw_object(ui_context, 0, 0, 10, 10)
  ensure
    LeakTestCairo.cairo_destroy(context) if context
    LeakTestCairo.cairo_surface_destroy(surface) if surface
  end

  def test_worlds_menu_dispose_game_textures_clears_sprites
    skip 'Cairo renderer is Linux-specific' unless RUBY_PLATFORM.include?('linux')

    baseline = GroundTexture.live_count
    menu = WorldsMenu.allocate
    menu.instance_variable_set(:@game_sprites, {
      'player' => GroundTexture.new(SPRITE),
      'tree' => GroundTexture.new(SPRITE)
    })
    menu.instance_variable_set(:@native_ground, GroundTexture.new(ICON))
    menu.instance_variable_set(:@resource_hit_images, { 'tree' => Object.new })
    assert_equal baseline + 3, GroundTexture.live_count

    assert menu.send(:dispose_game_textures)
    assert_equal baseline, GroundTexture.live_count
    assert_empty menu.instance_variable_get(:@game_sprites)
    assert_nil menu.instance_variable_get(:@native_ground)
    assert_empty menu.instance_variable_get(:@resource_hit_images)
    assert menu.send(:dispose_game_textures)
    assert_equal baseline, GroundTexture.live_count
  end

  def test_png_emoji_icons_reuses_map_surface_and_disposes_it
    skip 'Cairo renderer is Linux-specific' unless RUBY_PLATFORM.include?('linux')

    icons = PngEmojiIcons.new(nil)
    surfaces = Array.new(PngEmojiIcons::MAP_SURFACE_CACHE_LIMIT) { icons.send(:map_surface, SPRITE) }
    assert_equal 1, surfaces.uniq.length
    assert_equal 1, icons.instance_variable_get(:@map_surfaces).length
    assert icons.dispose
    assert_empty icons.instance_variable_get(:@map_surfaces)
    refute icons.dispose
  end

  def test_png_emoji_icons_world_map_cache_is_bounded
    skip 'Cairo renderer is Linux-specific' unless RUBY_PLATFORM.include?('linux')

    icons = PngEmojiIcons.new(nil)
    limit = PngEmojiIcons::MAP_SURFACE_CACHE_LIMIT
    icons.define_singleton_method(:load_surface) do |_path|
      LeakTestCairo.cairo_image_surface_create(0, 2, 2)
    end
    (0...(limit + 2)).each do |index|
      icons.send(:map_surface, "#{SPRITE}##{index}")
    end
    assert_equal limit, icons.instance_variable_get(:@map_surfaces).length
    assert icons.dispose
    assert_empty icons.instance_variable_get(:@map_surfaces)
  end

  def test_spawn_command_reaps_child_processes
    skip 'POSIX process test' unless RUBY_PLATFORM.include?('linux')

    player = SoundPlayer.new
    pid = player.send(:spawn_command, ['/bin/sh', '-c', 'exit 0'], nil)
    skip 'process spawn unavailable' unless pid

    20.times do
      sleep 0.05
      begin
        Process.waitpid(pid, Process::WNOHANG)
      rescue Errno::ECHILD
        break
      end
    end
    assert_raises(Errno::ECHILD) { Process.waitpid(pid, Process::WNOHANG) }
  end
end
