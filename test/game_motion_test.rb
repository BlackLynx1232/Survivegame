# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/game_motion'
require_relative '../lib/climate'
require_relative '../lib/world_clock'

class GameMotionTest < Minitest::Test
  class MotionHarness
    include GameMotion

    attr_reader :game_session, :actions
    attr_accessor :blocked

    def initialize
      @screen = :game
      @game_session = Struct.new(:state).new({ 'x' => 0, 'y' => 0 })
      @actions = []
    end

    def perform_game_action(action)
      @actions << action
      return if blocked

      dx, dy = { 'up' => [0, -1], 'down' => [0, 1],
                 'left' => [-1, 0], 'right' => [1, 0],
                 'up_right' => [1, -1] }.fetch(action)
      @game_session.state['x'] += dx
      @game_session.state['y'] += dy
    end
  end

  def test_interpolates_and_repeats_until_key_is_released
    motion = MotionHarness.new
    motion.movement_key_down('d', 'right')
    start = motion.instance_variable_get(:@movement_animation).fetch(:started_at)
    state = motion.game_session.state
    assert_equal 1, state.fetch('x')
    assert_in_delta 0, motion.visual_position(state, start)[0], 0.0001
    assert_in_delta 0.5, motion.visual_position(state, start + 0.1)[0], 0.0001
    assert_in_delta 1, motion.visual_position(state, start + 0.2)[0], 0.0001
    motion.movement_key_down('d', 'right')
    assert_equal ['right'], motion.actions
    motion.update_animation(start + 0.21)
    assert_equal %w[right right], motion.actions
    assert motion.handle_key_up(key: 'd')
    motion.update_animation(start + 0.42)
    assert_equal 2, state.fetch('x')
    assert_equal [2.0, 0.0], motion.visual_position(state, start + 1)
  end

  def test_frozen_water_slows_walking_but_not_boating
    [false, true].each do |in_boat|
      motion = MotionHarness.new
      clock = WorldClock.new('season' => 'Зима', 'month' => 'Январь')
      state = { 'x' => 0, 'y' => 0, 'world_seconds' => clock.initial_seconds, 'seed' => 1,
                'water' => [[1, 0, 2]], 'in_boat' => in_boat }
      session = Struct.new(:state, :clock).new(state, clock)
      motion.instance_variable_set(:@game_session, session)
      motion.movement_key_down('d', 'right')
      expected = GameMotion::MOVE_DURATION * (in_boat ? 1 : 1.8)
      assert_in_delta expected, motion.instance_variable_get(:@movement_animation).fetch(:duration), 0.0001
    end
  end

  def test_perpendicular_keys_move_diagonally_and_releasing_restores_previous
    motion = MotionHarness.new
    motion.movement_key_down('d', 'right')
    start = motion.instance_variable_get(:@movement_animation).fetch(:started_at)
    motion.movement_key_down('w', 'up')
    motion.update_animation(start + 0.21)
    motion.handle_key_up(key: 'w')
    motion.update_animation(start + 0.51)
    assert_equal %w[right up_right right], motion.actions
  end

  def test_alt_sprints_and_release_restores_walk_speed
    motion = MotionHarness.new
    motion.send(:update_run_modifier, modifier: :alt, up: false)
    motion.movement_key_down('d', 'right')
    animation = motion.instance_variable_get(:@movement_animation)
    assert_in_delta GameMotion::RUN_DURATION, animation[:duration], 0.0001
    motion.handle_key_up(modifier: :alt, up: true, key: '')
    motion.update_animation(animation[:started_at] + GameMotion::RUN_DURATION + 0.001)
    assert_in_delta GameMotion::MOVE_DURATION, motion.instance_variable_get(:@movement_animation)[:duration], 0.0001
  end

  def test_blocked_movement_retries_at_bounded_rate
    motion = MotionHarness.new
    motion.blocked = true
    motion.movement_key_down('d', 'right')
    retry_at = motion.instance_variable_get(:@next_movement_at)
    20.times { |index| motion.update_animation(retry_at - 0.19 + index * 0.009) }
    assert_equal ['right'], motion.actions
    motion.update_animation(retry_at + 0.001)
    assert_equal %w[right right], motion.actions
    assert_equal [0, 0], motion.game_session.state.values_at('x', 'y')
  end

  def test_stop_clears_held_keys_and_overlay_blocks_updates
    motion = MotionHarness.new
    motion.movement_key_down('d', 'right')
    start = motion.instance_variable_get(:@movement_animation).fetch(:started_at)
    motion.instance_variable_set(:@game_overlay, :pause)
    motion.update_animation(start + 1)
    assert_equal ['right'], motion.actions
    motion.send(:stop_movement)
    motion.instance_variable_set(:@game_overlay, nil)
    motion.update_animation(start + 2)
    assert_equal ['right'], motion.actions
    assert_equal [1.0, 0.0], motion.visual_position(motion.game_session.state)
  end

  def test_player_frames_follow_walking_action_eating_damage_and_death
    motion = MotionHarness.new
    assert_equal 'player_down_idle', motion.player_sprite(0)
    motion.movement_key_down('d', 'right')
    start = motion.instance_variable_get(:@movement_animation).fetch(:started_at)
    assert_equal 'player_right_walk1', motion.player_sprite(start + 0.05)
    motion.update_animation(start + 0.21)
    assert_equal 'player_right_walk2', motion.player_sprite(start + 0.22)
    motion.instance_variable_set(:@player_action_at, start + 0.25)
    assert_equal 'player_right_action', motion.player_sprite(start + 0.26)
    motion.instance_variable_set(:@player_hurt_until, start + 1)
    assert_equal 'player_right_hurt', motion.player_sprite(start + 0.3)
    motion.instance_variable_set(:@player_hurt_until, nil)
    motion.instance_variable_set(:@eating, { started_at: start + 1 })
    assert_equal 'player_right_action', motion.player_sprite(start + 1.05)
    assert_equal 'player_right_idle', motion.player_sprite(start + 1.25)
    motion.game_session.state['health'] = 0
    assert_equal 'player_dead', motion.player_sprite(start + 1.3)
  end
end
