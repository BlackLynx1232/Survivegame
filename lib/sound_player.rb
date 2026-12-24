# frozen_string_literal: true

require_relative 'sound_config'

# Воспроизведение звуков из файлов WAV/MP3 в assets/sounds/.
# Звуки воспроизводятся через paplay (Linux PulseAudio).
# Если файл не найден — звук пропускается (без ошибок).

class SoundPlayer
  SOUNDS_DIR = '/home/blacklynx/IdeaProjects/Survive-game/assets/sounds'

  def initialize
    @master_volume = 0.8
    @mutex = Mutex.new
    @disabled = false
    @ambient_pid = nil
  end

  # Воспроизвести звук по имени события
  def play(event_name, volume: nil)
    return if @disabled

    sound_name = SoundConfig.sound_for_event(event_name)
    return unless sound_name

    wav_path = find_sound_file(sound_name)
    return unless wav_path

    vol = (volume || 0.5) * @master_volume
    return if vol <= 0.01

    @mutex.synchronize do
      spawn_play(wav_path, vol)
    end
  end

  # Воспроизвести фоновый звук (воздух, погода) — только один экземпляр одновременно
  def play_ambient(sound_key, volume: nil)
    return if @disabled

    sound_name = SoundConfig.sound_for_event(sound_key)
    return unless sound_name

    wav_path = find_sound_file(sound_name)
    return unless wav_path

    vol = (volume || 0.3) * @master_volume
    return if vol <= 0.01

    @mutex.synchronize do
      stop_ambient
      @ambient_pid = spawn_ambient(wav_path, vol)
    end
  end

  # Остановить текущий фоновый звук
  def stop_ambient
    return unless @ambient_pid

    begin
      Process.kill('TERM', @ambient_pid)
      Process.waitpid(@ambient_pid)
    rescue Errno::ESRCH, Errno::ECHILD, StandardError
      # Процесс уже завершился
    end
    @ambient_pid = nil
  end

  # Воспроизвести звук напрямую по имени файла
  def play_sound(sound_name, volume: nil)
    return if @disabled

    wav_path = find_sound_file(sound_name)
    return unless wav_path

    vol = (volume || 0.5) * @master_volume
    return if vol <= 0.01

    @mutex.synchronize do
      spawn_play(wav_path, vol)
    end
  end

  # Включить/выключить все звуки
  def toggle
    @disabled = !@disabled
    @disabled
  end

  def disabled?
    @disabled
  end

  def master_volume=(val)
    @master_volume = val.to_f
  end

  def master_volume
    @master_volume
  end

  class << self
    def instance
      @instance ||= SoundPlayer.new
    end

    def play(event_name, volume: nil)
      instance.play(event_name, volume: volume)
    end

    def play_sound(sound_name, volume: nil)
      instance.play_sound(sound_name, volume: volume)
    end

    def play_ambient(sound_key, volume: nil)
      instance.play_ambient(sound_key, volume: volume)
    end

    def stop_ambient
      instance.stop_ambient
    end

    def toggle
      instance.toggle
    end

    def disabled?
      instance.disabled?
    end

    def master_volume=(val)
      instance.master_volume = val
    end

    def master_volume
      instance.master_volume
    end
  end

  private

  def find_sound_file(name)
    # Пробуем .wav, .mp3, .ogg
    ['.wav', '.mp3', '.ogg'].each do |ext|
      path = File.join(SOUNDS_DIR, "#{name}#{ext}")
      return path if File.exist?(path)
    end
    nil
  end

  def spawn_play(path, volume)
    Thread.new do
      if system_available?('paplay')
        vol = ((volume * 100).to_i).clamp(0, 100)
        Process.spawn("sh -c 'paplay --volume #{vol} \"#{path}\"'", out: '/dev/null', err: '/dev/null')
      elsif system_available?('aplay')
        Process.spawn("sh -c 'aplay -q \"#{path}\"'", out: '/dev/null', err: '/dev/null')
      elsif system_available?('play')
        Process.spawn("sh -c 'play -v #{volume} -q \"#{path}\"'", out: '/dev/null', err: '/dev/null')
      end
    rescue StandardError
      # Игнорируем ошибки воспроизведения
    end
  end

  def spawn_ambient(path, volume)
    return unless system_available?('paplay')

    vol = ((volume * 100).to_i).clamp(0, 100)
    Process.spawn("sh -c 'paplay --volume #{vol} \"#{path}\"'", out: '/dev/null', err: '/dev/null')
  rescue StandardError
    nil
  end

  def system_available?(cmd)
    IO.popen("which #{cmd} 2>/dev/null", &:read).to_s.strip.length > 0
  end
end
