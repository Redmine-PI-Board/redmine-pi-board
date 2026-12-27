# frozen_string_literal: true

# The board's write path: every change the board makes to an issue goes through
# here. It changes the issue as the acting user through Redmine, so permissions,
# the workflow, validations, history and notifications apply as in Redmine's own
# issue form.
class PiBoardIssueUpdater
  include Redmine::I18n

  # After #move refused a move into another project because the task's assignee
  # cannot be assigned there: the people who can, for the user to choose from.
  # Nil otherwise.
  attr_reader :assignee_choices

  def initialize(context, user = User.current)
    @context = context
    @user = user
    @permissions = PiBoardPermissions.new(context.project, user, settings: context.settings)
  end

  # Moves a task into a cell: iteration nil is "Unplanned", team nil "No team", and
  # :keep leaves the iteration, the team or the assignee as it is.
  # Returns the error messages, empty on success. With the lock version the
  # board loaded the issue with, Redmine raises ActiveRecord::StaleObjectError
  # if someone changed the issue in the meantime.
  #
  # place: nil, or { after_id: id } to put the task before the card with that id
  # (nil: at the end) among cell, the other cards of the target cell in order.
  # The task's rank is saved in the same change; other cards of the cell are only
  # written if no gap is left, or if it is dropped behind cards without a rank
  # (see PiBoardRanking).
  #
  # A move into another project (subprojects as teams) with assignee :keep is
  # refused if the assignee cannot be assigned there, as Redmine would keep them;
  # #assignee_choices then names who can. The move is sent again with one of them
  # or nil as assignee and saved with it in one change.
  def move(issue, iteration: :keep, team: :keep, assignee: :keep, lock_version: nil, cell: [], place: nil)
    errors = move_errors(issue, iteration, team)
    return errors if errors.any?

    attributes = team_change(issue, team).deep_merge(iteration_change(issue, iteration))
    ranks = place ? PiBoardRanking.plan(issue, cell, place[:after_id], ->(card) { @context.rank_of(card) }) : []
    attributes = attributes.deep_merge(@context.rank_attributes(ranks.first.last)) if ranks.any?
    problem = assignee_problem(issue, assignee, attributes)
    return [problem] if problem

    attributes = attributes.merge(assignee_change(issue, assignee))
    return [] if attributes.empty?
    return [l(:text_pi_board_move_forbidden)] unless editable?(issue, attributes)

    question = assignee_question(issue, attributes) if assignee == :keep
    return [question] if question

    issue.lock_version = lock_version if lock_version
    save_all(issue, attributes, ranks.drop(1))
  end

  # Puts a PI-Feature before another in the PI backlog: its rank is saved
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
    issue = PiBoardIssueBuilder.build(project: settings.absence_project, tracker: settings.absence_tracker, user: @user, attributes: {})
    save_absence(issue, 'subject' => l(:text_pi_board_absence_subject, name: person.name),
                        'assigned_to_id' => person.id.to_s, 'start_date' => start_date, 'due_date' => due_date)
  end

  # Changes the dates of an absence. See #move for the lock version.
  def move_absence(issue, start_date:, due_date:, lock_version: nil)
    return [l(:text_pi_board_absence_forbidden)] unless @permissions.edit_absence?(issue)

    issue.lock_version = lock_version if lock_version
    save_absence(issue, 'start_date' => start_date, 'due_date' => due_date)
  end

  # Puts a PI-Feature into a PI, or takes it out of its PI with a nil name: its PI field is
  # saved as an ordinary issue change. Returns the error messages, empty on success. See #move for
  # the lock version.
  def set_pi(issue, pi_name, lock_version: nil)
    attributes = @context.pi_attributes(pi_name)
    return [l(:text_pi_board_feature_pi_failed)] if attributes.blank?
    return [l(:text_pi_board_feature_pi_forbidden)] unless editable?(issue, attributes)

    issue.lock_version = lock_version if lock_version
    save(issue, attributes)
  end

  # Changes several fields of a task at once from the side panel. changes: a hash with
  # any of 'subject', 'description', 'parent_issue_id', 'status_id', 'assigned_to_id', and
  # 'estimate' and 'remaining' in days. team and iteration use the same checks as #move, with
  # :keep for "unchanged". Returns the error messages, empty on success; everything or nothing is
  # saved. See #move for the lock version. A change of the team that takes the task into
  # another project is refused, as in #move, while it keeps an assignee who cannot be assigned
  # there: the panel has the assignee field to choose another one or nobody.
  def edit(issue, changes, team: :keep, iteration: :keep, lock_version: nil)
    attributes = changes.to_h.slice('subject', 'description', 'parent_issue_id', 'status_id', 'assigned_to_id')
    errors = move_errors(issue, iteration, team)
    return errors if errors.any?

    attributes = attributes.deep_merge(iteration_change(issue, iteration)).deep_merge(team_change(issue, team))
    attributes = attributes.merge(@context.estimate_attributes(PiBoardDays.parse(changes['estimate']))) if changes.key?('estimate')
    if changes.key?('remaining')
      attributes = attributes.deep_merge(@context.remaining_estimate_attributes(PiBoardDays.parse(changes['remaining'])))
    end
    return [] if attributes.empty?
    return [l(:text_pi_board_card_forbidden)] unless editable?(issue, attributes)

    question = assignee_question(issue, attributes) if attributes.fetch('assigned_to_id', issue.assigned_to_id).to_s == issue.assigned_to_id.to_s
    return [question] if question

    issue.lock_version = lock_version if lock_version
    save(issue, attributes)
  end

  private

  # Why the issue cannot be moved into the iteration and the team (:keep: unchanged): first a locked
  # iteration it is not in yet, then the team's reasons. Empty if it can.
  def move_errors(issue, iteration, team)
    if iteration != :keep && iteration&.locked? && iteration != @context.iteration_of(issue)
      return [l(:text_pi_board_iteration_locked)]
    end
    return [] if team == :keep

    @context.team_change_errors(issue, team, @user).map { |key| l(key) }
  end

  # The attributes that put the issue into the iteration; none for :keep or the iteration it is in.
  def iteration_change(issue, iteration)
    return {} if iteration == :keep || iteration == @context.iteration_of(issue)

    @context.iteration_attributes(iteration)
  end

  # The attributes that put the issue into the team; none for :keep or the team it is in.
  def team_change(issue, team)
    return {} if team == :keep

    @context.team_attributes(issue, team) || {}
  end

  # Nil if the principal (nil: nobody, :keep: the current assignee) may be the
  # assignee of the issue where it will be after the move, otherwise the message.
  # Redmine refuses this too, but with a message that does not name the person.
  def assignee_problem(issue, assignee, attributes)
    return if assignee.nil? || assignee == :keep
    return if target_project(issue, attributes).assignable_users(issue.tracker).include?(assignee)

    l(:text_pi_board_assignee_forbidden, name: assignee.name)
  end

  def target_project(issue, attributes)
    (Project.find_by(id: attributes['project_id']) if attributes['project_id']) || issue.project
  end

  # The question to ask if the move takes the issue into another project in which its
  # assignee cannot be assigned, with #assignee_choices; nil if the assignee can stay.
  # Redmine checks the assignee only when it changes, so it would keep them.
  def assignee_question(issue, attributes)
    return unless issue.assigned_to && attributes['project_id']

    project = target_project(issue, attributes)
    people = project.assignable_users(issue.tracker).to_a
    return if people.include?(issue.assigned_to)

    @assignee_choices = people
    l(:text_pi_board_assignee_cannot_stay, name: issue.assigned_to.name, team: project.name)
  end

  # The attributes that make the principal (nil: nobody) the assignee; none for :keep or the
  # current assignee.
  def assignee_change(issue, assignee)
    return {} if assignee == :keep || issue.assigned_to_id == assignee&.id

    { 'assigned_to_id' => assignee&.id.to_s }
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
