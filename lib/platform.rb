# frozen_string_literal: true

require 'fiddle'
require 'rbconfig'

# Кроссплатформенный слой: определение ОС, поиск нативных библиотек,
# путей данных и аудио-бэкендов. Игровой код использует только эти
# возможности (capability detection), а не проверки конкретной ОС.
module Platform
  module_function

  # Определяет ОС по строке RUBY_PLATFORM (вынесено для тестируемости).
  def os_for(platform_string)
    value = platform_string.to_s
    if value.match?(/mswin|mingw|cygwin|windows/i)
      :windows
    elsif value.match?(/darwin|mac os/i)
      :macos
    elsif value.match?(/linux/i)
      :linux
    elsif value.match?(/freebsd|openbsd|netbsd|dragonfly/i)
      :bsd
    else
      :unix
    end
  end

  def os
    @os ||= os_for(RUBY_PLATFORM)
  end

  def windows?
    os == :windows
  end

  def macos?
    os == :macos
  end

  def linux?
    os == :linux
  end

  def unix?
    !windows?
  end

  def platform_label
    { windows: 'Windows', macos: 'macOS', linux: 'Linux', bsd: 'BSD', unix: 'Unix' }.fetch(os, 'Unix')
  end

  # Короткое имя архитектуры для каталога предарительно собранных библиотек.
  def arch(host_cpu = RbConfig::CONFIG['host_cpu'])
    value = host_cpu.to_s.downcase
    return 'x86_64' if value.match?(/x86_64|amd64|x64/)
    return 'arm64' if value.match?(/arm64|aarch64/)

    value.empty? ? 'unknown' : value
  end

  # Тег каталога vendor/ с готовым движком для текущей ОС и архитектуры.
  def engine_vendor_tag(os_name = os)
    "#{os_name}-#{arch}"
  end

  def library_suffixes(os_name = os)
    case os_name
    when :windows then %w[dll]
    when :macos then %w[dylib]
    else %w[so]
    end
  end

  # Кандидаты имён общей библиотеки для разных ОС и дистрибутивов.
  def library_candidates(name, versions: [], os_name: os)
    case os_name
    when :windows
      versions.flat_map { |v| ["lib#{name}-#{v}.dll", "#{name}-#{v}.dll"] } +
        ["lib#{name}.dll", "#{name}.dll"]
    when :macos
      versions.flat_map do |v|
        ["lib#{name}.#{v}.dylib", "lib#{name}.#{v.split('.').first}.dylib",
         "/opt/homebrew/lib/lib#{name}.#{v}.dylib", "/usr/local/lib/lib#{name}.#{v}.dylib"]
      end + ["lib#{name}.dylib", "/opt/homebrew/lib/lib#{name}.dylib", "/usr/local/lib/lib#{name}.dylib"]
    else
      versions.flat_map { |v| ["lib#{name}.so.#{v}", "lib#{name}.so.#{v.split('.').first}"] } +
        ["lib#{name}.so"]
    end
  end

  def cache
    @cache ||= {}
  end

  # Возвращает первое реально загружаемое имя библиотеки или nil.
  def resolve_library(key, candidates)
    return cache[key] if cache.key?(key)

    cache[key] = candidates.find do |candidate|
      begin
        Fiddle::Handle.new(candidate)
        true
      rescue Fiddle::DLError
        false
      end
    end
  end

  def clear_cache!
    @cache = nil
  end

  # Эти пути запрашиваются десятки раз за кадр, поэтому список кандидатов
  # строится только при первом обращении.
  def cairo_library
    cache.fetch(:cairo) { resolve_library(:cairo, library_candidates('cairo', versions: ['2', '2.0'])) }
  end

  def gtk3_library
    cache.fetch(:gtk3) { resolve_library(:gtk3, library_candidates('gtk-3', versions: ['0'])) }
  end

  def gdk3_library
    cache.fetch(:gdk3) { resolve_library(:gdk3, library_candidates('gdk-3', versions: ['0'])) }
  end

  def gobject_library
    cache.fetch(:gobject) { resolve_library(:gobject, library_candidates('gobject-2.0', versions: ['0'])) }
  end

  # Нативный Cairo-мост через libui применим только когда libui построен на
  # GTK (Linux/BSD) и библиотека Cairo доступна; на macOS/Windows libui рисует
  # своими бэкендами (Cocoa/Direct2D), поэтому игровой код автоматически
  # переключается на Glimmer/LibUI-путь без правок под платформу.
  def native_cairo?
    return false if windows? || macos?

    !cairo_library.nil?
  rescue StandardError
    false
  end

  def gtk_backend?
    native_cairo? && !gtk3_library.nil?
  end

  # Значение GDK_BACKEND, которое игре нужно выставить до инициализации GTK,
  # или nil. GTK3 под Wayland при дробном масштабе экрана рисует в увеличенном
  # размере (при 160% — в 4 раза больше пикселей), поэтому при доступном
  # XWayland берём X11. Явно заданный пользователем GDK_BACKEND не меняется.
  def gdk_backend_override(env = ENV, os_name = os)
    return if %i[windows macos].include?(os_name)
    return unless env['GDK_BACKEND'].to_s.empty?
    return if env['WAYLAND_DISPLAY'].to_s.empty? || env['DISPLAY'].to_s.empty?

    'x11,wayland'
  end

  def config_home(env = ENV)
    env['XDG_CONFIG_HOME'] || case os
                              when :windows then env['APPDATA'] || File.join(Dir.home, 'AppData', 'Roaming')
                              when :macos then File.join(Dir.home, 'Library', 'Application Support')
                              else File.join(Dir.home, '.config')
                              end
  end

  def data_home(env = ENV)
    env['XDG_DATA_HOME'] || case os
                            when :windows then env['LOCALAPPDATA'] || File.join(Dir.home, 'AppData', 'Local')
                            when :macos then File.join(Dir.home, 'Library', 'Application Support')
                            else File.join(Dir.home, '.local', 'share')
                            end
  end

  def cache_home(env = ENV)
    env['XDG_CACHE_HOME'] || case os
                             when :windows then env['LOCALAPPDATA'] || File.join(Dir.home, 'AppData', 'Local', 'Cache')
                             when :macos then File.join(Dir.home, 'Library', 'Caches')
                             else File.join(Dir.home, '.cache')
                             end
  end

  def app_config_dir(env = ENV)
    File.join(config_home(env), 'survive')
  end

  def app_data_dir(env = ENV)
    File.join(data_home(env), 'survive')
  end

  def app_cache_dir(env = ENV)
    File.join(cache_home(env), 'survive')
  end

  # Путь к собранному Rust-расширению для текущей ОС.
  # Сначала ищем свежую сборку в target/release, затем предарительно
  # собранный движок в vendor/<os>-<arch> (чтобы игра запускалась на другом ПК
  # без Rust-тулчейна и C-компилятора).
  def engine_library_candidates(root, os_name = os)
    base = File.join(root, 'rust_engine', 'target', 'release')
    vendor = File.join(root, 'vendor', engine_vendor_tag(os_name))
    names = case os_name
            when :windows then ['survive_engine.dll', 'libsurvive_engine.dll']
            when :macos then ['survive_engine.bundle', 'survive_engine.dylib', 'libsurvive_engine.dylib']
            else ['survive_engine.so', 'libsurvive_engine.so']
            end
    names.map { |name| File.join(base, name) } + names.map { |name| File.join(vendor, name) }
  end

  def engine_library_path(root)
    engine_library_candidates(root).find { |path| File.file?(path) } ||
      engine_library_candidates(root).first
  end

  # Путь к предарительно собранному движку для текущей платформы (или nil).
  def prebuilt_engine_library(root)
    vendor = File.join(root, 'vendor', engine_vendor_tag)
    engine_library_candidates(root).find { |path| path.start_with?(vendor) && File.file?(path) }
  end

  def executable_extension(env = ENV)
    return '' unless windows?

    exts = env.fetch('PATHEXT', '.EXE;.BAT;.CMD;.COM').split(';').map(&:downcase)
    exts.first || '.exe'
  end

  # Поиск исполняемого файла в PATH без запуска внешних команд.
  def executable?(name, env = ENV)
    env.fetch('PATH', '').split(File::PATH_SEPARATOR).any? do |directory|
      next false if directory.empty?

      if windows?
        exts = env.fetch('PATHEXT', '.EXE;.BAT;.CMD;.COM').split(';').map(&:downcase)
        exts.any? { |ext| File.executable?(File.join(directory, "#{name}#{ext}")) } ||
          File.executable?(File.join(directory, name))
      else
        File.executable?(File.join(directory, name))
      end
    end
  end

  # Команда одноразового воспроизведения звука для ОС или nil, если плеера нет.
  def audio_command(path, volume: 1.0, env: ENV)
    if linux? || os == :bsd || os == :unix
      if executable?('paplay', env)
        value = (volume * 65_536).to_i.clamp(0, 16_777_216)
        ['paplay', '--volume', value.to_s, path]
      elsif executable?('aplay', env)
        ['aplay', '-q', path]
      elsif executable?('play', env)
        ['play', '-v', volume.to_s, '-q', path]
      end
    elsif macos?
      if executable?('afplay', env)
        ['afplay', '-v', volume.to_s, path]
      elsif executable?('play', env)
        ['play', '-v', volume.to_s, '-q', path]
      end
    elsif windows?
      if executable?('powershell', env) || executable?('pwsh', env)
        exe = executable?('powershell', env) ? 'powershell' : 'pwsh'
        escaped = path.to_s.gsub("'", "''")
        script = "try { $p = New-Object System.Media.SoundPlayer '#{escaped}'; $p.PlaySync() } catch { }"
        [exe, '-NoProfile', '-NonInteractive', '-Command', script]
      end
    end
  end

  # Команда фонового (зацикленного) звука; на Windows возвращает nil (тишина).
  def ambient_command(path, volume: 1.0, parent_pid: Process.pid, env: ENV)
    return nil if windows?

    player = audio_command(path, volume: volume, env: env)
    return nil unless player

    escaped = path.to_s.gsub("'", "'\\''")
    pid = parent_pid.to_i
    if executable?('sh', env)
      player_command = player.map { |arg| "'#{arg.to_s.gsub("'", "'\\''")}'" }.join(' ')
      # Если родитель завершился (игра/тест), фоновый звук и его дочерний
      # плеер останавливаются сразу, а не доигрывают до конца файла.
      script = "while kill -0 #{pid} 2>/dev/null; do #{player_command} > /dev/null 2>&1 & child=$!; " \
               "while kill -0 #{pid} 2>/dev/null && kill -0 \"$child\" 2>/dev/null; do sleep 0.2; done; " \
               "if kill -0 #{pid} 2>/dev/null; then wait \"$child\" 2>/dev/null; " \
               "else kill \"$child\" 2>/dev/null; wait \"$child\" 2>/dev/null; exit 0; fi; done"
      ['sh', '-c', script, 'survive-ambient', escaped, pid.to_s]
    else
      nil
    end
  end

  def process_groups?
    unix?
  end

  def null_device
    windows? ? 'NUL' : File::NULL
  end
end
