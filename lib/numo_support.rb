# frozen_string_literal: true

# Numo::NArray — ускорение численных расчётов на Ruby-стороне (слой снега и
# следы). Гем подключён в Gemfile и загружается сразу при старте игры; если
# нативной части гема нет (например, на неподдерживаемой платформе), игра
# продолжает работать на обычном Ruby-пути.
begin
  require 'numo/narray'
rescue LoadError
  nil
end

module NumoSupport
  AVAILABLE = defined?(Numo::NArray) ? true : false

  module_function

  def enabled?
    return false if ENV['SURVIVE_NO_NUMO'] == '1'

    AVAILABLE
  end
end
