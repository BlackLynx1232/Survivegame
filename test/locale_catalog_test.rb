# frozen_string_literal: true

require 'minitest/autorun'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class LocaleCatalogTest < Minitest::Test
  def setup
    @menu = WorldsMenu.new
    @catalog = @menu.instance_variable_get(:@locale)
  end

  def test_language_files_have_matching_keys_and_russian_source_values
    russian = JSON.parse(File.read(File.expand_path('../locales/russian-language.json', __dir__)))
    english = JSON.parse(File.read(File.expand_path('../locales/english-language.json', __dir__)))

    assert_equal russian.keys.sort, english.keys.sort
    assert russian.all? { |source, translation| source == translation }
  end

  def test_switching_languages_translates_the_interface_and_reuses_cached_dictionaries
    settings_window = @menu.instance_variable_get(:@settings_window)
    settings_window.instance_variable_get(:@on_language_change).call('English')

    assert_equal 'English', @catalog.language
    assert_equal 'SETTINGS', @catalog.translate('НАСТРОЙКИ')
    assert_equal 'Create world', @catalog.translate('Создать мир')
    balance_message = 'Нормальная сложность поможет развивать персонажа при сопротивлении окружения. ' \
                      'Режим выживания подойдёт тем, кто хочет не только строить, но и исследовать мир. ' \
                      'Осень и сентябрь дают комфортный старт с разнообразием ресурсов, а утро оставляет ' \
                      'время освоиться, построить убежище и защититься от монстров.'
    assert_match 'Normal difficulty', @catalog.translate(balance_message)
    english_dictionary = @catalog.send(:load_language, 'English')

    settings_window.instance_variable_get(:@on_language_change).call('Русский')
    assert_equal 'НАСТРОЙКИ', @catalog.translate('НАСТРОЙКИ')
    settings_window.instance_variable_get(:@on_language_change).call('English')
    assert_same english_dictionary, @catalog.send(:load_language, 'English')
  end

  def test_all_language_files_are_available_and_world_mode_labels_are_localized
    expected_modes = {
      'Español' => 'Modo de juego',
      'Français' => 'Mode de jeu',
      'Deutsch' => 'Spielmodus',
      '中文' => '游戏模式',
      'Italiano' => 'Modalità di gioco'
    }
    expected_modes.merge!(
      '日本語' => 'ゲームモード',
      '한국어' => '게임 모드',
      'العربية' => 'وضع اللعب',
      'Polski' => 'Tryb gry',
      'Українська' => 'Режим гри',
      'Беларуская' => 'Рэжым гульні',
      'Português' => 'Modo de jogo',
      'Română' => 'Mod de joc',
      'Magyar' => 'Játékmód',
      'Svenska' => 'Spelläge',
      'Norsk' => 'Spillmodus',
      'Dansk' => 'Spiltilstand',
      'Suomi' => 'Pelitila',
      'Íslenska' => 'Leikhamur',
      'Tiếng Việt' => 'Chế độ chơi',
      'ไทย' => 'โหมดเกม',
      'Bahasa Indonesia' => 'Mode permainan',
      'Bahasa Melayu' => 'Mod permainan',
      'Filipino' => 'Mode ng laro',
      'ខ្មែរ' => 'របៀបលេង',
      'ລາວ' => 'ໂໝດເກມ',
      'မြန်မာ' => 'ဂိမ်းမုဒ်',
      'Български' => 'Режим на игра',
      'Српски' => 'Режим игре',
      'Nederlands' => 'Spelmodus',
      'Gaeilge' => 'Mód cluiche',
      'Oʻzbekcha' => 'Oʻyin rejimi',
      'Кыргызча' => 'Оюн режими',
      'Тоҷикӣ' => 'Ҳолати бозӣ',
      'Türkmençe' => 'Oýun tertibi',
      'Հայերեն' => 'Խաղի ռեժիմ',
      'ქართული' => 'თამაშის რეჟიმი',
      'Azərbaycanca' => 'Oyun rejimi',
      'فارسی' => 'حالت بازی'
    )

    expected_modes.each do |language, expected_translation|
      @catalog.language = language
      assert_equal expected_translation, @catalog.translate('Режим игры')
      assert_equal language, @catalog.language
      assert File.file?(File.expand_path("../locales/#{LocaleCatalog::LANGUAGE_FILES.fetch(language)}", __dir__))
    end
  end

  def test_language_field_opens_a_picker_and_selects_a_language
    settings_window = @menu.instance_variable_get(:@settings_window)
    open_picker_action = nil
    settings_window.define_singleton_method(:label_text) { |*| }
    settings_window.define_singleton_method(:separator) { |*| }
    settings_window.define_singleton_method(:button) do |*args, **_options, &action|
      open_picker_action = action
    end
    settings_window.send(:selector_row, 0, 0, 500, 'Язык интерфейса', :language,
                         LocaleCatalog::LANGUAGE_FILES.keys)
    open_picker_action.call
    assert settings_window.instance_variable_get(:@language_picker_open)

    settings_window.define_singleton_method(:rectangle) { |*| }
    settings_window.define_singleton_method(:draw_text) { |*args, **_options| }
    settings_window.send(:draw_language_picker, 0, 0, 500)
    picker_targets = settings_window.instance_variable_get(:@hit_targets)
    spanish_row_y = 57 + 2 * 27
    spanish_target = picker_targets.find do |target|
      target[:y] == spanish_row_y && target[:height] == 25
    end
    refute_nil spanish_target
    spanish_target.fetch(:action).call

    assert_equal 'Español', @catalog.language
    assert_equal 'Español', settings_window.instance_variable_get(:@values).fetch(:language)
    refute settings_window.instance_variable_get(:@language_picker_open)
  end

  def test_language_picker_slider_scrolls_to_additional_languages
    settings_window = @menu.instance_variable_get(:@settings_window)
    settings_window.define_singleton_method(:rectangle) { |*| }
    settings_window.define_singleton_method(:draw_text) { |*args, **_options| }

    settings_window.send(:draw_language_picker, 0, 0, 500)
    slider_target = settings_window.instance_variable_get(:@hit_targets).last
    assert_operator slider_target[:height], :>, slider_target[:width]
    slider_target.fetch(:action).call(slider_target[:x], slider_target[:y] + slider_target[:height])

    assert_equal LocaleCatalog::LANGUAGE_FILES.length - 6,
                 settings_window.instance_variable_get(:@language_picker_offset)
  end

  def test_mouse_wheel_moves_language_list_up_and_down_within_bounds
    settings_window = @menu.instance_variable_get(:@settings_window)
    settings_window.define_singleton_method(:rectangle) { |*| }
    settings_window.define_singleton_method(:draw_text) { |*args, **_options| }
    settings_window.send(:draw_language_picker, 0, 0, 500)
    bounds = settings_window.instance_variable_get(:@language_picker_bounds)
    x = bounds[:x] + 30
    y = bounds[:y] + 30
    settings_window.instance_variable_set(:@language_picker_open, true)
    settings_window.instance_variable_set(:@language_picker_offset, 10)

    settings_window.handle_mouse_wheel(x, y, -1)
    assert_equal 9, settings_window.instance_variable_get(:@language_picker_offset)

    settings_window.handle_mouse_wheel(x, y, 1)
    assert_equal 10, settings_window.instance_variable_get(:@language_picker_offset)

    settings_window.handle_mouse_wheel(bounds[:x] - 1, y, 1)
    assert_equal 10, settings_window.instance_variable_get(:@language_picker_offset)

    settings_window.instance_variable_set(:@language_picker_offset, 0)
    settings_window.handle_mouse_wheel(x, y, -1)
    assert_equal 0, settings_window.instance_variable_get(:@language_picker_offset)
  end

  def test_language_names_are_drawn_without_translation
    settings_window = @menu.instance_variable_get(:@settings_window)
    drawn_text = []
    settings_window.define_singleton_method(:draw_text) { |content, *args, **options| drawn_text << content }
    settings_window.define_singleton_method(:rectangle) { |*| }
    settings_window.define_singleton_method(:label_text) { |*| }
    settings_window.define_singleton_method(:separator) { |*| }
    settings_window.define_singleton_method(:button) { |label, *args, **options, &action| drawn_text << label }
    settings_window.define_singleton_method(:t) { |content| "translated: #{content}" }

    settings_window.send(:selector_row, 0, 0, 500, 'Язык интерфейса', :language,
                         LocaleCatalog::LANGUAGE_FILES.keys)
    settings_window.send(:draw_language_picker, 0, 0, 500)

    %w[Русский English Español].each { |name| assert_includes drawn_text, name }
    refute drawn_text.any? { |text| text.start_with?('translated: Русский') }
    refute drawn_text.any? { |text| text.start_with?('translated: English') }
    refute drawn_text.any? { |text| text.start_with?('translated: Español') }
  end

  def test_each_localized_dictionary_inherits_complete_english_fallback
    english_keys = @catalog.send(:load_language, 'English').keys.sort

    LocaleCatalog::LANGUAGE_FILES.each_key do |language|
      dictionary = @catalog.send(:load_language, language)
      assert_equal english_keys, dictionary.keys.sort, "incomplete dictionary for #{language}"
    end
  end

  def test_settings_main_menu_action_returns_to_main_screen
    settings_window = @menu.instance_variable_get(:@settings_window)
    @menu.instance_variable_set(:@screen, :settings)
    back_action = settings_window.instance_variable_get(:@on_back)
    settings_window.instance_variable_set(:@hit_targets, [
      { x: 0, y: 0, width: 20, height: 20, action: back_action }
    ])

    @menu.handle_click(5, 5)

    assert_equal :main, @menu.instance_variable_get(:@screen)
  end

  def test_unsupported_language_is_rejected
    assert_raises(ArgumentError) { @catalog.language = 'Català' }
  end
end
