# frozen_string_literal: true

require 'minitest/autorun'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'
require_relative '../lib/cairo_draw'

# Свет костров и факела не мерцает и не пересоздаётся каждый кадр:
# радиусы постоянные, источники и маска света кэшируются до реальных изменений.
class LightingStabilityTest < Minitest::Test
  def build_menu
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    menu.instance_variable_set(:@game_viewport, [50, 0, 0])
    menu
  end

  def test_campfire_and_torch_light_radii_are_constant_and_cached
    menu = build_menu
    state = { 'x' => 4, 'y' => 3, 'fires' => [{ 'x' => 6, 'y' => 4, 'lit' => true }] }
    holder = Struct.new(:torch) do
      def holding_torch?
        torch
      end
    end
    menu.instance_variable_set(:@game_session, holder.new(true))
    first = menu.send(:campfire_lights, state)
    assert_equal 2, first.length
    radii = first.map(&:last)
    assert_in_delta 50 * WorldsMenu::TORCH_LIGHT_RADIUS, radii[0], 0.001
    assert_in_delta 50 * WorldsMenu::CAMPFIRE_LIGHT_RADIUS, radii[1], 0.001

    # Свет факела и костра больше не «дышит»: радиусы одинаковы в любой момент
    # времени, а сам массив источников переиспользуется между кадрами.
    10.times do
      sleep 0.002
      lights = menu.send(:campfire_lights, state)
      assert_same first, lights, 'свет не пересоздаётся, пока состояние и камера не изменились'
      assert_equal radii, lights.map(&:last), 'радиусы света стабильны, без мерцания'
    end
  end

  def test_campfire_lights_cache_invalidates_when_camera_or_state_changes
    menu = build_menu
    state = { 'fires' => [{ 'x' => 2, 'y' => 3, 'lit' => true }] }
    first = menu.send(:campfire_lights, state)
    assert_equal 1, first.length

    menu.instance_variable_set(:@game_viewport, [50, 10, 0])
    moved = menu.send(:campfire_lights, state)
    refute_same first, moved
    assert_in_delta first.first[0] + 10, moved.first[0], 0.001

    unlit = { 'fires' => [{ 'x' => 2, 'y' => 3, 'lit' => false }] }
    assert_empty menu.send(:campfire_lights, unlit)
  end

  def test_gpu_night_parameters_are_sent_once_until_lighting_changes
    menu = build_menu
    state = { 'seed' => 0, 'fires' => [{ 'x' => 4, 'y' => 3, 'lit' => true }] }
    captured = []
    capture = ->(*args) { captured << args; true }
    SurviveEngine.stub(:renderer_set_night, capture) do
      menu.send(:emit_gpu_night_parameters, state, 0.96)
      menu.send(:emit_gpu_night_parameters, state, 0.96)
      assert_equal 1, captured.length, 'uniform ночи не пересылается каждый кадр'
      assert_equal 3, captured.first.last.length

      menu.send(:emit_gpu_night_parameters, state, 0.5)
      assert_equal 2, captured.length, 'изменение затемнения отправляет параметры заново'
    end
  end

  def test_cairo_darkness_reuses_light_pattern_between_frames
    skip 'native Cairo is unavailable' unless Platform.native_cairo?

    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 120)
    menu.instance_variable_set(:@height, 90)
    menu.instance_variable_set(:@game_viewport, [50, 0, 0])
    state = { 'fires' => [{ 'x' => 2, 'y' => 1, 'lit' => true }] }
    CairoDraw.reset_light_pattern
    CairoDraw.with_offscreen_surface(120, 90) do |context|
      menu.instance_variable_set(:@draw_context, context)
      CairoDraw.rectangle(context, 0, 0, 120, 90, { r: 255, g: 255, b: 255, a: 1.0 })
      menu.send(:draw_night_darkness, state, 0.96)
      pixels = CairoDraw.pixels(context, 120, 90)
      pattern = CairoDraw.instance_variable_get(:@light_pattern_cache)
      refute_nil pattern

      # Повторный кадр использует ту же маску света и даёт идентичные пиксели.
      CairoDraw.rectangle(context, 0, 0, 120, 90, { r: 255, g: 255, b: 255, a: 1.0 })
      menu.send(:draw_night_darkness, state, 0.96)
      assert_same pattern, CairoDraw.instance_variable_get(:@light_pattern_cache)
      assert_equal pixels, CairoDraw.pixels(context, 120, 90), 'кадр не мерцает'
    end
  ensure
    CairoDraw.reset_light_pattern
  end
end
