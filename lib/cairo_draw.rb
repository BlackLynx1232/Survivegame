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
      extern 'void cairo_set_source_surface(void*, void*, double, double)'
        extern 'void cairo_paint(void*)'
      end
    end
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

  # Выводит готовый RGBA/BGRA-кадр (например, из Vulkan-рендерера) одним Cairo-вызовом.
  # Формат памяти — Cairo ARGB32 (BGRA на little-endian), как у рендерера.
  def paint_rgba(context, data, width, height, x = 0.0, y = 0.0)
    paint_rgba_ptr(context, Fiddle::Pointer[data], width, height, x, y)
  end

  # То же, но по готовому адресу памяти (нулевая копия кадра из Vulkan staging-буфера).
  def paint_rgba_ptr(context, address, width, height, x = 0.0, y = 0.0)
    cr = context_pointer(context)
    pointer = address.is_a?(Fiddle::Pointer) ? address : Fiddle::Pointer.new(address)
    surface = cairo.cairo_image_surface_create_for_data(pointer, 0, width.to_i, height.to_i, width.to_i * 4)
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
