# frozen_string_literal: true

module Climate
  MONTHS = %w[Март Апрель Май Июнь Июль Август Сентябрь Октябрь Ноябрь Декабрь Январь Февраль].freeze
  ICE = [1, 0.2, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1].freeze
  AUTUMN = [0, 0, 0, 0, 0, 0.25, 0, 1, 1, 0, 0, 0, 0].freeze
  LEAVES = [0, 0.03, 0.12, 0.7, 1, 0.85, 0.75, 0.75, 0, 0, 0, 0, 0].freeze
  GROUND_LEAVES = [0, 0, 0, 0, 0, 0.1, 0.35, 0.15, 1, 0.8, 0, 0, 0].freeze
  DROUGHT = [0, 0, 0, 0, 0.9, 0.65, 0, 0, 0, 0, 0, 0, 0].freeze
  BUDS = [0, 0.45, 1, 0.2, 0, 0, 0, 0, 0, 0, 0, 0, 0].freeze
  # Снежный покров по календарю: в декабре снег ещё не лежит, в январе
  # накапливается до плотного слоя, в феврале держится, в марте–апреле
  # активно тает, в мае исчезает.
  SNOW_JANUARY_START = 0.85
  SNOW_MARCH_MELT = 0.55
  SNOW_APRIL_MELT = 0.45

  module_function

  # Детерминированная высота снежного покрова 0..1 по игровому времени.
  def snow_at(time)
    return 0.0 unless time.is_a?(Hash)

    season_index = %w[Весна Лето Осень Зима].index(time[:season])
    return 0.0 unless season_index

    position = season_index * 3 + time[:season_fraction].to_f * 3
    index = position.floor % 12
    month_fraction = position % 1
    value = case index
            when 9 then 0.0 # Декабрь
            when 10 then SNOW_JANUARY_START + (1.0 - SNOW_JANUARY_START) * month_fraction # Январь
            when 11 then 1.0 # Февраль
            when 0 then 1.0 - SNOW_MARCH_MELT * month_fraction # Март
            when 1 then SNOW_APRIL_MELT * (1.0 - month_fraction) # Апрель
            else 0.0
            end
    value.clamp(0.0, 1.0)
  end

  def at(time, seed = 0)
    position = %w[Весна Лето Осень Зима].index(time.fetch(:season)) * 3 +
               time.fetch(:season_fraction) * 3
    index = position.floor % 12
    fraction = position % 1
    interpolate = ->(values) { values[index] * (1 - fraction) + values[index + 1] * fraction }
    temperature = 5 + 40 * Math.cos(2 * Math::PI * (position - 4.5) / 12)
    day = time.fetch(:absolute_day, 0)
    roll = ((day * 1_103_515_245 + seed.to_i * 12_345 + 1_013_904_223) & 0x7fffffff) % 100
    rain_chance = [65, 85, 30, 5, 0, 0, 10, 25, 15, 0, 0, 0][index]
    snow_chance = [0, 0, 0, 0, 0, 0, 0, 0, 0, 50, 80, 0][index]
    weather = if roll < snow_chance then :snow
              elsif roll < rain_chance then :rain
              else :clear
              end
    {
      temperature: temperature, snow: snow_at(time), ice: interpolate.call(ICE),
      autumn: interpolate.call(AUTUMN), leaves: interpolate.call(LEAVES),
      ground_leaves: interpolate.call(GROUND_LEAVES), drought: interpolate.call(DROUGHT),
      buds: interpolate.call(BUDS), weather: weather,
      falling_leaves: index == 7 ? fraction : 0
    }
  end
end
