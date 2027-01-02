# frozen_string_literal: true

require_relative 'platform'
require_relative 'ui_scale'
require_relative 'survive_engine'
require_relative 'jit'
require_relative 'sun_shadow'
require 'json'
require_relative 'locale_catalog'
require_relative 'settings_window'
require_relative 'settings_manager'
require_relative 'world_manager'
require_relative 'world_editor'
require_relative 'seed_editor'
require_relative 'season_palette'
require_relative 'game_session'
require_relative 'key_bindings'
require_relative 'game_inventory_view'
require_relative 'game_motion'
require_relative 'mob_scenario'
require_relative 'sound_player'
require_relative 'cairo_draw'
require_relative 'vignette_cache'
require_relative 'surface_cache'
require_relative 'ground_texture' if Platform.native_cairo?
require 'chunky_png'
require 'fileutils'
require_relative 'numo_support'

class WorldsMenu
  include Glimmer
  include GameInventoryView
  include GameMotion
  include MobScenario

  GAME_MODES = ['Выживание', 'Творческий', 'Приключение'].freeze
  DIFFICULTIES = ['Мирная', 'Лёгкая', 'Нормальная', 'Сложная'].freeze
  WORLD_TYPES = ['Обычный', 'Плоский', 'Большие биомы', 'Усиленный'].freeze
  WORLD_TYPE_DESCRIPTIONS = {
    'Обычный' => 'Сбалансированный мир с лесами, водоёмами и ресурсами.',
    'Плоский' => 'Ровная земля без деревьев, кустов, камней, руд и водоёмов.',
    'Большие биомы' => 'Привычные биомы, увеличенные в размерах.',
    'Усиленный' => 'Те же биомы, но гуще: больше ресурсов и существ.'
  }.freeze
  SEASON_NAMES = SurviveEngine.season_names.freeze
  SEASONS = SEASON_NAMES.to_h do |season|
    [season, SurviveEngine.months_for_season(season).freeze]
  end.freeze
  RESOURCE_LEVELS = %w[Мало Обычно Много].freeze
  SEASON_DEFAULT = SurviveEngine.default_duration('season')
  EAT_HOLD_DURATION = 1.0
  DAY_PART_DEFAULT = SurviveEngine.default_duration('day_part')
  DAY_PARTS = %w[Утро День Вечер Ночь].freeze
  DAY_ICONS = { 'Утро' => :sunrise, 'День' => :sun, 'Вечер' => :sunset, 'Ночь' => :moon }.freeze
  SEASON_ICONS = { 'Весна' => :flower, 'Лето' => :sun, 'Осень' => :leaf, 'Зима' => :snowflake }.freeze
  MONTH_ICONS = {
    'Март' => :flower, 'Апрель' => :flower, 'Май' => :flower,
    'Июнь' => :sun, 'Июль' => :sun, 'Август' => :sun,
    'Сентябрь' => :leaf, 'Октябрь' => :leaf, 'Ноябрь' => :leaf,
    'Декабрь' => :snowflake, 'Январь' => :snowflake, 'Февраль' => :snowflake
  }.freeze
  LOGO_SOURCE_PATH = File.expand_path('../Survive-menu.png', __dir__).freeze
  ICON_SIZE = 18
  GROUND_TEXTURE_PATH = File.expand_path('../assets/textures/aerial-grass-rock.png', __dir__).freeze
  BARK_TEXTURE_PATH = File.expand_path('../assets/textures/bark.png', __dir__).freeze
  ROCK_TEXTURE_PATH = File.expand_path('../assets/textures/rock.png', __dir__).freeze
  LEAF_SPRITES = %w[leaf_gold leaf_red leaf_yellow].freeze
  # Листва рисуется полупрозрачной, чтобы весной зеленеть, а осенью
  # терять листья постепенно, без рывков на пороге 0.5.
  MIN_FOLIAGE_OPACITY = 0.06
  # Свет костра: мягкое ядро у огня и широкий плавный ореол, чтобы освещение
  # не слепило, а вокруг оставалось темно.
  CAMPFIRE_LIGHT_RADIUS = 10.4
  # Факел в руке освещает меньше костра, но следует за игроком.
  TORCH_LIGHT_RADIUS = 7.4
  CAMPFIRE_LIGHT_CORE_RATIO = 0.16
  CAMPFIRE_LIGHT_LAYERS = 22
  CAMPFIRE_LIGHT_COLOR = [255, 168, 80].freeze
  # Цвет ночного затемнения, из которого вокруг костра «вырезается» свет.
  NIGHT_SHADE = [3, 6, 14].freeze
  # Covers the largest sprite offsets below, including tree crowns and campfire contents.
  ENTITY_CULL_BOUNDS = [-0.2, -0.65, 1.2, 1.05].freeze
  # Геометрия спрайтов (в долях тайла) — те же прямоугольники, что при отрисовке.
  OBJECT_SPRITE_RECT = [-0.1, -0.05, 1.2, 1.05].freeze
  TREE_SPRITE_RECT = [-0.2, -0.65, 1.4, 1.7].freeze
  PLAYER_SPRITE_RECT = [-0.05, -0.36, 1.1, 1.35].freeze
  PLAYER_DEAD_SPRITE_RECT = [-0.18, 0.12, 1.36, 0.85].freeze
  DROP_SPRITE_RECT = [0.25, 0.42, 0.5, 0.5].freeze
  HIT_TOLERANCE_PIXELS = 2
  ANIMATED_SPRITES = (%w[down up left right].product(%w[idle walk1 walk2 action hurt])
    .map { |direction, pose| "player_#{direction}_#{pose}" } +
    %w[left right].product(%w[idle walk1 walk2 graze1 graze2 hurt])
    .map { |direction, pose| "animal_#{direction}_#{pose}" } +
    %w[left right].product(%w[idle walk1 walk2 graze1 graze2 hurt])
    .map { |direction, pose| "animal_sheared_#{direction}_#{pose}" } +
    %w[left right].product(%w[idle walk1 walk2 graze1 graze2 hurt])
    .map { |direction, pose| "cow_#{direction}_#{pose}" } +
    %w[zombie skeleton spider vampire].product(%w[left right], %w[idle walk1 walk2 attack hurt death])
    .map { |kind, direction, pose| "#{kind}_#{direction}_#{pose}" } + ['player_dead']).freeze
  SPRITE_PATHS = (%w[player animal tree bush stone wood apples berries axe pickaxe planks campfire chest
                     campfire_lit lighter raw_meat cooked_meat oar boat iron_ore coal_ore iron
                     coal torch tent iron_axe iron_pickaxe bucket milk_bucket leather bag
                     shears wool wool_helmet wool_chestplate wool_leggings wool_boots
                     tree_autumn tree_autumn_yellow tree_autumn_orange tree_autumn_red
                     tree_winter tree_spring tree_bare zombie skeleton spider vampire
                     leaf_gold leaf_red leaf_yellow leaf_brown] +
                  ANIMATED_SPRITES).to_h do |name|
    [name, File.expand_path("../assets/sprites/#{name}.png", __dir__).freeze]
  end.freeze
  ICON_EMOJI = {
    flower: '🌸', sun: '☀️', sunrise: '🌅', sunset: '🌇', leaf: '🍂',
    snowflake: '❄️', moon: '🌙', resource_low: '📉', resource_normal: '🌿',
    resource_high: '✨', campfire: '🔥', hammer: '🔨', compass: '🧭',
    globe: '🌍', flat_world: '🟩', mountains: '⛰️', peaks: '🏔️',
    structure: '🏠', chest: '🎁', dice: '🎲', tree: '🌳', food: '🍎',
    ore: '💎', paw: '🐾', monster: '👹', minus: '➖', plus: '➕',
    back: '↩️', balance: '⚖️', play: '▶️', settings: '⚙️',
    delete: '🗑️', world: '🌎', video: '📺', audio: '🔊',
    controls: '🎮', accessibility: '♿'
  }.freeze
  ICON_PATHS = ICON_EMOJI.keys.to_h do |icon|
    [icon, File.expand_path("../assets/icons/#{icon}.png", __dir__).freeze]
  end.freeze
  RESOURCE_LEVEL_ICONS = { 'Мало' => :resource_low, 'Обычно' => :resource_normal, 'Много' => :resource_high }.freeze
  SETTING_ICONS = {
    game_mode: { 'Выживание' => :campfire, 'Творческий' => :hammer, 'Приключение' => :compass },
    world_type: { 'Обычный' => :globe, 'Плоский' => :flat_world, 'Большие биомы' => :mountains, 'Усиленный' => :peaks },
    tree_resources: :tree,
    food_resources: :food,
    mineral_resources: :ore,
    friendly_mobs: :paw,
    hostile_mobs: :monster
  }.freeze
  DIFFICULTY_COLORS = {
    'Мирная' => [235, 239, 239],
    'Лёгкая' => [115, 205, 126],
    'Нормальная' => [242, 194, 69],
    'Сложная' => [220, 79, 74]
  }.freeze

  # Зум камеры: 0.0 — обычный обзор, 1.0 — максимальное отдаление.
  # На максимуме плитка вдвое меньше, поэтому вокруг видно в 2 раза дальше.
  ZOOM_WHEEL_STEP = 0.1
  ZOOM_SCALE_RANGE = 0.5
  ZOOM_TOGGLE_THRESHOLD = 0.5
  ZOOM_SMOOTHING = 14.0
  ZOOM_EPSILON = 0.001
  # Панели инвентаря (перетаскивание стеков) и окна, при которых мир не встаёт.
  INVENTORY_OVERLAYS = %i[inventory bag].freeze
  LIVE_OVERLAYS = %i[inventory bag chest].freeze

  COLORS = {
    background: [16, 77, 61],
    background_deep: [11, 58, 47],
    background_light: [27, 98, 76],
    panel: [21, 86, 68],
    panel_edge: [58, 133, 104],
    text: [239, 246, 239],
    muted: [174, 202, 185],
    accent: [145, 207, 165],
    button: [104, 112, 108],
    button_edge: [174, 183, 176],
    disabled: [75, 88, 81],
    selected: [169, 178, 171],
    selected_text: [25, 59, 43]
  }.freeze

  HIGH_CONTRAST_COLORS = COLORS.merge(
    background: [4, 18, 14],
    background_deep: [0, 8, 5],
    background_light: [16, 48, 36],
    panel: [8, 32, 26],
    panel_edge: [120, 200, 170],
    text: [255, 255, 255],
    muted: [220, 230, 220],
    accent: [255, 235, 120],
    button: [60, 66, 63],
    button_edge: [235, 240, 235],
    disabled: [45, 55, 50],
    selected: [255, 235, 120],
    selected_text: [10, 25, 15]
  ).freeze

  SOUND_CAPTIONS = {
    button_click: 'Клик',
    ambience_forest: 'Шум леса',
    ambience_forest_night: 'Ночной лес',
    ambience_rain: 'Шум дождя',
    mob_cow_walk: 'Корова мычит', mob_cow_hurt: 'Корова мычит', mob_cow_death: 'Корова мычит',
    mob_animal_walk: 'Овца блеет', mob_animal_hurt: 'Овца блеет', mob_animal_attack: 'Овца блеет', mob_animal_death: 'Овца блеет',
    mob_zombie_walk: 'Зомби рычит', mob_zombie_hurt: 'Зомби ранен', mob_zombie_attack: 'Зомби атакует', mob_zombie_death: 'Зомби погиб',
    mob_skeleton_walk: 'Скелет шагает', mob_skeleton_hurt: 'Скелет ранен', mob_skeleton_attack: 'Скелет атакует', mob_skeleton_death: 'Скелет рассыпался',
    mob_spider_walk: 'Паук шипит', mob_spider_hurt: 'Паук ранен', mob_spider_attack: 'Паук атакует', mob_spider_death: 'Паук погиб',
    mob_vampire_walk: 'Вампир', mob_vampire_hurt: 'Вампир ранен', mob_vampire_attack: 'Вампир атакует', mob_vampire_death: 'Вампир погиб'
  }.freeze

  attr_accessor :canvas, :native_icon_overlay, :logo_path
  attr_reader :raster_positions, :zoom_level, :zoom_target

  def initialize(key_bindings: KeyBindings.new, settings_manager: SettingsManager.new)
    @screen = :main
    @settings_manager = settings_manager
    saved_settings = @settings_manager.to_h
    language = LocaleCatalog::LANGUAGE_FILES.key?(saved_settings[:language]) ? saved_settings[:language] : LocaleCatalog::DEFAULT_LANGUAGE
    language = LocaleCatalog::DEFAULT_LANGUAGE unless LocaleCatalog::LANGUAGE_FILES.key?(language)
    @locale = LocaleCatalog.new(language: language)
    @logo_path = nil
    @season = 'Осень'
    @month = 'Сентябрь'
    @start_time = 'Утро'
    @settings = {
      game_mode: 'Выживание',
      difficulty: 'Нормальная',
      world_type: 'Обычный',
      structures: true,
      bonus_chest: false,
      keep_inventory: false,
      seed: 'Случайный',
      tree_resources: 'Обычно',
      food_resources: 'Обычно',
      mineral_resources: 'Обычно',
      friendly_mobs: 'Обычно',
      hostile_mobs: 'Обычно'
    }
    @season_durations = SEASONS.keys.to_h { |season| [season, SEASON_DEFAULT] }
    @day_durations = DAY_PARTS.to_h { |part| [part, DAY_PART_DEFAULT] }
    @hit_targets = []
    @world_manager = WorldManager.new
    @selected_world_id = nil
    @world_page = 0
    @key_bindings = key_bindings
    @game_overlay = nil
    @binding_action = nil
    @zoom_level = 0.0
    @zoom_target = 0.0
    @zoom_key_held = false
    @zoom_updated_at = nil
    @mouse_x = @mouse_y = 0
    @chest_open = nil
    @chest_drag = nil
    @chest_drop_bounds = nil
    @ambient_sound_key = nil
    @paused_by_focus = false
    @last_sound_event = nil
    @last_sound_at = 0
    @window = nil
    @settings_window = SettingsWindow.new(
      on_back: -> { @settings_window.commit; @screen = :main },
      translator: ->(text) { @locale.translate(text) },
      on_language_change: ->(language) { @locale.language = language },
      languages: LocaleCatalog::LANGUAGE_FILES.keys,
      selected_language: @locale.language,
      values: saved_settings,
      on_change: ->(key, value, values, commit) { handle_setting_change(key, value, values, commit) }
    )
    SoundPlayer.listener = lambda do |event|
      @last_sound_event = event
      @last_sound_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
    apply_settings(@settings_window.values)
  end

  def window=(window)
    @window = window
    apply_fullscreen
  end

  def handle_setting_change(key, _value, values, commit)
    return if key == :commit && !commit

    apply_settings(values)
    @settings_manager.merge!(values) if commit
  end

  # Экраны рисуются в логических координатах; на X11 Cairo растягивает их
  # на масштаб интерфейса.
  def draw(params)
    scale = UiScale.factor
    return draw_screen(params, scale) if scale == 1.0

    cairo_context = CairoDraw.context_pointer(params[:context])
    CairoDraw.cairo.cairo_save(cairo_context)
    begin
      CairoDraw.cairo.cairo_scale(cairo_context, scale, scale)
      draw_screen(params, scale)
    ensure
      CairoDraw.cairo.cairo_restore(cairo_context)
    end
  end

  private def draw_screen(params, scale)
    @pixel_width = params[:area_width].to_i
    @pixel_height = params[:area_height].to_i
    @width = params[:area_width] / scale
    @height = params[:area_height] / scale
    @hit_targets = []
    @raster_positions = []
    if @screen == :game
      @rendered_overlay = @game_overlay
      @draw_context = params[:context]
      begin
        frame_started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        draw_game_screen
        if @game_overlay
          @hit_targets.clear
          case @game_overlay
          when :inventory then draw_inventory_overlay
          when :chest then draw_chest_overlay
          when :bag then draw_bag_overlay
          else draw_game_overlay
          end
        end
        @current_fps = SurviveEngine.frame_rate
        record_frame_cost(Process.clock_gettime(Process::CLOCK_MONOTONIC) - frame_started)
        # FPS-счётчик включён всегда и рисуется в самом левом верхнем углу.
        draw_text(fps_label, FPS_COUNTER_X, FPS_COUNTER_Y, FPS_COUNTER_WIDTH,
                  size: FPS_COUNTER_SIZE, shade: :text)
      ensure
        @draw_context = nil
      end
      return
    end
    rectangle(0, 0, @width, @height) { fill rgb(:background) }
    draw_background_accents
    draw_top_bar

    case @screen
    when :main then draw_main_screen
    when :worlds then draw_worlds_screen
    when :create then draw_create_screen
    when :settings then draw_settings_screen
    end
  end

  def handle_click(x, y, button: 1)
    return if @sleep
    return if @screen == :game && @rendered_overlay != @game_overlay
    if @screen == :settings
      @settings_window.handle_click(x, y)
      @canvas&.queue_redraw_all
      return
    end

    target = hit_target(x, y)
    SoundPlayer.play(:button_click) if target

    if button == 3 && @screen == :game && @game_overlay.nil?
      if @game_session.state['in_boat'] && player_hit?(x, y)
        if shore_available?(@game_session.state)
          perform_game_action('leave_boat')
        else
          warn 'Boat action unavailable: no free shore'
        end
      elsif holding_item?('bag') && !hit_target(x, y) && !object_under?(x, y)
        open_bag
      elsif !hit_target(x, y) && !player_hit?(x, y)
        milk_cow_at(x, y) || interact_with_tent(x, y) || interact_with_fire(x, y)
      end
      @canvas&.queue_redraw_all
      return
    end
    return if button != 1 && (button != 3 || !INVENTORY_OVERLAYS.include?(@game_overlay))

    @mouse_button = button
    if target
      target.fetch(:action).call
    elsif @screen == :game && @game_overlay.nil? && button == 1
      harvest_at(x, y)
    end
    @canvas&.queue_redraw_all
  end

  def handle_mouse_down(x, y, button)
    return if @sleep
    @mouse_x, @mouse_y = x, y
    if button == 1 && @screen == :game && @game_overlay == :chest && @rendered_overlay == :chest
      target = hit_target(x, y)
      if target && target[:chest_slot]
        @chest_drag = { item: target[:chest_slot], origin: [x, y] }
        @canvas&.queue_redraw_all
      end
      return
    end
    if button == 3 && @screen == :game && INVENTORY_OVERLAYS.include?(@game_overlay) &&
       @rendered_overlay == @game_overlay &&
       @game_session.inventory_layout['cursor']
      target = hit_target(x, y)
      slot = target && target[:inventory_slot]
      @right_drag = slot && slot.first != 'result' ? [slot] : []
      return
    end
    if button == 3 && @screen == :game && @game_overlay.nil? && @rendered_overlay.nil? &&
       !@game_session.state['in_boat'] && !holding_item?('bag') &&
       !hit_target(x, y) && player_hit?(x, y)
      held = @game_session.held_food
      if held &&
         @game_session.state.fetch('health').positive? && @game_session.state.fetch('hunger') < 100
        @eating = { started_at: Process.clock_gettime(Process::CLOCK_MONOTONIC),
                    held: held }
        @canvas&.queue_redraw_all
      end
      return
    end
    return unless @screen == :game && INVENTORY_OVERLAYS.include?(@game_overlay) &&
                  @rendered_overlay == @game_overlay && button == 1

    target = hit_target(x, y)
    return unless target && target[:inventory_slot]

    cursor_empty = @game_session.inventory_layout['cursor'].nil?
    @drag_origin = target[:inventory_slot]
    handle_click(x, y, button: button)
    @drag_can_drop = cursor_empty && !@game_session.inventory_layout['cursor'].nil?
  end

  def handle_mouse_up(x, y, button)
    return if @sleep
    @mouse_x, @mouse_y = x, y
    if button == 1 && @screen == :game && @game_overlay == :chest && @rendered_overlay == :chest && @chest_drag
      drag = @chest_drag
      @chest_drag = nil
      target = hit_target(x, y)
      over_inventory = if @chest_drop_bounds
                         bx, by, bw, bh = @chest_drop_bounds
                         x.between?(bx, bx + bw) && y.between?(by, by + bh)
                       else
                         false
                       end
      if over_inventory || (target && target[:chest_slot] == drag[:item])
        transfer_chest_item(drag[:item])
      end
      @canvas&.queue_redraw_all
      return
    end
    if button == 3 && @right_drag
      targets = @right_drag
      @right_drag = nil
      if @screen == :game && INVENTORY_OVERLAYS.include?(@game_overlay) && @rendered_overlay == @game_overlay
        target = hit_target(x, y)
        slot = target && target[:inventory_slot]
        targets << slot if slot && slot.first != 'result' && !targets.include?(slot)
        inventory_operation { @game_session.inventory_distribute(targets) }
        @canvas&.queue_redraw_all
      end
      return
    end
    if button == 3 && @eating
      @eating = nil
      @canvas&.queue_redraw_all
      return
    end
    if @drag_origin
      target = hit_target(x, y)
      origin = @drag_origin
      can_drop = @drag_can_drop
      @drag_origin = nil
      @drag_can_drop = nil
      if button == 1 && can_drop && target && target[:inventory_slot] &&
         target[:inventory_slot] != origin && target[:inventory_slot].first != 'result'
        handle_click(x, y, button: button)
      else
        @canvas&.queue_redraw_all
      end
      return
    end
    handle_click(x, y, button: button)
  end

  def handle_mouse_move(x, y)
    return if @sleep
    @mouse_x, @mouse_y = x, y
    if @screen == :settings
      @settings_window.handle_mouse_move(x, y)
      @canvas&.queue_redraw_all
      return
    end
    if @right_drag && @screen == :game && INVENTORY_OVERLAYS.include?(@game_overlay) &&
       @rendered_overlay == @game_overlay
      target = hit_target(x, y)
      slot = target && target[:inventory_slot]
      @right_drag << slot if slot && slot.first != 'result' && !@right_drag.include?(slot)
    end
    if @eating && !player_hit?(x, y)
      @eating = nil
      @canvas&.queue_redraw_all
    end
    @canvas&.queue_redraw_all if @screen == :game && INVENTORY_OVERLAYS.include?(@game_overlay) && @game_session.inventory_layout['cursor']
    @canvas&.queue_redraw_all if @screen == :game && @game_overlay == :chest && @chest_drag
  end

  def handle_focus_lost
    stop_movement
    @right_drag = nil
    @eating = nil
    @drag_origin = nil
    @drag_can_drop = nil
    @chest_drag = nil
    @inventory_key_held = nil
    @zoom_key_held = false
    if @pause_when_unfocused != false && @screen == :game && @game_session && @game_overlay.nil?
      @paused_by_focus = true
      @game_overlay = :pause
    end
    @canvas&.queue_redraw_all if @screen == :game
  end

  def handle_focus_gained
    if @paused_by_focus && @game_overlay == :pause
      @game_overlay = nil
    end
    @paused_by_focus = false
    @canvas&.queue_redraw_all if @screen == :game
  end

  def handle_mouse_wheel(x, y, steps)
    if @screen == :game
      # Колесо вниз отдаляет камеру, колесо вверх — приближает.
      change_zoom(steps * ZOOM_WHEEL_STEP)
      return
    end
    return unless @screen == :settings

    # Прокрутка списка языков колесом мыши без звука нажатия.
    @settings_window.handle_mouse_wheel(x, y, steps)
    @canvas&.queue_redraw_all
  end

  public

  # Зум камеры: 0.0 — обычный обзор, 1.0 — отдаление с обзором в 2 раза дальше.
  def change_zoom(delta)
    return false unless zoom_allowed?

    @zoom_target = (@zoom_target + delta).clamp(0.0, 1.0)
    @canvas&.queue_redraw_all
    true
  end

  # Клавиша Z переключает камеру между обычным обзором и максимальным отдалением.
  def toggle_zoom
    return false unless zoom_allowed?

    @zoom_target = @zoom_target >= ZOOM_TOGGLE_THRESHOLD ? 0.0 : 1.0
    @canvas&.queue_redraw_all
    true
  end

  def zoom_allowed?
    @screen == :game && @game_overlay.nil? && @sleep.nil? && !@game_session.nil?
  end

  def zoom_scale(level = @zoom_level)
    1.0 - ZOOM_SCALE_RANGE * level.clamp(0.0, 1.0)
  end

  def update_zoom(now = Process.clock_gettime(Process::CLOCK_MONOTONIC))
    previous = @zoom_updated_at || now
    @zoom_updated_at = now
    return if (@zoom_target - @zoom_level).abs < ZOOM_EPSILON

    elapsed = (now - previous).clamp(0.0, 0.25)
    @zoom_level += (@zoom_target - @zoom_level) * (1.0 - Math.exp(-ZOOM_SMOOTHING * elapsed))
    @zoom_level = @zoom_target if (@zoom_target - @zoom_level).abs < ZOOM_EPSILON
  end

  def handle_key(event)
    return false unless @screen == :game
    return true if @sleep
    return true if @game_overlay == :save_error

    show_death_if_needed
    return true if @game_overlay == :death

    update_run_modifier(event)
    key = event[:ext_key]&.to_s
    key = event[:key].to_s.downcase if key.nil? || key.empty?
    if key.downcase == 'z'
      toggle_zoom unless @zoom_key_held
      @zoom_key_held = true
      @canvas&.queue_redraw_all
      return true
    end
    if @key_bindings.action_for(key) == 'inventory' && (@game_overlay.nil? || INVENTORY_OVERLAYS.include?(@game_overlay))
      return true if @inventory_key_held == key

      @inventory_key_held = key
    end
    if key == 'escape' || key == "\e"
      stop_movement
      @right_drag = nil
      @eating = nil
      @drag_origin = nil
      if @binding_action
        @binding_action = nil
      elsif INVENTORY_OVERLAYS.include?(@game_overlay)
        @game_overlay = nil
      elsif @game_overlay == :chest
        @chest_drag = nil
        @chest_open = nil
        @game_overlay = nil
      elsif @game_overlay == :controls
        @game_overlay = :pause
      else
        @game_overlay = @game_overlay ? nil : :pause
      end
      SoundPlayer.play(:button_click)
      @canvas&.queue_redraw_all
      return true
    end
    if @game_overlay
      if INVENTORY_OVERLAYS.include?(@game_overlay) && @key_bindings.action_for(key) == 'inventory'
        @right_drag = nil
        @drag_origin = nil
        @game_overlay = nil
        SoundPlayer.play(:button_click)
        @canvas&.queue_redraw_all
        return true
      end
      if @binding_action && key.match?(/\A[a-z0-9]\z/)
        begin
          @key_bindings.assign(@binding_action, key)
          @binding_action = nil
        rescue SystemCallError, IOError => error
          msg_box(@locale.translate('Ошибка сохранения управления'), error.message)
        end
        SoundPlayer.play(:button_click)
        @canvas&.queue_redraw_all
      end
      return true
    end
    action = @key_bindings.action_for(key)
    if action == 'inventory'
      stop_movement
      @eating = nil
      @game_overlay = :inventory
      SoundPlayer.play(:button_click)
      @canvas&.queue_redraw_all
      return true
    end
    if !action && key.match?(/\A[1-9]\z/)
      inventory_operation { @game_session.select_hotbar(key.to_i - 1) }
      SoundPlayer.play(:button_click)
      @canvas&.queue_redraw_all
      return true
    end
    return false unless action

    if MOVEMENT_ACTIONS.include?(action)
      movement_key_down(key, action)
    elsif action == 'gather'
      state = @game_session.state
      resource = state.fetch('entities').find do |entity|
        %w[bush stone].include?(entity['kind']) &&
          (entity.fetch('x') - state.fetch('x')).abs + (entity.fetch('y') - state.fetch('y')).abs <= 1
      end
      resource ? perform_resource_action(resource) : perform_game_action('gather')
    else
      perform_game_action(action)
    end
    @canvas&.queue_redraw_all
    true
  end

  private

  def hit_target(x, y)
    @hit_targets.reverse.find { |item| x.between?(item[:x], item[:x] + item[:width]) && y.between?(item[:y], item[:y] + item[:height]) }
  end

  public

  # Непрерывная перерисовка игрового кадра: логика тикает 30 раз в секунду,
  # а рендер идёт так быстро, как позволяет стоимость кадра — поэтому FPS
  # в счётчике FPS (левый верхний угол) отражает реальную скорость отрисовки и её оптимизации.
  def queue_render_redraw
    return false unless @canvas && @screen == :game
    return false if @sleep || @simulation_failed
    return false unless @game_overlay.nil? || LIVE_OVERLAYS.include?(@game_overlay)

    @canvas.queue_redraw_all
    true
  end

  def update_game(now = Process.clock_gettime(Process::CLOCK_MONOTONIC))
    return if check_background_save_failed(now)

    if @sleep
      @world_tick_at = nil
      @eating = nil
      update_sleep(now)
      return
    end
    if @screen == :game && @canvas && (@game_overlay.nil? || LIVE_OVERLAYS.include?(@game_overlay))
      @canvas.queue_redraw_all
    end
    @settings_window.commit_if_dirty(now)
    show_death_if_needed if @screen == :game
    update_animation(now)
    update_zoom(now)
    update_world_time(now)
    show_death_if_needed if @screen == :game
    update_mob_animation(now)
    update_ambient_animation(now)
    update_ambient_sound
    return unless @eating

    unless @screen == :game && @game_overlay.nil? && @game_session.held_food == @eating[:held] &&
           @game_session.state.fetch('health').positive? &&
           @game_session.state.fetch('hunger') < 100
      @eating = nil
      @canvas&.queue_redraw_all
      return
    end
    @canvas&.queue_redraw_all
    return if now - @eating.fetch(:started_at) < EAT_HOLD_DURATION

    begin
      @game_session.use_held_food
      @eating[:started_at] = now
      @canvas&.queue_redraw_all
    rescue StandardError => error
      @eating = nil
      report_save_error(error)
    end
  end

  # Единый вывод ошибок сохранения: диалог для игрока и запись в stderr
  # (класс, сообщение и стек), чтобы причина была видна в логе запуска.
  def report_save_error(error, context = 'save')
    warn "Survive [#{context}]: #{error.class}: #{error.message}"
    warn error.backtrace.first(10).join("\n") if error.backtrace
    msg_box(@locale.translate('Ошибка сохранения игры'), error.message)
  end

  def save_before_close
    @game_session.save if @screen == :game && @game_session
    stop_ambient_sound
    true
  rescue StandardError => error
    report_save_error(error)
    false
  end

  private

  def check_background_save_failed(now)
    return false unless @screen == :game && @game_session&.respond_to?(:check_save)
    return true if @game_overlay == :save_error

    @game_session.check_save
    false
  rescue StandardError => error
    stop_movement
    @eating = nil
    @right_drag = nil
    @drag_origin = nil
    @overlay_before_save_error = @game_overlay
    @game_overlay = :save_error
    @save_error_message = error.message
    warn "Survive [background save]: #{error.class}: #{error.message}"
    warn error.backtrace.first(10).join("\n") if error.backtrace
    @world_tick_at = nil
    pause_mob_animation(now)
    @canvas&.queue_redraw_all
    true
  end

  def retry_background_save
    @game_session.retry_save
    @save_error_message = nil
    @simulation_failed = false
    @game_overlay = @overlay_before_save_error
    @overlay_before_save_error = nil
    @world_tick_at = nil
    @canvas&.queue_redraw_all
  rescue StandardError => error
    @save_error_message = error.message
    warn "Survive [retry save]: #{error.class}: #{error.message}"
    warn error.backtrace.first(10).join("\n") if error.backtrace
    @canvas&.queue_redraw_all
  end

  def update_ambient_animation(now)
    return unless @screen == :game && @game_session

    active = @game_overlay.nil? || LIVE_OVERLAYS.include?(@game_overlay)
    state = @game_session.state
    time = clock_data(state)
    climate = time && Climate.at(time, state.fetch('seed'))
    weather_active = active && climate &&
                     (climate[:weather] != :clear || climate[:falling_leaves].positive?)
    grazing = active && state.fetch('entities', []).any? { |entity| entity['kind'] == 'animal' && entity['grazing'] }
    signature = [
      grazing ? (now / 0.3).floor : nil,
      @player_hurt_until && now < @player_hurt_until,
      @player_action_at && now - @player_action_at < 0.24
    ]
    changed = @ambient_signature && @ambient_signature != signature
    @ambient_signature = signature
    if changed || (weather_active && (!@ambient_redraw_at || now - @ambient_redraw_at >= 1.0 / 15))
      @ambient_redraw_at = now
      @canvas&.queue_redraw_all
    end
  end

  def update_ambient_sound
    active = @screen == :game && @game_session && (@game_overlay.nil? || LIVE_OVERLAYS.include?(@game_overlay))
    unless active
      stop_ambient_sound
      return
    end

    time = clock_data(@game_session.state)
    key = time && time[:part] == 'Ночь' ? :ambience_forest_night : :ambience_forest
    return if @ambient_sound_key == key && SoundPlayer.ambient_playing?(key)

    @ambient_sound_key = key
    SoundPlayer.play_ambient(key, volume: 0.8)
  rescue StandardError
    nil
  end

  def stop_ambient_sound
    return unless @ambient_sound_key

    @ambient_sound_key = nil
    SoundPlayer.stop_ambient
  rescue StandardError
    nil
  end

  def show_death_if_needed
    return unless @game_session && @game_session.state.fetch('health').zero?
    return if @game_overlay == :death

    stop_movement
    @eating = nil
    @drag_origin = nil
    @right_drag = nil
    @world_tick_at = nil
    @game_overlay = :death
    @canvas&.queue_redraw_all
  end

  def update_world_time(now)
    unless @screen == :game && (@game_overlay.nil? || LIVE_OVERLAYS.include?(@game_overlay)) &&
           !@simulation_failed && !@sleep
      @world_tick_at = nil
      pause_mob_animation(now) if @screen == :game
      return
    end

    resume_mob_animation(now)
    @world_tick_at ||= now
    return if now - @world_tick_at < 1.0

    @world_tick_at += 1.0
    before = @game_session.state
    bounds = if @game_viewport
               tile, map_x, map_y = @game_viewport
               { 'min_x' => ((-map_x) / tile + 0.1).ceil,
                 'min_y' => ((-map_y) / tile + 0.05).ceil,
                 'max_x' => ((@width - map_x) / tile - 1.1).floor,
                 'max_y' => ((@height - map_y) / tile - 1.0).floor }
             end
    @game_session.perform('tick', spawn_bounds: bounds)
    record_player_damage(before, @game_session.state, now)
    record_mob_movements(before, @game_session.state, now)
    record_hostile_attacks(before, @game_session.state, now)
    show_death_if_needed
    @canvas&.queue_redraw_all
  rescue StandardError => error
    @simulation_failed = true
    report_save_error(error)
  end

  def holding_item?(item)
    layout = @game_session.inventory_layout
    stack = layout.fetch('slots')[layout.fetch('selected_hotbar')]
    !stack.nil? && stack['item'] == item
  end

  # Есть ли под курсором предмет на земле, с которым взаимодействует ПКМ.
  def object_under?(x, y)
    return false unless @game_viewport

    tile, map_x, map_y = @game_viewport
    state = @game_session.state
    { tent: 'tents', fire: 'fires', boat: 'boats', chest: 'chests' }.any? do |kind, field|
      state.fetch(field, []).any? { |entry| state_object_hit?(kind, entry, x, y, tile, map_x, map_y) }
    end
  end

  def open_bag
    stop_movement
    @eating = nil
    @game_overlay = :bag
    SoundPlayer.play(:button_click)
    @canvas&.queue_redraw_all
    true
  end

  # ПКМ ведром по соседней корове наполняет его молоком.
  def milk_cow_at(x, y)
    return false unless @game_viewport && holding_item?('bucket')

    tile, map_x, map_y = @game_viewport
    state = @game_session.state
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    cow = state.fetch('entities').find do |entity|
      next false unless entity['cow'] &&
                        (entity.fetch('x') - state.fetch('x')).abs + (entity.fetch('y') - state.fetch('y')).abs == 1

      visual_x, visual_y = mob_visual_position(entity, now)
      sprite_geometry_hit?(mob_sprite(entity, now), visual_x, visual_y, x, y, tile, map_x, map_y,
                           rect: OBJECT_SPRITE_RECT, kind: entity['kind'])
    end
    return false unless cow

    @player_action_at = now
    SoundPlayer.play(:mob_cow_hurt) if @game_session.milk_cow(cow.fetch('x'), cow.fetch('y'))
    true
  rescue InventoryLayout::FullError
    show_hint(@locale.translate('Нет места для ведра с молоком.'))
    true
  rescue StandardError => error
    report_save_error(error)
    true
  end

  def interact_with_fire(x, y)
    return unless @game_viewport

    tile, map_x, map_y = @game_viewport
    state = @game_session.state
    return if state.fetch('health').zero?

    player_x = state.fetch('x')
    player_y = state.fetch('y')
    world_x = ((x - map_x) / tile).floor
    world_y = ((y - map_y) / tile).floor

    fires = state.fetch('fires', [])
    boats = state.fetch('boats', []).reject do |entry|
      state['in_boat'] && entry['x'] == player_x && entry['y'] == player_y
    end
    chests = state.fetch('chests', [])
    # Выбираем объект строго по геометрии спрайта под курсором.
    fire = fires.find { |entry| state_object_hit?(:fire, entry, x, y, tile, map_x, map_y) }
    boat = boats.find { |entry| state_object_hit?(:boat, entry, x, y, tile, map_x, map_y) }
    chest = chests.find { |entry| state_object_hit?(:chest, entry, x, y, tile, map_x, map_y) }
    if chest || boat || fire
      target = chest || boat || fire
      return unless (target.fetch('x') - player_x).abs + (target.fetch('y') - player_y).abs == 1
    end
    if chest
      open_chest(chest.fetch('x'), chest.fetch('y'))
      return
    end
    layout = @game_session.inventory_layout
    selected = layout.fetch('slots')[layout.fetch('selected_hotbar')]
    item = selected && selected.fetch('item')
    if boat && !state['in_boat']
      perform_game_action("board_boat:#{boat.fetch('x')}:#{boat.fetch('y')}")
    elsif !boat && !fire && item == 'chest' && (world_x - player_x).abs + (world_y - player_y).abs == 1
      occupied = state.fetch('water', []).any? { |wx, wy, _| wx == world_x && wy == world_y } ||
                 (state.fetch('entities') + state.fetch('hostiles', []) +
                  state.fetch('fires', []) + state.fetch('boats', []) +
                  state.fetch('chests', [])).any? { |entry| entry['x'] == world_x && entry['y'] == world_y }
      if occupied
        warn 'Chest action unavailable: position occupied'
      else
        perform_selected_action("place_chest:#{world_x}:#{world_y}", item)
      end
    elsif !boat && !fire && item == 'boat' && (world_x - player_x).abs + (world_y - player_y).abs == 1 &&
          state.fetch('water', []).any? { |wx, wy, _| wx == world_x && wy == world_y } &&
          !state.fetch('entities').any? { |entity| entity['x'] == world_x && entity['y'] == world_y } && !state['in_boat']
      perform_selected_action("place_boat:#{world_x}:#{world_y}", item)
    elsif fire && fire['cooking'] == 0
      perform_game_action("take_fire:#{fire.fetch('x')}:#{fire.fetch('y')}")
    elsif !fire && item == 'campfire' && (world_x - player_x).abs + (world_y - player_y).abs == 1
      if boat || state.fetch('water', []).any? { |wx, wy, _| wx == world_x && wy == world_y } ||
         state.fetch('entities').any? { |entity| entity['x'] == world_x && entity['y'] == world_y }
        warn 'Campfire action unavailable: position occupied'
      else
        perform_selected_action("place_fire:#{world_x}:#{world_y}", item)
      end
    elsif fire && item == 'lighter'
      # Зажигалка по горящему костру гасит его, а не выдаёт ошибку.
      if fire['lit']
        perform_game_action("douse_fire:#{fire.fetch('x')}:#{fire.fetch('y')}")
      else
        perform_game_action("light_fire:#{fire.fetch('x')}:#{fire.fetch('y')}")
      end
    elsif fire && item == 'raw_meat'
      if !fire['lit'] || !fire['cooking'].nil?
        warn 'Campfire action unavailable: not ready to cook'
      else
        perform_selected_action("cook_fire:#{fire.fetch('x')}:#{fire.fetch('y')}", item)
      end
    elsif fire && item.nil?
      warn 'Campfire action unavailable: no cooked meat'
    end
  end

  # Палатка и сон: ПКМ по палатке — игрок забирается внутрь и засыпает,
  # экран гаснет (кроме верхней информации), стрелки часов быстро летят к утру.
  SLEEP_DARKEN_DURATION = 0.6
  SLEEP_SPIN_DURATION = 2.4
  SLEEP_WAKE_DURATION = 0.6
  SLEEP_DARKNESS = 1.0
  SLEEP_SHADE = [0, 0, 0].freeze
  # Спать можно только ночью (после 20:00 и до 06:00), сон длится 8 игровых часов.
  SLEEP_HOURS = 8
  SLEEP_EARLIEST_HOUR = 20
  SLEEP_LATEST_HOUR = 6
  HINT_DURATION = 2.5

  def interact_with_tent(x, y)
    return false unless @game_viewport

    tile, map_x, map_y = @game_viewport
    state = @game_session.state
    return false if state.fetch('health').zero? || state['in_tent']

    player_x = state.fetch('x')
    player_y = state.fetch('y')
    tents = state.fetch('tents', [])
    tent = tents.find { |entry| state_object_hit?(:tent, entry, x, y, tile, map_x, map_y) }
    if tent
      return false unless (tent.fetch('x') - player_x).abs + (tent.fetch('y') - player_y).abs == 1
      return false if tent['occupied']

      begin_sleep(tent)
      return true
    end
    layout = @game_session.inventory_layout
    selected = layout.fetch('slots')[layout.fetch('selected_hotbar')]
    item = selected && selected.fetch('item')
    return false unless item == 'tent'

    world_x = ((x - map_x) / tile).floor
    world_y = ((y - map_y) / tile).floor
    return false unless (world_x - player_x).abs + (world_y - player_y).abs == 1

    occupied = state.fetch('water', []).any? { |wx, wy, _| wx == world_x && wy == world_y } ||
               (state.fetch('entities') + state.fetch('hostiles', []) +
                state.fetch('fires', []) + state.fetch('boats', []) +
                state.fetch('chests', []) + tents).any? { |entry| entry['x'] == world_x && entry['y'] == world_y } ||
               (state['x'] == world_x && state['y'] == world_y)
    if occupied
      warn 'Tent action unavailable: position occupied'
    else
      perform_selected_action("place_tent:#{world_x}:#{world_y}", item)
    end
    true
  end

  # Ближайшее утро — начало следующего игрового дня.
  # Час суток (0..24) для игрового времени в секундах.
  def sleep_hour(seconds)
    if @game_session.respond_to?(:clock) && @game_session.clock.respond_to?(:hour_at)
      @game_session.clock.hour_at(seconds)
    else
      WorldClock.new({}).hour_at(seconds)
    end
  end

  # Ложиться спать можно только вечером/ночью — после 20:00 (и до 06:00).
  def sleep_allowed_at?(seconds)
    hour = sleep_hour(seconds)
    hour >= SLEEP_EARLIEST_HOUR || hour < SLEEP_LATEST_HOUR
  end

  # Сон длится ровно 8 игровых часов (1 час = DAY_SECONDS / 24 тиков).
  def sleep_end_seconds(seconds)
    seconds.to_i + SLEEP_HOURS * WorldClock::DAY_SECONDS / 24
  end

  def show_hint(text)
    @hint_message = text
    @hint_until = Process.clock_gettime(Process::CLOCK_MONOTONIC) + HINT_DURATION
    @canvas&.queue_redraw_all
  end

  def begin_sleep(tent)
    return if @sleep

    state = @game_session.state
    return if state.fetch('health').zero? || state['in_tent']

    from = state.fetch('world_seconds')
    unless sleep_allowed_at?(from)
      show_hint(@locale.translate('Спать можно только после 20:00.'))
      return
    end
    x = tent.fetch('x')
    y = tent.fetch('y')
    perform_game_action("enter_tent:#{x}:#{y}")
    return unless @game_session.state['in_tent']

    stop_movement
    @eating = nil
    @mob_movements = {}
    @mob_directions = {}
    @mob_deaths = []
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @sleep = { tent: [x, y], phase: :darkening, started_at: now,
               from_seconds: from, to_seconds: sleep_end_seconds(from),
               display_seconds: from, fast_forwarded: false }
    @canvas&.queue_redraw_all
  end

  def update_sleep(now)
    sleep_state = @sleep
    return unless sleep_state

    elapsed = now - sleep_state.fetch(:started_at)
    case sleep_state.fetch(:phase)
    when :darkening
      if elapsed >= SLEEP_DARKEN_DURATION
        fast_forward_sleep(sleep_state)
        sleep_state[:phase] = :spinning
        sleep_state[:started_at] = now
      end
    when :spinning
      progress = (elapsed / SLEEP_SPIN_DURATION).clamp(0.0, 1.0)
      from = sleep_state.fetch(:from_seconds)
      to = sleep_state.fetch(:to_seconds)
      sleep_state[:display_seconds] = from + (to - from) * progress
      if progress >= 1.0
        sleep_state[:phase] = :waking
        sleep_state[:started_at] = now
        sleep_state[:display_seconds] = to
      end
    when :waking
      @sleep = nil if elapsed >= SLEEP_WAKE_DURATION
    end
    @canvas&.queue_redraw_all
  end

  # Сам сон просчитывается в движке одним действием (C-симуляция мобов),
  # поэтому длительность сна не влияет на FPS.
  def fast_forward_sleep(sleep_state)
    return if sleep_state[:fast_forwarded]

    sleep_state[:fast_forwarded] = true
    x, y = sleep_state.fetch(:tent)
    @game_session.sleep_in_tent(x, y, sleep_state.fetch(:from_seconds), sleep_state.fetch(:to_seconds))
    @mob_movements = {}
    @mob_directions = {}
  rescue StandardError => error
    report_save_error(error)
  end

  def sleep_overlay_alpha(now)
    sleep_state = @sleep
    return 0.0 unless sleep_state

    elapsed = now - sleep_state.fetch(:started_at)
    alpha = case sleep_state.fetch(:phase)
            when :darkening then elapsed / SLEEP_DARKEN_DURATION
            when :spinning then 1.0
            else 1.0 - elapsed / SLEEP_WAKE_DURATION
            end
    (alpha.clamp(0.0, 1.0) * SLEEP_DARKNESS).to_f
  end

  # Затемнение сна поверх всего, кроме верхней информации (часы и статусы).
  def draw_sleep_overlay(state, now)
    return unless @sleep

    alpha = sleep_overlay_alpha(now)
    return unless alpha.positive?

    fill_rectangle(0, 0, @width, @height, SLEEP_SHADE, alpha)
    draw_top_status(state)
    draw_world_clocks(state)
  end

  def shore_available?(state)
    water = state.fetch('water', []).map { |wx, wy, _| [wx, wy] }
    occupied = state.fetch('entities').map { |entity| entity.values_at('x', 'y') } +
               state.fetch('hostiles', []).map { |entity| entity.values_at('x', 'y') } +
               state.fetch('fires', []).map { |fire| fire.values_at('x', 'y') } +
               state.fetch('boats', []).map { |boat| boat.values_at('x', 'y') } +
               state.fetch('chests', []).map { |chest| chest.values_at('x', 'y') }
    [[0, -1], [-1, 0], [1, 0], [0, 1]].any? do |dx, dy|
      x = state.fetch('x') + dx
      y = state.fetch('y') + dy
      x.abs <= 1_000_000_000 && y.abs <= 1_000_000_000 &&
        !water.include?([x, y]) && !occupied.include?([x, y])
    end
  end

  def perform_selected_action(action, item)
    @game_session.use_selected_for(action, item)
  rescue StandardError => error
    report_save_error(error)
  end

  def open_chest(world_x, world_y)
    stop_movement
    @chest_open = [world_x, world_y]
    @chest_drag = nil
    @game_overlay = :chest
    SoundPlayer.play(:button_click)
    @canvas&.queue_redraw_all
  end

  def transfer_chest_item(item)
    return unless @chest_open

    inventory_operation do
      @game_session.chest_take_item(@chest_open[0], @chest_open[1], item)
    end
    SoundPlayer.play(:button_click)
    @canvas&.queue_redraw_all
  end

  def hit_pixels?(image, image_x, image_y, tolerance = HIT_TOLERANCE_PIXELS)
    return false unless image_x.between?(-tolerance, image.width - 1 + tolerance) &&
                        image_y.between?(-tolerance, image.height - 1 + tolerance)

    (image_x - tolerance..image_x + tolerance).any? do |ix|
      next false unless ix.between?(0, image.width - 1)

      (image_y - tolerance..image_y + tolerance).any? do |iy|
        iy.between?(0, image.height - 1) && ChunkyPNG::Color.a(image[ix, iy]) > 8
      end
    end
  end

  def cached_hit_image(sprite)
    @resource_hit_images ||= {}
    @resource_hit_images[sprite] ||= ChunkyPNG::Image.from_file(SPRITE_PATHS.fetch(sprite))
  end

  def sprite_geometry_rect(sprite, kind = nil)
    return TREE_SPRITE_RECT if kind == 'tree' || sprite == 'tree'
    return PLAYER_DEAD_SPRITE_RECT if sprite == 'player_dead'
    return PLAYER_SPRITE_RECT if sprite.to_s.start_with?('player_')

    OBJECT_SPRITE_RECT
  end

  # Коллизия клика считается строго по геометрии спрайта (альфа-канал),
  # а не по квадрату тайла: промах мимо предмета не должен его задевать.
  def sprite_geometry_hit?(sprite, tile_x, tile_y, screen_x, screen_y, tile, map_x, map_y,
                           rect: nil, kind: nil)
    image = cached_hit_image(sprite)
    offset_x, offset_y, width, height = rect || sprite_geometry_rect(sprite, kind)
    left = map_x + (tile_x + offset_x) * tile
    top = map_y + (tile_y + offset_y) * tile
    image_x = ((screen_x - left) * image.width / (tile * width)).floor
    image_y = ((screen_y - top) * image.height / (tile * height)).floor
    hit_pixels?(image, image_x, image_y)
  end

  def state_object_hit?(kind, entry, screen_x, screen_y, tile, map_x, map_y)
    sprite = case kind
             when :fire then entry['lit'] ? 'campfire_lit' : 'campfire'
             when :chest then 'chest'
             when :boat then 'boat'
             else kind.to_s
             end
    sprite_geometry_hit?(sprite, entry.fetch('x'), entry.fetch('y'), screen_x, screen_y,
                         tile, map_x, map_y, kind: kind.to_s)
  end

  def player_hit?(x, y)
    return false unless @game_viewport && @game_session

    tile = @game_viewport.first
    sprite = player_sprite
    rect = sprite == 'player_dead' ? PLAYER_DEAD_SPRITE_RECT : PLAYER_SPRITE_RECT
    image = cached_hit_image(sprite)
    # Камера держит визуальную позицию игрока в центре экрана.
    left = @width / 2.0 + (rect[0] - 0.5) * tile
    top = @height / 2.0 + (rect[1] - 0.5) * tile
    image_x = ((x - left) * image.width / (tile * rect[2])).floor
    image_y = ((y - top) * image.height / (tile * rect[3])).floor
    hit_pixels?(image, image_x, image_y)
  end

  def harvest_at(x, y)
    return unless @game_viewport

    tile, map_x, map_y = @game_viewport
    world_x = ((x - map_x) / tile).floor
    world_y = ((y - map_y) / tile).floor
    state = @game_session.state
    player_x = state.fetch('x')
    player_y = state.fetch('y')
    tents = state.fetch('tents', [])
    tent = tents.find { |entry| state_object_hit?(:tent, entry, x, y, tile, map_x, map_y) }
    if tent && !tent['occupied'] && (tent.fetch('x') - player_x).abs + (tent.fetch('y') - player_y).abs == 1
      perform_game_action("take_tent:#{tent.fetch('x')}:#{tent.fetch('y')}")
      return
    end
    drops = state.fetch('drops', [])
    drop_index = drops.each_index.find do |index|
      drop = drops[index]
      drop_x = drop.fetch('x')
      drop_y = drop.fetch('y')
      next false unless (drop_x - player_x).abs + (drop_y - player_y).abs <= 1

      item = InventoryLayout::ITEMS.find { |name| drop.fetch('items').fetch(name).positive? }
      hit = item && sprite_geometry_hit?(item, drop_x, drop_y, x, y, tile, map_x, map_y,
                                        rect: DROP_SPRITE_RECT)
      unless hit
        center_x = map_x + (drop_x + 0.5) * tile
        center_y = map_y + (drop_y + 0.7) * tile
        hit = Math.hypot(x - center_x, y - center_y) <= tile * 0.24 + HIT_TOLERANCE_PIXELS
      end
      hit
    end
    if drop_index
      begin
        @game_session.collect_drop(drop_index)
      rescue InventoryLayout::FullError
        return
      rescue StandardError => error
        report_save_error(error)
      end
      return
    end
    resources = (state.fetch('entities') + state.fetch('hostiles', [])).select do |entity|
      %w[tree bush stone iron_ore coal_ore animal zombie skeleton spider vampire].include?(entity['kind']) &&
        (entity.fetch('x') - player_x).abs + (entity.fetch('y') - player_y).abs <= 1
    end
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    resource = resources.sort_by do |entity|
      moving_mob?(entity) ? mob_visual_position(entity, now)[1] : entity.fetch('y')
    end.reverse.find do |entity|
      kind = entity.fetch('kind')
      visual_x, visual_y = moving_mob?(entity) ? mob_visual_position(entity, now) : entity.values_at('x', 'y')
      if moving_mob?(entity)
        sprite = mob_sprite(entity, now)
        rect = OBJECT_SPRITE_RECT
      elsif kind == 'tree'
        sprite = 'tree'
        rect = TREE_SPRITE_RECT
      else
        sprite = kind
        rect = OBJECT_SPRITE_RECT
      end
      sprite_geometry_hit?(sprite, visual_x, visual_y, x, y, tile, map_x, map_y, rect: rect, kind: kind)
    end
    return unless resource

    perform_resource_action(resource)
  end

  def perform_resource_action(resource)
    world_x, world_y = resource.values_at('x', 'y')
    selected = @game_session.inventory_layout
    held = selected.fetch('slots')[selected.fetch('selected_hotbar')]
    item = held && held['item']
    action = if resource['kind'] == 'animal' && !resource['cow'] && item == 'shears'
               'shear'
             elsif %w[animal zombie skeleton spider vampire].include?(resource['kind'])
               %w[axe pickaxe iron_axe iron_pickaxe].include?(item) ? "attack_#{item}" : 'attack'
             elsif resource['kind'] == 'bush'
               'harvest'
             elsif %w[stone iron_ore coal_ore].include?(resource['kind']) && %w[pickaxe iron_pickaxe].include?(item)
               "mine_#{item}"
             else
               'mine'
             end

    @player_action_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    dx = world_x - @game_session.state.fetch('x')
    dy = world_y - @game_session.state.fetch('y')
    @player_facing = dx.negative? ? 'left' : dx.positive? ? 'right' : dy.negative? ? 'up' : 'down'
    perform_game_action("#{action}:#{world_x}:#{world_y}")
    SoundPlayer.play(:mob_animal_hurt) if action == 'shear'
    if moving_mob?(resource) && action != 'shear'
      field = resource['kind'] == 'animal' ? 'entities' : 'hostiles'
      current = @game_session.state.fetch(field, []).find { |entity| entity['id'] == resource['id'] }
      record_mob_hit(resource, current, @player_action_at)
    end
  end

  def record_player_damage(before, after, now)
    @player_hurt_until = now + 0.3 if after.fetch('health') < before.fetch('health')
  end

  def draw_background_accents
    rectangle(0, 0, @width, 8) { fill rgb(:accent) }
    draw_disk(@width - 100, 145, 150, :background_light, 0.18)
    draw_disk(54, @height - 72, 125, :background_deep, 0.45)
    rectangle(0, @height - 6, @width, 6) { fill rgb(:background_deep) }
  end

  def draw_top_bar
    rectangle(0, 8, @width, 78) { fill rgb(:background_deep, 0.72) }
    draw_text('SURVIVE', 42, 27, 260, size: 25, weight: :bold, shade: :text)
    draw_text('МИР, КОТОРЫЙ ТЫ СОЗДАЁШЬ', 45, 64, 330, size: 10, shade: :muted)
    draw_text(screen_title, @width - 360, 38, 315, size: 15, weight: :bold, shade: :muted, align: :right)
  end

  def draw_main_screen
    center_x = @width / 2.0
    panel_x = center_x - 265
    panel_y = @height * 0.20
    panel_w = 530
    panel_h = [@height * 0.66, 590].min
    panel(panel_x, panel_y, panel_w, panel_h)
    if @logo_path
      logo_x = center_x - 110
      logo_y = panel_y + 60
      @raster_positions << { kind: :logo, path: @logo_path, x: logo_x, y: logo_y }
      image(@logo_path, x: logo_x, y: logo_y, width: 220, height: 78) unless native_icon_overlay
    else
      draw_text('SURVIVE', panel_x, panel_y + 82, panel_w, size: 35, weight: :bold, shade: :text, align: :center)
    end
    draw_text('Построй свой мир. Переживи любой сезон.', panel_x + 25, panel_y + 164, panel_w - 50, size: 15, shade: :muted, align: :center)

    button('Играть', center_x - 145, panel_y + 294, 290, 62, primary: true, icon: :play) { @screen = :worlds }
    button('Настройки', center_x - 145, panel_y + 372, 290, 54, icon: :settings) { @screen = :settings }
    draw_text('НОВАЯ ИСТОРИЯ НАЧИНАЕТСЯ С ОДНОГО РЕШЕНИЯ', panel_x + 25, panel_y + panel_h - 48, panel_w - 50, size: 10, shade: :muted, align: :center)
  end

  def draw_worlds_screen
    margin = responsive_margin
    content_y = 112
    content_h = @height - content_y - 105
    panel(margin, content_y, @width - margin * 2, content_h)
    draw_text('ТВОИ МИРЫ', margin + 34, content_y + 27, 400, size: 25, weight: :bold, shade: :text)
    draw_text('Выбери сохранение или начни новое приключение', margin + 36, content_y + 61, 600, size: 13, shade: :muted)

    center_x = @width / 2.0
    center_y = content_y + content_h * 0.52
    worlds = @world_manager.worlds
    if worlds.empty?
      draw_disk(center_x, center_y - 66, 56, :background_light)
      draw_disk(center_x, center_y - 66, 43, :panel)
      draw_text('◇', center_x - 25, center_y - 94, 50, size: 48, shade: :selected, align: :center)
      draw_text('Здесь пока тихо', center_x - 240, center_y + 15, 480, size: 24, weight: :bold, shade: :text, align: :center)
      draw_text('Создай первый мир — и он появится в этом списке.', center_x - 340, center_y + 54, 680, size: 14, shade: :muted, align: :center)
    else
      draw_world_cards(worlds, margin + 34, content_y + 96, @width - margin * 2 - 68, content_h - 120)
    end

    footer_y = @height - 82
    button('Главное меню', margin, footer_y, 165, 48, icon: :back) { @screen = :main }
    delete_disabled = @selected_world_id.nil?
    button('Удалить мир', margin + 175, footer_y, 150, 48, disabled: delete_disabled, icon: :delete) { delete_selected_world }
    button('Редактировать', margin + 335, footer_y, 150, 48, disabled: delete_disabled) { edit_selected_world }
    button('Играть', margin + 495, footer_y, 130, 48, primary: true,
           disabled: delete_disabled, icon: :play) { open_selected_world }
    button('Создать мир', @width - margin - 230, footer_y, 230, 48, primary: true, icon: :world) { @screen = :create }
  end

  def draw_world_cards(worlds, x, y, width, height)
    gap = 12
    card_width = [(width - gap * 2) / 3.0, 360].min
    @world_page = [@world_page, (worlds.length - 1) / 3].min
    worlds.slice(@world_page * 3, 3).each_with_index do |world, index|
      card_x = x + index * (card_width + gap)
      selected = world.fetch('id') == @selected_world_id
      panel(card_x, y, card_width, [height, 250].min)
      if File.file?(world.fetch('map_path'))
        map_height = 112
        @raster_positions << {
          kind: :world_map,
          path: world.fetch('map_path'),
          x: card_x + 18,
          y: y + 18,
          width: card_width - 36,
          height: map_height
        }
        image(world.fetch('map_path'), x: card_x + 18, y: y + 18,
              width: card_width - 36, height: map_height) unless native_icon_overlay
      end
      name_y = y + 148
      draw_text(world.fetch('name'), card_x + 18, name_y, card_width - 36,
                size: 17, weight: :bold, shade: selected ? :accent : :text)
      draw_text(world.fetch('seed'), card_x + 18, name_y + 28, card_width - 36,
                size: 9, shade: :muted)
      button('Выбрать', card_x + 18, y + [height, 250].min - 58, card_width - 36, 38,
             compact: true, primary: selected, icon: :world) do
        @selected_world_id = world.fetch('id')
      end
    end
    if worlds.length > 3
      button('←', x, y + 262, 48, 34, compact: true, disabled: @world_page.zero?) { @world_page -= 1 }
      button('→', x + 58, y + 262, 48, 34, compact: true,
             disabled: (@world_page + 1) * 3 >= worlds.length) { @world_page += 1 }
      draw_text("#{@world_page + 1} / #{(worlds.length + 2) / 3}", x + 116, y + 270,
                100, size: 12, shade: :text)
    end
  end

  def draw_game_screen
    state = @game_session.state
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @gpu_vignette_frame = false
    # Во время сна (фаза прокрутки часов) экран полностью чёрный: мир не рисуем
    # совсем, поверх темноты остаются только верхние статусы и часы.
    if @sleep && @sleep[:phase] == :spinning
      fill_rectangle(0, 0, @width, @height, SLEEP_SHADE, 1.0)
      draw_top_status(state)
      draw_world_clocks(state)
      return
    end
    tile = [@width / 18.0, @height / 11.0, 35].max * zoom_scale
    player_x, player_y = visual_position(state, now)
    map_x = @width / 2.0 - (player_x + 0.5) * tile
    map_y = @height / 2.0 - (player_y + 0.5) * tile
    if @screen_shake != false && @player_hurt_until && now < @player_hurt_until
      shake = tile * 0.12
      map_x += Math.sin(now * 70.0) * shake
      map_y += Math.cos(now * 55.0) * shake
    end
    @game_viewport = [tile, map_x, map_y]
    min_row = ((-map_y) / tile).floor
    max_row = ((@height - map_y) / tile).floor
    min_column = ((-map_x) / tile).floor
    max_column = ((@width - map_x) / tile).floor
    gpu = gpu_renderer_ready?
    gpu_ground = []
    gpu_atlas = []
    if gpu
      span = tile * 8.0
      gpu_ground.push(0.0, 0.0, @width.to_f, @height.to_f,
                      -map_x / span, -map_y / span,
                      (@width - map_x) / span, (@height - map_y) / span,
                      1.0, 1.0, 1.0, 1.0, 0.0, 0.0, 0.0, 0.0)
    elsif Platform.native_cairo? && @draw_context
      @native_ground ||= GroundTexture.new(GROUND_TEXTURE_PATH)
      @native_ground.draw(@draw_context, map_x, map_y, tile)
    else
      texture = ground_texture
      patches = Hash.new { |hash, color| hash[color] = [] }
      (min_row..max_row).each do |row|
        (min_column..max_column).each do |column|
          4.times do |sy|
            4.times do |sx|
              color = texture[((row % 8) * 4 + sy) * 32 + ((column % 8) * 4 + sx)]
              patches[color] << [map_x + (column + sx / 4.0) * tile,
                                 map_y + (row + sy / 4.0) * tile]
            end
          end
        end
      end
      patches.each do |color, positions|
        path do
          positions.each { |x, y| rectangle(x, y, tile / 4 + 1, tile / 4 + 1) }
          fill rgb(color)
        end
      end
    end
    time = clock_data(state)
    @sun_shadow = time ? SunShadow.state(time) : nil
    static_count = 0
    static_packed = ''.b
    if gpu
      static_count, static_packed = gpu_static_layer(state, time, min_row, max_row,
                                                      min_column, max_column, map_x, map_y, tile)
    else
      if time
        _snow, autumn, drought, bloom = SeasonPalette.for(time)
        fill_rectangle(0, 0, @width, @height, [171, 126, 48], drought * 0.42 + autumn * 0.2) if drought + autumn > 0
        fill_rectangle(0, 0, @width, @height, [115, 200, 104], bloom * 0.09) if bloom.positive?
        fallen = climate_at(time, state.fetch('seed')).fetch(:ground_leaves)
        draw_seasonal_ground(min_row..max_row, min_column..max_column, map_x, map_y, tile, time, fallen)
      end
      ice = time ? climate_at(time, state.fetch('seed')).fetch(:ice) : 0
      shoreline = state.fetch('shoreline', [])
      shore_cells = cached_for_state(state, :shore_cells) do
        shoreline.to_h { |wx, wy, _, _| [[wx, wy], true] }
      end
      water_shapes = Hash.new { |hash, kind| hash[kind] = [] }
      state.fetch('water', []).each do |wx, wy, kind|
        next if wx < min_column || wx > max_column || wy < min_row || wy > max_row
        next if shore_cells[[wx, wy]]

        water_shapes[kind] << [map_x + wx * tile, map_y + wy * tile, tile + 1, tile + 1]
      end
      shoreline.each do |wx, wy, kind, mask|
        next if kind.zero? || wx < min_column || wx > max_column || wy < min_row || wy > max_row

        16.times do |index|
          next if (mask & (1 << index)).zero?

          water_shapes[kind] << [map_x + (wx + index % 4 / 4.0) * tile,
                                 map_y + (wy + index / 4 / 4.0) * tile,
                                 tile / 4.0 + 0.5, tile / 4.0 + 0.5]
        end
      end
      water_colors = { 1 => [57, 141, 159], 2 => [36, 104, 151], 3 => [23, 71, 126] }
      if Platform.native_cairo? && @draw_context
        water_shapes.each do |kind, shapes|
          CairoDraw.rectangles(@draw_context, shapes, rgb(water_colors.fetch(kind)))
        end
        if ice.positive? && !water_shapes.empty?
          CairoDraw.rectangles(@draw_context, water_shapes.values.flatten(1), rgb([190, 225, 238], ice * 0.85))
        end
      else
        water_shapes.each do |kind, shapes|
          path do
            shapes.each { |shape| rectangle(*shape) }
            fill rgb(water_colors.fetch(kind))
          end
        end
        if ice.positive? && !water_shapes.empty?
          path do
            water_shapes.each_value { |shapes| shapes.each { |shape| rectangle(*shape) } }
            fill rgb([190, 225, 238], ice * 0.85)
          end
        end
      end
    end
    if time
      if gpu
        draw_snow_model_gpu(gpu_atlas, state, time, tile, map_x, map_y, min_row, max_row,
                            min_column, max_column)
      else
        draw_snow_model(state, time, tile, map_x, map_y, min_row, max_row, min_column, max_column)
      end
    end
    draw_fallen_leaves(gpu, gpu_atlas, state, tile, map_x, map_y,
                       min_row, max_row, min_column, max_column)
    entities = state.fetch('entities').map do |entity|
      x, y = entity['kind'] == 'animal' ? mob_visual_position(entity, now) : entity.values_at('x', 'y')
      [y, entity, x]
    end
    state.fetch('hostiles', []).each do |mob|
      x, y = mob_visual_position(mob, now)
      entities << [y, mob, x]
    end
    (@mob_deaths || []).each do |death|
      entities << [death[:y], { 'kind' => 'hostile_death', 'x' => death[:x], 'y' => death[:y], 'sprite' => death[:sprite] }, death[:x]]
    end
    state.fetch('fires', []).each do |fire|
      entities << [fire.fetch('y'), { 'kind' => fire.fetch('lit') ? 'campfire_lit' : 'campfire',
                                       'x' => fire.fetch('x'), 'y' => fire.fetch('y'),
                                       'cooking' => fire.fetch('cooking') }, fire.fetch('x')]
    end
    state.fetch('tents', []).each do |tent|
      entities << [tent.fetch('y'), { 'kind' => 'tent',
                                       'x' => tent.fetch('x'), 'y' => tent.fetch('y') }, tent.fetch('x')]
    end
    state.fetch('chests', []).each do |chest|
      entities << [chest.fetch('y'), { 'kind' => 'chest',
                                       'x' => chest.fetch('x'), 'y' => chest.fetch('y') }, chest.fetch('x')]
    end
    state.fetch('boats', []).each do |boat|
      next if state['in_boat'] && boat['x'] == state['x'] && boat['y'] == state['y']

      entities << [boat.fetch('y'), { 'kind' => 'boat', 'x' => boat.fetch('x'), 'y' => boat.fetch('y') }, boat.fetch('x')]
    end
    entities << [player_y, { 'kind' => 'player', 'x' => player_x, 'y' => player_y }, player_x]
    drops = state.fetch('drops', [])
    positions = entities.flat_map { |y, _, x| [x, y] }
    drops.each { |drop| positions.concat(drop.values_at('x', 'y')) }
    visible_entities = []
    visible_drops = []
    SurviveEngine.visible_indices([@width, @height, tile, map_x, map_y], ENTITY_CULL_BOUNDS, positions).each do |index|
      if index < entities.length
        visible_entities << entities[index]
      else
        visible_drops << drops[index - entities.length]
      end
    end
    visible_entities.sort_by!(&:first)
    if Platform.native_cairo? && @draw_context
      visible_entities, visible_drops = cull_occluded_objects(visible_entities, visible_drops, tile, map_x, map_y, time, now)
    end
    if @render_distance && @render_distance < 30 && state['x'] && state['y']
      px = state.fetch('x')
      py = state.fetch('y')
      rd = @render_distance
      visible_entities.select! do |visual_y, entity, visual_x|
        entity['kind'] == 'player' ||
          ((visual_x - px).abs <= rd && (visual_y - py).abs <= rd)
      end
      visible_drops.select! { |drop| (drop['x'] - px).abs <= rd && (drop['y'] - py).abs <= rd }
    end
    # Отдельный слой теней под всеми объектами: каждая тень повторяет
    # силуэт своего объекта (моб, дерево, игрок и т.д.). Тени рисуются даже
    # там, где перекрываются — иначе часть предметов оставалась бы без тени.
    if @sun_shadow
      visible_entities.reverse_each do |visual_y, entity, visual_x|
        next if entity['kind'] == 'player' && state['in_tent']

        x = map_x + visual_x * tile
        y = map_y + visual_y * tile
        draw_entity_shadow(gpu, gpu_atlas, entity, x, y, tile, now, time)
      end
      visible_drops.each { |drop| draw_drop_shadow(gpu, gpu_atlas, drop, tile, map_x, map_y) }
    end
    visible_entities.each do |visual_y, entity, visual_x|
      x = map_x + visual_x * tile
      y = map_y + visual_y * tile
      kind = entity.fetch('kind')
      if kind == 'tree'
        if time
          if gpu
            gpu_draw_seasonal_tree(gpu_atlas, x, y, tile, time, entity.fetch('autumn_color'))
          else
            draw_seasonal_tree(x, y, tile, time, entity.fetch('autumn_color'))
          end
        elsif gpu
          gpu_emit_sprite(gpu_atlas, kind, x - tile * 0.2, y - tile * 0.65, tile * 1.4, tile * 1.7)
        else
          draw_game_sprite(kind, x - tile * 0.2, y - tile * 0.65, tile * 1.4, tile * 1.7)
        end
        draw_canopy_snow(gpu, gpu_atlas, 'tree', x, y, tile, entity['snow'])
      elsif kind == 'player'
        next if state['in_tent']

        phase = @movement_animation && (now - @movement_animation.fetch(:started_at)) / @movement_animation.fetch(:duration)
        bob = phase ? Math.sin(Math::PI * phase.clamp(0, 1)) * tile * 0.04 : 0
        sprite = player_sprite(now)
        if sprite == 'player_dead'
          shadow_rect = [x - tile * 0.18, y + tile * 0.12, tile * 1.36, tile * 0.85]
        else
          shadow_rect = [x - tile * 0.05, y - tile * 0.36 - bob, tile * 1.1, tile * 1.35]
        end
        if gpu
          gpu_emit_sprite(gpu_atlas, 'boat', x - tile * 0.15, y + tile * 0.2, tile * 1.3, tile * 0.8) if state['in_boat']
          gpu_emit_sprite(gpu_atlas, sprite, *shadow_rect)
        else
          draw_game_sprite('boat', x - tile * 0.15, y + tile * 0.2, tile * 1.3, tile * 0.8) if state['in_boat']
          draw_game_sprite(sprite, *shadow_rect)
        end
      elsif moving_mob?(entity)
        sprite = mob_sprite(entity, now)
        if gpu
          gpu_emit_sprite(gpu_atlas, sprite, x - tile * 0.1, y - tile * 0.05, tile * 1.2, tile * 1.05)
        else
          draw_game_sprite(sprite, x - tile * 0.1, y - tile * 0.05, tile * 1.2, tile * 1.05)
        end
      elsif kind == 'hostile_death'
        sprite = entity.fetch('sprite')
        if gpu
          gpu_emit_sprite(gpu_atlas, sprite, x - tile * 0.1, y - tile * 0.05, tile * 1.2, tile * 1.05)
        else
          draw_game_sprite(sprite, x - tile * 0.1, y - tile * 0.05, tile * 1.2, tile * 1.05)
        end
      else
        if gpu
          gpu_emit_sprite(gpu_atlas, kind, x - tile * 0.1, y - tile * 0.05, tile * 1.2, tile * 1.05)
        else
          draw_game_sprite(kind, x - tile * 0.1, y - tile * 0.05, tile * 1.2, tile * 1.05)
        end
        draw_canopy_snow(gpu, gpu_atlas, kind, x, y, tile, entity['snow']) if kind == 'bush'
        if %w[campfire campfire_lit].include?(kind) && !entity['cooking'].nil?
          meat = entity['cooking'].zero? ? 'cooked_meat' : 'raw_meat'
          if gpu
            gpu_emit_sprite(gpu_atlas, meat, x + tile * 0.25, y - tile * 0.1, tile * 0.5, tile * 0.5)
          else
            draw_game_sprite(meat, x + tile * 0.25, y - tile * 0.1, tile * 0.5, tile * 0.5)
          end
        end
      end
    end
    visible_drops.each do |drop|
      x = map_x + drop.fetch('x') * tile
      y = map_y + drop.fetch('y') * tile
      item = InventoryLayout::ITEMS.find { |name| drop.fetch('items').fetch(name).positive? }
      next unless item

      if gpu
        # Тёмное пятно — только когда нет солнечной тени-силуэта (ночью).
        gpu_emit_disk(gpu_atlas, x + tile * 0.5, y + tile * 0.7, tile * 0.24, :background_deep, 0.85) unless @sun_shadow
        gpu_emit_sprite(gpu_atlas, item, x + tile * 0.25, y + tile * 0.42, tile * 0.5, tile * 0.5)
      else
        draw_disk(x + tile * 0.5, y + tile * 0.7, tile * 0.24, :background_deep, 0.85) unless @sun_shadow
        draw_game_sprite(item, x + tile * 0.25, y + tile * 0.42, tile * 0.5, tile * 0.5)
      end
    end
    if gpu
      prepare_gpu_scene_lighting(gpu_atlas, state, time)
      prepare_gpu_vignette(state)
    end
    if gpu && !gpu_blit(gpu_ground, gpu_atlas, static_count, static_packed)
      unless @gpu_retry
        @gpu_retry = true
        return draw_game_screen
      end
    end
    @gpu_retry = false
    @gpu_vignette_frame = gpu && gpu_vignette_supported?
    draw_world_lighting(state, gpu_scene: gpu)
    draw_climate_vignette(state)
    draw_game_hud(state)
    draw_world_clocks(state)
    draw_sleep_overlay(state, now)
  end

  # Счётчик FPS всегда в самом левом верхнем углу экрана.
  FPS_COUNTER_X = 6
  FPS_COUNTER_Y = 4
  FPS_COUNTER_WIDTH = 180
  FPS_COUNTER_SIZE = 11

  GPU_INSTANCE_FLOATS = 16
  SHADOW_COLOR = [8, 12, 22].freeze
  # Тень-силуэт сплющивается по вертикали (доля высоты спрайта) и верхушкой
  # сдвигается вдоль направления тени на SHADOW_SHEAR * length высот спрайта.
  SHADOW_FLATTEN = 0.30
  SHADOW_SHEAR = 0.55
  # Glimmer/LibUI не умеет менять прозрачность картинки на лету, поэтому
  # готовый PNG-силуэт для него заливается цветом тени с постоянной альфой.
  SHADOW_SPRITE_OPACITY = 0.10

  # Геометрия тени для сущности: прямоугольник спрайта (для расчёта основания).
  def entity_shadow_rect(entity, x, y, tile, now)
    kind = entity['kind']
    if kind == 'tree'
      [x - tile * 0.2, y - tile * 0.65, tile * 1.4, tile * 1.7]
    elsif kind == 'player'
      phase = @movement_animation && (now - @movement_animation.fetch(:started_at)) / @movement_animation.fetch(:duration)
      bob = phase ? Math.sin(Math::PI * phase.clamp(0, 1)) * tile * 0.04 : 0
      if player_sprite(now) == 'player_dead'
        [x - tile * 0.18, y + tile * 0.12, tile * 1.36, tile * 0.85]
      else
        [x - tile * 0.05, y - tile * 0.36 - bob, tile * 1.1, tile * 1.35]
      end
    else
      [x - tile * 0.1, y - tile * 0.05, tile * 1.2, tile * 1.05]
    end
  end

  # Спрайты, которыми нарисована сущность: по их альфе строится тень.
  def entity_shadow_sprites(entity, time, now)
    kind = entity['kind']
    case kind
    when 'tree'
      shadow_tree_sprites(entity, time)
    when 'player'
      [player_sprite(now)]
    when 'hostile_death'
      [entity.fetch('sprite')]
    else
      return [mob_sprite(entity, now)] if moving_mob?(entity)
      return [] unless SPRITE_PATHS.key?(kind)

      [kind]
    end
  end

  # Крона + ствол: дерево рисуется теми же слоями, что и в gpu_draw_seasonal_tree.
  def shadow_tree_sprites(entity, time)
    sprites = ['tree_bare']
    if time
      climate = climate_at(time)
      layers = [['tree', (1 - climate[:autumn]) * climate[:leaves]],
                ["tree_autumn_#{entity.fetch('autumn_color')}", climate[:autumn] * climate[:leaves]],
                ['tree_spring', climate[:buds] * climate[:leaves] * 0.45]]
      sprite, strength = layers.max_by { |_name, value| value }
      sprites << sprite if sprite && strength >= MIN_FOLIAGE_OPACITY
    else
      sprites << 'tree'
    end
    sprites
  end

  # Геометрия тени-силуэта для спрайта: низ остаётся на основании объекта,
  # верх сплющивается и сдвигается вдоль направления тени.
  # Возвращает [top_y, flat_height, shear_x, shear_y, bbox].
  def silhouette_shadow_geometry(sx, sy, sw, sh, sun)
    base_y = sy + sh
    flat_height = sh * SHADOW_FLATTEN
    top_y = base_y - flat_height
    shear_x = sun[:shadow_dx] * sh * SHADOW_SHEAR * sun[:length]
    shear_y = sun[:shadow_dy] * sh * SHADOW_SHEAR * sun[:length]
    left = [sx, sx + shear_x].min
    right = [sx + sw, sx + sw + shear_x].max
    top = [top_y, top_y + shear_y].min
    bottom = base_y + [0.0, shear_y].max
    [top_y, flat_height, shear_x, shear_y, [left, top, right, bottom]]
  end

  # Тень сущности целиком: геометрия считается по самому спрайту, поэтому
  # деревья, мобы, игрок и предметы отбрасывают тень своей формы.
  def draw_entity_shadow(gpu, list, entity, x, y, tile, now, time = nil)
    sun = @sun_shadow
    return false unless sun

    rect = entity_shadow_rect(entity, x, y, tile, now)
    return false unless rect

    sprites = entity_shadow_sprites(entity, time, now)
    return draw_sprite_shadow(gpu, list, *rect, sun) if sprites.empty?

    top_y, flat_height, shear_x, shear_y, _box = silhouette_shadow_geometry(*rect, sun)
    drawn = false
    sprites.each do |sprite|
      drawn = true if emit_silhouette_shadow(gpu, list, sprite, rect, top_y, flat_height, shear_x, shear_y, sun)
    end
    drawn
  end

  # Тень предмета, лежащего на земле: тот же силуэт его спрайта, что и у
  # остальных объектов (раньше у дропов была только тёмная точка).
  def draw_drop_shadow(gpu, list, drop, tile, map_x, map_y, sun = @sun_shadow)
    return false unless sun

    item = InventoryLayout::ITEMS.find { |name| drop.fetch('items').fetch(name).positive? }
    return false unless item && SPRITE_PATHS.key?(item)

    x = map_x + drop.fetch('x') * tile
    y = map_y + drop.fetch('y') * tile
    rect = [x + tile * 0.25, y + tile * 0.42, tile * 0.5, tile * 0.5]
    top_y, flat_height, shear_x, shear_y, _box = silhouette_shadow_geometry(*rect, sun)
    emit_silhouette_shadow(gpu, list, item, rect, top_y, flat_height, shear_x, shear_y, sun)
  end

  # Один слой тени: тот же спрайт, но плоского тёмного цвета — в шейдере
  # берётся только альфа текстуры (признак силуэта) и сдвиг верха.
  def emit_silhouette_shadow(gpu, list, sprite, rect, top_y, flat_height, shear_x, shear_y, sun)
    sx, _sy, sw, _sh = rect
    alpha = sun[:alpha]
    if gpu
      uv = @gpu_uvs && @gpu_uvs[sprite]
      return false unless uv

      color = gpu_rgba(SHADOW_COLOR, alpha)
      list.push(sx.to_f, top_y.to_f, sw.to_f, flat_height.to_f,
                uv[0], uv[1], uv[2], uv[3],
                color[0], color[1], color[2], color[3],
                0.0, shear_x.to_f, shear_y.to_f, 1.0)
      return true
    end
    if Platform.native_cairo? && @draw_context
      @game_sprites ||= {}
      @game_sprites[sprite] ||= GroundTexture.new(SPRITE_PATHS.fetch(sprite))
      @game_sprites.fetch(sprite).draw_shadow(@draw_context, sx, rect[1], sw, rect[3],
                                             color: SHADOW_COLOR, opacity: alpha,
                                             flatten: SHADOW_FLATTEN,
                                             shear_x: shear_x, shear_y: shear_y)
      return true
    end
    # Glimmer/LibUI: пиксели спрайта во время рисования недоступны, поэтому
    # берём заранее подготовленный PNG-силуэт (та же форма, цвет тени) и
    # сдвигаем его по направлению тени. Нет ChunkyPNG — остаётся эллипс.
    if (shadow_file = shadow_sprite_file(sprite))
      image(shadow_file,
            x: (sx + shear_x * 0.5).round,
            y: (top_y + shear_y * 0.5).round,
            width: [sw.round, 1].max,
            height: [flat_height.round, 1].max)
      return true
    end
    draw_disk(sx + sw * 0.5, rect[1] + rect[3], sw * 0.15, SHADOW_COLOR, alpha)
    true
  end

  def shadow_sprite_cache_dir
    @shadow_sprite_cache_dir ||= File.join(Platform.app_cache_dir, 'shadow-sprites')
  end

  # PNG-силуэт спрайта для Glimmer/LibUI: альфа исходного спрайта, сплющенная
  # по вертикали (SHADOW_FLATTEN) и залитая цветом тени. Кэшируется на диске.
  def shadow_sprite_file(sprite, source_path = SPRITE_PATHS[sprite])
    return nil unless source_path && File.file?(source_path) && defined?(ChunkyPNG)

    path = File.join(shadow_sprite_cache_dir, "#{sprite}.png")
    return path if File.file?(path) && File.mtime(path) >= File.mtime(source_path)

    FileUtils.mkdir_p(shadow_sprite_cache_dir)
    source = ChunkyPNG::Image.from_file(source_path)
    height = [(source.height * SHADOW_FLATTEN).round, 1].max
    shadow = ChunkyPNG::Image.new(source.width, height, ChunkyPNG::Color::TRANSPARENT)
    height.times do |y|
      source_y = ((y + 0.5) * source.height / height).floor.clamp(0, source.height - 1)
      source.width.times do |x|
        alpha = ChunkyPNG::Color.a(source[x, source_y])
        next if alpha.zero?

        shadow[x, y] = ChunkyPNG::Color.rgba(SHADOW_COLOR[0], SHADOW_COLOR[1], SHADOW_COLOR[2],
                                            (alpha * SHADOW_SPRITE_OPACITY).round)
      end
    end
    temp = "#{path}.#{Process.pid}.tmp"
    shadow.save(temp)
    File.rename(temp, path)
    path
  rescue StandardError
    nil
  end

  # Тень от объекта: эллипс у основания спрайта, смещённый и вытянутый по
  # направлению от Солнца. Этот вариант — резервный (объекты без спрайта и
  # путь без доступа к пикселям); основной путь — draw_entity_shadow с
  # тенью-силуэтом.
  def draw_sprite_shadow(gpu, list, sx, sy, sw, sh, sun = @sun_shadow)
    return unless sun

    base_x = sx + sw * 0.5
    base_y = sy + sh * 0.86
    offset = sh * (0.04 + 0.22 * sun[:length])
    cx = base_x + sun[:shadow_dx] * offset
    cy = base_y + sun[:shadow_dy] * offset
    rx = sw * 0.30 * (0.85 + 0.55 * sun[:length])
    ry = sw * 0.15
    angle = Math.atan2(sun[:shadow_dy], sun[:shadow_dx])
    alpha = sun[:alpha]

    if gpu
      gpu_emit_shadow(list, cx, cy, rx, ry, angle, alpha)
    elsif Platform.native_cairo? && @draw_context
      CairoDraw.ellipse(@draw_context, cx, cy, rx, ry, angle, rgb(SHADOW_COLOR, alpha))
    elsif !Platform.native_cairo?
      draw_disk(cx, cy, ry, SHADOW_COLOR, alpha)
    end
    true
  end

  def gpu_emit_shadow(list, center_x, center_y, rx, ry, rotation, alpha)
    uv = @gpu_uvs && @gpu_uvs['__disk']
    return unless uv

    color = gpu_rgba(SHADOW_COLOR, alpha)
    list.push((center_x - rx).to_f, (center_y - ry).to_f, (rx * 2).to_f, (ry * 2).to_f,
              uv[0], uv[1], uv[2], uv[3],
              color[0], color[1], color[2], color[3], rotation.to_f, 0.0, 0.0, 0.0)
  end

  def climate_at(time, seed = 0)
    @climate_cache ||= {}
    key = [time[:season], time[:season_fraction], time[:absolute_day], seed]
    cached = @climate_cache[key]
    return cached if cached

    @climate_cache.shift while @climate_cache.length >= 32
    @climate_cache[key] = Climate.at(time, seed)
  end

  def cached_for_state(state, key)
    @state_cache ||= {}
    entry = @state_cache[state.object_id]
    unless entry && entry[0].equal?(state)
      @state_cache.shift while @state_cache.length >= 4
      entry = [state, {}]
      @state_cache[state.object_id] = entry
    end
    entry[1][key] ||= yield
  end

  # Статический слой кадра (сезонные тона, листва, вода, лёд) зависит только от
  # состояния мира и вьюпорта, поэтому кэшируется между кадрами.
  def gpu_static_layer(state, time, min_row, max_row, min_column, max_column, map_x, map_y, tile)
    viewport = [@width, @height, map_x, map_y, tile]
    cache = @gpu_static_cache
    if cache && cache[0].equal?(state) && cache[1] == viewport
      return [cache[2], cache[3]]
    end

    list = []
    climate = time ? climate_at(time, state.fetch('seed')) : nil
    if time
      snow, autumn, drought, bloom = SeasonPalette.for(time)
      gpu_emit_rect(list, 0, 0, @width, @height, [171, 126, 48], drought * 0.42 + autumn * 0.2) if drought + autumn > 0
      gpu_emit_rect(list, 0, 0, @width, @height, [115, 200, 104], bloom * 0.09) if bloom.positive?
      draw_seasonal_ground_gpu(list, min_row..max_row, min_column..max_column, map_x, map_y, tile, time,
                               climate.fetch(:ground_leaves))
    end
    ice = climate ? climate.fetch(:ice) : 0
    shoreline = state.fetch('shoreline', [])
    shore_cells = cached_for_state(state, :shore_cells) do
      shoreline.to_h { |wx, wy, _, _| [[wx, wy], true] }
    end
    water_shapes = Hash.new { |hash, kind| hash[kind] = [] }
    state.fetch('water', []).each do |wx, wy, kind|
      next if wx < min_column || wx > max_column || wy < min_row || wy > max_row
      next if shore_cells[[wx, wy]]

      water_shapes[kind] << [map_x + wx * tile, map_y + wy * tile, tile + 1, tile + 1]
    end
    shoreline.each do |wx, wy, kind, mask|
      next if kind.zero? || wx < min_column || wx > max_column || wy < min_row || wy > max_row

      16.times do |index|
        next if (mask & (1 << index)).zero?

        water_shapes[kind] << [map_x + (wx + index % 4 / 4.0) * tile,
                               map_y + (wy + index / 4 / 4.0) * tile,
                               tile / 4.0 + 0.5, tile / 4.0 + 0.5]
      end
    end
    water_colors = { 1 => [57, 141, 159], 2 => [36, 104, 151], 3 => [23, 71, 126] }
    water_shapes.each do |kind, shapes|
      color = gpu_rgba(water_colors.fetch(kind))
      shapes.each { |sx, sy, sw, sh| gpu_emit_quad(list, sx, sy, sw, sh, color) }
    end
    if ice.positive? && !water_shapes.empty?
      color = gpu_rgba([190, 225, 238], ice * 0.85)
      water_shapes.each_value do |shapes|
        shapes.each { |sx, sy, sw, sh| gpu_emit_quad(list, sx, sy, sw, sh, color) }
      end
    end
    count = list.length / GPU_INSTANCE_FLOATS
    packed = list.pack('f*')
    @gpu_static_cache = [state, viewport, count, packed]
    [count, packed]
  end

  def gpu_renderer_ready?
    return false if @gpu_failed || !@draw_context || !Platform.native_cairo?
    return false unless SurviveEngine.respond_to?(:renderer_available?) && SurviveEngine.renderer_available?

    # Кадр рендерится сразу в физических пикселях, без растягивания в Cairo.
    width = @pixel_width || @width
    height = @pixel_height || @height
    if @gpu_width != width || @gpu_height != height
      if @gpu_uvs
        return false unless SurviveEngine.renderer_resize(width, height)
      else
        sprites = SPRITE_PATHS.flat_map { |name, path| [name, path] }
        return false unless SurviveEngine.renderer_init(width, height, GROUND_TEXTURE_PATH, sprites)
      end
      @gpu_uvs = JSON.parse(SurviveEngine.renderer_atlas_uvs)
      SurviveEngine.renderer_set_ui_scale(UiScale.factor) if SurviveEngine.respond_to?(:renderer_set_ui_scale)
      @gpu_width = width
      @gpu_height = height
      # После (пере)создания рендерера uniform ночи и эффекта нужно отправить заново.
      @gpu_night_key = nil
      @gpu_vignette_key = nil
    end
    true
  rescue StandardError => error
    warn "Vulkan renderer disabled: #{error.message}"
    @gpu_failed = true
    false
  end

  def gpu_rgba(shade, alpha = 1.0)
    color = rgb(shade, alpha)
    [color[:r] / 255.0, color[:g] / 255.0, color[:b] / 255.0, alpha.to_f]
  end

  def gpu_emit_quad(list, x, y, width, height, color)
    list.push(x.to_f, y.to_f, width.to_f, height.to_f, 0.0, 0.0, 0.0, 0.0,
              color[0], color[1], color[2], color[3], 0.0, 0.0, 0.0, 0.0)
  end

  def gpu_emit_rect(list, x, y, width, height, shade, alpha = 1.0)
    gpu_emit_quad(list, x, y, width, height, gpu_rgba(shade, alpha))
  end

  def gpu_emit_sprite(list, sprite, x, y, width, height, opacity = 1.0, rotation = 0.0)
    uv = @gpu_uvs && @gpu_uvs[sprite]
    return unless uv

    list.push(x.to_f, y.to_f, width.to_f, height.to_f,
              uv[0], uv[1], uv[2], uv[3],
              1.0, 1.0, 1.0, opacity.to_f, rotation.to_f, 0.0, 0.0, 0.0)
  end

  def gpu_emit_disk(list, center_x, center_y, radius, shade, alpha = 1.0)
    uv = @gpu_uvs && @gpu_uvs['__disk']
    return unless uv

    color = gpu_rgba(shade, alpha)
    list.push((center_x - radius).to_f, (center_y - radius).to_f, (radius * 2).to_f, (radius * 2).to_f,
              uv[0], uv[1], uv[2], uv[3],
              color[0], color[1], color[2], color[3], 0.0, 0.0, 0.0, 0.0)
  end

  def gpu_blit(ground_instances, dynamic_instances, static_count = 0, static_packed = ''.b)
    dynamic_count = dynamic_instances.length / GPU_INSTANCE_FLOATS
    ground_count = ground_instances.length / GPU_INSTANCE_FLOATS
    scene = [ground_count, static_count + dynamic_count].pack('V2') +
            scale_instances(ground_instances.pack('f*') + static_packed + dynamic_instances.pack('f*'))
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    if SurviveEngine.respond_to?(:renderer_frame_ptr)
      address = SurviveEngine.renderer_frame_ptr(scene)
      return false unless address

      paint_device_pixels { CairoDraw.paint_rgba_ptr(@draw_context, address, @gpu_width, @gpu_height) }
    else
      frame = SurviveEngine.renderer_frame(scene)
      return false unless frame

      paint_device_pixels { CairoDraw.paint_rgba(@draw_context, frame, @gpu_width, @gpu_height) }
    end
    record_gpu_render(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started,
                      ground_count + static_count + dynamic_count)
    true
  rescue StandardError => error
    warn "Vulkan renderer error: #{error.message}"
    @gpu_failed = true
    false
  end

  # Переводит пиксельные поля инстансов в физические пиксели: прямоугольник
  # (поля 0..3) и сдвиг тени (13, 14). UV, цвет и поворот не меняются.
  def scale_instances(packed)
    scale = UiScale.factor
    return packed if scale == 1.0 || packed.empty?

    if NumoSupport.enabled?
      matrix = Numo::SFloat.from_binary(packed).reshape(true, GPU_INSTANCE_FLOATS)
      matrix[true, 0..3] = matrix[true, 0..3] * scale
      matrix[true, 13..14] = matrix[true, 13..14] * scale
      return matrix.to_binary
    end
    values = packed.unpack('f*')
    (0...values.length).step(GPU_INSTANCE_FLOATS) do |start|
      [0, 1, 2, 3, 13, 14].each { |field| values[start + field] *= scale }
    end
    values.pack('f*')
  end

  # Готовый кадр рендерера уже в физических пикселях: выводим его 1:1.
  def paint_device_pixels
    scale = UiScale.factor
    return yield if scale == 1.0

    cairo_context = CairoDraw.context_pointer(@draw_context)
    CairoDraw.cairo.cairo_save(cairo_context)
    begin
      CairoDraw.cairo.cairo_scale(cairo_context, 1.0 / scale, 1.0 / scale)
      yield
    ensure
      CairoDraw.cairo.cairo_restore(cairo_context)
    end
  end

  # Сглаженная оценка стоимости кадра целиком (мс) для отображения FPS рендера.
  def record_frame_cost(seconds)
    ms = seconds * 1000.0
    @frame_cost_ms = @frame_cost_ms ? (@frame_cost_ms * 0.9 + ms * 0.1) : ms
    @frame_cost_ms
  end

  # Сглаженная стоимость GPU-этапа (рендер текстур/чанков + блит в Cairo).
  def record_gpu_render(seconds, quad_count)
    ms = seconds * 1000.0
    @gpu_render_ms = @gpu_render_ms ? (@gpu_render_ms * 0.85 + ms * 0.15) : ms
    @gpu_render_quads = quad_count
    @gpu_render_ms
  end

  # Стоимость прежнего CPU/Cairo-пути для того же количества квадов (мс).
  # Измеряется один раз на сочетание (размер окна, число квадов) через offscreen
  # Cairo-поверхность и затем переиспользуется.
  def cairo_render_baseline_ms(quad_count)
    bucket = [((quad_count / 100.0).ceil * 100), 100].max
    key = [@width, @height, bucket]
    return @cairo_baseline_ms if @cairo_baseline_key == key && @cairo_baseline_ms

    @cairo_baseline_ground ||= GroundTexture.new(GROUND_TEXTURE_PATH)
    @cairo_baseline_sprite ||= GroundTexture.new(SPRITE_PATHS.fetch('tree'))
    sample = 0.0
    2.times do
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      CairoDraw.with_offscreen_surface(@width, @height) do |ui_context|
        @cairo_baseline_ground.draw(ui_context, 0.0, 0.0, 35.0)
        bucket.times do |index|
          @cairo_baseline_sprite.draw_object(ui_context, (index % 20) * 60.0, (index / 20) * 60.0, 60.0, 70.0)
        end
      end
      sample = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000.0
    end
    @cairo_baseline_key = key
    @cairo_baseline_ms = sample
  rescue StandardError => error
    warn "Frame baseline measurement failed: #{error.message}"
    @cairo_baseline_ms = nil
    nil
  end

  # Строка HUD: фактический FPS (частота перерисовок), стоимость кадра и
  # прирост FPS рендера текстур/чанков относительно прежнего CPU/Cairo пути.
  # Единый показатель FPS в левом верхнем углу экрана: одно число — реальная
  # частота кадров рендера, без разбивки по GPU/CPU/кадру.
  def fps_label
    actual = @current_fps || SurviveEngine.frame_rate
    format('FPS: %.0f', actual)
  end

  def draw_seasonal_ground_gpu(list, rows, columns, map_x, map_y, tile, time, fallen)
    return unless fallen.positive?

    rows.each do |row|
      columns.each do |column|
        next unless ((column * 73 + row * 127) & 15) < (fallen * 8).ceil

        hash = (column * 73_856_093 ^ row * 19_349_663) & 0x7fffffff
        sprite = time[:month] == 'Декабрь' ? 'leaf_brown' : LEAF_SPRITES[hash % LEAF_SPRITES.length]
        x = map_x + (column + 0.1 + (hash % 47) / 100.0) * tile
        y = map_y + (row + 0.48 + ((hash / 47) % 31) / 100.0) * tile
        gpu_emit_sprite(list, sprite, x, y, tile * 0.17, tile * 0.12, fallen, 0.0)
      end
    end
  end

  def gpu_draw_seasonal_tree(list, x, y, tile, time, autumn_color)
    climate = climate_at(time)
    gpu_emit_sprite(list, 'tree_bare', x - tile * 0.2, y - tile * 0.65, tile * 1.4, tile * 1.7)
    [['tree', (1 - climate[:autumn]) * climate[:leaves]],
     ["tree_autumn_#{autumn_color}", climate[:autumn] * climate[:leaves]],
     ['tree_spring', climate[:buds] * climate[:leaves] * 0.45]].each do |sprite, strength|
      next unless strength >= MIN_FOLIAGE_OPACITY

      gpu_emit_sprite(list, sprite, x - tile * 0.2, y - tile * 0.65, tile * 1.4, tile * 1.7,
                      strength.clamp(0.0, 1.0))
    end
    return unless climate[:buds].positive?

    [[0.35, -0.15], [0.55, -0.4], [0.72, -0.12]].each do |dx, dy|
      gpu_emit_disk(list, x + tile * dx, y + tile * dy, tile * 0.035, [149, 193, 85], climate[:buds])
    end
  end

  def cull_occluded_objects(entities, drops, tile, map_x, map_y, time, now)
    geometry = []
    paths = []
    drops = drops.select { |drop| InventoryLayout::ITEMS.any? { |name| drop.fetch('items').fetch(name).positive? } }
    entities.each do |visual_y, entity, visual_x|
      x = map_x + visual_x * tile
      y = map_y + visual_y * tile
      kind = entity.fetch('kind')
      if kind == 'tree'
        sprite = time ? 'tree_bare' : 'tree'
        rect = [x - tile * 0.2, y - tile * 0.65, tile * 1.4, tile * 1.7]
        single = time ? 0 : 1
      elsif kind == 'player'
        sprite = player_sprite(now)
        phase = @movement_animation && (now - @movement_animation.fetch(:started_at)) / @movement_animation.fetch(:duration)
        bob = phase ? Math.sin(Math::PI * phase.clamp(0, 1)) * tile * 0.04 : 0
        rect = if sprite == 'player_dead'
                 [x - tile * 0.18, y + tile * 0.12, tile * 1.36, tile * 0.85]
               else
                 [x - tile * 0.05, y - tile * 0.36 - bob, tile * 1.1, tile * 1.35]
               end
        single = 0
      else
        sprite = if moving_mob?(entity)
                   mob_sprite(entity, now)
                 elsif kind == 'hostile_death'
                   entity.fetch('sprite')
                 else
                   kind
                 end
        rect = [x - tile * 0.1, y - tile * 0.05, tile * 1.2, tile * 1.05]
        single = %w[campfire campfire_lit].include?(kind) && !entity['cooking'].nil? ? 0 : 1
      end
      target = if kind == 'player'
                 [x - tile * 0.2, y - tile * 0.41, tile * 1.4, tile * 1.46]
               elsif single.zero? && %w[campfire campfire_lit].include?(kind)
                 [x - tile * 0.1, y - tile * 0.1, tile * 1.2, tile * 1.1]
               else
                 rect
               end
      geometry.concat(target).concat(rect).concat([single, kind == 'player' ? 1 : 0])
      paths << SPRITE_PATHS.fetch(sprite)
    end
    drops.each do |drop|
      x = map_x + drop.fetch('x') * tile
      y = map_y + drop.fetch('y') * tile
      item = InventoryLayout::ITEMS.find { |name| drop.fetch('items').fetch(name).positive? }
      geometry.concat([x + tile * 0.25, y + tile * 0.42, tile * 0.5, tile * 0.52])
              .concat([x + tile * 0.25, y + tile * 0.42, tile * 0.5, tile * 0.5]).concat([0, 0])
      paths << SPRITE_PATHS.fetch(item)
    end
    visible_entities = []
    visible_drops = []
    SurviveEngine.unoccluded_indices(@width, @height, geometry, paths).each do |index|
      if index < entities.length
        visible_entities << entities[index]
      else
        visible_drops << drops[index - entities.length]
      end
    end
    [visible_entities, visible_drops]
  end

  def draw_seasonal_ground(rows, columns, map_x, map_y, tile, time, fallen)
    return unless fallen.positive?

    rows.each do |row|
      columns.each do |column|
        next unless ((column * 73 + row * 127) & 15) < (fallen * 8).ceil

        hash = (column * 73_856_093 ^ row * 19_349_663) & 0x7fffffff
        sprite = time[:month] == 'Декабрь' ? 'leaf_brown' : LEAF_SPRITES[hash % LEAF_SPRITES.length]
        x = map_x + (column + 0.1 + (hash % 47) / 100.0) * tile
        y = map_y + (row + 0.48 + ((hash / 47) % 31) / 100.0) * tile
        draw_leaf_sprite(sprite, x, y, tile * 0.17, tile * 0.12, fallen, 0.0)
      end
    end
  end

  def clock_data(state)
    return unless state.key?('world_seconds') && @game_session.respond_to?(:clock)

    seconds = if @sleep && @sleep[:display_seconds]
                @sleep[:display_seconds].round
              else
                state.fetch('world_seconds')
              end
    @game_session.clock.at(seconds)
  end

  # Снежный слой — отдельная геометрическая модель поверх земли: плитки
  # разной толщины с кромкой, бликом и сугробами, плюс продавленные следы
  # игрока и мобов. В декабре покрова нет, в январе–феврале он плотный,
  # в марте–апреле тает пятнами, в мае исчезает.
  SNOW_TONES = [[240, 247, 252], [242, 248, 253], [238, 245, 250]].freeze
  SNOW_EDGE_SHADE = [166, 192, 216].freeze
  SNOW_HIGHLIGHT = [255, 255, 255].freeze
  SNOW_MOUND = [248, 252, 255].freeze
  SNOW_FOOTPRINT = [58, 84, 112].freeze
  SNOW_MIN_VISIBLE_DEPTH = 0.03
  SNOW_TRACK_LIFETIME = 180
  # Коды направлений из движка (rust_engine/src/game/weather.rs): 0 right, 1 left, 2 down, 3 up,
  # далее диагонали 4 down_right, 5 down_left, 6 up_right, 7 up_left.
  SNOW_DIRECTION_VECTORS = [[1.0, 0.0], [-1.0, 0.0], [0.0, 1.0], [0.0, -1.0],
                            [1.0, 1.0], [-1.0, 1.0], [1.0, -1.0], [-1.0, -1.0]].freeze
  SNOW_DIRECTIONS = {
    'left' => [-1.0, 0.0], 'right' => [1.0, 0.0],
    'up' => [0.0, -1.0], 'down' => [0.0, 1.0],
    'up_left' => [-1.0, -1.0], 'up_right' => [1.0, -1.0],
    'down_left' => [-1.0, 1.0], 'down_right' => [1.0, 1.0]
  }.freeze

  def snow_layer_depth(state, time)
    snow = state['snow']
    depth = snow.is_a?(Hash) ? snow['depth'] : nil
    # Без снегопада снега нет: рисуем только реально накопленную движком глубину.
    depth = depth.is_a?(Numeric) ? depth.to_f : 0.0
    depth.clamp(0.0, 1.0)
  end

  # Следы снега хранятся отдельным полем состояния (как дропы), чтобы
  # SubchunkStorage резал их по чанкам; поддерживаем и старое вложение.
  def snow_tracks_for(state)
    tracks = state['snow_tracks']
    if !tracks.is_a?(Array) && state['snow'].is_a?(Hash)
      tracks = state['snow']['tracks']
    end
    tracks.is_a?(Array) ? tracks : []
  end

  def snow_tile_noise(x, y, seed)
    hash = ((x * 73_856_093) ^ (y * 19_349_663) ^ (seed.to_i * 83_492_791)) & 0x7fffffff
    hash = (hash ^ (hash >> 13)) & 0x7fffffff
    ((hash >> 4) % 1000) / 1000.0
  end

  # Локальная толщина снега на клетке: 0 — снега нет (проталина), 1 — плотный слой.
  def snow_tile_thickness(x, y, depth, seed)
    return 0.0 if depth <= SNOW_MIN_VISIBLE_DEPTH

    noise = snow_tile_noise(x, y, seed)
    return 0.0 if noise > depth**0.6

    thickness = ((depth - noise) / [depth, 0.001].max) * 0.6 + 0.4 * depth
    thickness.clamp(0.12, 1.0)
  end

  def snow_blocked_cells(state)
    cached_for_state(state, :snow_blocked) do
      blocked = {}
      state.fetch('water', []).each { |wx, wy, _kind| blocked[[wx, wy]] = true }
      state.fetch('shoreline', []).each do |wx, wy, kind, _mask|
        blocked[[wx, wy]] = true unless kind.zero?
      end
      blocked
    end
  end

  def snow_tile_tone(x, y, seed)
    wave = Math.sin(x * 0.47 + y * 0.29 + seed.to_i * 0.013) +
           Math.sin(x * 0.17 - y * 0.53 + seed.to_i * 0.007)
    index = wave > 0.55 ? 1 : (wave < -0.55 ? 2 : 0)
    SNOW_TONES[index]
  end

  # Тяжёлый расчёт слоя снега (тона, шум, сугробы, следы) кэшируется
  # по состоянию и вьюпорту, как статический слой мира.
  def snow_cache_key(state, time, tile, map_x, map_y, min_row, max_row, min_column, max_column)
    tracks = snow_tracks_for(state)
    [@width, @height, map_x, map_y, tile, min_row, max_row, min_column, max_column,
     snow_layer_depth(state, time), tracks.object_id, tracks.length]
  end

  def build_snow_ops(state, time, tile, map_x, map_y, min_row, max_row, min_column, max_column)
    ops = []
    seed = state.fetch('seed', 0)
    depth = snow_layer_depth(state, time)
    blocked = snow_blocked_cells(state)
    if depth > SNOW_MIN_VISIBLE_DEPTH
      (min_row..max_row).each do |row|
        (min_column..max_column).each do |column|
          next if blocked[[column, row]]

          thickness = snow_tile_thickness(column, row, depth, seed)
          next if thickness.zero?

          append_snow_tile_ops(ops, column, row, map_x + column * tile, map_y + row * tile,
                               tile, thickness, seed, depth)
        end
      end
    end
    each_visible_snow_track(state, tile, map_x, map_y, min_row, max_row, min_column, max_column,
                           depth, seed, blocked) do |cx, cy, rx, ry, angle, alpha|
      ops << [:ellipse, cx, cy, rx, ry, angle, alpha]
    end
    ops
  end

  def cached_snow_ops(state, time, tile, map_x, map_y, min_row, max_row, min_column, max_column)
    key = snow_cache_key(state, time, tile, map_x, map_y, min_row, max_row, min_column, max_column)
    cache = @snow_ops_cache
    return cache[2] if cache && cache[0].equal?(state) && cache[1] == key

    ops = build_snow_ops(state, time, tile, map_x, map_y, min_row, max_row, min_column, max_column)
    @snow_ops_cache = [state, key, ops]
    ops
  end

  def draw_snow_model(state, time, tile, map_x, map_y, min_row, max_row, min_column, max_column)
    cached_snow_ops(state, time, tile, map_x, map_y, min_row, max_row, min_column, max_column)
      .each do |op|
      case op.first
      when :rect
        fill_rectangle(*op[1..])
      when :disk
        draw_disk(*op[1..])
      else
        cx, cy, rx, ry, angle, alpha = op[1..]
        if Platform.native_cairo? && @draw_context
          CairoDraw.ellipse(@draw_context, cx, cy, rx, ry, angle, rgb(SNOW_FOOTPRINT, alpha))
        else
          draw_disk(cx, cy, (rx + ry) * 0.5, SNOW_FOOTPRINT, alpha)
        end
      end
    end
  end

  def draw_snow_model_gpu(list, state, time, tile, map_x, map_y, min_row, max_row, min_column, max_column)
    key = snow_cache_key(state, time, tile, map_x, map_y, min_row, max_row, min_column, max_column)
    key << @gpu_uvs&.object_id
    cache = @snow_layer_cache
    layer = if cache && cache[0].equal?(state) && cache[1] == key
              cache[2]
            else
              built = []
              build_snow_layer_gpu(built, state, time, tile, map_x, map_y, min_row, max_row,
                                   min_column, max_column)
              @snow_layer_cache = [state, key, built]
              built
            end
    list.concat(layer)
  end

  def build_snow_layer_gpu(layer, state, time, tile, map_x, map_y, min_row, max_row,
                           min_column, max_column)
    if NumoSupport.enabled?
      return build_snow_layer_gpu_numo(layer, state, time, tile, map_x, map_y, min_row, max_row,
                                       min_column, max_column)
    end

    seed = state.fetch('seed', 0)
    depth = snow_layer_depth(state, time)
    blocked = snow_blocked_cells(state)
    if depth > SNOW_MIN_VISIBLE_DEPTH
      (min_row..max_row).each do |row|
        (min_column..max_column).each do |column|
          next if blocked[[column, row]]

          thickness = snow_tile_thickness(column, row, depth, seed)
          next if thickness.zero?

          emit_snow_tile_gpu(layer, column, row, map_x + column * tile, map_y + row * tile,
                            tile, thickness, seed, depth)
        end
      end
    end
    each_visible_snow_track(state, tile, map_x, map_y, min_row, max_row, min_column, max_column,
                           depth, seed, blocked) do |cx, cy, rx, ry, angle, alpha|
      gpu_emit_colored_ellipse(layer, cx, cy, rx, ry, angle, SNOW_FOOTPRINT, alpha)
    end
  end

  # Векторизованный Numo::NArray вариант слоя снега: те же тона, шум, толщина
  # и сугробы, но расчёт по всей видимой сетке идёт массивами, а не по клеткам.
  def build_snow_layer_gpu_numo(layer, state, time, tile, map_x, map_y, min_row, max_row,
                                min_column, max_column)
    seed = state.fetch('seed', 0)
    depth = snow_layer_depth(state, time)
    blocked = snow_blocked_cells(state)
    build_snow_tiles_numo(layer, depth, seed, tile, map_x, map_y, min_row, max_row,
                          min_column, max_column, blocked)
    add_numo_snow_tracks(layer, state, tile, map_x, map_y, min_row, max_row, min_column, max_column,
                         depth, seed, blocked)
    layer
  end

  # Следы на снегу — часть слоя снега: при ходьбе по снегу вьюпорт меняется
  # каждый кадр, но сами следы — нет, поэтому их геометрия считается один раз
  # на состояние мира (Numo-массивы) и переиспользуется между кадрами.
  def add_numo_snow_tracks(layer, state, tile, map_x, map_y, min_row, max_row, min_column, max_column,
                           depth, seed, _blocked)
    return if depth <= SNOW_MIN_VISIBLE_DEPTH

    uv = @gpu_uvs && @gpu_uvs['__disk']
    return unless uv

    geometry = numo_snow_track_geometry(state, depth, seed, tile)
    return unless geometry

    xs, ys, base_x, base_y, radius_x, radius_y, alpha, rotation = geometry
    visible = xs.ge(min_column) & xs.le(max_column) & ys.ge(min_row) & ys.le(max_row)
    count = visible.cast_to(Numo::Int64).sum
    return if count.zero?

    matrix = Numo::DFloat.zeros(count, GPU_INSTANCE_FLOATS)
    matrix[true, 0] = base_x[visible] + map_x - radius_x[visible]
    matrix[true, 1] = base_y[visible] + map_y - radius_y[visible]
    matrix[true, 2] = radius_x[visible] * 2.0
    matrix[true, 3] = radius_y[visible] * 2.0
    matrix[true, 4] = uv[0]
    matrix[true, 5] = uv[1]
    matrix[true, 6] = uv[2]
    matrix[true, 7] = uv[3]
    matrix[true, 8] = SNOW_FOOTPRINT[0] / 255.0
    matrix[true, 9] = SNOW_FOOTPRINT[1] / 255.0
    matrix[true, 10] = SNOW_FOOTPRINT[2] / 255.0
    matrix[true, 11] = alpha[visible]
    matrix[true, 12] = rotation[visible]
    layer.concat(matrix.to_a.flatten)
  end

  # Кэш геометрии следов по состоянию мира: при ходьбе состояние не меняется
  # между кадрами, пока анимация шага сдвигает только вьюпорт.
  def numo_snow_track_geometry(state, depth, seed, tile)
    tracks = snow_tracks_for(state)
    return nil if tracks.empty?

    key = [state.object_id, tracks.object_id, tracks.length, depth, seed, tile]
    cache = @numo_snow_track_cache
    return cache[1] if cache && cache[0] == key

    geometry = build_numo_snow_track_geometry(state, tracks, depth, seed, tile)
    @numo_snow_track_cache = [key, geometry]
    geometry
  end

  def build_numo_snow_track_geometry(state, tracks, depth, seed, tile)
    blocked = snow_blocked_cells(state)
    current = state.key?('ticks') ? state['ticks'].to_i : state.fetch('world_seconds', 0).to_i
    xs = []
    ys = []
    dir_x = []
    dir_y = []
    offsets = []
    ages = []
    players = []
    tracks.each do |track|
      next unless track.is_a?(Hash)

      x = track['x'].to_i
      y = track['y'].to_i
      next if blocked[[x, y]]

      direction = if track['d'].is_a?(Numeric)
                    SNOW_DIRECTION_VECTORS.fetch(track['d'].to_i, [1.0, 0.0])
                  else
                    SNOW_DIRECTIONS.fetch(track['d'], [1.0, 0.0])
                  end
      xs << x
      ys << y
      dir_x << direction[0]
      dir_y << direction[1]
      offsets << (track['o'].to_i.zero? ? -1.0 : 1.0)
      ages << [current - track.fetch('t', current).to_i, 0].max
      players << if track['k'].is_a?(Numeric)
                   track['k'].to_i.zero?
                 else
                   track['k'] == 'player'
                 end
    end
    return nil if xs.empty?

    x_arr = Numo::Int64.cast(xs)
    y_arr = Numo::Int64.cast(ys)
    noise = numo_snow_noise(x_arr, y_arr, seed)
    local = ((depth - noise) / [depth, 0.001].max) * 0.6 + 0.4 * depth
    local = local.clip(0.12, 1.0)
    local[noise.gt(depth**0.6)] = 0.0
    fade = (1.0 - Numo::Int64.cast(ages).cast_to(Numo::DFloat) / SNOW_TRACK_LIFETIME.to_f).clip(0.0, 1.0)
    alpha = ((0.45 + 0.35 * local) * fade * (0.5 + 0.5 * depth)).clip(0.0, 0.9)
    keep = local.gt(0.08) & fade.gt(0.05) & alpha.gt(0.02)
    count = keep.cast_to(Numo::Int64).sum
    return nil if count.zero?

    dx_raw = Numo::DFloat.cast(dir_x)[keep]
    dy_raw = Numo::DFloat.cast(dir_y)[keep]
    length = Numo::NMath.sqrt(dx_raw * dx_raw + dy_raw * dy_raw)
    length[length.eq(0.0)] = 1.0
    dx = dx_raw / length
    dy = dy_raw / length
    offset = Numo::DFloat.cast(offsets)[keep] * tile * 0.09
    base_x = (x_arr[keep].cast_to(Numo::DFloat) + 0.5) * tile - dy * offset
    base_y = (y_arr[keep].cast_to(Numo::DFloat) + 0.5) * tile + dx * offset
    player_mask = Numo::Bit.cast(players)[keep]
    radius_x = Numo::DFloat.new(count).fill(tile * 0.11)
    radius_x[player_mask] = tile * 0.15
    radius_y = Numo::DFloat.new(count).fill(tile * 0.06)
    radius_y[player_mask] = tile * 0.08
    [x_arr[keep], y_arr[keep], base_x, base_y, radius_x, radius_y, alpha[keep],
     Numo::NMath.atan2(dy, dx)]
  end

  # Векторный аналог snow_tile_noise для Numo::Int64-массивов координат.
  # Произведения берутся по модулю 2^31: результат всё равно маскируется
  # в 31 бит, зато огромные seed мира (u64) не переполняют Int64-литерал Numo.
  def numo_snow_noise(xs, ys, seed)
    seed_term = (seed.to_i & 0x7fffffff) * 83_492_791
    hash = (((xs & 0x7fffffff) * 73_856_093) ^ ((ys & 0x7fffffff) * 19_349_663) ^
            Numo::Int64[seed_term]) & 0x7fffffff
    hash = (hash ^ (hash >> 13)) & 0x7fffffff
    ((hash >> 4) % 1000).cast_to(Numo::DFloat) / 1000.0
  end

  def build_snow_tiles_numo(layer, depth, seed, tile, map_x, map_y, min_row, max_row,
                            min_column, max_column, blocked)
    return unless depth > SNOW_MIN_VISIBLE_DEPTH

    columns = max_column - min_column + 1
    rows = max_row - min_row + 1
    return if columns <= 0 || rows <= 0

    total = columns * rows
    index = Numo::Int64.new(total).seq
    row = min_row + index / columns
    column = min_column + index % columns
    allowed = Numo::Bit.ones(total)
    blocked.each do |key, _|
      bx, by = key
      next unless bx.between?(min_column, max_column) && by.between?(min_row, max_row)

      allowed[(by - min_row) * columns + (bx - min_column)] = 0
    end
    noise = numo_snow_noise(column, row, seed)
    thickness = ((depth - noise) / [depth, 0.001].max) * 0.6 + 0.4 * depth
    thickness = thickness.clip(0.12, 1.0)
    thickness[noise.gt(depth**0.6)] = 0.0
    thickness[allowed.eq(0)] = 0.0
    visible = thickness.gt(0.0)
    xs = column[visible]
    ys = row[visible]
    height = thickness[visible]
    count = xs.size
    return if count.zero?

    x_pixel = map_x + xs.cast_to(Numo::DFloat) * tile
    y_pixel = map_y + ys.cast_to(Numo::DFloat) * tile
    add_numo_snow_rects(layer, x_pixel, y_pixel, xs, ys, count, tile, seed, depth)
    add_numo_snow_mounds(layer, x_pixel, y_pixel, xs, ys, height, tile, seed, depth)
  end

  def add_numo_snow_rects(layer, x_pixel, y_pixel, xs, ys, count, tile, seed, depth)
    xf = xs.cast_to(Numo::DFloat)
    yf = ys.cast_to(Numo::DFloat)
    wave = Numo::NMath.sin(xf * 0.47 + yf * 0.29 + seed.to_i * 0.013) +
           Numo::NMath.sin(xf * 0.17 - yf * 0.53 + seed.to_i * 0.007)
    tone = Numo::Int64.zeros(count)
    tone[wave.gt(0.55)] = 1
    tone[wave.lt(-0.55)] = 2
    alpha = (0.68 + 0.32 * depth).clamp(0.0, 1.0)
    matrix = Numo::DFloat.zeros(count, GPU_INSTANCE_FLOATS)
    matrix[true, 0] = x_pixel
    matrix[true, 1] = y_pixel
    matrix[true, 2] = tile + 1
    matrix[true, 3] = tile + 1
    matrix[true, 8] = Numo::DFloat[SNOW_TONES[0][0], SNOW_TONES[1][0], SNOW_TONES[2][0]][tone] / 255.0
    matrix[true, 9] = Numo::DFloat[SNOW_TONES[0][1], SNOW_TONES[1][1], SNOW_TONES[2][1]][tone] / 255.0
    matrix[true, 10] = Numo::DFloat[SNOW_TONES[0][2], SNOW_TONES[1][2], SNOW_TONES[2][2]][tone] / 255.0
    matrix[true, 11] = alpha
    layer.concat(matrix.to_a.flatten)
  end

  def add_numo_snow_mounds(layer, x_pixel, y_pixel, xs, ys, height, tile, seed, depth)
    uv = @gpu_uvs && @gpu_uvs['__disk']
    return unless uv

    mound = numo_snow_noise(xs, ys, seed ^ 0x1234).lt(0.24 * depth)
    mound_count = mound.cast_to(Numo::Int64).sum
    return unless mound_count.positive?

    x_mound = x_pixel[mound]
    y_mound = y_pixel[mound]
    radius = tile * 0.20 * (0.45 + height[mound] * 0.55)
    center_x = x_mound + tile * (0.32 + 0.36 * numo_snow_noise(xs[mound], ys[mound], seed ^ 0x777))
    center_y = y_mound + tile * (0.40 + 0.30 * numo_snow_noise(xs[mound], ys[mound], seed ^ 0x999))
    alpha = (0.68 + 0.32 * depth).clamp(0.0, 1.0)
    append_numo_disks(layer, center_x + radius * 0.18, center_y + radius * 0.32, radius * 1.05,
                      uv, SNOW_EDGE_SHADE, 0.28 * alpha, mound_count)
    append_numo_disks(layer, center_x, center_y, radius, uv, SNOW_MOUND, 0.60 * alpha, mound_count)
  end

  def append_numo_disks(layer, center_x, center_y, radius, uv, shade, alpha, count)
    matrix = Numo::DFloat.zeros(count, GPU_INSTANCE_FLOATS)
    matrix[true, 0] = center_x - radius
    matrix[true, 1] = center_y - radius
    matrix[true, 2] = radius * 2.0
    matrix[true, 3] = radius * 2.0
    matrix[true, 4] = uv[0]
    matrix[true, 5] = uv[1]
    matrix[true, 6] = uv[2]
    matrix[true, 7] = uv[3]
    matrix[true, 8] = shade[0] / 255.0
    matrix[true, 9] = shade[1] / 255.0
    matrix[true, 10] = shade[2] / 255.0
    matrix[true, 11] = alpha
    layer.concat(matrix.to_a.flatten)
  end

  def append_snow_tile_ops(ops, column, row, x, y, tile, thickness, seed, depth)
    tone = snow_tile_tone(column, row, seed)
    alpha = (0.68 + 0.32 * depth).clamp(0.0, 1.0)
    ops << [:rect, x, y, tile + 1, tile + 1, tone, alpha]
    return unless snow_tile_noise(column, row, seed ^ 0x1234) < 0.24 * depth

    # Сугроб как отдельный элемент модели: мягкая тень и округлый холмик.
    cx = x + tile * (0.32 + 0.36 * snow_tile_noise(column, row, seed ^ 0x777))
    cy = y + tile * (0.40 + 0.30 * snow_tile_noise(column, row, seed ^ 0x999))
    radius = tile * 0.20 * (0.45 + thickness * 0.55)
    ops << [:disk, cx + radius * 0.18, cy + radius * 0.32, radius * 1.05, SNOW_EDGE_SHADE,
            0.28 * alpha]
    ops << [:disk, cx, cy, radius, SNOW_MOUND, 0.60 * alpha]
  end

  def emit_snow_tile_gpu(list, column, row, x, y, tile, thickness, seed, depth)
    tone = snow_tile_tone(column, row, seed)
    alpha = (0.68 + 0.32 * depth).clamp(0.0, 1.0)
    gpu_emit_rect(list, x, y, tile + 1, tile + 1, tone, alpha)
    return unless snow_tile_noise(column, row, seed ^ 0x1234) < 0.24 * depth

    cx = x + tile * (0.32 + 0.36 * snow_tile_noise(column, row, seed ^ 0x777))
    cy = y + tile * (0.40 + 0.30 * snow_tile_noise(column, row, seed ^ 0x999))
    radius = tile * 0.20 * (0.45 + thickness * 0.55)
    gpu_emit_disk(list, cx + radius * 0.18, cy + radius * 0.32, radius * 1.05, SNOW_EDGE_SHADE, 0.28 * alpha)
    gpu_emit_disk(list, cx, cy, radius, SNOW_MOUND, 0.60 * alpha)
  end

  def snow_track_ellipse(track, tile, map_x, map_y)
    x = track.fetch('x')
    y = track.fetch('y')
    direction = if track['d'].is_a?(Numeric)
                  SNOW_DIRECTION_VECTORS.fetch(track['d'].to_i, [1.0, 0.0])
                else
                  SNOW_DIRECTIONS.fetch(track['d'], [1.0, 0.0])
                end
    length = Math.hypot(direction[0], direction[1])
    length = 1.0 if length.zero?
    dx = direction[0] / length
    dy = direction[1] / length
    offset = (track['o'].to_i.zero? ? -1.0 : 1.0) * tile * 0.09
    cx = map_x + (x + 0.5) * tile - dy * offset
    cy = map_y + (y + 0.5) * tile + dx * offset
    player = if track['k'].is_a?(Numeric)
               track['k'].to_i.zero?
             else
               track['k'] == 'player'
             end
    rx = tile * (player ? 0.15 : 0.11)
    ry = tile * (player ? 0.08 : 0.06)
    [cx, cy, rx, ry, Math.atan2(dy, dx)]
  end

  def snow_track_alpha(track, state, local, depth)
    # Движок пишет время следа в игровых тиках; старые сохранения — в секундах.
    current = state.key?('ticks') ? state['ticks'].to_i : state.fetch('world_seconds', 0).to_i
    age = [current - track.fetch('t', current).to_i, 0].max
    fade = (1.0 - age / SNOW_TRACK_LIFETIME.to_f).clamp(0.0, 1.0)
    return 0.0 if fade <= 0.05

    ((0.45 + 0.35 * local) * fade * (0.5 + 0.5 * depth)).clamp(0.0, 0.9)
  end

  def each_visible_snow_track(state, tile, map_x, map_y, min_row, max_row, min_column, max_column,
                              depth, seed, blocked)
    return if depth <= SNOW_MIN_VISIBLE_DEPTH

    tracks = snow_tracks_for(state)
    return if tracks.empty?

    tracks.each do |track|
      next unless track.is_a?(Hash)

      x = track['x'].to_i
      y = track['y'].to_i
      next if x < min_column || x > max_column || y < min_row || y > max_row
      next if blocked[[x, y]]

      local = snow_tile_thickness(x, y, depth, seed)
      next if local <= 0.08

      alpha = snow_track_alpha(track, state, local, depth)
      next if alpha <= 0.02

      yield(*snow_track_ellipse(track, tile, map_x, map_y), alpha)
    end
  end

  def gpu_emit_colored_ellipse(list, center_x, center_y, rx, ry, rotation, shade, alpha)
    uv = @gpu_uvs && @gpu_uvs['__disk']
    return unless uv

    color = gpu_rgba(shade, alpha)
    list.push((center_x - rx).to_f, (center_y - ry).to_f, (rx * 2).to_f, (ry * 2).to_f,
              uv[0], uv[1], uv[2], uv[3], color[0], color[1], color[2], color[3],
              rotation.to_f, 0.0, 0.0, 0.0)
  end

  NIGHT_LEVELS = [0.60, 0.0, 0.45, 0.96, 0.60].freeze
  MAX_GPU_LIGHTS = 8

  # Утро, день, вечер, ночь (+ утро): вечер и утро сумеречные, ночь тёмная.
  def night_darkness(time)
    i = time.fetch(:part_index)
    p = time.fetch(:part_fraction)
    return NIGHT_LEVELS[i] if @smooth_lighting == false

    NIGHT_LEVELS[i] * (1 - p) + NIGHT_LEVELS[i + 1] * p
  end

  def particle_scale_setting
    { 'Минимум' => 0.3, 'Уменьшено' => 0.6, 'Все' => 1.0 }.fetch(@particles, 1.0)
  end

  def particle_area_scale
    ((@width * @height) / 480_000.0).clamp(0.6, 1.8)
  end

  def draw_world_lighting(state, gpu_scene: false)
    time = clock_data(state)
    return unless time

    # В Vulkan-кадре ночное затемнение, свет костров, осадки и листопад уже
    # посчитаны шейдером и инстансами — Cairo здесь ничего не рисует.
    return if gpu_scene

    climate = climate_at(time, state.fetch('seed'))
    darkness = night_darkness(time)
    draw_night_darkness(state, darkness) if darkness.positive?
    phase = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    particle_scale = particle_scale_setting
    draw_weather_particles(climate.fetch(:weather), phase, particle_scale)
    draw_falling_leaves(state, climate, phase, particle_scale) if climate[:falling_leaves].positive?
  end

  # Снег на кроне дерева или куста: несколько белых «шапок», тем заметнее,
  # чем больше снега накопилось (0..1).
  CANOPY_SNOW_CAPS = {
    'tree' => [[0.5, -0.15, 0.36], [0.24, 0.05, 0.27], [0.76, 0.05, 0.27], [0.5, -0.44, 0.25]],
    'bush' => [[0.5, 0.42, 0.32], [0.28, 0.6, 0.24], [0.72, 0.6, 0.24]]
  }.freeze

  def draw_canopy_snow(gpu, list, kind, x, y, tile, amount)
    amount = amount.to_f
    return unless amount > 0.04

    caps = CANOPY_SNOW_CAPS[kind]
    return unless caps

    alpha = (0.25 + 0.65 * amount).clamp(0.0, 0.9)
    scale = 0.55 + 0.45 * amount
    caps.each do |dx, dy, radius|
      cx = x + dx * tile
      cy = y + dy * tile
      r = radius * tile * scale
      if gpu
        gpu_emit_disk(list, cx, cy, r, SNOW_MOUND, alpha)
      else
        draw_disk(cx, cy, r, SNOW_MOUND, alpha)
      end
    end
  end

  # Опавшие листья на земле: свежие окрашены в цвет дерева, через 4 дня
  # становятся жухлыми коричневыми, ещё через 4 дня исчезают (движок чистит).
  FALLEN_LEAF_FRESH_TICKS = 4 * 240
  FALLEN_LEAF_LIFETIME_TICKS = 8 * 240
  FALLEN_LEAF_COLORS = { 'yellow' => 'leaf_yellow', 'orange' => 'leaf_gold', 'red' => 'leaf_red' }.freeze

  def draw_fallen_leaves(gpu, list, state, tile, map_x, map_y, min_row, max_row, min_column, max_column)
    leaves = state['fallen_leaves']
    return if leaves.nil? || leaves.empty?

    ticks = state.fetch('ticks', 0).to_i
    leaves.each do |leaf|
      lx = leaf.fetch('x')
      ly = leaf.fetch('y')
      next if lx < min_column || lx > max_column || ly < min_row || ly > max_row

      age = ticks - leaf.fetch('born', 0).to_i
      next if age.negative? || age >= FALLEN_LEAF_LIFETIME_TICKS

      withered = age >= FALLEN_LEAF_FRESH_TICKS
      sprite = withered ? 'leaf_brown' : FALLEN_LEAF_COLORS.fetch(leaf['color'], 'leaf_gold')
      opacity = if withered
                  [1.0 - (age - (FALLEN_LEAF_LIFETIME_TICKS - 120)) / 120.0, 0.15].max
                else
                  0.95
                end
      width = tile * 0.34
      height = tile * 0.24
      jitter_x = ((lx * 37 + ly * 17) % 41) / 100.0
      jitter_y = ((lx * 13 + ly * 53) % 31) / 100.0
      sx = map_x + (lx + 0.12 + jitter_x * 0.5) * tile
      sy = map_y + (ly + 0.42 + jitter_y * 0.4) * tile
      rotation = (((lx * 37 + ly * 91) % 24) - 12) * 0.11
      if gpu
        gpu_emit_sprite(list, sprite, sx, sy, width, height, opacity, rotation)
      else
        draw_leaf_sprite(sprite, sx, sy, width, height, opacity, rotation)
      end
    end
  end

  # Листопад привязан к деревьям: листья срываются с видимых крон, а не
  # летят по экрану за игроком.
  LEAF_FALL_CYCLE = 2.8

  def falling_leaf_sources(state)
    return [] unless @game_viewport

    tile, map_x, map_y = @game_viewport
    trees = cached_for_state(state, :trees) do
      state.fetch('entities', []).select { |entity| entity['kind'] == 'tree' }
    end
    trees.filter_map do |entity|
      sx = map_x + (entity.fetch('x') + 0.5) * tile
      sy = map_y + (entity.fetch('y') - 0.25) * tile
      next if sx < -tile * 1.5 || sx > @width + tile * 1.5
      next if sy < -tile * 2.5 || sy > @height + tile * 1.5

      [entity, sx, sy]
    end.first(32)
  end

  def falling_leaf_sprites(state, climate, phase, particle_scale)
    sources = falling_leaf_sources(state)
    return [] if sources.empty? || @game_viewport.nil?

    fall = climate[:falling_leaves].to_f.clamp(0.0, 1.0)
    return [] unless fall.positive?

    tile = @game_viewport[0]
    per_tree = [(particle_scale * 2).round, 1].max
    wind = 0.4 + climate.fetch(:wind, 0.5)
    leaves = []
    sources.each_with_index do |(tree, sx, sy), index|
      seed = weather_seed(index, tree.fetch('x') * 7919 + tree.fetch('y') * 104_729)
      per_tree.times do |slot|
        cycle = LEAF_FALL_CYCLE + ((seed >> (slot * 4)) % 9) * 0.18
        offset = ((seed >> (slot * 3 + 1)) % 100) / 100.0
        progress = ((phase / cycle) + offset) % 1.0
        x = sx + Math.sin(progress * Math::PI * 2 + seed % 11) * tile * 0.32 +
            progress * tile * 0.45 * wind
        y = sy + tile * 1.35 * progress
        opacity = fall * [progress * 6.0, (1.0 - progress) * 5.0, 1.0].min.clamp(0.0, 1.0)
        next if opacity <= 0.05

        size = tile * (0.26 + ((seed >> (slot * 2 + 5)) % 5) * 0.03)
        rotation = Math.sin(phase * 2 + index + slot) * 0.9 + progress * 3.0
        sprite = LEAF_SPRITES[(seed + slot) % LEAF_SPRITES.length]
        leaves << [sprite, x - size * 0.5, y - size * 0.5, size, size, opacity, rotation]
      end
    end
    leaves
  end

  def draw_falling_leaves(state, climate, phase, particle_scale)
    falling_leaf_sprites(state, climate, phase, particle_scale).each do |sprite, x, y, width, height, opacity, rotation|
      draw_leaf_sprite(sprite, x, y, width, height, opacity, rotation)
    end
  end

  # Всё ночное освещение, осадки и листопад для Vulkan-кадра: параметры ночи
  # уходят в uniform-блок шейдера, частицы и листья — в инстансы атласа.
  def prepare_gpu_scene_lighting(list, state, time)
    darkness = time ? night_darkness(time) : 0.0
    emit_gpu_night_parameters(state, darkness)
    return unless time

    climate = climate_at(time, state.fetch('seed'))
    phase = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    particle_scale = particle_scale_setting
    gpu_emit_weather_particles(list, climate.fetch(:weather), phase, particle_scale)
    gpu_emit_falling_leaves(list, state, climate, phase, particle_scale) if climate[:falling_leaves].positive?
  end

  # Цвет ночи, сила затемнения и круги света от костров для шейдера.
  def emit_gpu_night_parameters(state, darkness)
    return unless SurviveEngine.respond_to?(:renderer_set_night)

    campfire_lights(state) if darkness.positive?
    packed = darkness.positive? ? @lighting_cache_last : []
    key = [darkness.to_f, packed]
    return if @gpu_night_key == key

    @gpu_night_key = key
    SurviveEngine.renderer_set_night(NIGHT_SHADE[0] / 255.0, NIGHT_SHADE[1] / 255.0,
                                     NIGHT_SHADE[2] / 255.0, darkness.to_f,
                                     packed.map { |value| value * UiScale.factor })
  end

  # При масштабе интерфейса шейдеру нужен renderer_set_ui_scale; со старой
  # сборкой движка рамку рисует draw_climate_vignette.
  def gpu_vignette_supported?
    SurviveEngine.respond_to?(:renderer_set_vignette) &&
      (UiScale.factor == 1.0 || SurviveEngine.respond_to?(:renderer_set_ui_scale))
  end

  # Эффект перегрева/замерзания рисуется шейдером: на GPU уходят только цвет,
  # сила и признак замерзания, и только когда они реально изменились — рамка
  # не создаётся и не перерисовывается каждый кадр.
  def prepare_gpu_vignette(state)
    return unless SurviveEngine.respond_to?(:renderer_set_vignette)

    exposure = state.fetch('climate_exposure', 0)
    creative = state.dig('world_rules', 'game_mode') == 'Творческий'
    if exposure.zero? || creative || !gpu_vignette_supported?
      return if @gpu_vignette_key == :off

      @gpu_vignette_key = :off
      SurviveEngine.renderer_set_vignette(0.0, 0.0, 0.0, 0.0, false)
      return
    end
    time = clock_data(state)
    return unless time

    temperature = Climate.at(time, state.fetch('seed')).fetch(:temperature)
    if @game_session.respond_to?(:player_temperature)
      temperature = @game_session.player_temperature
    end
    frost = temperature.negative?
    color = frost ? [171, 222, 247] : [246, 93, 29]
    alpha = [exposure / 60.0, 0.75].min
    key = [color, alpha, frost]
    return if @gpu_vignette_key == key

    @gpu_vignette_key = key
    SurviveEngine.renderer_set_vignette(color[0] / 255.0, color[1] / 255.0, color[2] / 255.0, alpha, frost)
  end

  def gpu_emit_falling_leaves(list, state, climate, phase, particle_scale)
    falling_leaf_sprites(state, climate, phase, particle_scale).each do |sprite, x, y, width, height, opacity, rotation|
      gpu_emit_sprite(list, sprite, x, y, width, height, opacity, rotation)
    end
  end

  # Плотный снег и дождь: несколько слоёв частиц разного размера, длины,
  # скорости и прозрачности; количество масштабируется от площади окна
  # и настройки «Частицы», чтобы не было одиноких капель и снежинок.
  RAIN_BASE_COUNT = 180
  SNOW_BASE_COUNT = 110
  RAIN_DEPTH_STYLES = [
    { shade: [164, 194, 220], alpha: 0.30, speed: 360.0, wind: 22.0, length: 10.0, width: 1.0 },
    { shade: [176, 204, 231], alpha: 0.45, speed: 520.0, wind: 34.0, length: 16.0, width: 1.3 },
    { shade: [202, 224, 244], alpha: 0.60, speed: 700.0, wind: 48.0, length: 23.0, width: 1.6 }
  ].freeze

  def draw_weather_particles(weather, phase, particle_scale)
    return if weather == :clear

    area_scale = particle_area_scale
    if weather == :rain
      draw_rain_particles(phase, particle_scale, area_scale)
    else
      draw_snow_particles(phase, particle_scale, area_scale)
    end
  end

  # GPU-вариант осадков: те же частицы, но инстансами атласа (диски-снежинки
  # и прямоугольники-капли), без растеризации на CPU.
  def gpu_emit_weather_particles(list, weather, phase, particle_scale)
    return if weather == :clear

    area_scale = particle_area_scale
    if weather == :rain
      rain_depth_rectangles(phase, particle_scale, area_scale).each do |style, rectangles|
        rectangles.each do |x, y, width, height|
          gpu_emit_rect(list, x, y, width, height, style[:shade], style[:alpha])
        end
      end
    else
      buckets, cores = snow_flake_buckets(phase, particle_scale, area_scale)
      buckets.each do |alpha, circles|
        circles.each { |x, y, radius| gpu_emit_disk(list, x, y, radius, [245, 249, 255], alpha) }
      end
      cores.each { |x, y, radius| gpu_emit_disk(list, x, y, radius, [255, 255, 255], 0.9) }
    end
  end

  # Детерминированный псевдослучайный хеш: частицы не мерцают при перерисовке.
  def weather_seed(index, salt)
    value = (((index + 1) * 0x9e3779b1) + salt) & 0x7fffffff
    value ^= value >> 13
    (value * 0x5bd1e995) & 0x7fffffff
  end

  def draw_weather_rectangles(rectangles, shade, alpha)
    return if rectangles.empty?

    if Platform.native_cairo? && @draw_context
      CairoDraw.rectangles(@draw_context, rectangles, rgb(shade, alpha))
    else
      rectangles.each { |x, y, width, height| fill_rectangle(x, y, width, height, shade, alpha) }
    end
  end

  # Капли дождя по слоям глубины: [[стиль, [[x, y, width, height], ...]], ...]
  def rain_depth_rectangles(phase, particle_scale, area_scale)
    count = [(RAIN_BASE_COUNT * particle_scale * area_scale).ceil, 16].max
    wrap_height = @height + 80
    wrap_width = @width + 120
    buckets = Array.new(RAIN_DEPTH_STYLES.length) { [] }
    count.times do |index|
      seed = weather_seed(index, 0x7a11)
      depth = index % RAIN_DEPTH_STYLES.length
      style = RAIN_DEPTH_STYLES[depth]
      speed = style[:speed] * (0.85 + (seed % 31) / 100.0)
      length = style[:length] * (0.75 + ((seed >> 5) % 41) / 100.0)
      width = style[:width] * (0.85 + ((seed >> 11) % 25) / 100.0)
      x = ((((seed >> 3) % wrap_width) + phase * style[:wind]) % wrap_width) - 60
      y = ((((seed >> 9) % wrap_height) + phase * speed) % wrap_height) - 40
      # Ближние капли — диагональные прерывистые струйки из нескольких сегментов.
      segments = depth + 1
      slant = depth.zero? ? 0.0 : 1.5 + depth
      segment_height = length / segments + 0.6
      segments.times do |segment|
        segment_x = x + slant * segment / [segments - 1, 1].max
        buckets[depth] << [segment_x, y + length * segment / segments, width, segment_height]
      end
    end
    buckets.each_with_index.map { |rectangles, depth| [RAIN_DEPTH_STYLES[depth], rectangles] }
  end

  # Снежинки, сгруппированные по прозрачности: [buckets, cores]
  def snow_flake_buckets(phase, particle_scale, area_scale)
    count = [(SNOW_BASE_COUNT * particle_scale * area_scale).ceil, 12].max
    wrap_height = @height + 40
    wrap_width = @width + 40
    # Снежинки группируются по прозрачности и рисуются пакетами одним путём Cairo.
    buckets = Hash.new { |hash, key| hash[key] = [] }
    cores = []
    count.times do |index|
      seed = weather_seed(index, 0x5f10)
      layer = index % 4
      base_x = (seed >> 2) % wrap_width
      speed = 20.0 + layer * 14.0 + ((seed >> 7) % 17)
      drift = 6.0 + layer * 5.0
      sway = 5.0 + layer * 3.0 + ((seed >> 11) % 7)
      radius = 0.9 + layer * 0.45 + ((seed >> 15) % 9) * 0.08
      alpha = (0.55 + ((seed >> 18) % 38) * 0.01).clamp(0.0, 0.95)
      x = ((base_x + phase * drift + Math.sin(phase * (0.7 + layer * 0.25) + index * 1.7) * sway) % wrap_width) - 20
      y = ((((seed >> 4) % wrap_height) + phase * speed) % wrap_height) - 20
      buckets[(alpha * 10).round / 10.0] << [x, y, radius]
      # У крупных ближних снежинок — светлое ядро для объёма.
      cores << [x - radius * 0.25, y - radius * 0.25, radius * 0.45] if layer == 3
    end
    [buckets, cores]
  end

  def draw_rain_particles(phase, particle_scale, area_scale)
    rain_depth_rectangles(phase, particle_scale, area_scale).each do |style, rectangles|
      draw_weather_rectangles(rectangles, style[:shade], style[:alpha])
    end
  end

  def draw_snow_particles(phase, particle_scale, area_scale)
    buckets, cores = snow_flake_buckets(phase, particle_scale, area_scale)
    buckets.each do |alpha, circles|
      draw_weather_circles(circles, [245, 249, 255], alpha)
    end
    draw_weather_circles(cores, [255, 255, 255], 0.9)
  end

  def draw_weather_circles(circles, shade, alpha)
    return if circles.empty?

    if Platform.native_cairo? && @draw_context
      CairoDraw.circles(@draw_context, circles, rgb(shade, alpha))
    else
      circles.each { |x, y, radius| draw_disk(x, y, radius, shade, alpha) }
    end
  end

  # Ночное затемнение: у горящих костров темнота растворяется полностью
  # (радиус яркости), и с расстоянием плавно возвращается ночь.
  def draw_night_darkness(state, darkness)
    lights = campfire_lights(state)
    if lights.empty?
      fill_rectangle(0, 0, @width, @height, NIGHT_SHADE, darkness)
    elsif Platform.native_cairo? && @draw_context && CairoDraw.respond_to?(:darkness_with_lights)
      CairoDraw.darkness_with_lights(@draw_context, @width, @height, NIGHT_SHADE, darkness, lights)
    else
      draw_fallback_darkness_lights(lights, darkness)
    end
  end

  # Центры и радиусы освещения: свет стабильный (без мерцания), а результат
  # кэшируется по состоянию/вьюпорту/факелу — каждый кадр свет не пересоздаётся.
  def campfire_lights(state)
    return [] unless @game_viewport

    torch = torch_light_active?
    cache = @lighting_cache
    if cache && cache[0].equal?(state) && cache[1] == @game_viewport &&
       cache[2] == torch && cache[3] == @width && cache[4] == @height
      @lighting_cache_last = cache[5]
      return cache[6]
    end
    lights = build_campfire_lights(state, torch)
    @lighting_cache = [state, @game_viewport.dup, torch, @width, @height,
                       lights.first(MAX_GPU_LIGHTS).flatten.freeze, lights]
    @lighting_cache_last = @lighting_cache[5]
    lights
  end

  def build_campfire_lights(state, torch)
    tile, map_x, map_y = @game_viewport
    lights = []
    # Факел в руке игрока — подвижный источник света с постоянным радиусом.
    if torch
      cx = map_x + (state.fetch('x', 0) + 0.5) * tile
      cy = map_y + (state.fetch('y', 0) + 0.5) * tile
      radius = tile * TORCH_LIGHT_RADIUS
      lights << [cx, cy, radius] if cx + radius >= 0 && cy + radius >= 0 && cx - radius <= @width && cy - radius <= @height
    end
    state.fetch('fires', []).each do |fire|
      next unless fire['lit']

      cx = map_x + (fire.fetch('x') + 0.5) * tile
      cy = map_y + (fire.fetch('y') + 0.5) * tile
      radius = tile * CAMPFIRE_LIGHT_RADIUS
      next if cx + radius < 0 || cy + radius < 0 || cx - radius > @width || cy - radius > @height

      lights << [cx, cy, radius]
    end
    lights
  end

  def torch_light_active?
    @game_session.respond_to?(:holding_torch?) && @game_session.holding_torch?
  end

  # Платформы без нативного Cairo: тёплое пятно поверх затемнения.
  def draw_fallback_darkness_lights(lights, darkness)
    fill_rectangle(0, 0, @width, @height, NIGHT_SHADE, darkness)
    strength = (0.08 + darkness * 0.30).clamp(0.0, 0.38)
    lights.each do |cx, cy, radius|
      previous = 0.0
      CAMPFIRE_LIGHT_LAYERS.times do |index|
        t = (index + 1) / CAMPFIRE_LIGHT_LAYERS.to_f
        ring_radius = radius * (1.0 - (1.0 - CAMPFIRE_LIGHT_CORE_RATIO) * t)
        smooth = t * t * (3.0 - 2.0 * t)
        # Квадратичное затухание: ярко только у огня, дальше — мягкий полутон.
        target = strength * smooth * smooth
        alpha = (target - previous) / [1.0 - previous, 0.001].max
        previous = target
        draw_disk(cx, cy, ring_radius, CAMPFIRE_LIGHT_COLOR, alpha.clamp(0.0, 0.85))
      end
    end
  end

  def draw_leaf_sprite(sprite, x, y, width, height, opacity, rotation)
    if Platform.native_cairo? && @draw_context
      @game_sprites ||= {}
      @game_sprites[sprite] ||= GroundTexture.new(SPRITE_PATHS.fetch(sprite))
      @game_sprites[sprite].draw_object(@draw_context, x, y, width, height, opacity: opacity, rotation: rotation)
    else
      draw_game_sprite(sprite, x, y, width, height)
    end
  end

  def draw_seasonal_tree(x, y, tile, time, autumn_color)
    climate = climate_at(time)
    draw_game_sprite('tree_bare', x - tile * 0.2, y - tile * 0.65, tile * 1.4, tile * 1.7)
    [['tree', (1 - climate[:autumn]) * climate[:leaves]], ["tree_autumn_#{autumn_color}", climate[:autumn] * climate[:leaves]],
     ['tree_spring', climate[:buds] * climate[:leaves] * 0.45]].each do |sprite, strength|
      next unless strength.positive?

      if Platform.native_cairo? && @draw_context
        next if strength < MIN_FOLIAGE_OPACITY

        @game_sprites ||= {}
        @game_sprites[sprite] ||= GroundTexture.new(SPRITE_PATHS.fetch(sprite))
        @game_sprites[sprite].draw_object(@draw_context, x - tile * 0.2, y - tile * 0.65,
                                          tile * 1.4, tile * 1.7, opacity: strength.clamp(0.0, 1.0))
      elsif strength >= 0.5
        draw_game_sprite(sprite, x - tile * 0.2, y - tile * 0.65, tile * 1.4, tile * 1.7)
      end
    end
    if climate[:buds].positive?
      [[0.35, -0.15], [0.55, -0.4], [0.72, -0.12]].each do |dx, dy|
        draw_disk(x + tile * dx, y + tile * dy, tile * 0.035, [149, 193, 85], climate[:buds])
      end
    end
  end

  def draw_climate_vignette(state)
    # На Vulkan-пути рамку перегрева/замерзания целиком рисует шейдер.
    return if @gpu_vignette_frame

    exposure = state.fetch('climate_exposure', 0)
    return if exposure.zero? || state.dig('world_rules', 'game_mode') == 'Творческий'
    time = clock_data(state)
    return unless time

    temperature = Climate.at(time, state.fetch('seed')).fetch(:temperature)
    if @game_session.respond_to?(:player_temperature)
      temperature = @game_session.player_temperature
    end
    frost = temperature.negative?
    color = frost ? [171, 222, 247] : [246, 93, 29]
    alpha = [exposure / 60.0, 0.75].min
    if Platform.native_cairo? && @draw_context && UiScale.factor == 1.0
      # Рамка хранится в дисковом кэше: создаётся один раз и автоматически
      # переиспользуется при следующих запусках и новых мирах.
      VignetteCache.paint(@draw_context, @width, @height, color, alpha, frost)
      return
    end
    5.times do |index|
      thickness = 6 + index * 6
      opacity = alpha * (5 - index) / 10.0
      fill_rectangle(0, index * 6, @width, thickness, color, opacity)
      fill_rectangle(0, @height - thickness, @width, thickness, color, opacity)
      fill_rectangle(index * 6, 0, thickness, @height, color, opacity)
      fill_rectangle(@width - thickness, 0, thickness, @height, color, opacity)
    end
    step = 32
    (0..(@width / step).ceil).each do |index|
      x = index * step
      height = (10 + (index * 19 % 28)) * alpha
      draw_vignette_spike(x, @height, step, -height, color, alpha * 0.55)
      draw_vignette_spike(x, 0, step, height, color, alpha * 0.55) if frost
    end
  end

  def draw_vignette_spike(x, base_y, width, height, color, alpha)
    if Platform.native_cairo? && @draw_context
      CairoDraw.polygon(@draw_context, [[x, base_y], [x + width / 2.0, base_y + height], [x + width, base_y]],
                        rgb(color, alpha))
      return
    end
    path do
      figure(x, base_y) do
        line(x + width / 2.0, base_y + height)
        line(x + width, base_y)
        closed true
      end
      fill rgb(color, alpha)
    end
  end

  # Часы суток и года смещены вниз, чтобы счётчик FPS в левом верхнем
  # углу не наползал на циферблаты (радиус 35).
  CLOCK_DAY_CENTER = [48, 69].freeze
  CLOCK_YEAR_CENTER = [160, 69].freeze
  CLOCK_LABEL_Y = 108

  def draw_world_clocks(state)
    time = clock_data(state)
    return unless time

    colors_day = [[20, 85, 49], [229, 169, 40], [130, 73, 33], [15, 32, 82]]
    colors_year = [[50, 151, 66], [235, 201, 49], [185, 49, 40], [46, 99, 185]]
    day_position = time.fetch(:day_fraction)
    year_position = (%w[Весна Лето Осень Зима].index(time.fetch(:season)) + time.fetch(:season_fraction)) / 4.0
    day_x, day_y = CLOCK_DAY_CENTER
    year_x, year_y = CLOCK_YEAR_CENTER
    if Platform.native_cairo? && @draw_context
      draw_clock_face_native(day_x, day_y, colors_day, day_position, time.fetch(:part_weights))
      draw_clock_face_native(year_x, year_y, colors_year, year_position)
    else
      draw_clock_face(day_x, day_y, colors_day, day_position, time.fetch(:part_weights))
      draw_clock_face(year_x, year_y, colors_year, year_position)
    end
    draw_text(time.fetch(:part), 0, CLOCK_LABEL_Y, 96, size: 10, shade: :text, align: :center)
    label = "#{@locale.translate(time.fetch(:season))}, #{@locale.translate(time.fetch(:month))} #{time.fetch(:day)}, #{time.fetch(:year)} #{@locale.translate('год')}"
    draw_text(label, 98, CLOCK_LABEL_Y, 180, size: 10, shade: :text, align: :center)
  end

  def draw_clock_face_native(cx, cy, colors, fraction, weights = [0.25, 0.25, 0.25, 0.25])
    weights = weights.map { |weight| weight.round(3) }
    cached_hud_layer([:clock, colors, weights], cx - 36, cy - 36, 72, 72) do |x, y|
      start = -Math::PI / 2
      colors.each_with_index do |color, quadrant|
        sweep = weights.fetch(quadrant) * 2 * Math::PI
        CairoDraw.sector(@draw_context, x + 36, y + 36, 35.0, start, sweep, rgb(color, 1.0))
        start += sweep
      end
    end
    angle = fraction * 2 * Math::PI
    dx = Math.sin(angle) * 28.0
    dy = -Math.cos(angle) * 28.0
    length = Math.hypot(dx, dy)
    px = -dy / length * 1.3
    py = dx / length * 1.3
    CairoDraw.polygon(@draw_context,
                      [[cx + px, cy + py], [cx - px, cy - py],
                       [cx + dx - px, cy + dy - py], [cx + dx + px, cy + dy + py]],
                      rgb([245, 244, 224], 1.0))
  end

  def draw_clock_face(cx, cy, colors, fraction, weights = [0.25, 0.25, 0.25, 0.25],
                      detail: 128, fast_hand: false)
    start = -Math::PI / 2
    colors.each_with_index do |color, quadrant|
      sweep = weights.fetch(quadrant) * 2 * Math::PI
      steps = [(weights.fetch(quadrant) * detail).ceil, 1].max
      path do
        figure(cx, cy) do
          (0..steps).each do |step|
            angle = start + sweep * step / steps
            line(cx + 35 * Math.cos(angle), cy + 35 * Math.sin(angle))
          end
          closed true
        end
        fill rgb(color)
      end
      start += sweep
    end
    angle = fraction * 2 * Math::PI
    if fast_hand
      dx = Math.sin(angle) * 28.0
      dy = -Math.cos(angle) * 28.0
      length = Math.hypot(dx, dy)
      px = -dy / length * 1.3
      py = dx / length * 1.3
      path do
        figure(cx + px, cy + py) do
          line(cx - px, cy - py)
          line(cx + dx - px, cy + dy - py)
          line(cx + dx + px, cy + dy + py)
          closed true
        end
        fill rgb([245, 244, 224])
      end
    else
      28.times do |distance|
        draw_disk(cx + Math.sin(angle) * distance, cy - Math.cos(angle) * distance, 1.3, [245, 244, 224])
      end
    end
  end

  def draw_game_sprite(kind, x, y, width, height)
    path = SPRITE_PATHS.fetch(kind)
    if Platform.native_cairo? && @draw_context
      @game_sprites ||= {}
      @game_sprites[kind] ||= GroundTexture.new(path)
      @game_sprites.fetch(kind).draw_object(@draw_context, x, y, width, height)
    else
      image(path, x: x.round, y: y.round, width: [width.round, 1].max, height: [height.round, 1].max)
    end
  end

  def ground_texture
    @ground_texture ||= begin
      image = ChunkyPNG::Image.from_file(GROUND_TEXTURE_PATH)
      Array.new(32 * 32) do |index|
        pixel = image[(index % 32) * image.width / 32, (index / 32) * image.height / 32]
        [ChunkyPNG::Color.r(pixel), ChunkyPNG::Color.g(pixel), ChunkyPNG::Color.b(pixel)].map { |v| (v / 32) * 32 + 16 }
      end
    end
  end

  def draw_game_overlay
    rectangle(0, 0, @width, @height) { fill rgb([15, 15, 12], 0.75) }
    width = [500, @width - 40].min
    height = [@game_overlay == :controls ? 500 : 300, @height - 20].min
    x = (@width - width) / 2.0
    y = [(@height - height) / 2.0, 10].max
    panel(x, y, width, height)
    if @game_overlay == :save_error
      draw_text('Ошибка сохранения игры', x + 20, y + 30, width - 40, size: 20, weight: :bold, shade: :text, align: :center)
      draw_text(@save_error_message.to_s, x + 30, y + 75, width - 60, size: 11, shade: :muted)
      button('Повторить сохранение', x + 40, y + 190, width - 80, 48, primary: true) { retry_background_save }
    elsif @game_overlay == :death
      draw_text('ВЫ ПОГИБЛИ', x + 20, y + 30, width - 40, size: 23, weight: :bold, shade: :text, align: :center)
      button('Возродиться', x + 40, y + 110, width - 80, 48, primary: true) { respawn_player }
      button('Сохранить и выйти', x + 40, y + 180, width - 80, 48) { exit_world }
    elsif @game_overlay == :pause
      draw_text('ПАУЗА', x + 20, y + 30, width - 40, size: 23, weight: :bold, shade: :text, align: :center)
      button('Продолжить', x + 40, y + 90, width - 80, 48, primary: true) { @paused_by_focus = false; @game_overlay = nil }
      button('Настройки управления', x + 40, y + 150, width - 80, 48) { @game_overlay = :controls }
      button('Сохранить и выйти', x + 40, y + 210, width - 80, 48) do
        exit_world
      end
    else
      draw_text('УПРАВЛЕНИЕ', x + 20, y + 20, width - 40, size: 21, weight: :bold, shade: :text, align: :center)
      labels = { 'up' => 'Вверх', 'down' => 'Вниз', 'left' => 'Влево', 'right' => 'Вправо',
                 'gather' => 'Собрать', 'eat' => 'Поесть', 'craft' => 'Создать топор',
                 'inventory' => 'Инвентарь' }
      row_height = (height - 155) / labels.length.to_f
      labels.each_with_index do |(action, label), index|
        row_y = y + 55 + index * row_height
        draw_text(label, x + 35, row_y + 9, width * 0.53, size: 12, shade: :text)
        key = @binding_action == action ? '...' : @key_bindings.bindings.fetch(action).upcase
        button(key, x + width - 155, row_y, 120, row_height - 5, compact: true,
               primary: @binding_action == action) { @binding_action = action }
      end
      draw_text('Нажмите букву или цифру; Esc отменяет выбор. Стрелки работают всегда.',
                x + 25, y + height - 90, width - 50, size: 10, shade: :muted)
      draw_text('Z — зум, колесо мыши — приближение и отдаление.',
                x + 25, y + height - 74, width - 50, size: 10, shade: :muted)
      button('Назад', x + 35, y + height - 48, width - 70, 38) { @binding_action = nil; @game_overlay = :pause }
    end
  end

  def draw_create_screen
    margin = responsive_margin
    top = 108
    bottom = @height - 93
    gap = 14
    available = @width - margin * 2 - gap * 3
    widths = [available * 0.23, available * 0.22, available * 0.30, available * 0.25]
    x = margin
    cards = widths.map do |width|
      result = [x, width]
      x += width + gap
      result
    end
    card_y = top
    card_h = bottom - top
    draw_game_card(cards[0][0], card_y, cards[0][1], card_h)
    draw_world_card(cards[1][0], card_y, cards[1][1], card_h)
    draw_season_card(cards[2][0], card_y, cards[2][1], card_h)
    draw_resources_card(cards[3][0], card_y, cards[3][1], card_h)

    button('Назад', margin, @height - 72, 152, 46, icon: :back) { @screen = :worlds }
    button('Сбросить баланс', margin + 166, @height - 72, 205, 46, icon: :balance) { reset_balance }
    draw_text('Сохранение инвентаря действует для этого мира', @width / 2.0 - 165, @height - 57, 330, size: 11, shade: :muted, align: :center)
    button('Создать мир', @width - margin - 188, @height - 72, 188, 46, primary: true, icon: :world) do
      create_world
    end
  end

  def draw_game_card(x, y, width, height)
    card(x, y, width, height, 'ИГРОВОЙ ПРОЦЕСС', '01  ·  ПРАВИЛА ИГРЫ')
    row_y = y + 100
    row(x, row_y, width, 'Режим игры', @settings[:game_mode], :game_mode, GAME_MODES)
    row_y += 78
    row(x, row_y, width, 'Сложность', @settings[:difficulty], :difficulty, DIFFICULTIES)
    row_y += 78
    label_text(x + 17, row_y + 8, width - 76, 'Структуры', size: 11, shade: :text)
    button(@settings[:structures] ? '✓' : '', x + width - 54, row_y, 32, 32,
           primary: @settings[:structures]) { @settings[:structures] = !@settings[:structures] }
    row_y += 76
    label_text(x + 17, row_y + 8, width - 76, 'Бонусный сундук', size: 11, shade: :text)
    button(@settings[:bonus_chest] ? '✓' : '', x + width - 54, row_y, 32, 32,
           primary: @settings[:bonus_chest]) { @settings[:bonus_chest] = !@settings[:bonus_chest] }
    row_y += 76
    label_text(x + 17, row_y + 8, width - 76, 'Сохранять инвентарь', size: 11, shade: :text)
    button(@settings[:keep_inventory] ? '✓' : '', x + width - 54, row_y, 32, 32,
           primary: @settings[:keep_inventory]) { @settings[:keep_inventory] = !@settings[:keep_inventory] }
    draw_note(x + 18, y + height - 108, width - 36, 'В приключении добыча ресурсов недоступна.')
  end

  def draw_world_card(x, y, width, height)
    card(x, y, width, height, 'ГЕНЕРАЦИЯ', '02  ·  ТИП МИРА')
    row_y = y + 100
    row(x, row_y, width, 'Тип мира', @settings[:world_type], :world_type, WORLD_TYPES)
    row_y += 82
    label_text(x + 18, row_y, width - 36, 'Ключ генерации', size: 12, shade: :muted)
    button(@settings[:seed], x + 18, row_y + 27, width - 36, 42, icon: :dice) { open_seed_editor }
    row_y += 105
    separator(x + 18, row_y, width - 36)
    draw_text('БИОМЫ', x + 18, row_y + 22, width - 36, size: 10, weight: :bold, shade: :accent)
    draw_text(WORLD_TYPE_DESCRIPTIONS.fetch(@settings[:world_type], ''), x + 18, row_y + 48, width - 36, size: 12, shade: :muted)
    draw_note(x + 18, y + height - 108, width - 36, 'Тип мира и ключ влияют на генерацию.')
  end

  def draw_season_card(x, y, width, height)
    card(x, y, width, height, 'КЛИМАТ И ВРЕМЯ', '03  ·  СТАРТОВЫЕ УСЛОВИЯ')
    inner_x = x + 17
    inner_w = width - 34
    y_pos = y + 91
    label_text(inner_x, y_pos, inner_w, 'Начальный сезон', size: 11, shade: :muted)
    option_chips(SEASONS.keys, @season, inner_x, y_pos + 23, inner_w, :season, icons: SEASON_ICONS)
    y_pos += 94
    label_text(inner_x, y_pos, inner_w, 'Месяц начала', size: 11, shade: :muted)
    option_chips(SEASONS.fetch(@season), @month, inner_x, y_pos + 23, inner_w, :month, icons: MONTH_ICONS)
    y_pos += 91
    label_text(inner_x, y_pos, inner_w, 'Начало суток', size: 11, shade: :muted)
    option_chips(DAY_PARTS, @start_time, inner_x, y_pos + 23, inner_w, :start_time, icons: DAY_ICONS)
    y_pos += 91
    separator(inner_x, y_pos, inner_w)
    draw_text('ДЛИТЕЛЬНОСТЬ СЕЗОНОВ (ДНЕЙ)', inner_x, y_pos + 15, inner_w, size: 10, weight: :bold, shade: :accent)
    y_pos += 42
    SEASONS.each_key do |season|
      duration_row(inner_x, y_pos, inner_w, season, @season_durations[season], [:season_duration, season], icon: SEASON_ICONS.fetch(season))
      y_pos += 31
    end
    separator(inner_x, y_pos + 1, inner_w)
    draw_text('ПРОПОРЦИИ СУТОК (4 МИН)', inner_x, y_pos + 13, inner_w, size: 10, weight: :bold, shade: :accent)
    y_pos += 39
    DAY_PARTS.each do |part|
      duration_row(inner_x, y_pos, inner_w, part, @day_durations[part], [:day_duration, part], icon: DAY_ICONS.fetch(part))
      y_pos += 29
    end
  end

  def draw_resources_card(x, y, width, height)
    card(x, y, width, height, 'МИР И ЖИЗНЬ', '04  ·  РЕСУРСЫ И СУЩЕСТВА')
    inner_x = x + 18
    inner_w = width - 36
    y_pos = y + 100
    draw_text('РЕСУРСЫ', inner_x, y_pos, inner_w, size: 10, weight: :bold, shade: :accent)
    y_pos += 28
    [
      ['Деревья', :tree_resources],
      ['Пища и растения', :food_resources],
      ['Камни и руда', :mineral_resources]
    ].each do |caption, key|
      row(x, y_pos, width, caption, @settings[key], key, RESOURCE_LEVELS)
      y_pos += 72
    end
    separator(inner_x, y_pos + 1, inner_w)
    draw_text('СУЩЕСТВА', inner_x, y_pos + 18, inner_w, size: 10, weight: :bold, shade: :accent)
    y_pos += 48
    row(x, y_pos, width, 'Мирные', @settings[:friendly_mobs], :friendly_mobs, RESOURCE_LEVELS)
    y_pos += 72
    row(x, y_pos, width, 'Враждебные', @settings[:hostile_mobs], :hostile_mobs, RESOURCE_LEVELS)
    draw_note(inner_x, y + height - 108, inner_w, 'Частота ресурсов и существ задаёт насыщенность мира.')
  end

  def draw_settings_screen
    @settings_window.draw(@width, @height, @raster_positions)
  end

  def panel(x, y, width, height)
    rectangle(x + 3, y + 6, width, height) { fill rgb(:background_deep, 0.42) }
    rectangle(x, y, width, height) { fill rgb(:panel) }
    rectangle(x, y, width, 3) { fill rgb(:panel_edge) }
  end

  def card(x, y, width, height, title, subtitle)
    panel(x, y, width, height)
    draw_text(title, x + 17, y + 17, width - 34, size: 15, weight: :bold, shade: :text)
    draw_text(subtitle, x + 18, y + 43, width - 36, size: 9, weight: :bold, shade: :accent)
    separator(x + 17, y + 70, width - 34)
  end

  def row(x, y, width, caption, value, key, options)
    label_width = width * 0.43
    label_text(x + 17, y + 7, label_width, caption, size: 11, shade: :muted)
    value_button = [width - label_width - 44, 90].max
    button_x = x + width - value_button - 13
    if key == :difficulty
      button(value, button_x, y, value_button, 38, compact: true, indicator: DIFFICULTY_COLORS.fetch(value)) do
        cycle_setting(key, options)
      end
    else
      icon = SETTING_ICONS.fetch(key) { RESOURCE_LEVEL_ICONS.fetch(value, nil) }
      icon = icon.fetch(value, nil) if icon.is_a?(Hash)
      button(value, button_x, y, value_button, 38, compact: true, icon: icon) do
        cycle_setting(key, options)
      end
    end
  end

  def toggle_row(x, y, width, caption, description, key)
    label_text(x + 17, y + 2, width - 88, caption, size: 11, shade: :text)
    label_text(x + 17, y + 22, width - 88, description, size: 9, shade: :muted)
    active = @settings[key]
    icon = key == :structures ? :structure : :chest
    button(active ? 'ВКЛ' : 'ВЫКЛ', x + width - 76, y + 7, 60, 32, compact: true, primary: active, icon: icon) do
      @settings[key] = !@settings[key]
    end
  end

  def option_chips(options, selected, x, y, width, key, icons: {})
    gap = 5
    chip_w = (width - gap * (options.length - 1)) / options.length
    options.each_with_index do |option, index|
      button(option, x + index * (chip_w + gap), y, chip_w, 34, compact: true, primary: option == selected, icon: icons[option]) do
        case key
        when :season
          @season = option
          @month = SurviveEngine.default_month_for_season(option)
        when :month then @month = option
        when :start_time then @start_time = option
        end
      end
    end
  end

  def duration_row(x, y, width, caption, value, key, icon:)
    draw_small_icon(x + 8, y + 13.5, icon)
    label_text(x + 20, y + 6, width * 0.50 - 20, caption, size: 10, shade: :text)
    controls_x = x + width - 115
    button('', controls_x, y, 29, 27, compact: true, icon: :minus) { change_duration(key, -1) }
    draw_text(value.to_s, controls_x + 32, y + 6, 48, size: 11, weight: :bold, shade: :text, align: :center)
    button('', controls_x + 82, y, 29, 27, compact: true, icon: :plus) { change_duration(key, 1) }
  end

  def button(label, x, y, width, height, primary: false, disabled: false, compact: false, indicator: nil, icon: nil, &action)
    fill = if disabled
             rgb(:disabled)
           elsif primary
             rgb(:selected)
           else
             rgb(:button)
           end
    foreground = primary ? rgb(:selected_text) : rgb(:text)
    rectangle(x + 1, y + 3, width - 2, height - 2) { fill rgb(:background_deep, 0.55) }
    rectangle(x, y, width, height) { fill fill }
    rectangle(x, y, width, 2) { fill primary ? rgb(:text, 0.40) : rgb(:button_edge, 0.55) }
    font_size = icon && compact ? 9 : (compact ? 10 : 13)
    text_x = indicator ? x + 26 : (icon ? x + 21 : x + 5)
    text_width = indicator ? width - 32 : (icon ? width - 23 : width - 10)
    draw_disk(x + 14, y + height / 2.0, 4, indicator) if indicator
    icon_center_x = label.empty? ? x + width / 2.0 : x + 11
    draw_small_icon(icon_center_x, y + height / 2.0, icon) if icon
    draw_text(label, text_x, y + (height - font_size) / 2 - 2, text_width, size: font_size, weight: primary ? :bold : :medium, shade: disabled ? :muted : foreground, align: icon || indicator ? :left : :center)
    register_target(x, y, width, height, action) if action && !disabled
  end

  def sound_caption(event)
    SOUND_CAPTIONS.fetch(event.to_sym, event.to_s)
  rescue StandardError
    event.to_s
  end

  def apply_settings(values)
    @fullscreen = values[:fullscreen] == true
    @show_tooltips = values[:show_tooltips] != false
    @pause_when_unfocused = values[:pause_when_unfocused] != false
    @render_distance = values[:render_distance].to_i.clamp(2, 32)
    @particles = %w[Минимум Уменьшено Все].include?(values[:particles]) ? values[:particles] : 'Все'
    @smooth_lighting = values[:smooth_lighting] != false
    @sensitivity = values[:sensitivity].to_i.clamp(0, 100)
    @invert_mouse = values[:invert_mouse] == true
    @auto_jump = values[:auto_jump] == true
    @subtitles = values[:subtitles] == true
    @high_contrast = values[:high_contrast] == true
    @screen_shake = values[:screen_shake] != false
    SoundPlayer.master_volume = values.fetch(:master_volume, 100).to_f / 100.0
    SoundPlayer.music_volume = values.fetch(:music_volume, 50).to_f / 100.0
    SoundPlayer.ambience_volume = values.fetch(:ambience_volume, 100).to_f / 100.0
    apply_fullscreen
  rescue StandardError
    nil
  end

  def apply_fullscreen
    return unless @window
    return unless defined?(::LibUI)

    ::LibUI.window_set_fullscreen(@window.libui, @fullscreen ? 1 : 0)
  rescue StandardError
    nil
  end

  def draw_note(x, y, width, message)
    return if @show_tooltips == false

    rectangle(x, y, width, 74) { fill rgb(:background_deep, 0.40) }
    rectangle(x, y, 3, 74) { fill rgb(:accent) }
    draw_text('ПОДСКАЗКА', x + 13, y + 10, width - 24, size: 9, weight: :bold, shade: :accent)
    draw_text(message, x + 13, y + 30, width - 25, size: 10, shade: :muted)
  end

  def separator(x, y, width)
    rectangle(x, y, width, 1) { fill rgb(:panel_edge, 0.72) }
  end

  def label_text(x, y, width, content, size:, shade:, weight: :normal)
    draw_text(content, x, y, width, size: size, shade: shade, weight: weight)
  end

  def draw_text(content, x, y, width, size:, shade:, weight: :normal, align: :left)
    content = @locale.translate(content.to_s)
    if Platform.native_cairo? && @draw_context
      draw_text_native(content, x, y, width, size, shade, weight, align)
      return
    end
    text(x.round, y.round, width.round) {
      align align
      string {
        font family: 'Sans', size: UiScale.font_size(size), weight: weight
        color rgb(shade)
        content.to_s
      }
    }
  end

  def draw_text_native(content, x, y, width, size, shade, weight, align)
    return if content.empty?

    color = rgb(shade)
    ratio = SurfaceCache.pixel_ratio(@draw_context)
    key = [:text, content, width, size, weight, color, align, ratio]
    entry = SurfaceCache.fetch(key) ||
            with_text_layout(content, width, size, color, weight, align) do |layout|
              text_width, text_height = text_extents(layout)
              # Слово шире поля не переносится, поэтому картинка берётся с запасом.
              SurfaceCache.render(key, [width, text_width].max, text_height, ratio) do |target|
                ::LibUI.draw_text(target, layout, 0, 0)
              end
            end
    SurfaceCache.paint(@draw_context, entry, x, y)
  end

  def text_extents(layout)
    sizes = Array.new(2) { Fiddle::Pointer.malloc(Fiddle::SIZEOF_DOUBLE) }
    ::LibUI.draw_text_layout_extents(layout, *sizes)
    sizes.map { |value| value[0, Fiddle::SIZEOF_DOUBLE].unpack1('d') }
  end

  # Рисует фрагмент HUD один раз и переиспользует, пока не изменится key.
  # Блок получает левый верхний угол, от которого нужно рисовать.
  def cached_hud_layer(key, x, y, width, height)
    return yield(x, y) unless Platform.native_cairo? && @draw_context

    ratio = SurfaceCache.pixel_ratio(@draw_context)
    cache_key = [*key, width, height, ratio]
    entry = SurfaceCache.fetch(cache_key) ||
            SurfaceCache.render(cache_key, width, height, ratio) do |target|
              screen = @draw_context
              @draw_context = target
              begin
                yield(0, 0)
              ensure
                @draw_context = screen
              end
            end
    SurfaceCache.paint(@draw_context, entry, x, y)
  end

  def with_text_layout(content, width, size, color, weight, align)
    @text_fonts ||= {}
    font = @text_fonts[[size, weight]] ||= begin
      descriptor = ::LibUI::FFI::FontDescriptor.malloc
      descriptor.Family = 'Sans'
      descriptor.Size = UiScale.font_size(size).to_f
      descriptor.Weight = Glimmer::LibUI.enum_symbol_to_value(:text_weight, weight, default_symbol: :normal)
      descriptor.Italic = Glimmer::LibUI.enum_symbol_to_value(:text_italic, :normal)
      descriptor.Stretch = Glimmer::LibUI.enum_symbol_to_value(:text_stretch, :normal)
      descriptor
    end
    string = ::LibUI.new_attributed_string('')
    ::LibUI.attributed_string_append_unattributed(string, content)
    color_attribute = ::LibUI.new_color_attribute(color[:r].to_f / 255.0, color[:g].to_f / 255.0,
                                                  color[:b].to_f / 255.0, color[:a].to_f)
    ::LibUI.attributed_string_set_attribute(string, color_attribute, 0, content.bytesize)
    @text_params ||= ::LibUI::FFI::DrawTextLayoutParams.malloc
    @text_params.String = string
    @text_params.DefaultFont = font
    @text_params.Width = width
    @text_params.Align = Glimmer::LibUI.enum_symbol_to_value(:draw_text_align, align, default_symbol: :left)
    layout = ::LibUI.draw_new_text_layout(@text_params)
    begin
      yield layout
    ensure
      ::LibUI.draw_free_text_layout(layout)
      ::LibUI.free_attributed_string(string)
    end
  end

  def draw_disk(center_x, center_y, radius, shade, alpha = 1.0)
    if Platform.native_cairo? && @draw_context
      CairoDraw.circle(@draw_context, center_x, center_y, radius, rgb(shade, alpha))
    else
      path {
        circle(center_x - radius, center_y - radius, radius * 2)
        fill rgb(shade, alpha)
      }
    end
  end

  def fill_rectangle(x, y, width, height, shade, alpha = 1.0)
    if Platform.native_cairo? && @draw_context
      CairoDraw.rectangle(@draw_context, x, y, width, height, rgb(shade, alpha))
    else
      rectangle(x, y, width, height) { fill rgb(shade, alpha) }
    end
  end

  def draw_small_icon(center_x, center_y, icon)
    return unless icon

    x = center_x - ICON_SIZE / 2.0
    y = center_y - ICON_SIZE / 2.0
    @raster_positions << { kind: :icon, icon: icon, x: x, y: y }
    image(ICON_PATHS.fetch(icon), x: x, y: y, width: ICON_SIZE, height: ICON_SIZE) unless native_icon_overlay
  end

  def rgb(name, alpha = 1.0)
    return name.merge(a: alpha) if name.is_a?(Hash)

    palette = @high_contrast ? HIGH_CONTRAST_COLORS : COLORS
    red, green, blue = name.is_a?(Array) ? name : palette.fetch(name)
    { r: red, g: green, b: blue, a: alpha }
  end

  def register_target(x, y, width, height, action)
    @hit_targets << { x: x, y: y, width: width, height: height, action: action }
  end

  def cycle_setting(key, options)
    current = @settings.fetch(key)
    @settings[key] = SurviveEngine.cycle_option(current, options)
  end

  def change_duration(key, delta)
    values, name = key
    duration_map = values == :season_duration ? @season_durations : @day_durations
    period = values == :season_duration ? 'season' : 'day_part'
    minimum = values == :season_duration ? 3 : 1
    duration_map[name] = [SurviveEngine.adjust_duration(period, duration_map.fetch(name), delta), minimum].max
  end

  def create_world
    world = @world_manager.create!(
      settings: @settings,
      season: @season,
      month: @month,
      start_time: @start_time,
      season_durations: @season_durations,
      day_durations: @day_durations
    )
    @selected_world_id = world.fetch('id')
    @screen = :worlds
  rescue StandardError => error
    msg_box(
      @locale.translate('Ошибка создания мира'),
      error.message
    )
  end

  def open_selected_world
    world = @world_manager.worlds.find { |item| item.fetch('id') == @selected_world_id }
    raise 'Selected world no longer exists' unless world

    dispose_game_textures
    @game_session = GameSession.new(world)
    stop_movement
    @sleep = nil
    @zoom_level = 0.0
    @zoom_target = 0.0
    @zoom_key_held = false
    @zoom_updated_at = nil
    @hint_message = nil
    @hint_until = nil
    @world_tick_at = nil
    @simulation_failed = false
    @save_error_message = nil
    @overlay_before_save_error = nil
    @ambient_signature = nil
    @ambient_redraw_at = nil
    @ambient_sound_key = nil
    @mob_movements = {}
    @mob_directions = {}
    @mob_hurt_until = {}
    @mob_attack_until = {}
    @mob_deaths = []
    @mob_paused_at = nil
    @player_facing = 'down'
    @player_action_at = nil
    @player_hurt_until = nil
    @chest_open = nil
    @chest_drag = nil
    @game_overlay = @game_session.state.fetch('health').zero? ? :death : nil
    @binding_action = nil
    @drag_origin = nil
    SurviveEngine.reset_frame_rate if SurviveEngine.respond_to?(:reset_frame_rate)
    @screen = :game
    # JIT включается только сейчас, после запуска игры, а не на старте приложения.
    SurviveJit.enable!
  rescue StandardError => error
    msg_box(@locale.translate('Ошибка открытия мира'), error.message)
  end

  def perform_game_action(action)
    return if @game_overlay

    target = action.split(':')
    hostile_target = @game_session.state.fetch('hostiles', []).any? do |mob|
      target.length == 3 && mob['x'].to_s == target[1] && mob['y'].to_s == target[2]
    end
    if @game_session.state.dig('world_rules', 'game_mode') == 'Приключение' &&
       (action == 'gather' || action.start_with?('harvest:', 'mine') ||
        (action.start_with?('attack:', 'attack_') && !hostile_target))
      msg_box(@locale.translate('Режим приключения'),
              @locale.translate('Добыча ресурсов недоступна в режиме приключения.'))
      return
    end

    if action == 'eat'
      layout = @game_session.inventory_layout
      selected = layout.fetch('slots')[layout.fetch('selected_hotbar')]
      return @game_session.use_selected_hotbar if selected && %w[apples berries].include?(selected.fetch('item'))
    end
    before = @game_session.state
    @game_session.perform(action)
    record_player_damage(before, @game_session.state, Process.clock_gettime(Process::CLOCK_MONOTONIC))
    show_death_if_needed
  rescue StandardError => error
    stop_movement
    report_save_error(error)
  end

  def delete_selected_world
    world = @world_manager.worlds.find { |item| item.fetch('id') == @selected_world_id }
    return unless world

    @world_manager.delete!(world)
    @selected_world_id = nil
  rescue StandardError => error
    msg_box(@locale.translate('Ошибка удаления мира'), error.message)
  end

  def edit_selected_world
    return if @world_editor_open

    world = @world_manager.worlds.find { |item| item.fetch('id') == @selected_world_id }
    raise 'Selected world no longer exists' unless world

    @world_editor ||= WorldEditor.new(translate: ->(text) { @locale.translate(text) },
      on_save: ->(id, name, keep) { @world_manager.update!(id, name: name, keep_inventory: keep); @canvas&.queue_redraw_all },
      on_close: -> { @world_editor_open = false })
    @world_editor_open = true
    @world_editor.show(world)
  rescue StandardError => error
    @world_editor_open = false
    msg_box(@locale.translate('Ошибка открытия мира'), error.message)
  end

  def open_seed_editor
    return if @seed_editor_open

    @seed_editor ||= SeedEditor.new(translate: ->(text) { @locale.translate(text) },
      on_save: ->(seed) { @settings[:seed] = seed; @canvas&.queue_redraw_all },
      on_close: -> { @seed_editor_open = false })
    @seed_editor_open = true
    @seed_editor.show(@settings[:seed])
  rescue StandardError => error
    @seed_editor_open = false
    msg_box(@locale.translate('Ключ генерации'), error.message)
  end

  def respawn_player
    @game_session.respawn
    stop_movement
    @world_tick_at = nil
    @mob_movements = {}
    @mob_directions = {}
    @mob_hurt_until = {}
    @mob_attack_until = {}
    @mob_deaths = []
    @mob_paused_at = nil
    @player_hurt_until = nil
    @chest_open = nil
    @chest_drag = nil
    @game_overlay = nil
  rescue StandardError => error
    msg_box(@locale.translate('Ошибка возрождения'), error.message)
  end

  def exit_world
    return unless save_before_close

    stop_ambient_sound
    @game_session.close
    stop_movement
    @chest_open = nil
    @chest_drag = nil
    @game_session = nil
    @game_overlay = nil
    dispose_game_textures
    @screen = :worlds
  rescue StandardError => error
    report_save_error(error)
  end

  # Освобождает Cairo-текстуры игрового экрана (спрайты, фон, ChunkyPNG-кэш),
  # чтобы смена миров не накапливала нативные ресурсы.
  def dispose_game_textures
    (@game_sprites || {}).each_value do |texture|
      texture.dispose if texture.respond_to?(:dispose)
    end
    @game_sprites = {}
    if @native_ground.respond_to?(:dispose)
      @native_ground.dispose
    end
    @native_ground = nil
    @resource_hit_images = {}
    if defined?(SurviveEngine) && SurviveEngine.respond_to?(:renderer_dispose)
      SurviveEngine.renderer_dispose
    end
    @gpu_uvs = nil
    @gpu_width = nil
    @gpu_height = nil
    @gpu_failed = false
    @gpu_static_cache = nil
    @snow_ops_cache = nil
    @snow_layer_cache = nil
    @state_cache = nil
    @lighting_cache = nil
    @lighting_cache_last = nil
    @gpu_night_key = nil
    @gpu_vignette_key = nil
    @gpu_vignette_frame = false
    CairoDraw.reset_light_pattern if defined?(CairoDraw) && CairoDraw.respond_to?(:reset_light_pattern)
    @climate_cache = nil
    @frame_cost_ms = nil
    @gpu_render_ms = nil
    @gpu_render_quads = nil
    @cairo_baseline_ms = nil
    @cairo_baseline_key = nil
    [@cairo_baseline_ground, @cairo_baseline_sprite].each do |texture|
      texture.dispose if texture.respond_to?(:dispose)
    end
    @cairo_baseline_ground = nil
    @cairo_baseline_sprite = nil
    true
  end

  def reset_balance
    @season = 'Осень'
    @month = 'Сентябрь'
    @start_time = 'Утро'
    @settings.merge!(
      game_mode: 'Выживание',
      difficulty: 'Нормальная',
      world_type: 'Обычный',
      structures: true,
      bonus_chest: false,
      keep_inventory: false,
      seed: 'Случайный',
      tree_resources: 'Обычно',
      food_resources: 'Обычно',
      mineral_resources: 'Обычно',
      friendly_mobs: 'Обычно',
      hostile_mobs: 'Обычно'
    )
    @season_durations.transform_values! { SEASON_DEFAULT }
    @day_durations.transform_values! { DAY_PART_DEFAULT }
    msg_box(
      @locale.translate('Рекомендуемые настройки баланса'),
      @locale.translate(
        'Нормальная сложность поможет развивать персонажа при сопротивлении окружения. ' \
        'Режим выживания подойдёт тем, кто хочет не только строить, но и исследовать мир. ' \
        'Осень и сентябрь дают комфортный старт с разнообразием ресурсов, а утро оставляет ' \
        'время освоиться, построить убежище и защититься от монстров.'
      )
    )
  end

  def difficulty_label
    @settings[:difficulty]
  end

  def screen_title
    {
      main: 'ГЛАВНОЕ МЕНЮ',
      worlds: 'ВЫБОР МИРА',
      create: 'СОЗДАНИЕ МИРА',
      settings: 'НАСТРОЙКИ',
      game: 'МИР'
    }.fetch(@screen)
  end

  def responsive_margin
    [@width * 0.035, 28].max
  end
end
