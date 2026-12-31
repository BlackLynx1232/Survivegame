# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/jit'
require_relative '../lib/worlds_menu'

class JitTest < Minitest::Test
  def setup
    SurviveJit.reset_for_tests!
  end

  def teardown
    SurviveJit.reset_for_tests!
  end

  FakeJit = Struct.new(:enabled, :enable_calls) do
    def enable
      self.enabled = true
      self.enable_calls += 1
    end

    def enabled?
      enabled
    end
  end

  def test_enable_calls_backend_once_and_reports_active
    backend = FakeJit.new(false, 0)
    assert SurviveJit.enable!({ name: 'YJIT', backend: backend })
    assert backend.enabled?
    assert_equal 1, backend.enable_calls
    assert SurviveJit.enabled?
    assert_equal 'YJIT', SurviveJit.name
    assert_includes SurviveJit.label, 'JIT: YJIT вкл'

    # Повторный вызов идемпотентен и не дёргает бэкенд снова.
    assert SurviveJit.enable!({ name: 'YJIT', backend: backend })
    assert_equal 1, backend.enable_calls
  end

  def test_enable_survives_backend_errors
    broken = Object.new
    broken.define_singleton_method(:enable) { raise 'jit boom' }
    broken.define_singleton_method(:enabled?) { true }
    refute SurviveJit.enable!({ name: 'RJIT', backend: broken })
    refute SurviveJit.enabled?
    assert_equal 'jit boom', SurviveJit.last_error
    assert_includes SurviveJit.label, 'JIT:'
  end

  def test_enable_can_be_disabled_by_env
    backend = FakeJit.new(false, 0)
    ENV['SURVIVE_JIT'] = '0'
    refute SurviveJit.enable!({ name: 'YJIT', backend: backend })
    assert_equal 0, backend.enable_calls
  ensure
    ENV.delete('SURVIVE_JIT')
  end

  def test_enable_is_safe_without_backend
    refute SurviveJit.enable!(nil)
    refute SurviveJit.enabled?
    assert_includes SurviveJit.label, 'JIT:'
  end

  def test_opening_world_enables_jit_after_launch
    Dir.mktmpdir do |dir|
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      manager = Struct.new(:worlds).new([{ 'id' => 'world-1' }])
      fake_session = Struct.new(:state).new({ 'health' => 100 })
      menu.instance_variable_set(:@world_manager, manager)
      menu.instance_variable_set(:@selected_world_id, 'world-1')
      calls = 0
      SurviveJit.stub(:enable!, -> { calls += 1; true }) do
        GameSession.stub(:new, fake_session) do
          menu.send(:open_selected_world)
        end
      end
      assert_equal 1, calls, 'JIT должен включаться при входе в мир, а не на старте'
      assert_equal :game, menu.instance_variable_get(:@screen)
    end
  end

  def test_fps_label_shows_single_metric
    menu = WorldsMenu.allocate
    menu.instance_variable_set(:@frame_cost_ms, 1.25)
    menu.instance_variable_set(:@current_fps, 208)
    label = menu.send(:fps_label)
    assert_equal 'FPS: 208', label
    refute_includes label, 'кадр:'
    refute_includes label, 'GPU:'
    refute_includes label, 'CPU'
    refute_includes label, 'JIT'
  end

  def test_jit_is_not_enabled_before_world_opens
    # На старте приложения (до open_selected_world) JIT не включается явно:
    # на сборках Ruby без YJIT/RJIT он и так не активен; проверяем отсутствие
    # побочного включения через наш модуль.
    refute SurviveJit.instance_variable_get(:@active),
           'JIT не должен активироваться до запуска игры'
  end
end
