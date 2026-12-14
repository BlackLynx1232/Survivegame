# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'glimmer-dsl-libui'
require_relative '../lib/worlds_menu'

class SqlSaveTest < Minitest::Test
  def test_imports_legacy_world_and_keeps_original_as_backup
    Dir.mktmpdir do |home|
      dir = File.join(home, 'survive', 'worlds', 'legacy')
      FileUtils.mkdir_p(dir)
      world = { 'id' => '000000000000007b', 'name' => 'Old', 'directory' => dir, 'created_at' => '2025' }
      state = JSON.parse(SurviveEngine.new_game(123))
      state['inventory']['wood'] = 7
      state['entities'] = [{ 'kind' => 'animal', 'x' => 17, 'y' => 8 }]
      metadata = File.join(dir, 'world.json')
      legacy = File.join(dir, 'game-state.json')
      File.write(metadata, JSON.generate(world))
      File.write(legacy, JSON.generate(state))
      manager = WorldManager.new(data_home: home)
      imported = manager.worlds.fetch(0)
      session = GameSession.new(imported)
      assert_equal 7, session.state.dig('inventory', 'wood')
      assert session.state.fetch('entities').any? { |entity| entity['kind'] == 'animal' && entity['x'] == 17 }
      assert_equal state, JSON.parse(File.read(legacy))
      assert File.file?(metadata)
      session.perform('attack:17:8')
      reopened = GameSession.new(WorldManager.new(data_home: home).worlds.first)
      assert_equal session.state, reopened.state
      assert_equal 2, reopened.state.fetch('entities').find { |e| e['kind'] == 'animal' }['health']
      manager.delete!(imported)
      FileUtils.mkdir_p(dir)
      File.write(metadata, JSON.generate(world))
      assert_empty WorldManager.new(data_home: home).worlds
    end
  end

  def test_import_of_world_without_state_does_not_copy_another_world
    Dir.mktmpdir do |home|
      root = File.join(home, 'survive', 'worlds')
      %w[a b].each_with_index do |name, index|
        dir = File.join(root, name)
        FileUtils.mkdir_p(dir)
        id = format('%016x', index + 1)
        File.write(File.join(dir, 'world.json'), JSON.generate('id' => id, 'name' => name,
                                                               'directory' => dir, 'created_at' => '2025'))
        File.write(File.join(dir, 'game-state.json'), SurviveEngine.new_game(1)) if index.zero?
      end
      manager = WorldManager.new(data_home: home)
      database = SaveDatabase.new(manager.worlds.first.fetch('database_path'))
      refute_nil database.load_state('0000000000000001')
      assert_nil database.load_state('0000000000000002')
    end
  end

  def test_exit_and_window_close_do_not_hide_save_errors
    Dir.mktmpdir do |dir|
      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      session = GameSession.new('id' => '000000000000007b', 'directory' => dir)
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_overlay, :pause)
      menu.instance_variable_set(:@game_session, session)
      menu.instance_variable_set(:@width, 800)
      menu.instance_variable_set(:@height, 600)
      menu.define_singleton_method(:panel) { |*| }
      menu.define_singleton_method(:rectangle) { |*args, &block| }
      menu.define_singleton_method(:draw_text) { |*args, **kwargs| }
      errors = []
      menu.define_singleton_method(:msg_box) { |*args| errors << args }
      buttons = {}
      menu.define_singleton_method(:button) { |label, *args, **kwargs, &block| buttons[label] = block }
      menu.send(:draw_game_overlay)
      session.define_singleton_method(:save) { raise IOError, 'disk error' }
      refute menu.save_before_close
      buttons.fetch('Сохранить и выйти').call
      assert_equal :game, menu.instance_variable_get(:@screen)
      assert_equal 2, errors.length
      assert_equal 'disk error', errors.last.last
      session = GameSession.new('id' => '000000000000007b', 'directory' => dir)
      session.perform('right')
      menu.instance_variable_set(:@game_session, session)
      assert menu.save_before_close
      buttons.fetch('Сохранить и выйти').call
      assert_equal :worlds, menu.instance_variable_get(:@screen)
      assert_equal session.state, GameSession.new('id' => '000000000000007b', 'directory' => dir).state
    end
  end

  def test_simulation_tick_reports_background_save_errors
    Dir.mktmpdir do |dir|
      session = GameSession.new('id' => '000000000000007b', 'directory' => dir)
      database = session.instance_variable_get(:@database)
      original = database.method(:write_state)
      database.define_singleton_method(:write_state) { |*, **| raise IOError, 'disk error' }
      session.select_hotbar(1)
      assert_raises(IOError) { session.save }

      menu = WorldsMenu.new(key_bindings: KeyBindings.new(path: File.join(dir, 'controls.json')))
      menu.instance_variable_set(:@screen, :game)
      menu.instance_variable_set(:@game_session, session)
      menu.instance_variable_set(:@world_tick_at, 1)
      errors = []
      menu.define_singleton_method(:msg_box) { |*args| errors << args }
      menu.send(:update_world_time, 2)
      assert_equal 'disk error', errors.fetch(0).last
      assert menu.instance_variable_get(:@simulation_failed)

      database.define_singleton_method(:write_state) { |id, state| original.call(id, state) }
      assert session.retry_save
      assert session.close
    end
  end
end
