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

  private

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
