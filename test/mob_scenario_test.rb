# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/mob_scenario'

class MobScenarioTest < Minitest::Test
  class Harness
    include MobScenario
  end

  def test_diagonal_animation_interpolates_both_axes
    scenario = Harness.new
    before = { 'entities' => [{ 'kind' => 'animal', 'id' => 1, 'x' => 1, 'y' => 2 }] }
    after = { 'entities' => [{ 'kind' => 'animal', 'id' => 1, 'x' => 2, 'y' => 3 }] }
    scenario.record_mob_movements(before, after, 10.0)
    position = scenario.mob_visual_position(after.fetch('entities').first, 10.4)
    assert_in_delta 1.5, position[0], 0.0001
    assert_in_delta 2.5, position[1], 0.0001
  end

  def test_mob_motion_interpolates_by_stable_id_and_ignores_spawn_and_teleports
    scenario = Harness.new
    before = { 'entities' => [{ 'kind' => 'animal', 'id' => 7, 'x' => 1, 'y' => 2 },
                              { 'kind' => 'animal', 'id' => 8, 'x' => 3, 'y' => 4 }] }
    after = { 'entities' => [{ 'kind' => 'animal', 'id' => 7, 'x' => 2, 'y' => 2 },
                             { 'kind' => 'animal', 'id' => 8, 'x' => 9, 'y' => 4 },
                             { 'kind' => 'animal', 'id' => 9, 'x' => 5, 'y' => 4 }] }
    scenario.record_mob_movements(before, after, 10.0)
    animal = after.fetch('entities')[0]
    assert_equal [1.0, 2.0], scenario.mob_visual_position(animal, 10.0)
    assert_in_delta 1.5, scenario.mob_visual_position(animal, 10.4)[0], 0.0001
    assert_equal [2.0, 2.0], scenario.mob_visual_position(animal, 10.8)
    assert_equal [9, 4], scenario.mob_visual_position(after.fetch('entities')[1], 10.0)
    assert_equal [5, 4], scenario.mob_visual_position(after.fetch('entities')[2], 10.0)
  end

  def test_pause_resume_and_next_step_preserve_visual_continuity
    scenario = Harness.new
    animal = ->(x, y) { { 'kind' => 'animal', 'id' => 3, 'x' => x, 'y' => y } }
    state = ->(entity) { { 'entities' => [entity] } }
    first, second, third = animal.call(0, 0), animal.call(1, 0), animal.call(1, 1)
    scenario.record_mob_movements(state.call(first), state.call(second), 10.0)
    scenario.pause_mob_animation(10.2)
    assert_in_delta 0.25, scenario.mob_visual_position(second, 50.0)[0], 0.0001
    scenario.resume_mob_animation(20.0)
    assert_in_delta 0.25, scenario.mob_visual_position(second, 20.0)[0], 0.0001
    scenario.record_mob_movements(state.call(second), state.call(third), 20.1)
    assert_in_delta 0.375, scenario.mob_visual_position(third, 20.1)[0], 0.0001
    assert_in_delta 0.6875, scenario.mob_visual_position(third, 20.5)[0], 0.0001
    assert_in_delta 0.5, scenario.mob_visual_position(third, 20.5)[1], 0.0001
    assert_equal [100, 100], scenario.mob_visual_position(animal.call(100, 100), 20.5)
  end

  def test_sprite_frames_follow_movement_direction_grazing_and_damage
    scenario = Harness.new
    before = { 'entities' => [{ 'kind' => 'animal', 'id' => 1, 'x' => 1, 'y' => 0 }] }
    animal = { 'kind' => 'animal', 'id' => 1, 'x' => 0, 'y' => 0 }
    scenario.record_mob_movements(before, { 'entities' => [animal] }, 10.0)
    assert_equal 'animal_left_walk1', scenario.mob_sprite(animal, 10.01)
    assert_equal 'animal_left_walk2', scenario.mob_sprite(animal, 10.2)
    assert_equal 'animal_left_idle', scenario.mob_sprite(animal, 11.0)
    animal['grazing'] = true
    refute_equal scenario.mob_sprite(animal, 12.01), scenario.mob_sprite(animal, 12.31)
    scenario.instance_variable_set(:@mob_hurt_until, { 1 => 13.0 })
    assert_equal 'animal_left_hurt', scenario.mob_sprite(animal, 12.5)
  end

  def test_hostile_movement_attack_damage_and_death_animations
    scenario = Harness.new
    previous = { 'x' => 0, 'y' => 0, 'health' => 100, 'entities' => [],
                 'hostiles' => [{ 'kind' => 'vampire', 'id' => 1, 'x' => 2, 'y' => 0, 'health' => 9 }] }
    mob = { 'kind' => 'vampire', 'id' => 1, 'x' => 1, 'y' => 0, 'health' => 9 }
    after = previous.merge('hostiles' => [mob])
    scenario.record_mob_movements(previous, after, 10.0)
    assert_equal 'vampire_left_walk1', scenario.mob_sprite(mob, 10.01)
    assert_equal 'vampire_left_walk2', scenario.mob_sprite(mob, 10.2)
    scenario.record_hostile_attacks(after, after, 11.0)
    assert_equal 'vampire_left_attack', scenario.mob_sprite(mob, 11.1)
    scenario.record_mob_hit(mob, mob.merge('health' => 8), 11.2)
    assert_equal 'vampire_left_hurt', scenario.mob_sprite(mob, 11.21)
    scenario.record_mob_hit(mob, nil, 12.0)
    death = scenario.instance_variable_get(:@mob_deaths).first
    assert_equal 'vampire_left_death', death[:sprite]
    scenario.pause_mob_animation(12.1)
    scenario.resume_mob_animation(20.0)
    scenario.update_mob_animation(20.2)
    assert_equal 1, scenario.instance_variable_get(:@mob_deaths).length
    scenario.update_mob_animation(20.5)
    assert_empty scenario.instance_variable_get(:@mob_deaths)
  end

  def test_hostile_and_animal_ids_do_not_share_animation_state
    scenario = Harness.new
    animal = { 'kind' => 'animal', 'id' => 1, 'x' => 0, 'y' => 0 }
    zombie = { 'kind' => 'zombie', 'id' => 1, 'x' => 3, 'y' => 0, 'health' => 3 }
    scenario.record_mob_hit(zombie, zombie.merge('health' => 2), 1.0)
    assert_equal 'zombie_right_hurt', scenario.mob_sprite(zombie, 1.1)
    assert_equal 'animal_right_idle', scenario.mob_sprite(animal, 1.1)
  end

  # Раньше левые кадры врагов получались перевёрнутыми вверх ногами:
  # ChunkyPNG#flip_horizontally отражает по горизонтальной оси (меняет строки).
  def test_hostile_left_frames_are_horizontal_mirrors_and_never_upside_down
    require 'chunky_png'
    directory = File.expand_path('../assets/sprites', __dir__)
    %w[zombie skeleton spider vampire].each do |kind|
      %w[idle walk1 walk2 attack hurt death].each do |pose|
        right = ChunkyPNG::Image.from_file(File.join(directory, "#{kind}_right_#{pose}.png"))
        left = ChunkyPNG::Image.from_file(File.join(directory, "#{kind}_left_#{pose}.png"))
        assert_equal right.flip_vertically.pixels, left.pixels,
                     "#{kind}_left_#{pose} должен быть зеркалом #{kind}_right_#{pose}"
        refute_equal right.flip_horizontally.pixels, left.pixels,
                     "#{kind}_left_#{pose} не должен быть перевёрнут вверх ногами"
      end
    end
  end
end
