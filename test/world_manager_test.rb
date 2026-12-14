# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'json'
require_relative '../lib/world_manager'
require_relative '../lib/game_session'

class WorldManagerTest < Minitest::Test
  def test_created_world_is_persisted_in_worlds_list
    Dir.mktmpdir('survive-world-manager') do |data_home|
      manager = WorldManager.new(data_home: data_home)
      settings = {
        game_mode: 'Выживание',
        difficulty: 'Нормальная',
        world_type: 'Обычный',
        keep_inventory: true,
        seed: 'Случайный',
        tree_resources: 'Обычно',
        food_resources: 'Обычно',
        mineral_resources: 'Обычно',
        friendly_mobs: 'Обычно',
        hostile_mobs: 'Обычно'
      }
      world = manager.create!(
        settings: settings,
        season: 'Осень',
        month: 'Сентябрь',
        start_time: 'Утро',
        season_durations: { 'Осень' => 30 },
        day_durations: { 'Утро' => 6 }
      )

      assert_equal [world.fetch('id')], manager.worlds.map { |item| item.fetch('id') }
      assert_equal true, manager.worlds.first.fetch('settings').fetch('keep_inventory')
      assert File.file?(world.fetch('database_path'))
      assert_equal 8, world.fetch('chunk_paths').length
      assert manager.delete!(world)
      assert_empty manager.worlds
    end

    def test_same_seed_produces_independent_reproducible_worlds
      Dir.mktmpdir do |dir|
        manager = WorldManager.new(data_home: dir)
        settings = { seed: 'same key', game_mode: 'Творческий', difficulty: 'Нормальная', world_type: 'Плоский',
                     tree_resources: 'Много', food_resources: 'Обычно', mineral_resources: 'Мало',
                     friendly_mobs: 'Обычно', hostile_mobs: 'Обычно' }
        args = { settings: settings, season: 'Зима', month: 'Январь', start_time: 'Ночь',
                 season_durations: {}, day_durations: {} }
        a, b = 2.times.map { manager.create!(**args) }
        refute_equal a.fetch('id'), b.fetch('id')
        assert_equal a.fetch('generation_seed'), b.fetch('generation_seed')
        first, second = [a, b].map { |world| GameSession.new(world) }
        assert_equal first.state, second.state
        assert_equal ['Зима', 'Январь', 1, 'Ночь'],
                     first.clock.at(first.state.fetch('world_seconds')).values_at(:season, :month, :day, :part)
        seconds = first.state.fetch('world_seconds')
        first.perform('tick')
        assert_equal seconds + 1, GameSession.new(a).state.fetch('world_seconds')
        assert_equal 0, first.state.fetch('water').length
      end
    end
  end
end
