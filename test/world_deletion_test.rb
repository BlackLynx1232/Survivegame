# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require_relative '../lib/world_manager'
require_relative '../lib/game_session'

class WorldDeletionTest < Minitest::Test
  def with_worlds
    Dir.mktmpdir do |root|
      manager = WorldManager.new(data_home: root)
      database = SaveDatabase.new(File.join(root, 'survive', 'worlds.sqlite3'))
      worlds = %w[0000000000000001 0000000000000002].map do |id|
        directory = File.join(manager.worlds_directory, id)
        FileUtils.mkdir_p(directory)
        File.write(File.join(directory, 'map.png'), 'cached map')
        world = { 'id' => id, 'name' => id, 'directory' => directory, 'created_at' => id }
        database.add_world(world)
        GameSession.new(world.merge('database_path' => File.join(root, 'survive', 'worlds.sqlite3'))).perform('tick')
        world
      end
      yield manager, database, worlds
    end
  end

  def test_deletion_removes_only_selected_world_records_and_files
    with_worlds do |manager, database, worlds|
      deleted, retained = worlds
      path = File.join(deleted['directory'], 'world.json')
      db = SQLite3::Database.new(File.join(File.dirname(manager.worlds_directory), 'worlds.sqlite3'))
      db.execute('INSERT INTO legacy_imports (path) VALUES (?)', path)
      db.close
      assert manager.delete!(deleted)
      refute File.exist?(deleted['directory'])
      assert File.file?(File.join(retained['directory'], 'map.png'))
      assert_nil database.load_state(deleted['id'])
      refute_nil database.load_state(retained['id'])
      assert database.legacy_imported?(path)
      db = SQLite3::Database.new(File.join(File.dirname(manager.worlds_directory), 'worlds.sqlite3'))
      assert_equal 0, db.get_first_value('SELECT count(*) FROM subchunks WHERE world_id = ?', deleted['id'])
      assert_operator db.get_first_value('PRAGMA freelist_count'), :<=, 1
      db.close
    end
  end

  def test_deletion_rejects_mismatched_paths_and_rolls_back_on_cleanup_failure
    with_worlds do |manager, database, worlds|
      victim, other = worlds
      assert_raises(RuntimeError) { manager.delete!(victim.merge('directory' => other['directory'])) }
      FileUtils.stub(:remove_entry_secure, ->(*) { raise Errno::EACCES, 'test' }) do
        assert_raises(Errno::EACCES) { manager.delete!(victim) }
      end
      assert_equal 2, manager.worlds.size
      refute_nil database.load_state(victim['id'])
      assert File.exist?(victim['directory'])
    end
  end
end
