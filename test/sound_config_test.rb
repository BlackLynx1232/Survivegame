# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/sound_config'
require_relative '../lib/sound_player'
require_relative '../lib/mob_scenario'

# Звуки мобов: каждое событие из SoundConfig должно указывать на реальный файл
# в assets/sounds, а корова должна звучать своим голосом, а не голосом овцы.
class SoundConfigTest < Minitest::Test
  AUDIO_EXTENSIONS = %w[.wav .mp3 .ogg].freeze
  COW_SOUND = 'dragon-studio-cow-moo-390282'

  def test_every_event_points_to_an_existing_audio_file
    missing = SoundConfig::EVENT_MAP.filter_map do |event, name|
      found = AUDIO_EXTENSIONS.any? { |ext| File.file?(File.join(SoundPlayer::SOUNDS_DIR, "#{name}#{ext}")) }
      "#{event} -> #{name}" unless found
    end
    assert_empty missing, "нет файла в assets/sounds: #{missing.join(', ')}"
  end

  def test_cow_events_use_the_cow_moo
    %i[mob_cow_walk mob_cow_hurt mob_cow_death].each do |event|
      assert_equal COW_SOUND, SoundConfig.sound_for_event(event),
                   "событие #{event} должно играть голос коровы"
    end
  end

  def test_cows_and_sheep_keep_different_voices
    assert_includes MobScenario::MOB_SOUND_KINDS, 'cow'
    refute_equal SoundConfig.sound_for_event(:mob_cow_walk), SoundConfig.sound_for_event(:mob_animal_walk)
    assert_equal SoundConfig.sound_for_event(:mob_animal_walk), SoundConfig.sound_for_event(:mob_animal_death)
  end
end
