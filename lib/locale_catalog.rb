# frozen_string_literal: true

require 'json'

class LocaleCatalog
  # Язык по умолчанию всегда русский: игра не должна самовольно
  # переключаться на испанский (или другой язык) после обновлений.
  DEFAULT_LANGUAGE = 'Русский'
  LANGUAGE_FILES = {
    'Русский' => 'russian-language.json',
    'English' => 'english-language.json',
    'Español' => 'spanish-language.json',
    'Français' => 'french-language.json',
    'Deutsch' => 'german-language.json',
    '中文' => 'chinese-language.json',
    'Italiano' => 'italian-language.json',
    '日本語' => 'japanese-language.json',
    '한국어' => 'korean-language.json',
    'العربية' => 'arabic-language.json',
    'Polski' => 'polish-language.json',
    'Українська' => 'ukrainian-language.json',
    'Беларуская' => 'belarusian-language.json',
    'Português' => 'portuguese-language.json',
    'Română' => 'romanian-language.json',
    'Magyar' => 'hungarian-language.json',
    'Svenska' => 'swedish-language.json',
    'Norsk' => 'norwegian-language.json',
    'Dansk' => 'danish-language.json',
    'Suomi' => 'finnish-language.json',
    'Íslenska' => 'icelandic-language.json',
    'Tiếng Việt' => 'vietnamese-language.json',
    'ไทย' => 'thai-language.json',
    'Bahasa Indonesia' => 'indonesian-language.json',
    'Bahasa Melayu' => 'malay-language.json',
    'Filipino' => 'filipino-language.json',
    'ខ្មែរ' => 'khmer-language.json',
    'ລາວ' => 'lao-language.json',
    'မြန်မာ' => 'burmese-language.json',
    'Български' => 'bulgarian-language.json',
    'Српски' => 'serbian-language.json',
    'Nederlands' => 'dutch-language.json',
    'Gaeilge' => 'irish-language.json',
    'Oʻzbekcha' => 'uzbek-language.json',
    'Кыргызча' => 'kyrgyz-language.json',
    'Тоҷикӣ' => 'tajik-language.json',
    'Türkmençe' => 'turkmen-language.json',
    'Հայերեն' => 'armenian-language.json',
    'ქართული' => 'georgian-language.json',
    'Azərbaycanca' => 'azerbaijani-language.json',
    'فارسی' => 'persian-language.json'
  }.freeze

  attr_reader :language

  def initialize(directory: File.expand_path('../locales', __dir__), language: DEFAULT_LANGUAGE)
    @directory = directory
    @cache = {}
    self.language = language
  end

  def language=(language)
    unless LANGUAGE_FILES.key?(language)
      raise ArgumentError, "unsupported language: #{language}"
    end

    @language = language
    load_language(language)
  end

  def translate(source_text)
    load_language(@language).fetch(source_text, source_text)
  end

  private

  def load_language(language)
    @cache[language] ||= begin
      path = File.join(@directory, LANGUAGE_FILES.fetch(language))
      translations = read_dictionary(path)
      unless language == DEFAULT_LANGUAGE
        # Файлы локализаций содержат только родной язык (без примесей английского).
        # Недостающие переводы подставляются во время загрузки из русского
        # словаря-источника, поэтому английский не просачивается в другие языки;
        # локальные переводы имеют приоритет. English использует свой полный файл.
        base = read_dictionary(File.join(@directory, LANGUAGE_FILES.fetch(DEFAULT_LANGUAGE)))
        translations = base.merge(translations)
      end
      unless translations.is_a?(Hash) && translations.values.all? { |value| value.is_a?(String) }
        raise TypeError, "invalid translation dictionary: #{path}"
      end

      translations.freeze
    end
  rescue Errno::ENOENT, JSON::ParserError => error
    raise "couldn't load #{language} translations from #{@directory}: #{error.message}"
  end

  def read_dictionary(path)
    dictionary = JSON.parse(File.read(path))
    unless dictionary.is_a?(Hash) && dictionary.values.all? { |value| value.is_a?(String) }
      raise TypeError, "invalid translation dictionary: #{path}"
    end

    dictionary
  end
end
