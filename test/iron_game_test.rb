# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/game_session'

class IronGameTest < Minitest::Test
  def test_iron_ore_tools_and_cache_survive_reload
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['entities'] = [{ 'kind' => 'iron_ore', 'x' => 17, 'y' => 8 }]
      state['inventory']['wood'] = 5
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      4.times { session.perform('mine:17:8') }
      assert_equal 4, session.state.fetch('mining').first.fetch('hits')
      session = GameSession.new(world)
      session.perform('mine:17:8')
      assert_equal 1, session.state.dig('inventory', 'iron')
      assert_equal 2, session.state.dig('inventory', 'stone')
      state = JSON.parse(JSON.generate(session.state))
      state['inventory']['iron'] = 5
      state['inventory_layout'] = InventoryLayout.from_totals(state['inventory'])
      SaveDatabase.new(File.join(dir, 'save.sqlite3')).save_state(world.fetch('id'), state)
      session = GameSession.new(world)
      session.fill_recipe('iron_axe')
      assert session.craft_from_grid
      session.inventory_click('slots', 10, button: :left)
      session.fill_recipe('iron_pickaxe')
      assert session.craft_from_grid
      assert_equal 1, session.state.dig('inventory', 'iron_axe')
      assert_equal 1, session.state.dig('inventory', 'iron_pickaxe')
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_tool_attacks_require_owned_tool_and_deal_damage
    game = JSON.parse(SurviveEngine.new_game(123))
    game['entities'] = [{ 'kind' => 'animal', 'x' => 17, 'y' => 8 }]
    assert_raises(ArgumentError) { SurviveEngine.game_action(JSON.generate(game), 'attack_iron_axe:17:8') }
    game['inventory']['iron_axe'] = 1
    game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), 'attack_iron_axe:17:8'))
    assert_equal 1, game.dig('inventory', 'raw_meat')
    refute game.fetch('entities').any? { |entity| entity['kind'] == 'animal' && entity['x'] == 17 && entity['y'] == 8 }
  end
end
