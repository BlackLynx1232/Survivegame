# frozen_string_literal: true

require 'json'
require_relative 'survive_engine'
require_relative 'inventory_layout'
require_relative 'save_database'
require_relative 'world_clock'
require_relative 'climate'
require_relative 'mob_navigation'
require_relative 'fire_avoidance'

class GameSession
  HOTBAR_FOOD_ACTIONS = { 'apples' => 'eat_apples', 'berries' => 'eat_berries',
                          'raw_meat' => 'eat_raw_meat', 'cooked_meat' => 'eat_cooked_meat',
                          'milk_bucket' => 'drink_milk' }.freeze
  EATING_ACTIONS = %w[eat eat_apples eat_berries eat_raw_meat eat_cooked_meat drink_milk].freeze
  # Тара, которая остаётся после еды или питья.
  RETURNED_ITEMS = { 'milk_bucket' => 'bucket' }.freeze
  HUNGER_REGEN_THRESHOLD = 50
  HUNGER_REGEN_INTERVAL = 5
  CAMPFIRE_WARMTH_RADIUS = 2
  CAMPFIRE_WARMTH_BONUS = 20.0
  # Факел в руке греет заметно слабее костра — только немного согревает.
  TORCH_WARMTH_BONUS = 6.0
  CAMPFIRE_COMFORT_TEMPERATURE = 18.0
  # Тепло каждой части шерстяного сета; полный сет даёт 25 °C (как раньше).
  WOOL_ARMOR_WARMTH = { 'wool_helmet' => 5.0, 'wool_chestplate' => 10.0,
                        'wool_leggings' => 7.0, 'wool_boots' => 3.0 }.freeze
  WOOL_ARMOR_WARMTH_BONUS = WOOL_ARMOR_WARMTH.values.sum
  WOOL_ARMOR_COMFORT_TEMPERATURE = 5.0
  PLAYER_MIN_TEMPERATURE = -50.0
  PLAYER_MAX_TEMPERATURE = 55.0
  PLAYER_HEAT_RATE = 2.0
  PLAYER_COOL_RATE = 1.0
  BONUS_CHEST_ITEMS = { 'wood' => 6, 'stone' => 3, 'apples' => 3, 'berries' => 2,
                        'planks' => 4, 'campfire' => 1, 'lighter' => 1 }.freeze
  BONUS_CHEST_OFFSETS = [[1, 0], [0, 1], [-1, 0], [0, -1], [2, 0], [0, 2]].freeze
  STRUCTURE_OFFSETS = [[5, 0], [-5, 2], [2, -5], [0, 6], [-4, -4]].freeze

  attr_reader :state, :clock, :player_temperature

  def initialize(world)
    @keep_inventory = world.fetch('settings', {}).fetch('keep_inventory', false)
    @difficulty = world.fetch('settings', {}).fetch('difficulty', 'Нормальная')
    @hostile_density = world.fetch('settings', {}).fetch('hostile_mobs', 'Обычно')
    @clock = WorldClock.new(world.fetch('settings', {}))
    @path = File.join(world.fetch('directory'), 'game-state.json')
    @world_id = world.fetch('id')
    @database = SaveDatabase.new(world.fetch('database_path', File.join(world.fetch('directory'), 'save.sqlite3')))
    @database.open_session(@world_id) do |token|
      @save_token = token
      load_initial_state(world)
    end
    @player_temperature = ambient_temperature
    @tent_temperature = nil
    MobNavigation.start
    FireAvoidance.start
  end

  def load_initial_state(world)
    saved = @database.load_state(@world_id)
    if saved || File.exist?(@path)
      loaded = JSON.parse(saved || File.read(@path))
      clock_migrated = !loaded.key?('world_seconds')
      loaded['world_seconds'] = @clock.initial_seconds if clock_migrated
      @clock.at(loaded.fetch('world_seconds'))
      totals = loaded.fetch('inventory')
      migrated = false
      # Старая одиночная шерстяная броня превращается в нагрудник полного сета.
      if totals.is_a?(Hash) && totals.key?('wool_armor')
        count = totals.delete('wool_armor')
        migrated = true
        if count.is_a?(Integer) && count.positive? && totals.fetch('wool_chestplate', 0).to_i.zero?
          totals['wool_chestplate'] = 1
        end
      end
      loaded.fetch('drops', []).each do |drop|
        items = drop.fetch('items')
        if items.is_a?(Hash) && items.key?('wool_armor')
          count = items.delete('wool_armor')
          migrated = true
          if count.is_a?(Integer) && count.positive? && items.fetch('wool_chestplate', 0).to_i.zero?
            items['wool_chestplate'] = 1
          end
        end
        (InventoryLayout::ITEMS - items.keys).each { |item| items[item] = 0; migrated = true }
      end
      loaded.fetch('chests', []).each do |chest|
        items = chest['items']
        next unless items.is_a?(Hash) && items.key?('wool_armor')

        count = items.delete('wool_armor')
        migrated = true
        items['wool_chestplate'] = 1 if count.is_a?(Integer) && count.positive? &&
                                         items.fetch('wool_chestplate', 0).to_i.zero?
      end
      if totals.is_a?(Hash) && (InventoryLayout::LEGACY_ITEMS - totals.keys).empty? &&
         (totals.keys - InventoryLayout::ITEMS).empty?
        (InventoryLayout::ITEMS - totals.keys).each { |item| totals[item] = 0; migrated = true }
      end
      layout = if loaded.key?('inventory_layout')
                 loaded.fetch('inventory_layout')
               else
                 InventoryLayout.from_totals(totals)
               end
      if layout.is_a?(Hash)
        unless layout.key?('offhand')
          layout['offhand'] = [nil]
          migrated = true
        end
        unless layout.key?('armor')
          layout['armor'] = Array.new(InventoryLayout::ARMOR_SLOT_COUNT)
          migrated = true
        end
        unless layout.key?('bag')
          layout['bag'] = Array.new(InventoryLayout::BAG_SLOT_COUNT)
          migrated = true
        end
        migrated = true if migrate_legacy_wool_armor!(layout)
      end
      migrate_snow_state!(loaded)
      InventoryLayout.validate!(layout, totals)
      inspected = engine_action(loaded, 'inspect')
      InventoryLayout.validate!(layout, inspected.fetch('inventory'))
      inspected['inventory_layout'] = layout
      validate_drops!(inspected.fetch('drops', []))
      record_death!(inspected) if inspected.fetch('health').zero? && !inspected['death_recorded']
      save!(inspected) if !saved || migrated || clock_migrated || inspected != loaded || !@database.partitioned?(@world_id)
      @state = deep_freeze(inspected)
    else
      id = world.fetch('id')
      raise ArgumentError, 'invalid world identifier' unless /\A[0-9a-f]{16}\z/.match?(id)

      state = if world.key?('generation_seed')
                JSON.parse(SurviveEngine.new_configured_game(world.fetch('generation_seed'), JSON.generate(world.fetch('settings'))))
              else
                JSON.parse(SurviveEngine.new_game(id.to_i(16)))
              end
      apply_world_start_settings(world, state)
      state['world_seconds'] = @clock.initial_seconds
      state['inventory_layout'] = InventoryLayout.from_totals(state.fetch('inventory'))
      state['snow'] = { 'depth' => initial_snow_depth(@clock.at(state.fetch('world_seconds'))) }
      state['snow_tracks'] = []
      save!(state)
      @state = deep_freeze(state)
    end
  end
  private :load_initial_state

  def apply_world_start_settings(world, state)
    settings = world.fetch('settings', {})
    bonus_chest = settings['bonus_chest']
    bonus_chest = settings[:bonus_chest] if bonus_chest.nil?
    if bonus_chest && (position = find_free_starting_tile(state, BONUS_CHEST_OFFSETS))
      state['chests'] ||= []
      state['chests'] << { 'x' => position[0], 'y' => position[1], 'items' => BONUS_CHEST_ITEMS.dup }
      state['message'] = 'Бонусный сундук ждёт рядом со спавном.'
    end

    structures = settings['structures']
    structures = settings[:structures] if structures.nil?
    add_starting_structures(state) if structures
  end

  def occupied_starting_tiles(state)
    occupied = {}
    (state.fetch('entities', []) + state.fetch('hostiles', []) +
      state.fetch('fires', []) + state.fetch('boats', []) +
      state.fetch('chests', [])).each do |entry|
      occupied[[entry['x'], entry['y']]] = true
    end
    state.fetch('water', []).each do |entry|
      next unless entry.is_a?(Array) && entry.length >= 2

      occupied[[entry[0], entry[1]]] = true
    end
    occupied
  end

  def find_free_starting_tile(state, offsets)
    occupied = occupied_starting_tiles(state)
    spawn_x = state.fetch('x')
    spawn_y = state.fetch('y')
    offsets.each do |dx, dy|
      x = spawn_x + dx
      y = spawn_y + dy
      return [x, y] unless occupied[[x, y]]
    end
    nil
  end

  def add_starting_structures(state)
    occupied = occupied_starting_tiles(state)
    spawn_x = state.fetch('x')
    spawn_y = state.fetch('y')
    state['fires'] ||= []
    placed = 0
    STRUCTURE_OFFSETS.each do |dx, dy|
      break if placed >= 3

      x = spawn_x + dx
      y = spawn_y + dy
      next if occupied[[x, y]]

      state['fires'] << { 'x' => x, 'y' => y, 'lit' => false, 'cooking' => nil }
      occupied[[x, y]] = true
      placed += 1
    end
  end
  private :apply_world_start_settings, :occupied_starting_tiles, :find_free_starting_tile, :add_starting_structures

  def perform(action, spawn_bounds: nil)
    check_save
    update_player_temperature! if action == 'tick'
    remember_tent_temperature(action)
    input = @state
    if action == 'tick' && spawn_bounds
      input = @state.merge('spawn_context' => spawn_bounds.merge(
        'night' => @clock.at(@state.fetch('world_seconds')).fetch(:part) == 'Ночь',
        'difficulty' => @difficulty, 'density' => @hostile_density
      ))
    end
    updated = engine_action(input, action)
    layout = copy(inventory_layout)
    selected = layout.fetch('slots')[layout.fetch('selected_hotbar')]
    if selected && HOTBAR_FOOD_ACTIONS[selected['item']] == action
      reconcile_selected_food!(layout, selected, updated)
    else
      InventoryLayout.reconcile!(layout, @state.fetch('inventory'), updated.fetch('inventory'))
    end
    updated['inventory_layout'] = layout
    commit!(updated)
  end

  def inventory_layout
    @state.fetch('inventory_layout')
  end

  def inventory_click(area, index, button:)
    updated = copy(@state)
    InventoryLayout.click!(updated.fetch('inventory_layout'), area, index, button)
    commit!(updated)
  end

  def inventory_distribute(targets)
    updated = copy(@state)
    layout = updated.fetch('inventory_layout')
    targets.uniq.each do |area, index|
      break unless layout['cursor']

      InventoryLayout.click!(layout, area, index, :right)
    end
    commit!(updated)
  end

  def select_hotbar(index)
    raise ArgumentError, 'invalid hotbar index' unless index.is_a?(Integer) && index.between?(0, 8)

    updated = copy(@state)
    updated.fetch('inventory_layout')['selected_hotbar'] = index
    commit!(updated)
  end

  def use_selected_for(action, item)
    layout = inventory_layout
    index = layout.fetch('selected_hotbar')
    stack = layout.fetch('slots')[index]
    return false unless stack && stack['item'] == item

    updated = engine_action(@state, action)
    expected = @state.fetch('inventory').dup
    expected[item] -= 1
    raise ArgumentError, "unexpected Rust #{action} result" unless updated.fetch('inventory') == expected

    detached = copy(layout)
    selected = detached.fetch('slots')[index]
    selected['count'] -= 1
    detached['slots'][index] = nil if selected['count'].zero?
    updated['inventory_layout'] = detached
    commit!(updated)
  end

  def use_selected_hotbar
    return false if @state.fetch('health').zero?

    slot = inventory_layout.fetch('slots')[inventory_layout.fetch('selected_hotbar')]
    action = slot && HOTBAR_FOOD_ACTIONS[slot.fetch('item')]
    return false unless action

    perform(action)
  end

  def held_food
    layout = inventory_layout
    index = layout.fetch('selected_hotbar')
    stack = layout.fetch('slots')[index]
    return ['slots', index, stack['item']] if stack && HOTBAR_FOOD_ACTIONS.key?(stack['item'])

    stack = layout.fetch('offhand')[0]
    ['offhand', 0, stack['item']] if stack && HOTBAR_FOOD_ACTIONS.key?(stack['item'])
  end

  def use_held_food
    held = held_food
    return false unless held && @state.fetch('health').positive?
    return use_selected_hotbar if held[0] == 'slots'

    updated = engine_action(@state, HOTBAR_FOOD_ACTIONS.fetch(held[2]))
    expected = @state.fetch('inventory').dup
    expected[held[2]] -= 1
    layout = copy(inventory_layout)
    stack = layout.fetch('offhand')[0]
    stack['count'] -= 1
    layout['offhand'][0] = nil if stack['count'].zero?
    return_container!(layout, 'offhand', 0, held[2], expected)
    raise ArgumentError, 'unexpected Rust held food result' unless updated.fetch('inventory') == expected

    updated['inventory_layout'] = layout
    commit!(updated)
  end

  # Дойка: пустое ведро в выбранном слоте сменяется ведром молока.
  def milk_cow(x, y)
    layout = copy(inventory_layout)
    index = layout.fetch('selected_hotbar')
    stack = layout.fetch('slots')[index]
    return false unless stack && stack['item'] == 'bucket' && @state.fetch('health').positive?

    updated = engine_action(@state, "milk:#{x}:#{y}")
    expected = @state.fetch('inventory').dup
    expected['bucket'] -= 1
    expected['milk_bucket'] += 1
    raise ArgumentError, 'unexpected Rust milking result' unless updated.fetch('inventory') == expected

    stack['count'] -= 1
    if stack['count'].zero?
      layout['slots'][index] = { 'item' => 'milk_bucket', 'count' => 1 }
    else
      InventoryLayout.add!(layout, 'milk_bucket', 1)
    end
    updated['inventory_layout'] = layout
    commit!(updated)
  end

  def craft_result?
    !craft_result.nil?
  end

  def craft_result
    result = InventoryLayout.recipe_result(inventory_layout)
    return unless result && @state.fetch('health').positive?
    return if InventoryLayout::UNIQUE_ITEMS.include?(result) && @state.fetch('inventory').fetch(result).positive?

    result
  end

  def fill_recipe(result)
    raise ArgumentError, 'unknown recipe' unless InventoryLayout::RECIPES.key?(result)

    updated = copy(@state)
    InventoryLayout.fill_recipe!(updated.fetch('inventory_layout'), result)
    commit!(updated)
  end

  def craft_from_grid
    result = craft_result
    return false unless result && inventory_layout['cursor'].nil?

    matched_recipe = InventoryLayout.recipe_match(inventory_layout).fetch(1)
    updated = engine_action(@state, result == 'axe' ? 'craft' : "craft_#{result}")
    expected = @state.fetch('inventory').dup
    matched_recipe.each_value { |item| expected[item] -= 1 }
    count = InventoryLayout::RECIPE_OUTPUTS.fetch(result)
    expected[result] += count
    raise ArgumentError, 'unexpected Rust crafting result' unless updated.fetch('inventory') == expected

    layout = copy(inventory_layout)
    matched_recipe.each_key do |index|
      stack = layout.fetch('craft')[index]
      stack['count'] -= 1
      layout['craft'][index] = nil if stack['count'].zero?
    end
    layout['cursor'] = { 'item' => result, 'count' => count }
    updated['inventory_layout'] = layout
    commit!(updated)
  end

  # Сон в палатке: движок одним действием пропускает тики до утра и через C
  # телепортирует мобов, а Ruby только переводит часы на утреннее время.
  def sleep_in_tent(x, y, from_seconds, to_seconds)
    ticks = (to_seconds - from_seconds).to_i
    raise ArgumentError, 'invalid sleep interval' unless ticks.positive? && ticks <= 100_000

    updated = engine_action(@state.merge('sleep_ticks' => ticks), "sleep:#{x}:#{y}")
    layout = copy(inventory_layout)
    InventoryLayout.reconcile!(layout, @state.fetch('inventory'), updated.fetch('inventory'))
    updated['inventory_layout'] = layout
    updated['world_seconds'] = to_seconds
    # Температура тела сохраняется такой же, с какой игрок забрался в палатку.
    @player_temperature = (@tent_temperature || @player_temperature || ambient_temperature(updated))
                          .clamp(PLAYER_MIN_TEMPERATURE, PLAYER_MAX_TEMPERATURE)
    @tent_temperature = nil
    commit!(updated)
  end

  def save
    @database.flush_state(@world_id, @save_token)
    true
  end

  # Nonblocking check for UI timers, including while the simulation is paused.
  def check_save
    @database.check_save(@world_id, @save_token)
    true
  end

  # A failed background write retains the latest snapshot. Fix the underlying
  # problem, then call this explicitly to retry it.
  def retry_save
    @database.retry_state(@world_id, @save_token)
  end

  def close
    @database.close_session(@world_id, @save_token)
  end

  def respawn
    raise ArgumentError, 'player is alive' unless @state.fetch('health').zero?

    before = copy(@state)
    record_death!(before) unless before['death_recorded']
    updated = engine_action(before, 'respawn')
    updated['inventory_layout'] = before.fetch('inventory_layout')
    updated['death_recorded'] = false
    commit!(updated)
    @player_temperature = ambient_temperature
  end

  def collect_drop(index)
    raise ArgumentError, 'player is dead' if @state.fetch('health').zero?
    updated = copy(@state)
    drop = updated.fetch('drops').fetch(index)
    distance = (drop.fetch('x') - updated.fetch('x')).abs + (drop.fetch('y') - updated.fetch('y')).abs
    raise ArgumentError, 'drop is out of reach' if distance > 1

    # Сумка первой: тогда не поместившиеся вещи из выпавшего набора уйдут в неё.
    drop.fetch('items').sort_by { |item, _| item == 'bag' ? 0 : 1 }.each do |item, count|
      next if count.zero?

      total = updated.fetch('inventory').fetch(item) + count
      raise ArgumentError, "too many #{item}" if total > InventoryLayout::MAX_U32
      if InventoryLayout::UNIQUE_ITEMS.include?(item) && total > 1
        raise InventoryLayout::FullError, "already carrying #{item}"
      end

      InventoryLayout.add!(updated.fetch('inventory_layout'), item, count)
      updated.fetch('inventory')[item] = total
    end
    updated.fetch('drops').delete_at(index)
    commit!(updated)
  end

  def chest_take_item(chest_x, chest_y, item)
    raise ArgumentError, 'player is dead' if @state.fetch('health').zero?

    updated = copy(@state)
    distance = (chest_x - updated.fetch('x')).abs + (chest_y - updated.fetch('y')).abs
    raise ArgumentError, 'chest is out of reach' if distance > 1

    chest = updated.fetch('chests', []).find { |entry| entry['x'] == chest_x && entry['y'] == chest_y }
    raise ArgumentError, 'chest not found' unless chest

    items = chest.fetch('items')
    count = items.fetch(item, 0)
    raise ArgumentError, 'chest is empty' unless count.is_a?(Integer) && count.positive?

    total = updated.fetch('inventory').fetch(item) + count
    raise ArgumentError, "too many #{item}" if total > InventoryLayout::MAX_U32
    if InventoryLayout::UNIQUE_ITEMS.include?(item) && total > 1
      raise InventoryLayout::FullError, "already carrying #{item}"
    end

    InventoryLayout.add!(updated.fetch('inventory_layout'), item, count)
    updated.fetch('inventory')[item] = total
    items.delete(item)
    commit!(updated)
  end

  private

  def reconcile_selected_food!(layout, selected, updated)
    before = @state.fetch('inventory')
    InventoryLayout.validate!(layout, before)
    expected = before.dup
    if @state.fetch('health').positive?
      item = selected.fetch('item')
      expected[item] -= 1
      selected['count'] -= 1
      index = layout.fetch('selected_hotbar')
      layout.fetch('slots')[index] = nil if selected['count'].zero?
      return_container!(layout, 'slots', index, item, expected)
    end
    unless updated.fetch('inventory') == expected
      raise ArgumentError, 'unexpected Rust selected food result'
    end
    InventoryLayout.validate!(layout, expected)
  end

  def return_container!(layout, area, index, item, expected)
    container = RETURNED_ITEMS[item]
    return unless container

    expected[container] += 1
    if layout.fetch(area)[index]
      InventoryLayout.add!(layout, container, 1)
    else
      layout[area][index] = { 'item' => container, 'count' => 1 }
    end
  end

  def engine_action(state, action)
    time = @clock.at(state.fetch('world_seconds'))
    climate = Climate.at(time, state.fetch('seed'))
    temperature = action == 'inspect' ? climate.fetch(:temperature) :
                                        (@player_temperature || climate.fetch(:temperature))
    month = time.fetch(:month)
    weather = climate.fetch(:weather)
    input = state.merge('climate_context' => {
      'temperature' => temperature.round, 'frozen' => climate.fetch(:ice) >= 0.65,
      'ambient_temperature' => climate.fetch(:temperature).round,
      'snow_target' => Climate.snow_at(time).round(4),
      'snowing' => weather == :snow,
      'snow_clears' => %w[Май Июнь Июль Август Сентябрь Октябрь].include?(month),
      'rain' => weather == :rain,
      'leaf_fall' => climate.fetch(:falling_leaves, 0.0).to_f.round(4)
    }, 'player_torch' => holding_torch?(state))
    result = JSON.parse(SurviveEngine.game_action(JSON.generate(input), action))
    %w[drops death_recorded world_seconds].each { |key| result[key] = copy(state[key]) if state.key?(key) }
    result['world_seconds'] += 1 if action == 'tick' && state.fetch('health').positive?
    apply_eating_heal(state, result, action)
    apply_hunger_regeneration(result, action)
    result
  end

  def apply_eating_heal(state, result, action)
    return unless EATING_ACTIONS.include?(action)

    gained = result.fetch('hunger', 0).to_i - state.fetch('hunger', 0).to_i
    return if gained <= 0

    health = result.fetch('health', 0).to_i
    return if health.zero? || health >= 100

    heal = [gained / 2, 1].max
    result['health'] = [health + heal, 100].min
  end

  def apply_hunger_regeneration(result, action)
    return unless action == 'tick'

    health = result.fetch('health', 0).to_i
    return if health.zero? || health >= 100
    return if result.fetch('hunger', 0).to_i < HUNGER_REGEN_THRESHOLD
    return if result.fetch('ticks', 0).to_i % HUNGER_REGEN_INTERVAL != 0

    body = @player_temperature
    return if body.nil? || body.negative? || body >= Climate::OVERHEAT_TEMPERATURE

    result['health'] = [health + 1, 100].min
  end

  def ambient_temperature(state = @state)
    Climate.at(@clock.at(state.fetch('world_seconds')), state.fetch('seed')).fetch(:temperature).to_f
  rescue StandardError
    15.0
  end

  # Стартовый снег: мир, начатый в снежный сезон (ноябрь–апрель), получает
  # покров по календарю. В остальное время снег появляется только в снегопад.
  def initial_snow_depth(time)
    Climate.snow_at(time).round(4)
  end

  # Запоминает температуру тела в момент залезания в палатку: сон не сбрасывает
  # её к утреннему воздуху, а сохраняет ту, с которой игрок забрался внутрь.
  def remember_tent_temperature(action)
    return unless action.is_a?(String) && action.start_with?('enter_tent:')
    return if @player_temperature.nil?

    @tent_temperature = @player_temperature
  end

  def update_player_temperature!(state = @state)
    ambient = ambient_temperature(state)
    @player_temperature = ambient if @player_temperature.nil?
    target = campfire_warmth_target(state, ambient)
    rate = target >= @player_temperature ? PLAYER_HEAT_RATE : PLAYER_COOL_RATE
    # Шерстяная броня ускоряет согревание пропорционально надетым частям сета.
    if target > @player_temperature
      rate *= 1.0 + wool_armor_warmth_bonus(state) / WOOL_ARMOR_WARMTH_BONUS
    end
    @player_temperature = if target >= @player_temperature
                            [@player_temperature + rate, target].min
                          else
                            [@player_temperature - rate, target].max
                          end
    @player_temperature = @player_temperature.clamp(PLAYER_MIN_TEMPERATURE, PLAYER_MAX_TEMPERATURE)
  end

  def wool_armor_warmth_bonus(state = @state)
    layout = state.is_a?(Hash) ? state['inventory_layout'] : nil
    WOOL_ARMOR_WARMTH.sum { |item, bonus| InventoryLayout.worn?(layout, item) ? bonus : 0.0 }
  end

  def wool_armor_full_set?(state = @state)
    layout = state.is_a?(Hash) ? state['inventory_layout'] : nil
    InventoryLayout::ARMOR_SLOT_ITEMS.all? { |item| InventoryLayout.worn?(layout, item) }
  end

  # Игрок держит зажжённый факел: выбранный слот хотбара или вторая рука.
  def holding_torch?(state = @state)
    layout = state.is_a?(Hash) ? state['inventory_layout'] : nil
    return false unless layout.is_a?(Hash)

    slots = layout['slots']
    index = layout['selected_hotbar'].to_i
    selected = slots.is_a?(Array) ? slots[index] : nil
    return true if selected.is_a?(Hash) && selected['item'] == 'torch'

    offhand = Array(layout['offhand'])[0]
    offhand.is_a?(Hash) && offhand['item'] == 'torch'
  end
  public :holding_torch?

  def campfire_warmth_target(state, ambient)
    px = state.fetch('x')
    py = state.fetch('y')
    near_lit_fire = state.fetch('fires', []).any? do |fire|
      fire['lit'] && (fire.fetch('x') - px).abs + (fire.fetch('y') - py).abs <= CAMPFIRE_WARMTH_RADIUS
    end
    # Зажжённый факел в руке лишь слегка согревает (без комфорт-минимума костра).
    target = ambient
    if near_lit_fire
      target = [ambient + CAMPFIRE_WARMTH_BONUS, CAMPFIRE_COMFORT_TEMPERATURE].max
    end
    if holding_torch?(state)
      target = [target, ambient + TORCH_WARMTH_BONUS].max
    end
    # Каждая надетая часть шерстяного сета греет в любую погоду: в холод спасает,
    # а вне отрицательных температур приводит к перегреву от +25 °C.
    # Полный сет дополнительно даёт комфортный минимум +5 °C.
    bonus = wool_armor_warmth_bonus(state)
    if bonus.positive?
      warm_target = ambient + bonus
      if wool_armor_full_set?(state)
        warm_target = [warm_target, WOOL_ARMOR_COMFORT_TEMPERATURE].max
      end
      target = [target, warm_target].max
    end
    target.clamp(PLAYER_MIN_TEMPERATURE, PLAYER_MAX_TEMPERATURE)
  end

  # Переводит старую одиночную wool_armor в wool_chestplate в layout’е.
  def migrate_legacy_wool_armor!(layout)
    moved = false
    %w[slots craft offhand].each do |area|
      Array(layout[area]).each do |stack|
        next unless stack.is_a?(Hash) && stack['item'] == 'wool_armor'

        stack['item'] = 'wool_chestplate'
        moved = true
      end
    end
    if layout['cursor'].is_a?(Hash) && layout['cursor']['item'] == 'wool_armor'
      layout['cursor']['item'] = 'wool_chestplate'
      moved = true
    end
    if layout['armor'].is_a?(Array)
      chestplate_slot = InventoryLayout::ARMOR_SLOT_ITEMS.index('wool_chestplate')
      layout['armor'].each_with_index do |stack, index|
        next unless stack.is_a?(Hash) && stack['item'] == 'wool_armor'

        layout['armor'][index] = nil
        if layout['armor'][chestplate_slot].nil?
          layout['armor'][chestplate_slot] = { 'item' => 'wool_chestplate', 'count' => 1 }
        end
        moved = true
      end
    end
    moved
  end

  def copy(value)
    JSON.parse(JSON.generate(value))
  end

  # Переводит старые сохранения снега в формат движка: глубина в state['snow'],
  # следы — числовые записи {x,y,d,k,t,o} (d: 0..7, k: 0 игрок / 1 моб).
  def migrate_snow_state!(state)
    snow = state['snow']
    legacy_tracks = nil
    if snow.is_a?(Hash) && snow['tracks'].is_a?(Array)
      legacy_tracks = snow.delete('tracks')
    end
    raw_tracks = state['snow_tracks'].is_a?(Array) ? state['snow_tracks'] : (legacy_tracks || [])
    tracks = raw_tracks.filter_map { |track| normalize_snow_track(track) }
    state['snow_tracks'] = tracks.last(400)
    depth = snow.is_a?(Hash) && snow['depth'].is_a?(Numeric) ? snow['depth'].to_f.clamp(0.0, 1.0) : nil
    state['snow'] = { 'depth' => depth || initial_snow_depth(@clock.at(state.fetch('world_seconds'))) }
  end

  def normalize_snow_track(track)
    return nil unless track.is_a?(Hash) && track['x'].is_a?(Integer) && track['y'].is_a?(Integer)

    direction = if track['d'].is_a?(Numeric)
                  track['d'].to_i
                else
                  { 'right' => 0, 'left' => 1, 'down' => 2, 'up' => 3,
                    'down_right' => 4, 'down_left' => 5, 'up_right' => 6, 'up_left' => 7 }[track['d']]
                end
    kind = if track['k'].is_a?(Numeric)
             track['k'].to_i
           else
             track['k'] == 'player' ? 0 : 1
           end
    return nil unless direction.is_a?(Integer) && direction.between?(0, 7) && kind.between?(0, 1)

    time = track['t'].is_a?(Integer) ? track['t'] : 0
    offset = track['o'].to_i.between?(0, 1) ? track['o'].to_i : 0
    { 'x' => track['x'], 'y' => track['y'], 'd' => direction, 'k' => kind, 't' => time, 'o' => offset }
  end

  def deep_freeze(value)
    case value
    when Hash
      value.each { |key, item| deep_freeze(key); deep_freeze(item) }
    when Array
      value.each { |item| deep_freeze(item) }
    end
    value.freeze
  end

  def commit!(updated)
    record_death!(updated) if updated.fetch('health').zero? && @state.fetch('health').positive?
    InventoryLayout.validate!(updated.fetch('inventory_layout'), updated.fetch('inventory'))
    @database.check_save(@world_id, @save_token)
    return false if updated == @state

    snapshot = deep_freeze(updated)
    @database.enqueue_state(@world_id, @save_token, snapshot)
    @state = snapshot
    true
  end

  def record_death!(state)
    unless @keep_inventory
      items = state.fetch('inventory')
      if items.values.any?(&:positive?)
        state['drops'] ||= []
        state['drops'] << { 'x' => state.fetch('x'), 'y' => state.fetch('y'), 'items' => items.dup }
        state['inventory'] = items.transform_values { 0 }
        state['inventory_layout'] = InventoryLayout.empty
      end
    end
    state['death_recorded'] = true
  end

  def validate_drops!(drops)
    raise ArgumentError, 'invalid dropped items' unless drops.is_a?(Array)

    drops.each do |drop|
      unless drop.is_a?(Hash) && drop['x'].is_a?(Integer) && drop['y'].is_a?(Integer) &&
             drop['x'].abs <= 1_000_000_000 && drop['y'].abs <= 1_000_000_000
        raise ArgumentError, 'invalid dropped item position'
      end
      InventoryLayout.validate_totals!(drop.fetch('items'))
    end
  end

  def save!(state)
    @database.save_state(@world_id, state)
  end
end
