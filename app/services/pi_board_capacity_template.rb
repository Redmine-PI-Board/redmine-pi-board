# frozen_string_literal: true

require 'csv'

# The capacity table of a PI as a CSV file in the layout of the import (PB-508):
# "Redmine User", "Capa IT 1", … with one row per person of the board, by login.
# Downloaded, filled in a spreadsheet and imported again, it is the template.
class PiBoardCapacityTemplate
  def initialize(capacities)
    @capacities = capacities
  end

  def to_csv
    iterations = @capacities.pi.iterations.sort_by { |iteration| [iteration.end_date || Date::Infinity.new, iteration.number] }
    CSV.generate do |csv|
      csv << ['Redmine User', *iterations.each_index.map { |i| "Capa IT #{i + 1}" }]
      @capacities.context.people.sort_by(&:login).each do |user|
        csv << [user.login, *iterations.map { |iteration| (days = @capacities.of(user, iteration)) && format('%g', days) }]
      end
    end
  end
end
