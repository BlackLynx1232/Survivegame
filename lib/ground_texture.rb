# frozen_string_literal: true

require 'fiddle/import'
require_relative 'platform'
require_relative 'cairo_draw'

class GroundTexture
  @live_count = 0

  class << self
    attr_reader :live_count

    def track_created
      @live_count += 1
    end

    def track_disposed
      @live_count -= 1 if @live_count.positive?
    end
  end

  def initialize(path)
    @surface = cairo.cairo_image_surface_create_from_png(path)
    status = cairo.cairo_surface_status(@surface)
    unless status.zero?
      cairo.cairo_surface_destroy(@surface)
      raise "Cannot load ground texture (Cairo status #{status}): #{path}"
    end

    @pattern = cairo.cairo_pattern_create_for_surface(@surface)
    cairo.cairo_pattern_set_extend(@pattern, 1)
    self.class.track_created
    @width = cairo.cairo_image_surface_get_width(@surface)
    @height = cairo.cairo_image_surface_get_height(@surface)
  end

  def disposed?
    @disposed == true
  end

  # Освобождает Cairo-сурфейсы и паттерны детерминированно, не дожидаясь GC.
  def dispose
    return false if disposed?

    @disposed = true
    cairo.cairo_pattern_destroy(@scaled_ground_pattern) if @scaled_ground_pattern
    cairo.cairo_surface_destroy(@scaled_ground_surface) if @scaled_ground_surface
    @scaled_ground_pattern = nil
    @scaled_ground_surface = nil
    (@scaled_surfaces || {}).each_value do |surface, _width, _height|
      cairo.cairo_surface_destroy(surface)
    end
    @scaled_surfaces = {}
    cairo.cairo_pattern_destroy(@pattern) if @pattern
    cairo.cairo_surface_destroy(@surface) if @surface
    @pattern = nil
    @surface = nil
    self.class.track_disposed
    true
  end

  def draw(context, map_x, map_y, tile)
    return if disposed?

    # libui-ng's GTK uiDrawContext begins with its cairo_t pointer.
    cairo_context = context_pointer(context)
    scale = tile * 8 / @width.to_f
    pattern = scaled_ground_pattern(scale)

    cairo.cairo_save(cairo_context)
    cairo.cairo_translate(cairo_context, map_x, map_y)
    cairo.cairo_set_source(cairo_context, pattern)
    cairo.cairo_paint(cairo_context)
    cairo.cairo_restore(cairo_context)
  end

  def draw_object(context, x, y, width, height, round: false, opacity: 1.0, rotation: 0.0)
    return if disposed?

    cairo_context = context_pointer(context)
    supersample = round || !rotation.zero?
    surface, surface_width, surface_height = scaled_surface(width, height, supersample: supersample)
    unless supersample
      cairo.cairo_set_source_surface(cairo_context, surface, x, y)
      cairo.cairo_paint_with_alpha(cairo_context, opacity)
      return
    end
    cairo.cairo_save(cairo_context)
    cairo.cairo_translate(cairo_context, x + width / 2.0, y + height / 2.0)
    cairo.cairo_rotate(cairo_context, rotation)
    cairo.cairo_translate(cairo_context, -width / 2.0, -height / 2.0)
    cairo.cairo_scale(cairo_context, width / surface_width.to_f, height / surface_height.to_f)
    if round
      cairo.cairo_save(cairo_context)
      cairo.cairo_translate(cairo_context, surface_width / 2.0, surface_height / 2.0)
      cairo.cairo_scale(cairo_context, surface_width / 2.0, surface_height / 2.0)
      cairo.cairo_arc(cairo_context, 0, 0, 1, 0, Math::PI * 2)
      cairo.cairo_restore(cairo_context)
    else
      cairo.cairo_rectangle(cairo_context, 0, 0, surface_width, surface_height)
    end
    cairo.cairo_clip(cairo_context)
    cairo.cairo_set_source_surface(cairo_context, surface, 0, 0)
    cairo.cairo_paint_with_alpha(cairo_context, opacity)
    cairo.cairo_restore(cairo_context)
  end

  # Тень-силуэт объекта: спрайт перекрашивается в плоский цвет тени (оператор IN
  # сохраняет только альфу), низ остаётся на основании объекта, верх сплющивается
  # и сдвигается вдоль направления тени — форма тени совпадает с объектом.
  def draw_shadow(context, x, y, width, height, color:, opacity: 1.0, flatten: 0.3, shear_x: 0.0, shear_y: 0.0)
    return if disposed?

    cr = context_pointer(context)
    api = CairoDraw.cairo
    matrix = Fiddle::Pointer.malloc(48)
    base_y = y + height
    flat_height = height * flatten
    # Матрица переводит пиксели спрайта (u, v) в экранные координаты тени.
    api.cairo_matrix_init(matrix,
                          width / @width.to_f, 0.0,
                          -shear_x / @height.to_f, (flat_height - shear_y) / @height.to_f,
                          x.to_f + shear_x, base_y - flat_height + shear_y)
    api.cairo_save(cr)
    api.cairo_push_group(cr)
    api.cairo_transform(cr, matrix)
    api.cairo_set_source_surface(cr, @surface, 0.0, 0.0)
    api.cairo_paint(cr)
    api.cairo_set_operator(cr, CairoDraw::CAIRO_OPERATOR_IN)
    api.cairo_set_source_rgba(cr, color[0] / 255.0, color[1] / 255.0, color[2] / 255.0, 1.0)
    api.cairo_paint(cr)
    api.cairo_pop_group_to_source(cr)
    api.cairo_paint_with_alpha(cr, opacity.to_f)
    api.cairo_restore(cr)
  end

  private

  def scaled_ground_pattern(scale)
    raise 'GroundTexture уже освобождён' if disposed?

    key = scale.round(6)
    return @scaled_ground_pattern if @scaled_ground_key == key && @scaled_ground_pattern

    width = [(@width * scale).ceil, 1].max
    height = [(@height * scale).ceil, 1].max
    surface = cairo.cairo_image_surface_create(0, width, height)
    status = cairo.cairo_surface_status(surface)
    raise "Cannot create scaled ground (Cairo status #{status})" unless status.zero?

    ctx = cairo.cairo_create(surface)
    cairo.cairo_scale(ctx, scale, scale)
    cairo.cairo_set_source(ctx, @pattern)
    cairo.cairo_paint(ctx)
    cairo.cairo_destroy(ctx)
    cairo.cairo_surface_destroy(@scaled_ground_surface) if @scaled_ground_surface
    cairo.cairo_pattern_destroy(@scaled_ground_pattern) if @scaled_ground_pattern
    @scaled_ground_surface = surface
    @scaled_ground_pattern = cairo.cairo_pattern_create_for_surface(surface)
    cairo.cairo_pattern_set_extend(@scaled_ground_pattern, 1)
    cairo.cairo_pattern_set_filter(@scaled_ground_pattern, 0)
    @scaled_ground_key = key
    @scaled_ground_pattern
  end

  def scaled_surface(width, height, supersample: false)
    raise 'GroundTexture уже освобождён' if disposed?

    factor = supersample ? 2.0 : 1.0
    surface_width = [(width * factor).ceil, 1].max
    surface_height = [(height * factor).ceil, 1].max
    key = [surface_width, surface_height]
    @scaled_surfaces ||= {}
    return @scaled_surfaces[key] if @scaled_surfaces.key?(key)

    surface = cairo.cairo_image_surface_create(0, surface_width, surface_height)
    status = cairo.cairo_surface_status(surface)
    raise "Cannot create scaled image (Cairo status #{status})" unless status.zero?

    context = cairo.cairo_create(surface)
    cairo.cairo_scale(context, surface_width / @width.to_f, surface_height / @height.to_f)
    cairo.cairo_set_source(context, @pattern)
    cairo.cairo_paint(context)
    cairo.cairo_destroy(context)
    if @scaled_surfaces.length >= 3
      _, removed = @scaled_surfaces.shift
      cairo.cairo_surface_destroy(removed.first)
    end
    @scaled_surfaces[key] = [surface, surface_width, surface_height]
  end

  def context_pointer(context)
    CairoDraw.context_pointer(context)
  end

  def cairo
    @cairo ||= Module.new do
      extend Fiddle::Importer
      library = Platform.cairo_library
      raise 'Cairo library not found (install cairo for your OS)' unless library
      dlload library
      extern 'void* cairo_image_surface_create_from_png(const char*)'
      extern 'void* cairo_image_surface_create(int, int, int)'
      extern 'int cairo_surface_status(void*)'
      extern 'void cairo_surface_destroy(void*)'
      extern 'void* cairo_create(void*)'
      extern 'void cairo_destroy(void*)'
      extern 'int cairo_image_surface_get_width(void*)'
      extern 'int cairo_image_surface_get_height(void*)'
      extern 'void* cairo_pattern_create_for_surface(void*)'
      extern 'void cairo_pattern_set_extend(void*, int)'
      extern 'void cairo_pattern_set_filter(void*, int)'
      extern 'void cairo_pattern_destroy(void*)'
      extern 'void cairo_save(void*)'
      extern 'void cairo_restore(void*)'
      extern 'void cairo_translate(void*, double, double)'
      extern 'void cairo_rotate(void*, double)'
      extern 'void cairo_scale(void*, double, double)'
      extern 'void cairo_set_source(void*, void*)'
      extern 'void cairo_set_source_surface(void*, void*, double, double)'
      extern 'void cairo_paint(void*)'
      extern 'void cairo_paint_with_alpha(void*, double)'
      extern 'void cairo_rectangle(void*, double, double, double, double)'
      extern 'void cairo_arc(void*, double, double, double, double, double)'
      extern 'void cairo_clip(void*)'
    end
  end
end
