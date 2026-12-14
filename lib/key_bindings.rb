# frozen_string_literal: true

require 'json'
require 'fileutils'
require 'tempfile'

class KeyBindings
  DEFAULTS = {
    'up' => 'w', 'down' => 's', 'left' => 'a', 'right' => 'd',
    'gather' => 'i', 'eat' => 'f', 'craft' => 'c', 'inventory' => 'e'
  }.freeze
  ARROWS = %w[up down left right].freeze

  attr_reader :bindings

  def initialize(path: File.join(ENV.fetch('XDG_CONFIG_HOME', File.join(Dir.home, '.config')), 'survive', 'controls.json'))
    @path = path
    @bindings = File.exist?(path) ? JSON.parse(File.read(path)) : DEFAULTS.dup
    if @bindings.is_a?(Hash) && @bindings.keys.sort == (DEFAULTS.keys - ['inventory']).sort
      available = (['i', 'e'] + ('a'..'z').to_a).find { |key| !@bindings.value?(key) }
      if @bindings['gather'] == 'e'
        @bindings['gather'] = available
        @bindings['inventory'] = 'e'
      else
        @bindings['inventory'] = @bindings.value?('e') ? available : 'e'
      end
    end
    if @bindings.is_a?(Hash) && @bindings['gather'] == 'e' && @bindings['inventory'] == 'i'
      @bindings['gather'], @bindings['inventory'] = 'i', 'e'
    end
    unless @bindings.is_a?(Hash) && @bindings.keys.sort == DEFAULTS.keys.sort &&
           @bindings.values.all? { |key| valid_key?(key) } &&
           @bindings.values.uniq.size == @bindings.size
      raise ArgumentError, "Invalid control bindings: #{path}"
    end
  end

  def action_for(key)
    @bindings.key(key) || (ARROWS.include?(key) ? key : nil)
  end

  def assign(action, key)
    raise ArgumentError, 'Invalid action or key' unless @bindings.key?(action) && valid_key?(key)

    updated = @bindings.dup
    old_key = updated.fetch(action)
    previous_action = updated.key(key)
    updated[previous_action] = old_key if previous_action
    updated[action] = key
    FileUtils.mkdir_p(File.dirname(@path))
    Tempfile.create(['controls-', '.tmp'], File.dirname(@path)) do |file|
      file.write(JSON.generate(updated))
      file.flush
      file.fsync
      File.rename(file.path, @path)
    end
    @bindings = updated
  end

  private

  def valid_key?(key)
    key.is_a?(String) && key.match?(/\A[a-z0-9]\z/)
  end
end
