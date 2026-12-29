# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/game_session'

class SubchunkSaveTest < Minitest::Test
  def test_tree_colors_survive_cached_chunks_and_database_reload
    with_world do |world, session, store, _path|
      state = copy(session.state)
      trees = state.fetch('entities').select { |entity| entity['kind'] == 'tree' }
      assert_operator trees.length, :>, 3
      assert_equal %w[orange red yellow], trees.map { |tree| tree.fetch('autumn_color') }.uniq.sort
      tree = trees.first
      chosen = (['red', 'orange', 'yellow'] - [tree.fetch('autumn_color')]).first
      tree['autumn_color'] = chosen
      position = tree.values_at('x', 'y')
      state['mining'] = [{ 'x' => position[0], 'y' => position[1], 'hits' => 2 }]
      state['x'] = -100
      state['y'] = 100
      moved = JSON.parse(SurviveEngine.game_action(JSON.generate(state), 'inspect'))
      chunk = moved.fetch('cached_chunks').find { |entry| [entry['x'], entry['y']] == position.map { |coord| coord.div(8) } }
      refute_nil chunk
      local = position[1] % 8 * 8 + position[0] % 8
      assert_includes chunk.fetch('tree_colors'), [local, chosen]
      moved['inventory_layout'] = session.inventory_layout
      moved['world_seconds'] = session.state.fetch('world_seconds')
      store.save_state(world['id'], moved)
      loaded = JSON.parse(store.load_state(world['id']))
      assert_equal moved, loaded
      loaded['x'] = 16
      loaded['y'] = 8
      restored = JSON.parse(SurviveEngine.game_action(JSON.generate(loaded), 'inspect'))
      restored_tree = restored.fetch('entities').find { |entity| entity['kind'] == 'tree' && entity.values_at('x', 'y') == position }
      assert_equal chosen, restored_tree.fetch('autumn_color')
      assert_includes restored.fetch('mining'), { 'x' => position[0], 'y' => position[1], 'hits' => 2 }
      store.save_state(world['id'], restored.merge('inventory_layout' => session.inventory_layout,
                                                  'world_seconds' => session.state.fetch('world_seconds')))
      assert_equal chosen, GameSession.new(world).state.fetch('entities').find { |e| e['kind'] == 'tree' && e.values_at('x', 'y') == position }.fetch('autumn_color')
    end
  end

  def test_legacy_trees_receive_stable_colors_without_losing_cached_data
    with_world do |_world, session, _store, _path|
      old = copy(session.state)
      old['entities'].each { |entity| entity.delete('autumn_color') }
      old['x'] = -100
      old['y'] = 100
      migrated = JSON.parse(SurviveEngine.game_action(JSON.generate(old), 'inspect'))
      migrated.fetch('cached_chunks').each { |chunk| chunk.delete('tree_colors') }
      migrated['entities'].each { |entity| entity.delete('autumn_color') }
      migrated['x'] = 16
      migrated['y'] = 8
      a = JSON.parse(SurviveEngine.game_action(JSON.generate(migrated), 'inspect'))
      b = JSON.parse(SurviveEngine.game_action(JSON.generate(migrated), 'inspect'))
      trees_a = a.fetch('entities').select { |entity| entity['kind'] == 'tree' }
      assert trees_a.all? { |tree| %w[yellow orange red].include?(tree['autumn_color']) }
      assert_equal trees_a, b.fetch('entities').select { |entity| entity['kind'] == 'tree' }
    end
  end

  def test_invalid_cached_tree_colors_are_rejected
    with_world do |_world, session, _store, _path|
      state = copy(session.state)
      state['x'] = -100
      state['y'] = 100
      state = JSON.parse(SurviveEngine.game_action(JSON.generate(state), 'inspect'))
      chunk = state.fetch('cached_chunks').find { |entry| entry.fetch('tree_colors', []).any? }
      refute_nil chunk
      local, = chunk.fetch('tree_colors').first
      empty_local = (0...64).find { |position| chunk.fetch('tree_colors').none? { |entry| entry.first == position } }
      refute_nil empty_local
      chunk['tree_colors'] << [local, 'red']
      assert_raises(ArgumentError) { SurviveEngine.game_action(JSON.generate(state), 'inspect') }
      chunk['tree_colors'] = [[local, 'blue']]
      assert_raises(ArgumentError) { SurviveEngine.game_action(JSON.generate(state), 'inspect') }
      chunk['tree_colors'] = [[64, 'red']]
      assert_raises(ArgumentError) { SurviveEngine.game_action(JSON.generate(state), 'inspect') }
      chunk['tree_colors'] = [[empty_local, 'red']]
      assert_raises(ArgumentError) { SurviveEngine.game_action(JSON.generate(state), 'inspect') }
    end
  end

  def with_world
    Dir.mktmpdir do |dir|
      world = { 'id' => '000000000000007b', 'directory' => dir }
      session = GameSession.new(world)
      path = File.join(dir, 'save.sqlite3')
      yield world, session, SaveDatabase.new(path), path
    end
  end

  def connection(path)
    db = SQLite3::Database.new(path)
    yield db
  ensure
    db&.close
  end

  def copy(state)
    JSON.parse(JSON.generate(state))
  end

  def test_snow_tracks_are_partitioned_by_subchunks_and_only_changed_are_written
    with_world do |world, session, store, path|
      state = copy(session.state)
      state['snow'] = { 'depth' => 1.0 }
      state['snow_tracks'] = [
        { 'x' => 17, 'y' => 8, 'd' => 0, 'k' => 0, 't' => 10, 'o' => 0 },
        { 'x' => 22, 'y' => 8, 'd' => 0, 'k' => 1, 't' => 11, 'o' => 1 },
        { 'x' => 22, 'y' => 13, 'd' => 2, 'k' => 0, 't' => 12, 'o' => 0 }
      ]
      store.save_state(world['id'], state)
      connection(path) do |db|
        global = JSON.parse(db.get_first_value('SELECT state FROM game_states WHERE world_id = ?', world['id']))
        refute global.key?('snow_tracks'), 'следы не должны писаться в глобальную строку'
        assert_equal 1.0, global.dig('snow', 'depth')
        marker = global.fetch(SubchunkStorage::MARKER)
        assert marker.fetch('orders').key?('snow_tracks')
        rows = db.execute('SELECT chunk_x, chunk_y, quadrant, payload FROM subchunks WHERE world_id = ?', world['id'])
        containing = rows.select do |_, _, _, payload|
          JSON.parse(Zlib::Inflate.inflate(payload)).key?('snow_tracks')
        end
        assert_equal [[2, 1, 0], [2, 1, 1], [2, 1, 3]].sort,
                     containing.map { |cx, cy, quadrant, _| [cx, cy, quadrant] }.sort
        stored = containing.flat_map do |_, _, _, payload|
          JSON.parse(Zlib::Inflate.inflate(payload)).fetch('snow_tracks')
        end
        assert_equal state.fetch('snow_tracks').sort_by { |track| track.values_at('x', 'y') },
                     stored.sort_by { |track| track.values_at('x', 'y') }
      end
      loaded = GameSession.new(world)
      assert_equal state.fetch('snow_tracks'), loaded.state.fetch('snow_tracks')
      assert_equal 1.0, loaded.state.dig('snow', 'depth')

      before = nil
      connection(path) do |db|
        before = db.execute('SELECT chunk_x, chunk_y, quadrant, payload FROM subchunks WHERE world_id = ?', world['id'])
                   .to_h { |cx, cy, quadrant, payload| [[cx, cy, quadrant], payload] }
      end
      changed = copy(loaded.state)
      changed.fetch('snow_tracks').first['d'] = 1
      store.save_state(world['id'], changed)
      connection(path) do |db|
        after = db.execute('SELECT chunk_x, chunk_y, quadrant, payload FROM subchunks WHERE world_id = ?', world['id'])
                  .to_h { |cx, cy, quadrant, payload| [[cx, cy, quadrant], payload] }
        changed_keys = after.keys.select { |key| before[key] != after[key] }
        assert_equal [[2, 1, 0]], changed_keys, 'должен обновиться только подчанк изменённого следа'
      end
    end
  end

  def test_cached_chunk_coal_ore_is_split_into_subchunk_rows
    state = JSON.parse(SurviveEngine.new_game(123))
    state['cached_chunks'] = [{
      'x' => 2, 'y' => 1,
      'data' => SurviveEngine.compress_chunk_data('0000000000000000'),
      'coal_ore' => [9, 44]
    }]
    global, payloads = SubchunkStorage.split(state)
    template = global.fetch(SubchunkStorage::MARKER).fetch('cached').first
    refute template.key?('coal_ore')
    rows = payloads.map { |(cx, cy, sub), payload| [cx, cy, sub, payload] }
    restored = SubchunkStorage.join(global, rows)
    assert_equal [9, 44], restored.fetch('cached_chunks').first.fetch('coal_ore')
    parsed = payloads.transform_values { |payload| JSON.parse(Zlib::Inflate.inflate(payload)) }
    containing = parsed.select { |_, value| value.key?('cached_coal') }.keys.sort
    assert_equal [[2, 1, 0], [2, 1, 3]], containing
  end

  def test_tents_are_split_and_restored_by_subchunks
    state = JSON.parse(SurviveEngine.new_game(123))
    state['tents'] = [{ 'x' => 17, 'y' => 8 }, { 'x' => 22, 'y' => 13 }]
    global, payloads = SubchunkStorage.split(state)
    refute global.key?('tents')
    rows = payloads.map { |(cx, cy, sub), payload| [cx, cy, sub, payload] }
    restored = SubchunkStorage.join(global, rows)
    assert_equal state['tents'], restored['tents']
  end

  def test_cached_chunk_canopy_snow_and_fallen_leaves_split_into_subchunk_rows
    state = JSON.parse(SurviveEngine.new_game(123))
    leaves = [
      { 'x' => 17, 'y' => 8, 'color' => 'red', 'born' => 10 },
      { 'x' => 22, 'y' => 13, 'color' => 'yellow', 'born' => 12 }
    ]
    state['cached_chunks'] = [{
      'x' => 2, 'y' => 1,
      'data' => SurviveEngine.compress_chunk_data('0000000000000000'),
      'canopy_snow' => [[9, 128], [44, 255]],
      'fallen_leaves' => leaves
    }]
    global, payloads = SubchunkStorage.split(state)
    template = global.fetch(SubchunkStorage::MARKER).fetch('cached').first
    refute template.key?('canopy_snow')
    refute template.key?('fallen_leaves')
    rows = payloads.map { |(cx, cy, sub), payload| [cx, cy, sub, payload] }
    restored = SubchunkStorage.join(global, rows)
    chunk = restored.fetch('cached_chunks').first
    assert_equal [[9, 128], [44, 255]], chunk.fetch('canopy_snow')
    assert_equal leaves, chunk.fetch('fallen_leaves')
    parsed = payloads.transform_values { |payload| JSON.parse(Zlib::Inflate.inflate(payload)) }
    containing = parsed.select { |_, value| value.key?('cached_canopy') && value.key?('cached_leaves') }.keys.sort
    assert_equal [[2, 1, 0], [2, 1, 3]], containing
  end

  def test_cached_chunk_snow_tracks_are_split_into_subchunk_rows
    state = JSON.parse(SurviveEngine.new_game(123))
    state['cached_chunks'] = [{
      'x' => 2, 'y' => 1,
      'data' => SurviveEngine.compress_chunk_data('0000000000000000'),
      'snow_tracks' => [
        { 'x' => 17, 'y' => 8, 'd' => 0, 'k' => 0, 't' => 5, 'o' => 1 },
        { 'x' => 22, 'y' => 13, 'd' => 2, 'k' => 1, 't' => 6, 'o' => 0 }
      ]
    }]
    global, payloads = SubchunkStorage.split(state)
    template = global.fetch(SubchunkStorage::MARKER).fetch('cached').first
    refute template.key?('snow_tracks')
    rows = payloads.map { |(cx, cy, sub), payload| [cx, cy, sub, payload] }
    restored = SubchunkStorage.join(global, rows)
    assert_equal state.fetch('cached_chunks').first.fetch('snow_tracks'),
                 restored.fetch('cached_chunks').first.fetch('snow_tracks')
    parsed = payloads.transform_values { |payload| JSON.parse(Zlib::Inflate.inflate(payload)) }
    containing = parsed.select { |_, value| value.key?('cached_snow') }.keys.sort
    assert_equal [[2, 1, 0], [2, 1, 3]], containing
  end

  def test_only_changed_quadrant_is_updated_and_negative_coordinates_work
    with_world do |world, session, store, path|
      state = copy(session.state)
      state['entities'] = [
        { 'kind' => 'tree', 'x' => -8, 'y' => -8 },
        { 'kind' => 'stone', 'x' => -4, 'y' => -8 },
        { 'kind' => 'tree', 'x' => -8, 'y' => -4 },
        { 'kind' => 'stone', 'x' => -4, 'y' => -4 }
      ]
      store.save_state(world['id'], state)
      connection(path) do |db|
        db.execute_batch(<<~SQL)
          CREATE TABLE changes (operation TEXT, x INTEGER, y INTEGER, quadrant INTEGER);
          CREATE TRIGGER sub_update AFTER UPDATE ON subchunks BEGIN
            INSERT INTO changes VALUES ('update', NEW.chunk_x, NEW.chunk_y, NEW.quadrant);
          END;
          CREATE TRIGGER sub_insert AFTER INSERT ON subchunks BEGIN
            INSERT INTO changes VALUES ('insert', NEW.chunk_x, NEW.chunk_y, NEW.quadrant);
          END;
          CREATE TRIGGER sub_delete AFTER DELETE ON subchunks BEGIN
            INSERT INTO changes VALUES ('delete', OLD.chunk_x, OLD.chunk_y, OLD.quadrant);
          END;
        SQL
        assert_equal 4, db.get_first_value('SELECT count(*) FROM subchunks WHERE chunk_x = -1 AND chunk_y = -1')
      end
      state['entities'].delete_at(0)
      state['mining'] = [{ 'x' => -4, 'y' => -8, 'hits' => 1 }]
      store.save_state(world['id'], state)
      connection(path) do |db|
        assert_equal [['update', -1, -1, 0], ['update', -1, -1, 1]],
                     db.execute('SELECT * FROM changes ORDER BY quadrant')
        db.execute('DELETE FROM changes')
      end
      assert_equal state, JSON.parse(store.load_state(world['id']))
      store.save_state(world['id'], state)
      connection(path) { |db| assert_empty db.execute('SELECT * FROM changes') }
    end
  end

  def test_hostiles_round_trip_and_update_only_their_subchunk
    with_world do |world, session, store, path|
      state = copy(session.state)
      state['hostiles'] = [{ 'id' => 1, 'kind' => 'vampire', 'x' => 17, 'y' => 8, 'health' => 9 }]
      state['next_hostile_id'] = 2
      store.save_state(world['id'], state)
      connection(path) do |db|
        db.execute_batch(<<~SQL)
          CREATE TABLE changes (x INTEGER, y INTEGER, quadrant INTEGER);
          CREATE TRIGGER hostile_update AFTER UPDATE ON subchunks BEGIN
            INSERT INTO changes VALUES (NEW.chunk_x, NEW.chunk_y, NEW.quadrant);
          END;
        SQL
      end
      state['hostiles'][0]['health'] = 8
      store.save_state(world['id'], state)
      assert_equal state, JSON.parse(store.load_state(world['id']))
      connection(path) { |db| assert_equal [[2, 1, 0]], db.execute('SELECT * FROM changes') }
    end
  end

  def test_cached_chunk_round_trip_and_empty_subchunks
    with_world do |world, session, store, path|
      state = copy(session.state)
      state['x'] = -100
      state['y'] = 100
      state = JSON.parse(SurviveEngine.game_action(JSON.generate(state), 'inspect'))
      state['inventory_layout'] = session.inventory_layout
      state['world_seconds'] = session.state.fetch('world_seconds')
      state['snow'] = copy(session.state.fetch('snow'))
      state['snow_tracks'] = copy(session.state.fetch('snow_tracks'))
      refute_empty state.fetch('cached_chunks')
      store.save_state(world['id'], state)
      assert_equal state, JSON.parse(store.load_state(world['id']))
      connection(path) do |db|
        global = JSON.parse(db.get_first_value('SELECT state FROM game_states WHERE world_id = ?', world['id']))
        refute global.key?('cached_chunks')
        refute global.key?('entities')
        state.fetch('cached_chunks').each do |chunk|
          assert_equal 4, db.get_first_value('SELECT count(*) FROM subchunks WHERE world_id = ? AND chunk_x = ? AND chunk_y = ?',
                                             [world['id'], chunk['x'], chunk['y']])
        end
      end
      reloaded = GameSession.new(world)
      assert_equal state, reloaded.state
      state['x'] = 16
      state['y'] = 8
      expected = JSON.parse(SurviveEngine.game_action(JSON.generate(state), 'inspect'))
      state = JSON.parse(store.load_state(world['id']))
      state['x'] = 16
      state['y'] = 8
      assert_equal expected, JSON.parse(SurviveEngine.game_action(JSON.generate(state), 'inspect'))
    end
  end

  def test_mining_updates_only_the_affected_subchunk
    with_world do |world, session, store, path|
      state = copy(session.state)
      state['entities'] = [{ 'kind' => 'tree', 'x' => 17, 'y' => 8 }]
      store.save_state(world['id'], state)
      session = GameSession.new(world)
      connection(path) do |db|
        db.execute_batch(<<~SQL)
          CREATE TABLE changes (x INTEGER, y INTEGER, quadrant INTEGER);
          CREATE TRIGGER sub_update AFTER UPDATE ON subchunks BEGIN
            INSERT INTO changes VALUES (NEW.chunk_x, NEW.chunk_y, NEW.quadrant);
          END;
          CREATE TRIGGER sub_insert AFTER INSERT ON subchunks BEGIN
            INSERT INTO changes VALUES (NEW.chunk_x, NEW.chunk_y, NEW.quadrant);
          END;
          CREATE TRIGGER sub_delete AFTER DELETE ON subchunks BEGIN
            INSERT INTO changes VALUES (OLD.chunk_x, OLD.chunk_y, OLD.quadrant);
          END;
        SQL
      end
      session.perform('mine:17:8')
      session.save
      connection(path) { |db| assert_equal [[2, 1, 0]], db.execute('SELECT * FROM changes') }
      assert_equal session.state, GameSession.new(world).state
    end
  end

  def test_legacy_snapshot_is_migrated_only_after_validation
    with_world do |world, session, store, path|
      valid = copy(session.state)
      connection(path) do |db|
        db.execute('DELETE FROM subchunks')
        db.execute('UPDATE game_states SET state = ?', JSON.generate(valid))
      end
      refute store.partitioned?(world['id'])
      assert_equal valid, GameSession.new(world).state
      assert store.partitioned?(world['id'])

      corrupt = copy(valid)
      corrupt['health'] = 1000
      serialized = JSON.generate(corrupt)
      connection(path) do |db|
        db.execute('DELETE FROM subchunks')
        db.execute('UPDATE game_states SET state = ?', serialized)
      end
      assert_raises(ArgumentError) { GameSession.new(world) }
      connection(path) do |db|
        assert_equal serialized, db.get_first_value('SELECT state FROM game_states WHERE world_id = ?', world['id'])
        assert_equal 0, db.get_first_value('SELECT count(*) FROM subchunks')
      end
    end
  end

  def test_invalid_cached_legacy_chunk_is_not_rewritten
    with_world do |world, session, store, path|
      state = copy(session.state)
      state['x'] = 100
      state['y'] = 100
      state = JSON.parse(SurviveEngine.game_action(JSON.generate(state), 'inspect'))
      state['inventory_layout'] = session.inventory_layout
      state.fetch('cached_chunks').first['data'] = '00'
      serialized = JSON.generate(state)
      connection(path) do |db|
        db.execute('DELETE FROM subchunks')
        db.execute('UPDATE game_states SET state = ?', serialized)
      end
      assert_raises(ArgumentError) { GameSession.new(world) }
      assert_equal serialized, store.load_state(world['id'])
      refute store.partitioned?(world['id'])
    end
  end

  def test_failed_write_rolls_back_global_and_subchunk_changes
    with_world do |world, session, store, path|
      before = store.load_state(world['id'])
      changed = copy(session.state)
      changed['entities'].shift
      changed['health'] = 42
      connection(path) do |db|
        db.execute_batch(<<~SQL)
          CREATE TRIGGER reject_state BEFORE UPDATE ON game_states BEGIN
            SELECT RAISE(ABORT, 'disk error');
          END;
        SQL
      end
      assert_raises(SQLite3::ConstraintException) { store.save_state(world['id'], changed) }
      assert_equal JSON.parse(before), JSON.parse(store.load_state(world['id']))
      session.select_hotbar(1)
      assert_raises(SQLite3::ConstraintException) { session.save }
      assert_raises(SQLite3::ConstraintException) { store.load_state(world['id']) }
      assert_equal JSON.parse(before), JSON.parse(store.send(:read_state, world['id']))
      connection(path) { |db| db.execute('DROP TRIGGER reject_state') }
      session.retry_save
      assert_equal session.state, JSON.parse(store.load_state(world['id']))
    end
  end

  def test_delete_is_isolated_and_missing_subchunk_is_an_error
    with_world do |world, session, store, path|
      other = '000000000000007c'
      store.save_state(other, copy(session.state))
      store.delete_world(world['id'])
      assert_nil store.load_state(world['id'])
      refute_nil store.load_state(other)
      connection(path) do |db|
        assert_equal 0, db.get_first_value('SELECT count(*) FROM subchunks WHERE world_id = ?', world['id'])
        chunk = session.state.fetch('generated_chunks').first
        db.execute('DELETE FROM subchunks WHERE world_id = ? AND chunk_x = ? AND chunk_y = ? AND quadrant = 0',
                   [other, *chunk])
      end
      assert_raises(KeyError) { store.load_state(other) }
    end
  end
end
