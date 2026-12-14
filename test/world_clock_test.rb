# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/world_clock'
require_relative '../lib/game_session'

class WorldClockTest < Minitest::Test
  def test_each_start_is_midpoint_of_selected_part_and_selected_month
    WorldClock::SEASONS.each do |season, months|
      months.each do |month|
        WorldClock::PARTS.each do |part|
          clock = WorldClock.new('season' => season, 'month' => month, 'start_time' => part,
                                 'season_durations' => { season => 30 },
                                 'day_durations' => { 'Утро' => 3, 'День' => 9, 'Вечер' => 3, 'Ночь' => 9 })
          time = clock.at(clock.initial_seconds)
          assert_equal [season, month, 1, part], time.values_at(:season, :month, :day, :part)
          assert_in_delta 0.5, time[:part_fraction], 0.06
        end
      end
    end
  end

  def test_day_and_season_wrap_with_unequal_lengths
    clock = WorldClock.new('season_durations' => { 'Весна' => 5 },
                           'day_durations' => { 'Утро' => 1, 'День' => 2, 'Вечер' => 3, 'Ночь' => 4 })
    assert_equal 'Март', clock.at(0)[:month]
    assert_equal 'Апрель', clock.at(2 * 240)[:month]
    assert_equal ['Лето', 'Июнь', 1], clock.at(5 * 240).values_at(:season, :month, :day)
    weights = clock.at(0).fetch(:part_weights)
    centers = weights.each_index.map { |i| ((weights.take(i).sum + weights[i] / 2) * 240).round }
    assert_equal WorldClock::PARTS, centers.map { |seconds| clock.at(seconds)[:part] }
    assert_equal clock.at(0)[:part], clock.at(240)[:part]
    assert_raises(ArgumentError) { clock.at(-1) }
  end

  def test_seasonal_day_weights_change_gradually_and_preserve_full_day
    clock = WorldClock.new({})
    4.times do |season|
      day = season * 30 + 15
      weights = clock.at(day * 240).fetch(:part_weights)
      assert_equal season, weights.each_with_index.max_by(&:first).last
      assert_in_delta 1.0, weights.sum, 0.000001
      assert weights.all?(&:positive?)
    end
    year = (0...120).map { |day| clock.at(day * 240).fetch(:part_weights) }
    assert year.each_cons(2).all? { |a, b| a.zip(b).all? { |x, y| (x - y).abs <= 0.019 } }
    assert year.last.zip(year.first).all? { |x, y| (x - y).abs <= 0.019 }
    refute_equal year[0], year[1]
    refute_equal year[0], year[10]
    biased = WorldClock.new('day_durations' => { 'Утро' => 18, 'День' => 6, 'Вечер' => 6, 'Ночь' => 6 })
    assert_operator biased.at(15 * 240)[:part_weights][0], :>, year[15][0]
  end

  def test_calendar_advances_across_seasons_and_reopens
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir,
                'settings' => { 'season' => 'Зима', 'month' => 'Февраль',
                                'season_durations' => { 'Зима' => 3 } } }
      session = GameSession.new(world)
      state = JSON.parse(JSON.generate(session.state))
      clock = session.clock
      winter_start = 90 * WorldClock::DAY_SECONDS
      state['world_seconds'] = winter_start + 3 * WorldClock::DAY_SECONDS - 1
      database = SaveDatabase.new(File.join(dir, 'save.sqlite3'))
      database.save_state(world['id'], state)
      session = GameSession.new(world)
      assert_equal 'Зима', clock.at(session.state['world_seconds'])[:season]
      session.perform('tick')
      assert_equal ['Весна', 'Март', 1], clock.at(session.state['world_seconds']).values_at(:season, :month, :day)
      assert_equal session.state['world_seconds'], GameSession.new(world).state['world_seconds']
    end
  end
end
