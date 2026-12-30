# frozen_string_literal: true

class WorldClock
  DAY_SECONDS = 240
  # Сутки в игре начинаются с утра (06:00), поэтому час суток = доля суток * 24 + 6.
  DAY_START_HOUR = 6
  SEASONS = {
    'Весна' => %w[Март Апрель Май],
    'Лето' => %w[Июнь Июль Август],
    'Осень' => %w[Сентябрь Октябрь Ноябрь],
    'Зима' => %w[Декабрь Январь Февраль]
  }.freeze
  PARTS = %w[Утро День Вечер Ночь].freeze

  def initialize(settings)
    @settings = settings
    @season_lengths = SEASONS.keys.map { |name| [duration('season_durations', name, 30), 3].max }
    @parts = PARTS.map { |name| duration('day_durations', name, 6) }
  end

  def initial_seconds
    season = @settings.fetch('season', 'Осень')
    season_index = SEASONS.keys.index(season) || 2
    month_index = SEASONS.fetch(SEASONS.keys[season_index]).index(@settings['month']) || 0
    start_day = @season_lengths.take(season_index).sum + (@season_lengths[season_index] * month_index + 2) / 3
    part = PARTS.index(@settings.fetch('start_time', 'Утро')) || 0
    weights = part_weights(start_day)
    fraction = weights.take(part).sum + weights[part] / 2.0
    start_day * DAY_SECONDS + (fraction * DAY_SECONDS).round
  end

  def hour_at(seconds)
    fraction = (seconds.to_i % DAY_SECONDS).to_f / DAY_SECONDS
    (fraction * 24.0 + DAY_START_HOUR) % 24.0
  end

  def at(seconds)
    raise ArgumentError, 'invalid world clock' unless seconds.is_a?(Integer) && seconds >= 0

    cycle_days = @season_lengths.sum
    day_number, second = seconds.divmod(DAY_SECONDS)
    year_day = day_number % cycle_days
    index = 0
    while year_day >= @season_lengths[index]
      year_day -= @season_lengths[index]
      index += 1
    end
    season_length = @season_lengths[index]
    month_index = [year_day * 3 / season_length, 2].min
    month_start = (month_index * season_length + 2) / 3
    january_start = @season_lengths.take(3).sum + (@season_lengths[3] + 2) / 3
    initial_day = initial_seconds / DAY_SECONDS
    year = (day_number - january_start).div(cycle_days) - (initial_day - january_start).div(cycle_days)
    weights = part_weights(day_number)
    part_progress = second.to_f / DAY_SECONDS
    part_index = 0
    while part_index < 3 && part_progress >= weights[part_index]
      part_progress -= weights[part_index]
      part_index += 1
    end
    {
      season: SEASONS.keys[index], month: SEASONS.values[index][month_index], year: year,
      absolute_day: day_number,
      day: year_day - month_start + 1, season_fraction: (year_day + second.to_f / DAY_SECONDS) / season_length,
      year_fraction: (day_number % cycle_days + second.to_f / DAY_SECONDS) / cycle_days,
      part: PARTS[part_index], part_index: part_index, part_fraction: part_progress / weights[part_index],
      part_weights: weights,
      day_fraction: second.to_f / DAY_SECONDS
    }
  end

  private

  def part_weights(day_number)
    day = day_number % @season_lengths.sum
    season = 0
    while day >= @season_lengths[season]
      day -= @season_lengths[season]
      season += 1
    end
    position = (day + 0.5).to_f / @season_lengths[season]
    dominant = Array.new(4, 0.0)
    if position < 0.5
      dominant[(season - 1) % 4] = 0.5 - position
      dominant[season] = 0.5 + position
    else
      dominant[season] = 1.5 - position
      dominant[(season + 1) % 4] = position - 0.5
    end
    total = @parts.sum.to_f
    @parts.each_index.map { |i| 0.04 + 0.30 * @parts[i] / total + 0.54 * dominant[i] }
  end

  def duration(group, name, default)
    value = @settings.fetch(group, {}).fetch(name, default)
    raise ArgumentError, "invalid #{group} for #{name}" unless value.is_a?(Integer) && value.between?(0, 90)

    [value, 1].max
  end
end
