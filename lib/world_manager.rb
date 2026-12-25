# frozen_string_literal: true

require 'json'
require 'fileutils'
require 'securerandom'
require 'time'
require 'digest'
require_relative 'survive_engine'
require_relative 'save_database'

class WorldManager
  def initialize(data_home: ENV.fetch('XDG_DATA_HOME', File.join(Dir.home, '.local', 'share')))
    @worlds_directory = File.join(data_home, 'survive', 'worlds')
    FileUtils.mkdir_p(@worlds_directory)
    @database_path = File.join(data_home, 'survive', 'worlds.sqlite3')
    @database = SaveDatabase.new(@database_path)
    import_legacy_worlds
  end

  attr_reader :worlds_directory

  def worlds
    @database.worlds.map { |world| world.merge('database_path' => @database_path) }
  end

  def create!(settings:, season:, month:, start_time:, season_durations:, day_durations:)
    seed = settings[:seed] == 'Случайный' ? SecureRandom.hex(12) : settings[:seed].to_s
    seed = "world-#{seed}" if settings[:seed] == 'Случайный'
    world_number = worlds.length + 1
    name = "Мир #{world_number}"
    raise ArgumentError, 'Ключ генерации слишком длинный' if seed.bytesize > 256
    id = SecureRandom.hex(8)
    world_directory = File.join(@worlds_directory, id)
    FileUtils.mkdir_p(world_directory)

    settings_payload = {
      seed: seed,
      game_mode: settings[:game_mode],
      difficulty: settings[:difficulty],
      world_type: settings[:world_type],
      structures: settings.fetch(:structures, true) ? true : false,
      bonus_chest: settings.fetch(:bonus_chest, false) ? true : false,
      season: season,
      month: month,
      start_time: start_time,
      tree_resources: settings[:tree_resources],
      food_resources: settings[:food_resources],
      mineral_resources: settings[:mineral_resources],
      friendly_mobs: settings[:friendly_mobs],
      hostile_mobs: settings[:hostile_mobs]
    }.transform_keys(&:to_s)
    generated = JSON.parse(SurviveEngine.generate_world(
      JSON.generate(settings_payload),
      world_directory,
      name
    ))
    metadata = {
      'id' => id,
      'name' => name,
      'created_at' => Time.now.utc.iso8601,
      'seed' => seed,
      'generation_seed' => Digest::SHA256.digest(seed).unpack1('Q>'),
      'directory' => world_directory,
      'map_path' => generated.fetch('map_path'),
      'character_path' => generated.fetch('character_path'),
      'chunk_paths' => generated.fetch('chunk_paths'),
      'settings' => settings_payload.merge(
        'season_durations' => season_durations,
        'day_durations' => day_durations,
        'keep_inventory' => settings.fetch(:keep_inventory, false)
      )
    }
    @database.add_world(metadata)
    metadata.merge('database_path' => @database_path)
  end

  def update!(id, name:, keep_inventory:)
    raise ArgumentError, 'Название мира не может быть пустым' if name.strip.empty?
    raise ArgumentError, 'Название мира слишком длинное' if name.strip.length > 64
    raise ArgumentError, 'Название мира содержит недопустимые символы' if name.match?(/[[:cntrl:]]/)
    raise ArgumentError, 'Invalid keep inventory setting' unless [true, false].include?(keep_inventory)

    world = @database.worlds.find { |entry| entry.fetch('id') == id }
    raise 'World not found' unless world

    world['name'] = name.strip
    world['settings'] ||= {}
    world['settings']['keep_inventory'] = keep_inventory
    @database.update_world(world)
    world.merge('database_path' => @database_path)
  end

  def delete!(world)
    stored = @database.worlds.find { |entry| entry.fetch('id') == world.fetch('id') }
    raise 'World not found' unless stored

    directory = File.expand_path(stored.fetch('directory'))
    root = File.expand_path(@worlds_directory)
    raise 'Invalid world directory' unless File.dirname(directory) == root &&
      File.expand_path(world.fetch('directory')) == directory

    @database.delete_world(stored.fetch('id')) do
      FileUtils.remove_entry_secure(directory) if File.exist?(directory) || File.symlink?(directory)
    end
    true
  end

  private

  def import_legacy_worlds
    Dir.glob(File.join(@worlds_directory, '*', 'world.json')).each do |path|
      next if @database.legacy_imported?(path)

      world = JSON.parse(File.read(path))
      state_path = File.join(File.dirname(path), 'game-state.json')
      state = File.file?(state_path) ? JSON.parse(File.read(state_path)) : nil
      @database.import_world(path, world, state)
    rescue JSON::ParserError, KeyError => error
      raise "Cannot import world metadata #{path}: #{error.message}"
    end
  end
end
