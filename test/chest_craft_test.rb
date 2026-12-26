# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'tmpdir'
require_relative '../lib/game_session'
require_relative '../lib/game_inventory_view'

class ChestCraftTest < Minitest::Test
  def test_chest_recipe_is_ring_of_planks
    layout = InventoryLayout.empty
    [0, 1, 2, 3, 5, 6, 7, 8].each do |index|
      layout['craft'][index] = { 'item' => 'planks', 'count' => 1 }
    end
    assert_equal 'chest', InventoryLayout.recipe_result(layout)
    assert_equal 1, InventoryLayout::RECIPE_OUTPUTS.fetch('chest')
  end

  def test_crafting_chest_from_eight_planks
    Dir.mktmpdir do |dir|
      state = JSON.parse(SurviveEngine.new_game(123))
      state['inventory']['planks'] = 8
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new('id' => '000000000000007b', 'directory' => dir)

      session.fill_recipe('chest')
      assert_equal 'chest', session.craft_result
      assert session.craft_from_grid
      assert_equal 0, session.state['inventory']['planks']
      assert_equal 1, session.state['inventory']['chest']
      assert_equal({ 'item' => 'chest', 'count' => 1 }, session.inventory_layout['cursor'])
    end
  end

  def test_crafting_chest_requires_eight_planks
    Dir.mktmpdir do |dir|
      state = JSON.parse(SurviveEngine.new_game(123))
      state['inventory']['planks'] = 7
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new('id' => '000000000000007b', 'directory' => dir)

      assert_raises(ArgumentError) { session.fill_recipe('chest') }
    end
  end

  def test_placing_crafted_chest_creates_world_object
    Dir.mktmpdir do |dir|
      state = JSON.parse(SurviveEngine.new_game(123))
      state['inventory']['chest'] = 1
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new('id' => '000000000000007b', 'directory' => dir)

      session.perform('place_chest:17:8')
      assert_equal 0, session.state['inventory']['chest']
      chest = session.state.fetch('chests').first
      assert_equal [17, 8], [chest['x'], chest['y']]
      assert_empty chest['items']
    end
  end

  def test_chest_has_sprite_and_label
    assert File.file?(File.expand_path('../assets/sprites/chest.png', __dir__))
    assert_equal 'Сундук', GameInventoryView::ITEM_LABELS.fetch('chest')
  end
end
