# frozen_string_literal: true

require_relative 'sound_player'

module MobScenario
  MOB_MOVE_DURATION = 0.8
  MOB_SOUND_KINDS = %w[animal cow zombie skeleton spider vampire].freeze
  MOB_SOUND_VOLUME = { 'walk' => 0.45, 'attack' => 0.75, 'hurt' => 0.85, 'death' => 0.85 }.freeze
  MOB_SOUND_DURATION = { 'walk' => 1.2, 'attack' => 1.5, 'hurt' => 0.9, 'death' => 2.0 }.freeze
  MOB_SOUND_COOLDOWN = { 'walk' => 8.0, 'attack' => 3.0, 'hurt' => 1.0, 'death' => 1.0 }.freeze
  MOB_SOUND_GLOBAL_COOLDOWN = 1.1
  MOB_SOUND_RANGE = 8

  def record_mob_movements(before, after, now)
    previous = (before.fetch('entities') + before.fetch('hostiles', []))
               .select { |entity| moving_mob?(entity) }.to_h { |entity| [mob_key(entity), entity] }
    @mob_movements ||= {}
    @mob_directions ||= {}
    active = {}
    (after.fetch('entities') + after.fetch('hostiles', [])).each do |entity|
      next unless moving_mob?(entity)

      key = mob_key(entity)
      active[key] = true
      old = previous[key]
      unless old && [(old['x'] - entity['x']).abs, (old['y'] - entity['y']).abs].max == 1
        @mob_movements.delete(key) unless old && old.values_at('x', 'y') == entity.values_at('x', 'y')
        next
      end

      from = mob_visual_position(old, now)
      dx = entity['x'] - old['x']
      @mob_directions[key] = dx.negative? ? 'left' : 'right' unless dx.zero?
      @mob_movements[key] = { from: from, to: entity.values_at('x', 'y'), started_at: now }
      play_mob_sound(sound_kind(entity), 'walk', now, entity: entity, state: after)
    end
    @mob_movements.delete_if { |id, _| !active[id] }
    @mob_directions.delete_if { |id, _| !active[id] }
  end

  def moving_mob?(entity)
    entity['id'] && %w[animal zombie skeleton spider vampire].include?(entity['kind'])
  end

  def mob_key(entity)
    entity['kind'] == 'animal' ? entity['id'] : [entity['kind'], entity['id']]
  end

  def mob_visual_position(entity, now = Process.clock_gettime(Process::CLOCK_MONOTONIC))
    movement = @mob_movements && @mob_movements[mob_key(entity)]
    return [entity.fetch('x'), entity.fetch('y')] unless movement && movement[:to] == entity.values_at('x', 'y')

    now = @mob_paused_at if @mob_paused_at
    progress = ((now - movement.fetch(:started_at)) / MOB_MOVE_DURATION).clamp(0.0, 1.0)
    old_x, old_y = movement.fetch(:from)
    target_x, target_y = movement.fetch(:to)
    [old_x + (target_x - old_x) * progress,
     old_y + (target_y - old_y) * progress]
  end

  def mob_sprite(entity, now = Process.clock_gettime(Process::CLOCK_MONOTONIC))
    now = @mob_paused_at if @mob_paused_at
    key = mob_key(entity)
    kind = entity.fetch('kind')
    direction = @mob_directions&.fetch(key, nil) || 'right'
    movement = @mob_movements && @mob_movements[key]
    movement = nil if movement && movement[:to] != entity.values_at('x', 'y')
    pose = if @mob_hurt_until && now < @mob_hurt_until.fetch(key, 0)
             'hurt'
           elsif kind != 'animal' && @mob_attack_until && now < @mob_attack_until.fetch(key, 0)
             'attack'
           elsif movement && now - movement[:started_at] < MOB_MOVE_DURATION
             ((now - movement[:started_at]) / 0.16).floor.even? ? 'walk1' : 'walk2'
           elsif entity['grazing']
             (now / 0.3).floor.even? ? 'graze1' : 'graze2'
           else
             'idle'
           end
    prefix = if entity['cow']
               'cow'
             elsif kind == 'animal' && entity['sheared']
               'animal_sheared'
             else
               kind
             end
    "#{prefix}_#{direction}_#{pose}"
  end

  # Корова ведёт себя как овца (kind 'animal'), но выглядит и звучит по-своему.
  def sound_kind(entity)
    entity['cow'] ? 'cow' : entity['kind']
  end

  def record_hostile_attacks(before, after, now)
    active = after.fetch('hostiles', []).to_h { |mob| [mob_key(mob), mob] }
    before.fetch('hostiles', []).each do |mob|
      key = mob_key(mob)
      next unless active[key] && before.fetch('health').positive?
      next unless (mob['x'] - before.fetch('x')).abs + (mob['y'] - before.fetch('y')).abs == 1
      next unless active[key].values_at('x', 'y') == mob.values_at('x', 'y')

      (@mob_attack_until ||= {})[key] = now + 0.35
      dx = before.fetch('x') - mob.fetch('x')
      (@mob_directions ||= {})[key] = dx.negative? ? 'left' : 'right' unless dx.zero?
      play_mob_sound(mob['kind'], 'attack', now, entity: mob, state: before)
    end
  end

  def record_mob_hit(entity, current, now)
    return unless moving_mob?(entity)

    key = mob_key(entity)
    if current && current.fetch('health', 3) < entity.fetch('health', 3)
      (@mob_hurt_until ||= {})[key] = now + 0.3
      play_mob_sound(sound_kind(entity), 'hurt', now, entity: entity)
    elsif !current
      play_mob_sound(sound_kind(entity), 'death', now, entity: entity)
      if entity['kind'] != 'animal'
        x, y = mob_visual_position(entity, now)
        direction = @mob_directions&.fetch(key, nil) || 'right'
        (@mob_deaths ||= []) << { x: x, y: y, sprite: "#{entity['kind']}_#{direction}_death", until: now + 0.4 }
      end
    end
  end

  def play_mob_sound(kind, action, now, entity: nil, state: nil)
    return unless @screen == :game
    return unless MOB_SOUND_KINDS.include?(kind)
    return unless mob_audible?(entity, state)

    @mob_sound_at ||= {}
    key = [kind, action]
    cooldown = MOB_SOUND_COOLDOWN.fetch(action, 3.0)
    last = @mob_sound_at[key]
    return if last && now - last < cooldown
    return if action == 'walk' && @last_mob_sound_at && now - @last_mob_sound_at < MOB_SOUND_GLOBAL_COOLDOWN

    @mob_sound_at[key] = now
    @last_mob_sound_at = now
    SoundPlayer.play("mob_#{kind}_#{action}",
                     volume: MOB_SOUND_VOLUME.fetch(action, 0.7),
                     duration: MOB_SOUND_DURATION.fetch(action, 1.0))
  rescue StandardError
    nil
  end

  def mob_audible?(entity, state)
    return true unless entity && state

    px = state['x']
    py = state['y']
    ex = entity['x']
    ey = entity['y']
    return true unless px && py && ex && ey

    (ex - px).abs + (ey - py).abs <= MOB_SOUND_RANGE
  end

  def pause_mob_animation(now)
    @mob_paused_at ||= now
  end

  def resume_mob_animation(now)
    return unless @mob_paused_at

    elapsed = [now - @mob_paused_at, 0].max
    @mob_movements&.each_value { |movement| movement[:started_at] += elapsed }
    @mob_hurt_until&.transform_values! { |time| time + elapsed }
    @mob_attack_until&.transform_values! { |time| time + elapsed }
    @mob_deaths&.each { |death| death[:until] += elapsed }
    @mob_paused_at = nil
  end

  def update_mob_animation(now)
    return if @mob_paused_at

    active = [@mob_hurt_until, @mob_attack_until, @mob_deaths, @mob_movements].any? { |entries| entries && !entries.empty? }
    return unless active

    @mob_hurt_until&.delete_if { |_, deadline| now >= deadline }
    @mob_attack_until&.delete_if { |_, deadline| now >= deadline }
    @mob_deaths&.delete_if { |death| now >= death[:until] }
    @mob_movements&.delete_if { |_, movement| now - movement.fetch(:started_at) >= MOB_MOVE_DURATION }
    @canvas&.queue_redraw_all
  end
end
