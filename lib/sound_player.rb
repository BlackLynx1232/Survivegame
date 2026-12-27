# frozen_string_literal: true

require_relative 'platform'
require_relative 'sound_config'

# Воспроизведение звуков из файлов WAV/MP3 в assets/sounds/.
# Звуки воспроизводятся через paplay (Linux PulseAudio) или aplay.
# Если файл не найден — звук пропускается (без ошибок).
# Воспроизведение синхронное, без Thread.new.

class SoundPlayer
  SOUNDS_DIR = File.expand_path('../assets/sounds', __dir__).freeze

  # После завершения процесса (игры или тестов) фоновый звук и его дочерние
  # процессы должны останавливаться сразу, а не доигрывать в фоне.
  sound_cleanup = proc do
    begin
      SoundPlayer.stop_ambient
      SoundPlayer.stop_one_shot_sounds
    rescue StandardError
      nil
    end
  end
  at_exit(&sound_cleanup)
  if defined?(Minitest) && Minitest.respond_to?(:after_run)
    Minitest.after_run(&sound_cleanup)
  end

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
    @one_shot_pids = []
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
      if Platform.process_groups?
        Process.kill('TERM', -pid)
      else
        Process.kill('TERM', pid)
      end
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

    def stop_one_shot_sounds
      instance.send(:stop_one_shot_sounds)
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

    command = Platform.audio_command(path, volume: volume)
    return unless command

    if duration && Platform.unix? && Platform.executable?('timeout')
      command = ['timeout', duration.to_s, *command]
    end
    spawn_command(command, duration)
  rescue StandardError => e
    warn "SoundPlayer: failed to play #{path}: #{e.message}"
  end

  def spawn_command(command, _duration = nil)
    pid = Process.spawn(ENV.to_h, *command,
                        out: Platform.null_device, err: Platform.null_device)
    if pid
      reap_finished_one_shots
      @one_shot_pids << pid
      # Одноразовые звуки иначе остаются зомби-процессами до конца работы игры.
      Process.detach(pid)
    end
    pid
  rescue StandardError
    nil
  end

  def reap_finished_one_shots
    @one_shot_pids ||= []
    @one_shot_pids.reject! do |pid|
      begin
        Process.kill(0, pid)
        false
      rescue StandardError
        true
      end
    end
    stop_one_shot_sounds if @one_shot_pids.length > 16
  end

  # Принудительно завершает короткие звуки (при выходе из игры/тестов),
  # чтобы дочерние процессы не оставались в фоне после завершения сессии.
  def stop_one_shot_sounds
    (@one_shot_pids || []).each do |pid|
      begin
        Process.kill(Platform.windows? ? 'KILL' : 'TERM', pid)
      rescue StandardError
        nil
      end
    end
    @one_shot_pids = []
  rescue StandardError
    nil
  end

  def spawn_ambient(path, volume)
    command = Platform.ambient_command(path, volume: volume, parent_pid: Process.pid)
    return nil unless command

    options = { out: Platform.null_device, err: Platform.null_device }
    options[:pgroup] = true if Platform.process_groups?
    Process.spawn(ENV.to_h, *command, **options)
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

    @command_available[cmd] = Platform.executable?(cmd)
  end
end
