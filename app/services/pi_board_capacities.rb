# frozen_string_literal: true

# The capacities of the people of a board in the iterations of one PI, in days.
# A capacity is a net value for the whole iteration: planned time off is already
# taken off. Short-term absences are taken off in proportion to the working days
# they remove. A team's capacity is the sum of its people.
class PiBoardCapacities
  include Redmine::I18n

  attr_reader :context, :pi

  def initialize(context, pi)
    @context = context
    @pi = pi
  end

  # Whether anybody on the board has a capacity in the PI. Iterations can be
  # shared with other boards, whose people do not count here.
  def any?
    context.people.product(pi.iterations).any? { |user, iteration| of(user, iteration) }
  end

  # A person's capacity in an iteration as entered, before absences, or nil
  # if not set.
  def of(user, iteration)
    days[[user.id, iteration.id]]
  end

  # A person's capacity in the iteration with this number, or nil if not set or
  # the PI has no such iteration. Compares PIs iteration by iteration.
  def of_number(user, number)
    iteration = pi.iterations.find { |candidate| candidate.number == number }
    of(user, iteration) if iteration
  end

  # What is left of a person's capacity in an iteration after their absences,
  # or nil if not set. An iteration without dates loses nothing. Worked out once:
  # the board asks for each cell, each header and the plan check.
  def available(user, iteration)
    @available ||= {}
    @available.fetch([user.id, iteration.id]) do |key|
      capacity = of(user, iteration)
      @available[key] = capacity && iteration.dates ? capacity * context.absences.presence(user, iteration.dates) : capacity
    end
  end

  # A team's capacity in an iteration (nil: the people without a team): the
  # sum of what its people have available, or nil if none of them has a
  # capacity.
  def of_team(team, iteration)
    capacities = context.members(team).filter_map { |user| available(user, iteration) }
    capacities.sum if capacities.any?
  end

  # The iterations of the PI in date order, as the columns of the capacity
  # sheet; an iteration without a due date comes last.
  def iterations_by_date
    pi.iterations.sort_by { |iteration| [iteration.end_date&.jd || Float::INFINITY, iteration.number] }
  end

  # Changes whenever a capacity of the PI is added, changed or removed.
  def stamp
    records.pick(Arel.sql('COUNT(*)'), Arel.sql('MAX(updated_at)'))
  end

  # Saves the capacities entered as { user id => { iteration id => days } };
  # a blank value removes the capacity. People and iterations that are not on
  # the board are ignored. Returns the error messages; saves nothing if any.
  def update(values)
    errors = []
    PiBoardCapacity.transaction do
      context.people.product(pi.iterations) do |user, iteration|
        entered = values.dig(user.id.to_s, iteration.id.to_s)
        error = save(user, iteration, entered.to_s.strip) unless entered.nil?
        errors << error if error
      end
      raise ActiveRecord::Rollback if errors.any?
    end
    @days = @available = nil
    errors
  end

  # Saves one capacity on its own: the error message with the person and the
  # iteration, or nil if saved. The import saves what it can and reports the rest.
  def set(user, iteration, days)
    capacity = PiBoardCapacity.find_or_initialize_by(user_id: user.id, **key(iteration))
    capacity.days = days
    @days = @available = nil
    "#{user.name}, #{iteration.name}: #{capacity.errors.full_messages.to_sentence}" unless capacity.save
  end

  private

  def days
    @days ||= records.to_h do |capacity|
      [[capacity.user_id, capacity.version_id || capacity.pi_board_iteration_id], capacity.days.to_f]
    end
  end

  # The iterations of a PI all come from the same calendar.
  def records
    column = pi.iterations.first&.plugin? ? :pi_board_iteration_id : :version_id
    PiBoardCapacity.where(column => pi.iterations.map(&:id))
  end

  # A capacity belongs to a version or to an iteration of the plugin's calendar.
  def key(iteration)
    iteration.plugin? ? { pi_board_iteration_id: iteration.id } : { version_id: iteration.id }
  end

  # The error message (#set), or nil if saved. Days are read as the import reads them;
  # anything else goes to the validation as typed, which says what is wrong with it.
  def save(user, iteration, entered)
    return "#{user.name}, #{iteration.name}: #{l(:text_pi_board_days_too_fine)}" if PiBoardDays.too_fine?(entered)
    return set(user, iteration, PiBoardDays.parse(entered) || entered) unless entered.empty?

    PiBoardCapacity.find_by(user_id: user.id, **key(iteration))&.destroy
    nil
  end
end
