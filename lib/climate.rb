# frozen_string_literal: true

module Climate
  MONTHS = %w[Март Апрель Май Июнь Июль Август Сентябрь Октябрь Ноябрь Декабрь Январь Февраль].freeze
  SEASONS = %w[Весна Лето Осень Зима].freeze

  # Умеренный климат воронежского типа, но с экстремальными сезонами:
  # зима падает до −20 °C к середине января (начало декабря и конец февраля
  # остаются около −5 °C), лето — как в Саудовской Аравии (+50 °C в середине
  # июля), май и сентябрь — классические умеренные (+22 °C).
  MEAN_TEMPERATURE = 8.5
  TEMPERATURE_AMPLITUDE = 19.5
  TEMPERATURE_PEAK_POSITION = 4.5
  # С этой температуры тело начинает перегреваться (раньше было +35 °C).
  OVERHEAT_TEMPERATURE = 25.0
  # Температура в начале декабря: к этому морозу привязано появление снега в ноябре.
  DECEMBER_START_TEMPERATURE = MEAN_TEMPERATURE +
                               TEMPERATURE_AMPLITUDE * Math.cos(2 * Math::PI * (9 - TEMPERATURE_PEAK_POSITION) / 12)

  # Календарные кривые 0..1 по месяцам Март..Февраль (+Март для интерполяции).
  ICE = [1.0, 0.2, 0, 0, 0, 0, 0, 0, 0.25, 0.75, 1, 1, 1].freeze
  # Листва желтеет и краснеет постепенно: в начале сентября ещё зелёная,
  # к октябрю — жёлто-красно-оранжевая, в октябре опадает.
  AUTUMN = [0, 0, 0, 0, 0, 0, 0.05, 0.6, 0.95, 0, 0, 0, 0].freeze
  # В апреле листва возвращается постепенно, к маю — полный объём,
  # в октябре так же постепенно опадает.
  LEAVES = [0, 0, 0.7, 1, 1, 1, 1, 0.92, 0.12, 0, 0, 0, 0].freeze
  GROUND_LEAVES = [0, 0, 0, 0, 0, 0, 0.08, 0.25, 0.85, 0.6, 0, 0, 0].freeze
  DROUGHT = [0, 0, 0, 0.2, 0.9, 0.85, 0.1, 0, 0, 0, 0, 0, 0].freeze
  BUDS = [0, 0.2, 0.95, 0.3, 0, 0, 0, 0, 0, 0, 0, 0, 0].freeze
  # Ветер: осенью сильнее (гонит листву), летом слабее.
  WIND = [0.45, 0.5, 0.45, 0.35, 0.25, 0.3, 0.55, 0.85, 0.75, 0.55, 0.45, 0.5, 0.45].freeze

  # Вероятности осадков (%) по месяцам Март..Февраль: при морозе выпадает снег,
  # в тёплые месяцы — дождь. Лето сухое и без дождей (только палящее солнце),
  # весна и осень дождливые.
  SNOW_CHANCE = [35, 0, 0, 0, 0, 0, 0, 0, 30, 65, 80, 60].freeze
  RAIN_CHANCE = [25, 55, 45, 0, 0, 0, 20, 10, 30, 20, 0, 5].freeze

  # Летняя жара: последний день мая и сентябрь остаются классическими (+22 °C),
  # 1 июня — +25 °C (уже перегрев), затем воздух плавно и быстро растёт до
  # пика +50 °C в середине июля, а к 10 августа возвращается к +25 °C и к
  # 1 сентября — к базовым +22 °C.
  SUMMER_START_TEMPERATURE = 25.0      # 1 июня (и ~25 °C 10 августа)
  SUMMER_PEAK_TEMPERATURE = 50.0       # середина июля — самый ад
  SUMMER_EDGE_RAMP = 0.05              # полдня в конце мая на подъём до +25 °C

  # Зимняя стужа: 1 декабря и конец февраля остаются классическими (около −5 °C,
  # базовая кривая), а к середине января воздух падает до −20 °C — резко,
  # как летний зной, но в минус.
  WINTER_MIN_TEMPERATURE = -20.0

  # Снежный покров: в ноябре ложится только после первых морозов, в декабре
  # уже лежит и растёт к январю, в феврале держится максимум, в марте–апреле
  # активно тает, в мае исчезает.
  NOVEMBER_SNOW_MAX = 0.55
  SNOW_JANUARY_START = 0.85
  SNOW_MARCH_MELT = 0.55
  SNOW_APRIL_MELT = 0.45

  module_function

  def position_of(time)
    return nil unless time.is_a?(Hash)

    season_index = SEASONS.index(time[:season])
    return nil unless season_index

    season_index * 3 + time[:season_fraction].to_f * 3
  end

  def temperature_at(position)
    position %= 12
    rise_start = 3.0 - SUMMER_EDGE_RAMP
    if position >= 3.0 && position < 6.0
      summer_temperature(position)
    elsif position >= rise_start && position < 3.0
      blend(base_temperature_at(rise_start), SUMMER_START_TEMPERATURE,
            smoothstep((position - rise_start) / SUMMER_EDGE_RAMP))
    elsif position >= 9.0
      winter_temperature(position)
    else
      base_temperature_at(position)
    end
  end

  # Базовый умеренный профиль года (вне летнего экстремума).
  def base_temperature_at(position)
    MEAN_TEMPERATURE + TEMPERATURE_AMPLITUDE * Math.cos(2 * Math::PI * (position - TEMPERATURE_PEAK_POSITION) / 12)
  end

  # Июнь–август: старт с +25 °C 1 июня, плавный и быстрый рост к пику +50 °C в
  # середине июля, к 10 августа спад до +25 °C и к 1 сентября — базовые +22 °C.
  def summer_temperature(position)
    fraction = (position - 3.0) / 3.0
    finish = base_temperature_at(6.0)
    span = SUMMER_START_TEMPERATURE + (finish - SUMMER_START_TEMPERATURE) * fraction
    middle = SUMMER_START_TEMPERATURE + (finish - SUMMER_START_TEMPERATURE) * 0.5
    span + (SUMMER_PEAK_TEMPERATURE - middle) * Math.sin(Math::PI * fraction)
  end

  # Декабрь–февраль: от классических −5 °C 1 декабря быстро вниз к −20 °C
  # в середине января и обратно к −5 °C к концу февраля (базовая кривая).
  def winter_temperature(position)
    fraction = (position - 9.0) / 3.0
    edge = base_temperature_at(9.0)
    span = edge + (base_temperature_at(12.0) - edge) * fraction
    span + (WINTER_MIN_TEMPERATURE - edge) * Math.sin(Math::PI * fraction)
  end

  def blend(from, to, fraction)
    from + (to - from) * fraction.clamp(0.0, 1.0)
  end

  def smoothstep(fraction)
    t = fraction.clamp(0.0, 1.0)
    t * t * (3.0 - 2.0 * t)
  end

  # Детерминированная высота снежного покрова 0..1 по игровому времени.
  def snow_at(time)
    position = position_of(time)
    return 0.0 unless position

    index = position.floor % 12
    fraction = position % 1
    value = case index
            when 8 then NOVEMBER_SNOW_MAX * subzero_share(position) # Ноябрь
            when 9 then NOVEMBER_SNOW_MAX + (SNOW_JANUARY_START - NOVEMBER_SNOW_MAX) * fraction # Декабрь
            when 10 then SNOW_JANUARY_START + (1.0 - SNOW_JANUARY_START) * fraction # Январь
            when 11 then 1.0 # Февраль
            when 0 then 1.0 - SNOW_MARCH_MELT * fraction # Март
            when 1 then SNOW_APRIL_MELT * (1.0 - fraction) # Апрель
            else 0.0
            end
    value.clamp(0.0, 1.0)
  end

  # Доля ноября от первых морозов до конца месяца: снег ложится только при t ≤ 0.
  def subzero_share(position)
    temperature = temperature_at(position)
    return 0.0 if temperature >= 0

    [(-temperature / -DECEMBER_START_TEMPERATURE), 1.0].min
  end

  def at(time, seed = 0)
    position = SEASONS.index(time.fetch(:season)) * 3 + time.fetch(:season_fraction) * 3
    index = position.floor % 12
    fraction = position % 1
    interpolate = ->(values) { values[index] * (1 - fraction) + values[index + 1] * fraction }
    temperature = temperature_at(position)
    day = time.fetch(:absolute_day, 0)
    roll = ((day * 1_103_515_245 + seed.to_i * 12_345 + 1_013_904_223) & 0x7fffffff) % 100
    {
      temperature: temperature, snow: snow_at(time), ice: interpolate.call(ICE),
      autumn: interpolate.call(AUTUMN), leaves: interpolate.call(LEAVES),
      ground_leaves: interpolate.call(GROUND_LEAVES), drought: interpolate.call(DROUGHT),
      buds: interpolate.call(BUDS), wind: interpolate.call(WIND),
      weather: weather_at(index, temperature, roll),
      falling_leaves: falling_leaves(index, fraction)
    }
  end

  def weather_at(index, temperature, roll)
    if temperature <= 0
      roll < SNOW_CHANCE[index] ? :snow : :clear
    else
      roll < RAIN_CHANCE[index] ? :rain : :clear
    end
  end

  # Листопад идёт с сентября по ноябрь: в сентябре редкие листья, в октябре
  # основной листопад (усиливается к концу месяца), в ноябре затухает.
  def falling_leaves(index, fraction)
    case index
    when 6 then fraction * 0.3
    when 7 then 0.3 + fraction * 0.7
    when 8 then 1.0 - fraction
    else 0.0
    end
  end
end
