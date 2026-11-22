# frozen_string_literal: true

# Imports the capacities of a PI from the customer's simplified sheet (PB-508): a
# header row "Redmine User", "Capa IT 1", "Capa IT 2", … and one row per person
# with net capacities in days. The import computes nothing: the values are
# already net of part-time work, vacation, public holidays and maintenance
# (PB-501). Before anything is saved, #preview shows what each column maps to,
# what would change and what cannot be imported; #save then writes all
# importable values at once. It never changes an issue (PB-902).
class PiBoardCapacityImport
  include Redmine::I18n

  USER_HEADER = 'redmine user'
  ITERATION_HEADER = /\Acapa\s*it\s*(\d+)\z/i
  DAYS = /\A\d+(?:[.,]\d+)?\z/
  HEADER_ROWS = 10 # the header row is looked for in the first rows

  Change = Data.define(:user, :iteration, :old, :new)
  Problem = Data.define(:row, :text)

  attr_reader :columns, :changes, :problems

  # rows: from PiBoardSpreadsheet. overwrite: false only fills empty capacities.
  def initialize(capacities, rows, overwrite: false)
    @capacities = capacities
    @context = capacities.context
    @overwrite = overwrite
    @columns = {}  # iteration number => the iteration of the PI, or nil
    @changes = []
    @problems = []
    read(rows)
  end

  # The header was found: the sheet has the expected layout.
  def layout? = !@user_column.nil?

  # Saves every change at once, as PiBoardCapacities#update does for the table.
  # Returns the number of capacities saved.
  def save
    values = changes.each_with_object({}) do |change, by_user|
      (by_user[change.user.id.to_s] ||= {})[change.iteration.id.to_s] = format('%g', change.new)
    end
    errors = @capacities.update(values)
    raise ActiveRecord::RecordInvalid if errors.any?

    changes.size
  end

  private

  def read(rows)
    header_index = rows.first(HEADER_ROWS).index { |row| row.any? { |cell| cell.strip.downcase == USER_HEADER } }
    return unless header_index

    map_columns(rows[header_index])
    rows.drop(header_index + 1).each_with_index do |row, index|
      read_row(row, header_index + index + 2)
    end
  end

  # The "Capa IT n" columns; n is the n-th iteration of the PI in date order.
  # Columns without such an iteration (e.g. "Capa IT 6" in a PI of five) are ignored.
  def map_columns(header)
    iterations = @capacities.pi.iterations.sort_by { |iteration| [iteration.end_date || Date::Infinity.new, iteration.number] }
    @iteration_columns = {}
    header.each_with_index do |cell, index|
      @user_column = index if cell.strip.downcase == USER_HEADER
      number = cell.strip[ITERATION_HEADER, 1]&.to_i
      next unless number

      @columns[number] = iterations[number - 1]
      @iteration_columns[index] = iterations[number - 1] if iterations[number - 1]
    end
  end

  def read_row(row, line)
    name = row[@user_column].to_s.strip
    values = @iteration_columns.map { |index, iteration| [iteration, row[index].to_s.strip] }
    return if name.empty? && values.all? { |_, value| value.empty? }

    user, problem = person(name)
    return problems << Problem.new(row: line, text: problem) if problem

    values.each { |iteration, value| read_value(user, iteration, value, line) }
  end

  # The person by login or, if exactly one person of the board has it, by name.
  def person(name)
    people = @context.people
    user = people.find { |candidate| candidate.login.casecmp?(name) }
    named = people.select { |candidate| candidate.name.casecmp?(name) }
    user ||= named.first if named.one?
    return [nil, l(:text_pi_board_import_person_unknown, name: name)] if user.nil? && named.empty?
    return [nil, l(:text_pi_board_import_person_ambiguous, name: name)] unless user
    return [nil, l(:text_pi_board_import_person_without_team, name: user.name)] if @context.person_lanes? && @context.team_of(user).nil?

    [user, nil]
  end

  # An empty cell has no value and never clears a capacity; 0 is a value.
  def read_value(user, iteration, value, line)
    return if value.empty?
    unless value.match?(DAYS)
      return problems << Problem.new(row: line, text: l(:text_pi_board_import_value_invalid, name: user.name,
                                                                                            iteration: iteration.name, value: value))
    end

    days = value.tr(',', '.').to_f.round(2)
    old = @capacities.of(user, iteration)
    return if old == days || (old && !@overwrite)

    changes << Change.new(user: user, iteration: iteration, old: old, new: days)
  end
end
