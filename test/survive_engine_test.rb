# frozen_string_literal: true

require 'minitest/autorun'
require 'chunky_png'
require 'tmpdir'
require 'json'
require_relative '../lib/survive_engine'

class SurviveEngineTest < Minitest::Test
  def test_season_month_data_and_defaults
    assert_equal %w[Весна Лето Осень Зима], SurviveEngine.season_names
    assert_equal %w[Сентябрь Октябрь Ноябрь], SurviveEngine.months_for_season('Осень')
    assert_equal 'Декабрь', SurviveEngine.default_month_for_season('Зима')
    assert_raises(ArgumentError) { SurviveEngine.months_for_season('Несуществующий сезон') }
  end

  def test_duration_defaults_and_bounds
    assert_equal 30, SurviveEngine.default_duration('season')
    assert_equal 6, SurviveEngine.default_duration('day_part')
    assert_equal 0, SurviveEngine.adjust_duration('season', 1, -1)
    assert_equal 90, SurviveEngine.adjust_duration('season', 90, 1)
    assert_equal 18, SurviveEngine.adjust_duration('day_part', 6, 100)
    assert_raises(ArgumentError) { SurviveEngine.default_duration('unknown') }
  end

  def test_cycles_options
    options = %w[Лёгкая Нормальная Сложная]
    assert_equal 'Сложная', SurviveEngine.cycle_option('Нормальная', options)
    assert_equal 'Лёгкая', SurviveEngine.cycle_option('Сложная', options)
    assert_equal 'Лёгкая', SurviveEngine.cycle_option('invalid', options)
    assert_raises(ArgumentError) { SurviveEngine.cycle_option('invalid', []) }
  end

  def test_logo_is_split_cached_and_reassembled_without_pixel_changes
    Dir.mktmpdir('survive-logo-test') do |cache_dir|
      logo_source = File.expand_path('../Survive-menu.png', __dir__)
      output_path = SurviveEngine.prepare_image(logo_source, cache_dir)
      output = ChunkyPNG::Image.from_file(output_path)
      original = ChunkyPNG::Image.from_file(logo_source)
      cache_entry = File.dirname(output_path)

      assert_equal original.width, output.width
      assert_equal original.height, output.height
      assert_equal original.pixels, output.pixels
      assert_equal 4, Dir.glob(File.join(cache_entry, 'part-*.png')).length
      assert_equal output_path, SurviveEngine.prepare_image(logo_source, cache_dir)
    end

    def test_world_generation_creates_eight_chunks_map_and_character
      Dir.mktmpdir('survive-world-test') do |world_dir|
        settings = JSON.generate(
          seed: 'test-seed',
          game_mode: 'Выживание',
          difficulty: 'Нормальная',
          world_type: 'Обычный',
          season: 'Осень',
          month: 'Сентябрь',
          start_time: 'Утро',
          tree_resources: 'Обычно',
          food_resources: 'Обычно',
          mineral_resources: 'Обычно',
          friendly_mobs: 'Обычно',
          hostile_mobs: 'Обычно'
        )
        generated = JSON.parse(SurviveEngine.generate_world(settings, world_dir, 'Мир 1'))

        assert_equal 8, generated.fetch('chunk_paths').length
        assert_equal 8, Dir.glob(File.join(world_dir, 'chunk-*.png')).length
        assert File.file?(generated.fetch('map_path'))
        assert File.file?(generated.fetch('character_path'))
        generated.fetch('chunk_paths').each { |path| assert File.file?(path) }
      end
    end
  end
end
