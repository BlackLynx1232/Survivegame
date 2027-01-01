# frozen_string_literal: true

require 'fiddle'
require 'fiddle/import'
require_relative 'platform'
require_relative 'ui_scale'

class PngEmojiIcons
  G_CONNECT_AFTER = 1
  SUCCESS = 0
  MAP_SURFACE_CACHE_LIMIT = 12

  def initialize(menu)
    @menu = menu
    @icon_surfaces = {}
    @map_surfaces = {}
  end

  def dispose
    return false if @disposed

    @disposed = true
    (@icon_surfaces || {}).each_value { |surface| destroy_surface(surface) }
    destroy_surface(@logo_surface) if @logo_surface
    (@map_surfaces || {}).each_value { |surface| destroy_surface(surface) }
    @icon_surfaces = {}
    @map_surfaces = {}
    @logo_surface = nil
    true
  end

  def install(area)
    return false unless Platform.gtk_backend?

    @icon_surfaces = WorldsMenu::ICON_PATHS.to_h do |icon, path|
      [icon, load_surface(path)]
    end
    @logo_surface = load_surface(@menu.logo_path) if @menu.logo_path

    @draw_callback = Fiddle::Closure::BlockCaller.new(
      Fiddle::TYPE_INT,
      [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP]
    ) do |_widget, context, _data|
      draw_icons(context)
      0
    end
    widget = Glimmer::LibUI.control_handle(area.libui)
    connected = gobject.g_signal_connect_data(widget, 'draw', @draw_callback, nil, nil, G_CONNECT_AFTER)
    raise 'Survive: failed to attach PNG icons to the LibUI drawing area.' if connected.zero?

    true
  end

  private

  def draw_icons(context)
    cairo.cairo_save(context)
    cairo.cairo_scale(context, UiScale.factor, UiScale.factor)
    @menu.raster_positions.each do |position|
      surface = if position[:kind] == :logo
                  @logo_surface
                elsif position[:kind] == :world_map
                  map_surface(position[:path])
                else
                  @icon_surfaces.fetch(position[:icon])
                end
      if position[:kind] == :world_map
        source_width = cairo.cairo_image_surface_get_width(surface)
        source_height = cairo.cairo_image_surface_get_height(surface)
        scale_x = position[:width].to_f / source_width
        scale_y = position[:height].to_f / source_height
        cairo.cairo_save(context)
        cairo.cairo_translate(context, position[:x], position[:y])
        cairo.cairo_scale(context, scale_x, scale_y)
        cairo.cairo_set_source_surface(context, surface, 0, 0)
        cairo.cairo_paint(context)
        cairo.cairo_restore(context)
      else
        cairo.cairo_set_source_surface(context, surface, position[:x], position[:y])
        cairo.cairo_paint(context)
      end
    end
    cairo.cairo_restore(context)
  end

  # Превью миров переиспользуют поверхность по пути; иначе PNG-сурфейс
  # создавался заново каждый кадр и никогда не освобождался.
  def map_surface(path)
    @map_surfaces ||= {}
    cached = @map_surfaces.delete(path)
    surface = cached || load_surface(path)
    @map_surfaces[path] = surface
    while @map_surfaces.length > MAP_SURFACE_CACHE_LIMIT
      _old_path, old_surface = @map_surfaces.shift
      destroy_surface(old_surface)
    end
    surface
  end

  def destroy_surface(surface)
    return unless surface

    cairo.cairo_surface_destroy(surface)
  rescue StandardError
    nil
  end

  def load_surface(path)
    surface = cairo.cairo_image_surface_create_from_png(path)
    status = cairo.cairo_surface_status(surface)
    return surface if status == SUCCESS

    message = Fiddle::Pointer.new(cairo.cairo_status_to_string(status)).to_s
    cairo.cairo_surface_destroy(surface)
    raise "Survive: couldn't load PNG image #{path}: #{message}"
  end

  def gobject
    @gobject ||= native_api(Platform.gobject_library).tap do |api|
      api.extern('unsigned long g_signal_connect_data(void*, const char*, void*, void*, void*, int)')
    end
  end

  def cairo
    @cairo ||= native_api(Platform.cairo_library).tap do |api|
      api.extern('void* cairo_image_surface_create_from_png(const char*)')
      api.extern('int cairo_surface_status(void*)')
      api.extern('const char* cairo_status_to_string(int)')
      api.extern('void cairo_set_source_surface(void*, void*, double, double)')
      api.extern('void cairo_paint(void*)')
      api.extern('void cairo_save(void*)')
      api.extern('void cairo_restore(void*)')
      api.extern('void cairo_translate(void*, double, double)')
      api.extern('void cairo_scale(void*, double, double)')
      api.extern('int cairo_image_surface_get_width(void*)')
      api.extern('int cairo_image_surface_get_height(void*)')
      api.extern('void cairo_surface_destroy(void*)')
    end
  end

  def native_api(library)
    Module.new.tap do |api|
      api.extend(Fiddle::Importer)
      api.dlload(library)
    end
  end
end
