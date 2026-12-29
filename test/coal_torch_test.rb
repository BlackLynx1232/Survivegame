# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/game_session'
require_relative '../lib/game_inventory_view'
require_relative '../lib/worlds_menu'

class CoalTorchTest < Minitest::Test
  def with_session(totals: nil)
    Dir.mktmpdir do |dir|
      state = JSON.parse(SurviveEngine.new_game(123))
      state['entities'] = [{ 'kind' => 'coal_ore', 'x' => 17, 'y' => 8 }]
      (totals || {}).each { |item, count| state['inventory'][item] = count }
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new('id' => '000000000000007b', 'directory' => dir)
      begin
        yield session
      ensure
        begin
          session.close
        rescue IOError
          nil
        end
      end
    end
  end

  def test_coal_ore_mining_yields_coal_and_stone
    with_session(totals: { 'pickaxe' => 1 }) do |session|
      session.perform('mine_pickaxe:17:8')
      session.perform('mine_pickaxe:17:8')
      assert_equal 1, session.state.dig('inventory', 'coal')
      assert_equal 2, session.state.dig('inventory', 'stone')
      assert_equal 'Добыт уголь.', session.state.fetch('message')
      assert_empty session.state.fetch('entities')
    end
  end

  def test_torch_recipe_uses_coal_and_planks
    with_session(totals: { 'coal' => 1, 'planks' => 1 }) do |session|
      session.fill_recipe('torch')
      assert_equal 'torch', session.craft_result
      assert session.craft_from_grid
      assert_equal 0, session.state.dig('inventory', 'coal')
      assert_equal 0, session.state.dig('inventory', 'planks')
      assert_equal 4, session.state.dig('inventory', 'torch')
      assert_equal({ 'item' => 'torch', 'count' => 4 }, session.inventory_layout['cursor'])
    end
    with_session(totals: { 'planks' => 1 }) do |session|
      assert_raises(ArgumentError) { session.fill_recipe('torch') }
    end
  end

  def test_coal_and_torch_have_sprites_and_labels
    %w[coal torch coal_ore].each do |name|
      assert File.file?(File.expand_path("../assets/sprites/#{name}.png", __dir__)), name
      assert_includes WorldsMenu::SPRITE_PATHS.keys, name
    end
    assert_equal 'Уголь', GameInventoryView::ITEM_LABELS.fetch('coal')
    assert_equal 'Факел', GameInventoryView::ITEM_LABELS.fetch('torch')
  end

  def test_torch_in_hand_warms_only_slightly_and_lights_the_way
    with_session(totals: { 'torch' => 2 }) do |session|
      empty_slot = session.inventory_layout['slots'].index(&:nil?)
      session.select_hotbar(empty_slot)
      refute session.holding_torch?, 'без факела в руке он не горит'
      ambient = session.send(:ambient_temperature)
      assert_in_delta ambient, session.send(:campfire_warmth_target, session.state, ambient), 0.001
      index = session.inventory_layout['slots'].index { |stack| stack && stack['item'] == 'torch' }
      session.select_hotbar(index)
      assert session.holding_torch?
      warm = session.send(:campfire_warmth_target, session.state, ambient)
      assert_in_delta ambient + GameSession::TORCH_WARMTH_BONUS, warm, 0.001
      assert_operator GameSession::TORCH_WARMTH_BONUS, :<, GameSession::CAMPFIRE_WARMTH_BONUS / 2,
                      'факел должен греть заметно слабее костра'
      assert_operator warm, :<, ambient + GameSession::CAMPFIRE_WARMTH_BONUS

      # Факел во второй руке тоже считается зажжённым.
      layout = JSON.parse(JSON.generate(session.inventory_layout))
      slots = layout['slots']
      torch_index = slots.index { |stack| stack && stack['item'] == 'torch' }
      layout['offhand'][0] = slots[torch_index]
      slots[torch_index] = nil
      assert session.holding_torch?(session.state.merge('inventory_layout' => layout))
    end
  end

  def test_torch_adds_moving_light_source_for_gpu_and_cairo
    menu = WorldsMenu.new
    menu.instance_variable_set(:@width, 800)
    menu.instance_variable_set(:@height, 600)
    menu.instance_variable_set(:@game_viewport, [50, 0, 0])
    holder = Struct.new(:torch) do
      def holding_torch?
        torch
      end
    end
    menu.instance_variable_set(:@game_session, holder.new(true))
    lights = menu.send(:campfire_lights, { 'x' => 4, 'y' => 3, 'fires' => [] })
    assert_equal 1, lights.length
    assert_in_delta 4 * 50 + 25, lights.first[0], 0.001
    assert_in_delta 3 * 50 + 25, lights.first[1], 0.001
    radius = 50 * WorldsMenu::TORCH_LIGHT_RADIUS
    assert_in_delta radius, lights.first[2], radius * 0.06

    both = menu.send(:campfire_lights,
                     { 'x' => 4, 'y' => 3, 'fires' => [{ 'x' => 6, 'y' => 4, 'lit' => true },
                                                       { 'x' => 7, 'y' => 4, 'lit' => false }] })
    assert_equal 2, both.length, 'факел и горящий костёр светят вместе'
    menu.instance_variable_set(:@game_session, holder.new(false))
    assert_equal 1, menu.send(:campfire_lights, { 'x' => 4, 'y' => 3,
                                                  'fires' => [{ 'x' => 6, 'y' => 4, 'lit' => true }] }).length
  end
end
