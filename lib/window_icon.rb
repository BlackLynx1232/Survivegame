# frozen_string_literal: true

require 'fiddle/import'
require 'fileutils'
require 'open3'

module WindowIcon
  ICON_PATH = File.expand_path('../Game.png', __dir__).freeze
  APP_ID = 'org.survive.game'.freeze
  DATA_HOME = ENV.fetch('XDG_DATA_HOME', File.join(Dir.home, '.local', 'share')).freeze

  module_function

  def install(window, image_path)
    unless RUBY_PLATFORM.include?('linux')
      warn 'Survive: setting the window icon is only supported on Linux.'
      return
    end
    unless File.file?(image_path)
      warn "Survive: window icon image not found: #{image_path}"
      return
    end

    handle = Glimmer::LibUI.control_handle(window.libui)
    preferred_backend = ENV.fetch('GDK_BACKEND', '').split(',').first
    wayland = ENV['WAYLAND_DISPLAY'] && preferred_backend != 'x11'
    return if wayland && !install_wayland_desktop_entry(image_path)

    if wayland
      gdk_window = gtk_api.gtk_widget_get_window(handle)
      if gdk_window.nil? || gdk_window.null?
        warn 'Survive: GTK did not create a Wayland window for the application icon.'
        return false
      end
      gdk_api.gdk_wayland_window_set_application_id(gdk_window, APP_ID)
    end

    if gtk_api.gtk_window_set_icon_from_file(handle, image_path, nil).zero?
      warn "Survive: GTK couldn't set the window icon from #{image_path}."
      return false
    end
    true
  end

  def gtk_api
    return @gtk_api if @gtk_api

    @gtk_api = Module.new
    @gtk_api.extend(Fiddle::Importer)
    @gtk_api.dlload('libgtk-3.so.0')
    @gtk_api.extern('void* gtk_widget_get_window(void*)')
    @gtk_api.extern('int gtk_window_set_icon_from_file(void*, const char*, void*)')
    @gtk_api
  end

  def gdk_api
    return @gdk_api if @gdk_api

    @gdk_api = Module.new
    @gdk_api.extend(Fiddle::Importer)
    @gdk_api.dlload('libgdk-3.so.0')
    @gdk_api.extern('void gdk_wayland_window_set_application_id(void*, const char*)')
    @gdk_api
  end

  def install_wayland_desktop_entry(image_path)
    desktop_directory = File.join(DATA_HOME, 'applications')
    desktop_file = File.join(desktop_directory, "#{APP_ID}.desktop")
    launcher = File.expand_path('../bin/run', __dir__)
    escaped_launcher = launcher.gsub('\\', '\\\\').gsub('"', '\\"')

    FileUtils.mkdir_p(desktop_directory)
    contents = <<~DESKTOP
        [Desktop Entry]
        Type=Application
        Name=Survive
        Comment=Survival game
        Exec=bash "#{escaped_launcher}"
        Path=#{File.expand_path('..', __dir__)}
        Icon=#{File.expand_path(image_path)}
        Terminal=false
        StartupWMClass=#{APP_ID}
        Categories=Game;
      DESKTOP
    changed = !File.file?(desktop_file) || File.read(desktop_file) != contents
    if changed
      File.write(desktop_file, contents)
      refresh_kde_desktop_cache
    end
    true
  rescue SystemCallError => error
    warn "Survive: couldn't register its Wayland taskbar icon: #{error.message}"
    false
  end

  def refresh_kde_desktop_cache
    return unless executable?('kbuildsycoca6')

    _output, error_output, status = Open3.capture3('kbuildsycoca6', '--noincremental')
    warn "Survive: KDE's desktop cache could not be refreshed: #{error_output.strip}" unless status.success?
  end

  def executable?(name)
    ENV.fetch('PATH', '').split(File::PATH_SEPARATOR).any? do |directory|
      File.executable?(File.join(directory, name))
    end
  end
end
