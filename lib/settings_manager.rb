# frozen_string_literal: true

# Сохранение и загрузка настроек игры.
# Файл: ~/.config/survive/settings.json

require 'json'
require 'fileutils'
require 'tempfile'
require_relative 'platform'

class SettingsManager
  CONFIG_PATH = File.join(Platform.app_config_dir, 'settings.json')

  DEFAULTS = {
    fullscreen: false,
    show_tooltips: true,
    pause_when_unfocused: true,
    render_distance: 12,
    particles: 'Все',
    smooth_lighting: true,
    master_volume: 100,
    music_volume: 50,
    ambience_volume: 100,
    sensitivity: 50,
    invert_mouse: false,
    auto_jump: false,
    language: 'Русский',
    subtitles: false,
    high_contrast: false,
    screen_shake: true
  }.freeze

  attr_reader :path

  def initialize(path: CONFIG_PATH)
    @path = path
    @settings = load
  end

  def [](key)
    @settings[key]
  end

  def []=(key, value)
    @settings[key] = value
    save
  end

  def to_h
    @settings.dup
  end

  def merge!(hash)
    hash.each { |key, value| @settings[key.to_sym] = value }
    save
  end

  private

  def load
    return DEFAULTS.dup unless File.exist?(@path)

    begin
      loaded = JSON.parse(File.read(@path))
      DEFAULTS.merge(loaded.transform_keys(&:to_sym))
    rescue JSON::ParserError, StandardError
      DEFAULTS.dup
    end
  end

  def save
    FileUtils.mkdir_p(File.dirname(@path))
    tmp = Tempfile.new(['settings-', '.tmp'], File.dirname(@path))
    begin
      tmp.binmode
      tmp.write(JSON.generate(@settings))
      tmp.flush
      tmp.fsync
      File.rename(tmp.path, @path)
    rescue StandardError
      # Игнорируем ошибки сохранения
    ensure
      tmp.close
      tmp.unlink
    end
  end
end
