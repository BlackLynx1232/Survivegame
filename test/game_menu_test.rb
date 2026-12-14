# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class GameMenuTest < Minitest::Test
  def test_play_button_opens_selected_world_and_saves_keyboard_movement
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      manager = Object.new
      manager.define_singleton_method(:worlds) { [world] }
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      menu.instance_variable_set(:@world_manager, manager)
      menu.instance_variable_set(:@selected_world_id, world.fetch('id'))
      menu.instance_variable_set(:@screen, :worlds)
      menu.instance_variable_set(:@width, 1300)
      menu.instance_variable_set(:@height, 900)
      buttons = {}
      menu.define_singleton_method(:panel) { |*| }
      menu.define_singleton_method(:draw_text) { |*args, **options| }
      menu.define_singleton_method(:draw_world_cards) { |*| }
      menu.define_singleton_method(:button) do |label, *args, **options, &action|
        buttons[label] = { disabled: options.fetch(:disabled, false), action: action }
      end

      menu.send(:draw_worlds_screen)
      refute buttons.fetch('Играть').fetch(:disabled)
      buttons.fetch('Играть').fetch(:action).call
      assert_equal :game, menu.instance_variable_get(:@screen)
      assert menu.handle_key(key: 'd', ext_key: nil)
      session = GameSession.new(world)
      assert_equal 17, session.state.fetch('x')

      menu.define_singleton_method(:rectangle) { |*args, &block| }
      menu.define_singleton_method(:draw_disk) { |*args| }
      menu.define_singleton_method(:draw_game_sprite) { |*args| }
      menu.define_singleton_method(:path) { |&block| }
      menu.send(:draw_game_screen)
      refute buttons.key?('Собрать')
      refute buttons.key?('Создать топор')
    end
  end

  def test_pause_blocks_actions_and_rebinding_persists
    Dir.mktmpdir do |dir|
    path = File.join(dir, 'config', 'controls.json')
    world = { 'id' => '000000000000007b', 'directory' => dir }
    menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: path))
    session = GameSession.new(world)
    menu.instance_variable_set(:@game_session, session)
    menu.instance_variable_set(:@screen, :game)
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 480)
    menu.define_singleton_method(:rectangle) { |*args, &block| }
    menu.define_singleton_method(:draw_disk) { |*args| }
    menu.define_singleton_method(:draw_game_sprite) { |*args| }
    menu.define_singleton_method(:path) { |&block| }
    menu.define_singleton_method(:draw_text) { |*args, **options| }

    menu.draw(area_width: 800, area_height: 480)
    assert menu.handle_key(ext_key: :escape)
    original = Marshal.load(Marshal.dump(session.state))
    menu.handle_key(key: 'd')
    menu.handle_click(20, 430)
    assert_equal original, session.state

    menu.draw(area_width: 800, area_height: 480)
    assert_equal 3, menu.instance_variable_get(:@hit_targets).length
    menu.handle_click(400, 250)
    assert_equal :controls, menu.instance_variable_get(:@game_overlay)
    menu.draw(area_width: 800, area_height: 480)
    targets = menu.instance_variable_get(:@hit_targets)
    targets.first.fetch(:action).call
    assert menu.handle_key(key: 'x')
    assert_equal 'x', KeyBindings.new(path: path).bindings.fetch('up')
    menu.handle_key(ext_key: :escape)
    assert_equal :pause, menu.instance_variable_get(:@game_overlay)
    menu.handle_key(ext_key: :escape)
    assert_nil menu.instance_variable_get(:@game_overlay)
    menu.handle_key(key: 'x')
    assert_equal original.fetch('y') - 1, session.state.fetch('y')

    menu.handle_key(ext_key: :escape)
    menu.draw(area_width: 1200, area_height: 600)
    menu.handle_click(600, 400)
    assert_equal :worlds, menu.instance_variable_get(:@screen)
    assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_focus_loss_and_inventory_stop_held_movement
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      session = GameSession.new(world)
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.handle_key(key: 'd')
      menu.handle_focus_lost
      position = session.state.fetch('x')
      menu.update_animation(Process.clock_gettime(Process::CLOCK_MONOTONIC) + 1)
      assert_equal position, session.state.fetch('x')
      menu.handle_key(key: 'a')
      menu.handle_key(key: 'e')
      menu.handle_key_up(key: 'e')
      position = session.state.fetch('x')
      menu.handle_key(key: 'e')
      menu.update_animation(Process.clock_gettime(Process::CLOCK_MONOTONIC) + 1)
      assert_equal position, session.state.fetch('x')
      assert_equal session.state, GameSession.new(world).state
    end
  end
end
