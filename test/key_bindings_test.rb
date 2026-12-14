# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/key_bindings'

class KeyBindingsTest < Minitest::Test
  def test_swap_persistence_and_arrow_fallback
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'controls.json')
      controls = KeyBindings.new(path: path)
      controls.assign('up', 's')
      loaded = KeyBindings.new(path: path)
      assert_equal 's', loaded.bindings.fetch('up')
      assert_equal 'w', loaded.bindings.fetch('down')
      assert_equal 'up', loaded.action_for('up')
      assert_raises(ArgumentError) { loaded.assign('up', 'escape') }
      assert_equal 's', KeyBindings.new(path: path).bindings.fetch('up')
    end
  end

  def test_invalid_file_is_not_overwritten
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'controls.json')
      File.write(path, '{"up":"w"}')
      assert_raises(ArgumentError) { KeyBindings.new(path: path) }
      assert_equal '{"up":"w"}', File.read(path)
      File.write(path, 'not json')
      assert_raises(JSON::ParserError) { KeyBindings.new(path: path) }
      assert_equal 'not json', File.read(path)
    end
  end

  def test_old_bindings_get_an_unused_inventory_key
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'controls.json')
      old = KeyBindings::DEFAULTS.reject { |action, _| action == 'inventory' }
      old['up'] = 'z'
      File.write(path, JSON.generate(old))
      controls = KeyBindings.new(path: path)
      assert_equal 'z', controls.bindings.fetch('up')
      refute_includes old.values, controls.bindings.fetch('inventory')
      assert_equal old, JSON.parse(File.read(path))
      controls.assign('inventory', 'x')
      assert_equal 'x', KeyBindings.new(path: path).bindings.fetch('inventory')
    end
  end

  def test_default_old_bindings_migrate_without_changing_other_keys
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'controls.json')
      old = KeyBindings::DEFAULTS.merge('inventory' => 'i', 'gather' => 'e')
      File.write(path, JSON.generate(old))
      controls = KeyBindings.new(path: path)
      assert_equal 'e', controls.bindings.fetch('inventory')
      assert_equal 'i', controls.bindings.fetch('gather')
      assert_equal old.except('inventory', 'gather'), controls.bindings.except('inventory', 'gather')
    end
  end
end
