# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class ZoomTest < Minitest::Test
  Canvas = Struct.new(:redraws) do
    def queue_redraw_all
      self.redraws += 1
    end
  end

  def build_menu(overlay: nil, sleep: nil)
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    menu.instance_variable_set(:@screen, :game)
    menu.instance_variable_set(:@game_overlay, overlay)
    menu.instance_variable_set(:@sleep, sleep)
    menu.instance_variable_set(:@game_session, Struct.new(:state).new({ 'health' => 100 }))
    menu.canvas = Canvas.new(0)
    menu
  end

  def test_z_toggles_between_normal_view_and_double_range_out
    menu = build_menu
    assert_in_delta 1.0, menu.zoom_scale, 1e-9

    # Первое нажатие Z отдаляет камеру до предела: плитка вдвое меньше,
    # поэтому вокруг видно в 2 раза дальше.
    assert menu.handle_key({ key: 'z', modifiers: [] })
    assert_in_delta 1.0, menu.zoom_target, 1e-9
    assert_in_delta 0.5, menu.zoom_scale(1.0), 1e-9

    # Автоповтор удерживаемой клавиши не переключает зум обратно.
    assert menu.handle_key({ key: 'z', modifiers: [] })
    assert_in_delta 1.0, menu.zoom_target, 1e-9

    # После отпускания Z следующее нажатие возвращает обычный обзор.
    menu.handle_key_up({ key: 'z', modifiers: [] })
    assert menu.handle_key({ key: 'z', modifiers: [] })
    assert_in_delta 0.0, menu.zoom_target, 1e-9
    assert_in_delta 1.0, menu.zoom_scale(0.0), 1e-9
  end

  def test_mouse_wheel_zooms_out_and_in_within_limits
    menu = build_menu
    steps = WorldsMenu::ZOOM_WHEEL_STEP

    # Колесо вниз (steps = 1) отдаляет, вверх (steps = -1) приближает.
    menu.handle_mouse_wheel(400, 300, 1)
    assert_in_delta steps, menu.zoom_target, 1e-9
    menu.handle_mouse_wheel(400, 300, 1)
    assert_in_delta steps * 2, menu.zoom_target, 1e-9

    # Дальше предела обзор не уходит — максимум в 2 раза дальше.
    20.times { menu.handle_mouse_wheel(400, 300, 1) }
    assert_in_delta 1.0, menu.zoom_target, 1e-9
    assert_in_delta 0.5, menu.zoom_scale(menu.zoom_target), 1e-9

    30.times { menu.handle_mouse_wheel(400, 300, -1) }
    assert_in_delta 0.0, menu.zoom_target, 1e-9
    assert_in_delta 1.0, menu.zoom_scale, 1e-9
  end

  def test_zoom_animates_smoothly_towards_target
    menu = build_menu
    menu.handle_mouse_wheel(400, 300, 1)
    10.times { menu.handle_mouse_wheel(400, 300, 1) }
    assert_in_delta 1.0, menu.zoom_target, 1e-9

    now = 0.0
    menu.update_zoom(now)
    now += 1.0 / 30
    menu.update_zoom(now)
    partial = menu.zoom_level
    assert_operator partial, :>, 0.0
    assert_operator partial, :<, 1.0

    120.times do
      now += 1.0 / 30
      menu.update_zoom(now)
    end
    assert_in_delta 1.0, menu.zoom_level, WorldsMenu::ZOOM_EPSILON
  end

  def test_zoom_is_ignored_while_paused_or_sleeping
    paused = build_menu(overlay: :pause)
    paused.handle_mouse_wheel(400, 300, 1)
    assert_in_delta 0.0, paused.zoom_target, 1e-9
    paused.handle_key({ key: 'z', modifiers: [] })
    assert_in_delta 0.0, paused.zoom_target, 1e-9

    sleeping = build_menu
    sleeping.instance_variable_set(:@sleep, { tent: [1, 1], phase: :darkening,
                                             started_at: 0.0, from_seconds: 0, to_seconds: 240,
                                             display_seconds: 0, fast_forwarded: false })
    sleeping.handle_mouse_wheel(400, 300, 1)
    assert_in_delta 0.0, sleeping.zoom_target, 1e-9
  end

  def test_draw_uses_zoom_scale_and_keeps_player_centered
    menu = build_menu
    menu.instance_variable_set(:@zoom_level, 1.0)
    menu.instance_variable_set(:@zoom_target, 1.0)
    state = {
      'x' => 10, 'y' => 5,
      'entities' => [{ 'kind' => 'stone', 'x' => 10, 'y' => 6 }],
      'water' => [], 'shoreline' => [], 'drops' => []
    }
    menu.instance_variable_set(:@game_session, Struct.new(:state).new(state))
    menu.define_singleton_method(:mob_visual_position) { |entity, _| entity.values_at('x', 'y') }
    menu.define_singleton_method(:player_sprite) { |_| 'player_down_idle' }
    menu.define_singleton_method(:path) { |&block| instance_eval(&block) }
    menu.define_singleton_method(:rectangle) { |*, &_| }
    menu.define_singleton_method(:fill) { |*| }
    menu.define_singleton_method(:draw_disk) { |*| }
    menu.define_singleton_method(:draw_game_sprite) { |*| }
    menu.define_singleton_method(:draw_game_hud) { |_| }
    menu.define_singleton_method(:draw_world_clocks) { |_| }
    menu.define_singleton_method(:draw_world_lighting) { |*, **_| }
    menu.define_singleton_method(:draw_climate_vignette) { |_| }
    menu.define_singleton_method(:draw_sleep_overlay) { |*, **_| }
    menu.send(:draw_game_screen)

    base_tile = [800 / 18.0, 600 / 11.0, 35].max
    tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
    assert_in_delta base_tile * 0.5, tile, 1e-6
    assert_in_delta 400 - (10 + 0.5) * tile, map_x, 1e-6
    assert_in_delta 300 - (5 + 0.5) * tile, map_y, 1e-6

    # Без зума плитка обычная — обзор в 2 раза меньше, чем на максимуме.
    menu.instance_variable_set(:@zoom_level, 0.0)
    menu.instance_variable_set(:@zoom_target, 0.0)
    menu.send(:draw_game_screen)
    normal_tile = menu.instance_variable_get(:@game_viewport).first
    assert_in_delta base_tile, normal_tile, 1e-6
    assert_in_delta 2.0, normal_tile / tile, 1e-6
  end
end
