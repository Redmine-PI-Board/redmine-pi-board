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
  def move(issue, iteration:, team:, lock_version: nil)
    current = @context.iteration_of(issue)
    return [l(:text_pi_board_iteration_locked)] if iteration&.locked? && iteration != current

    errors = @context.team_change_errors(issue, team, @user)
    return errors.map { |key| l(key) } if errors.any?

    attributes = @context.team_attributes(issue, team) || {}
    attributes = attributes.deep_merge(@context.iteration_attributes(iteration)) if iteration != current
    return [] if attributes.empty?
    return [l(:text_pi_board_move_forbidden)] unless editable?(issue, attributes)

    issue.lock_version = lock_version if lock_version
    save(issue, attributes)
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

  private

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
