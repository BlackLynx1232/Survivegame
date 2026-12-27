# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class CollisionGeometryTest < Minitest::Test
  def with_game(totals: {}, entities: [], fires: [])
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['inventory'].merge!(totals)
      state['entities'] = entities
      state['fires'] = fires
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.define_singleton_method(:rectangle) { |*args, &block| }
      menu.define_singleton_method(:path) { |&block| }
      menu.define_singleton_method(:draw_game_sprite) { |*args| }
      menu.define_singleton_method(:draw_text) { |*args, **kwargs| }
      menu.draw(area_width: 800, area_height: 600)
      begin
        yield menu, session
      ensure
        begin
          session.close
        rescue StandardError
          nil
        end
      end
    end
  end

  def sprite_point(menu, tile_x, tile_y, rect, u, v)
    tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
    left = map_x + (tile_x + rect[0]) * tile
    top = map_y + (tile_y + rect[1]) * tile
    [left + u * rect[2] * tile, top + v * rect[3] * tile]
  end

  def test_resource_click_requires_sprite_geometry
    with_game(entities: [{ 'kind' => 'bush', 'x' => 17, 'y' => 8 }]) do |menu, session|
      rect = WorldsMenu::OBJECT_SPRITE_RECT
      # Клик в прозрачном углу прямоугольника спрайта не должен задевать куст.
      empty_x, empty_y = sprite_point(menu, 17, 8, rect, 0.02, 0.02)
      menu.handle_click(empty_x, empty_y)
      assert_equal 0, session.state.dig('inventory', 'berries')
      assert session.state.fetch('entities').any? { |e| e['kind'] == 'bush' }

      # Клик по непрозрачной геометрии куста собирает ягоды.
      tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
      menu.handle_click(map_x + 17.5 * tile, map_y + 8.5 * tile)
      assert_equal 3, session.state.dig('inventory', 'berries')
      refute session.state.fetch('entities').any? { |e| e['kind'] == 'bush' }
    end
  end

  def test_tree_uses_trunk_rect_geometry_for_clicks
    with_game(entities: [{ 'kind' => 'tree', 'x' => 17, 'y' => 8 }]) do |menu, session|
      rect = WorldsMenu::TREE_SPRITE_RECT
      empty_x, empty_y = sprite_point(menu, 17, 8, rect, 0.02, 0.02)
      menu.handle_click(empty_x, empty_y)
      assert_empty session.state.fetch('mining')
      tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
      menu.handle_click(map_x + 17.5 * tile, map_y + 8.5 * tile)
      assert_equal 1, session.state.fetch('mining').first['hits']
    end
  end

  def test_fire_interaction_requires_sprite_geometry
    fire = { 'x' => 17, 'y' => 8, 'lit' => false, 'cooking' => nil }
    with_game(totals: { 'lighter' => 1 }, fires: [fire]) do |menu, session|
      slot = session.inventory_layout['slots'].index { |stack| stack && stack['item'] == 'lighter' }
      session.select_hotbar(slot)
      rect = WorldsMenu::OBJECT_SPRITE_RECT
      empty_x, empty_y = sprite_point(menu, 17, 8, rect, 0.05, 0.05)
      menu.handle_click(empty_x, empty_y, button: 3)
      refute session.state.fetch('fires').first['lit']

      tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
      menu.handle_click(map_x + 17.5 * tile, map_y + 8.5 * tile, button: 3)
      assert session.state.fetch('fires').first['lit']
    end
  end

  def test_drop_hit_uses_item_geometry_and_disk
    with_game do |menu, _session|
      rect = WorldsMenu::DROP_SPRITE_RECT
      tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
      hit_x, hit_y = sprite_point(menu, 17, 8, rect, 0.5, 0.5)
      assert menu.send(:sprite_geometry_hit?, 'wood', 17, 8, hit_x, hit_y, tile, map_x, map_y,
                       rect: rect)
      refute menu.send(:sprite_geometry_hit?, 'wood', 17, 8,
                       map_x + 17.02 * tile, map_y + 8.02 * tile, tile, map_x, map_y, rect: rect)
    end
  end
end
