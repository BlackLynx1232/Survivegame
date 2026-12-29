# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class SurvivalLoopTest < Minitest::Test
  def with_game(totals: {}, entities: [])
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['inventory'].merge!(totals)
      state['entities'] = entities
      state['hunger'] = 40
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
      yield menu, session, world
    end
  end

  def test_book_recipes_create_planks_campfire_and_lighter
    with_game(totals: { 'wood' => 1, 'stone' => 3 }) do |_, session, world|
      session.fill_recipe('planks')
      assert_equal 'planks', session.craft_result
      assert session.craft_from_grid
      assert_equal({ 'item' => 'planks', 'count' => 4 }, session.inventory_layout['cursor'])
      session.inventory_click('slots', 0, button: :left)
      session.fill_recipe('campfire')
      assert session.craft_from_grid
      session.inventory_click('slots', 3, button: :left)
      session.fill_recipe('lighter')
      assert session.craft_from_grid
      session.inventory_click('slots', 4, button: :left)
      assert_equal 1, session.state.dig('inventory', 'campfire')
      assert_equal 1, session.state.dig('inventory', 'lighter')
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_right_drag_distributes_to_distinct_inventory_and_crafting_slots
    with_game(totals: { 'wood' => 5 }) do |menu, session, _|
      session.inventory_click('slots', 0, button: :left)
      menu.handle_key(key: 'e')
      menu.draw(area_width: 800, area_height: 600)
      targets = menu.instance_variable_get(:@hit_targets)
      first = targets.find { |target| target[:inventory_slot] == ['craft', 0] }
      second = targets.find { |target| target[:inventory_slot] == ['craft', 1] }
      third = targets.find { |target| target[:inventory_slot] == ['slots', 2] }
      points = [first, second, third].map { |target| [target[:x] + 8, target[:y] + 8] }
      menu.handle_mouse_down(*points.first, 3)
      menu.handle_mouse_move(*points[1])
      menu.handle_mouse_move(*points.first)
      menu.handle_mouse_move(*points[2])
      menu.handle_mouse_up(*points[2], 3)
      assert_equal({ 'item' => 'wood', 'count' => 2 }, session.inventory_layout['cursor'])
      assert_equal [1, 1], session.inventory_layout['craft'].first(2).map { |stack| stack.fetch('count') }
      assert_equal 1, session.inventory_layout['slots'][2]['count']
    end
  end

  def test_animal_can_be_attacked_for_meat
    animal = { 'kind' => 'animal', 'x' => 17, 'y' => 8 }
    with_game(entities: [animal]) do |menu, session, world|
      tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
      3.times { menu.handle_click(map_x + 17.5 * tile, map_y + 8.5 * tile) }
      assert_equal 1, session.state.dig('inventory', 'raw_meat')
      refute session.state.fetch('entities').any? { |entity| entity['kind'] == 'animal' }
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_world_ticks_animate_mobs_without_player_input_and_pause_freezes_them
    animal = { 'kind' => 'animal', 'x' => 17, 'y' => 8 }
    with_game(entities: [animal]) do |menu, session, _|
      menu.update_game(10.0)
      moved = false
      20.times do |index|
        before = session.state.fetch('entities').first
        time = 11.0 + index
        menu.update_game(time)
        after = session.state.fetch('entities').first
        next if before.values_at('x', 'y') == after.values_at('x', 'y')

        assert_equal before.values_at('x', 'y').map(&:to_f), menu.mob_visual_position(after, time)
        midpoint = menu.mob_visual_position(after, time + 0.4)
        2.times do |axis|
          assert_in_delta (before.values_at('x', 'y')[axis] + after.values_at('x', 'y')[axis]) / 2.0,
                          midpoint[axis], 0.0001
        end
        menu.handle_key(ext_key: :escape)
        menu.update_game(time + 0.4)
        menu.update_game(time + 5.0)
        menu.mob_visual_position(after, time + 5.0).zip(midpoint) { |actual, expected| assert_in_delta expected, actual, 0.0001 }
        menu.handle_key(ext_key: :escape)
        menu.update_game(time + 6.0)
        menu.mob_visual_position(after, time + 6.0).zip(midpoint) { |actual, expected| assert_in_delta expected, actual, 0.0001 }
        moved = true
        break
      end
      assert moved, 'animal did not move during world ticks'
    end
  end

  def test_click_hits_animated_mob_at_its_visual_position
    with_game(entities: [{ 'kind' => 'animal', 'x' => 17, 'y' => 8 }]) do |menu, session, _|
      animal = session.state.fetch('entities').first
      before = animal.merge('x' => 18)
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC) - 0.4
      menu.record_mob_movements({ 'entities' => [before] }, { 'entities' => [animal] }, start)
      tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
      x, y = menu.mob_visual_position(animal)
      menu.handle_click(map_x + (x + 0.5) * tile, map_y + (y + 0.5) * tile)
      assert_equal 2, session.state.fetch('entities').first.fetch('health')
      assert_equal 'animal_left_hurt', menu.mob_sprite(session.state.fetch('entities').first)
    end
  end

  def test_place_light_cook_and_collect_with_selected_items
    with_game(totals: { 'campfire' => 1, 'lighter' => 1, 'raw_meat' => 1 }) do |menu, session, world|
      tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
      click = -> { menu.handle_click(map_x + 17.5 * tile, map_y + 8.5 * tile, button: 3) }
      select = lambda do |item|
        index = session.inventory_layout['slots'].index { |stack| stack && stack['item'] == item }
        session.select_hotbar(index)
      end
      select.call('campfire')
      click.call
      assert_equal 0, session.state.dig('inventory', 'campfire')
      select.call('lighter')
      click.call
      assert session.state.fetch('fires').first.fetch('lit')
      select.call('raw_meat')
      click.call
      assert_equal 0, session.state.dig('inventory', 'raw_meat')
      menu.update_game(10)
      5.times { |index| menu.update_game(11 + index) }
      session.select_hotbar(8)
      click.call
      assert_equal 1, session.state.dig('inventory', 'cooked_meat')
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_cooking_runs_in_inventory_and_pauses_in_pause_menu
    with_game(totals: { 'campfire' => 1, 'lighter' => 1, 'raw_meat' => 1 }) do |menu, session, _|
      session.perform('place_fire:17:8')
      session.perform('light_fire:17:8')
      session.perform('cook_fire:17:8')
      menu.handle_key(key: 'e')
      menu.update_game(10)
      menu.update_game(11)
      during_inventory = session.state
      menu.handle_key(ext_key: :escape)
      menu.handle_key(ext_key: :escape)
      menu.update_game(100)
      menu.update_game(200)
      assert_equal during_inventory, session.state
      menu.handle_key(ext_key: :escape)
      menu.update_game(201)
      4.times { |index| menu.update_game(202 + index) }
      session.perform('take_fire:17:8')
      assert_equal 1, session.state.dig('inventory', 'cooked_meat')
    end
  end

  def test_food_saturation_and_saved_eating
    with_game(totals: { 'raw_meat' => 1, 'cooked_meat' => 1 }) do |_, session, world|
      raw = session.inventory_layout['slots'].index { |item| item && item['item'] == 'raw_meat' }
      cooked = session.inventory_layout['slots'].index { |item| item && item['item'] == 'cooked_meat' }
      session.select_hotbar(raw)
      assert session.use_held_food
      assert_equal 48, session.state.fetch('hunger')
      session.select_hotbar(cooked)
      assert session.use_held_food
      assert_equal 73, session.state.fetch('hunger')
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_recipe_book_second_page_shows_new_items
    with_game(totals: { 'planks' => 3, 'stone' => 2 }) do |menu, session, _|
      menu.handle_key(key: 'e')
      menu.draw(area_width: 800, area_height: 600)
      targets = menu.instance_variable_get(:@hit_targets)
      next_page = targets.select { |target| target[:width] == 32 }.max_by { |target| target[:x] }
      refute_nil next_page
      menu.handle_click(next_page[:x] + 1, next_page[:y] + 1)
      menu.draw(area_width: 800, area_height: 600)
      assert_equal 1, menu.instance_variable_get(:@recipe_page)
      recipe = menu.instance_variable_get(:@hit_targets).find { |target| target[:width] > 100 && target[:x] < 200 }
      refute_nil recipe
      menu.handle_click(recipe[:x] + 1, recipe[:y] + 1)
      assert_equal 'campfire', session.craft_result
    end
  end

  def test_full_inventory_does_not_lose_animal_or_cooked_meat
    animal = { 'kind' => 'animal', 'x' => 17, 'y' => 8 }
    with_game(totals: { 'wood' => 36 * 64 }, entities: [animal]) do |_, session, world|
      2.times { session.perform('attack:17:8') }
      before = session.state
      assert_raises(InventoryLayout::FullError) { session.perform('attack:17:8') }
      assert_equal before, session.state
      assert_equal before, GameSession.new(world).state

      state = JSON.parse(JSON.generate(before))
      state['fires'] = [{ 'x' => 15, 'y' => 8, 'lit' => true, 'cooking' => 0 }]
      SaveDatabase.new(File.join(world.fetch('directory'), 'save.sqlite3')).save_state(world.fetch('id'), state)
      session = GameSession.new(world)
      before = session.state
      assert_raises(InventoryLayout::FullError) { session.perform('take_fire:15:8') }
      assert_equal before, session.state
      assert_equal before, GameSession.new(world).state
    end
  end

  def test_unavailable_fire_actions_are_not_reported_as_save_errors
    with_game(totals: { 'campfire' => 1, 'lighter' => 1, 'raw_meat' => 2 },
              entities: [{ 'kind' => 'stone', 'x' => 17, 'y' => 8 }]) do |menu, session, world|
      messages = []
      menu.define_singleton_method(:msg_box) { |*args| messages << args }
      tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
      click = ->(x) { menu.handle_click(map_x + (x + 0.5) * tile, map_y + 8.5 * tile, button: 3) }
      select = lambda do |item|
        session.select_hotbar(session.inventory_layout['slots'].index { |stack| stack && stack['item'] == item })
      end
      select.call('campfire')
      before = session.state
      capture_io { click.call(17) }
      assert_equal before, session.state
      click.call(15)
      select.call('raw_meat')
      before = session.state
      capture_io { click.call(15) }
      assert_equal before, session.state
      select.call('lighter')
      click.call(15)
      assert session.state.fetch('fires').first.fetch('lit'), 'костёр должен зажечься'
      select.call('raw_meat')
      click.call(15)
      before = session.state
      capture_io { click.call(15) }
      assert_equal before, session.state
      5.times { session.perform('tick') }
      click.call(15)
      assert_equal 1, session.state.dig('inventory', 'raw_meat')
      assert_equal 1, session.state.dig('inventory', 'cooked_meat')
      assert_nil session.state.fetch('fires').first.fetch('cooking')
      # Зажигалка по уже горящему костру гасит его, а не ругается в консоль.
      select.call('lighter')
      output = capture_io { click.call(15) }.first
      refute session.state.fetch('fires').first.fetch('lit')
      assert_equal 'Костёр потушен.', session.state.fetch('message')
      refute_includes output, 'already lit'
      assert_empty messages
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_actual_fire_save_failure_is_reported
    with_game(totals: { 'campfire' => 1 }) do |menu, session, _|
      messages = []
      menu.define_singleton_method(:msg_box) { |*args| messages << args }
      session.define_singleton_method(:use_selected_for) { |*| raise IOError, 'disk write failed' }
      tile, map_x, map_y = menu.instance_variable_get(:@game_viewport)
      menu.handle_click(map_x + 17.5 * tile, map_y + 8.5 * tile, button: 3)
      assert_equal 1, messages.length
      assert_equal 'disk write failed', messages.first.last
    end
  end
end
