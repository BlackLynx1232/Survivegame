# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/game_session'
require_relative '../lib/worlds_menu'

class FoliageFxTest < Minitest::Test
  def test_canopy_snow_caps_are_drawn_for_trees_and_bushes
    menu = WorldsMenu.new
    disks = []
    menu.define_singleton_method(:draw_disk) { |*args| disks << args }
    menu.send(:draw_canopy_snow, false, nil, 'tree', 0, 0, 50, 1.0)
    assert_equal 4, disks.length
    assert disks.all? { |disk| disk[3] == WorldsMenu::SNOW_MOUND && disk[4] > 0.5 }
    disks.clear
    menu.send(:draw_canopy_snow, false, nil, 'bush', 0, 0, 50, 0.5)
    assert_equal 3, disks.length
    assert disks.all? { |disk| disk[3] == WorldsMenu::SNOW_MOUND }
    disks.clear
    menu.send(:draw_canopy_snow, false, nil, 'stone', 0, 0, 50, 1.0)
    assert_empty disks, 'камни снег не рисуют'
    menu.send(:draw_canopy_snow, false, nil, 'tree', 0, 0, 50, 0.0)
    assert_empty disks

    menu.instance_variable_set(:@gpu_uvs, { '__disk' => [0.0, 0.0, 1.0, 1.0] })
    list = []
    menu.send(:draw_canopy_snow, true, list, 'tree', 0, 0, 50, 0.8)
    assert_equal 4 * WorldsMenu::GPU_INSTANCE_FLOATS, list.length
    list.clear
    menu.send(:draw_canopy_snow, true, list, 'bush', 0, 0, 50, 0.3)
    assert_equal 3 * WorldsMenu::GPU_INSTANCE_FLOATS, list.length
  end

  def test_fallen_leaves_turn_brown_after_four_days_and_fade_before_vanishing
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    sprites = []
    menu.define_singleton_method(:draw_leaf_sprite) { |*args| sprites << args }
    fresh = { 'x' => 5, 'y' => 5, 'color' => 'red', 'born' => 1900 }
    withered = { 'x' => 6, 'y' => 5, 'color' => 'yellow', 'born' => 1030 }
    expired = { 'x' => 7, 'y' => 5, 'color' => 'orange', 'born' => 50 }
    state = { 'ticks' => 2000, 'fallen_leaves' => [fresh, withered, expired] }
    menu.send(:draw_fallen_leaves, false, nil, state, 50, 0, 0, 0, 10, 0, 10)
    assert_equal 2, sprites.length, 'просроченный лист не рисуется'
    assert_equal 'leaf_red', sprites[0][0]
    assert_equal 'leaf_brown', sprites[1][0]
    assert_operator sprites[1][5], :>, 0.1

    # Через 4 дня (960 тиков) свежий лист тоже становится жухлым.
    state = { 'ticks' => fresh['born'] + 960, 'fallen_leaves' => [fresh] }
    sprites.clear
    menu.send(:draw_fallen_leaves, false, nil, state, 50, 0, 0, 0, 10, 0, 10)
    assert_equal ['leaf_brown'], sprites.map(&:first)

    # GPU-путь тоже рисует опавшие листья инстансами.
    menu.instance_variable_set(:@gpu_uvs, { 'leaf_brown' => [0.0, 0.0, 1.0, 1.0],
                                            'leaf_red' => [0.0, 0.0, 1.0, 1.0] })
    list = []
    state = { 'ticks' => 2000, 'fallen_leaves' => [fresh, withered] }
    menu.send(:draw_fallen_leaves, true, list, state, 50, 0, 0, 0, 10, 0, 10)
    assert_equal 2 * WorldsMenu::GPU_INSTANCE_FLOATS, list.length
  end

  def test_autumn_ticks_leave_fallen_leaves_near_trees_in_world_state
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir,
                'settings' => { 'season' => 'Осень', 'month' => 'Октябрь' } }
      session = GameSession.new(world)
      begin
        assert_equal 'Октябрь', session.clock.at(session.state.fetch('world_seconds'))[:month]
        100.times { session.perform('tick') }
        leaves = session.state.fetch('fallen_leaves', [])
        refute_empty leaves
        trees = session.state.fetch('entities').select { |entity| entity['kind'] == 'tree' }
        refute_empty trees
        leaves.each do |leaf|
          assert_includes %w[yellow orange red], leaf.fetch('color')
          nearest = trees.map { |tree| (tree['x'] - leaf['x']).abs + (tree['y'] - leaf['y']).abs }.min
          assert_operator nearest, :<=, 2, 'опавший лист должен лежать у дерева'
        end
      ensure
        begin
          session.close
        rescue IOError
          nil
        end
      end
    end
  end

  def test_winter_ticks_cover_trees_and_bushes_with_snow
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir,
                'settings' => { 'season' => 'Зима', 'month' => 'Январь' } }
      session = GameSession.new(world)
      begin
        time = session.clock.at(session.state.fetch('world_seconds'))
        assert_equal :snow, Climate.at(time, session.state.fetch('seed'))[:weather]
        20.times { session.perform('tick') }
        covered = session.state.fetch('entities').select do |entity|
          %w[tree bush].include?(entity['kind']) && entity.fetch('snow', 0.0) > 0.1
        end
        refute_empty covered, 'в снегопад снег должен ложиться на деревья и кусты'
        stones = session.state.fetch('entities').select { |entity| entity['kind'] == 'stone' }
        assert stones.all? { |stone| stone.fetch('snow', 0.0).zero? }, 'на камнях снега нет'
      ensure
        begin
          session.close
        rescue IOError
          nil
        end
      end
    end
  end
end
