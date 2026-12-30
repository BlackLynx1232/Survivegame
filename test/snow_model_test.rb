# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/game_session'

class SnowModelTest < Minitest::Test
  def with_session(settings: {})
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir, 'settings' => settings }
      session = GameSession.new(world)
      begin
        yield session, world, dir
      ensure
        begin
          session.close
        rescue IOError
          nil
        end
      end
    end
  end

  def test_new_world_starts_with_calendar_snow_in_snow_season_and_bare_otherwise
    expected = [
      [{ 'season' => 'Осень', 'month' => 'Ноябрь' }, 0.0],
      [{ 'season' => 'Зима', 'month' => 'Декабрь' }, 0.55],
      [{ 'season' => 'Зима', 'month' => 'Январь' }, 0.85],
      [{ 'season' => 'Зима', 'month' => 'Февраль' }, 1.0],
      [{ 'season' => 'Весна', 'month' => 'Март' }, 0.989],
      [{ 'season' => 'Весна', 'month' => 'Апрель' }, 0.437],
      [{ 'season' => 'Весна', 'month' => 'Май' }, 0.0]
    ]
    expected.each do |settings, depth|
      with_session(settings: settings) do |session, _world|
        snow = session.state.fetch('snow')
        assert_equal [], session.state.fetch('snow_tracks')
        refute snow.key?('tracks'), 'следы должны храниться отдельным полем для подчанков'
        if depth.zero?
          assert_equal 0.0, snow.fetch('depth'), "без снегопада и не в снежный сезон снега нет: #{settings}"
        else
          assert_in_delta depth, snow.fetch('depth'), 0.05, "снежный сезон стартует со снегом: #{settings}"
          assert_in_delta Climate.snow_at(session.clock.at(session.state.fetch('world_seconds'))),
                          snow.fetch('depth'), 0.001
        end
      end
    end
  end

  def test_snow_accumulates_gradually_only_while_snowing_in_winter_and_stays_off_in_november
    with_session(settings: { 'season' => 'Зима', 'month' => 'Январь' }) do |session, _world|
      time = session.clock.at(session.state.fetch('world_seconds'))
      assert_equal 'Январь', time.fetch(:month)
      assert_equal :snow, Climate.at(time, session.state.fetch('seed')).fetch(:weather)
      before = session.state.dig('snow', 'depth')
      assert_operator before, :>=, 0.8, 'в январе снег уже лежит с самого старта'
      20.times { session.perform('tick') }
      after = session.state.dig('snow', 'depth')
      assert_operator after, :>, before
      assert_in_delta before + 20 * 0.003, after, 0.01, 'снег накапливается по чуть-чуть'
      assert_operator after, :<=, 1.0
    end
    with_session(settings: { 'season' => 'Зима', 'month' => 'Декабрь' }) do |session, _world|
      time = session.clock.at(session.state.fetch('world_seconds'))
      assert_equal 'Декабрь', time.fetch(:month)
      assert_equal :snow, Climate.at(time, session.state.fetch('seed')).fetch(:weather)
      before = session.state.dig('snow', 'depth')
      assert_operator before, :>=, 0.5, 'в декабре снег уже лежит с самого старта'
      10.times { session.perform('tick') }
      after = session.state.dig('snow', 'depth')
      assert_operator after, :>, before, 'в декабре снег ложится и растёт понемногу'
      assert_operator after, :<=, 1.0
    end
    with_session(settings: { 'season' => 'Осень', 'month' => 'Ноябрь' }) do |session, _world|
      time = session.clock.at(session.state.fetch('world_seconds'))
      assert_equal 'Ноябрь', time.fetch(:month)
      assert_operator Climate.at(time, session.state.fetch('seed')).fetch(:temperature), :>, 0
      assert_equal 0.0, session.state.dig('snow', 'depth')
      10.times { session.perform('tick') }
      assert_equal 0.0, session.state.dig('snow', 'depth'), 'в тёплом ноябре снег не ложится'
    end
  end

  def test_snow_does_not_appear_without_snowfall_even_in_frost
    base = JSON.parse(SurviveEngine.new_game(123))
    base['entities'] = []
    base['hostiles'] = []
    depth_after = lambda do |ambient, snowing:|
      state = JSON.parse(JSON.generate(base))
      state['snow'] = { 'depth' => 0.0 }
      context = {
        'temperature' => ambient, 'ambient_temperature' => ambient, 'frozen' => false,
        'snow_target' => 0.85, 'snowing' => snowing, 'snow_clears' => false, 'rain' => false
      }
      5.times do
        state['climate_context'] = context
        state = JSON.parse(SurviveEngine.game_action(JSON.generate(state), 'tick'))
      end
      state.dig('snow', 'depth')
    end
    assert_equal 0.0, depth_after.call(-10, snowing: false), 'в мороз без снегопада снег не появляется'
    assert_in_delta 5 * 0.003, depth_after.call(-10, snowing: true), 0.001, 'в снегопад растёт понемногу'

    # Стартовый снег апреля быстро тает в тепле, а в мае его нет вовсе.
    with_session(settings: { 'season' => 'Весна', 'month' => 'Апрель' }) do |session, _world|
      before = session.state.dig('snow', 'depth')
      assert_operator before, :>, 0.2, 'в апреле снег ещё лежит с самого старта'
      30.times { session.perform('tick') }
      after = session.state.dig('snow', 'depth')
      assert_operator after, :<, before, 'в тёплом апреле снег тает'
      assert_operator after, :>=, 0.0
    end
    with_session(settings: { 'season' => 'Весна', 'month' => 'Май' }) do |session, _world|
      assert_equal 0.0, session.state.dig('snow', 'depth')
      15.times { session.perform('tick') }
      assert_equal 0.0, session.state.dig('snow', 'depth'), 'в мае снега быть не должно'
    end
  end

  def test_engine_melts_snow_faster_with_temperature_and_instantly_at_ten_degrees
    base = JSON.parse(SurviveEngine.new_game(123))
    base['entities'] = []
    base['hostiles'] = []
    depth_after_tick = lambda do |ambient, rain: false|
      state = JSON.parse(JSON.generate(base))
      state['snow'] = { 'depth' => 0.8 }
      state['climate_context'] = {
        'temperature' => ambient, 'ambient_temperature' => ambient, 'frozen' => false,
        'snow_target' => 0.0, 'snowing' => false, 'snow_clears' => false, 'rain' => rain
      }
      JSON.parse(SurviveEngine.game_action(JSON.generate(state), 'tick')).dig('snow', 'depth')
    end
    assert_in_delta 0.8, depth_after_tick.call(-5), 0.001, 'на морозе снег не тает'
    warm = depth_after_tick.call(2)
    hot = depth_after_tick.call(9)
    assert_in_delta 0.8 - 0.0016 * 2, warm, 0.001
    assert_in_delta 0.8 - 0.0016 * 9, hot, 0.001
    assert_operator hot, :<, warm, 'чем теплее, тем быстрее тает снег'
    assert_in_delta 0.8 - 0.0016 * 5 * 1.8, depth_after_tick.call(5, rain: true), 0.001
    assert_equal 0.0, depth_after_tick.call(10), 'при +10 °C снег тает моментально'
    assert_equal 0.0, depth_after_tick.call(25), 'при жаре снег тает моментально'
  end

  def test_player_step_leaves_footprint_and_snow_survives_reload
    with_session(settings: { 'season' => 'Зима', 'month' => 'Январь' }) do |session, world|
      assert_operator session.state.dig('snow', 'depth'), :>, 0.12, 'зимой снег уже лежит и следы видны'
      moved = nil
      %w[right left down up].each do |direction|
        before = session.state
        begin
          session.perform(direction)
        rescue ArgumentError
          next
        end
        next if session.state.values_at('x', 'y') == before.values_at('x', 'y')

        moved = [direction, session.state]
        break
      end
      assert moved, 'игрок должен суметь сделать шаг'
      direction, state = moved
      code = { 'right' => 0, 'left' => 1, 'down' => 2, 'up' => 3 }.fetch(direction)
      track = state.fetch('snow_tracks').find do |entry|
        entry['k'] == 0 && entry['x'] == state['x'] && entry['y'] == state['y']
      end
      refute_nil track, 'шаг по снегу должен оставлять след'
      assert_equal code, track.fetch('d')

      reloaded = GameSession.new(world)
      assert_equal session.state.fetch('snow'), reloaded.state.fetch('snow')
      assert_equal session.state.fetch('snow_tracks'), reloaded.state.fetch('snow_tracks')
      assert_equal session.state.dig('snow', 'depth'), reloaded.state.dig('snow', 'depth')
    end
  end

  def test_snow_tracks_expire_and_legacy_strings_migrate_to_numeric
    with_session(settings: { 'season' => 'Зима', 'month' => 'Январь' }) do |session, world, dir|
      state = JSON.parse(JSON.generate(session.state))
      state['snow']['tracks'] = [
        { 'x' => 17, 'y' => 8, 'd' => 'right', 'k' => 'player', 't' => 5, 'o' => 1 },
        { 'x' => 18, 'y' => 8, 'd' => 'up', 'k' => 'mob', 't' => 5, 'o' => 0 }
      ]
      state.delete('snow_tracks')
      state['ticks'] = 1000
      SaveDatabase.new(File.join(dir, 'save.sqlite3')).save_state(world.fetch('id'), state)
      session = GameSession.new(world)
      assert_equal [
        { 'x' => 17, 'y' => 8, 'd' => 0, 'k' => 0, 't' => 5, 'o' => 1 },
        { 'x' => 18, 'y' => 8, 'd' => 3, 'k' => 1, 't' => 5, 'o' => 0 }
      ], session.state.fetch('snow_tracks')
      refute session.state.fetch('snow').key?('tracks')
      session.perform('tick')
      refute session.state.fetch('snow_tracks').any? do |track|
        [17, 18].include?(track['x']) && track['y'] == 8 && track['t'] == 5
      end
    end
  end

  def test_old_save_without_snow_layer_is_migrated_from_winter_calendar
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir,
                'settings' => { 'season' => 'Зима', 'month' => 'Январь' } }
      state = JSON.parse(SurviveEngine.new_game(123))
      state.delete('snow')
      state.delete('snow_tracks')
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      time = session.clock.at(session.state.fetch('world_seconds'))
      begin
        assert_in_delta Climate.snow_at(time), session.state.dig('snow', 'depth'), 0.001,
                        'старый зимний сейв без снега получает зимний покров'
        assert_operator session.state.dig('snow', 'depth'), :>, 0.5
        assert_equal [], session.state.fetch('snow_tracks')
        refute session.state.fetch('snow').key?('tracks')
      ensure
        session.close
      end
    end
  end
end
