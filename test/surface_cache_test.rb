# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/surface_cache'

class SurfaceCacheTest < Minitest::Test
  RED = { r: 255, g: 0, b: 0, a: 1.0 }.freeze

  def setup
    skip 'Cairo is unavailable' unless Platform.native_cairo?

    SurfaceCache.reset!
    CairoDraw.forget_context
  end

  def teardown
    SurfaceCache.reset! if Platform.native_cairo?
  end

  def test_fragment_is_reused_and_painted_pixel_for_pixel_on_a_scaled_context
    CairoDraw.with_offscreen_surface(32, 32) do |context|
      CairoDraw.cairo.cairo_scale(CairoDraw.context_pointer(context), 2.0, 2.0)
      assert_equal 2.0, SurfaceCache.pixel_ratio(context)

      entry = SurfaceCache.render(:square, 4, 4, 2.0) do |target|
        CairoDraw.rectangle(target, 0, 0, 4, 4, RED)
      end
      assert_same entry, SurfaceCache.fetch(:square)

      SurfaceCache.paint(context, entry, 5, 6)
      pixels = CairoDraw.pixels(context, 32, 32)
      red = [0, 0, 255, 255]
      assert_equal red, pixels[12 * 32 + 10]
      assert_equal red, pixels[19 * 32 + 17]
      assert_equal [0, 0, 0, 0], pixels[12 * 32 + 9]
      assert_equal [0, 0, 0, 0], pixels[20 * 32 + 17]
    end
  end

  def test_least_recently_used_fragments_are_evicted
    SurfaceCache::LIMIT.times { |index| SurfaceCache.render(index, 1, 1, 1.0) { |_target| } }
    SurfaceCache.fetch(0)
    SurfaceCache.render(:extra, 1, 1, 1.0) { |_target| }

    assert_equal SurfaceCache::LIMIT, SurfaceCache.size
    assert SurfaceCache.fetch(0), 'недавно использованный фрагмент остаётся'
    assert_nil SurfaceCache.fetch(1)
  end
end
