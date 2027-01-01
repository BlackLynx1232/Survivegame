# frozen_string_literal: true

require_relative 'sound_player'
require_relative 'settings_manager'
require_relative 'ui_scale'

class SettingsWindow
  include Glimmer

  SECTIONS = {
    general: 'Общие',
    video: 'Графика',
    audio: 'Звук',
    controls: 'Управление',
    language: 'Язык',
    accessibility: 'Доступность'
  }.freeze

  COLORS = {
    background: [16, 77, 61],
    background_deep: [11, 58, 47],
    panel: [21, 86, 68],
    panel_edge: [58, 133, 104],
    text: [239, 246, 239],
    muted: [174, 202, 185],
    accent: [145, 207, 165],
    button: [104, 112, 108],
    button_edge: [174, 183, 176],
    selected: [169, 178, 171],
    selected_text: [25, 59, 43]
  }.freeze

  HIGH_CONTRAST_COLORS = COLORS.merge(
    background: [4, 18, 14],
    background_deep: [0, 8, 5],
    panel: [8, 32, 26],
    panel_edge: [120, 200, 170],
    text: [255, 255, 255],
    muted: [220, 230, 220],
    accent: [255, 235, 120],
    button: [60, 66, 63],
    button_edge: [235, 240, 235],
    selected: [255, 235, 120],
    selected_text: [10, 25, 15]
  ).freeze

  attr_reader :section, :values

  def section=(value)
    @section = value
    @slider_dragging = false
    commit
  end

  def initialize(on_back:, translator:, on_language_change:, languages:, selected_language:,
                 values: nil, on_change: nil)
    @on_back = on_back
    @translator = translator
    @on_language_change = on_language_change
    @on_change = on_change
    @languages = languages
    @section = :general
    @values = SettingsManager::DEFAULTS.merge(values || {})
    @values[:language] = selected_language unless @languages.include?(@values[:language])
    @values[:particles] = 'Все' unless %w[Минимум Уменьшено Все].include?(@values[:particles])
    @values[:render_distance] = @values[:render_distance].to_i.clamp(2, 32)
    @language_picker_open = false
    @language_picker_offset = 0
    @language_picker_visible_count = 6
    @hit_targets = []
    @slider_dragging = false
    @dirty = false
    @last_commit_at = nil
  end

  def commit
    @dirty = false
    @last_commit_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @on_change&.call(:commit, nil, @values.dup, true)
  end

  def commit_if_dirty(now = Process.clock_gettime(Process::CLOCK_MONOTONIC))
    return unless @dirty
    return if @last_commit_at && now - @last_commit_at < 0.4

    commit
  end

  def draw(width, height, raster_positions)
    @width = width
    @height = height
    @raster_positions = raster_positions
    @hit_targets = []

    content_x = [width * 0.075, 42].max
    content_y = 120
    content_width = width - content_x * 2
    content_height = height - content_y - 105
    panel(content_x, content_y, content_width, content_height)

    draw_section_tabs(content_x + 24, content_y + 24, content_width - 48)
    draw_section_title(content_x + 30, content_y + 85, content_width - 60)
    draw_controls(content_x + 30, content_y + 138, content_width - 60, content_height - 165)

    button(t('Главное меню'), content_x, height - 76, 205, 48, icon: :back, &@on_back)
    draw_text(t('Настройки применяются сразу и сохраняются автоматически'),
              width / 2.0 - 300, height - 60, 600,
              size: 11, shade: :muted, align: :center)
  end

  def handle_click(x, y)
    target = @hit_targets.reverse.find do |item|
      x.between?(item[:x], item[:x] + item[:width]) &&
        y.between?(item[:y], item[:y] + item[:height])
    end
    if target
      SoundPlayer.play(:button_click)
      action = target.fetch(:action)
      action.arity.zero? ? action.call : action.call(x, y)
      # Toggle: если кликнули по slider — переключаем перетаскивание
      if action.arity == 2
        @slider_dragging = !@slider_dragging
      else
        @slider_dragging = false
      end
    else
      # Кликнули в пустое место — сбрасываем перетаскивание
      @slider_dragging = false
    end
  end

  def handle_mouse_up
    @slider_dragging = false
    commit
  end

  def handle_mouse_move(x, y)
    return unless @slider_dragging

    target = @hit_targets.reverse.find do |item|
      x.between?(item[:x], item[:x] + item[:width]) &&
        y.between?(item[:y], item[:y] + item[:height])
    end
    return unless target

    action = target.fetch(:action)
    if action.arity == 2
      action.call(x, y)
    elsif action.arity == 0
      action.call
    end
  end

  def handle_mouse_wheel(x, y, steps)
    bounds = @language_picker_bounds
    return unless @language_picker_open && bounds
    return unless x.between?(bounds[:x], bounds[:x] + bounds[:width]) &&
                  y.between?(bounds[:y], bounds[:y] + bounds[:height])

    # Прокрутка списка языков без звука: колесо мыши генерирует слишком много кликов подряд.
    maximum_offset = [@languages.length - @language_picker_visible_count, 0].max
    @language_picker_offset = [[@language_picker_offset + steps, 0].max, maximum_offset].min
  end

  private

  def draw_section_tabs(x, y, width)
    gap = 7
    tab_width = (width - gap * (SECTIONS.length - 1)) / SECTIONS.length
    SECTIONS.each_with_index do |(section, label), index|
      tab_x = x + index * (tab_width + gap)
      button(t(label), tab_x, y, tab_width, 42, primary: @section == section,
             icon: section_icon(section)) { self.section = section }
    end
  end

  def draw_section_title(x, y, width)
    title, description = {
      general: ['ОБЩИЕ НАСТРОЙКИ', 'Основные параметры поведения игры и меню.'],
      video: ['ГРАФИКА', 'Настрой качество и отображение игрового мира.'],
      audio: ['МУЗЫКА И ЗВУКИ', 'Отрегулируй громкость отдельных источников.'],
      controls: ['УПРАВЛЕНИЕ', 'Настрой чувствительность и поведение управления.'],
      language: ['ЯЗЫК', 'Выбери язык интерфейса.'],
      accessibility: ['СПЕЦИАЛЬНЫЕ ВОЗМОЖНОСТИ', 'Параметры для более комфортной игры.']
    }.fetch(@section)
    draw_text(t(title), x, y, width, size: 18, weight: :bold, shade: :text)
    draw_text(t(description), x, y + 29, width, size: 12, shade: :muted)
    separator(x, y + 57, width)
  end

  def draw_controls(x, y, width, height)
    case @section
    when :general
      toggle_row(x, y, width, 'Полноэкранный режим', 'Предпочитать развёрнутое окно', :fullscreen)
      toggle_row(x, y + 76, width, 'Подсказки', 'Показывать пояснения к элементам интерфейса', :show_tooltips)
      toggle_row(x, y + 152, width, 'Пауза при потере фокуса', 'Приостанавливать игру, когда окно неактивно', :pause_when_unfocused)
      draw_placeholder(x, y + 252, width, height - 252, 'Изменения применяются сразу и сохраняются автоматически.')
    when :video
      slider_row(x, y, width, 'Дальность прорисовки', 'блоков', :render_distance, 2, 32, step: 2)
      choice_row(x, y + 88, width, 'Частицы', :particles, %w[Минимум Уменьшено Все])
      toggle_row(x, y + 176, width, 'Плавное освещение', 'Смягчать переходы между уровнями освещения', :smooth_lighting)
      draw_placeholder(x, y + 276, width, height - 276, 'Дальность прорисовки ограничивает видимые объекты; частицы — плотность эффектов.')
    when :audio
      slider_row(x, y, width, 'Общая громкость', '%', :master_volume, 0, 100, step: 1)
      slider_row(x, y + 76, width, 'Музыка', '%', :music_volume, 0, 100, step: 1)
      slider_row(x, y + 152, width, 'Окружение', '%', :ambience_volume, 0, 100, step: 1)
    when :controls
      slider_row(x, y, width, 'Чувствительность мыши', '%', :sensitivity, 0, 100, step: 5)
      toggle_row(x, y + 88, width, 'Инверсия мыши', 'Менять направление вертикального взгляда', :invert_mouse)
      toggle_row(x, y + 164, width, 'Автопрыжок', 'Автоматически перепрыгивать небольшие препятствия', :auto_jump)
    when :language
      selector_row(x, y, width, 'Язык интерфейса', :language, @languages)
      draw_placeholder(x, y + 110, width, height - 110,
                       'Язык применяется сразу и сохраняется в настройках.')
      draw_language_picker(x, y, width) if @language_picker_open
    when :accessibility
      toggle_row(x, y, width, 'Субтитры', 'Показывать текстовые обозначения звуков', :subtitles)
      toggle_row(x, y + 76, width, 'Высокая контрастность', 'Увеличить различие между элементами интерфейса', :high_contrast)
      toggle_row(x, y + 152, width, 'Тряска экрана', 'Включить визуальные эффекты движения', :screen_shake)
    end
  end

  def toggle_row(x, y, width, title, description, key)
    label_text(x + 4, y + 2, width - 190, t(title), size: 13, shade: :text)
    label_text(x + 4, y + 25, width - 190, t(description), size: 10, shade: :muted)
    active = @values.fetch(key)
    button(t(active ? 'ВКЛ' : 'ВЫКЛ'), x + width - 126, y + 4, 122, 42,
           primary: active) do
      assign(key, !@values.fetch(key))
    end
    separator(x, y + 61, width)
  end

  def slider_row(x, y, width, title, suffix, key, minimum, maximum, step:)
    value = @values.fetch(key)
    label_text(x + 4, y + 3, width - 225, t(title), size: 13, shade: :text)
    value_text = "#{value} #{suffix.empty? ? suffix : t(suffix)}"
    draw_text(value_text, x + width - 210, y + 2, 70, size: 12, weight: :bold,
              shade: :text, align: :right)

    track_x = x + width - 122
    track_y = y + 18
    track_width = 112
    rectangle(track_x, track_y, track_width, 8) { fill rgb(:background_deep) }
    fraction = (value - minimum).to_f / (maximum - minimum)
    rectangle(track_x, track_y, track_width * fraction, 8) { fill rgb(:accent) }
    draw_disk(track_x + track_width * fraction, track_y + 4, 7, :selected)
    register_target(track_x, track_y - 16, track_width, 40) do |click_x, _click_y|
      fraction = [[(click_x - track_x) / track_width, 0].max, 1].min
      raw_value = minimum + (maximum - minimum) * fraction
      value = [[(raw_value / step).round * step, minimum].max, maximum].min
      assign(key, value, commit: false)
    end
    separator(x, y + 54, width)
  end

  def choice_row(x, y, width, title, key, options)
    label_text(x + 4, y + 5, width * 0.35, t(title), size: 13, shade: :text)
    gap = 6
    choices_width = width * 0.55
    choice_x = x + width - choices_width
    choice_width = (choices_width - gap * (options.length - 1)) / options.length
    options.each_with_index do |option, index|
      button(t(option), choice_x + index * (choice_width + gap), y, choice_width, 42,
             compact: true, primary: @values.fetch(key) == option) do
        assign(key, option)
      end
    end
    separator(x, y + 58, width)
  end

  def selector_row(x, y, width, title, key, options)
    label_width = width * 0.43
    label_text(x + 4, y + 7, label_width, t(title), size: 13, shade: :text)
    value_width = [width - label_width - 44, 140].max
    button_x = x + width - value_width - 4
    button(@values.fetch(key), button_x, y, value_width, 42,
           compact: true, icon: :globe) do
      @language_picker_open = !@language_picker_open
    end
    separator(x, y + 58, width)
  end

  def draw_language_picker(x, y, width)
    popup_width = [width * 0.48, 300].min
    popup_width = [popup_width, 240].max
    popup_x = x + width - popup_width
    popup_y = y + 50
    row_height = 27
    list_height = row_height * @language_picker_visible_count
    popup_height = list_height + 14
    maximum_offset = [@languages.length - @language_picker_visible_count, 0].max
    @language_picker_offset = [[@language_picker_offset, 0].max, maximum_offset].min
    @language_picker_bounds = { x: popup_x, y: popup_y, width: popup_width, height: popup_height }

    rectangle(popup_x + 3, popup_y + 5, popup_width, popup_height) { fill rgb(:background_deep, 0.72) }
    rectangle(popup_x, popup_y, popup_width, popup_height) { fill rgb(:panel) }
    rectangle(popup_x, popup_y, popup_width, 3) { fill rgb(:panel_edge) }
    register_target(popup_x, popup_y, popup_width, popup_height) { @language_picker_open = false }

    first_index = @language_picker_offset
    visible_languages = @languages.slice(first_index, @language_picker_visible_count) || []
    visible_languages.each_with_index do |language, index|
      row_y = popup_y + 7 + index * row_height
      selected = language == @values.fetch(:language)
      rectangle(popup_x + 7, row_y, popup_width - 27, row_height - 2) do
        fill rgb(selected ? :selected : :button, selected ? 0.95 : 0.48)
      end
      draw_text(language, popup_x + 16, row_y + 5, popup_width - 47,
                size: 11, weight: selected ? :bold : :normal,
                shade: selected ? :selected_text : :text)
      register_target(popup_x + 7, row_y, popup_width - 27, row_height - 2) do
        assign(:language, language)
        @language_picker_open = false
      end
    end

    track_x = popup_x + popup_width - 12
    track_y = popup_y + 7
    track_height = list_height - 2
    rectangle(track_x, track_y, 5, track_height) { fill rgb(:background_deep) }
    fraction = maximum_offset.zero? ? 0.0 : @language_picker_offset.to_f / maximum_offset
    thumb_height = [track_height * @language_picker_visible_count.to_f / @languages.length, 22].max
    thumb_travel = track_height - thumb_height
    thumb_y = track_y + thumb_travel * fraction
    rectangle(track_x - 2, thumb_y, 9, thumb_height) { fill rgb(:accent) }
    register_target(track_x - 6, track_y, 17, track_height) do |_click_x, click_y|
      fraction = thumb_travel.zero? ? 0.0 : [[(click_y - track_y - thumb_height / 2.0) / thumb_travel, 0].max, 1].min
      @language_picker_offset = (fraction * maximum_offset).round
    end
  end

  def draw_placeholder(x, y, width, height, message)
    return if height < 42

    rectangle(x, y, width, [height, 82].min) { fill rgb(:background_deep, 0.35) }
    draw_text(t(message), x + 17, y + 15, width - 34, size: 11, shade: :muted)
  end

  def button(label, x, y, width, height, primary: false, compact: false, icon: nil, &action)
    rectangle(x + 1, y + 3, width - 2, height - 2) { fill rgb(:background_deep, 0.55) }
    rectangle(x, y, width, height) { fill rgb(primary ? :selected : :button) }
    rectangle(x, y, width, 2) { fill rgb(:button_edge, 0.55) }
    if icon
      @raster_positions << { icon: icon, x: x + 3, y: y + (height - 18) / 2.0 }
    end
    left = icon ? 24 : 6
    draw_text(label, x + left, y + (height - (compact ? 10 : 12)) / 2.0 - 2,
              width - left - 6, size: compact ? 10 : 12,
              weight: primary ? :bold : :medium,
              shade: primary ? :selected_text : :text,
              align: icon ? :left : :center)
    register_target(x, y, width, height, &action) if action
  end

  def panel(x, y, width, height)
    rectangle(x + 3, y + 6, width, height) { fill rgb(:background_deep, 0.42) }
    rectangle(x, y, width, height) { fill rgb(:panel) }
    rectangle(x, y, width, 3) { fill rgb(:panel_edge) }
  end

  def separator(x, y, width)
    rectangle(x, y, width, 1) { fill rgb(:panel_edge, 0.72) }
  end

  def label_text(x, y, width, content, size:, shade:)
    draw_text(content, x, y, width, size: size, shade: shade)
  end

  def draw_text(content, x, y, width, size:, shade:, weight: :normal, align: :left)
    text(x.round, y.round, width.round) {
      align align
      string {
        font family: 'Sans', size: UiScale.font_size(size), weight: weight
        color rgb(shade)
        content.to_s
      }
    }
  end

  def draw_disk(center_x, center_y, radius, shade)
    path {
      circle(center_x - radius, center_y - radius, radius * 2)
      fill rgb(shade)
    }
  end

  def rgb(name, alpha = 1.0)
    palette = @values && @values[:high_contrast] ? HIGH_CONTRAST_COLORS : COLORS
    red, green, blue = palette.fetch(name)
    { r: red, g: green, b: blue, a: alpha }
  end

  def assign(key, value, commit: true)
    @values[key] = value
    @on_language_change.call(value) if key == :language
    @on_change&.call(key, value, @values.dup, commit)
    @dirty = true unless commit
  end

  def register_target(x, y, width, height, &action)
    @hit_targets << { x: x, y: y, width: width, height: height, action: action }
  end

  def section_icon(section)
    {
      general: :settings,
      video: :video,
      audio: :audio,
      controls: :controls,
      language: :globe,
      accessibility: :accessibility
    }.fetch(section)
  end

  def t(source_text)
    @translator.call(source_text)
  end
end
