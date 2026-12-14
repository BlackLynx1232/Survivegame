# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class BoatGameTest < Minitest::Test
  def test_crafting_placing_boarding_and_leaving_boat
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      shore = nil
      (-400..400).step(40) do |position|
        state['x'] = position
        state['y'] = position
        state = JSON.parse(SurviveEngine.game_action(JSON.generate(state), 'inspect'))
        water = state.fetch('water').to_h { |x, y, _| [[x, y], true] }
        shore = water.keys.find do |x, y|
          !water.key?([x - 1, y]) && water.key?([x + 1, y]) &&
            state.fetch('generated_chunks').include?([(x - 1).div(8), y.div(8)])
        end
        break if shore
      end
      refute_nil shore
      x, y = shore
      state['x'] = x - 1
      state['y'] = y
      state['entities'] = []
      state['inventory']['planks'] = 9
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      session.fill_recipe('oar')
      assert session.craft_from_grid
      session.inventory_click('slots', session.inventory_layout.fetch('slots').index(nil), button: :left)
      session.fill_recipe('boat')
      assert session.craft_from_grid
      session.inventory_click('slots', session.inventory_layout.fetch('slots').index(nil), button: :left)
      session.fill_recipe('oar')
      assert session.craft_from_grid
      session.inventory_click('slots', session.inventory_layout.fetch('slots').index(nil), button: :left)
      boat_slot = session.inventory_layout.fetch('slots').index { |s| s && s['item'] == 'boat' }
      session.select_hotbar(boat_slot)
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.define_singleton_method(:rectangle) { |*args, &block| }
      menu.define_singleton_method(:path) { |&block| }
      menu.define_singleton_method(:draw_game_sprite) { |*args| }
      menu.define_singleton_method(:draw_text) { |*args, **kwargs| }
      menu.draw(area_width: 800, area_height: 600)
      tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
      click = -> { menu.handle_click(map_x + (x + 0.5) * tile, map_y + (y + 0.5) * tile, button: 3) }
      click.call
      assert_equal 1, session.state.fetch('boats').length
      click.call
      assert session.state.fetch('in_boat')
      assert_equal 1, session.state.dig('inventory', 'oar')
      before = session.state
      session = GameSession.new(world)
      assert_equal before, session.state
      menu.instance_variable_set(:@game_session, session)
      menu.draw(area_width: 800, area_height: 600)
      menu.handle_click(400, 300, button: 3)
      refute session.state.fetch('in_boat')
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_drowning_stops_while_paused
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      deep = nil
      (-400..400).step(40) do |position|
        state['x'] = position
        state['y'] = position
        state = JSON.parse(SurviveEngine.game_action(JSON.generate(state), 'inspect'))
        deep = state.fetch('water').find { |_, _, kind| kind >= 2 }
        break if deep
      end
      refute_nil deep
      state['x'], state['y'] = deep
      state['entities'] = []
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.update_game(10)
      menu.update_game(11)
      assert_equal 95, session.state.fetch('health')
      menu.handle_key(ext_key: :escape)
      menu.update_game(12)
      menu.update_game(40)
      assert_equal 95, session.state.fetch('health')
      menu.handle_key(ext_key: :escape)
      menu.update_game(41)
      menu.update_game(42)
      assert_equal 90, session.state.fetch('health')
      assert_equal session.state, GameSession.new(world).state
    end
  end
end
