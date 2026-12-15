# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'chunky_png'
require_relative '../lib/survive_engine'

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
  def test_occlusion_matches_actual_cairo_pixels
    skip 'Cairo renderer is Linux-specific' unless RUBY_PLATFORM.include?('linux')

    Dir.mktmpdir do |dir|
      front_path = File.join(dir, 'front.png')
      target_path = File.join(dir, 'target.png')
      ChunkyPNG::Image.new(100, 100, ChunkyPNG::Color.rgba(25, 100, 50, 255)).save(front_path)
      ChunkyPNG::Image.new(16, 16, ChunkyPNG::Color.rgba(230, 25, 10, 255)).save(target_path)
      target = GroundTexture.new(target_path)
      front = GroundTexture.new(front_path)
      positions = [40.3, 40.4, 10, 10, 40.3, 40.4, 10, 10, 1, 0,
                   10.1, 10.2, 80, 80, 10.1, 10.2, 80, 80, 1, 0]
      visible = SurviveEngine.unoccluded_indices(100, 100, positions, [target_path, front_path])
      assert_equal [1], visible
      pixels = [false, true].map do |use_culling|
        surface = CairoTextureTest.cairo_image_surface_create(0, 100, 100)
        context = CairoTextureTest.cairo_create(surface)
        begin
          ui_context = Fiddle::Pointer.malloc(Fiddle::SIZEOF_VOIDP)
          ui_context[0, Fiddle::SIZEOF_VOIDP] = [context.to_i].pack('J')
          CairoTextureTest.cairo_set_source_rgb(context, 1, 0, 1)
          CairoTextureTest.cairo_paint(context)
          target.draw_object(ui_context, 40.3, 40.4, 10, 10) unless use_culling && !visible.include?(0)
          front.draw_object(ui_context, 10.1, 10.2, 80, 80)
          path = File.join(dir, "result-#{use_culling}.png")
          assert_equal 0, CairoTextureTest.cairo_surface_write_to_png(surface, path)
          ChunkyPNG::Image.from_file(path).pixels
        ensure
          CairoTextureTest.cairo_destroy(context)
          CairoTextureTest.cairo_surface_destroy(surface)
        end
      end
      assert_equal pixels[0], pixels[1]
    end
  end

  def test_real_sprites_remain_pixel_identical_when_hidden_at_viewport_edge
    skip 'Cairo renderer is Linux-specific' unless RUBY_PLATFORM.include?('linux')

    back_path = File.expand_path('../assets/sprites/campfire.png', __dir__)
    front_path = File.expand_path('../assets/sprites/tree.png', __dir__)
    back_rect = [-50.62358011946728, 53.234345540099284, 60, 52.5]
    front_rect = [-28.044712779528204, 50.7688846364191, 70, 85]
    geometry = back_rect + back_rect + [1, 0] + front_rect + front_rect + [1, 0]
    assert_equal [1], SurviveEngine.unoccluded_indices(100, 100, geometry, [back_path, front_path])
    back = GroundTexture.new(back_path)
    front = GroundTexture.new(front_path)
    Dir.mktmpdir do |dir|
      images = [:back_only, :both, :culled].map do |mode|
        surface = CairoTextureTest.cairo_image_surface_create(0, 100, 100)
        context = CairoTextureTest.cairo_create(surface)
        begin
          ui_context = Fiddle::Pointer.malloc(Fiddle::SIZEOF_VOIDP)
          ui_context[0, Fiddle::SIZEOF_VOIDP] = [context.to_i].pack('J')
          back.draw_object(ui_context, *back_rect) unless mode == :culled
          front.draw_object(ui_context, *front_rect) unless mode == :back_only
          path = File.join(dir, "#{mode}.png")
          assert_equal 0, CairoTextureTest.cairo_surface_write_to_png(surface, path)
          ChunkyPNG::Image.from_file(path).pixels
        ensure
          CairoTextureTest.cairo_destroy(context)
          CairoTextureTest.cairo_surface_destroy(surface)
        end
      end
      assert images[0].any? { |pixel| ChunkyPNG::Color.a(pixel).positive? }
      assert_equal images[1], images[2]
    end
  end

  def test_leaf_rotation_keeps_position_and_changes_pixels
    skip 'Cairo renderer is Linux-specific' unless RUBY_PLATFORM.include?('linux')

    texture = GroundTexture.new(File.expand_path('../assets/sprites/leaf_gold.png', __dir__))
    surface = CairoTextureTest.cairo_image_surface_create(0, 100, 100)
    context = CairoTextureTest.cairo_create(surface)
    ui_context = Fiddle::Pointer.malloc(Fiddle::SIZEOF_VOIDP)
    ui_context[0, Fiddle::SIZEOF_VOIDP] = [context.to_i].pack('J')
    images = []
    Dir.mktmpdir do |dir|
      [0, Math::PI / 2].each_with_index do |rotation, index|
        CairoTextureTest.cairo_set_source_rgb(context, 1, 0, 1)
        CairoTextureTest.cairo_paint(context)
        texture.draw_object(ui_context, 30, 30, 40, 40, rotation: rotation)
        path = File.join(dir, "#{index}.png")
        assert_equal 0, CairoTextureTest.cairo_surface_write_to_png(surface, path)
        images << ChunkyPNG::Image.from_file(path)
      end
    end
    refute_equal images[0].pixels, images[1].pixels
    images.each do |image|
      assert_equal ChunkyPNG::Color.rgb(255, 0, 255), image[0, 0]
      refute_equal ChunkyPNG::Color.rgb(255, 0, 255), image[50, 50]
    end
  ensure
    CairoTextureTest.cairo_destroy(context) if context
    CairoTextureTest.cairo_surface_destroy(surface) if surface
  end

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
