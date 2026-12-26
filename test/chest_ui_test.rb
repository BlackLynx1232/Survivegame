# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class ChestUiTest < Minitest::Test
  def test_chest_overlay_lists_items_and_starts_drag
    Dir.mktmpdir do |dir|
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      layout = InventoryLayout.empty
      state = { 'x' => 16, 'y' => 8, 'chests' => [{ 'x' => 17, 'y' => 8, 'items' => { 'wood' => 6 } }] }
      session = Struct.new(:state, :inventory_layout).new(state, layout)
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.instance_variable_set(:@width, 1000)
      menu.instance_variable_set(:@height, 800)
      menu.instance_variable_set(:@chest_open, [17, 8])
      menu.instance_variable_set(:@game_overlay, :chest)
      menu.instance_variable_set(:@rendered_overlay, :chest)
      menu.define_singleton_method(:rectangle) { |*_args, &_block| }
      menu.define_singleton_method(:draw_text) { |*_args, **_kwargs| }
      menu.define_singleton_method(:draw_game_sprite) { |*_args| }
      menu.define_singleton_method(:draw_small_icon) { |*_args| }
      menu.send(:draw_chest_overlay)
      slot = menu.instance_variable_get(:@hit_targets).find { |target| target[:chest_slot] == 'wood' }
      refute_nil slot
      menu.handle_mouse_down(slot[:x] + 2, slot[:y] + 2, 1)
      refute_nil menu.instance_variable_get(:@chest_drag)
    end
  end
end
