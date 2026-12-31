# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require 'open3'

# Полноценные приложения и vendor-сборки для разных ОС: Windows (.exe),
# macOS (.app) и Linux (исполняемый файл SurviveGame).
class PlatformAppsTest < Minitest::Test
  ROOT = File.expand_path('..', __dir__)

  def pe_machine(path)
    data = File.binread(path)
    assert_equal 'MZ', data[0, 2], "#{path} должен быть PE-файлом"
    pe_offset = data[0x3c, 4].unpack1('V')
    assert_equal "PE\0\0".b, data[pe_offset, 4], "#{path}: нет PE-заголовка"
    data[pe_offset + 4, 2].unpack1('v')
  end

  def test_windows_launchers_are_real_pe_applications_for_both_architectures
    x64 = File.join(ROOT, 'vendor', 'windows-x86_64', 'SurviveGame.exe')
    arm64 = File.join(ROOT, 'vendor', 'windows-arm64', 'SurviveGame.exe')
    assert File.file?(x64), 'нет лаунчера для Windows x86_64'
    assert File.file?(arm64), 'нет лаунчера для Windows ARM64'
    assert_equal 0x8664, pe_machine(x64), 'SurviveGame.exe должен быть x86_64'
    assert_equal 0xAA64, pe_machine(arm64), 'SurviveGame.exe (arm64) должен быть ARM64'
    assert_operator File.size(x64), :>, 10_000
  end

  def test_windows_launcher_source_starts_run_bat
    source = File.read(File.join(ROOT, 'bin', 'launcher-windows.c'), encoding: 'UTF-8')
    assert_includes source, 'WinMain'
    assert_includes source, 'bin\\\\run.bat'
    assert_includes source, 'CreateProcessW'
    assert File.file?(File.join(ROOT, 'bin', 'build-windows-launcher.bat'))
  end

  def test_macos_icon_is_valid_icns_with_png_payloads
    path = File.join(ROOT, 'assets', 'AppIcon.icns')
    data = File.binread(path)
    assert_equal 'icns', data[0, 4]
    assert_equal data.bytesize, data[4, 4].unpack1('N'), 'длина ICNS должна совпадать с файлом'
    offset = 8
    types = []
    while offset < data.bytesize
      type = data[offset, 4]
      length = data[offset + 4, 4].unpack1('N')
      payload = data[offset + 8, length - 8]
      assert_operator length, :>, 8
      assert_equal "\x89PNG".b, payload[0, 4], "#{type}: ожидается PNG-полезная нагрузка"
      types << type
      offset += length
    end
    assert_equal data.bytesize, offset, 'блоки ICNS должны покрывать файл целиком'
    assert_includes types, 'ic07'
    assert_includes types, 'ic09'
  end

  def test_windows_engine_library_is_prebuilt_pe_dll
    dll = File.join(ROOT, 'vendor', 'windows-x86_64', 'survive_engine.dll')
    assert File.file?(dll), 'нет предсобранного движка для Windows'
    assert_equal 0x8664, pe_machine(dll), 'survive_engine.dll должен быть x86_64'
    assert_includes File.binread(dll), 'Init_survive_engine'
    assert_operator File.size(dll), :>, 1_000_000
  end

  def test_windows_cross_packaging_and_wine_launcher_are_wired
    package = File.join(ROOT, 'bin', 'package-release-windows')
    wine_launcher = File.join(ROOT, 'bin', 'run-wine')
    assert File.executable?(package), 'bin/package-release-windows должен быть исполняемым'
    assert File.executable?(wine_launcher), 'bin/run-wine должен быть исполняемым'
    package_source = File.read(package, encoding: 'UTF-8')
    assert_includes package_source, 'survive_engine.dll'
    assert_includes package_source, 'runtime/ruby'
    assert_includes package_source, 'vendor/gems'
    assert_includes package_source, 'sqlite3-2.10.2-x64-mingw-ucrt'
    wine_source = File.read(wine_launcher, encoding: 'UTF-8')
    assert_includes wine_source, 'SurviveGame-windows-x86_64'
    assert_includes wine_source, 'wine'
    run_bat = File.read(File.join(ROOT, 'bin', 'run.bat'), encoding: 'UTF-8')
    assert_includes run_bat, 'runtime\\ruby\\bin\\ruby.exe'
    engine_cross = File.join(ROOT, 'bin', 'build-rust-engine-windows')
    assert File.executable?(engine_cross), 'bin/build-rust-engine-windows должен быть исполняемым'
    cross_source = File.read(engine_cross, encoding: 'UTF-8')
    assert_includes cross_source, 'x86_64-pc-windows-gnu'
    assert_includes cross_source, 'RBCONFIG_CROSS_COMPILING=yes'
    assert_includes cross_source, 'vendor/windows-x86_64'
    assert_includes cross_source, 'x86intrin.h'
    engine_loader = File.read(File.join(ROOT, 'lib', 'survive_engine.rb'), encoding: 'UTF-8')
    assert_includes engine_loader, ".sub(/\\.dll\\z/i, '.so')"
  end

  def test_macos_app_bundle_builder_creates_complete_application
    Dir.mktmpdir do |dir|
      game = File.join(dir, 'game')
      FileUtils.mkdir_p(File.join(game, 'bin'))
      FileUtils.mkdir_p(File.join(game, 'lib'))
      File.write(File.join(game, 'bin', 'run'), "#!/usr/bin/env bash\necho APP_RUNS\n")
      File.chmod(0o755, File.join(game, 'bin', 'run'))
      File.write(File.join(game, 'lib', 'main.rb'), "puts 1\n")

      app = File.join(dir, 'SurviveGame.app')
      output, status = Open3.capture2e('bash', File.join(ROOT, 'bin', 'build-macos-app'), game, app)
      assert status.success?, output
      assert File.directory?(app), 'должен появиться бандл SurviveGame.app'

      plist = File.read(File.join(app, 'Contents', 'Info.plist'), encoding: 'UTF-8')
      assert_includes plist, '<string>SurviveGame</string>'
      assert_includes plist, '<string>AppIcon</string>'
      assert_includes plist, 'org.survive.game'
      assert_equal 'APPL????', File.read(File.join(app, 'Contents', 'PkgInfo'))

      launcher = File.join(app, 'Contents', 'MacOS', 'SurviveGame')
      assert File.executable?(launcher), 'лаунчер Contents/MacOS/SurviveGame должен быть исполняемым'
      assert File.file?(File.join(app, 'Contents', 'Resources', 'AppIcon.icns'))
      assert File.file?(File.join(app, 'Contents', 'Resources', 'app', 'bin', 'run'))
      assert File.file?(File.join(app, 'Contents', 'Resources', 'app', 'lib', 'main.rb'))

      run_output, run_status = Open3.capture2e('bash', launcher)
      assert run_status.success?, run_output
      assert_includes run_output, 'APP_RUNS', 'лаунчер .app должен запускать bin/run из Resources/app'
    end
  end

  def test_vendor_layout_and_platform_packaging_hooks
    %w[linux-x86_64 windows-x86_64 windows-arm64 macos-x86_64 macos-arm64].each do |tag|
      readme = File.join(ROOT, 'vendor', tag, 'README.md')
      assert File.file?(readme), "нет описания vendor/#{tag}"
      assert_includes File.read(readme, encoding: 'UTF-8'), 'SurviveGame'
    end

    package = File.read(File.join(ROOT, 'bin', 'package-release'), encoding: 'UTF-8')
    assert_includes package, 'build-macos-app'
    assert_includes package, 'SurviveGame.app'
    assert_includes package, 'exec bash "$root/bin/run"'

    bat = File.read(File.join(ROOT, 'bin', 'package-release.bat'), encoding: 'UTF-8')
    assert_includes bat, 'SurviveGame.exe'
    assert_includes bat, 'launcher-windows.c'

    workflow = File.read(File.join(ROOT, '.github', 'workflows', 'vendor.yml'), encoding: 'UTF-8')
    %w[windows-latest macos-13 macos-latest ubuntu-latest].each do |runner|
      assert_includes workflow, runner
    end
    assert_includes workflow, 'softprops/action-gh-release'
    assert_includes workflow, 'SurviveGame-linux-x86_64.tar.gz'
    assert_includes workflow, 'SurviveGame-windows-x86_64.zip'
  end
end
