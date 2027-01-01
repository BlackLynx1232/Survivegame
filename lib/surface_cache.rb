# frozen_string_literal: true

require 'fiddle'
require_relative 'cairo_draw'

# Кэш растровых фрагментов: надписей и неизменных частей HUD. Фрагмент
# рисуется один раз в изображение с разрешением экрана, а в следующих кадрах
# только вставляется, пока не изменится его ключ.
module SurfaceCache
  LIMIT = 256
  PADDING = 4

  @entries = {}

  class << self
    def size
      @entries.size
    end

    # Пикселей экрана на единицу координат контекста: с учётом масштаба
    # интерфейса игры и собственного масштаба поверхности GTK.
    def pixel_ratio(context)
      cr = CairoDraw.context_pointer(context)
      matrix = Fiddle::Pointer.malloc(6 * Fiddle::SIZEOF_DOUBLE)
      cairo.cairo_get_matrix(cr, matrix)
      scale_x = Fiddle::Pointer.malloc(Fiddle::SIZEOF_DOUBLE)
      scale_y = Fiddle::Pointer.malloc(Fiddle::SIZEOF_DOUBLE)
      cairo.cairo_surface_get_device_scale(cairo.cairo_get_target(cr), scale_x, scale_y)
      double(matrix) * double(scale_x)
    end

    def fetch(key)
      entry = @entries.delete(key)
      @entries[key] = entry if entry
      entry
    end

    # Блок получает контекст в формате libui и рисует фрагмент от точки (0, 0).
    def render(key, width, height, ratio)
      surface = cairo.cairo_image_surface_create(0, (width * ratio).ceil + PADDING * 2,
                                                 (height * ratio).ceil + PADDING * 2)
      cairo.cairo_surface_set_device_scale(surface, ratio, ratio)
      cr = cairo.cairo_create(surface)
      begin
        cairo.cairo_translate(cr, PADDING / ratio, PADDING / ratio)
        # libui и CairoDraw нужен только cairo_t в начале uiDrawContext.
        target = Fiddle::Pointer.malloc(Fiddle::SIZEOF_VOIDP)
        target[0, Fiddle::SIZEOF_VOIDP] = [cr.to_i].pack('J')
        CairoDraw.forget_context
        yield target
      rescue StandardError
        cairo.cairo_surface_destroy(surface)
        raise
      ensure
        CairoDraw.forget_context
        cairo.cairo_destroy(cr)
      end
      release(@entries.shift[1]) while @entries.size >= LIMIT
      @entries[key] = { surface: surface, ratio: ratio }
    end

    # Вставляет фрагмент так, чтобы его пиксели совпали с пикселями экрана.
    def paint(context, entry, x, y)
      ratio = entry[:ratio]
      cr = CairoDraw.context_pointer(context)
      cairo.cairo_set_source_surface(cr, entry[:surface],
                                     ((x * ratio).round - PADDING) / ratio,
                                     ((y * ratio).round - PADDING) / ratio)
      cairo.cairo_paint(cr)
    end

    def reset!
      @entries.each_value { |entry| release(entry) }
      @entries = {}
    end

    private

    def double(pointer)
      pointer[0, Fiddle::SIZEOF_DOUBLE].unpack1('d')
    end

    def release(entry)
      cairo.cairo_surface_destroy(entry[:surface])
    end

    def cairo
      CairoDraw.cairo
    end
  end
end
