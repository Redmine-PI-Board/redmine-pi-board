# frozen_string_literal: true

# Imports the capacities of a PI from a simple spreadsheet: a
# header row "Redmine User", "Capa IT 1", "Capa IT 2", … and one row per person
# with net capacities in days. The import computes nothing: the values are
# already net of part-time work, vacation, public holidays and maintenance.
# Before anything is saved, the preview shows what each column maps to,
# what would change and every warning; #save then writes what it can. The import
# is best effort: whatever cannot be imported becomes a warning, never an error
# that stops the rest. It never changes an issue.
class PiBoardCapacityImport
  include Redmine::I18n

  USER_HEADER = 'redmine user'
  ITERATION_HEADER = /\Acapa\s*it\s*(\d+)\z/i
  HEADER_ROWS = 10 # the header row is looked for in the first rows
  # The kinds of warnings, in the order the page lists them.
  KINDS = [:format, :unknown, :invalid, :skipped, :missing].freeze

  Change = Data.define(:row, :user, :iteration, :old, :new)
  # row: the row of the file, or nil for a warning about the whole file.
  Warning = Data.define(:kind, :row, :text)

  attr_reader :columns, :changes, :saved, :unchanged

  # rows: from PiBoardSpreadsheet. overwrite: false only fills empty capacities.
  # file_problem: why the file could not be read at all; nothing is imported then.
  def initialize(capacities, rows, overwrite: false, file_problem: nil)
    @capacities = capacities
    @context = capacities.context
    @overwrite = overwrite
    @columns = {}  # iteration number => the iteration of the PI, or nil
    @changes = []
    @saved = []
    @warnings = []
    @rows_of = {}  # person => the row they were read from
    @kept = {}     # person => the iterations whose capacity is set and not overwritten
    @unchanged = []
    file_problem ? add_warning(:format, nil, file_problem) : read(rows)
  end

  def warnings
    @warnings.sort_by { |warning| [KINDS.index(warning.kind), warning.row || 0] }
  end

  # Saves each change on its own, so a value Redmine refuses leaves the others
  # saved and becomes a warning. Returns the changes saved.
  def save
    @saved = changes.select do |change|
      error = @capacities.set(change.user, change.iteration, change.new)
      add_warning(:invalid, change.row, error) if error
      error.nil?
    end
  end

  private

  def add_warning(kind, row, text)
    @warnings << Warning.new(kind: kind, row: row, text: text)
  end

  def read(rows)
    header_index = rows.first(HEADER_ROWS).index { |row| row.any? { |cell| cell.strip.downcase == USER_HEADER } }
    return add_warning(:format, nil, l(:text_pi_board_import_no_header)) unless header_index

    map_columns(rows[header_index])
    return add_warning(:format, nil, l(:text_pi_board_import_no_iteration_columns)) if @columns.empty?

    rows.drop(header_index + 1).each_with_index do |row, index|
      read_row(row, header_index + index + 2)
    end
    warn_kept
    warn_missing
  end

  # The "Capa IT n" columns; n is the n-th iteration of the PI in date order.
  # Columns without such an iteration (e.g. "Capa IT 0", or "Capa IT 6" in a PI of
  # five) are ignored, and of two columns with the same number the first is read.
  def map_columns(header)
    iterations = @capacities.iterations_by_date
    @iteration_columns = {}
    header.each_with_index do |cell, index|
      @user_column ||= index if cell.strip.downcase == USER_HEADER
      number = cell.strip[ITERATION_HEADER, 1]&.to_i
      next unless number

      if @columns.key?(number)
        add_warning(:format, nil, l(:text_pi_board_import_column_twice, column: cell.strip))
        next
      end
      iteration = iterations[number - 1] if number.positive?
      @columns[number] = iteration
      @iteration_columns[index] = iteration if iteration
    end
  end

  def read_row(row, line)
    name = row[@user_column].to_s.strip
    values = @iteration_columns.map { |index, iteration| [iteration, row[index].to_s.strip] }
    return if name.empty? && no_values?(values)

    user = person(name, line)
    return unless user

    if @rows_of.key?(user)
      return add_warning(:skipped, line, l(:text_pi_board_import_person_twice, name: user.name, row: @rows_of[user]))
    end

    @rows_of[user] = line
    return add_warning(:skipped, line, l(teamless_text, name: user.name)) if @context.known_teamless?(user)
    return add_warning(:skipped, line, l(:text_pi_board_import_person_no_values, name: user.name)) if no_values?(values)

    read_values(user, values, line)
  end

  # values: [iteration, cell] of a row.
  def no_values?(values) = values.all? { |_, value| value.empty? }

  # Reads a person's values; a person whose values are all the same as before is unchanged.
  def read_values(user, values, line)
    results = values.map { |iteration, value| read_value(user, iteration, value, line) } - [:empty]
    @unchanged << user if results.all?(:same)
  end

  # People of the board without a team have no row in the people view, so they get no capacity there. Whoever may not
  # see the teams of people is not told why.
  def teamless_text
    @context.person_lanes? ? :text_pi_board_import_person_without_team : :text_pi_board_import_person_refused
  end

  # The person by login or, if exactly one person of the board has it, by name;
  # nil with a warning if there is no such person.
  def person(name, line)
    if name.empty?
      add_warning(:unknown, line, l(:text_pi_board_import_person_missing))
      return
    end

    people = @context.people
    user = people.find { |candidate| candidate.login.casecmp?(name) }
    named = people.select { |candidate| candidate.name.casecmp?(name) }
    return user || named.first if user || named.one?

    if named.any?
      add_warning(:skipped, line, l(:text_pi_board_import_person_ambiguous, name: name))
    elsif User.find_by_login(name)
      add_warning(:unknown, line, l(:text_pi_board_import_person_not_on_board, name: name))
    else
      add_warning(:unknown, line, l(:text_pi_board_import_person_unknown, name: name))
    end
    nil
  end

  # What became of a value: :empty, :invalid, :same, :kept or :change. An empty cell
  # has no value and never clears a capacity; 0 is a value.
  def read_value(user, iteration, value, line)
    return :empty if value.empty?

    days = PiBoardDays.parse(value)&.round(2)
    unless days
      add_warning(:invalid, line, l(:text_pi_board_import_value_invalid, name: user.name, iteration: iteration.name, value: value))
      return :invalid
    end

    old = @capacities.of(user, iteration)
    return :same if old == days

    if old && !@overwrite
      (@kept[user] ||= []) << iteration
      return :kept
    end
    changes << Change.new(row: line, user: user, iteration: iteration, old: old, new: days)
    :change
  end

  # Values already set are kept unless "Also overwrite set capacities" was chosen: one warning per person.
  def warn_kept
    @kept.each do |user, iterations|
      add_warning(:skipped, @rows_of[user], l(:text_pi_board_import_values_kept, name: user.name,
                                                                          iterations: iterations.map(&:name).join(', ')))
    end
  end

  # The people of the board the file has no row for, in one warning; those without a team only for whoever may not see
  # that they have none.
  def warn_missing
    missing = @context.people.select { |user| !@context.person_lanes? || @context.team_of(user) } - @rows_of.keys
    return if missing.empty?

    add_warning(:missing, nil, l(:text_pi_board_import_people_missing, count: missing.size,
                                                                names: missing.map(&:name).sort.join(', ')))
  end
end
