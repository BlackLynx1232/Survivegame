# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/settings_manager'
require_relative '../lib/worlds_menu'
require_relative '../lib/sound_player'

class SettingsTest < Minitest::Test
  def test_settings_manager_persists_values
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'settings.json')
      manager = SettingsManager.new(path: path)
      assert_equal 100, manager[:master_volume]
      assert_equal 'Все', manager[:particles]

      manager.merge!(master_volume: 35, particles: 'Минимум', language: 'English')
      reloaded = SettingsManager.new(path: path)
      assert_equal 35, reloaded[:master_volume]
      assert_equal 'Минимум', reloaded[:particles]
      assert_equal 'English', reloaded[:language]
    end
  end

  def test_settings_changes_apply_immediately_and_persist
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'settings.json')
      manager = SettingsManager.new(path: path)
      menu = WorldsMenu.new(settings_manager: manager)
      window = menu.instance_variable_get(:@settings_window)

      window.send(:assign, :master_volume, 25)
      assert_in_delta 0.25, SoundPlayer.master_volume, 0.0001
      window.send(:assign, :ambience_volume, 60)
      assert_in_delta 0.6, SoundPlayer.ambience_volume, 0.0001
      assert_equal 25, SettingsManager.new(path: path)[:master_volume]

      window.send(:assign, :language, 'English')
      assert_equal 'English', menu.instance_variable_get(:@locale).language
      assert_equal 'English', SettingsManager.new(path: path)[:language]

      original = menu.send(:rgb, :background)
      window.send(:assign, :high_contrast, true)
      refute_equal original, menu.send(:rgb, :background)

      window.send(:assign, :show_tooltips, false)
      rectangles = []
      menu.define_singleton_method(:rectangle) { |*args, &_block| rectangles << args }
      menu.send(:draw_note, 0, 0, 100, 'Подсказка')
      assert_empty rectangles
    end
  end

  def test_particles_setting_scales_leaf_effects
    Dir.mktmpdir do |dir|
      manager = SettingsManager.new(path: File.join(dir, 'settings.json'))
      menu = WorldsMenu.new(settings_manager: manager)
      window = menu.instance_variable_get(:@settings_window)
      window.send(:assign, :particles, 'Минимум')

      time = { season: 'Осень', season_fraction: 0.5, part_index: 1, part_fraction: 0,
               absolute_day: (0..100).find do |day|
                 Climate.at({ season: 'Осень', season_fraction: 0.5, absolute_day: day }, 0)[:weather] == :clear
               end }
      menu.instance_variable_set(:@width, 800)
      menu.instance_variable_set(:@height, 600)
      menu.instance_variable_set(:@game_viewport, [50, 0, 0])
      menu.define_singleton_method(:clock_data) { |_| time }
      menu.define_singleton_method(:rectangle) { |*, &_| }
      menu.define_singleton_method(:draw_disk) { |*| }
      leaves = []
      menu.define_singleton_method(:draw_leaf_sprite) { |*args| leaves << args }
      state = { 'seed' => 0, 'entities' => (0..5).map do |index|
        { 'kind' => 'tree', 'x' => 2 + index % 3, 'y' => 3 + index / 3, 'autumn_color' => 'yellow' }
      end }
      menu.send(:draw_world_lighting, state)
      minimum = leaves.length
      assert_operator minimum, :>, 0
      # Больше частиц — больше падающих листьев у тех же деревьев.
      climate = Climate.at(time, 0)
      small = menu.send(:falling_leaf_sprites, state, climate, 1.0, 0.3).length
      large = menu.send(:falling_leaf_sprites, state, climate, 1.0, 1.0).length
      assert_operator small, :>, 0
      assert_operator large, :>, small
    end
  end

  def test_render_distance_culling_keeps_player_and_near_entities
    Dir.mktmpdir do |dir|
      manager = SettingsManager.new(path: File.join(dir, 'settings.json'))
      manager.merge!(render_distance: 2)
      menu = WorldsMenu.new(settings_manager: manager)
      state = { 'x' => 0, 'y' => 0,
                'entities' => [{ 'kind' => 'stone', 'x' => 1, 'y' => 0 },
                               { 'kind' => 'tree', 'x' => 10, 'y' => 0 }],
                'water' => [], 'shoreline' => [], 'drops' => [] }
      menu.instance_variable_set(:@width, 800)
      menu.instance_variable_set(:@height, 600)
      menu.instance_variable_set(:@game_session, Struct.new(:state).new(state))
      menu.define_singleton_method(:mob_visual_position) { |entity, _| entity.values_at('x', 'y') }
      menu.define_singleton_method(:mob_sprite) { |_, _| 'zombie_right_idle' }
      menu.define_singleton_method(:player_sprite) { |_| 'player_down_idle' }
      menu.define_singleton_method(:path) { |&block| instance_eval(&block) }
      menu.define_singleton_method(:rectangle) { |*, &_| }
      menu.define_singleton_method(:fill) { |*| }
      menu.define_singleton_method(:draw_disk) { |*| }
      menu.define_singleton_method(:draw_game_hud) { |_| }
      rendered = []
      menu.define_singleton_method(:draw_game_sprite) { |kind, *| rendered << kind }
      menu.send(:draw_game_screen)
      assert_includes rendered, 'stone'
      refute_includes rendered, 'tree'
      assert_includes rendered, 'player_down_idle'
    end
  end
end
