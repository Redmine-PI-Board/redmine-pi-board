# The board's write path: every change the board makes to an issue goes through
# here. It changes the issue as the acting user through Redmine, so permissions,
# the workflow, validations, history and notifications apply as in Redmine's own
# issue form.
class PiBoardIssueUpdater
  include Redmine::I18n

  def initialize(context, user = User.current)
    @context = context
    @user = user
    @permissions = PiBoardPermissions.new(context.project, user)
  end

  # Moves a task into a cell: iteration nil is "Unplanned", team nil "No team".
  # Returns the error messages, empty on success. With the lock version the
  # board loaded the issue with, Redmine raises ActiveRecord::StaleObjectError
  # if someone changed the issue in the meantime.
  #
  # place: nil, or { after_id: id } to put the task before the card with that id
  # (nil: at the end) among cell, the other cards of the target cell in order.
  # The task's rank is saved in the same change; the ranks of the cell are only
  # renumbered if no gap is left (see PiBoardRanking).
  def move(issue, iteration:, team:, assignee: :keep, lock_version: nil, cell: [], place: nil)
    current = @context.iteration_of(issue)
    return [l(:text_pi_board_iteration_locked)] if iteration&.locked? && iteration != current

    errors = @context.team_change_errors(issue, team, @user)
    return errors.map { |key| l(key) } if errors.any?

    attributes = @context.team_attributes(issue, team) || {}
    attributes = attributes.deep_merge(@context.iteration_attributes(iteration)) if iteration != current
    ranks = place ? PiBoardRanking.plan(issue, cell, place[:after_id], ->(card) { @context.rank_of(card) }) : []
    attributes = attributes.deep_merge(@context.rank_attributes(ranks.first.last)) if ranks.any?
    unless assignee == :keep
      problem = assignee_problem(issue, assignee, attributes)
      return [problem] if problem

      attributes = attributes.merge('assigned_to_id' => assignee&.id.to_s) if issue.assigned_to_id != assignee&.id
    end
    return [] if attributes.empty?
    return [l(:text_pi_board_move_forbidden)] unless editable?(issue, attributes)

    issue.lock_version = lock_version if lock_version
    save_all(issue, attributes, ranks.drop(1))
  end

  # Puts a PI-Feature before another in the PI backlog (PB-404): its rank is saved
  # as an ordinary issue change, between those of its new neighbours. siblings: the
  # other features in display order; after_id: the feature it goes before (nil: at
  # the end). As with #move, only that feature is written unless no gap is left.
  def reorder(issue, siblings:, after_id:, lock_version: nil)
    ranks = PiBoardRanking.plan(issue, siblings, after_id, ->(card) { @context.rank_of(card) })
    attributes = @context.rank_attributes(ranks.first.last)
    return [l(:text_pi_board_move_forbidden)] if attributes.empty? || !editable?(issue, attributes)

    issue.lock_version = lock_version if lock_version
    save_all(issue, attributes, ranks.drop(1))
  end

  private

  # Nil if the principal (nil: nobody) may be the assignee of the issue where it
  # will be after the move, otherwise the message.
  def assignee_problem(issue, assignee, attributes)
    return if assignee.nil?

    project = (Project.find_by(id: attributes['project_id']) if attributes['project_id']) || issue.project
    return if project.assignable_users(issue.tracker).include?(assignee)

    l(:text_pi_board_assignee_forbidden, name: assignee.name)
  end

  # The moved task and, if the cell is renumbered, the others in one transaction:
  # either the whole reorder happens or none of it.
  def save_all(issue, attributes, others)
    errors = []
    Issue.transaction do
      errors = save(issue, attributes)
      errors = renumber(others) if errors.empty?
      raise ActiveRecord::Rollback if errors.any?
    end
    errors
  end

  def renumber(entries)
    entries.each do |card, rank|
      attributes = @context.rank_attributes(rank)
      return [l(:text_pi_board_rank_forbidden, id: card.id)] unless editable?(card, attributes)

      errors = save(card, attributes)
      return errors if errors.any?
    end
    []
  end

  # Redmine silently skips attributes the user may not change, so check each
  # one first instead of reporting a move that did not happen.
  def editable?(issue, attributes)
    attributes.all? do |name, value|
      if name == 'custom_field_values'
        IssueCustomField.where(id: value.keys).all? { |field| @permissions.edit_attribute?(issue, field) }
      else
        @permissions.edit_attribute?(issue, name)
      end
    end
  end

  def save(issue, attributes)
    issue.init_journal(@user)
    issue.public_send(:safe_attributes=, attributes, @user)
    issue.save ? [] : issue.errors.full_messages
  end
end
