# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class GameResourcesTest < Minitest::Test
  def with_game(totals: {}, entities: [], hunger: 40)
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['inventory'].merge!(totals)
      state['entities'] = entities
      state['hunger'] = hunger
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.define_singleton_method(:rectangle) { |*args, &block| }
      menu.define_singleton_method(:path) { |&block| }
      menu.define_singleton_method(:draw_game_sprite) { |*args| }
      menu.define_singleton_method(:draw_text) { |*args, **kwargs| }
      menu.draw(area_width: 800, area_height: 600)
      yield menu, session, world, dir
    end
  end

  def test_clicking_bush_and_stone_and_pickaxe_acceleration
    entities = [{ 'kind' => 'bush', 'x' => 17, 'y' => 8 },
                { 'kind' => 'stone', 'x' => 16, 'y' => 7 }]
    with_game(totals: { 'pickaxe' => 1 }, entities: entities) do |menu, session, world, _|
      tile, x, y = menu.instance_variable_get(:@game_viewport)
      menu.handle_click(x + 17.5 * tile, y + 8.5 * tile)
      assert_equal 3, session.state.dig('inventory', 'berries')
      refute session.state['entities'].any? { |entity| entity['kind'] == 'bush' }
      pickaxe_index = session.inventory_layout['slots'].index { |stack| stack && stack['item'] == 'pickaxe' }
      session.select_hotbar(pickaxe_index)
      menu.handle_click(x + 16.5 * tile, y + 7.5 * tile)
      assert_equal 0, session.state.dig('inventory', 'stone')
      menu.handle_click(x + 16.5 * tile, y + 7.5 * tile)
      assert_equal 2, session.state.dig('inventory', 'stone')
      refute session.state['entities'].any? { |entity| entity['kind'] == 'stone' }
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_stone_requires_five_clicks_without_pickaxe_in_hand
    with_game(totals: { 'wood' => 1, 'pickaxe' => 1 },
              entities: [{ 'kind' => 'stone', 'x' => 17, 'y' => 8 }]) do |menu, session, world, _|
      tile, x, y = menu.instance_variable_get(:@game_viewport)
      4.times { menu.handle_click(x + 17.5 * tile, y + 8.5 * tile) }
      assert_equal 4, session.state.fetch('mining').first.fetch('hits')
      assert_equal 0, session.state.dig('inventory', 'stone')
      before = session.state
      session = GameSession.new(world)
      assert_equal before, session.state
      menu.instance_variable_set(:@game_session, session)
      menu.handle_click(x + 17.5 * tile, y + 8.5 * tile)
      assert_equal 2, session.state.dig('inventory', 'stone')
    end
  end

  def test_recipe_book_fills_and_crafts_both_recipes_without_duplication
    %w[axe pickaxe].each do |item|
      with_game(totals: { 'wood' => 5, 'stone' => 5 }) do |menu, session, world, _|
        menu.handle_key(key: 'e')
        menu.draw(area_width: 800, area_height: 600)
        book_target = menu.instance_variable_get(:@hit_targets)[item == 'axe' ? 0 : 1]
        menu.handle_click(book_target[:x] + 1, book_target[:y] + 1)
        assert_equal item, session.craft_result
        assert session.craft_from_grid
        assert_equal({ 'item' => item, 'count' => 1 }, session.inventory_layout['cursor'])
        assert_equal 1, session.state.dig('inventory', item)
        assert_equal session.state, GameSession.new(world).state
      end
    end
  end

  def test_recipe_fill_with_missing_resources_is_atomic
    with_game(totals: { 'wood' => 1 }) do |_, session, _, dir|
      before = session.state
      database = SaveDatabase.new(File.join(dir, 'save.sqlite3'))
      disk = database.load_state(session_world_id = '000000000000007b')
      assert_raises(ArgumentError) { session.fill_recipe('pickaxe') }
      assert_equal before, session.state
      assert_equal disk, database.load_state(session_world_id)
    end
  end

  def test_offhand_moves_stacks_and_is_saved
    with_game(totals: { 'wood' => 4 }) do |menu, session, world, _|
      menu.handle_key(key: 'e')
      menu.draw(area_width: 800, area_height: 600)
      targets = menu.instance_variable_get(:@hit_targets)
      from = targets.find { |target| target[:inventory_slot] == ['slots', 0] }
      to = targets.find { |target| target[:inventory_slot] == ['offhand', 0] }
      menu.handle_mouse_down(from[:x] + 8, from[:y] + 8, 1)
      menu.handle_mouse_up(to[:x] + 8, to[:y] + 8, 1)
      assert_equal({ 'item' => 'wood', 'count' => 4 }, session.inventory_layout['offhand'][0])
      assert_nil session.inventory_layout['slots'][0]
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_old_saves_migrate_offhand_and_pickaxe_without_losing_layout
    with_game(totals: { 'wood' => 3 }) do |_, session, world, dir|
      old = JSON.parse(JSON.generate(session.state))
      old['inventory'].delete('pickaxe')
      old['inventory_layout'].delete('offhand')
      database = SaveDatabase.new(File.join(dir, 'save.sqlite3'))
      database.save_state(world.fetch('id'), old)
      migrated = GameSession.new(world)
      assert_equal [nil], migrated.inventory_layout['offhand']
      assert_equal 0, migrated.state.dig('inventory', 'pickaxe')
      assert_equal({ 'item' => 'wood', 'count' => 3 }, migrated.inventory_layout['slots'][0])
      assert_equal migrated.state, JSON.parse(database.load_state(world.fetch('id')))
    end
  end

  def test_hold_right_mouse_on_player_eats_selected_food_and_offhand
    with_game(totals: { 'apples' => 2, 'berries' => 2 }) do |menu, session, world, _|
      menu.handle_mouse_down(400, 300, 3)
      started = menu.instance_variable_get(:@eating).fetch(:started_at)
      menu.draw(area_width: 800, area_height: 600)
      menu.update_game(started + 0.9)
      assert_equal 2, session.state.dig('inventory', 'apples')
      menu.update_game(started + 1.01)
      assert_equal 1, session.state.dig('inventory', 'apples')
      assert_equal 60, session.state.fetch('hunger')
      menu.handle_mouse_up(400, 300, 3)
      menu.update_game(started + 3)
      assert_equal 1, session.state.dig('inventory', 'apples')

      session.inventory_click('slots', 1, button: :left)
      session.inventory_click('offhand', 0, button: :left)
      session.select_hotbar(8)
      menu.handle_mouse_down(400, 300, 3)
      started = menu.instance_variable_get(:@eating).fetch(:started_at)
      menu.update_game(started + 1.01)
      assert_equal 1, session.state.dig('inventory', 'berries')
      assert_equal({ 'item' => 'berries', 'count' => 1 }, session.inventory_layout['offhand'][0])
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_releasing_early_or_focus_loss_cancels_eating
    with_game(totals: { 'berries' => 2 }) do |menu, session, _, _|
      menu.handle_mouse_down(400, 300, 3)
      started = menu.instance_variable_get(:@eating).fetch(:started_at)
      menu.handle_mouse_up(400, 300, 3)
      menu.update_game(started + 2)
      menu.handle_mouse_down(400, 300, 3)
      menu.handle_focus_lost
      menu.update_game(started + 3)
      assert_equal 2, session.state.dig('inventory', 'berries')
      assert_equal 40, session.state.fetch('hunger')
    end
  end

  def test_inventory_key_repeat_and_eating_cancellation_on_selection_change
    with_game(totals: { 'berries' => 2 }) do |menu, session, _, _|
      menu.handle_key(key: 'e')
      menu.handle_key(key: 'e')
      assert_equal :inventory, menu.instance_variable_get(:@game_overlay)
      menu.handle_key_up(key: 'e')
      menu.handle_key(key: 'e')
      assert_nil menu.instance_variable_get(:@game_overlay)
      menu.handle_key_up(key: 'e')
      menu.draw(area_width: 800, area_height: 600)
      menu.handle_mouse_down(400, 300, 3)
      start = menu.instance_variable_get(:@eating).fetch(:started_at)
      session.select_hotbar(1)
      menu.update_game(start + 2)
      assert_equal 2, session.state.dig('inventory', 'berries')
      assert_nil menu.instance_variable_get(:@eating)
    end
  end

  def test_inventory_click_and_drag_crafting_result
    with_game(totals: { 'wood' => 3, 'stone' => 2 }) do |menu, session, world, _|
      menu.handle_key(key: 'e')
      menu.draw(area_width: 800, area_height: 600)
      targets = menu.instance_variable_get(:@hit_targets)
      slot = ->(area, index) { targets.find { |target| target[:inventory_slot] == [area, index] } }
      click = lambda do |target|
        x, y = target.values_at(:x, :y).map { |coordinate| coordinate + 5 }
        menu.handle_mouse_down(x, y, 1)
        menu.handle_mouse_up(x, y, 1)
      end

      click.call(slot.call('slots', 0))
      assert_equal({ 'item' => 'wood', 'count' => 3 }, session.inventory_layout['cursor'])
      assert_nil session.inventory_layout['slots'][0]
      assert_in_delta slot.call('slots', 0)[:x] + 5, menu.instance_variable_get(:@mouse_x)
      menu.handle_mouse_move(slot.call('craft', 3)[:x] + 5, slot.call('craft', 3)[:y] + 5)
      click.call(slot.call('craft', 3))
      assert_nil session.inventory_layout['cursor']
      assert_equal({ 'item' => 'wood', 'count' => 3 }, session.inventory_layout['craft'][3])
      menu.handle_mouse_down(slot.call('craft', 3)[:x] + 5, slot.call('craft', 3)[:y] + 5, 1)
      menu.handle_mouse_up(slot.call('slots', 0)[:x] + 5, slot.call('slots', 0)[:y] + 5, 1)
      assert_equal({ 'item' => 'wood', 'count' => 3 }, session.inventory_layout['slots'][0])
      assert_nil session.inventory_layout['craft'][3]

      session.fill_recipe('axe')
      sprites = []
      menu.define_singleton_method(:draw_game_sprite) { |*args| sprites << args }
      menu.draw(area_width: 800, area_height: 600)
      result = menu.instance_variable_get(:@hit_targets).find { |target| target[:inventory_slot] == ['result', 0] }
      assert sprites.any? { |sprite| sprite[0] == 'axe' && sprite[1] >= result[:x] && sprite[1] < result[:x] + result[:width] }
      assert_equal 0, session.state.dig('inventory', 'axe')
      click.call(result)
      assert_equal({ 'item' => 'axe', 'count' => 1 }, session.inventory_layout['cursor'])
      assert_equal 1, session.state.dig('inventory', 'axe')
      click.call(slot.call('slots', 4))
      assert_nil session.inventory_layout['cursor']
      assert_equal({ 'item' => 'axe', 'count' => 1 }, session.inventory_layout['slots'][4])
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_drag_crafting_result_into_inventory
    with_game(totals: { 'wood' => 3, 'stone' => 2 }) do |menu, session, _, _|
      session.fill_recipe('axe')
      menu.handle_key(key: 'e')
      menu.draw(area_width: 800, area_height: 600)
      targets = menu.instance_variable_get(:@hit_targets)
      result = targets.find { |target| target[:inventory_slot] == ['result', 0] }
      destination = targets.find { |target| target[:inventory_slot] == ['slots', 5] }
      menu.handle_mouse_down(result[:x] + 5, result[:y] + 5, 1)
      assert_equal({ 'item' => 'axe', 'count' => 1 }, session.inventory_layout['cursor'])
      menu.handle_mouse_move(destination[:x] + 5, destination[:y] + 5)
      menu.handle_mouse_up(destination[:x] + 5, destination[:y] + 5, 1)
      assert_nil session.inventory_layout['cursor']
      assert_equal({ 'item' => 'axe', 'count' => 1 }, session.inventory_layout['slots'][5])
      assert_equal 1, session.state['turn']
    end
  end
end
