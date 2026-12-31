# frozen_string_literal: true

# The PIs and iterations of a board (from PiBoardContext), with their dates:
# the versions available to the project (its own and shared ones) whose names
# are iterations, grouped into PIs, or the plugin's own calendar
# (PiBoardIteration), as the setting "Calendar" says. Read each time a board is
# loaded.
class PiBoardCalendar
  Pi = Data.define(:name, :iterations) do
    def start_date = iterations.first&.start_date
    def end_date = iterations.last&.end_date

    # The iteration a day of the PI belongs to, nil for a day outside the PI. A day between two iterations, such as a
    # weekend, belongs to the one that ended last.
    def iteration_on(day)
      dated = iterations.select(&:dates)
      dated.reverse.find { |iteration| iteration.start_date <= day } if dated.any? && day <= dated.last.end_date
    end
  end

  # record is the live record the iteration comes from, not a copy: a Version,
  # or a PiBoardIteration of the plugin's own calendar. Its status and dates are
  # current as of loading the calendar.
  Iteration = Data.define(:id, :name, :record, :pi_name, :number, :start_date, :end_date) do
    def initialize(record:, **) = super(id: record.id, name: record.name, record: record, **)

    # A key of a hash by its number: all its values would be hashed otherwise.
    def hash = id.hash

    # Redmine assigns issues only to open versions, so cards cannot be moved
    # into locked or closed iterations; a locked iteration of the plugin's
    # calendar behaves the same.
    def locked? = !record.open?

    # Whether the iteration comes from the plugin's own calendar.
    def plugin? = record.is_a?(PiBoardIteration)

    # The days of the iteration, or nil while a date is missing.
    def dates = (start_date..end_date if start_date && end_date)
  end

  # The PIs of the plugin's own calendar, earliest first. An iteration without
  # a start date starts the day after the iteration before it ends, also the
  # first one of a PI.
  def self.plugin_pis
    previous_end = nil
    PiBoardIteration.all.group_by(&:pi)
                    .map { |name, records| [name, records.sort_by(&:number)] }
                    .sort_by { |name, records| [records.last.end_date, name] }
                    .map do |name, records|
      iterations = records.map do |record|
        start_date = record.start_date || previous_end&.+(1)
        previous_end = record.end_date
        Iteration.new(record: record, pi_name: name, number: record.number,
                      start_date: start_date, end_date: record.end_date)
      end
      Pi.new(name: name, iterations: iterations)
    end
  end

  # values: PiBoardFieldValues of the board.
  def initialize(project, settings, values:)
    @project = project
    @settings = settings
    @values = values
  end

  # The PIs, earliest first.
  def pis
    @pis ||= build_pis
  end

  def pi(name)
    (@pis_by_name ||= pis.index_by(&:name))[name]
  end

  # The PI before another one, or nil for the first.
  def pi_before(pi)
    index = pis.index(pi)
    pis[index - 1] if index&.positive?
  end

  # The PI that contains the day, otherwise the next one. PIs are ordered by
  # end date, so that is the first one that has not ended yet.
  def current_pi
    today = User.current.today
    pis.find { |pi| pi.end_date && pi.end_date >= today }
  end

  # The iteration that ended last before the day, or nil if none has ended.
  def last_ended_iteration(today = User.current.today)
    iterations.select { |iteration| iteration.end_date && iteration.end_date < today }.max_by(&:end_date)
  end

  # The iteration that follows another one, also across PIs, or nil.
  def iteration_after(iteration)
    (@iterations_after ||= iterations.each_cons(2).to_h { |one, following| [one, following] })[iteration]
  end

  # Where an iteration comes in the order of all iterations, over all PIs.
  def iteration_position(iteration)
    (@positions ||= iterations.each_with_index.to_h { |found, index| [found.id, index] })[iteration.id]
  end

  # The iteration of a version, or nil.
  def iteration_of_version(version_id)
    (@iterations_by_id ||= iterations.index_by(&:id))[version_id]
  end

  # The iteration with a number in a PI (iteration fields as the source); a board
  # looks this up several times for each card.
  def iteration_by_number(pi_name, number)
    (@iterations_by_number ||= iterations.index_by { |iteration| [iteration.pi_name, iteration.number] })[[pi_name, number]]
  end

  private

  def iterations
    pis.flat_map(&:iterations)
  end

  def build_pis
    return self.class.plugin_pis if @settings.iteration_calendar == 'plugin'

    pis = iteration_versions.group_by { |entry| entry[:pi] }.map do |name, entries|
      Pi.new(name: name, iterations: build_iterations(name, entries.sort_by { |e| [e[:number], e[:version].id] }))
    end
    pis.sort_by { |pi| [pi.end_date&.jd || Float::INFINITY, pi.name] }
  end

  # Versions whose names are iterations. If several versions share a name (e.g.
  # one of the project and one shared system-wide), the project's own version
  # wins, then the oldest one, so each PI has every iteration number only once.
  def iteration_versions
    entries = versions.filter_map do |version|
      match = @settings.match_iteration(version.name)
      { version: version, pi: match[:pi], number: match[:number] } if match
    end
    entries.sort_by { |e| [e[:version].project_id == @project.id ? 0 : 1, e[:version].id] }
           .uniq { |e| [e[:pi], e[:number]] }
  end

  # The versions the project can use; with a start date field with their
  # values, which are read for each of them.
  def versions
    start_date_field ? @project.shared_versions.preload(:custom_values) : @project.shared_versions
  end

  def start_date_field
    @settings.iteration_start_field
  end

  # An iteration starts on its start date field, else the day after the previous
  # iteration ends; the first one of a PI starts with the PI. Lengths may differ.
  def build_iterations(pi_name, entries)
    previous_end = nil
    entries.each_with_index.map do |entry, index|
      version = entry[:version]
      start_date = start_date_field_value(version) ||
                   (index.zero? ? @settings.pi_start_dates[pi_name] : previous_end&.+(1))
      previous_end = version.effective_date
      Iteration.new(record: version, pi_name: pi_name, number: entry[:number],
                    start_date: start_date, end_date: version.effective_date)
    end
  end

  # A shared version shows its fields to the roles of its own project.
  def start_date_field_value(version)
    return unless start_date_field && @values.shown?(start_date_field, version.project)

    value = version.custom_values.find { |custom| custom.custom_field_id == start_date_field.id }&.value
    Date.iso8601(value) if value.present?
  rescue Date::Error
    nil
  end
end
