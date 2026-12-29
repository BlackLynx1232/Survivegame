# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'tmpdir'
require_relative '../lib/game_session'

class GameSessionTest < Minitest::Test
  def test_simulation_generates_deterministic_eight_chunk_world
    game = JSON.parse(SurviveEngine.new_game(123))
    assert_equal game, JSON.parse(SurviveEngine.new_game(123))
    refute_empty game.fetch('entities')
    assert game.fetch('entities').any? { |entity| entity['x'] < 0 || entity['y'] < 0 || entity['x'] >= 32 || entity['y'] >= 16 }
    positions = game.fetch('entities').map { |entity| [entity['x'], entity['y']] }
    assert_equal positions.uniq, positions
    assert_equal %w[bush coal_ore iron_ore stone tree], game.fetch('entities').map { |e| e['kind'] }.uniq.sort
  end

  def test_gather_craft_eat_and_starvation
    game = JSON.parse(SurviveEngine.new_game(123))
    game['entities'] = [
      { 'kind' => 'tree', 'x' => 17, 'y' => 8 },
      { 'kind' => 'tree', 'x' => 15, 'y' => 8 },
      { 'kind' => 'stone', 'x' => 16, 'y' => 7 }
    ]
    5.times { game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), 'mine:17:8')) }
    5.times { game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), 'mine:15:8')) }
    game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), 'gather'))
    assert_equal 4, game.dig('inventory', 'wood')
    assert_equal 2, game.dig('inventory', 'stone')
    game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), 'craft'))
    assert_equal 1, game.dig('inventory', 'axe')
    assert_equal 1, game.dig('inventory', 'wood')
    game['hunger'] = 30
    game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), 'eat'))
    assert_operator game.fetch('hunger'), :>, 30
    game['hunger'] = 0
    game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), 'left'))
    assert_equal 98, game.fetch('health')
  end

  def test_game_progress_survives_reopening
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      session = GameSession.new(world)
      session.perform('right')
      assert_equal 17, session.state.fetch('x')
      reopened = GameSession.new(world)
      assert_equal session.state, reopened.state
      assert File.file?(File.join(dir, 'save.sqlite3'))
    end
  end

  def test_visible_night_spawn_survives_reopening_and_disappears_by_day
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir,
                'settings' => { 'start_time' => 'Ночь', 'difficulty' => 'Нормальная', 'hostile_mobs' => 'Обычно' } }
      session = GameSession.new(world)
      state = JSON.parse(JSON.generate(session.state))
      state['entities'] = []
      state['ticks'] = 4
      SaveDatabase.new(File.join(dir, 'save.sqlite3')).save_state(world['id'], state)
      session = GameSession.new(world)
      session.perform('tick', spawn_bounds: { 'min_x' => 19, 'max_x' => 19, 'min_y' => 8, 'max_y' => 8 })
      assert_equal [[19, 8]], session.state.fetch('hostiles').map { |mob| mob.values_at('x', 'y') }
      reopened = GameSession.new(world)
      assert_equal session.state.fetch('hostiles'), reopened.state.fetch('hostiles')
      refute reopened.state.key?('spawn_context')
      state = JSON.parse(JSON.generate(reopened.state))
      state['world_seconds'] = 0
      SaveDatabase.new(File.join(dir, 'save.sqlite3')).save_state(world['id'], state)
      reopened = GameSession.new(world)
      reopened.perform('tick', spawn_bounds: { 'min_x' => 19, 'max_x' => 19, 'min_y' => 8, 'max_y' => 8 })
      assert_empty reopened.state.fetch('hostiles', [])
    end
  end

  def test_hunger_interval_survives_sqlite_reload
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['entities'].reject! { |entity| [[16, 8], [17, 8]].include?(entity.values_at('x', 'y')) }
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      39.times { |step| session.perform(step.even? ? 'right' : 'left') }
      assert_equal [39, 100], session.state.values_at('turn', 'hunger')
      session = GameSession.new(world)
      session.perform('left')
      assert_equal [40, 99], session.state.values_at('turn', 'hunger')
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_specific_food_actions_consume_only_requested_food
    game = JSON.parse(SurviveEngine.new_game(123))
    game['hunger'] = 40
    game['inventory']['apples'] = 1
    game['inventory']['berries'] = 1
    game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), 'eat_apples'))
    assert_equal 0, game.dig('inventory', 'apples')
    assert_equal 1, game.dig('inventory', 'berries')
    assert_equal 60, game.fetch('hunger')
    game = JSON.parse(SurviveEngine.game_action(JSON.generate(game), 'eat_berries'))
    assert_equal 0, game.dig('inventory', 'berries')
    assert_equal 72, game.fetch('hunger')
  end

  def test_corrupt_save_is_reported_instead_of_overwritten
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'game-state.json')
      File.write(path, '{broken')
      assert_raises(JSON::ParserError) do
        GameSession.new('id' => '000000000000007b', 'directory' => dir)
      end
      assert_equal '{broken', File.read(path)
    end
  end
end
