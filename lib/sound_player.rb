# frozen_string_literal: true

require_relative 'sound_config'

# Воспроизведение звуков из файлов WAV/MP3 в assets/sounds/.
# Звуки воспроизводятся через paplay (Linux PulseAudio) или aplay.
# Если файл не найден — звук пропускается (без ошибок).
# Воспроизведение синхронное, без Thread.new.

class SoundPlayer
  SOUNDS_DIR = '/home/blacklynx/IdeaProjects/Survive-game/assets/sounds'

  def initialize
    @master_volume = 1.0
    @music_volume = 1.0
    @ambience_volume = 1.0
    @disabled = false
    @ambient_pid = nil
    @ambient_key = nil
    @ambient_applied_volume = nil
    @command_available = {}
    @listener = nil
  end

  attr_accessor :listener

  # Воспроизвести звук по имени события
  def play(event_name, volume: nil, duration: nil)
    return if @disabled

    sound_name = SoundConfig.sound_for_event(event_name)
    return unless sound_name

    wav_path = find_sound_file(sound_name)
    return unless wav_path

    vol = (volume || 1.0) * @master_volume * SoundConfig.gain_for_event(event_name)
    return if vol <= 0.01

    notify(event_name) if spawn_play(wav_path, vol, duration)
  end

  # Воспроизвести фоновый звук (воздух, погода) — циклично, один экземпляр одновременно
  def play_ambient(sound_key, volume: nil)
    return if @disabled

    sound_name = SoundConfig.sound_for_event(sound_key)
    return unless sound_name

    wav_path = find_sound_file(sound_name)
    return unless wav_path

    vol = (volume || 0.8) * @master_volume * @ambience_volume * SoundConfig.gain_for_event(sound_key)
    return if vol <= 0.01

    return if @ambient_key == sound_key && ambient_alive? &&
              @ambient_applied_volume && (@ambient_applied_volume - vol).abs < 0.001

    stop_ambient
    @ambient_pid = spawn_ambient(wav_path, vol)
    @ambient_key = @ambient_pid ? sound_key : nil
    @ambient_applied_volume = @ambient_pid ? vol : nil
    notify(sound_key) if @ambient_pid
  end

  # Остановить текущий фоновый звук
  def stop_ambient
    pid = @ambient_pid
    @ambient_pid = nil
    @ambient_key = nil
    @ambient_applied_volume = nil
    return unless pid

    begin
      Process.kill('TERM', -pid)
    rescue Errno::ESRCH, Errno::EPERM
      begin
        Process.kill('TERM', pid)
      rescue Errno::ESRCH, Errno::EPERM
        # Процесс уже завершился
      end
    end
    begin
      Process.waitpid(pid)
    rescue Errno::ECHILD, StandardError
      # Процесс уже завершился
    end
  end

  def ambient_playing?(sound_key = nil)
    return false unless ambient_alive?

    sound_key.nil? || @ambient_key == sound_key
  end

  # Воспроизвести звук напрямую по имени файла
  def play_sound(sound_name, volume: nil, duration: nil)
    return if @disabled

    wav_path = find_sound_file(sound_name)
    return unless wav_path

    vol = (volume || 1.0) * @master_volume
    return if vol <= 0.01

    notify(sound_name) if spawn_play(wav_path, vol, duration)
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

  def music_volume=(val)
    @music_volume = val.to_f
  end

  def music_volume
    @music_volume
  end

  def ambience_volume=(val)
    @ambience_volume = val.to_f
  end

  def ambience_volume
    @ambience_volume
  end

  class << self
    def instance
      @instance ||= SoundPlayer.new
    end

    def play(event_name, volume: nil, duration: nil)
      instance.play(event_name, volume: volume, duration: duration)
    end

    def play_sound(sound_name, volume: nil, duration: nil)
      instance.play_sound(sound_name, volume: volume, duration: duration)
    end

    def play_ambient(sound_key, volume: nil)
      instance.play_ambient(sound_key, volume: volume)
    end

    def stop_ambient
      instance.stop_ambient
    end

    def ambient_playing?(sound_key = nil)
      instance.ambient_playing?(sound_key)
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

    def music_volume=(val)
      instance.music_volume = val
    end

    def music_volume
      instance.music_volume
    end

    def ambience_volume=(val)
      instance.ambience_volume = val
    end

    def ambience_volume
      instance.ambience_volume
    end

    def listener=(proc)
      instance.listener = proc
    end
  end

  private

  def notify(event_name)
    @listener&.call(event_name)
  rescue StandardError
    nil
  end

  def find_sound_file(name)
    # Пробуем .wav, .mp3, .ogg
    ['.wav', '.mp3', '.ogg'].each do |ext|
      path = File.join(SOUNDS_DIR, "#{name}#{ext}")
      return path if File.exist?(path)
    end
    nil
  end

  def spawn_play(path, volume, duration = nil)
    return unless File.exist?(path)

    if system_available?('paplay')
      # paplay --volume принимает линейную громкость 0..N (65536 = 100%)
      vol = ((volume * 65_536).to_i).clamp(0, 16_777_216)
      spawn_command(['paplay', '--volume', vol.to_s, path], duration)
    elsif system_available?('aplay')
      spawn_command(['aplay', '-q', path], duration)
    elsif system_available?('play')
      spawn_command(['play', '-v', volume.to_s, '-q', path], duration)
    end
  rescue StandardError => e
    warn "SoundPlayer: failed to play #{path}: #{e.message}"
  end

  def spawn_command(command, duration)
    pid = if duration && system_available?('timeout')
            Process.spawn(ENV.to_h, 'timeout', duration.to_s, *command,
                          out: '/dev/null', err: '/dev/null')
          else
            Process.spawn(ENV.to_h, *command, out: '/dev/null', err: '/dev/null')
          end
    # Одноразовые звуки иначе остаются зомби-процессами до конца работы игры.
    Process.detach(pid) if pid
    pid
  rescue StandardError
    nil
  end

  def spawn_ambient(path, volume)
    return unless system_available?('paplay')

    vol = ((volume * 65_536).to_i).clamp(0, 16_777_216)
    # Цикл сам завершается, когда родительский процесс игры пропал, иначе звук
    # остался бы играть после аварийного завершения приложения.
    script = 'while kill -0 "$2" 2>/dev/null; do ' \
             "paplay --volume #{vol} \"$1\" & child=\$!; " \
             'while kill -0 "$2" 2>/dev/null && kill -0 "$child" 2>/dev/null; do sleep 0.5; done; ' \
             'if kill -0 "$2" 2>/dev/null; then wait "$child" 2>/dev/null; ' \
             'else kill "$child" 2>/dev/null; wait "$child" 2>/dev/null; exit 0; fi; done'
    Process.spawn(ENV.to_h, '/bin/sh', '-c', script, 'survive-ambient', path, Process.pid.to_s,
                  pgroup: true, out: '/dev/null', err: '/dev/null')
  rescue StandardError
    nil
  end

  def ambient_alive?
    return false unless @ambient_pid

    begin
      if Process.waitpid(@ambient_pid, Process::WNOHANG)
        @ambient_pid = nil
        @ambient_key = nil
        return false
      end
      true
    rescue Errno::ECHILD
      @ambient_pid = nil
      @ambient_key = nil
      false
    end
  end

  def system_available?(cmd)
    @command_available ||= {}
    return @command_available[cmd] if @command_available.key?(cmd)

    @command_available[cmd] = IO.popen("which #{cmd} 2>/dev/null", &:read).to_s.strip.length.positive?
  end
end
