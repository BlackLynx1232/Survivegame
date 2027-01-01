# frozen_string_literal: true

require 'fiddle'
require_relative 'platform'

# Масштаб интерфейса на X11. GTK там увеличивает по Xft.dpi только шрифты, а
# окно и фигуры остаются в физических пикселях. Поэтому игра сама увеличивает
# всю геометрию, а размер шрифта делит на тот же коэффициент.
module UiScale
  BASE_DPI = 96.0
  MAX_FACTOR = 4.0

  @factor = 1.0

  class << self
    attr_reader :factor

    def factor=(value)
      @factor = value.to_f.clamp(1.0, MAX_FACTOR)
    end

    # Имена X11-дисплеев содержат двоеточие (":1"), Wayland ("wayland-0") — нет:
    # на Wayland масштабированием занимается сам GTK.
    def factor_for(display_name, dpi)
      return 1.0 unless display_name.to_s.include?(':') && dpi.positive?

      (dpi / BASE_DPI).round(2).clamp(1.0, MAX_FACTOR)
    end

    # Вызывать после инициализации GTK.
    def detect
      return 1.0 unless Platform.gtk_backend?

      gdk = Fiddle::Handle.new(Platform.gdk3_library)
      call = lambda do |name, types, result, *args|
        Fiddle::Function.new(gdk[name], types, result).call(*args)
      end
      display = call.call('gdk_display_get_default', [], Fiddle::TYPE_VOIDP)
      return 1.0 if display.null?

      name = call.call('gdk_display_get_name', [Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP, display)
      screen = call.call('gdk_screen_get_default', [], Fiddle::TYPE_VOIDP)
      dpi = call.call('gdk_screen_get_resolution', [Fiddle::TYPE_VOIDP], Fiddle::TYPE_DOUBLE, screen)
      factor_for(name.to_s, dpi)
    rescue Fiddle::DLError
      1.0
    end

    def scaled(length)
      (length * factor).round
    end

    def font_size(size)
      size / factor
    end
  end
end
