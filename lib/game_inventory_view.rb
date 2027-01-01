# frozen_string_literal: true

module GameInventoryView
  ITEM_LABELS = {
    'wood' => 'Древесина', 'stone' => 'Камень', 'apples' => 'Яблоки',
    'berries' => 'Ягоды', 'axe' => 'Топор', 'pickaxe' => 'Кирка',
    'planks' => 'Доски', 'campfire' => 'Костёр', 'lighter' => 'Зажигалка',
    'raw_meat' => 'Сырое мясо', 'cooked_meat' => 'Жареное мясо',
    'oar' => 'Весло', 'boat' => 'Лодка', 'iron' => 'Железо',
    'iron_axe' => 'Железный топор', 'iron_pickaxe' => 'Железная кирка', 'chest' => 'Сундук',
    'shears' => 'Ножницы', 'wool' => 'Шерсть',
    'wool_helmet' => 'Шерстяной шлем', 'wool_chestplate' => 'Шерстяной нагрудник',
    'wool_leggings' => 'Шерстяные штаны', 'wool_boots' => 'Шерстяные ботинки',
    'coal' => 'Уголь', 'torch' => 'Факел', 'tent' => 'Палатка',
    'bucket' => 'Ведро', 'milk_bucket' => 'Ведро молока', 'leather' => 'Кожа', 'bag' => 'Сумка'
  }.freeze

  # Верхняя информация (здоровье, сытость, температуры): остаётся видна
  # даже когда экран гаснет во время сна в палатке.
  def draw_top_status(state)
    bar_width = [[@width * 0.19, 210].min, 120].max
    status_x = @width - bar_width - 24
    unless state.dig('world_rules', 'game_mode') == 'Творческий'
      draw_status_bar('Здоровье', state.fetch('health'), status_x, 16, bar_width, [190, 65, 53])
      draw_status_bar('Сытость', state.fetch('hunger'), status_x, 60, bar_width, [210, 156, 54])
    end
    return unless state.key?('world_seconds') && @game_session.respond_to?(:clock)

    seconds = @sleep && @sleep[:display_seconds] ? @sleep[:display_seconds].round : state.fetch('world_seconds')
    air_temperature = Climate.at(@game_session.clock.at(seconds), state.fetch('seed')).fetch(:temperature)
    player_temperature = @game_session.respond_to?(:player_temperature) ? @game_session.player_temperature : air_temperature
    air_value = "#{format('%+.1f', air_temperature)} °C"
    player_value = "#{format('%+.1f', player_temperature)} °C"
    player_shade = if player_temperature < 0
                     [171, 222, 247]
                   elsif player_temperature >= Climate::OVERHEAT_TEMPERATURE
                     [246, 93, 29]
                   else
                     :text
                   end
    draw_text("#{@locale.translate('Воздух')}: #{air_value}", status_x, 101, bar_width, size: 10, shade: :text)
    draw_text("#{@locale.translate('Игрок')}: #{player_value}", status_x, 117, bar_width, size: 10, shade: player_shade)
  end

  def draw_game_hud(state)
    draw_top_status(state)
    if @eating
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - @eating.fetch(:started_at)
      progress = (elapsed / WorldsMenu::EAT_HOLD_DURATION).clamp(0.0, 1.0)
      rectangle(@width / 2.0 - 43, @height / 2.0 + 34, 86, 8) { fill rgb([28, 29, 22], 0.9) }
      rectangle(@width / 2.0 - 41, @height / 2.0 + 36, 82 * progress, 4) { fill rgb([210, 156, 54]) }
    end

    layout = @game_session.inventory_layout
    size = [[(@width - 30) / 9.0, 56].min, 20].max
    x = (@width - 9 * size) / 2.0
    y = @height - size - 12
    slots = layout.fetch('slots').first(9)
    selected_index = layout.fetch('selected_hotbar')
    stacks = slots.map { |stack| stack && stack.values_at('item', 'count') }
    cached_hud_layer([:hotbar, stacks, selected_index, @high_contrast], x, y, 9 * size, size) do |left, top|
      slots.each_with_index do |stack, index|
        draw_inventory_slot(left + index * size, top, size, stack, selected: selected_index == index)
      end
    end
    9.times do |index|
      register_target(x + index * size, y, size, size, -> { inventory_operation { @game_session.select_hotbar(index) } })
    end
    selected = layout.fetch('slots')[layout.fetch('selected_hotbar')]
    if selected
      draw_text(ITEM_LABELS.fetch(selected.fetch('item')), x, y - 25, size * 9,
                size: 12, shade: :text, align: :center)
    end
    message = state.fetch('message')
    if instance_variable_defined?(:@hint_message) && @hint_message && @hint_until &&
       Process.clock_gettime(Process::CLOCK_MONOTONIC) < @hint_until
      message = @hint_message
    end
    unless message == 'Подойдите к дереву, кусту или камню и нажмите «Собрать».'
      draw_text(message, 16, @height - size - 48, @width - 32, size: 11, shade: :text, align: :center)
    end
    if @subtitles && @last_sound_event && @last_sound_at &&
       Process.clock_gettime(Process::CLOCK_MONOTONIC) - @last_sound_at < 2.5
      caption = respond_to?(:sound_caption, true) ? sound_caption(@last_sound_event) : @last_sound_event.to_s
      draw_text("[Звук] #{caption}", 16, @height - size - 68, @width - 32, size: 10,
                shade: [255, 235, 150], align: :center)
    end
  end

  def draw_status_bar(label, value, x, y, width, color)
    key = [:status, label, value, color, @high_contrast, @locale.language]
    cached_hud_layer(key, x - 6, y - 5, width + 12, 38) do |left, top|
      inner = left + 6
      baseline = top + 5
      fill_rectangle(left, top, width + 12, 38, [28, 29, 22], 0.88)
      draw_text(label, inner, baseline - 1, width * 0.55, size: 10, shade: :text)
      draw_text("#{value} / 100", inner + width * 0.5, baseline - 1, width * 0.5, size: 10, shade: :text,
                align: :right)
      fill_rectangle(inner, baseline + 17, width, 11, [15, 17, 15])
      fill_width = (width - 4) * value.clamp(0, 100) / 100.0
      fill_rectangle(inner + 2, baseline + 19, fill_width, 7, color) if fill_width.positive?
    end
  end

  def draw_inventory_overlay
    layout = @game_session.inventory_layout
    rectangle(0, 0, @width, @height) { fill rgb([12, 15, 12], 0.72) }
    size = [[(@width - 100) / 15.2, (@height - 105) / 7.6, 62].min, 15].max
    book_width = 3 * size
    width = size * 9 + 32
    character_width = size * 3.4
    height = size * 7.6 + 66
    total_width = book_width + 8 + width + 8 + character_width
    x = (@width - total_width) / 2.0 + book_width + 8
    y = (@height - height) / 2.0
    rectangle(x + 5, y + 6, width, height) { fill rgb([10, 10, 8], 0.65) }
    rectangle(x, y, width, height) { fill rgb([187, 180, 161]) }
    rectangle(x + 4, y + 4, width - 8, height - 8) { fill rgb([93, 92, 80]) }
    book_x = x - book_width - 8
    rectangle(book_x, y, book_width, height) { fill rgb([187, 180, 161]) }
    rectangle(book_x + 4, y + 4, book_width - 8, height - 8) { fill rgb([67, 83, 64]) }
    draw_text('РЕЦЕПТЫ', book_x + 8, y + 10, book_width - 16, size: 12, weight: :bold, shade: :text)
    @recipe_page ||= 0
    recipe_pages = (InventoryLayout::RECIPES.size + 2) / 3
    InventoryLayout::RECIPES.to_a.slice(@recipe_page * 3, 3).each_with_index do |(item, recipe), index|
      recipe_y = y + 40 + index * (size * 1.5 + 12)
      draw_inventory_slot(book_x + 8, recipe_y, size,
                          { 'item' => item, 'count' => InventoryLayout::RECIPE_OUTPUTS.fetch(item) })
      mini = (book_width - size - 24) / 3.0
      recipe.each do |cell, ingredient|
        draw_game_sprite(ingredient, book_x + size + 14 + cell % 3 * mini,
                         recipe_y + cell / 3 * mini, mini, mini)
      end
      draw_text(ITEM_LABELS.fetch(item), book_x + 8, recipe_y + size + 2,
                book_width - 16, size: 11, shade: :text)
      register_target(book_x + 8, recipe_y, book_width - 16, size * 1.4,
                      -> { inventory_operation { @game_session.fill_recipe(item) } if @mouse_button == 1 })
    end
    if recipe_pages > 1
      button('<', book_x + 8, y + height - 35, 32, 26, compact: true,
             disabled: @recipe_page.zero?) { @recipe_page -= 1 }
      button('>', book_x + book_width - 40, y + height - 35, 32, 26, compact: true,
             disabled: @recipe_page >= recipe_pages - 1) { @recipe_page += 1 }
      draw_text("#{@recipe_page + 1} / #{recipe_pages}", book_x + 40, y + height - 30,
                book_width - 80, size: 10, shade: :text, align: :center)
    end
    character_x = x + width + 8
    rectangle(character_x + 5, y + 6, character_width, height) { fill rgb([10, 10, 8], 0.65) }
    rectangle(character_x, y, character_width, height) { fill rgb([187, 180, 161]) }
    rectangle(character_x + 4, y + 4, character_width - 8, height - 8) { fill rgb([93, 92, 80]) }
    draw_text('Игрок', character_x + 10, y + 10, character_width - 20, size: 12, weight: :bold, shade: :text)
    avatar_width = size * 1.7
    avatar_height = size * 2.1
    avatar_x = character_x + (character_width - avatar_width) / 2.0
    avatar_y = y + 34
    draw_game_sprite(player_sprite, avatar_x, avatar_y, avatar_width, avatar_height)
    hand_label_y = avatar_y + avatar_height + 6
    draw_text('ВТОРАЯ РУКА', character_x + 10, hand_label_y, character_width - 20,
              size: 10, shade: :text, align: :center)
    hand_size = size
    inventory_grid_slot('offhand', 0, character_x + (character_width - hand_size) / 2.0,
                        hand_label_y + 16, hand_size, layout.fetch('offhand')[0])
    armor_title_y = hand_label_y + 16 + hand_size + 12
    draw_text('БРОНЯ', character_x + 10, armor_title_y, character_width - 20,
              size: 11, weight: :bold, shade: :text, align: :center)
    armor_cell = [((character_width - 28) / 2.0), size * 0.8].min
    armor_start_x = character_x + (character_width - armor_cell * 2 - 8) / 2.0
    armor_start_y = armor_title_y + 20
    4.times do |index|
      slot_x = armor_start_x + (index % 2) * (armor_cell + 8)
      slot_y = armor_start_y + (index / 2) * (armor_cell + 8)
      inventory_grid_slot('armor', index, slot_x, slot_y, armor_cell, layout.fetch('armor')[index])
    end
    draw_text('СОЗДАНИЕ', x + 16, y + 10, width - 32, size: 12, weight: :bold, shade: :text)
    button('Закрыть', x + width - 100, y + 5, 90, 26, compact: true) do
      if @mouse_button == 1
        @drag_origin = nil
        @right_drag = nil
        @game_overlay = nil
      end
    end

    grid_x = x + 16
    grid_y = y + 34
    9.times do |index|
      slot_x = grid_x + (index % 3) * size
      slot_y = grid_y + (index / 3) * size
      inventory_grid_slot('craft', index, slot_x, slot_y, size, layout.fetch('craft')[index])
    end
    result_x = grid_x + 5 * size
    draw_text('→', grid_x + 3.5 * size, grid_y + size, size, size: 22, shade: :text, align: :center)
    result_item = @game_session.craft_result
    result = result_item ? { 'item' => result_item, 'count' => InventoryLayout::RECIPE_OUTPUTS.fetch(result_item) } : nil
    draw_inventory_slot(result_x, grid_y + size, size, result, selected: !result.nil?)
    register_target(result_x, grid_y + size, size, size,
                    -> { inventory_operation { @game_session.craft_from_grid } if @mouse_button == 1 })
    @hit_targets.last[:inventory_slot] = ['result', 0]

    items_y = grid_y + size * 3 + 22
    draw_text('ИНВЕНТАРЬ', grid_x, items_y - 19, width - 32, size: 12, weight: :bold, shade: :text)
    27.times do |offset|
      index = offset + 9
      inventory_grid_slot('slots', index, grid_x + (offset % 9) * size,
                          items_y + (offset / 9) * size, size, layout.fetch('slots')[index])
    end
    hotbar_y = items_y + size * 3 + size * 0.18
    9.times do |index|
      inventory_grid_slot('slots', index, grid_x + index * size, hotbar_y, size, layout.fetch('slots')[index],
                          selected: layout.fetch('selected_hotbar') == index)
    end
    cursor = layout.fetch('cursor')
    draw_inventory_stack(@mouse_x - size * 0.35, @mouse_y - size * 0.35, size * 0.7, cursor) if cursor
  end

  def draw_bag_overlay
    layout = @game_session.inventory_layout
    rectangle(0, 0, @width, @height) { fill rgb([12, 15, 12], 0.72) }
    size = [[(@width - 100) / 11.0, (@height - 160) / 9.8, 54].min, 15].max
    width = size * 9 + 32
    height = size * 7.18 + 106
    x = (@width - width) / 2.0
    y = (@height - height) / 2.0
    rectangle(x + 5, y + 6, width, height) { fill rgb([10, 10, 8], 0.65) }
    rectangle(x, y, width, height) { fill rgb([187, 180, 161]) }
    rectangle(x + 4, y + 4, width - 8, height - 8) { fill rgb([93, 92, 80]) }
    draw_text('СУМКА', x + 16, y + 10, width - 32, size: 13, weight: :bold, shade: :text)
    button('Закрыть', x + width - 100, y + 5, 90, 26, compact: true) do
      if @mouse_button == 1
        @drag_origin = nil
        @right_drag = nil
        @game_overlay = nil
      end
    end

    bag_y = y + 42
    InventoryLayout::BAG_SLOT_COUNT.times do |index|
      inventory_grid_slot('bag', index, x + 16 + (index % 9) * size, bag_y + (index / 9) * size,
                          size, layout.fetch('bag')[index])
    end
    inv_y = bag_y + size * 3 + 26
    draw_text('ИНВЕНТАРЬ', x + 16, inv_y - 18, width - 32, size: 12, weight: :bold, shade: :text)
    27.times do |offset|
      index = offset + 9
      inventory_grid_slot('slots', index, x + 16 + (offset % 9) * size, inv_y + (offset / 9) * size,
                          size, layout.fetch('slots')[index])
    end
    hotbar_y = inv_y + size * 3 + size * 0.18
    9.times do |index|
      inventory_grid_slot('slots', index, x + 16 + index * size, hotbar_y, size, layout.fetch('slots')[index],
                          selected: layout.fetch('selected_hotbar') == index)
    end
    cursor = layout.fetch('cursor')
    draw_inventory_stack(@mouse_x - size * 0.35, @mouse_y - size * 0.35, size * 0.7, cursor) if cursor
  end

  def draw_chest_overlay
    chest = @game_session.state.fetch('chests', []).find do |entry|
      entry['x'] == @chest_open&.first && entry['y'] == @chest_open&.last
    end
    unless chest
      @game_overlay = nil
      @chest_open = nil
      @chest_drag = nil
      return
    end

    layout = @game_session.inventory_layout
    rectangle(0, 0, @width, @height) { fill rgb([12, 15, 12], 0.72) }
    size = [[(@width - 100) / 11.0, (@height - 160) / 9.8, 54].min, 15].max
    width = size * 9 + 32
    height = size * 7.18 + 136
    x = (@width - width) / 2.0
    y = (@height - height) / 2.0
    rectangle(x + 5, y + 6, width, height) { fill rgb([10, 10, 8], 0.65) }
    rectangle(x, y, width, height) { fill rgb([187, 180, 161]) }
    rectangle(x + 4, y + 4, width - 8, height - 8) { fill rgb([93, 92, 80]) }
    draw_text('СУНДУК', x + 16, y + 10, width - 32, size: 13, weight: :bold, shade: :text)
    button('Закрыть', x + width - 100, y + 5, 90, 26, compact: true) do
      if @mouse_button == 1
        @chest_drag = nil
        @chest_open = nil
        @game_overlay = nil
      end
    end
    draw_text('Содержимое сундука', x + 16, y + 36, width - 32, size: 10, shade: :muted)
    chest_items = InventoryLayout::ITEMS.filter_map do |item|
      count = chest.fetch('items', {}).fetch(item, 0)
      { 'item' => item, 'count' => count } if count.positive?
    end
    chest_x = x + 16
    chest_y = y + 54
    27.times do |index|
      stack = chest_items[index]
      slot_x = chest_x + (index % 9) * size
      slot_y = chest_y + (index / 9) * size
      dragging = @chest_drag && stack && @chest_drag[:item] == stack['item']
      draw_inventory_slot(slot_x, slot_y, size, stack, selected: dragging)
      register_target(slot_x, slot_y, size, size, -> {})
      @hit_targets.last[:chest_slot] = stack && stack['item']
    end

    inv_y = chest_y + size * 3 + 26
    draw_text('ИНВЕНТАРЬ', x + 16, inv_y - 18, width - 32, size: 12, weight: :bold, shade: :text)
    27.times do |offset|
      index = offset + 9
      slot_x = x + 16 + (offset % 9) * size
      slot_y = inv_y + (offset / 9) * size
      draw_inventory_slot(slot_x, slot_y, size, layout.fetch('slots')[index])
    end
    hotbar_y = inv_y + size * 3 + size * 0.18
    9.times do |index|
      draw_inventory_slot(x + 16 + index * size, hotbar_y, size, layout.fetch('slots')[index],
                          selected: layout.fetch('selected_hotbar') == index)
    end
    @chest_drop_bounds = [x + 16, inv_y, width - 32, size * 4 + size * 0.18]
    draw_text('Перетащите предмет из сундука в инвентарь', x + 16, y + height - 30, width - 32,
              size: 10, shade: :muted, align: :center)
    if @chest_drag
      count = chest.fetch('items', {}).fetch(@chest_drag[:item], 0)
      if count.positive?
        draw_inventory_stack(@mouse_x - size * 0.35, @mouse_y - size * 0.35, size * 0.7,
                             { 'item' => @chest_drag[:item], 'count' => count })
      end
    end
  end

  def inventory_grid_slot(area, index, x, y, size, stack, selected: false)
    draw_inventory_slot(x, y, size, stack, selected: selected)
    register_target(x, y, size, size, lambda {
      inventory_operation { @game_session.inventory_click(area, index, button: @mouse_button == 1 ? :left : :right) }
    })
    @hit_targets.last[:inventory_slot] = [area, index]
  end

  def draw_inventory_slot(x, y, size, stack, selected: false)
    fill_rectangle(x, y, size - 2, size - 2, selected ? [231, 211, 146] : [45, 44, 37])
    fill_rectangle(x + 3, y + 3, size - 8, size - 8, [110, 109, 96])
    fill_rectangle(x + 5, y + 5, size - 12, size - 12, [78, 79, 69])
    draw_inventory_stack(x + 5, y + 5, size - 12, stack) if stack
  end

  def draw_inventory_stack(x, y, size, stack)
    draw_game_sprite(stack.fetch('item'), x, y, size, size)
    if stack.fetch('count') > 1
      draw_text(stack.fetch('count').to_s, x, y + size - 15, size, size: 11,
                weight: :bold, shade: :text, align: :right)
    end
  end

  def inventory_operation
    yield
  rescue StandardError
    false
  end
end
