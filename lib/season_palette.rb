# frozen_string_literal: true

module SeasonPalette
  require_relative 'climate'
  module_function

  def for(time)
    climate = Climate.at(time)
    climate.values_at(:snow, :autumn, :drought, :buds)
  end
end
