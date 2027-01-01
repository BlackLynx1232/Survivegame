# frozen_string_literal: true

require 'fiddle'
require 'fiddle/import'
require_relative 'platform'

# Быстрая отрисовка простых фигур напрямую через Cairo-контекст libui.
# Используется в горячих путях отрисовки игры вместо тяжёлых DSL-объектов.
module CairoDraw
  module_function

  def context_pointer(context)
    context_id = context.to_i
    if defined?(@context_id) && @context_id == context_id && @context_pointer
      return @context_pointer
    end
    pointer = Fiddle::Pointer.new(context_id)[0, Fiddle::SIZEOF_VOIDP].unpack1('J')
    raise 'Invalid GTK drawing context' if pointer.zero?

    @context_id = context_id
    @context_pointer = pointer
  end

  # Временные контексты освобождаются, и по тому же адресу может появиться
  # другой — запомненный указатель нужно сбросить.
  def forget_context
    @context_id = nil
    @context_pointer = nil
  end

  def cairo
    @cairo ||= begin
      library = Platform.cairo_library
      raise 'Cairo library not found (install cairo for your OS)' unless library

      Module.new do
        extend Fiddle::Importer
        dlload library
      extern 'void* cairo_create(void*)'
      extern 'void cairo_destroy(void*)'
      extern 'void cairo_new_path(void*)'
      extern 'void cairo_new_sub_path(void*)'
      extern 'void cairo_move_to(void*, double, double)'
      extern 'void cairo_line_to(void*, double, double)'
      extern 'void cairo_close_path(void*)'
      extern 'void cairo_rectangle(void*, double, double, double, double)'
      extern 'void cairo_arc(void*, double, double, double, double, double)'
      extern 'void cairo_set_source_rgba(void*, double, double, double, double)'
      extern 'void cairo_fill(void*)'
      extern 'void* cairo_image_surface_create(int, int, int)'
      extern 'void* cairo_image_surface_create_for_data(void*, int, int, int, int)'
      extern 'int cairo_surface_status(void*)'
      extern 'void cairo_surface_destroy(void*)'
      extern 'void cairo_save(void*)'
      extern 'void cairo_restore(void*)'
      extern 'void cairo_translate(void*, double, double)'
      extern 'void cairo_rotate(void*, double)'
      extern 'void cairo_scale(void*, double, double)'
      extern 'void cairo_transform(void*, void*)'
      extern 'void cairo_matrix_init(void*, double, double, double, double, double, double)'
      extern 'void cairo_set_source_surface(void*, void*, double, double)'
        extern 'void cairo_paint(void*)'
      extern 'void cairo_paint_with_alpha(void*, double)'
      extern 'void cairo_push_group(void*)'
      extern 'void cairo_pop_group_to_source(void*)'
      extern 'void* cairo_pop_group(void*)'
      extern 'void cairo_set_operator(void*, int)'
      extern 'void cairo_set_source(void*, void*)'
      extern 'void* cairo_pattern_create_radial(double, double, double, double, double, double)'
      extern 'void* cairo_pattern_create_for_surface(void*)'
      extern 'void cairo_surface_mark_dirty(void*)'
      extern 'void cairo_pattern_add_color_stop_rgba(void*, double, double, double, double, double)'
      extern 'void cairo_pattern_destroy(void*)'
      extern 'void* cairo_get_target(void*)'
      extern 'void cairo_surface_get_device_scale(void*, void*, void*)'
      extern 'void cairo_surface_set_device_scale(void*, double, double)'
      extern 'void cairo_get_matrix(void*, void*)'
      extern 'void cairo_surface_flush(void*)'
      extern 'void* cairo_image_surface_get_data(void*)'
      end
    end
  end

  CAIRO_OPERATOR_OVER = 2
  CAIRO_OPERATOR_IN = 3
  CAIRO_OPERATOR_DEST_OUT = 9
  # Профиль ночного света костра: [доля радиуса, доля стираемой темноты].
  # У огня темнота исчезает полностью, к краю радиуса плавно возвращается.
  DARKNESS_FALLOFF_STOPS = [
    [0.0, 1.0], [0.12, 0.94], [0.26, 0.8], [0.42, 0.6],
    [0.6, 0.38], [0.78, 0.18], [0.92, 0.05], [1.0, 0.0]
  ].freeze

  # Доля оставшейся темноты (0 — светло как днём, 1 — полная ночь) на расстоянии
  # distance (0..1 радиуса света) от костра.
  def darkness_remaining(distance)
    clamped = distance.to_f.clamp(0.0, 1.0)
    DARKNESS_FALLOFF_STOPS.each_cons(2) do |(left_offset, left_light), (right_offset, right_light)|
      next unless clamped <= right_offset

      span = right_offset - left_offset
      return 1.0 - (left_light + (right_light - left_light) * ((clamped - left_offset) / span))
    end
    1.0
  end

  # Пиксели offscreen-поверхности в формате Cairo ARGB32 (по 4 байта на пиксель):
  # массив [blue, green, red, alpha] по строкам сверху вниз.
  def pixels(context, width, height)
    cr = context_pointer(context)
    surface = cairo.cairo_get_target(cr)
    cairo.cairo_surface_flush(surface)
    data = cairo.cairo_image_surface_get_data(surface)
    bytes = data.is_a?(Fiddle::Pointer) ? data[0, width * height * 4] : Fiddle::Pointer.new(data)[0, width * height * 4]
    bytes.unpack('C*').each_slice(4).to_a
  end

  # Ночное затемнение с «окнами» света от костров: кадр заливается цветом ночи,
  # затем вокруг каждого костра радиальным градиентом стирается темнота и
  # результат выводится с силой darkness. Свет — это отсутствие темноты,
  # а не цветное пятно поверх сцены. Готовая маска света кэшируется и
  # пересоздаётся только при смене контекста, размеров или самих источников.
  def darkness_with_lights(context, width, height, shade, darkness, lights)
    cr = context_pointer(context)
    pattern = light_pattern(context, cr, width, height, shade, lights)
    cairo.cairo_set_operator(cr, CAIRO_OPERATOR_OVER)
    cairo.cairo_set_source(cr, pattern)
    cairo.cairo_paint_with_alpha(cr, darkness.to_f)
  end

  # Готовая группа Cairo с вырезанными окнами света; переиспользуется между кадрами.
  def light_pattern(context, cr, width, height, shade, lights)
    key = [context.to_i, width.to_i, height.to_i, shade, lights]
    cached = @light_pattern_cache
    return cached[1] if cached && cached[0] == key

    reset_light_pattern
    pattern = build_light_pattern(cr, width, height, shade, lights)
    @light_pattern_cache = [key, pattern]
    pattern
  end

  def build_light_pattern(cr, width, height, shade, lights)
    cairo.cairo_push_group(cr)
    set_color(cr, { r: shade[0], g: shade[1], b: shade[2], a: 1.0 })
    cairo.cairo_new_path(cr)
    cairo.cairo_rectangle(cr, 0.0, 0.0, width.to_f, height.to_f)
    cairo.cairo_fill(cr)
    cairo.cairo_set_operator(cr, CAIRO_OPERATOR_DEST_OUT)
    lights.each do |center_x, center_y, radius|
      spot = cairo.cairo_pattern_create_radial(center_x.to_f, center_y.to_f, 0.0,
                                               center_x.to_f, center_y.to_f, radius.to_f)
      DARKNESS_FALLOFF_STOPS.each do |offset, light|
        cairo.cairo_pattern_add_color_stop_rgba(spot, offset, 0.0, 0.0, 0.0, light)
      end
      cairo.cairo_set_source(cr, spot)
      cairo.cairo_paint(cr)
      cairo.cairo_pattern_destroy(spot)
    end
    cairo.cairo_set_operator(cr, CAIRO_OPERATOR_OVER)
    cairo.cairo_pop_group(cr)
  end

  # Освобождает кэшированную маску света (смена мира, размера окна и т.п.).
  def reset_light_pattern
    cached = @light_pattern_cache
    return nil unless cached

    @light_pattern_cache = nil
    begin
      cairo.cairo_pattern_destroy(cached[1])
    rescue StandardError
      nil
    end
    nil
  end

  def set_color(cr, color)
    cairo.cairo_set_source_rgba(
      cr,
      color.fetch(:r, 0).to_f / 255.0,
      color.fetch(:g, 0).to_f / 255.0,
      color.fetch(:b, 0).to_f / 255.0,
      color.fetch(:a, 1.0).to_f
    )
  end

  def rectangle(context, x, y, width, height, color)
    cr = context_pointer(context)
    cairo.cairo_new_path(cr)
    cairo.cairo_rectangle(cr, x.to_f, y.to_f, width.to_f, height.to_f)
    set_color(cr, color)
    cairo.cairo_fill(cr)
  end

  def rectangles(context, rectangles, color)
    return if rectangles.empty?

    cr = context_pointer(context)
    cairo.cairo_new_path(cr)
    rectangles.each do |x, y, width, height|
      cairo.cairo_rectangle(cr, x.to_f, y.to_f, width.to_f, height.to_f)
    end
    set_color(cr, color)
    cairo.cairo_fill(cr)
  end

  def circle(context, center_x, center_y, radius, color)
    cr = context_pointer(context)
    cairo.cairo_new_path(cr)
    cairo.cairo_arc(cr, center_x.to_f, center_y.to_f, radius.to_f, 0.0, Math::PI * 2.0)
    set_color(cr, color)
    cairo.cairo_fill(cr)
  end

  # Пакетная отрисовка окружностей одним заполнением пути.
  def circles(context, circles, color)
    return if circles.empty?

    cr = context_pointer(context)
    cairo.cairo_new_path(cr)
    circles.each do |center_x, center_y, radius|
      cairo.cairo_new_sub_path(cr)
      cairo.cairo_arc(cr, center_x.to_f, center_y.to_f, radius.to_f, 0.0, Math::PI * 2.0)
    end
    set_color(cr, color)
    cairo.cairo_fill(cr)
  end

  def sector(context, center_x, center_y, radius, start_angle, sweep, color)
    cr = context_pointer(context)
    cairo.cairo_new_path(cr)
    cairo.cairo_move_to(cr, center_x.to_f, center_y.to_f)
    cairo.cairo_arc(cr, center_x.to_f, center_y.to_f, radius.to_f,
                    start_angle.to_f, (start_angle + sweep).to_f)
    cairo.cairo_close_path(cr)
    set_color(cr, color)
    cairo.cairo_fill(cr)
  end

  # Эллипс с поворотом (используется для теней от солнца).
  def ellipse(context, center_x, center_y, radius_x, radius_y, rotation, color)
    cr = context_pointer(context)
    cairo.cairo_new_path(cr)
    cairo.cairo_save(cr)
    cairo.cairo_translate(cr, center_x.to_f, center_y.to_f)
    cairo.cairo_rotate(cr, rotation.to_f)
    cairo.cairo_scale(cr, radius_x.to_f, radius_y.to_f)
    cairo.cairo_arc(cr, 0.0, 0.0, 1.0, 0.0, Math::PI * 2.0)
    cairo.cairo_restore(cr)
    set_color(cr, color)
    cairo.cairo_fill(cr)
  end

  # Создаёт offscreen Cairo-поверхность и отдаёт обёртку uiDrawContext
  # (указатель на cairo_t), пригодную для CairoDraw и GroundTexture.
  def with_offscreen_surface(width, height)
    surface = cairo.cairo_image_surface_create(0, width.to_i, height.to_i)
    status = cairo.cairo_surface_status(surface)
    unless status.zero?
      cairo.cairo_surface_destroy(surface)
      raise "Cannot create offscreen surface (Cairo status #{status})"
    end
    context = cairo.cairo_create(surface)
    wrapper = Fiddle::Pointer.malloc(Fiddle::SIZEOF_VOIDP)
    wrapper[0, Fiddle::SIZEOF_VOIDP] = [context.to_i].pack('J')
    begin
      yield wrapper
    ensure
      cairo.cairo_destroy(context)
      cairo.cairo_surface_destroy(surface)
    end
  end

  # Выводит готовый кадр (например, из Vulkan-рендерера) одним Cairo-вызовом.
  # Память — BGRA, как у рендерера. Кадр всегда непрозрачный, поэтому формат
  # RGB24: Cairo копирует пиксели без альфа-смешивания, это в разы быстрее.
  CAIRO_FORMAT_RGB24 = 1
  def paint_rgba(context, data, width, height, x = 0.0, y = 0.0)
    paint_rgba_ptr(context, Fiddle::Pointer[data], width, height, x, y)
  end

  # То же, но по готовому адресу памяти (нулевая копия кадра из Vulkan staging-буфера).
  def paint_rgba_ptr(context, address, width, height, x = 0.0, y = 0.0)
    cr = context_pointer(context)
    pointer = address.is_a?(Fiddle::Pointer) ? address : Fiddle::Pointer.new(address)
    surface = cairo.cairo_image_surface_create_for_data(pointer, CAIRO_FORMAT_RGB24, width.to_i, height.to_i,
                                                        width.to_i * 4)
    status = cairo.cairo_surface_status(surface)
    unless status.zero?
      cairo.cairo_surface_destroy(surface)
      raise "Cannot create frame surface (Cairo status #{status})"
    end
    begin
      cairo.cairo_save(cr)
      cairo.cairo_set_source_surface(cr, surface, x.to_f, y.to_f)
      cairo.cairo_paint(cr)
      cairo.cairo_restore(cr)
    ensure
      cairo.cairo_surface_destroy(surface)
    end
  end

  def polygon(context, points, color)
    cr = context_pointer(context)
    cairo.cairo_new_path(cr)
    first_x, first_y = points.first
    cairo.cairo_move_to(cr, first_x.to_f, first_y.to_f)
    points.drop(1).each { |x, y| cairo.cairo_line_to(cr, x.to_f, y.to_f) }
    cairo.cairo_close_path(cr)
    set_color(cr, color)
    cairo.cairo_fill(cr)
  end
end
