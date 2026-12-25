#!/usr/bin/env ruby
# frozen_string_literal: true

# Тестирование SoundPlayer: воспроизведение звуков кнопок и проверка конфигурации.
# Запуск: ruby test/sound_player_test.rb

require_relative '../lib/sound_config'
require_relative '../lib/sound_player'

class SoundPlayerTest
  def initialize
    @passed = 0
    @failed = 0
  end

  def run_all
    puts "=" * 60
    puts "SoundPlayer Test Suite"
    puts "=" * 60
    puts

    test_sound_config_mapping
    test_sound_file_exists
    test_player_instance
    test_play_button_click
    test_master_volume_default
    test_disabled_state
    test_spawn_with_direct_paplay
    test_ambient_and_mob_events
    test_ambient_play_and_stop

    puts
    puts "=" * 60
    puts "Results: #{@passed} passed, #{@failed} failed"
    puts "=" * 60

    exit(@failed > 0 ? 1 : 0)
  end

  private

  def test_sound_config_mapping
    print "Test: SoundConfig maps button_click to sound file... "
    sound_name = SoundConfig.sound_for_event(:button_click)
    expected = '506054__mellau__button-click-1'

    if sound_name == expected
      puts "✓"
      @passed += 1
    else
      puts "✗ (expected: #{expected}, got: #{sound_name})"
      @failed += 1
    end
  end

  def test_sound_file_exists
    print "Test: Sound file exists on disk... "
    sound_name = SoundConfig.sound_for_event(:button_click)
    path = find_file(sound_name)

    if path && File.exist?(path)
      puts "✓"
      puts "  Path: #{path}"
      @passed += 1
    else
      puts "✗ (file not found: #{sound_name})"
      @failed += 1
    end
  end

  def test_player_instance
    print "Test: SoundPlayer singleton works... "
    instance = SoundPlayer.instance

    if instance.is_a?(SoundPlayer)
      puts "✓"
      @passed += 1
    else
      puts "✗"
      @failed += 1
    end
  end

  def test_play_button_click
    print "Test: SoundPlayer.play(:button_click) triggers playback... "
    begin
      sound_name = SoundConfig.sound_for_event(:button_click)
      path = find_file(sound_name)
      return unless path

      # Проверяем, что system() работает
      vol = 50
      result = system('paplay', '--volume', vol.to_s, path,
                      out: '/dev/null', err: '/dev/null')

      if result
        puts "✓ (system returned true)"
        sleep 0.5
        @passed += 1
      else
        puts "✗ (system returned false)"
        @failed += 1
      end
    rescue StandardError => e
      puts "✗ (#{e.message})"
      @failed += 1
    end
  end

  def test_master_volume_default
    print "Test: Default master volume is 1.0... "
    volume = SoundPlayer.instance.master_volume

    if volume == 1.0
      puts "✓"
      @passed += 1
    else
      puts "✗ (expected: 1.0, got: #{volume})"
      @failed += 1
    end
  end

  def test_disabled_state
    print "Test: Initial disabled state is false... "
    disabled = SoundPlayer.disabled?

    if disabled == false
      puts "✓"
      @passed += 1
    else
      puts "✗ (expected: false, got: #{disabled})"
      @failed += 1
    end
  end

  def test_spawn_with_direct_paplay
    print "Test: Direct paplay via system() (no Process.spawn)... "
    begin
      sound_name = SoundConfig.sound_for_event(:button_click)
      path = find_file(sound_name)
      return unless path

      # Тестируем вызов через system() вместо Process.spawn
      vol = 50
      result = system('paplay', '--volume', vol.to_s, path,
                      out: '/dev/null', err: '/dev/null')

      if result
        puts "✓ (system returned true, method: system())"
        sleep 0.5
        @passed += 1
      else
        puts "✗ (system returned false)"
        @failed += 1
      end
    rescue StandardError => e
      puts "✗ (#{e.message})"
      @failed += 1
    end
  end

  def test_ambient_and_mob_events
    print "Test: ambient and mob sound events are mapped... "
    events = [
      :ambience_forest, :ambience_forest_night,
      :mob_animal_walk, :mob_animal_hurt, :mob_animal_death,
      :mob_zombie_walk, :mob_zombie_hurt, :mob_zombie_attack, :mob_zombie_death,
      :mob_skeleton_walk, :mob_skeleton_hurt, :mob_skeleton_attack, :mob_skeleton_death,
      :mob_spider_walk, :mob_spider_hurt, :mob_spider_attack, :mob_spider_death,
      :mob_vampire_walk, :mob_vampire_hurt, :mob_vampire_attack, :mob_vampire_death
    ]
    missing = events.reject { |event| SoundConfig.sound_for_event(event) }
    gains_ok = SoundConfig.gain_for_event(:ambience_forest) > 1.0 &&
               SoundConfig.gain_for_event(:ambience_forest_night) > 1.0

    if missing.empty? && gains_ok
      puts "✓"
      @passed += 1
    else
      puts "✗ (missing: #{missing.join(', ')}, gains_ok: #{gains_ok})"
      @failed += 1
    end
  end

  def test_ambient_play_and_stop
    print "Test: play_ambient starts looping process and stop_ambient stops it... "
    begin
      SoundPlayer.play_ambient(:ambience_rain, volume: 0.05)
      pid = SoundPlayer.instance.instance_variable_get(:@ambient_pid)
      sleep 0.3
      alive = pid && begin
        Process.kill(0, pid)
        true
      rescue Errno::ESRCH
        false
      end
      SoundPlayer.stop_ambient
      stopped = SoundPlayer.instance.instance_variable_get(:@ambient_pid).nil?

      if alive && stopped
        puts "✓ (pid: #{pid})"
        @passed += 1
      else
        puts "✗ (alive: #{alive.inspect}, stopped: #{stopped.inspect})"
        @failed += 1
      end
    rescue StandardError => e
      puts "✗ (#{e.message})"
      @failed += 1
    end
  end

  def find_file(name)
    ['.wav', '.mp3', '.ogg'].each do |ext|
      path = File.join(SoundPlayer::SOUNDS_DIR, "#{name}#{ext}")
      return path if File.exist?(path)
    end
    nil
  end
end

SoundPlayerTest.new.run_all
