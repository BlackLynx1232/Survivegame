# frozen_string_literal: true

module GameMotion
  MOVE_DURATION = 0.20
  RUN_DURATION = 0.12
  MOVEMENT_ACTIONS = %w[up down left right].freeze

  def movement_key_down(key, action)
    return if @sleep
    @held_movement ||= {}
    return if @held_movement.key?(key)

    @held_movement[key] = action
    start_movement(action) unless @movement_animation
  end

  def handle_key_up(event)
    return false if @sleep
    update_run_modifier(event)
    key = event[:ext_key]&.to_s
    key = event[:key].to_s.downcase if key.nil? || key.empty?
    ui_key = @inventory_key_held == key
    @inventory_key_held = nil if ui_key
    @zoom_key_held = false if key == 'z'
    !!@held_movement&.delete(key) || ui_key
  end

  def update_animation(now = Process.clock_gettime(Process::CLOCK_MONOTONIC))
    return unless @screen == :game && !@game_overlay

    if @movement_animation
      if now - @movement_animation.fetch(:started_at) >= @movement_animation.fetch(:duration)
        @movement_animation = nil
        start_movement(current_movement, now) if @held_movement && !@held_movement.empty?
      end
      @canvas&.queue_redraw_all
    elsif @held_movement && !@held_movement.empty? && now >= (@next_movement_at || 0)
      start_movement(current_movement, now)
      @canvas&.queue_redraw_all if @movement_animation
    end
  end

  def visual_position(state, now = Process.clock_gettime(Process::CLOCK_MONOTONIC))
    return [state.fetch('x').to_f, state.fetch('y').to_f] unless @movement_animation

    animation = @movement_animation
    progress = ((now - animation.fetch(:started_at)) / animation.fetch(:duration)).clamp(0.0, 1.0)
    [
      animation.fetch(:from_x) + (animation.fetch(:to_x) - animation.fetch(:from_x)) * progress,
      animation.fetch(:from_y) + (animation.fetch(:to_y) - animation.fetch(:from_y)) * progress
    ]
  end

  private

  def update_run_modifier(event)
    if event[:modifier] == :alt
      @running = !event[:up]
    elsif event.key?(:modifiers)
      @running = event[:modifiers].include?(:alt)
    end
  end

  def current_movement
    actions = @held_movement.values.reverse
    horizontal = actions.find { |action| %w[left right].include?(action) }
    vertical = actions.find { |action| %w[up down].include?(action) }
    [vertical, horizontal].compact.join('_').then { |value| value.empty? ? nil : value }
  end

  def start_movement(action, now = Process.clock_gettime(Process::CLOCK_MONOTONIC))
    return unless action

    before = @game_session.state
    x, y = before.fetch('x'), before.fetch('y')
    @player_facing = if action.include?('left')
                       'left'
                     elsif action.include?('right')
                       'right'
                     elsif action.include?('up')
                       'up'
                     else
                       'down'
                     end
    perform_game_action(action)
    after = @game_session.state
    return if @game_overlay
    duration = (@running ? RUN_DURATION : MOVE_DURATION) * (action.include?('_') ? Math.sqrt(2) : 1)
    if @game_session.respond_to?(:clock) && before.key?('world_seconds')
      climate = Climate.at(@game_session.clock.at(before.fetch('world_seconds')), before.fetch('seed'))
      if !before['in_boat'] && climate.fetch(:ice) >= 0.65 && [before, after].any? do |state|
           state.fetch('water', []).any? { |wx, wy, _| wx == state['x'] && wy == state['y'] }
         end
        duration *= 1.8
      end
    end
    @next_movement_at = now + duration
    return if x == after.fetch('x') && y == after.fetch('y')

    @walk_step = !@walk_step
    @movement_animation = { from_x: x, from_y: y, to_x: after.fetch('x'),
                            to_y: after.fetch('y'), started_at: now, duration: duration }
  end

  public

  def player_sprite(now = Process.clock_gettime(Process::CLOCK_MONOTONIC))
    return 'player_dead' if @game_session.state.fetch('health', 1).zero?

    direction = @player_facing || 'down'
    pose = if @player_hurt_until && now < @player_hurt_until
             'hurt'
           elsif @eating && ((now - @eating[:started_at]) / 0.2).floor.odd?
             'idle'
           elsif @eating || (@player_action_at && now - @player_action_at < 0.24)
             'action'
           elsif @movement_animation &&
                 now - @movement_animation[:started_at] < @movement_animation[:duration]
             @walk_step ? 'walk1' : 'walk2'
           else
             'idle'
           end
    "player_#{direction}_#{pose}"
  end

  private

  def stop_movement
    @held_movement&.clear
    @movement_animation = nil
    @next_movement_at = nil
    @running = false
  end
end
