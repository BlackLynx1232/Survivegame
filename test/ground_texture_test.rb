# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'chunky_png'

if RUBY_PLATFORM.include?('linux')
  require 'fiddle/import'
  require_relative '../lib/ground_texture'

  module CairoTextureTest
    extend Fiddle::Importer
    dlload 'libcairo.so.2'
    extern 'void* cairo_image_surface_create(int, int, int)'
    extern 'void* cairo_create(void*)'
    extern 'void cairo_destroy(void*)'
    extern 'void cairo_surface_destroy(void*)'
    extern 'void cairo_set_source_rgb(void*, double, double, double)'
    extern 'void cairo_paint(void*)'
    extern 'int cairo_surface_write_to_png(void*, const char*)'
  end
end

class GroundTextureTest < Minitest::Test
  def test_scaled_sprite_preserves_transparency_and_bounds_cache
    skip 'Cairo renderer is Linux-specific' unless RUBY_PLATFORM.include?('linux')

    image = File.expand_path('../assets/sprites/player.png', __dir__)
    texture = GroundTexture.new(image)
    surface = CairoTextureTest.cairo_image_surface_create(0, 100, 100)
    context = CairoTextureTest.cairo_create(surface)
    ui_context = Fiddle::Pointer.malloc(Fiddle::SIZEOF_VOIDP)
    ui_context[0, Fiddle::SIZEOF_VOIDP] = [context.to_i].pack('J')
    CairoTextureTest.cairo_set_source_rgb(context, 1, 0, 1)
    CairoTextureTest.cairo_paint(context)
    texture.draw_object(ui_context, 10, 10, 70, 80)

    Dir.mktmpdir do |dir|
      path = File.join(dir, 'result.png')
      assert_equal 0, CairoTextureTest.cairo_surface_write_to_png(surface, path)
      result = ChunkyPNG::Image.from_file(path)
      assert_equal ChunkyPNG::Color.rgb(255, 0, 255), result[10, 10]
      refute_equal ChunkyPNG::Color.rgb(255, 0, 255), result[45, 50]
    end
    texture.draw_object(ui_context, 0, 0, 50, 50)
    texture.draw_object(ui_context, 0, 0, 30, 30)
    assert_equal 2, texture.instance_variable_get(:@scaled_surfaces).length
    texture.draw_object(ui_context, 0, 0, 70, 80)
  ensure
    CairoTextureTest.cairo_destroy(context) if context
    CairoTextureTest.cairo_surface_destroy(surface) if surface
  end
end
