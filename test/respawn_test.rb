# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class RespawnTest < Minitest::Test
  def with_session(keep: false, dead: false)
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir,
                'settings' => { 'keep_inventory' => keep } }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['entities'] = []
      state['health'] = dead ? 0 : 2
      state['hunger'] = 0
      state['inventory'].merge!('wood' => 4, 'stone' => 2, 'apples' => 1, 'berries' => 1)
      layout = InventoryLayout.empty
      layout['slots'][0] = { 'item' => 'wood', 'count' => 4 }
      layout['craft'][0] = { 'item' => 'stone', 'count' => 2 }
      layout['offhand'][0] = { 'item' => 'apples', 'count' => 1 }
      layout['cursor'] = { 'item' => 'berries', 'count' => 1 }
      state['inventory_layout'] = layout
      db = SaveDatabase.new(File.join(dir, 'save.sqlite3'))
      db.save_state(world.fetch('id'), state)
      begin
        yield GameSession.new(world), world, db
      ensure
        db.load_state(world.fetch('id'))
      end
    end
  end

  def test_death_drops_all_slots_once_and_pickup_persists
    with_session do |session, world, _|
      session.perform('right')
      assert_equal 0, session.state.fetch('health')
      assert session.state.fetch('inventory').values.all?(&:zero?)
      assert_equal InventoryLayout.empty, session.inventory_layout
      drop = session.state.fetch('drops').fetch(0)
      assert_equal [17, 8], drop.values_at('x', 'y')
      assert_equal [4, 2, 1, 1], drop.fetch('items').values_at('wood', 'stone', 'apples', 'berries')
      session = GameSession.new(world)
      assert_equal 1, session.state.fetch('drops').length
      session.respawn
      assert_equal [100, 100], session.state.values_at('health', 'hunger')
      assert_equal 1, session.state.fetch('drops').length
      session.collect_drop(0)
      assert_empty session.state.fetch('drops')
      assert_equal [4, 2, 1, 1], session.state.fetch('inventory').values_at('wood', 'stone', 'apples', 'berries')
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_keep_inventory_preserves_full_layout_and_legacy_dead_is_recorded
    with_session(keep: true, dead: true) do |session, world, _|
      before = session.inventory_layout
      assert session.state.fetch('death_recorded')
      session.respawn
      assert_equal before, session.inventory_layout
      assert_empty session.state.fetch('drops', [])
      assert_equal session.state, GameSession.new(world).state
    end
    with_session(dead: true) do |session, world, _|
      assert_equal 1, session.state.fetch('drops').size
      before = session.state
      session = GameSession.new(world)
      assert_equal before, session.state
      session.respawn
      assert_equal 1, session.state.fetch('drops').size
    end
  end

  def test_full_inventory_and_failed_save_leave_drop_and_state_intact
    with_session(dead: true) do |session, world, db|
      session.respawn
      state = JSON.parse(JSON.generate(session.state))
      state['inventory']['wood'] = 36 * 64
      state['inventory_layout'] = InventoryLayout.from_totals(state['inventory'])
      db.save_state(world.fetch('id'), state)
      session = GameSession.new(world)
      before = session.state
      assert_raises(InventoryLayout::FullError) { session.collect_drop(0) }
      assert_equal before, session.state
      assert_equal before, GameSession.new(world).state

      state['inventory']['wood'] = 0
      state['inventory_layout'] = InventoryLayout.from_totals(state['inventory'])
      db.save_state(world.fetch('id'), state)
      session = GameSession.new(world)
      before = session.state
      session.instance_variable_get(:@database).define_singleton_method(:enqueue_state) { |*| raise IOError, 'queue error' }
      assert_raises(IOError) { session.collect_drop(0) }
      assert_equal before, session.state
      assert_equal before, GameSession.new(world).state
    end
  end

  def test_failed_death_save_does_not_change_live_state
    with_session do |session, world, _|
      before = session.state
      session.instance_variable_get(:@database).define_singleton_method(:enqueue_state) { |*| raise IOError, 'queue error' }
      assert_raises(IOError) { session.perform('right') }
      assert_equal before, session.state
      assert_equal before, GameSession.new(world).state
    end
  end

  def test_multiple_deaths_keep_independent_drops
    with_session do |session, world, db|
      session.perform('right')
      session.respawn
      state = JSON.parse(JSON.generate(session.state))
      state['health'] = 2
      state['hunger'] = 0
      state['inventory']['berries'] = 2
      state['inventory_layout'] = InventoryLayout.from_totals(state['inventory'])
      db.save_state(world.fetch('id'), state)
      session = GameSession.new(world)
      session.perform('right')
      assert_equal 2, session.state.fetch('drops').length
      assert_equal [1, 2], session.state.fetch('drops').map { |drop| drop.dig('items', 'berries') }
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_clicking_a_nearby_drop_collects_it
    with_session(dead: true) do |session, _, _|
      session.respawn
      menu = WorldsMenu.new
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.define_singleton_method(:rectangle) { |*args, &block| }
      menu.define_singleton_method(:path) { |&block| }
      menu.define_singleton_method(:draw_game_sprite) { |*args| }
      menu.define_singleton_method(:draw_text) { |*args, **kwargs| }
      menu.draw(area_width: 800, area_height: 600)
      tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
      x, y = session.state.fetch('drops').first.values_at('x', 'y')
      menu.handle_click(map_x + (x + 0.5) * tile, map_y + (y + 0.5) * tile)
      assert_empty session.state.fetch('drops')
      assert_equal 4, session.state.dig('inventory', 'wood')
    end
  end

  def test_death_screen_blocks_escape_and_respawns
    with_session(dead: true) do |session, _, _|
      menu = WorldsMenu.new
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.handle_key(ext_key: :escape)
      assert_equal :death, menu.instance_variable_get(:@game_overlay)
      before = session.state
      menu.handle_key(key: 'd')
      menu.update_game(10)
      menu.update_game(20)
      assert_equal before, session.state
      menu.send(:respawn_player)
      assert_nil menu.instance_variable_get(:@game_overlay)
      assert_equal 100, session.state.fetch('health')
    end
  end

  def test_drowning_displays_death_screen_and_preserves_drop
    with_session do |session, world, db|
      state = JSON.parse(JSON.generate(session.state))
      deep = nil
      (-400..400).step(40) do |position|
        state['x'] = state['y'] = position
        state = JSON.parse(SurviveEngine.game_action(JSON.generate(state), 'inspect'))
        deep = state.fetch('water').find { |_, _, kind| kind >= 2 }
        break if deep
      end
      refute_nil deep
      state['x'], state['y'] = deep
      state['health'] = 5
      state['inventory_layout'] = session.inventory_layout
      db.save_state(world.fetch('id'), state)
      session = GameSession.new(world)
      menu = WorldsMenu.new
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.instance_variable_set(:@game_overlay, :inventory)
      menu.update_game(10)
      menu.update_game(11)
      assert_equal :death, menu.instance_variable_get(:@game_overlay)
      assert_equal deep.first(2), session.state.fetch('drops').first.values_at('x', 'y')
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_death_in_boat_leaves_boat_and_drops_at_death_position
    with_session do |session, world, db|
      state = JSON.parse(JSON.generate(session.state))
      water = nil
      (-400..400).step(40) do |position|
        state['x'] = state['y'] = position
        state = JSON.parse(SurviveEngine.game_action(JSON.generate(state), 'inspect'))
        water = state.fetch('water').first
        break if water
      end
      refute_nil water
      x, y = water
      state['x'] = x
      state['y'] = y
      state['boats'] = [{ 'x' => x, 'y' => y }]
      state['in_boat'] = true
      state['health'] = 0
      state['inventory_layout'] = session.inventory_layout
      db.save_state(world.fetch('id'), state)
      session = GameSession.new(world)
      session.respawn
      refute session.state.fetch('in_boat')
      assert_includes session.state.fetch('boats'), { 'x' => x, 'y' => y }
      assert_equal [x, y], session.state.fetch('drops').first.values_at('x', 'y')
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_edit_world_changes_only_selected_metadata
    Dir.mktmpdir do |dir|
      manager = WorldManager.new(data_home: dir)
      db = SaveDatabase.new(File.join(dir, 'survive', 'worlds.sqlite3'))
      worlds = %w[one two].each_with_index.map do |name, i|
        { 'id' => format('%016x', i + 1), 'name' => name, 'directory' => dir,
          'created_at' => i.to_s, 'settings' => { 'seed' => name } }
      end
      worlds.each { |world| db.add_world(world) }
      manager.update!(worlds[0]['id'], name: '  Новый мир  ', keep_inventory: true)
      saved = WorldManager.new(data_home: dir).worlds
      assert_equal 'Новый мир', saved.find { |w| w['id'] == worlds[0]['id'] }['name']
      assert_equal({ 'seed' => 'one', 'keep_inventory' => true }, saved.find { |w| w['id'] == worlds[0]['id'] }['settings'])
      assert_equal worlds[1], saved.find { |w| w['id'] == worlds[1]['id'] }.reject { |key, _| key == 'database_path' }
      assert_raises(ArgumentError) { manager.update!(worlds[0]['id'], name: '  ', keep_inventory: true) }
      assert_raises(RuntimeError) { manager.update!('missing', name: 'X', keep_inventory: false) }
    end
  end
end
