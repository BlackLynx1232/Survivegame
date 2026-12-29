# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/climate'
require_relative '../lib/game_session'
require_relative '../lib/worlds_menu'

class CampfireWarmthTest < Minitest::Test
  def with_session
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir,
                'settings' => { 'season' => 'Зима', 'month' => 'Январь' } }
      yield GameSession.new(world)
    end
  end

  def state_with_fire(session, lit: true, distance: 1)
    state = session.state
    x = state.fetch('x')
    y = state.fetch('y')
    state.merge('fires' => [{ 'x' => x + distance, 'y' => y, 'lit' => lit, 'cooking' => nil }])
  end

  def test_lit_campfire_warms_player_temperature
    with_session do |session|
      state = state_with_fire(session, lit: true)
      ambient = session.send(:ambient_temperature, state)
      assert_operator ambient, :<, 0
      session.instance_variable_set(:@player_temperature, ambient)

      session.send(:update_player_temperature!, state)
      assert_operator session.player_temperature, :>, ambient

      30.times { session.send(:update_player_temperature!, state) }
      assert_operator session.player_temperature, :>=, GameSession::CAMPFIRE_COMFORT_TEMPERATURE
    end
  end

  def test_unlit_or_distant_campfire_does_not_warm_player
    with_session do |session|
      ambient = session.send(:ambient_temperature)
      session.instance_variable_set(:@player_temperature, ambient)

      unlit = state_with_fire(session, lit: false)
      session.send(:update_player_temperature!, unlit)
      assert_in_delta ambient, session.player_temperature, 0.001

      far = state_with_fire(session, lit: true, distance: 5)
      session.send(:update_player_temperature!, far)
      assert_in_delta ambient, session.player_temperature, 0.001
    end
  end

  def test_player_cools_toward_ambient_without_fire
    with_session do |session|
      session.instance_variable_set(:@player_temperature, 20.0)
      session.send(:update_player_temperature!, session.state)
      assert_operator session.player_temperature, :<, 20.0
    end
  end

  def test_lighting_draws_glow_only_for_lit_campfires
    require 'glimmer-dsl-libui'
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    menu.instance_variable_set(:@game_viewport, [50, 0, 0])
    day = (0..100).find do |d|
      Climate.at({ season: 'Осень', season_fraction: 0.5, absolute_day: d }, 0)[:weather] == :clear
    end
    time = { season: 'Осень', season_fraction: 0.5, part_index: 3, part_fraction: 0,
             absolute_day: day }
    menu.define_singleton_method(:clock_data) { |_| time }
    menu.define_singleton_method(:rectangle) { |*, &_| }
    disks = []
    menu.define_singleton_method(:draw_disk) { |*args| disks << args }

    menu.send(:draw_world_lighting, { 'seed' => 0, 'fires' => [] })
    assert_empty disks

    menu.send(:draw_world_lighting,
              { 'seed' => 0, 'fires' => [{ 'x' => 0, 'y' => 0, 'lit' => false }] })
    assert_empty disks

    menu.send(:draw_world_lighting,
              { 'seed' => 0, 'fires' => [{ 'x' => 0, 'y' => 0, 'lit' => true }] })
    refute_empty disks
    assert_includes disks.map { |entry| entry[3] }, [255, 168, 80]
  end

  def test_campfire_light_radius_is_doubled_and_evening_is_dark
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    menu.instance_variable_set(:@game_viewport, [50, 0, 0])
    menu.define_singleton_method(:rectangle) { |*, &_| }
    menu.define_singleton_method(:draw_disk) { |*| }
    menu.define_singleton_method(:draw_leaf_sprite) { |*| }
    day = (0..100).find do |d|
      Climate.at({ season: 'Осень', season_fraction: 0.5, absolute_day: d }, 0)[:weather] == :clear
    end
    alphas = { day: 1, evening: 2, morning: 0, night: 3 }.to_h do |name, part|
      darkness = nil
      menu.define_singleton_method(:fill_rectangle) do |_x, _y, width, height, _shade, value|
        darkness = value if width == 800 && height == 600
      end
      time = { season: 'Осень', season_fraction: 0.5, part_index: part, part_fraction: 0,
               absolute_day: day }
      menu.define_singleton_method(:clock_data) { |_| time }
      menu.send(:draw_world_lighting, { 'seed' => 0, 'fires' => [] })
      [name, darkness]
    end
    assert_nil alphas[:day], 'днём затемнения нет'
    assert_operator alphas[:evening], :>, 0, 'вечером уже сумерки'
    assert_operator alphas[:night], :>, alphas[:evening], 'ночью темнее всего'
    assert_in_delta 0.96, alphas[:night], 0.001
    assert_in_delta 0.60, alphas[:morning], 0.001

    lights = menu.send(:campfire_lights,
                       { 'fires' => [{ 'x' => 2, 'y' => 3, 'lit' => true },
                                     { 'x' => 4, 'y' => 3, 'lit' => false }] })
    assert_equal 1, lights.length, 'светит только горящий костёр'
    assert_in_delta 50 * WorldsMenu::CAMPFIRE_LIGHT_RADIUS, lights.first.last, 0.05 * 50 * WorldsMenu::CAMPFIRE_LIGHT_RADIUS
    assert_operator WorldsMenu::CAMPFIRE_LIGHT_RADIUS, :>=, 10.0
  end
end
