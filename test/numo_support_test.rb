# frozen_string_literal: true

require 'minitest/autorun'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'
require_relative '../lib/numo_support'

class NumoSupportTest < Minitest::Test
  WINTER_TIME = { season: 'Зима', season_fraction: 1.0 / 3, month: 'Январь', absolute_day: 100,
                  part: 'День', part_index: 1, part_fraction: 0.5 }.freeze

  def build_menu
    menu = WorldsMenu.allocate
    menu.instance_variable_set(:@width, 1300)
    menu.instance_variable_set(:@height, 900)
    menu.instance_variable_set(:@gpu_uvs, { '__disk' => [0.25, 0.0, 0.5, 0.5] })
    menu
  end

  def snow_state
    tracks = Array.new(18) do |index|
      { 'x' => 2 + index % 6, 'y' => 2 + index / 6, 'd' => index % 8,
        'o' => index % 2, 'k' => index.even? ? 0 : 1, 't' => 40 + index }
    end
    tracks << { 'x' => 3, 'y' => 4, 'd' => 'left', 'o' => 1, 'k' => 'player', 't' => 30 }
    tracks << { 'x' => 3, 'y' => 4, 'd' => 'up_right', 'o' => 0, 'k' => 'animal', 't' => 5 }
    { 'seed' => 123, 'water' => [[3, 2, 1]], 'shoreline' => [[4, 2, 1, 32]],
      'snow_tracks' => tracks, 'ticks' => 50, 'snow' => { 'depth' => 0.65 } }
  end

  def test_queue_render_redraw_only_in_game_without_overlay
    canvas = Struct.new(:redraws) do
      def queue_redraw_all
        self.redraws += 1
      end
    end.new(0)
    menu = WorldsMenu.allocate
    menu.canvas = canvas
    menu.instance_variable_set(:@screen, :game)
    assert menu.queue_render_redraw
    assert_equal 1, canvas.redraws
    menu.instance_variable_set(:@game_overlay, :inventory)
    assert menu.queue_render_redraw
    menu.instance_variable_set(:@game_overlay, :pause)
    refute menu.queue_render_redraw
    menu.instance_variable_set(:@game_overlay, nil)
    menu.instance_variable_set(:@sleep, { phase: :spinning })
    refute menu.queue_render_redraw
    menu.instance_variable_set(:@sleep, nil)
    menu.instance_variable_set(:@screen, :menu)
    refute menu.queue_render_redraw
  end

  def snow_layer(menu, state)
    list = []
    menu.send(:build_snow_layer_gpu, list, state, WINTER_TIME, 50.0, 0.0, 0.0, 0, 10, 0, 14)
    list
  end

  def test_environment_variable_disables_numo
    previous = ENV['SURVIVE_NO_NUMO']
    ENV['SURVIVE_NO_NUMO'] = '1'
    refute NumoSupport.enabled?
  ensure
    ENV['SURVIVE_NO_NUMO'] = previous
  end

  def test_ruby_snow_layer_path_builds_instances
    menu = build_menu
    list = NumoSupport.stub(:enabled?, false) { snow_layer(menu, snow_state) }
    assert_operator list.length, :>, WorldsMenu::GPU_INSTANCE_FLOATS * 10
    assert_equal 0, list.length % WorldsMenu::GPU_INSTANCE_FLOATS
  end

  def test_numo_snow_layer_matches_ruby_path
    skip 'Numo::NArray is unavailable' unless NumoSupport.enabled?

    state = snow_state
    ruby_list = NumoSupport.stub(:enabled?, false) { snow_layer(build_menu, state) }
    numo_list = NumoSupport.stub(:enabled?, true) { snow_layer(build_menu, state) }
    assert_equal ruby_list.length, numo_list.length, 'число инстансов совпадает'
    assert_equal ruby_list.map { |value| value.round(5) }.sort,
                 numo_list.map { |value| value.round(5) }.sort,
                 'векторный слой снега даёт те же инстансы'
  end

  def test_huge_world_seed_works_in_numo_snow_noise
    skip 'Numo::NArray is unavailable' unless NumoSupport.enabled?

    state = snow_state
    state['seed'] = 12_345_678_901_234_567
    list = NumoSupport.stub(:enabled?, true) { snow_layer(build_menu, state) }
    assert_operator list.length, :>, WorldsMenu::GPU_INSTANCE_FLOATS * 10
    ruby_list = NumoSupport.stub(:enabled?, false) { snow_layer(build_menu, state) }
    assert_equal ruby_list.map { |value| value.round(5) }.sort,
                 list.map { |value| value.round(5) }.sort,
                 'огромный seed мира даёт те же инстансы, что и Ruby-путь'
  end

  def test_numo_snow_layer_respects_blocked_cells
    skip 'Numo::NArray is unavailable' unless NumoSupport.enabled?

    state = snow_state
    blocked_list = NumoSupport.stub(:enabled?, true) { snow_layer(build_menu, state) }
    state['water'] = []
    state['shoreline'] = []
    open_list = NumoSupport.stub(:enabled?, true) { snow_layer(build_menu, state) }
    assert_operator open_list.length, :>=, blocked_list.length
  end
end
