# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class CowBucketBagTest < Minitest::Test
  def cow(x, y, id, health: 3)
    { 'kind' => 'animal', 'x' => x, 'y' => y, 'id' => id, 'health' => health, 'cow' => true }
  end

  def with_session(totals: {}, cows: [])
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['inventory'].merge!(totals)
      state['entities'] = cows.map { |entry| entry.call(state['x'], state['y']) }
      state['next_animal_id'] = 10
      File.write(File.join(dir, 'game-state.json'), JSON.generate(state))
      session = GameSession.new(world)
      begin
        yield session
      ensure
        session.close
      end
    end
  end

  def test_milking_fills_the_selected_bucket_and_drinking_returns_it
    with_session(totals: { 'bucket' => 1 }, cows: [->(x, y) { cow(x + 1, y, 1) }]) do |session|
      x = session.state['x'] + 1
      y = session.state['y']
      session.milk_cow(x, y)
      assert_equal 'milk_bucket', session.inventory_layout['slots'][0]['item']
      assert_equal 0, session.state['inventory']['bucket']

      session.use_selected_hotbar
      assert_equal 'bucket', session.inventory_layout['slots'][0]['item']
      assert_equal 0, session.state['inventory']['milk_bucket']
    end
  end

  def test_killed_cow_drops_meat_and_leather_and_cannot_be_sheared
    with_session(totals: { 'shears' => 1 }, cows: [->(x, y) { cow(x + 1, y, 1, health: 1) }]) do |session|
      target = "#{session.state['x'] + 1}:#{session.state['y']}"
      assert_raises(ArgumentError) { session.perform("shear:#{target}") }
      session.perform("attack:#{target}")
      assert_equal 1, session.state['inventory']['raw_meat']
      assert_equal 2, session.state['inventory']['leather']
    end
  end

  def test_bag_and_bucket_recipes_craft_and_bag_takes_overflow
    assert_equal 'bucket', InventoryLayout.recipe_result(grid(0 => 'iron', 2 => 'iron', 4 => 'iron'))
    bag_cells = [1, 3, 5, 6, 7, 8].to_h { |cell| [cell, 'leather'] }
    assert_equal 'bag', InventoryLayout.recipe_result(grid(bag_cells))

    layout = InventoryLayout.empty
    InventoryLayout.add!(layout, 'wood', 36 * 64 - 64)
    InventoryLayout.add!(layout, 'bag', 1)
    InventoryLayout.add!(layout, 'stone', 100)
    assert_equal 100, layout['bag'].compact.sum { |stack| stack['count'] }

    layout['cursor'] = { 'item' => 'bag', 'count' => 1 }
    InventoryLayout.click!(layout, 'bag', 5, :left)
    assert_equal 'bag', layout.dig('cursor', 'item'), 'сумку нельзя положить в неё же'
  end

  def test_cows_spawn_even_when_sheep_already_fill_their_limit
    state = JSON.parse(SurviveEngine.new_game(123))
    state['entities'] = (0...12).map do |index|
      { 'kind' => 'animal', 'x' => state['x'] - 12 + index, 'y' => state['y'] - 6, 'id' => index + 1 }
    end
    state['next_animal_id'] = 13
    bounds = { 'min_x' => state['x'] - 3, 'max_x' => state['x'] + 3, 'min_y' => state['y'] - 3,
               'max_y' => state['y'] + 3, 'night' => false, 'difficulty' => 'Мирная', 'density' => 'Обычно' }
    200.times do
      state = JSON.parse(SurviveEngine.game_action(JSON.generate(state.merge('spawn_context' => bounds)), 'tick'))
    end
    assert_equal 6, state['entities'].count { |entity| entity['cow'] }
  end

  private

  def grid(cells)
    layout = InventoryLayout.empty
    cells.each { |cell, item| layout['craft'][cell] = { 'item' => item, 'count' => 1 } }
    layout
  end
end
