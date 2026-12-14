# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/game_session'
require_relative '../lib/worlds_menu'

class InfiniteWorldTest < Minitest::Test
  def engine(state, action)
    JSON.parse(SurviveEngine.game_action(JSON.generate(state), action))
  end

  def test_chunks_expand_in_all_directions_without_regenerating_removed_entities
    game = JSON.parse(SurviveEngine.new_game(123))
    game['x'] = -32
    game['y'] = -32
    game = engine(game, 'inspect')
    assert_includes game.fetch('generated_chunks'), [-4, -4]
    target = game.fetch('entities').find { |e| e['kind'] == 'tree' && e['x'] < -16 && e['y'] < -16 }
    refute_nil target
    game['entities'].delete(target)
    game['x'] = 48
    game['y'] = 48
    game = engine(game, 'inspect')
    assert_includes game.fetch('generated_chunks'), [6, 6]
    game['x'] = -32
    game['y'] = -32
    game = engine(game, 'inspect')
    refute_includes game.fetch('entities'), target
    assert_equal game.fetch('generated_chunks').uniq, game.fetch('generated_chunks')
  end

  def test_collisions_and_five_click_mining_persist_across_restart
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['entities'] = [{ 'kind' => 'tree', 'x' => 17, 'y' => 8 },
                           { 'kind' => 'stone', 'x' => 16, 'y' => 7 }]
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      game = GameSession.new(world)
      turn = game.state.fetch('turn')
      refute game.perform('right')
      refute game.perform('up')
      assert_equal turn, game.state.fetch('turn')
      assert_raises(ArgumentError) { game.perform('mine:20:8') }
      4.times { game.perform('mine:17:8') }
      assert_equal 4, game.state.fetch('mining').first.fetch('hits')
      assert_equal 0, game.state.dig('inventory', 'wood')
      game = GameSession.new(world)
      game.perform('mine:17:8')
      assert_equal 2, game.state.dig('inventory', 'wood')
      assert_equal 1, game.state.dig('inventory', 'apples')
      refute game.state.fetch('entities').any? { |e| e['kind'] == 'tree' && e['x'] == 17 && e['y'] == 8 }
      assert_empty game.state.fetch('mining')
      assert game.perform('right')
      assert_equal 17, game.state.fetch('x')
      assert_equal game.state, GameSession.new(world).state
    end
  end

  def test_new_chunks_do_not_depend_on_exploration_order
    first = JSON.parse(SurviveEngine.new_game(123))
    second = JSON.parse(SurviveEngine.new_game(123))
    first['x'], first['y'] = 100, -100
    first = engine(first, 'inspect')
    second['x'], second['y'] = -100, 100
    second = engine(second, 'inspect')
    second['x'], second['y'] = 100, -100
    second = engine(second, 'inspect')
    area = ->(entity) { entity['x'].between?(96, 103) && entity['y'].between?(-104, -97) }
    assert_equal first.fetch('entities').select(&area), second.fetch('entities').select(&area)
  end

  def test_legacy_world_migrates_without_restoring_removed_trees
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['entities'].select! { |e| e['x'].between?(0, 31) && e['y'].between?(0, 15) }
      state['entities'].reject! { |e| e['x'] == 17 && e['y'] == 8 }
      state['version'] = 1
      state.delete('cached_chunks')
      state.delete('generated_chunks')
      state.delete('mining')
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      refute session.state.fetch('entities').any? { |e| e['x'] == 17 && e['y'] == 8 }
      assert_includes session.state.fetch('generated_chunks'), [2, 1]
      assert_equal session.state, JSON.parse(SaveDatabase.new(File.join(dir, 'save.sqlite3')).load_state(world.fetch('id')))
    end
  end

  def test_mouse_hit_targets_only_nearby_tree_and_not_paused_world
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['entities'] = [{ 'kind' => 'tree', 'x' => 17, 'y' => 8 },
                           { 'kind' => 'tree', 'x' => 19, 'y' => 8 }]
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.define_singleton_method(:rectangle) { |*args, &block| }
      menu.define_singleton_method(:path) { |&block| }
      menu.define_singleton_method(:draw_disk) { |*args| }
      menu.define_singleton_method(:draw_game_sprite) { |*args| }
      menu.define_singleton_method(:draw_text) { |*args, **opts| }
      menu.draw(area_width: 800, area_height: 600)
      tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
      y = map_y + 8.5 * tile
      menu.handle_click(map_x + 19.5 * tile, y)
      assert_empty session.state.fetch('mining')
      menu.handle_click(map_x + 17.5 * tile, map_y + 7.69 * tile)
      3.times { menu.handle_click(map_x + 17.5 * tile, y) }
      assert_equal 4, session.state.fetch('mining').first.fetch('hits')
      menu.handle_key(ext_key: :escape)
      menu.handle_click(map_x + 17.5 * tile, y)
      assert_equal 4, session.state.fetch('mining').first.fetch('hits')
      menu.handle_key(ext_key: :escape)
      menu.handle_click(map_x + 17.5 * tile, y)
      assert_equal 2, session.state.dig('inventory', 'wood')
    end
  end
end
