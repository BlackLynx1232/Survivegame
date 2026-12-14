# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'timeout'
require 'glimmer-dsl-libui'
require_relative '../lib/game_session'
require_relative '../lib/worlds_menu'

class AsyncPersistenceTest < Minitest::Test
  def with_session
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      session = GameSession.new(world)
      yield world, session, SaveDatabase.new(File.join(dir, 'save.sqlite3'))
    end
  end

  def block_first_write(session)
    entered = Queue.new
    release = Queue.new
    writes = Queue.new
    database = session.instance_variable_get(:@database)
    original = database.method(:write_state)
    database.define_singleton_method(:write_state) do |id, state|
      writes << [Thread.current, state]
      if entered.empty? && !instance_variable_defined?(:@test_write_entered)
        @test_write_entered = true
        entered << true
        release.pop
      end
      original.call(id, state)
    end
    [entered, release, writes]
  end

  def wait(queue)
    Timeout.timeout(10) { queue.pop }
  end

  def test_changes_are_nonblocking_coalesced_and_saved_in_order
    with_session do |world, session, store|
      entered, release, writes = block_first_write(session)
      begin
        assert session.select_hotbar(1)
        wait(entered)
        assert session.select_hotbar(2)
        assert session.select_hotbar(3)
        assert_equal 0, JSON.parse(store.send(:read_state, world['id'])).dig('inventory_layout', 'selected_hotbar')
        release << true
        assert session.save
        first_thread, first = wait(writes)
        _, last = wait(writes)
        refute_equal Thread.current, first_thread
        refute first_thread.alive?
        assert first.frozen?
        assert_equal [1, 3], [first, last].map { |state| state.dig('inventory_layout', 'selected_hotbar') }
        assert writes.empty?
        assert_equal session.state, JSON.parse(store.load_state(world['id']))
      ensure
        release << true
        session.save
      end
    end
  end

  def test_opening_same_world_waits_for_pending_write_and_supersedes_old_session
    with_session do |world, session, _store|
      entered, release, = block_first_write(session)
      begin
        session.select_hotbar(4)
        wait(entered)
        opened = Queue.new
        thread = Thread.new { opened << GameSession.new(world) }
        release << true
        reopened = wait(opened)
        thread.value
        assert_equal 4, reopened.inventory_layout['selected_hotbar']
        assert_raises(IOError) { session.select_hotbar(5) }
        reopened.close
      ensure
        release << true
      end
    end
  end

  def test_delete_waits_for_pending_write_and_prevents_resurrection
    with_session do |world, session, store|
      entered, release, writes = block_first_write(session)
      begin
        session.select_hotbar(4)
        wait(entered)
        deleted = Queue.new
        thread = Thread.new { store.delete_world(world['id']); deleted << true }
        release << true
        wait(deleted)
        thread.value
        worker, = wait(writes)
        refute worker.alive?
        assert_nil store.load_state(world['id'])
        assert_raises(IOError) { session.select_hotbar(5) }
        assert_raises(IOError) { session.save }
        assert_nil store.load_state(world['id'])
      ensure
        release << true
      end
    end
  end

  def test_close_flushes_and_rejects_later_changes
    with_session do |world, session, store|
      session.select_hotbar(7)
      assert session.close
      assert_equal 7, JSON.parse(store.load_state(world['id'])).dig('inventory_layout', 'selected_hotbar')
      assert_raises(IOError) { session.select_hotbar(8) }
    end
  end

  def test_failed_write_retains_newer_snapshot_until_explicit_retry
    with_session do |world, session, store|
      entered = Queue.new
      release = Queue.new
      database = session.instance_variable_get(:@database)
      original = database.method(:write_state)
      database.define_singleton_method(:write_state) do |id, state|
        unless instance_variable_defined?(:@test_failed_write)
          @test_failed_write = true
          entered << true
          release.pop
          raise IOError, 'simulated disk failure'
        end
        original.call(id, state)
      end
      begin
        session.select_hotbar(1)
        wait(entered)
        session.select_hotbar(6)
        release << true
        error = assert_raises(IOError) { session.save }
        assert_equal 'simulated disk failure', error.message
        assert_raises(IOError) { session.check_save }
        assert_raises(IOError) { session.select_hotbar(7) }
        assert_raises(IOError) { store.delete_world(world['id']) }
        assert_equal 6, session.inventory_layout['selected_hotbar']
        assert session.retry_save
        assert_equal session.state, JSON.parse(store.load_state(world['id']))
      ensure
        release << true
      end

      def test_paused_game_reports_failure_and_retries_without_losing_state
        with_session do |world, session, store|
          database = session.instance_variable_get(:@database)
          original = database.method(:write_state)
          database.define_singleton_method(:write_state) do |id, state|
            unless instance_variable_defined?(:@test_failure)
              @test_failure = true
              raise IOError, 'disk full'
            end
            original.call(id, state)
          end
          session.select_hotbar(4)
          assert_raises(IOError) { session.save }

          menu = WorldsMenu.new
          menu.instance_variable_set(:@screen, :game)
          menu.instance_variable_set(:@game_overlay, :pause)
          menu.instance_variable_set(:@game_session, session)
          menu.update_game(10)
          assert_equal :save_error, menu.instance_variable_get(:@game_overlay)
          assert_equal 'disk full', menu.instance_variable_get(:@save_error_message)
          menu.handle_key(ext_key: :escape)
          assert_equal :save_error, menu.instance_variable_get(:@game_overlay)
          menu.send(:retry_background_save)
          assert_equal :pause, menu.instance_variable_get(:@game_overlay)
          assert_equal session.state, JSON.parse(store.load_state(world.fetch('id')))
          session.close
        end
      end
    end
  end
end
