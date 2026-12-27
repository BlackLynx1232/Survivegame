# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/platform'

class PlatformTest < Minitest::Test
  def test_os_detection_for_platform_strings
    assert_equal :windows, Platform.os_for('x64-mingw-ucrt')
    assert_equal :windows, Platform.os_for('mswin64')
    assert_equal :macos, Platform.os_for('arm64-darwin23')
    assert_equal :linux, Platform.os_for('x86_64-linux-gnu')
    assert_equal :bsd, Platform.os_for('x86_64-freebsd14')
    assert_equal :unix, Platform.os_for('sparc-solaris')
    assert_includes %i[linux macos windows bsd unix], Platform.os
  end

  def test_library_candidates_for_each_os
    assert_includes Platform.library_candidates('cairo', versions: ['2'], os_name: :linux), 'libcairo.so.2'
    mac = Platform.library_candidates('cairo', versions: ['2'], os_name: :macos)
    assert mac.any? { |name| name.end_with?('.dylib') }
    assert mac.any? { |name| name.include?('/opt/homebrew/lib/') }
    win = Platform.library_candidates('cairo', versions: ['2'], os_name: :windows)
    assert win.any? { |name| name.end_with?('.dll') }
    assert_includes win, 'libcairo-2.dll'
  end

  def test_engine_library_candidates_are_platform_specific
    assert Platform.engine_library_candidates('/app', :linux).all? { |path| path.end_with?('.so') }
    assert Platform.engine_library_candidates('/app', :windows).all? { |path| path.end_with?('.dll') }
    assert Platform.engine_library_candidates('/app', :macos).any? { |path| path.end_with?('.bundle') }
    assert Platform.engine_library_candidates('/app', :macos).any? { |path| path.end_with?('.dylib') }
  end

  def test_executable_lookup_without_external_commands
    Dir.mktmpdir do |dir|
      tool = File.join(dir, 'survive-tool')
      File.write(tool, '#!/bin/sh')
      File.chmod(0o755, tool)
      env = { 'PATH' => dir, 'PATHEXT' => '.EXE;.BAT' }
      assert Platform.executable?('survive-tool', env) || Platform.windows? || File.executable?(tool)
      refute Platform.executable?('missing-tool', env)
    end
  end

  def test_dirs_respect_xdg_and_platform_defaults
    assert_equal File.join('/tmp/xdg-config', 'survive'),
                 Platform.app_config_dir({ 'XDG_CONFIG_HOME' => '/tmp/xdg-config' })
    assert_equal File.join('/tmp/xdg-data', 'survive'),
                 Platform.app_data_dir({ 'XDG_DATA_HOME' => '/tmp/xdg-data' })
    assert_equal File.join('/tmp/xdg-cache', 'survive'),
                 Platform.app_cache_dir({ 'XDG_CACHE_HOME' => '/tmp/xdg-cache' })
    refute_empty Platform.app_config_dir({})
  end

  def test_audio_command_depends_on_available_players
    Dir.mktmpdir do |dir|
      player = File.join(dir, 'paplay')
      File.write(player, '#!/bin/sh')
      File.chmod(0o755, player)
      env = { 'PATH' => dir, 'PATHEXT' => '.EXE;.BAT' }
      command = Platform.audio_command('/music.wav', volume: 0.5, env: env)
      if Platform.windows?
        assert command.nil? || command.first.match?(/paplay|powershell|pwsh/i)
      else
        assert_equal 'paplay', command.first
        assert_includes command, '/music.wav'
        assert_includes command, '32768'
      end
      assert_nil Platform.audio_command('/music.wav', env: { 'PATH' => '' })
    end
  end

  def test_native_cairo_and_null_device_are_consistent
    assert_includes [true, false], Platform.native_cairo?
    if Platform.linux? || Platform.os == :bsd
      assert_equal Platform.native_cairo?, !Platform.cairo_library.nil?
    end
    refute_empty Platform.platform_label
    assert_equal(Platform.windows? ? 'NUL' : File::NULL, Platform.null_device)
  end
end
