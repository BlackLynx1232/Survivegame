# frozen_string_literal: true

require 'fiddle/import'

class GroundTexture
  def initialize(path)
    @surface = cairo.cairo_image_surface_create_from_png(path)
    status = cairo.cairo_surface_status(@surface)
    raise "Cannot load ground texture (Cairo status #{status}): #{path}" unless status.zero?

    @pattern = cairo.cairo_pattern_create_for_surface(@surface)
    cairo.cairo_pattern_set_extend(@pattern, 1)
    @width = cairo.cairo_image_surface_get_width(@surface)
    @height = cairo.cairo_image_surface_get_height(@surface)
  end

  def draw(context, map_x, map_y, tile)
    # libui-ng's GTK uiDrawContext begins with its cairo_t pointer.
    cairo_context = context_pointer(context)

    cairo.cairo_save(cairo_context)
    cairo.cairo_translate(cairo_context, map_x, map_y)
    scale = tile * 8 / @width.to_f
    cairo.cairo_scale(cairo_context, scale, scale)
    cairo.cairo_set_source(cairo_context, @pattern)
    cairo.cairo_paint(cairo_context)
    cairo.cairo_restore(cairo_context)
  end

  def draw_object(context, x, y, width, height, round: false, opacity: 1.0, rotation: 0.0)
    cairo_context = context_pointer(context)
    cairo.cairo_save(cairo_context)
    cairo.cairo_translate(cairo_context, x + width / 2.0, y + height / 2.0)
    cairo.cairo_rotate(cairo_context, rotation)
    cairo.cairo_translate(cairo_context, -width / 2.0, -height / 2.0)
    surface, surface_width, surface_height = scaled_surface(width, height)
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

  private

  def scaled_surface(width, height)
    surface_width = [(width * 2).ceil, 1].max
    surface_height = [(height * 2).ceil, 1].max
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
    if @scaled_surfaces.length >= 2
      _, removed = @scaled_surfaces.shift
      cairo.cairo_surface_destroy(removed.first)
    end
    @scaled_surfaces[key] = [surface, surface_width, surface_height]
  end

  def context_pointer(context)
    pointer = Fiddle::Pointer.new(context.to_i)[0, Fiddle::SIZEOF_VOIDP].unpack1('J')
    raise 'Invalid GTK drawing context' if pointer.zero?

    pointer
  end

  def cairo
    @cairo ||= Module.new do
      extend Fiddle::Importer
      dlload 'libcairo.so.2'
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
