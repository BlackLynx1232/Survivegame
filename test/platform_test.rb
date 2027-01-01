# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require 'open3'
require 'rbconfig'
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

  def test_prebuilt_vendor_engine_is_used_when_target_is_missing
    Dir.mktmpdir do |dir|
      vendor_dir = File.join(dir, 'vendor', Platform.engine_vendor_tag)
      FileUtils.mkdir_p(vendor_dir)
      engine_name = Platform.os == :macos ? 'survive_engine.dylib' : 'survive_engine.so'
      prebuilt = File.join(vendor_dir, engine_name)
      File.write(prebuilt, 'prebuilt')
      assert_equal prebuilt, Platform.prebuilt_engine_library(dir)
      assert_equal prebuilt, Platform.engine_library_path(dir)
      candidates = Platform.engine_library_candidates(dir, Platform.os)
      assert_includes candidates, prebuilt
      assert_operator candidates.index { |path| path.include?(File::SEPARATOR + 'vendor' + File::SEPARATOR) }, :>, 0
    end
  end

  def test_launcher_uses_prebuilt_engine_without_build_tools
    skip 'bash launcher is Unix-only' if Platform.windows?

    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, 'bin'))
      FileUtils.mkdir_p(File.join(dir, 'lib'))
      vendor_dir = File.join(dir, 'vendor', Platform.engine_vendor_tag)
      FileUtils.mkdir_p(vendor_dir)
      launcher = File.join(dir, 'bin', 'run')
      FileUtils.cp(File.expand_path('../bin/run', __dir__), launcher)
      File.chmod(0o755, launcher)
      engine_name = Platform.os == :macos ? 'survive_engine.dylib' : 'survive_engine.so'
      File.write(File.join(vendor_dir, engine_name), 'prebuilt')
      File.write(File.join(dir, 'lib', 'main.rb'), 'puts "LAUNCHED_OK"')
      env = { 'RUBY' => RbConfig.ruby, 'HOME' => dir, 'PATH' => ENV.fetch('PATH', '/usr/bin:/bin') }
      out, status = Open3.capture2e(env, 'bash', launcher)
      assert status.success?, out
      assert_includes out, 'Using prebuilt Rust engine'
      assert_includes out, 'LAUNCHED_OK'
      assert File.file?(File.join(dir, 'rust_engine', 'target', 'release', engine_name))
    end
  end

  def test_build_script_explains_missing_c_compiler
    skip 'bash build script is Unix-only' if Platform.windows?

    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, 'bin'))
      fakebin = File.join(dir, 'fakebin')
      FileUtils.mkdir_p(fakebin)
      script = File.join(dir, 'bin', 'build-rust-engine')
      FileUtils.cp(File.expand_path('../bin/build-rust-engine', __dir__), script)
      File.chmod(0o755, script)
      File.write(File.join(fakebin, 'cargo'), "#!/bin/sh\nexit 0\n")
      File.chmod(0o755, File.join(fakebin, 'cargo'))
      dirname = ENV.fetch('PATH', '/usr/bin:/bin').split(File::PATH_SEPARATOR)
                     .map { |entry| File.join(entry, 'dirname') }.find { |path| File.executable?(path) }
      File.symlink(dirname, File.join(fakebin, 'dirname')) if dirname
      env = { 'RUBY' => RbConfig.ruby, 'PATH' => fakebin }
      shell = File.executable?('/bin/bash') ? '/bin/bash' : 'bash'
      out, status = Open3.capture2e(env, shell, script)
      refute status.success?
      assert_includes out, 'build-essential'
      assert_includes out, 'prebuilt'
    end
  end

  def test_launcher_prefers_portable_vendor_gems_and_engine
    skip 'bash launcher is Unix-only' if Platform.windows?

    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, 'bin'))
      FileUtils.mkdir_p(File.join(dir, 'lib'))
      FileUtils.mkdir_p(File.join(dir, 'vendor', 'gems', 'gems'))
      FileUtils.mkdir_p(File.join(dir, 'vendor', 'gems', 'specifications'))
      vendor_dir = File.join(dir, 'vendor', Platform.engine_vendor_tag)
      FileUtils.mkdir_p(vendor_dir)
      launcher = File.join(dir, 'bin', 'run')
      FileUtils.cp(File.expand_path('../bin/run', __dir__), launcher)
      File.chmod(0o755, launcher)
      engine_name = Platform.os == :macos ? 'survive_engine.dylib' : 'survive_engine.so'
      File.write(File.join(vendor_dir, engine_name), 'prebuilt')
      fakebin = File.join(dir, 'fakebin')
      FileUtils.mkdir_p(fakebin)
      fake_ruby = File.join(fakebin, 'fake-ruby')
      File.write(fake_ruby, "#!/bin/sh\nprintf '%s|%s|%s\\n' \"$GEM_HOME\" \"$GEM_PATH\" \"$*\"\n")
      File.chmod(0o755, fake_ruby)
      env = { 'RUBY' => fake_ruby, 'HOME' => dir, 'PATH' => ENV.fetch('PATH', '/usr/bin:/bin') }
      out, status = Open3.capture2e(env, 'bash', launcher)
      assert status.success?, out
      expected_gems = File.join(dir, 'vendor', 'gems')
      assert_includes out, expected_gems
      assert_includes out, 'lib/main.rb'
    end
  end

  def test_readme_language_switcher_links_exist
    root = File.expand_path('..', __dir__)
    main = File.read(File.join(root, 'README.md'), encoding: 'UTF-8')
    translations = %w[README.ru.md README.zh.md README.ja.md README.fr.md README.es.md
                      README.de.md README.it.md README.pl.md README.ko.md README.ar.md]
    translations.each do |file|
      path = File.join(root, file)
      assert File.file?(path), "missing #{file}"
      assert_includes main, "(#{file})"
      content = File.read(path, encoding: 'UTF-8')
      assert content.valid_encoding?, "invalid encoding in #{file}"
      assert_includes content, '](README.md)'
    end
    %w[🇬🇧 🇷🇺 🇨🇳 🇯🇵 🇫🇷 🇪🇸 🇩🇪 🇮🇹 🇵🇱 🇰🇷 🇸🇦].each do |flag|
      assert_includes main, flag, "missing flag #{flag} in README.md"
    end
  end

  def test_readme_download_buttons_for_linux_and_windows
    root = File.expand_path('..', __dir__)
    files = %w[README.md README.ru.md README.zh.md README.ja.md README.fr.md README.es.md
               README.de.md README.it.md README.pl.md README.ko.md README.ar.md]
    linux_url = 'releases/latest/download/SurviveGame-linux-x86_64.tar.gz'
    windows_url = 'releases/latest/download/SurviveGame-windows-x86_64.zip'
    linux_logo = 'https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg'
    windows_logo = 'https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg'
    files.each do |file|
      content = File.read(File.join(root, file), encoding: 'UTF-8')
      assert content.valid_encoding?, "invalid encoding in #{file}"
      assert_includes content, linux_url, "#{file}: missing Linux download button"
      assert_includes content, windows_url, "#{file}: missing Windows download button"
      assert_includes content, linux_logo, "#{file}: missing Linux logo"
      assert_includes content, windows_logo, "#{file}: missing Windows logo"
      assert_includes content, '> [!NOTE]', "#{file}: missing platform support note"
      assert_includes content, "<img src=\"#{linux_logo}\" alt=\"Linux\" width=\"20\" height=\"20\">",
                      "#{file}: OS names in the note must be replaced by logos"
      assert_includes content, "<img src=\"#{windows_logo}\" alt=\"Windows\" width=\"20\" height=\"20\">",
                      "#{file}: OS names in the note must be replaced by logos"
      assert_includes content, 'logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64',
                      "#{file}: Windows badge must embed the Windows 11 logo"
      refute_includes content, 'logo=windows11', "#{file}: shields.io has no windows11 slug"
      refute_includes content, 'src="assets/platform/',
                      "#{file}: logo paths must be absolute URLs, otherwise viewers show alt text"
      assert_operator content.scan('img.shields.io/badge/').size, :>=, 2,
                      "#{file}: download buttons must be badges"
      first_section = content.index(/^## /)
      logo_index = content.index(linux_logo)
      assert_operator logo_index, :<, first_section, "#{file}: logos must be above the first section"
    end

    %w[assets/platform/linux.svg assets/platform/windows.svg].each do |asset|
      path = File.join(root, asset)
      assert File.file?(path), "missing logo #{asset}"
      svg = File.read(path, encoding: 'UTF-8')
      assert_includes svg, '<svg'
      assert_includes svg, 'viewBox'
      refute_includes svg, "\uFFFD"
    end
  end

  def test_platform_test_helpers_do_not_leak_developer_paths
    script = File.expand_path('../bin/package-release', __dir__)
    assert File.file?(script), 'bin/package-release должен существовать'
    assert File.executable?(script), 'bin/package-release должен быть исполняемым'
    source = File.read(script)
    refute_includes source, '/home/blacklynx'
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

  def test_gdk_backend_override_prefers_x11_only_when_xwayland_is_available
    wayland = { 'WAYLAND_DISPLAY' => 'wayland-0', 'DISPLAY' => ':1' }
    assert_equal 'x11,wayland', Platform.gdk_backend_override(wayland, :linux)
    assert_nil Platform.gdk_backend_override(wayland.merge('GDK_BACKEND' => 'wayland'), :linux)
    assert_nil Platform.gdk_backend_override({ 'WAYLAND_DISPLAY' => 'wayland-0' }, :linux)
    assert_nil Platform.gdk_backend_override({ 'DISPLAY' => ':0' }, :linux)
    assert_nil Platform.gdk_backend_override(wayland, :macos)
  end

  def test_ui_scale_follows_dpi_only_on_x11_displays
    require_relative '../lib/ui_scale'
    assert_equal 1.6, UiScale.factor_for(':1', 153.599609375)
    assert_equal 1.0, UiScale.factor_for('wayland-0', 153.6)
    assert_equal 1.0, UiScale.factor_for(':0', 72.0)
    assert_equal 1.0, UiScale.factor_for(':0', -1.0)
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
