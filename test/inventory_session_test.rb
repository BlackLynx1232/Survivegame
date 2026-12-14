# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'json'
require_relative '../lib/game_session'

class InventorySessionTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    @path = File.join(@dir, 'game-state.json')
    @world = { 'id' => '000000000000007b', 'directory' => @dir }
  end

  def teardown
    path = File.join(@dir, 'save.sqlite3')
    SaveDatabase.new(path).load_state(@world.fetch('id')) if File.file?(path)
    FileUtils.remove_entry(@dir)
  end

  def stack(item, count)
    { 'item' => item, 'count' => count }
  end

  def fixture(totals, layout: nil, health: 100, entities: [])
    state = JSON.parse(SurviveEngine.new_game(123))
    state['inventory'].merge!(totals)
    state['health'] = health
    state['entities'] = entities
    state['inventory_layout'] = layout if layout
    File.write(@path, JSON.generate(state))
    GameSession.new(@world)
  end

  def persisted
    JSON.parse(SaveDatabase.new(File.join(@dir, 'save.sqlite3')).load_state(@world.fetch('id')))
  end

  def test_migration_splits_stacks_and_persists_selection_and_cursor
    session = fixture({ 'wood' => 130, 'axe' => 1 })
    assert_equal [stack('wood', 64), stack('wood', 64), stack('wood', 2), stack('axe', 1)],
                 session.inventory_layout['slots'].first(4)
    assert_equal session.state, persisted
    assert session.inventory_click('slots', 0, button: :right)
    assert_equal stack('wood', 32), session.inventory_layout['cursor']
    assert session.select_hotbar(8)
    refute session.select_hotbar(8)
    assert_equal session.state, GameSession.new(@world).state
    assert_raises(FrozenError) { session.inventory_layout['slots'][0]['count'] = 1 }
  end

  def test_click_rules_and_invalid_arguments
    session = fixture({ 'wood' => 5, 'stone' => 2 })
    assert session.inventory_click('slots', 0, button: :right)
    assert_equal stack('wood', 3), session.inventory_layout['cursor']
    assert_equal stack('wood', 2), session.inventory_layout['slots'][0]
    refute session.inventory_click('slots', 1, button: :right)
    assert session.inventory_click('craft', 0, button: :right)
    assert_equal stack('wood', 1), session.inventory_layout['craft'][0]
    assert session.inventory_click('slots', 1, button: :left)
    assert_equal stack('stone', 2), session.inventory_layout['cursor']
    assert_equal stack('wood', 2), session.inventory_layout['slots'][1]
    assert session.inventory_click('slots', 2, button: :left)
    assert_nil session.inventory_layout['cursor']
    assert session.inventory_click('slots', 0, button: :left)
    assert session.inventory_click('slots', 1, button: :left)
    assert_equal stack('wood', 4), session.inventory_layout['slots'][1]
    assert_nil session.inventory_layout['cursor']
    before = File.binread(@path)
    assert_raises(ArgumentError) { session.inventory_click('other', 0, button: :left) }
    assert_raises(ArgumentError) { session.inventory_click('craft', 9, button: :left) }
    assert_raises(ArgumentError) { session.inventory_click('craft', 0, button: :middle) }
    assert_raises(ArgumentError) { session.select_hotbar(-1) }
    assert_equal before, File.binread(@path)
  end

  def test_actions_consume_from_craft_and_cursor_and_survive_inspection
    layout = InventoryLayout.empty
    layout['craft'][0] = stack('berries', 1)
    layout['cursor'] = stack('wood', 3)
    layout['craft'][1] = stack('stone', 2)
    session = fixture({ 'berries' => 1, 'wood' => 3, 'stone' => 2 }, layout: layout)
    assert session.perform('eat')
    assert_nil session.inventory_layout['craft'][0]
    assert session.perform('craft')
    assert_nil session.inventory_layout['cursor']
    assert_nil session.inventory_layout['craft'][1]
    assert_equal stack('axe', 1), session.inventory_layout['slots'][0]
    assert session.perform('right')
    assert_equal session.state, GameSession.new(@world).state
  end

  def recipe_layout
    layout = InventoryLayout.empty
    InventoryLayout::RECIPE.each { |i, item| layout['craft'][i] = stack(item, 1) }
    layout
  end

  def test_grid_recipe_uses_rust_turn_and_cursor_and_only_consumes_one
    layout = recipe_layout
    layout['craft'][3]['count'] = 2
    session = fixture({ 'wood' => 4, 'stone' => 2 }, layout: layout)
    assert session.craft_result?
    assert session.craft_from_grid
    assert_equal stack('axe', 1), session.inventory_layout['cursor']
    assert_equal stack('wood', 1), session.inventory_layout['craft'][3]
    assert_equal 1, session.state['turn']
    assert_equal 1, session.state['inventory']['axe']
    assert_equal 'planks', session.craft_result
    refute session.craft_from_grid
    assert_equal session.state, GameSession.new(@world).state
  end

  def test_shifted_and_mirrored_recipes_consume_actual_cells
    [{ 1 => 'stone', 2 => 'stone', 4 => 'wood', 5 => 'wood', 8 => 'wood' },
     { 1 => 'stone', 2 => 'stone', 1 + 3 => 'wood', 2 + 3 => 'wood', 1 + 6 => 'wood' }].each do |recipe|
      layout = InventoryLayout.empty
      recipe.each { |i, item| layout['craft'][i] = stack(item, 1) }
      session = fixture({ 'wood' => 3, 'stone' => 2 }, layout: layout)
      assert_equal 'axe', session.craft_result
      assert session.craft_from_grid
      assert session.inventory_layout['craft'].all?(&:nil?)
      assert_equal stack('axe', 1), session.inventory_layout['cursor']
      session.close
      FileUtils.rm_f(File.join(@dir, 'save.sqlite3'))
    end
  end

  def test_right_drag_distribution_places_one_per_distinct_cell_atomically
    layout = InventoryLayout.empty
    layout['cursor'] = stack('wood', 5)
    layout['slots'][2] = stack('stone', 1)
    session = fixture({ 'wood' => 5, 'stone' => 1 }, layout: layout)
    assert session.inventory_distribute([['craft', 0], ['craft', 1], ['craft', 0], ['slots', 2], ['slots', 3]])
    assert_equal stack('wood', 2), session.inventory_layout['cursor']
    assert_equal [stack('wood', 1), stack('wood', 1)], session.inventory_layout['craft'].first(2)
    assert_equal stack('stone', 1), session.inventory_layout['slots'][2]
    assert_equal stack('wood', 1), session.inventory_layout['slots'][3]
    assert_equal session.state, GameSession.new(@world).state
  end

  def test_grid_recipe_requires_exact_positions_and_living_player_and_no_axe
    layout = recipe_layout
    layout['craft'][2] = stack('wood', 1)
    session = fixture({ 'wood' => 4, 'stone' => 2 }, layout: layout)
    refute session.craft_result?
    refute session.craft_from_grid
    layout = recipe_layout
    session = fixture({ 'wood' => 3, 'stone' => 2 }, layout: layout, health: 0)
    refute session.craft_result?
    refute session.craft_from_grid
    layout['slots'][0] = stack('axe', 1)
    session = fixture({ 'wood' => 3, 'stone' => 2, 'axe' => 1 }, layout: layout)
    refute session.craft_result?
  end

  def test_grid_output_is_not_taken_when_cursor_occupied
    layout = recipe_layout
    layout['cursor'] = stack('berries', 1)
    session = fixture({ 'wood' => 3, 'stone' => 2, 'berries' => 1 }, layout: layout)
    before = session.state
    refute session.craft_from_grid
    assert_equal stack('berries', 1), session.inventory_layout['cursor']
    assert_equal before, session.state
  end

  def test_grid_craft_with_occupied_cursor_and_full_inventory_is_atomic
    layout = recipe_layout
    layout['slots'].map! { stack('berries', 64) }
    layout['cursor'] = stack('apples', 1)
    session = fixture({ 'wood' => 3, 'stone' => 2, 'berries' => 2304, 'apples' => 1 }, layout: layout)
    before = session.state
    disk = File.binread(@path)
    refute session.craft_from_grid
    assert_equal before, session.state
    assert_equal disk, File.binread(@path)
    assert_equal before, GameSession.new(@world).state
  end

  def test_gather_full_inventory_rolls_back_entity_turn_and_partial_placement
    layout = InventoryLayout.empty
    layout['slots'].map! { stack('wood', 64) }
    layout['slots'][0]['count'] = 62
    entity = { 'kind' => 'tree', 'x' => 17, 'y' => 8 }
    session = fixture({ 'wood' => 2302 }, layout: layout, entities: [entity])
    4.times { session.perform('mine:17:8') }
    before = session.state
    disk = File.binread(@path)
    assert_raises(InventoryLayout::FullError) { session.perform('mine:17:8') }
    assert_equal before, session.state
    assert_equal disk, File.binread(@path)
  end

  def test_successful_gather_merges_and_fills_slots
    layout = InventoryLayout.empty
    layout['slots'][0] = stack('wood', 63)
    session = fixture({ 'wood' => 63 }, layout: layout,
                      entities: [{ 'kind' => 'tree', 'x' => 17, 'y' => 8 }])
    5.times { assert session.perform('mine:17:8') }
    assert_equal [stack('wood', 64), stack('wood', 1), stack('apples', 1)],
                 session.inventory_layout['slots'].first(3)
    assert_equal session.state, GameSession.new(@world).state
  end

  def test_keyboard_craft_reuses_slots_freed_by_consumption
    layout = InventoryLayout.empty
    layout['slots'].map! { stack('berries', 64) }
    layout['slots'][0] = stack('wood', 3)
    layout['craft'][0] = stack('stone', 2)
    session = fixture({ 'wood' => 3, 'stone' => 2, 'berries' => 2240 }, layout: layout)
    assert session.perform('craft')
    assert_equal stack('axe', 1), session.inventory_layout['slots'][0]
    assert_nil session.inventory_layout['craft'][0]
    assert_equal session.state, GameSession.new(@world).state
  end

  def test_full_matching_stack_and_empty_click_are_noops
    layout = InventoryLayout.empty
    layout['slots'][0] = stack('wood', 64)
    layout['cursor'] = stack('wood', 1)
    session = fixture({ 'wood' => 65 }, layout: layout)
    disk = File.binread(@path)
    refute session.inventory_click('slots', 0, button: :left)
    refute session.inventory_click('slots', 0, button: :right)
    assert_equal disk, File.binread(@path)
    assert session.inventory_click('slots', 1, button: :left)
    refute session.inventory_click('craft', 0, button: :left)
    refute session.inventory_click('craft', 0, button: :right)
  end

  def test_rust_error_and_grid_save_failure_are_atomic
    session = fixture({ 'wood' => 3, 'stone' => 2 }, layout: recipe_layout)
    before = session.state
    disk = File.binread(@path)
    assert_raises(ArgumentError) { session.perform('nonexistent') }
    session.instance_variable_get(:@database).define_singleton_method(:enqueue_state) { |*| raise IOError, 'queue error' }
    assert_raises(IOError) { session.craft_from_grid }
    assert_equal before, session.state
    assert_equal disk, File.binread(@path)
  end

  def test_rejects_bad_layout_and_mismatched_totals_without_overwriting
    invalid_layouts = []
    layout = recipe_layout
    invalid_layouts << layout
    layout = InventoryLayout.empty
    layout['slots'][0] = stack('wood', 65)
    invalid_layouts << layout
    layout = InventoryLayout.empty
    layout['cursor'] = stack('unknown', 1)
    invalid_layouts << layout
    layout = InventoryLayout.empty
    layout['selected_hotbar'] = 9
    invalid_layouts << layout
    layout = InventoryLayout.empty
    layout['craft'].pop
    invalid_layouts << layout
    invalid_layouts.each do |bad|
      state = JSON.parse(SurviveEngine.new_game(123))
      state['inventory_layout'] = bad
      File.write(@path, JSON.generate(state))
      disk = File.binread(@path)
      assert_raises(ArgumentError) { GameSession.new(@world) }
      assert_equal disk, File.binread(@path)
    end
  end

  def test_rejects_unrepresentable_legacy_inventory
    state = JSON.parse(SurviveEngine.new_game(123))
    state['inventory']['wood'] = 2305
    File.write(@path, JSON.generate(state))
    disk = File.binread(@path)
    assert_raises(InventoryLayout::FullError) { GameSession.new(@world) }
    assert_equal disk, File.binread(@path)
    state['inventory']['wood'] = 0
    state['inventory']['axe'] = 2
    File.write(@path, JSON.generate(state))
    assert_raises(ArgumentError) { GameSession.new(@world) }
  end

  def test_enqueue_failure_never_publishes_any_operation
    session = fixture({ 'wood' => 1 })
    before = session.state
    disk = File.binread(@path)
    session.instance_variable_get(:@database).define_singleton_method(:enqueue_state) { |*| raise IOError, 'queue error' }
    assert_raises(IOError) { session.inventory_click('slots', 0, button: :left) }
    assert_raises(IOError) { session.select_hotbar(1) }
    assert_raises(IOError) { session.perform('right') }
    assert_equal before, session.state
    assert_equal disk, File.binread(@path)
  end
end
