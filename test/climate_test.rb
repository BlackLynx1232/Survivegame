# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/climate'
require_relative '../lib/game_session'

class ClimateTest < Minitest::Test
  def month(index, fraction = 0)
    { season: %w[Весна Лето Осень Зима][index / 3], season_fraction: (index % 3 + fraction) / 3.0 }
  end

  def test_temperature_peaks_and_smooth_transition
    # Зима падает до −20 °C в середине января, лето — как в Саудовской Аравии:
    # июль самый жаркий (около +50 °C), июнь и август — края лета.
    assert_in_delta(-20, Climate.at(month(10, 0.5))[:temperature], 0.001)
    assert_operator Climate.at(month(10, 0.5))[:temperature], :<, -15, 'январь должен быть смертельно холодным'
    # 1 декабря и конец февраля — классические около −5 °C, но после 1 декабря
    # температура резко падает.
    assert_in_delta(-5.29, Climate.at(month(9))[:temperature], 0.01)
    assert_in_delta(-5.29, Climate.base_temperature_at(12.0), 0.01)
    assert_in_delta(-5.3, Climate.at(month(11, 0.99))[:temperature], 0.2)
    assert_operator Climate.at(month(10))[:temperature], :<, -15, 'после декабря резко холодает'
    assert_in_delta 50, Climate.at(month(4, 0.5))[:temperature], 0.001
    assert_operator Climate.at(month(4, 0.5))[:temperature], :>, Climate::OVERHEAT_TEMPERATURE,
                    'июль должен быть смертельно жарким'
    # 1 июня — уже +25 °C (порог перегрева), 10 августа — снова +25 °C.
    assert_in_delta 25, Climate.at(month(3))[:temperature], 0.001
    assert_in_delta Climate::OVERHEAT_TEMPERATURE, Climate.at(month(3))[:temperature], 0.001
    assert_in_delta 25, Climate.at(month(5, 0.9))[:temperature], 0.2
    # Последний день мая и начало сентября остаются классическими +22 °C.
    assert_in_delta 22, Climate.at(month(2, 0.9))[:temperature], 0.6
    assert_in_delta 22.29, Climate.at(month(6))[:temperature], 0.01
    assert_in_delta 18.25, Climate.at(month(2, 0.5))[:temperature], 0.001
    assert_in_delta 18.25, Climate.at(month(6, 0.5))[:temperature], 0.001
    12.times do |index|
      left = Climate.at(month(index, 0.99999))[:temperature]
      right = Climate.at(month((index + 1) % 12))[:temperature]
      assert_in_delta left, right, 0.001
    end

    def test_paired_months_have_equal_midpoints_and_mirrored_temperatures
      # Края лета (июнь и август) больше не зеркальны: 1 июня +25 °C, а к концу
      # августа температура плавно возвращается к сентябрьским +22 °C.
      [[9, 11], [8, 0], [7, 1], [6, 2]].each do |autumn, spring|
        assert_in_delta Climate.at(month(autumn, 0.5))[:temperature],
                        Climate.at(month(spring, 0.5))[:temperature], 0.0001
        [0.1, 0.25, 0.75, 0.9].each do |fraction|
          assert_in_delta Climate.at(month(autumn, fraction))[:temperature],
                          Climate.at(month(spring, 1 - fraction))[:temperature], 0.0001
        end
      end
      temperatures = (0...12).map { |index| Climate.at(month(index, 0.5))[:temperature] }
      assert_operator temperatures[9], :<, temperatures[8]
      assert_operator temperatures[8], :<, temperatures[7]
      assert_operator temperatures[7], :<, temperatures[6]
      assert_operator temperatures[6], :<, temperatures[5]
    end
  end

  def test_calendar_changes_and_precipitation
    # Осень: в начале сентября листва зелёная, к октябрю желтеет и краснеет.
    assert_operator Climate.at(month(6))[:autumn], :<, 0.1
    assert_operator Climate.at(month(6, 0.5))[:autumn], :>, Climate.at(month(6))[:autumn]
    assert_operator Climate.at(month(7))[:autumn], :>, 0.5
    assert_operator Climate.at(month(7))[:leaves], :>, 0.85
    assert_in_delta 1, Climate.at(month(5, 0.5))[:leaves], 0.001
    # В октябре листва опадает постепенно, а не разом.
    assert_operator Climate.at(month(7, 0.25))[:leaves], :>, Climate.at(month(7, 0.5))[:leaves]
    assert_operator Climate.at(month(7, 0.5))[:leaves], :>, Climate.at(month(7, 0.75))[:leaves]
    assert_operator Climate.at(month(7, 0.5))[:leaves], :>, 0.3
    assert_operator Climate.at(month(7, 0.9))[:leaves], :<, 0.25
    assert_operator Climate.at(month(8))[:leaves], :<, 0.2
    assert_equal 0, Climate.at(month(9))[:leaves]
    assert_operator Climate.at(month(7, 0.5))[:falling_leaves], :>, 0
    assert_operator Climate.at(month(7, 0.9))[:falling_leaves], :>, Climate.at(month(7, 0.5))[:falling_leaves]
    assert_operator Climate.at(month(8, 0.5))[:ground_leaves], :>, 0.5
    # Весна: в апреле листва возвращается постепенно, к маю — полный объём.
    assert_in_delta 0, Climate.at(month(1))[:leaves], 0.001
    assert_operator Climate.at(month(1, 0.5))[:leaves], :>, 0.2
    assert_operator Climate.at(month(2))[:leaves], :>, 0.6
    assert_operator Climate.at(month(2, 0.5))[:leaves], :>, 0.8
    assert_in_delta 1, Climate.at(month(3))[:leaves], 0.001
    assert_operator Climate.at(month(1))[:buds], :>, 0
    assert_operator Climate.at(month(2))[:buds], :>, Climate.at(month(1))[:buds]
    assert_operator Climate.at(month(4))[:drought], :>, Climate.at(month(3))[:drought]
    # Осень ветренее лета.
    assert_operator Climate.at(month(7))[:wind], :>, Climate.at(month(4))[:wind]
    # Лето сухое: ни одного дождя за июнь, июль и август.
    [3, 4, 5].each do |summer|
      100.times do |day|
        assert_equal :clear, Climate.at(month(summer).merge(absolute_day: day))[:weather],
                     "лето без дождей: месяц #{summer}, день #{day}"
      end
    end
    # Снег: в ноябре ложится только после морозов, в декабре уже лежит.
    assert_in_delta 0, Climate.at(month(8))[:snow], 0.001
    assert_operator Climate.at(month(8, 0.8))[:snow], :>, 0.2
    assert_operator Climate.at(month(9))[:snow], :>, 0.5
    assert_equal 1, Climate.at(month(11))[:snow]
    assert_operator Climate.at(month(10))[:ice], :>=, 0.65
    assert_operator Climate.at(month(0, 0.5))[:snow], :<, 1
    100.times do |day|
      assert_equal :clear, Climate.at(month(4).merge(absolute_day: day))[:weather]
      refute_equal :snow, Climate.at(month(7).merge(absolute_day: day))[:weather]
    end
    assert_includes (0...100).map { |day| Climate.at(month(1).merge(absolute_day: day))[:weather] }, :rain
    assert_includes (0...100).map { |day| Climate.at(month(10).merge(absolute_day: day))[:weather] }, :snow
    assert_includes (0...100).map { |day| Climate.at(month(9).merge(absolute_day: day))[:weather] }, :snow
  end

  def test_snow_cover_follows_calendar
    # Октябрь — снега нет.
    assert_in_delta 0, Climate.at(month(7, 0.9))[:snow], 0.001
    # Ноябрь — снег ложится только после перехода температуры ниже нуля.
    assert_in_delta 0, Climate.at(month(8))[:snow], 0.001
    assert_operator Climate.at(month(8, 0.5))[:snow], :>, 0
    assert_operator Climate.at(month(8, 0.5))[:snow], :<, 0.2
    assert_operator Climate.at(month(8, 0.7))[:snow], :>, Climate.at(month(8, 0.5))[:snow]
    # Декабрь — снег уже лежит и растёт к январю.
    assert_in_delta 0.55, Climate.at(month(9))[:snow], 0.001
    assert_operator Climate.at(month(9, 0.5))[:snow], :>, 0.65
    # Январь — плотный слой, февраль — максимум.
    assert_in_delta 0.85, Climate.at(month(10))[:snow], 0.001
    assert_operator Climate.at(month(10, 0.5))[:snow], :>, 0.9
    assert_equal 1, Climate.at(month(11))[:snow]
    # Март и апрель — активное таяние, май — снега нет.
    assert_in_delta 0.725, Climate.at(month(0, 0.5))[:snow], 0.001
    assert_in_delta 0.225, Climate.at(month(1, 0.5))[:snow], 0.001
    assert_in_delta 0, Climate.at(month(1, 0.999))[:snow], 0.001
    assert_equal 0, Climate.at(month(2))[:snow]
  end

  def test_cold_exposure_and_world_year_survive_reload
    Dir.mktmpdir do |dir|
      settings = { 'season' => 'Зима', 'month' => 'Январь' }
      world = { 'id' => '000000000000007b', 'directory' => dir, 'settings' => settings }
      session = GameSession.new(world)
      assert_equal 0, session.clock.at(session.state['world_seconds'])[:year]
      14.times { session.perform('tick') }
      assert_equal 100, session.state['health']
      assert_equal 14, GameSession.new(world).state['climate_exposure']
      session = GameSession.new(world)
      session.perform('tick')
      assert_equal 98, session.state['health']
      assert_equal 15, GameSession.new(world).state['climate_exposure']
      clock = session.clock
      january = 100 * WorldClock::DAY_SECONDS
      assert_equal(-1, clock.at(january - 1)[:year])
      assert_equal 0, clock.at(january)[:year]
      assert_equal 1, clock.at(january + 120 * WorldClock::DAY_SECONDS)[:year]
    end
  end
end
