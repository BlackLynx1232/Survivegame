# frozen_string_literal: true

require 'json'
require 'zlib'
require_relative 'survive_engine'

module SubchunkStorage
  CHUNK_SIZE = 8
  SUBCHUNK_SIZE = 4
  FORMAT = 1
  MARKER = '_subchunk_storage'
  FIELDS = %w[entities hostiles mining fires boats drops water shoreline snow_tracks tents].freeze

  module_function

  def key(x, y)
    cx = x.div(CHUNK_SIZE)
    cy = y.div(CHUNK_SIZE)
    [cx, cy, (y % CHUNK_SIZE).div(SUBCHUNK_SIZE) * 2 + (x % CHUNK_SIZE).div(SUBCHUNK_SIZE)]
  end

  def local_subchunk(local)
    (local / CHUNK_SIZE).div(SUBCHUNK_SIZE) * 2 + (local % CHUNK_SIZE).div(SUBCHUNK_SIZE)
  end

  def entry_key(entry)
    x, y = entry.is_a?(Array) ? entry : entry.values_at('x', 'y')
    key(x, y)
  end

  def split(state, chunk_cache: {}, payload_cache: {})
    global = state.dup
    records = Hash.new { |hash, k| hash[k] = {} }
    orders = {}
    FIELDS.each do |field|
      next unless global.key?(field)

      orders[field] = []
      entries = global.delete(field)
      raise ArgumentError, 'too many subchunk entries' if entries.length > 1_000_000

      entries.each do |entry|
        k = entry_key(entry)
        (records[k][field] ||= []) << entry
        last = orders[field].last
        if last && last[0, 3] == k
          last[3] += 1
        else
          orders[field] << [*k, 1]
        end
      end
    end
    state.fetch('generated_chunks', []).each do |cx, cy|
      4.times { |sub| records[[cx, cy, sub]] }
    end
    cached = global.delete('cached_chunks')
    used_chunks = {}
    cache_order = cached&.map do |chunk|
      cx = chunk.fetch('x')
      cy = chunk.fetch('y')
      4.times { |sub| records[[cx, cy, sub]] }
      cache_key = [cx, cy]
      fingerprint = JSON.generate(chunk)
      previous = chunk_cache[cache_key]
      if previous && previous[0] == fingerprint
        parts, template = previous[1], previous[2]
      else
        parts = Hash.new { |hash, k| hash[k] = {} }
        template = split_cached_chunk(chunk, parts)
        chunk_cache[cache_key] = [fingerprint, parts, template]
      end
      used_chunks[cache_key] = true
      parts.each { |k, values| records[k].merge!(values) }
      template
    end
    chunk_cache.delete_if { |k, _| !used_chunks.key?(k) }
    records.keys.each do |cx, cy, _sub|
      4.times { |sub| records[[cx, cy, sub]] }
    end
    global[MARKER] = { 'version' => FORMAT, 'orders' => orders, 'cached' => cache_order }
    payloads = records.to_h do |k, value|
      json = JSON.generate(value)
      raise ArgumentError, 'subchunk data too large' if json.bytesize > 2_000_000

      previous = payload_cache[k]
      payload = if previous && previous[0] == json
                  previous[1]
                else
                  Zlib::Deflate.deflate(json, Zlib::BEST_SPEED)
                end
      payload_cache[k] = [json, payload]
      [k, payload]
    end
    payload_cache.delete_if { |k, _| !records.key?(k) }
    [global, payloads]
  end

  def split_cached_chunk(chunk, records)
    cx, cy = chunk.values_at('x', 'y')
    hex = chunk.fetch('data')
    raise ArgumentError, 'invalid cached chunk encoding' unless hex.is_a?(String) && hex.length.even? &&
      hex.length <= 2_000_000 && hex.match?(/\A[0-9a-fA-F]*\z/)

    raw = inflate([hex].pack('H*'), 1_000_000)
    raise ArgumentError, 'invalid cached chunk' if raw.bytesize < 8

    count = raw.unpack1('V')
    end_entities = 4 + count
    raise ArgumentError, 'invalid cached entity count' if end_entities + 4 > raw.bytesize

    animals = chunk.fetch('animals', [])
    animal_index = 0
    raw.byteslice(4, count).bytes.each_with_index do |record, index|
      animal = nil
      if record >> 6 == 3 && !animals.empty?
        animal = animals.fetch(animal_index)
        animal_index += 1
      end
      (records[[cx, cy, local_subchunk(record & 63)]]['cached_entities'] ||= []) << [index, record, animal]
    end
    raise ArgumentError, 'invalid cached animal count' unless animals.empty? || animal_index == animals.length

    mining_count = raw.byteslice(end_entities, 4).unpack1('V')
    raise ArgumentError, 'invalid cached mining count' unless end_entities + 4 + mining_count * 2 == raw.bytesize

    raw.byteslice(end_entities + 4, mining_count * 2).bytes.each_slice(2).with_index do |(local, hits), index|
      raise ArgumentError, 'invalid cached mining position' unless local < 64

      (records[[cx, cy, local_subchunk(local)]]['cached_mining'] ||= []) << [index, local, hits]
    end
    chunk.fetch('iron_ore', []).each_with_index do |local, index|
      raise ArgumentError, 'invalid cached iron position' unless local.is_a?(Integer) && local.between?(0, 63)

      (records[[cx, cy, local_subchunk(local)]]['cached_iron'] ||= []) << [index, local]
    end
    chunk.fetch('coal_ore', []).each_with_index do |local, index|
      raise ArgumentError, 'invalid cached coal position' unless local.is_a?(Integer) && local.between?(0, 63)

      (records[[cx, cy, local_subchunk(local)]]['cached_coal'] ||= []) << [index, local]
    end
    chunk.fetch('canopy_snow', []).each_with_index do |pair, index|
      unless pair.is_a?(Array) && pair.length == 2 && pair[0].is_a?(Integer) && pair[0].between?(0, 63) &&
             pair[1].is_a?(Integer) && pair[1].between?(0, 255)
        raise ArgumentError, 'invalid cached canopy snow'
      end
      (records[[cx, cy, local_subchunk(pair[0])]]['cached_canopy'] ||= []) << [index, pair[0], pair[1]]
    end
    chunk.fetch('fallen_leaves', []).each_with_index do |leaf, index|
      unless leaf.is_a?(Hash) && leaf['x'].is_a?(Integer) && leaf['y'].is_a?(Integer) &&
             %w[yellow orange red].include?(leaf['color']) && leaf['born'].is_a?(Integer) && leaf['born'] >= 0
        raise ArgumentError, 'invalid cached fallen leaf'
      end
      local_x = leaf['x'] - cx * CHUNK_SIZE
      local_y = leaf['y'] - cy * CHUNK_SIZE
      unless local_x.between?(0, CHUNK_SIZE - 1) && local_y.between?(0, CHUNK_SIZE - 1)
        raise ArgumentError, 'invalid cached fallen leaf'
      end
      local = local_y * CHUNK_SIZE + local_x
      (records[[cx, cy, local_subchunk(local)]]['cached_leaves'] ||= []) << [index, local, leaf]
    end
    chunk.fetch('tree_colors', []).each_with_index do |(local, color), index|
      raise ArgumentError, 'invalid cached tree color' unless local.is_a?(Integer) &&
        local.between?(0, 63) && %w[yellow orange red].include?(color)

      (records[[cx, cy, local_subchunk(local)]]['cached_tree_colors'] ||= []) << [index, local, color]
    end
    chunk.fetch('snow_tracks', []).each_with_index do |track, index|
      unless track.is_a?(Hash) && track['x'].is_a?(Integer) && track['y'].is_a?(Integer)
        raise ArgumentError, 'invalid cached snow track'
      end
      local_x = track['x'] - cx * CHUNK_SIZE
      local_y = track['y'] - cy * CHUNK_SIZE
      unless local_x.between?(0, CHUNK_SIZE - 1) && local_y.between?(0, CHUNK_SIZE - 1)
        raise ArgumentError, 'invalid cached snow track'
      end
      local = local_y * CHUNK_SIZE + local_x
      (records[[cx, cy, local_subchunk(local)]]['cached_snow'] ||= []) << [index, local, track]
    end
    chunk.reject { |field, _| %w[data animals iron_ore coal_ore tree_colors snow_tracks
                                 canopy_snow fallen_leaves].include?(field) }
         .merge('_animals_present' => chunk.key?('animals'), '_iron_present' => chunk.key?('iron_ore'),
                '_coal_present' => chunk.key?('coal_ore'),
                '_tree_colors_present' => chunk.key?('tree_colors'),
                '_canopy_present' => chunk.key?('canopy_snow'),
                '_leaves_present' => chunk.key?('fallen_leaves'),
                '_snow_present' => chunk.key?('snow_tracks'))
  end

  def join(global, rows)
    global = global.dup
    metadata = global.delete(MARKER)
    raise ArgumentError, 'unsupported subchunk format' unless metadata.is_a?(Hash) && metadata['version'] == FORMAT

    records = rows.to_h do |cx, cy, sub, payload|
      raise ArgumentError, 'invalid subchunk index' unless sub.is_a?(Integer) && sub.between?(0, 3)

      [[cx, cy, sub], JSON.parse(inflate(payload, 2_000_000))]
    end
    global.fetch('generated_chunks', []).each do |cx, cy|
      4.times { |sub| records.fetch([cx, cy, sub]) }
    end
    offsets = Hash.new(0)
    metadata.fetch('orders').each do |field, runs|
      raise ArgumentError, 'invalid subchunk field' unless FIELDS.include?(field)

      global[field] = []
      runs.each do |cx, cy, sub, count|
        raise ArgumentError, 'invalid subchunk order' unless count.is_a?(Integer) && count.between?(1, 1_000_000) &&
          global[field].length + count <= 1_000_000

        k = [cx, cy, sub]
        entries = records.fetch(k).fetch(field)
        count.times do
          offset = offsets[[k, field]]
          offsets[[k, field]] += 1
          entry = entries.fetch(offset)
          raise ArgumentError, 'misplaced subchunk entry' unless entry_key(entry) == k

          global[field] << entry
        end
      end
    end
    records.each do |k, record|
      FIELDS.each do |field|
        next unless record.key?(field)

        raise ArgumentError, 'unreferenced subchunk entries' unless offsets[[k, field]] == record.fetch(field).length
      end
    end
    cached = metadata.fetch('cached')
    global['cached_chunks'] = cached.map { |chunk| join_cached_chunk(chunk, records) } unless cached.nil?
    global
  end

  def join_cached_chunk(template, records)
    chunk = template.dup
    animals_present = chunk.delete('_animals_present')
    iron_present = chunk.delete('_iron_present')
    coal_present = chunk.delete('_coal_present')
    tree_colors_present = chunk.delete('_tree_colors_present')
    canopy_present = chunk.delete('_canopy_present')
    leaves_present = chunk.delete('_leaves_present')
    snow_present = chunk.delete('_snow_present')
    cx, cy = chunk.values_at('x', 'y')
    parts = 4.times.map { |sub| records.fetch([cx, cy, sub]) }
    parts.each_with_index do |part, sub|
      part.fetch('cached_entities', []).each do |entry|
        raise ArgumentError, 'misplaced cached entity' unless local_subchunk(entry.fetch(1) & 63) == sub
      end
      %w[cached_mining cached_iron cached_coal cached_canopy cached_leaves cached_tree_colors cached_snow].each do |field|
        part.fetch(field, []).each do |entry|
          local = entry.fetch(1)
          raise ArgumentError, 'misplaced cached record' unless local.is_a?(Integer) &&
            local.between?(0, 63) && local_subchunk(local) == sub
        end
      end
    end
    entities = parts.flat_map { |part| part.fetch('cached_entities', []) }.sort_by(&:first)
    mining = parts.flat_map { |part| part.fetch('cached_mining', []) }.sort_by(&:first)
    iron = parts.flat_map { |part| part.fetch('cached_iron', []) }.sort_by(&:first)
    coal = parts.flat_map { |part| part.fetch('cached_coal', []) }.sort_by(&:first)
    canopy = parts.flat_map { |part| part.fetch('cached_canopy', []) }.sort_by(&:first)
    leaves = parts.flat_map { |part| part.fetch('cached_leaves', []) }.sort_by(&:first)
    tree_colors = parts.flat_map { |part| part.fetch('cached_tree_colors', []) }.sort_by(&:first)
    snow = parts.flat_map { |part| part.fetch('cached_snow', []) }.sort_by(&:first)
    [entities, mining, iron, coal, canopy, leaves, tree_colors, snow].each do |entries|
      raise ArgumentError, 'invalid cached subchunk order' unless entries.each_with_index.all? { |entry, i| entry[0] == i }
    end
    raw = [entities.length].pack('V') + entities.map { |entry| entry.fetch(1) }.pack('C*') +
          [mining.length].pack('V') + mining.flat_map { |entry| entry.drop(1) }.pack('C*')
    chunk['data'] = SurviveEngine.compress_chunk_data(raw.unpack1('H*'))
    chunk['animals'] = entities.filter_map { |entry| entry[2] } if animals_present
    chunk['iron_ore'] = iron.map { |entry| entry.fetch(1) } if iron_present
    chunk['coal_ore'] = coal.map { |entry| entry.fetch(1) } if coal_present
    chunk['canopy_snow'] = canopy.map { |entry| entry.drop(1) } if canopy_present
    chunk['fallen_leaves'] = leaves.map { |entry| entry.fetch(2) } if leaves_present
    chunk['tree_colors'] = tree_colors.map { |entry| entry.drop(1) } if tree_colors_present
    chunk['snow_tracks'] = snow.map { |entry| entry.fetch(2) } if snow_present
    chunk
  end

  def inflate(compressed, limit)
    inflater = Zlib::Inflate.new
    output = +''.b
    compressed.bytes.each_slice(256) do |slice|
      output << inflater.inflate(slice.pack('C*'))
      raise ArgumentError, 'subchunk data too large' if output.bytesize > limit
    end
    output << inflater.finish
    raise ArgumentError, 'subchunk data too large' if output.bytesize > limit

    output
  ensure
    inflater&.close
  end
end
