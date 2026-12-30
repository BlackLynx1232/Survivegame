# frozen_string_literal: true

require 'fileutils'
require 'zlib'
require 'fiddle'
require_relative 'platform'
require_relative 'cairo_draw'

# Кэш рамок эффекта перегрева/замерзания. Рамка для конкретного размера окна,
# цвета и признака замерзания рисуется один раз в Cairo-изображение, сохраняется
# на диск (в кэш приложения) и при следующих запусках, новых мирах и повторных
# сценариях загружается оттуда без перерисовки. Сила эффекта применяется при
# отрисовке как общая прозрачность (paint_with_alpha), поэтому одна рамка
# подходит для любого exposure.
module VignetteCache
  module_function

  # Версия формата и геометрии рамки: старые файлы при изменении игнорируются.
  FORMAT_VERSION = 1
  SPIKE_STEP = 32
  BORDER_LAYERS = 5
  MEMORY_LIMIT = 6

  def cache_dir
    @cache_dir || File.join(Platform.app_cache_dir, 'vignette')
  end

  # Переопределение каталога кэша (тесты используют временный каталог).
  def cache_dir=(path)
    reset_memory!
    @cache_dir = path
  end

  def frame_file(width, height, color, frost)
    label = "#{width}x#{height}_#{color.join('-')}_#{frost ? 'frost' : 'heat'}_v#{FORMAT_VERSION}.vgn"
    File.join(cache_dir, label)
  end

  # Рамка из кэша: в памяти, а при промахе — с диска или создаётся заново.
  def frame(width, height, color, frost)
    width = width.to_i
    height = height.to_i
    return nil if width <= 0 || height <= 0

    @frames ||= {}
    key = [width, height, color, frost]
    cached = @frames[key]
    return cached if cached

    entry = load_frame(width, height, color, frost) || build_frame(width, height, color, frost)
    remember(key, entry)
    entry
  end

  # Рисует рамку поверх сцены с силой effect strength 0..1.
  def paint(context, width, height, color, strength, frost)
    strength = strength.to_f.clamp(0.0, 1.0)
    return false if strength.zero? || !Platform.native_cairo? || context.nil?

    entry = frame(width, height, color, frost)
    return false unless entry

    cairo = CairoDraw.cairo
    cr = CairoDraw.context_pointer(context)
    cairo.cairo_set_operator(cr, CairoDraw::CAIRO_OPERATOR_OVER)
    cairo.cairo_set_source(cr, entry[:pattern])
    cairo.cairo_paint_with_alpha(cr, strength)
    true
  end

  # Сбрасывает только память: файлы на диске остаются для следующих запусков.
  def reset_memory!
    (@frames || {}).each_value { |entry| release(entry) }
    @frames = {}
  end

  def memory_keys
    (@frames || {}).keys
  end

  def remember(key, entry)
    release(@frames.shift[1]) while @frames.size >= MEMORY_LIMIT
    @frames[key] = entry
  end

  def release(entry)
    cairo = CairoDraw.cairo
    cairo.cairo_pattern_destroy(entry[:pattern]) if entry[:pattern]
    cairo.cairo_surface_destroy(entry[:surface]) if entry[:surface]
  rescue StandardError
    nil
  end

  # Загрузка готовой рамки с диска (формат: zlib от сырых ARGB32-пикселей).
  def load_frame(width, height, color, frost)
    path = frame_file(width, height, color, frost)
    return nil unless File.file?(path)

    raw = Zlib::Inflate.inflate(File.binread(path))
    size = width * height * 4
    return nil unless raw.bytesize == size

    memory = Fiddle::Pointer.malloc(size)
    memory[0, size] = raw
    cairo = CairoDraw.cairo
    surface = cairo.cairo_image_surface_create_for_data(memory, 0, width, height, width * 4)
    return nil unless cairo.cairo_surface_status(surface).zero?

    cairo.cairo_surface_mark_dirty(surface)
    { pattern: cairo.cairo_pattern_create_for_surface(surface), surface: surface,
      memory: memory, source: :disk, key: [width, height, color, frost] }
  rescue StandardError
    nil
  end

  # Создание рамки (полная сила 1.0) и сохранение её в дисковый кэш.
  def build_frame(width, height, color, frost)
    cairo = CairoDraw.cairo
    surface = cairo.cairo_image_surface_create(0, width, height)
    raise 'Cannot create vignette surface' unless cairo.cairo_surface_status(surface).zero?

    cr = cairo.cairo_create(surface)
    begin
      paint_frame(cr, width, height, color, frost)
    ensure
      cairo.cairo_destroy(cr)
    end
    cairo.cairo_surface_flush(surface)
    bytes = cairo.cairo_image_surface_get_data(surface)[0, width * height * 4]
    store_frame(width, height, color, frost, bytes)
    { pattern: cairo.cairo_pattern_create_for_surface(surface), surface: surface,
      source: :created, key: [width, height, color, frost] }
  end

  # Геометрия рамки при полной силе: 5 слоёв по краям и зубчатые шипы.
  def paint_frame(cr, width, height, color, frost)
    cairo = CairoDraw.cairo
    BORDER_LAYERS.times do |index|
      band = index * 6
      thickness = 6 + index * 6
      opacity = (BORDER_LAYERS - index) / 10.0
      CairoDraw.set_color(cr, { r: color[0], g: color[1], b: color[2], a: opacity })
      [[0, band, width, thickness], [0, height - thickness, width, thickness],
       [band, 0, thickness, height], [width - thickness, 0, thickness, height]].each do |x, y, w, h|
        cairo.cairo_new_path(cr)
        cairo.cairo_rectangle(cr, x.to_f, y.to_f, w.to_f, h.to_f)
        cairo.cairo_fill(cr)
      end
    end
    CairoDraw.set_color(cr, { r: color[0], g: color[1], b: color[2], a: 0.55 })
    (0..(width / SPIKE_STEP).ceil).each do |index|
      x = index * SPIKE_STEP
      spike = 10 + (index * 19 % 28)
      cairo.cairo_new_path(cr)
      cairo.cairo_move_to(cr, x.to_f, height.to_f)
      cairo.cairo_line_to(cr, x + SPIKE_STEP / 2.0, height - spike)
      cairo.cairo_line_to(cr, (x + SPIKE_STEP).to_f, height.to_f)
      cairo.cairo_close_path(cr)
      cairo.cairo_fill(cr)
      next unless frost

      cairo.cairo_new_path(cr)
      cairo.cairo_move_to(cr, x.to_f, 0.0)
      cairo.cairo_line_to(cr, x + SPIKE_STEP / 2.0, spike.to_f)
      cairo.cairo_line_to(cr, (x + SPIKE_STEP).to_f, 0.0)
      cairo.cairo_close_path(cr)
      cairo.cairo_fill(cr)
    end
  end

  def store_frame(width, height, color, frost, bytes)
    FileUtils.mkdir_p(cache_dir)
    path = frame_file(width, height, color, frost)
    temp = "#{path}.#{Process.pid}.tmp"
    File.binwrite(temp, Zlib::Deflate.deflate(bytes))
    File.rename(temp, path)
  rescue StandardError
    begin
      File.delete(temp) if temp && File.exist?(temp)
    rescue StandardError
      nil
    end
  end
end
