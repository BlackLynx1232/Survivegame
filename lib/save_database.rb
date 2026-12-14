# frozen_string_literal: true

require 'sqlite3'
require 'json'
require 'fileutils'
require 'monitor'
require_relative 'subchunk_storage'

class SaveDatabase
  # One ordered writer per database/world, shared by all SaveDatabase instances.
  # A pending full snapshot supersedes older pending snapshots, but never a write
  # already in progress. Readers and destructive operations are barriers.
  class StateWriter
    def initialize
      @gate = Monitor.new
      @mutex = Mutex.new
      @changed = ConditionVariable.new
      @generation = 0
      @pending = nil
      @working = false
      @error = nil
    end

    def open_session
      @gate.synchronize do
        flush
        @generation += 1
        yield @generation
      end
    end

    def enqueue(token, database, id, state)
      @gate.synchronize do
        validate!(token)
        @mutex.synchronize do
          raise @error if @error

          previous = @pending
          @pending = [database, id, state]
          begin
            start_worker unless @working
          rescue Exception
            @pending = previous
            raise
          end
        end
      end
    end

    def check(token)
      @gate.synchronize do
        validate!(token)
        @mutex.synchronize { raise @error if @error }
      end
    end

    def flush(token = nil)
      @gate.synchronize do
        validate!(token) if token
        worker, error = @mutex.synchronize do
          @changed.wait(@mutex) while @working
          [@thread, @error]
        end
        worker&.join
        @thread = nil
        raise error if error
      end
      true
    end

    def retry_failed(token)
      @gate.synchronize do
        validate!(token)
        @mutex.synchronize do
          @changed.wait(@mutex) while @working
          if @error
            @error = nil
            start_worker if @pending
          end
        end
        flush(token)
      end
    end

    def close(token)
      @gate.synchronize do
        flush(token)
        @generation += 1
      end
      true
    end

    def barrier
      @gate.synchronize do
        flush
        yield
      end
    end

    def invalidate
      @gate.synchronize { @generation += 1 }
    end

    private

    def validate!(token)
      raise IOError, 'Game session is closed or superseded' unless token == @generation
    end

    # Called with @mutex held. Connections and split caches are used by the
    # worker only while writing; no SQLite connection crosses thread boundaries.
    def start_worker
      @working = true
      @thread = Thread.new do
        loop do
          job = @mutex.synchronize do
            if @pending
              item = @pending
              @pending = nil
              item
            else
              @working = false
              @changed.broadcast
              nil
            end
          end
          break unless job

          begin
            job[0].send(:write_state, job[1], job[2])
          # Wake barriers even if the worker terminates abnormally, retaining
          # the latest accepted snapshot for an explicit retry.
          rescue Exception => error
            @mutex.synchronize do
              @pending ||= job
              @error = error
              @working = false
              @changed.broadcast
            end
            break
          end
        end
      end
    rescue Exception
      @working = false
      raise
    end
  end

  @writers = {}
  @writers_mutex = Mutex.new

  def self.writer(path, id)
    @writers_mutex.synchronize { @writers[[path, id]] ||= StateWriter.new }
  end

  def initialize(path)
    @path = File.expand_path(path)
    @chunk_cache = {}
    @payload_cache = {}
    @cache_mutex = Mutex.new
    FileUtils.mkdir_p(File.dirname(path))
    with_db do |db|
      db.execute_batch(<<~SQL)
        CREATE TABLE IF NOT EXISTS worlds (
          id TEXT PRIMARY KEY,
          metadata TEXT NOT NULL,
          created_at TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS game_states (
          world_id TEXT PRIMARY KEY,
          state TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS legacy_imports (
          path TEXT PRIMARY KEY
        );
        CREATE TABLE IF NOT EXISTS subchunks (
          world_id TEXT NOT NULL,
          chunk_x INTEGER NOT NULL,
          chunk_y INTEGER NOT NULL,
          quadrant INTEGER NOT NULL CHECK (quadrant BETWEEN 0 AND 3),
          payload BLOB NOT NULL,
          PRIMARY KEY (world_id, chunk_x, chunk_y, quadrant)
        );
      SQL
    end
  end

  def worlds
    with_db { |db| db.execute('SELECT metadata FROM worlds ORDER BY created_at DESC').map { |row| JSON.parse(row[0]) } }
  end

  def add_world(world)
    with_db do |db|
      db.execute('INSERT INTO worlds (id, metadata, created_at) VALUES (?, ?, ?)',
                 [world.fetch('id'), JSON.generate(world), world.fetch('created_at')])
    end
  end

  def legacy_imported?(path)
    with_db { |db| !db.get_first_value('SELECT 1 FROM legacy_imports WHERE path = ?', path).nil? }
  end

  def import_world(path, world, legacy_state = nil)
    with_db do |db|
      db.transaction do
        unless db.get_first_value('SELECT 1 FROM legacy_imports WHERE path = ?', path)
          existing = db.get_first_value('SELECT metadata FROM worlds WHERE id = ?', world.fetch('id'))
          if existing && JSON.parse(existing).fetch('directory') != world.fetch('directory')
            raise "Duplicate world ID while importing #{path}"
          end
          db.execute('INSERT OR IGNORE INTO worlds (id, metadata, created_at) VALUES (?, ?, ?)',
                     [world.fetch('id'), JSON.generate(world), world.fetch('created_at', '')])
          if legacy_state
            db.execute('INSERT OR IGNORE INTO game_states (world_id, state) VALUES (?, ?)',
                       [world.fetch('id'), JSON.generate(legacy_state)])
          end
          db.execute('INSERT INTO legacy_imports (path) VALUES (?)', path)
        end
      end
    end
  end

  def delete_world(id)
    writer(id).barrier do
      with_db do |db|
        db.transaction(:immediate) do
          db.execute('DELETE FROM subchunks WHERE world_id = ?', id)
          db.execute('DELETE FROM game_states WHERE world_id = ?', id)
          db.execute('DELETE FROM worlds WHERE id = ?', id)
          yield if block_given?
        end
        writer(id).invalidate
        db.execute('VACUUM')
      end
      @cache_mutex.synchronize do
        @chunk_cache.clear
        @payload_cache.clear
      end
    end
  end

  def update_world(world)
    with_db do |db|
      db.execute('UPDATE worlds SET metadata = ? WHERE id = ?', [JSON.generate(world), world.fetch('id')])
      raise "World not found: #{world.fetch('id')}" if db.changes.zero?
    end
  end

  def load_state(id)
    writer(id).barrier { read_state(id) }
  end

  def partitioned?(id)
    writer(id).barrier do
      with_db do |db|
        state = db.get_first_value('SELECT state FROM game_states WHERE world_id = ?', id)
        state && JSON.parse(state).key?(SubchunkStorage::MARKER)
      end
    end
  end

  def open_session(id, &block)
    writer(id).open_session(&block)
  end

  def enqueue_state(id, token, state)
    writer(id).enqueue(token, self, id, state)
  end

  def check_save(id, token)
    writer(id).check(token)
  end

  def flush_state(id, token)
    writer(id).flush(token)
  end

  def retry_state(id, token)
    writer(id).retry_failed(token)
  end

  def close_session(id, token)
    writer(id).close(token)
  end

  def save_state(id, state)
    writer(id).barrier { write_state(id, state) }
  end

  private

  def writer(id)
    SaveDatabase.writer(@path, id)
  end

  def read_state(id)
    with_db do |db|
      db.transaction(:deferred) do
        state = db.get_first_value('SELECT state FROM game_states WHERE world_id = ?', id)
        if state
          parsed = JSON.parse(state)
          if parsed.key?(SubchunkStorage::MARKER)
            rows = db.execute('SELECT chunk_x, chunk_y, quadrant, payload FROM subchunks WHERE world_id = ?', id)
            state = JSON.generate(SubchunkStorage.join(parsed, rows))
          end
        end
        state
      end
    end
  end

  def write_state(id, state)
    @cache_mutex.synchronize { write_state_locked(id, state) }
  end

  def write_state_locked(id, state)
    global, records = SubchunkStorage.split(state, chunk_cache: @chunk_cache, payload_cache: @payload_cache)
    with_db do |db|
      db.transaction(:immediate) do
        existing = db.execute('SELECT chunk_x, chunk_y, quadrant, payload FROM subchunks WHERE world_id = ?', id)
                     .to_h { |cx, cy, sub, payload| [[cx, cy, sub], payload] }
        (existing.keys - records.keys).each do |cx, cy, sub|
          db.execute('DELETE FROM subchunks WHERE world_id = ? AND chunk_x = ? AND chunk_y = ? AND quadrant = ?',
                     [id, cx, cy, sub])
        end
        records.each do |(cx, cy, sub), payload|
          next if existing[[cx, cy, sub]] == payload

          db.execute('INSERT INTO subchunks (world_id, chunk_x, chunk_y, quadrant, payload) VALUES (?, ?, ?, ?, ?) ' \
                     'ON CONFLICT(world_id, chunk_x, chunk_y, quadrant) DO UPDATE SET payload = excluded.payload',
                     [id, cx, cy, sub, SQLite3::Blob.new(payload)])
        end
        db.execute('INSERT INTO game_states (world_id, state) VALUES (?, ?) ' \
                   'ON CONFLICT(world_id) DO UPDATE SET state = excluded.state', [id, JSON.generate(global)])
      end
    end
  end

  def with_db
    db = SQLite3::Database.new(@path)
    # SQLite's native busy timeout can hold Ruby's VM lock while another Ruby
    # thread needs it to finish its transaction. Sleeping in a Ruby busy handler
    # lets that thread run and still bounds waits on external processes.
    busy_since = nil
    db.busy_handler do |attempt|
      busy_since = Process.clock_gettime(Process::CLOCK_MONOTONIC) if attempt.zero?
      if Process.clock_gettime(Process::CLOCK_MONOTONIC) - busy_since >= 5
        false
      else
        sleep 0.01
        true
      end
    end
    yield db
  ensure
    db&.close
  end
end
