# frozen_string_literal: true

# The board's write path: every change the board makes to an issue goes through
# here. It changes the issue as the acting user through Redmine, so permissions,
# the workflow, validations, history and notifications apply as in Redmine's own
# issue form.
class PiBoardIssueUpdater
  include Redmine::I18n

  def initialize(context, user = User.current)
    @context = context
    @user = user
    @permissions = PiBoardPermissions.new(context.project, user, settings: context.settings)
  end

  # Moves a task into a cell: iteration nil is "Unplanned", team nil "No team".
  # Returns the error messages, empty on success. With the lock version the
  # board loaded the issue with, Redmine raises ActiveRecord::StaleObjectError
  # if someone changed the issue in the meantime.
  #
  # place: nil, or { after_id: id } to put the task before the card with that id
  # (nil: at the end) among cell, the other cards of the target cell in order.
  # The task's rank is saved in the same change; other cards of the cell are only
  # written if no gap is left, or if it is dropped behind cards without a rank
  # (see PiBoardRanking).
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
  # other features of the PI in display order; after_id: the feature it goes before
  # (nil: at the end). As with #move, only that feature is written unless no gap is
  # left or it is dropped behind features without a rank.
  def reorder(issue, siblings:, after_id:, lock_version: nil)
    ranks = PiBoardRanking.plan(issue, siblings, after_id, ->(card) { @context.rank_of(card) })
    attributes = @context.rank_attributes(ranks.first.last)
    return [l(:text_pi_board_rank_forbidden, id: issue.id)] if attributes.empty? || !editable?(issue, attributes)

    issue.lock_version = lock_version if lock_version
    save_all(issue, attributes, ranks.drop(1))
  end

  # Creates an absence of a person from the start to the due date, both
  # included, in the absence project. Returns the error messages, empty on
  # success.
  def create_absence(person, start_date:, due_date:)
    return [l(:text_pi_board_absence_forbidden)] unless @permissions.add_absence?

    settings = @context.settings
    issue = Issue.new(project: settings.absence_project, tracker: settings.absence_tracker, author: @user)
    save_absence(issue, 'subject' => l(:text_pi_board_absence_subject, name: person.name),
                        'assigned_to_id' => person.id.to_s, 'start_date' => start_date, 'due_date' => due_date)
  end

  # Changes the dates of an absence. See #move for the lock version.
  def move_absence(issue, start_date:, due_date:, lock_version: nil)
    return [l(:text_pi_board_absence_forbidden)] unless @permissions.edit_absence?(issue)

    issue.lock_version = lock_version if lock_version
    save_absence(issue, 'start_date' => start_date, 'due_date' => due_date)
  end

  # Puts a PI-Feature into a PI (PB-402), or takes it out of its PI with a nil name: its PI field is
  # saved as an ordinary issue change. Returns the error messages, empty on success. See #move for
  # the lock version.
  def set_pi(issue, pi_name, lock_version: nil)
    attributes = @context.pi_attributes(pi_name)
    return [l(:text_pi_board_feature_pi_failed)] if attributes.blank?
    return [l(:text_pi_board_feature_pi_forbidden)] unless editable?(issue, attributes)

    issue.lock_version = lock_version if lock_version
    save(issue, attributes)
  end

  # Changes several fields of a task at once from the side panel (PB-303). changes: a hash with
  # any of 'subject', 'description', 'parent_issue_id', 'estimated_hours', 'status_id',
  # 'assigned_to_id' and 'remaining' (days). team and iteration use the same checks as #move, with
  # :keep for "unchanged". Returns the error messages, empty on success; everything or nothing is
  # saved. See #move for the lock version.
  def edit(issue, changes, team: :keep, iteration: :keep, lock_version: nil)
    attributes = changes.to_h.slice('subject', 'description', 'parent_issue_id', 'estimated_hours',
                                    'status_id', 'assigned_to_id')
    current = @context.iteration_of(issue)
    unless iteration == :keep
      return [l(:text_pi_board_iteration_locked)] if iteration&.locked? && iteration != current

      attributes = attributes.deep_merge(@context.iteration_attributes(iteration)) if iteration != current
    end
    unless team == :keep
      errors = @context.team_change_errors(issue, team, @user)
      return errors.map { |key| l(key) } if errors.any?

      attributes = attributes.deep_merge(@context.team_attributes(issue, team) || {})
    end
    attributes = attributes.deep_merge(remaining_attributes(changes['remaining'])) if changes.key?('remaining')
    return [] if attributes.empty?
    return [l(:text_pi_board_card_forbidden)] unless editable?(issue, attributes)

    issue.lock_version = lock_version if lock_version
    save(issue, attributes)
  end

  private

  # The remaining estimate in days as attributes for the issue: its custom field, in the unit of
  # the estimated time. A blank text clears it; without a configured field there is nothing to save.
  def remaining_attributes(days)
    field = @context.settings.remaining_estimate_field
    return {} unless field

    days = PiBoardDays.parse(days)
    value = days ? (days * @context.settings.hours_per_day).round(2).to_s : ''
    { 'custom_field_values' => { field.id.to_s => value } }
  end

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

  # An absence needs both dates. Redmine silently skips attributes the user
  # may not set, e.g. by the workflow, so an absence that would be saved
  # without one of them is refused instead.
  def save_absence(issue, attributes)
    return [l(:text_pi_board_absence_dates_missing)] if attributes.values_at('start_date', 'due_date').any?(&:blank?)

    issue.init_journal(@user) unless issue.new_record?
    issue.public_send(:safe_attributes=, attributes, @user)
    return [l(:text_pi_board_absence_forbidden)] unless issue.start_date && issue.due_date && issue.assigned_to_id

    issue.save ? [] : issue.errors.full_messages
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
