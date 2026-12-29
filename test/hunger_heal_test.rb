# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'tmpdir'
require_relative '../lib/game_session'

class HungerHealTest < Minitest::Test
  def with_world(settings, state = nil)
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir, 'settings' => settings }
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state)) if state
      yield GameSession.new(world), world
    end
  end

  def test_eating_restores_health_proportional_to_hunger_restored
    state = JSON.parse(SurviveEngine.new_game(123))
    state['health'] = 50
    state['hunger'] = 30
    state['inventory']['apples'] = 1
    with_world({ 'season' => 'Лето', 'month' => 'Июнь' }, state) do |damaged, _|
      damaged.perform('eat_apples')
      assert_equal 50, damaged.state.fetch('hunger')
      assert_equal 60, damaged.state.fetch('health')
    end
  end

  def test_satiated_player_regenerates_health_over_time_in_safe_climate
    # Май — безопасный по температуре месяц (лето теперь экстремально жаркое).
    with_world({ 'season' => 'Весна', 'month' => 'Май' }) do |session|
      state = JSON.parse(JSON.generate(session.state))
      state['health'] = 50
      state['hunger'] = 80
      with_world({ 'season' => 'Весна', 'month' => 'Май' }, state) do |satiated, _|
        ambient = satiated.send(:ambient_temperature)
        assert_operator ambient, :>=, 0
        assert_operator ambient, :<, Climate::OVERHEAT_TEMPERATURE
        5.times { satiated.perform('tick') }
        assert_equal 51, satiated.state.fetch('health')
      end
    end
  end

  def test_no_hunger_regeneration_while_freezing
    with_world({ 'season' => 'Зима', 'month' => 'Январь' }) do |session|
      state = JSON.parse(JSON.generate(session.state))
      state['health'] = 50
      state['hunger'] = 80
      with_world({ 'season' => 'Зима', 'month' => 'Январь' }, state) do |frozen, _|
        5.times { frozen.perform('tick') }
        assert_equal 50, frozen.state.fetch('health')
      end
    end
  end
end
