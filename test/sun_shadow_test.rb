# frozen_string_literal: true

require 'minitest/autorun'
require 'glimmer-dsl-libui'
require_relative '../lib/sun_shadow'
require_relative '../lib/worlds_menu'

class SunShadowTest < Minitest::Test
  WEIGHTS = [0.25, 0.25, 0.25, 0.25].freeze
  DAYLIGHT = 0.75

  def time_at(progress, season: 'Лето', extra: {})
    { season: season, day_fraction: DAYLIGHT * progress, part_weights: WEIGHTS }.merge(extra)
  end

  def shadow_instance(menu, progress, extra: {})
    menu.instance_variable_set(:@shadow_footprints, [])
    sun = SunShadow.state(time_at(progress, extra: extra))
    list = []
    menu.send(:draw_sprite_shadow, true, list, 100.0, 100.0, 40.0, 60.0, sun)
    list
  end

  def test_no_shadow_without_time_or_at_night
    assert_nil SunShadow.state(nil)
    assert_nil SunShadow.state({})
    assert_nil SunShadow.state(season: 'Лето', day_fraction: 0.80, part_weights: WEIGHTS)
    assert_nil SunShadow.state(season: 'Лето', day_fraction: DAYLIGHT, part_weights: WEIGHTS)
  end

  def test_sun_azimuth_and_shadow_direction_rotate_through_the_day
    morning = SunShadow.state(time_at(0.25))
    noon = SunShadow.state(time_at(0.5))
    evening = SunShadow.state(time_at(0.75))

    assert_in_delta Math::PI * 0.25, morning[:azimuth], 1e-6
    assert_in_delta Math::PI * 0.5, noon[:azimuth], 1e-6
    assert_in_delta Math::PI * 0.75, evening[:azimuth], 1e-6

    assert_operator morning[:shadow_dx], :<, -0.5
    assert_in_delta 0.0, noon[:shadow_dx], 1e-6
    assert_in_delta(-1.0, noon[:shadow_dy], 1e-6)
    assert_operator evening[:shadow_dx], :>, 0.5
  end

  def test_shadow_is_shortest_at_noon_and_longest_toward_horizon
    morning = SunShadow.state(time_at(0.08))
    noon = SunShadow.state(time_at(0.5))
    evening = SunShadow.state(time_at(0.92))

    assert_operator noon[:elevation], :>, morning[:elevation]
    assert_operator noon[:length], :<, morning[:length]
    assert_operator noon[:length], :<, evening[:length]
    assert_operator noon[:alpha], :>, morning[:alpha]
    assert_operator noon[:length], :<=, SunShadow::MAX_LENGTH
    assert_operator morning[:alpha], :>, 0.0
    assert_operator morning[:alpha], :<, 0.32 * SunShadow::OPACITY_SCALE
  end

  def test_shadows_are_sixty_percent_more_invisible
    noon = SunShadow.state(time_at(0.5))
    # Полдень: (0.10 + 0.22 * 1.0) * 0.4 = 0.128 против прежних 0.32.
    assert_in_delta 0.128, noon[:alpha], 1e-6
    assert_in_delta 0.4, SunShadow::OPACITY_SCALE, 1e-9
  end

  def test_shadows_change_gradually_and_continuously
    previous = nil
    101.times do |step|
      state = SunShadow.state(time_at(step / 101.0))
      refute_nil state
      if previous
        assert_operator (state[:shadow_dx] - previous[:shadow_dx]).abs, :<, 0.05
        assert_operator (state[:shadow_dy] - previous[:shadow_dy]).abs, :<, 0.05
        assert_operator (state[:length] - previous[:length]).abs, :<, 0.25
      end
      previous = state
    end
  end

  def test_mid_season_sun_heights
    assert_in_delta 60.0, SunShadow.max_elevation(month: 'Июль'), 1e-6
    assert_in_delta 45.0, SunShadow.max_elevation(month: 'Апрель'), 1e-6
    assert_in_delta 45.0, SunShadow.max_elevation(month: 'Октябрь'), 1e-6
    assert_in_delta 30.0, SunShadow.max_elevation(month: 'Январь'), 1e-6
  end

  def test_symmetric_month_sun_heights
    %w[Май Сентябрь].each { |m| assert_in_delta 52.5, SunShadow.max_elevation(month: m), 1e-6 }
    %w[Март Ноябрь].each { |m| assert_in_delta 37.5, SunShadow.max_elevation(month: m), 1e-6 }
    assert_in_delta SunShadow.max_elevation(month: 'Июнь'), SunShadow.max_elevation(month: 'Август'), 1e-6
    assert_in_delta SunShadow.max_elevation(month: 'Декабрь'), SunShadow.max_elevation(month: 'Февраль'), 1e-6
    assert_in_delta SunShadow.max_elevation(month: 'Май'), SunShadow.max_elevation(month: 'Сентябрь'), 1e-6
    assert_in_delta SunShadow.max_elevation(month: 'Март'), SunShadow.max_elevation(month: 'Ноябрь'), 1e-6
  end

  def test_sun_height_is_continuous_over_the_year_with_july_peak
    peak = 4.5 / 12
    assert_in_delta 60.0, SunShadow.max_elevation(year_fraction: peak), 1e-6
    assert_in_delta 30.0, SunShadow.max_elevation(year_fraction: peak + 0.5), 1e-6
    assert_in_delta 45.0, SunShadow.max_elevation(year_fraction: peak + 0.25), 1e-6
    [0.02, 0.05, 0.1, 0.2].each do |delta|
      assert_in_delta SunShadow.max_elevation(year_fraction: peak + delta),
                      SunShadow.max_elevation(year_fraction: peak - delta), 1e-6
    end
    previous = nil
    (0..120).each do |step|
      value = SunShadow.max_elevation(year_fraction: step / 120.0)
      assert_operator (value - previous).abs, :<, 2.0 if previous
      previous = value
    end
  end

  def test_seasonal_shadow_length_follows_sun_height
    noon = SunShadow.state(time_at(0.5))
    assert_in_delta noon[:max_elevation], noon[:sun_height], 1e-6
    winter = SunShadow.state(time_at(0.5, extra: { month: 'Январь' }))
    summer = SunShadow.state(time_at(0.5, extra: { month: 'Июль' }))
    assert_in_delta 60.0, summer[:max_elevation], 1e-6
    assert_in_delta 30.0, winter[:max_elevation], 1e-6
    assert_operator winter[:length], :>, summer[:length]

    morning_winter = SunShadow.state(time_at(0.15, extra: { month: 'Январь' }))
    assert_operator morning_winter[:length], :>, winter[:length]
  end

  def test_shadow_size_grows_toward_horizon_and_vanishes_at_night
    menu = WorldsMenu.allocate
    menu.instance_variable_set(:@gpu_uvs, { '__disk' => [0.0, 0.0, 0.0, 0.0] })
    dawn = shadow_instance(menu, 0.07)
    noon = shadow_instance(menu, 0.5)
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS, dawn.length
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS, noon.length
    _, _, dawn_w, _dawn_h = dawn.first(4)
    _, _, noon_w, _noon_h = noon.first(4)
    assert_operator dawn_w, :>, noon_w * 1.3, 'у горизонта тень шире и длиннее'

    x, y, width, height, _u0, _v0, _u1, _v1, red, green, blue, alpha, rotation = noon.first(13)
    assert_operator alpha, :>, 0.0
    assert_operator alpha, :<=, 0.128 + 1e-6
    assert_operator red, :<, 0.1
    assert_operator green, :<, 0.1
    assert_operator blue, :<, 0.15
    refute_equal 0.0, rotation
    assert_operator height, :<, width, 'тень плоская (эллипс)'
    # Тень близко к объекту: смещение меньше четверти высоты спрайта в полдень.
    offset = Math.hypot((x + width / 2.0) - (100.0 + 20.0), (y + height / 2.0) - (100.0 + 60.0 * 0.86))
    assert_operator offset, :<, 60.0 * 0.25

    menu.instance_variable_set(:@shadow_footprints, [])
    night_sun = SunShadow.state(season: 'Лето', day_fraction: 0.9, part_weights: WEIGHTS)
    assert_nil night_sun
    night_list = []
    menu.send(:draw_sprite_shadow, true, night_list, 100.0, 100.0, 40.0, 60.0, night_sun)
    assert_empty night_list
  end

  def test_overlapping_shadows_are_skipped
    menu = WorldsMenu.allocate
    menu.instance_variable_set(:@gpu_uvs, { '__disk' => [0.0, 0.0, 0.0, 0.0] })
    menu.instance_variable_set(:@shadow_footprints, [])
    sun = SunShadow.state(time_at(0.5))
    list = []
    assert menu.send(:draw_sprite_shadow, true, list, 100.0, 100.0, 40.0, 60.0, sun)
    # Второй объект почти в той же точке — его тень пересекается с первой и пропускается.
    refute menu.send(:draw_sprite_shadow, true, list, 104.0, 102.0, 40.0, 60.0, sun)
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS, list.length
    # Далёкий объект получает собственную тень.
    assert menu.send(:draw_sprite_shadow, true, list, 500.0, 100.0, 40.0, 60.0, sun)
    assert_equal WorldsMenu::GPU_INSTANCE_FLOATS * 2, list.length
  end

  def test_cairo_ellipse_draws_on_offscreen_surface
    skip 'Cairo renderer is Linux-specific' unless RUBY_PLATFORM.include?('linux')

    drawn = false
    CairoDraw.with_offscreen_surface(64, 48) do |ui_context|
      CairoDraw.ellipse(ui_context, 32.0, 24.0, 12.0, 5.0, 0.4, { r: 8, g: 12, b: 22, a: 0.3 })
      drawn = true
    end
    assert drawn
  end
end
