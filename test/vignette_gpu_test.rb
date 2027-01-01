# frozen_string_literal: true

require 'minitest/autorun'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

# Эффект перегрева/замерзания на GPU: параметры рамки уходят в шейдер один раз
# при изменении эффекта, а на GPU-кадре CPU её вообще не рисует.
class VignetteGpuTest < Minitest::Test
  def build_menu(state, temperature)
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    menu.instance_variable_set(:@screen, :game)
    session = Struct.new(:state, :player_temperature, :clock).new(state, temperature, WorldClock.new({}))
    menu.instance_variable_set(:@game_session, session)
    menu
  end

  def heat_state(exposure)
    { 'seed' => 0, 'world_seconds' => 240 * 100, 'climate_exposure' => exposure }
  end

  def test_gpu_vignette_parameters_are_sent_once_until_effect_changes
    state = heat_state(30)
    menu = build_menu(state, 40.0)
    captured = []
    capture = ->(*args) { captured << args; true }
    SurviveEngine.stub(:renderer_set_vignette, capture) do
      menu.send(:prepare_gpu_vignette, state)
      menu.send(:prepare_gpu_vignette, state)
      assert_equal 1, captured.length, 'uniform эффекта не пересылается каждый кадр'
      red, _green, blue, alpha, frost = captured.first
      assert_in_delta 246 / 255.0, red, 1e-6
      assert_in_delta 29 / 255.0, blue, 1e-6
      assert_in_delta 0.5, alpha, 1e-6
      refute frost

      # Рост exposure меняет силу — параметры уходят один раз на изменение.
      menu.send(:prepare_gpu_vignette, heat_state(45))
      assert_equal 2, captured.length
      assert_in_delta 0.75, captured.last[3], 1e-6

      # На максимуме силы эффект больше не пересылается.
      menu.send(:prepare_gpu_vignette, heat_state(90))
      assert_equal 2, captured.length

      # Замерзание — голубой цвет и шипы ещё и сверху.
      menu.instance_variable_set(:@game_session,
                                 Struct.new(:state, :player_temperature, :clock)
                                   .new(state, -10.0, WorldClock.new({})))
      menu.send(:prepare_gpu_vignette, heat_state(60))
      assert_equal 3, captured.length
      assert_in_delta 171 / 255.0, captured.last[0], 1e-6
      assert captured.last[4]

      # Без эффекта параметры выключаются один раз, дальше uniform не трогается.
      menu.send(:prepare_gpu_vignette, heat_state(0))
      menu.send(:prepare_gpu_vignette, heat_state(0))
      assert_equal 4, captured.length
      assert_equal [0.0, 0.0, 0.0, 0.0, false], captured.last
    end
  end

  def test_scaled_interface_keeps_vignette_on_gpu_only_when_engine_can_scale_it
    state = heat_state(30)
    menu = build_menu(state, 40.0)
    previous = UiScale.factor
    UiScale.factor = 1.6
    captured = []
    SurviveEngine.stub(:renderer_set_vignette, ->(*args) { captured << args }) do
      menu.stub(:gpu_vignette_supported?, false) { menu.send(:prepare_gpu_vignette, state) }
      menu.send(:prepare_gpu_vignette, state) if SurviveEngine.respond_to?(:renderer_set_ui_scale)
    end
    assert_equal [0.0, 0.0, 0.0, 0.0, false], captured.first
    assert_in_delta 0.5, captured.last[3], 1e-6 if SurviveEngine.respond_to?(:renderer_set_ui_scale)
  ensure
    UiScale.factor = previous
  end

  def test_gpu_frame_skips_cpu_vignette_and_fallback_keeps_drawing
    state = heat_state(30)
    menu = build_menu(state, 40.0)
    calls = []
    menu.define_singleton_method(:rectangle) { |*args, **_options, &_block| calls << [:rect, args] }
    menu.define_singleton_method(:path) { |&_block| calls << [:path] }
    menu.define_singleton_method(:figure) { |*| }
    menu.define_singleton_method(:line) { |*| }
    menu.define_singleton_method(:closed) { |*| }
    menu.define_singleton_method(:fill) { |*| }
    menu.define_singleton_method(:rgb) { |*| nil }

    menu.instance_variable_set(:@gpu_vignette_frame, true)
    menu.send(:draw_climate_vignette, state)
    assert_empty calls, 'на GPU-кадре CPU-рамка не рисуется'

    menu.instance_variable_set(:@gpu_vignette_frame, false)
    menu.send(:draw_climate_vignette, state)
    refute_empty calls, 'без GPU эффект рисуется на CPU как раньше'
    assert_operator calls.count { |entry| entry.first == :rect }, :>=, 20
  end
end
