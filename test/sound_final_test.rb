#!/usr/bin/env ruby
# frozen_string_literal: true

# Финальный тест звуков после всех исправлений
require_relative '../lib/sound_config'
require_relative '../lib/sound_player'

path = '/home/blacklynx/IdeaProjects/Survive-game/assets/sounds/506054__mellau__button-click-1.wav'

puts "=" * 70
puts "FINAL SOUND TEST — After All Fixes"
puts "=" * 70
puts

# 0. Информация о среде
puts "0. ENVIRONMENT:"
puts "   Ruby version: #{RUBY_VERSION}"
puts "   Ruby engine:  #{RUBY_ENGINE}"
puts "   Wayland:      #{ENV['WAYLAND_DISPLAY'].inspect}"
puts "   Display:      #{ENV['DISPLAY'].inspect}"
puts "   XDG_RUNTIME:  #{ENV['XDG_RUNTIME_DIR'].inspect}"
puts

# 1. Проверка конфигурации
puts "1. SOUND CONFIG:"
sound_name = SoundConfig.sound_for_event(:button_click)
puts "   Event: :button_click"
puts "   Sound: #{sound_name}"
puts

# 2. Проверка файла
puts "2. SOUND FILE:"
puts "   Path: #{path}"
puts "   Exists: #{File.exist?(path)}"
puts "   Size: #{File.exist?(path) ? "#{File.size?(path)} bytes" : 'N/A'}"
puts

# 3. Проверка SoundPlayer
puts "3. SOUNDPLAYER:"
player = SoundPlayer.instance
puts "   Disabled: #{player.disabled?}"
puts "   Master vol: #{player.master_volume}"
vol = (0.5 || 0.5) * player.master_volume
puts "   Calculated vol: #{vol}"
puts "   vol > 0.01: #{vol > 0.01}"
puts

# 4. Проверка paplay
puts "4. PULSEAUDIO:"
paplay_path = `which paplay 2>/dev/null`.strip
puts "   paplay: #{paplay_path}"
puts "   Available: #{!paplay_path.empty?}"
puts

# 5. Тест воспроизведения
puts "5. PLAYBACK TEST:"
puts "   Calling SoundPlayer.play(:button_click)..."
t1 = Time.now
SoundPlayer.play(:button_click)
t2 = Time.now
duration = ((t2 - t1) * 1000).round
puts "   Returned in: #{duration}ms"
puts "   Should hear sound NOW (async)..."
sleep 1.5
puts

# 6. Прямой тест paplay
puts "6. DIRECT PAPLAY TEST:"
puts "   Calling paplay --volume 65536 #{path}"
t1 = Time.now
result = system('paplay', '--volume', '65536', path)
t2 = Time.now
puts "   Result: #{result.inspect}"
puts "   Duration: #{((t2 - t1) * 1000).round}ms"
sleep 1.5
puts

# 7. Process.spawn с ENV.to_h
puts "7. PROCESS.SPAWN WITH ENV.to_h:"
puts "   Calling Process.spawn(ENV.to_h, 'paplay', '--volume', '65536', path)"
t1 = Time.now
pid = Process.spawn(ENV.to_h, 'paplay', '--volume', '65536', path,
                    out: '/dev/null', err: '/dev/null')
t2 = Time.now
puts "   PID: #{pid}"
puts "   Duration: #{((t2 - t1) * 1000).round}ms"
puts "   Should hear sound NOW (async)..."
sleep 1.5
puts

# 8. Повторный вызов (тест множественных воспроизведений)
puts "8. MULTIPLE PLAYBACK TEST:"
3.times do |i|
  t1 = Time.now
  SoundPlayer.play(:button_click)
  t2 = Time.now
  puts "   Play ##{i + 1}: #{((t2 - t1) * 1000).round}ms"
  sleep 0.2
end
sleep 1.5
puts

puts "=" * 70
puts "TEST COMPLETE"
puts "=" * 70
