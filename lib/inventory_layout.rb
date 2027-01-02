# frozen_string_literal: true

# Validates and edits a detached, JSON-compatible inventory layout.
module InventoryLayout
  ITEMS = %w[wood stone apples berries axe pickaxe planks campfire lighter raw_meat cooked_meat oar boat iron iron_axe iron_pickaxe chest shears wool wool_helmet wool_chestplate wool_leggings wool_boots coal torch tent bucket milk_bucket leather bag].freeze
  UNIQUE_ITEMS = %w[axe pickaxe lighter iron_axe iron_pickaxe shears wool_helmet wool_chestplate wool_leggings wool_boots bag].freeze
  # Стеки как в Minecraft: вёдра по 16, ведро с молоком не складывается.
  STACK_LIMITS = { 'bucket' => 16, 'milk_bucket' => 1 }.freeze
  BAG_SLOT_COUNT = 27
  # Полный сет шерстяной брони: слоты идут в порядке шлем, нагрудник, штаны, ботинки.
  ARMOR_SLOT_ITEMS = %w[wool_helmet wool_chestplate wool_leggings wool_boots].freeze
  ARMOR_ITEMS = ARMOR_SLOT_ITEMS
  ARMOR_SLOT_COUNT = ARMOR_SLOT_ITEMS.length
  LEGACY_ITEMS = %w[wood stone apples berries axe].freeze
  RECIPE = { 0 => 'stone', 1 => 'stone', 3 => 'wood', 4 => 'wood', 7 => 'wood' }.freeze
  RECIPES = {
    'axe' => RECIPE,
    'pickaxe' => { 0 => 'stone', 1 => 'stone', 2 => 'stone', 4 => 'wood', 7 => 'wood' }.freeze,
    'planks' => { 0 => 'wood' }.freeze,
    'campfire' => { 0 => 'stone', 2 => 'stone', 6 => 'planks', 7 => 'planks', 8 => 'planks' }.freeze,
    'lighter' => { 0 => 'stone', 3 => 'planks' }.freeze,
    'oar' => { 1 => 'planks', 4 => 'planks' }.freeze,
    'boat' => { 0 => 'oar', 3 => 'planks', 5 => 'planks', 6 => 'planks', 7 => 'planks', 8 => 'planks' }.freeze,
    'iron_axe' => { 0 => 'iron', 1 => 'iron', 3 => 'wood', 4 => 'wood', 7 => 'wood' }.freeze,
    'iron_pickaxe' => { 0 => 'iron', 1 => 'iron', 2 => 'iron', 4 => 'wood', 7 => 'wood' }.freeze,
    'chest' => { 0 => 'planks', 1 => 'planks', 2 => 'planks', 3 => 'planks',
                 5 => 'planks', 6 => 'planks', 7 => 'planks', 8 => 'planks' }.freeze,
    # Как в Minecraft: два слитка железа по диагонали.
    'shears' => { 2 => 'iron', 4 => 'iron' }.freeze,
    # Рецепты полного сета шерстяной брони повторяют формы брони Minecraft.
    'wool_helmet' => { 0 => 'wool', 1 => 'wool', 2 => 'wool',
                       3 => 'wool', 5 => 'wool' }.freeze,
    'wool_chestplate' => { 0 => 'wool', 2 => 'wool', 3 => 'wool', 4 => 'wool', 5 => 'wool',
                           6 => 'wool', 7 => 'wool', 8 => 'wool' }.freeze,
    'wool_leggings' => { 0 => 'wool', 1 => 'wool', 2 => 'wool', 3 => 'wool', 5 => 'wool',
                         6 => 'wool', 8 => 'wool' }.freeze,
    'wool_boots' => { 0 => 'wool', 2 => 'wool', 3 => 'wool', 5 => 'wool' }.freeze,
    # Факел: уголь над доской — четыре штуки, как в Minecraft.
    'torch' => { 1 => 'coal', 4 => 'planks' }.freeze,
    # Палатка: пять шерсти треугольником — три сверху и по одной вниз.
    'tent' => { 0 => 'wool', 1 => 'wool', 2 => 'wool', 4 => 'wool', 7 => 'wool' }.freeze,
    # Ведро из трёх слитков «галочкой», как в Minecraft.
    'bucket' => { 0 => 'iron', 2 => 'iron', 4 => 'iron' }.freeze,
    # Сумка: шесть кожи — ручка сверху, бока и дно.
    'bag' => { 1 => 'leather', 3 => 'leather', 5 => 'leather',
               6 => 'leather', 7 => 'leather', 8 => 'leather' }.freeze
  }.freeze
  RECIPE_OUTPUTS = { 'axe' => 1, 'pickaxe' => 1, 'planks' => 4, 'campfire' => 1, 'lighter' => 1,
                     'oar' => 1, 'boat' => 1, 'iron_axe' => 1, 'iron_pickaxe' => 1, 'chest' => 1,
                     'shears' => 1, 'wool_helmet' => 1, 'wool_chestplate' => 1,
                     'wool_leggings' => 1, 'wool_boots' => 1, 'torch' => 4, 'tent' => 1,
                     'bucket' => 1, 'bag' => 1 }.freeze
  MAX_U32 = (2**32) - 1

  class FullError < StandardError; end

  module_function

  def limit(item)
    return 1 if UNIQUE_ITEMS.include?(item)

    STACK_LIMITS.fetch(item, 64)
  end

  def bag_carried?(layout)
    (layout['slots'] + layout['craft'] + layout['offhand'] + [layout['cursor']])
      .any? { |stack| stack && stack['item'] == 'bag' }
  end

  def validate_totals!(totals)
    unless totals.is_a?(Hash) && totals.keys.sort == ITEMS.sort &&
           totals.all? { |_, n| n.is_a?(Integer) && n.between?(0, MAX_U32) } &&
           UNIQUE_ITEMS.all? { |item| totals[item] <= 1 }
      raise ArgumentError, 'invalid inventory totals'
    end
  end

  def empty
    { 'slots' => Array.new(36), 'craft' => Array.new(9), 'offhand' => [nil],
      'armor' => Array.new(ARMOR_SLOT_COUNT), 'bag' => Array.new(BAG_SLOT_COUNT),
      'cursor' => nil, 'selected_hotbar' => 0 }
  end

  def worn?(layout, item)
    layout.is_a?(Hash) && Array(layout['armor']).any? { |stack| stack.is_a?(Hash) && stack['item'] == item }
  end

  def from_totals(totals)
    validate_totals!(totals)
    layout = empty
    # Сумка первой: тогда не поместившееся в инвентарь может уйти в неё.
    # Порядок остальных предметов — как в ITEMS: sort_by в Ruby нестабилен и
    # переставлял слоты (дерево/камень) от запуска к запуску.
    (['bag'] + (ITEMS - ['bag'])).each { |item| add!(layout, item, totals.fetch(item)) }
    layout
  end

  def validate!(layout, totals)
    validate_totals!(totals)
    unless layout.is_a?(Hash) && layout.keys.sort == %w[armor bag craft cursor offhand selected_hotbar slots] &&
           layout['slots'].is_a?(Array) && layout['slots'].length == 36 &&
           layout['bag'].is_a?(Array) && layout['bag'].length == BAG_SLOT_COUNT &&
           layout['bag'].none? { |stack| stack.is_a?(Hash) && stack['item'] == 'bag' } &&
           layout['craft'].is_a?(Array) && layout['craft'].length == 9 &&
           layout['offhand'].is_a?(Array) && layout['offhand'].length == 1 &&
           layout['armor'].is_a?(Array) && layout['armor'].length == ARMOR_SLOT_COUNT &&
           layout['selected_hotbar'].is_a?(Integer) && layout['selected_hotbar'].between?(0, 8)
      raise ArgumentError, 'invalid inventory layout'
    end

    counts = ITEMS.to_h { |item| [item, 0] }
    layout['armor'].each_with_index do |stack, index|
      next if stack.nil?

      # Каждый слот брони принимает только свою часть сета.
      unless stack.is_a?(Hash) && stack.keys.sort == %w[count item] &&
             stack['item'] == ARMOR_SLOT_ITEMS.fetch(index) && stack['count'] == 1
        raise ArgumentError, 'invalid armor stack'
      end
      counts[stack['item']] += stack['count']
    end
    (layout['slots'] + layout['craft'] + layout['offhand'] + layout['bag'] + [layout['cursor']]).each do |stack|
      next if stack.nil?

      unless stack.is_a?(Hash) && stack.keys.sort == %w[count item] &&
             ITEMS.include?(stack['item']) && stack['count'].is_a?(Integer) &&
             stack['count'].between?(1, limit(stack['item']))
        raise ArgumentError, 'invalid inventory stack'
      end
      counts[stack['item']] += stack['count']
    end
    raise ArgumentError, 'inventory totals do not match layout' unless counts == totals

    true
  end

  # Outputs go to inventory slots, merging first, never into craft or cursor.
  # Если основные слоты заняты и игрок носит сумку, остаток уходит в неё.
  def add!(layout, item, count)
    areas = [layout.fetch('slots')]
    areas << layout.fetch('bag') if item != 'bag' && bag_carried?(layout)
    areas.each do |cells|
      cells.each do |stack|
        next unless stack && stack['item'] == item

        amount = [count, limit(item) - stack['count']].min
        stack['count'] += amount
        count -= amount
      end
      cells.each_index do |i|
        break if count.zero?
        next if cells[i]

        amount = [count, limit(item)].min
        cells[i] = { 'item' => item, 'count' => amount }
        count -= amount
      end
    end
    raise FullError, "not enough inventory space for #{item}" unless count.zero?
  end

  # Consume in stable order, including items placed outside the main inventory.
  def remove!(layout, item, count)
    [layout.fetch('slots'), layout.fetch('craft'), layout.fetch('offhand'), layout.fetch('armor'),
     layout.fetch('bag')].each do |area|
      area.each_index do |i|
        stack = area[i]
        next unless stack && stack['item'] == item

        amount = [count, stack['count']].min
        stack['count'] -= amount
        count -= amount
        area[i] = nil if stack['count'].zero?
      end
    end
    stack = layout['cursor']
    if stack && stack['item'] == item
      amount = [count, stack['count']].min
      stack['count'] -= amount
      count -= amount
      layout['cursor'] = nil if stack['count'].zero?
    end
    raise ArgumentError, "not enough #{item} in inventory layout" unless count.zero?
  end

  def reconcile!(layout, before, after)
    validate!(layout, before)
    validate_totals!(after)
    ITEMS.each { |item| remove!(layout, item, before[item] - after[item]) if before[item] > after[item] }
    ITEMS.each { |item| add!(layout, item, after[item] - before[item]) if after[item] > before[item] }
    validate!(layout, after)
  end

  def recipe?(layout)
    recipe_result(layout) == 'axe'
  end

  def recipe_result(layout)
    recipe_match(layout)&.first
  end

  def recipe_match(layout)
    cells = layout.fetch('craft')
    RECIPES.each do |result, recipe|
      [false, true].each do |mirror|
        points = recipe.map { |index, item| [mirror ? 2 - index % 3 : index % 3, index / 3, item] }
        min_x, max_x = points.map(&:first).minmax
        min_y, max_y = points.map { |point| point[1] }.minmax
        (0..(2 - (max_y - min_y))).each do |dy|
          (0..(2 - (max_x - min_x))).each do |dx|
            pattern = points.to_h { |x, y, item| [(y - min_y + dy) * 3 + x - min_x + dx, item] }
            if cells.each_with_index.all? { |stack, index| stack&.fetch('item') == pattern[index] }
              return [result, pattern]
            end
          end
        end
      end
    end
    nil
  end

  def fill_recipe!(layout, result)
    recipe = RECIPES.fetch(result)
    layout.fetch('craft').each do |stack|
      add!(layout, stack.fetch('item'), stack.fetch('count')) if stack
    end
    layout['craft'] = Array.new(9)
    recipe.each do |index, item|
      slots = layout.fetch('slots')
      slot_index = slots.index { |stack| stack && stack['item'] == item }
      raise ArgumentError, "not enough #{item} for recipe" unless slot_index

      slots[slot_index]['count'] -= 1
      slots[slot_index] = nil if slots[slot_index]['count'].zero?
      layout['craft'][index] = { 'item' => item, 'count' => 1 }
    end
  end

  def click!(layout, area, index, button)
    raise ArgumentError, 'invalid inventory area' unless %w[slots craft offhand armor bag].include?(area)
    cells = layout.fetch(area)
    raise ArgumentError, 'invalid inventory index' unless index.is_a?(Integer) && index.between?(0, cells.length - 1)
    # Сумку в саму себя не положить.
    return layout if area == 'bag' && layout['cursor'] && layout['cursor']['item'] == 'bag'
    raise ArgumentError, 'invalid inventory button' unless %i[left right].include?(button)

    slot = cells[index]
    cursor = layout['cursor']
    if area == 'armor'
      # В каждый слот брони кладётся только соответствующая часть сета.
      return layout if cursor && cursor['item'] != ARMOR_SLOT_ITEMS.fetch(index)
    elsif cursor && ARMOR_ITEMS.include?(cursor['item']) && slot && slot['item'] != cursor['item']
      # Броню нельзя смешивать со стеками других предметов.
      return layout
    end
    if button == :left
      if cursor.nil? || slot.nil?
        cells[index], layout['cursor'] = cursor, slot
      elsif cursor['item'] != slot['item']
        cells[index], layout['cursor'] = cursor, slot
      else
        amount = [cursor['count'], limit(slot['item']) - slot['count']].min
        slot['count'] += amount
        cursor['count'] -= amount
        layout['cursor'] = nil if cursor['count'].zero?
      end
    elsif cursor.nil? && slot
      amount = (slot['count'] + 1) / 2
      layout['cursor'] = { 'item' => slot['item'], 'count' => amount }
      slot['count'] -= amount
      cells[index] = nil if slot['count'].zero?
    elsif cursor && (slot.nil? || (slot['item'] == cursor['item'] && slot['count'] < limit(slot['item'])))
      if slot
        slot['count'] += 1
      else
        cells[index] = { 'item' => cursor['item'], 'count' => 1 }
      end
      cursor['count'] -= 1
      layout['cursor'] = nil if cursor['count'].zero?
    end
  end
end
