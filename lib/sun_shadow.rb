# frozen_string_literal: true

# Положение Солнца и параметры теней по игровому времени суток.
# День начинается с восхода (Утро), солнце идёт по дуге восток → юг → запад
# (azimuth 0..π), а ночью (после Вечера) теней от Солнца нет.
#
# Максимальная высота Солнца плавно меняется по сезону (синусоида с максимумом
# в середине июля 60° и минимумом в середине января 30°): в середине апреля и
# октября 45°, в мае и сентябре равны, в марте и ноябре равны, в июне и августе
# равны, в декабре и феврале равны.
module SunShadow
  SEASON_ELEVATION = { 'Весна' => 45.0, 'Лето' => 60.0, 'Осень' => 45.0, 'Зима' => 30.0 }.freeze
  DEFAULT_ELEVATION = 45.0
  MEAN_ELEVATION = 45.0
  AMPLITUDE = 15.0
  # Пик высоты — середина июля: июль 4-й в календарном порядке от марта,
  # его середина — (4 + 0.5) / 12 = 0.375 года.
  PEAK_YEAR_FRACTION = 4.5 / 12
  MONTH_INDEX = {
    'Март' => 0, 'Апрель' => 1, 'Май' => 2, 'Июнь' => 3, 'Июль' => 4, 'Август' => 5,
    'Сентябрь' => 6, 'Октябрь' => 7, 'Ноябрь' => 8, 'Декабрь' => 9, 'Январь' => 10, 'Февраль' => 11
  }.freeze
  MAX_LENGTH = 1.9
  HORIZON_FADE = 0.06
  # Пользовательское требование: тени на 60% менее заметные (40% от базовой плотности).
  OPACITY_SCALE = 0.4
  BASE_ALPHA = 0.10
  ELEVATION_ALPHA = 0.22

  module_function

  # Максимальная полуденная высота Солнца (градусы) для данного времени года.
  def max_elevation(time)
    return DEFAULT_ELEVATION unless time.is_a?(Hash)

    year_fraction = time[:year_fraction]
    if year_fraction.is_a?(Numeric)
      return season_curve(year_fraction.to_f)
    end

    month_index = MONTH_INDEX[time[:month]]
    return season_curve((month_index + 0.5) / 12.0) if month_index

    season = time[:season]
    return season_curve((MONTH_INDEX.fetch(season_months.fetch(season, 'Март')) + 0.5) / 12.0) if season

    DEFAULT_ELEVATION
  end

  def season_months
    {
      'Весна' => 'Апрель', 'Лето' => 'Июль', 'Осень' => 'Октябрь', 'Зима' => 'Январь'
    }
  end

  def season_curve(year_fraction)
    MEAN_ELEVATION + AMPLITUDE * Math.cos(2 * Math::PI * (year_fraction - PEAK_YEAR_FRACTION))
  end

  # Возвращает Hash с параметрами тени или nil ночью.
  #   max_elevation: полуденная высота Солнца в градусах;
  #   sun_height: текущая высота Солнца в градусах (0 у горизонта);
  #   elevation: 0..1 — доля от полуденной высоты;
  #   azimuth: угол солнца в радианах (0 — восток, π/2 — юг, π — запад);
  #   shadow_dx, shadow_dy: единичный вектор направления тени (x — восток, y — юг);
  #   length: множитель длины тени (1/tan высоты, ограничен MAX_LENGTH);
  #   alpha: прозрачность тени (уменьшена на 60%).
  def state(time)
    return nil unless time.is_a?(Hash)

    weights = time[:part_weights] || [0.25, 0.25, 0.25, 0.25]
    daylight = weights[0].to_f + weights[1].to_f + weights[2].to_f
    return nil unless daylight.positive?

    day_fraction = time[:day_fraction]
    return nil unless day_fraction && day_fraction >= 0.0 && day_fraction < daylight

    progress = (day_fraction / daylight).clamp(0.0, 1.0)
    azimuth = Math::PI * progress
    max_elevation = max_elevation(time)
    sun_height = Math.sin(azimuth) * max_elevation
    elevation_ratio = max_elevation.positive? ? sun_height / max_elevation : 0.0
    elevation_rad = [sun_height, 1.0].max * Math::PI / 180.0
    length = (1.0 / Math.tan(elevation_rad)).clamp(0.0, MAX_LENGTH)
    # Плавное появление/исчезновение у горизонта на рассвете и закате.
    fade = [progress / HORIZON_FADE, 1.0].min.clamp(0.0, 1.0) *
           [(1.0 - progress) / HORIZON_FADE, 1.0].min.clamp(0.0, 1.0)
    alpha = (BASE_ALPHA + ELEVATION_ALPHA * elevation_ratio) * fade * OPACITY_SCALE
    {
      max_elevation: max_elevation,
      sun_height: sun_height,
      elevation: elevation_ratio,
      azimuth: azimuth,
      shadow_dx: -Math.cos(azimuth),
      shadow_dy: -Math.sin(azimuth),
      length: length,
      alpha: alpha.clamp(0.0, 0.32 * OPACITY_SCALE)
    }
  end
end
