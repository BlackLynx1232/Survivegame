# frozen_string_literal: true

require 'minitest/autorun'
require 'glimmer-dsl-libui'
require 'chunky_png'
require_relative '../lib/worlds_menu'

class WorldsMenuIconsTest < Minitest::Test
  def test_every_icon_is_a_valid_transparent_png_at_the_expected_size
    assert_equal WorldsMenu::ICON_EMOJI.keys.sort, WorldsMenu::ICON_PATHS.keys.sort

    WorldsMenu::ICON_PATHS.each_value do |path|
      assert File.file?(path), "missing icon file: #{path}"
      image = ChunkyPNG::Image.from_file(path)
      assert_equal WorldsMenu::ICON_SIZE, image.width, "unexpected width: #{path}"
      assert_equal WorldsMenu::ICON_SIZE, image.height, "unexpected height: #{path}"
      assert image.pixels.any? { |pixel| ChunkyPNG::Color.a(pixel).positive? }, "empty icon: #{path}"
    end
  end
end
