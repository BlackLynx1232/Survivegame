# frozen_string_literal: true

require_relative 'mob_navigation'

# Обучение модели избегания огня для враждебных мобов (Python) и передача
# готовых весов в C-политику движка (SurviveEngine.set_fire_model).
module FireAvoidance
  SCRIPT = File.expand_path('../rust_engine/native/train_fire_avoidance.py', __dir__)

  @default_worker = MobNavigation::Worker.new(
    script: SCRIPT, cache_name: 'fire_avoidance', label: 'Fire avoidance',
    model_sink: ->(model) { SurviveEngine.set_fire_model(model) }
  )

  def self.start
    @default_worker.start
  end

  def self.shutdown
    @default_worker.shutdown
  end
end

at_exit { FireAvoidance.shutdown }
