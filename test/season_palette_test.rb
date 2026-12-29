# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/season_palette'
require 'chunky_png'

class SeasonPaletteTest < Minitest::Test
  def test_autumn_textures_are_distinct_and_not_patchwork
    colors = %w[yellow orange red].map do |color|
      image = ChunkyPNG::Image.from_file(File.expand_path("../assets/sprites/tree_autumn_#{color}.png", __dir__))
      assert image.pixels.any? { |pixel| ChunkyPNG::Color.a(pixel).positive? }
      assert image.pixels.any? { |pixel| ChunkyPNG::Color.a(pixel).zero? }
      image.pixels
    end
    assert_equal 3, colors.uniq.length
  end

  def test_seasonal_effects_follow_months_and_transition_continuously
    sample = ->(season, fraction) { SeasonPalette.for(season: season, season_fraction: fraction) }
    assert_operator sample.call('Весна', 0)[0], :>, sample.call('Весна', 2.0 / 3)[0]
    assert_operator sample.call('Весна', 2.0 / 3)[3], :>, sample.call('Весна', 0)[3]
    assert_operator sample.call('Лето', 1.0 / 3)[2], :>, sample.call('Лето', 0)[2]
    assert_operator sample.call('Осень', 2.0 / 3)[1], :>, sample.call('Осень', 0)[1]
    assert_equal 0, sample.call('Осень', 0)[0]
    assert_operator sample.call('Зима', 0)[0], :>, 0.4
    assert_operator sample.call('Зима', 2.0 / 3)[0], :>, 0.7
    %w[Весна Лето Осень Зима].each_with_index do |season, index|
      following = %w[Весна Лето Осень Зима][(index + 1) % 4]
      sample.call(season, 0.99999).zip(sample.call(following, 0)) do |a, b|
        assert_in_delta a, b, 0.0001
      end

      def test_seasonal_tree_layers_contain_visible_pixels
        %w[autumn winter spring].each do |season|
          image = ChunkyPNG::Image.from_file(File.expand_path("../assets/sprites/tree_#{season}.png", __dir__))
          assert image.pixels.any? { |pixel| ChunkyPNG::Color.a(pixel).positive? }
          assert image.pixels.any? { |pixel| ChunkyPNG::Color.a(pixel).zero? }
        end
      end
    end
  end
end
