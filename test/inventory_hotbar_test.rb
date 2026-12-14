# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'json'
require_relative '../lib/game_session'

class InventoryHotbarTest < Minitest::Test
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

  def persisted
    SaveDatabase.new(File.join(@dir, 'save.sqlite3')).load_state(@world.fetch('id'))
  end

  def session_with(layout, health: 100)
    state = JSON.parse(SurviveEngine.new_game(123))
    state['inventory_layout'] = layout
    (layout['slots'] + layout['craft'] + [layout['cursor']]).compact.each do |stack|
      state['inventory'][stack['item']] += stack['count']
    end
    state['health'] = health
    state['hunger'] = 40
    SaveDatabase.new(File.join(@dir, 'save.sqlite3')).save_state(@world.fetch('id'), state)
    GameSession.new(@world)
  end

  # A controllable engine double for checking error and reconciliation paths.
  def stub_food_engine(session, calls, wrong_item: nil)
    session.define_singleton_method(:engine_action) do |state, action|
      calls << action
      result = JSON.parse(JSON.generate(state))
      result.delete('inventory_layout')
      if result['health'].positive?
        item = wrong_item || action.delete_prefix('eat_')
        result['inventory'][item] -= 1
        result['hunger'] += item == 'apples' ? 20 : 12
        result['turn'] += 1
      else
        result['message'] = 'dead'
      end
      result
    end
  end

  def test_each_food_consumes_selected_stack_and_survives_reload
    %w[apples berries].each do |item|
      layout = InventoryLayout.empty
      layout['slots'][0] = stack(item, 3)
      layout['slots'][8] = stack(item, 1)
      layout['craft'][0] = stack(item, 2)
      layout['cursor'] = stack(item, 2)
      layout['selected_hotbar'] = 8
      session = session_with(layout)
      calls = []
      stub_food_engine(session, calls)

      assert session.use_selected_hotbar
      assert_equal ["eat_#{item}"], calls
      assert_nil session.inventory_layout['slots'][8]
      assert_equal stack(item, 3), session.inventory_layout['slots'][0]
      assert_equal stack(item, 2), session.inventory_layout['craft'][0]
      assert_equal stack(item, 2), session.inventory_layout['cursor']
      assert_equal 7, session.state['inventory'][item]
      assert_equal 8, session.inventory_layout['selected_hotbar']
      assert_equal session.state, GameSession.new(@world).state
    end
  end

  def test_multi_item_stack_is_decremented
    layout = InventoryLayout.empty
    layout['slots'][1] = stack('berries', 3)
    layout['selected_hotbar'] = 1
    session = session_with(layout)
    calls = []
    stub_food_engine(session, calls)
    assert session.use_selected_hotbar
    assert_equal stack('berries', 2), session.inventory_layout['slots'][1]
    assert_equal ['eat_berries'], calls
  end

  def test_real_engine_food_commands
    layout = InventoryLayout.empty
    layout['slots'][0] = stack('berries', 2)
    layout['slots'][1] = stack('apples', 1)
    layout['slots'][2] = stack('berries', 1)
    layout['selected_hotbar'] = 1
    session = session_with(layout)

    assert session.use_selected_hotbar
    assert_nil session.inventory_layout['slots'][1]
    assert_equal 60, session.state['hunger']
    assert_equal stack('berries', 2), session.inventory_layout['slots'][0]
    assert session.select_hotbar(2)
    assert session.use_selected_hotbar
    assert_nil session.inventory_layout['slots'][2]
    assert_equal stack('berries', 2), session.inventory_layout['slots'][0]
    assert_equal 72, session.state['hunger']
    assert_equal 2, session.state['turn']
    assert_equal session.state, GameSession.new(@world).state
  end

  def test_empty_or_nonfood_slot_does_not_call_engine
    layout = InventoryLayout.empty
    layout['slots'][1] = stack('axe', 1)
    layout['slots'][2] = stack('wood', 1)
    layout['slots'][3] = stack('stone', 1)
    layout['slots'][4] = stack('apples', 1)
    session = session_with(layout)
    calls = []
    stub_food_engine(session, calls)
    4.times do |index|
      session.select_hotbar(index)
      before = session.state
      refute session.use_selected_hotbar
      assert_equal before, session.state
    end
    assert_empty calls
  end

  def test_dead_player_does_not_consume_food
    @world['settings'] = { 'keep_inventory' => true }
    layout = InventoryLayout.empty
    layout['slots'][0] = stack('apples', 1)
    session = session_with(layout, health: 0)
    calls = []
    stub_food_engine(session, calls)
    before = session.state
    disk = persisted
    refute session.use_selected_hotbar
    assert_empty calls
    assert_equal stack('apples', 1), session.inventory_layout['slots'][0]
    assert_equal 1, session.state['inventory']['apples']
    assert_equal before, session.state
    assert_equal disk, persisted
  end

  def test_wrong_rust_delta_is_rejected_without_saving
    layout = InventoryLayout.empty
    layout['slots'][0] = stack('apples', 1)
    layout['slots'][1] = stack('berries', 1)
    session = session_with(layout)
    stub_food_engine(session, [], wrong_item: 'berries')
    before = session.state
    disk = persisted
    assert_raises(ArgumentError) { session.use_selected_hotbar }
    assert_equal before, session.state
    assert_equal disk, persisted
  end

  def test_engine_and_save_failures_leave_state_unchanged
    layout = InventoryLayout.empty
    layout['slots'][0] = stack('apples', 1)
    session = session_with(layout)
    before = session.state
    disk = persisted
    session.define_singleton_method(:engine_action) { |_, _| raise ArgumentError, 'engine error' }
    assert_raises(ArgumentError) { session.use_selected_hotbar }
    assert_equal before, session.state
    assert_equal disk, persisted
    stub_food_engine(session, [])
    session.instance_variable_get(:@database).define_singleton_method(:enqueue_state) { |*| raise IOError, 'queue error' }
    assert_raises(IOError) { session.use_selected_hotbar }
    assert_equal before, session.state
    assert_equal disk, persisted
  end
end
