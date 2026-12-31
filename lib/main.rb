# frozen_string_literal: true

module StartupTiming
  STARTED_AT = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def self.mark(label)
    return unless ENV['SURVIVE_STARTUP_TIMING'] == '1'

    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - STARTED_AT
    warn format("Survive startup: %6.3fs  %s", elapsed, label)
  end
end

StartupTiming.mark('Ruby entrypoint loaded')
StartupTiming.mark('loading Glimmer')
require 'glimmer-dsl-libui'
StartupTiming.mark('Glimmer loaded')
require_relative 'platform'
require_relative 'worlds_menu'
require_relative 'png_emoji_icons'
require_relative 'window_icon'
require_relative 'mouse_wheel_listener'
StartupTiming.mark('application classes loaded')

class SurviveGame
  include Glimmer

  INITIAL_SIZE = [1300, 900].freeze

  def launch
    StartupTiming.mark('creating menu')
    @menu = WorldsMenu.new
    image_cache = File.join(Platform.app_cache_dir, 'images')
    StartupTiming.mark('preparing cached logo')
    @menu.logo_path = SurviveEngine.prepare_image(WorldsMenu::LOGO_SOURCE_PATH, image_cache)
    StartupTiming.mark('cached logo ready')
    @window_icon_attempted = false
    @first_draw = true
    StartupTiming.mark('creating window')
    @window = window('Survive', *INITIAL_SIZE) {
      margined false
      on_closing { @menu.save_before_close ? nil : false }
      @canvas = area {
        on_draw do |params|
          StartupTiming.mark('first canvas draw started') if @first_draw
          @menu.draw(params)
          unless @window_icon_attempted
            @window_icon_attempted = true
            StartupTiming.mark('installing window icon')
            WindowIcon.install(@window, WindowIcon::ICON_PATH)
            StartupTiming.mark('window icon installed')
          end
          if @first_draw
            StartupTiming.mark('first canvas draw completed')
            @first_draw = false
          end
        end
        on_mouse_down { |event| @menu.handle_mouse_down(event[:x], event[:y], event[:down]) }
        on_mouse_up { |event| @menu.handle_mouse_up(event[:x], event[:y], event[:up]) }
        on_mouse_move { |event| @menu.handle_mouse_move(event[:x], event[:y]) }
        on_key_down { |event| @menu.handle_key(event) }
        on_key_up { |event| @menu.handle_key_up(event) }
      }
    }
    @menu.canvas = @canvas
    @menu.window = @window
    begin
      ::LibUI.window_on_focus_changed(@window.libui, lambda do |_sender, _data|
        if ::LibUI.window_focused(@window.libui) == 1
          @menu.handle_focus_gained
        else
          @menu.handle_focus_lost
        end
      end)
    rescue StandardError
      # Фокус всё равно обрабатывается через MouseWheelListener
    end
    @animation_timer = Glimmer::LibUI.timer(1.0 / 30) { @menu.update_game; true }
    # Рендер не привязан к 30 Гц игровой логики: кадр рисуется так быстро,
    # как позволяет его стоимость, чтобы FPS в оверлее отражал оптимизации.
    @render_timer = Glimmer::LibUI.timer(0.001) { @menu.queue_render_redraw; true }
    @mouse_wheel_listener = MouseWheelListener.new(@canvas.libui, on_focus_lost: -> { @menu.handle_focus_lost }) do |x, y, steps|
      @menu.handle_mouse_wheel(x, y, steps)
    end
    @png_emoji_icons = PngEmojiIcons.new(@menu)
    @menu.native_icon_overlay = @png_emoji_icons.install(@canvas)
    StartupTiming.mark('PNG icon renderer installed')
    StartupTiming.mark('showing window')
    @window.show
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    SurviveGame.new.launch
  rescue Interrupt
    warn "\nSurvive: остановлено пользователем."
    exit 130
  end
end
