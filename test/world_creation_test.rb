# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/world_manager'
require_relative '../lib/game_session'

class WorldCreationTest < Minitest::Test
  def base_settings(overrides = {})
    {
      game_mode: 'Выживание',
      difficulty: 'Нормальная',
      world_type: 'Обычный',
      structures: false,
      bonus_chest: false,
      keep_inventory: false,
      seed: 'Тестовый мир',
      tree_resources: 'Обычно',
      food_resources: 'Обычно',
      mineral_resources: 'Обычно',
      friendly_mobs: 'Обычно',
      hostile_mobs: 'Обычно'
    }.merge(overrides)
  end

  def create_and_open(dir, settings)
    manager = WorldManager.new(data_home: dir)
    world = manager.create!(settings: settings, season: 'Осень', month: 'Сентябрь',
                            start_time: 'Утро',
                            season_durations: { 'Весна' => 30, 'Лето' => 30, 'Осень' => 30, 'Зима' => 30 },
                            day_durations: { 'Утро' => 6, 'День' => 6, 'Вечер' => 6, 'Ночь' => 6 })
    [GameSession.new(world), world]
  end

  def test_flat_world_has_no_vegetation_ores_or_water
    Dir.mktmpdir do |dir|
      settings = base_settings(world_type: 'Плоский', tree_resources: 'Много',
                               food_resources: 'Много', mineral_resources: 'Много')
      session, _world = create_and_open(dir, settings)
      assert_empty session.state.fetch('entities')
      assert_empty session.state.fetch('water')
      assert_empty session.state.fetch('shoreline')
    end
  end

  def test_amplified_world_is_denser_than_normal
    Dir.mktmpdir do |dir|
      normal, = create_and_open(File.join(dir, 'normal'), base_settings(world_type: 'Обычный'))
      amplified, = create_and_open(File.join(dir, 'amplified'), base_settings(world_type: 'Усиленный'))
      assert_operator amplified.state.fetch('entities').length,
                      :>, normal.state.fetch('entities').length
    end
  end

  def test_bonus_chest_and_structures_apply_to_new_world
    Dir.mktmpdir do |dir|
      settings = base_settings(world_type: 'Плоский', bonus_chest: true, structures: true)
      session, world = create_and_open(dir, settings)
      inventory = session.state.fetch('inventory')
      assert_equal 0, inventory.fetch('wood')
      chest = session.state.fetch('chests').first
      refute_nil chest
      assert_equal 6, chest.fetch('items').fetch('wood')
      assert_equal 4, chest.fetch('items').fetch('planks')
      assert_equal 1, chest.fetch('items').fetch('campfire')
      assert_equal 1, chest.fetch('items').fetch('lighter')
      refute_empty session.state.fetch('fires')

      session.chest_take_item(chest.fetch('x'), chest.fetch('y'), 'wood')
      assert_equal 6, session.state.fetch('inventory').fetch('wood')
      assert_nil session.state.fetch('chests').first.fetch('items')['wood']
      assert_equal session.state, GameSession.new(world).state
    end
  end
end
