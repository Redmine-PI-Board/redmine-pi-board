# The capacities of the people of a board in the iterations of one PI, in days.
# A team's capacity is the sum of its people.
class PiBoardCapacities
  include Redmine::I18n

  attr_reader :context, :pi

  def initialize(context, pi)
    @context = context
    @pi = pi
  end

  # A person's capacity in an iteration, or nil if not set.
  def of(user, iteration)
    days[[user.id, iteration.id]]
  end

  # A team's capacity in an iteration (nil: the people without a team): the
  # sum of its people, or nil if none of them has one.
  def of_team(team, iteration)
    capacities = context.members(team).filter_map { |user| of(user, iteration) }
    capacities.sum if capacities.any?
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
        errors << "#{user.name}, #{iteration.name}: #{error}" if error
      end
      raise ActiveRecord::Rollback if errors.any?
    end
    @days = nil
    errors
  end

  private

  def days
    @days ||= records.to_h { |capacity| [[capacity.user_id, capacity.version_id], capacity.days.to_f] }
  end

  def records
    PiBoardCapacity.where(version_id: pi.iterations.map(&:id))
  end

  # The error message, or nil if saved.
  def save(user, iteration, entered)
    capacity = PiBoardCapacity.find_or_initialize_by(user_id: user.id, version_id: iteration.id)
    if entered.empty?
      capacity.destroy
      return
    end

    capacity.days = Float(entered, exception: false) || entered
    capacity.errors.full_messages.to_sentence unless capacity.save
  end
end
