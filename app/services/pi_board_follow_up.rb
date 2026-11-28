# frozen_string_literal: true

# Carries a spillover over as a follow-up task instead of moving it, chosen
# with the setting "Carry-over mode": a new task with the
# same subject and a suffix, the same PI-Feature, assignee and team, the
# remaining estimate as its estimate, planned in the next iteration. It is linked
# to the original by a "duplicated / duplicate" relation, so the commits and
# merge requests of the original stay reachable from it; that relation has no
# date behaviour and is no dependency, so it causes no line or warning.
# The original stays in its iteration with its spent time and is closed
# with the configured status through the board's write path. Everything or
# nothing is saved, each step as the acting user with Redmine's permissions.
class PiBoardFollowUp
  include Redmine::I18n

  Result = Data.define(:issue, :errors)

  def initialize(context, user = User.current)
    @context = context
    @user = user
    @permissions = PiBoardPermissions.new(context.project, user, settings: context.settings)
  end

  def create(original, target, lock_version: nil)
    status = @context.settings.carry_over_close_status
    return failure(l(:text_pi_board_follow_up_no_status)) unless status
    return failure(l(:text_pi_board_follow_up_forbidden)) unless allowed?(original)
    # Redmine would skip a status its workflow does not allow, and the task would stay open.
    unless original.new_statuses_allowed_to(@user).include?(status)
      return failure(l(:text_pi_board_follow_up_status_not_allowed, status: status.name, current: original.status.name))
    end

    follow_up = Issue.transaction do
      issue = build(original, target)
      raise_with(issue.errors.full_messages) unless issue.save
      link(original, issue)
      close(original, status, lock_version)
      issue
    end
    Result.new(issue: follow_up, errors: [])
  rescue Failed => e
    failure(*e.errors)
  end

  private

  class Failed < StandardError
    attr_reader :errors

    def initialize(errors)
      @errors = errors
      super(errors.join(' '))
    end
  end

  def raise_with(errors)
    raise Failed, errors.presence || [l(:text_pi_board_carry_over_failed)]
  end

  def failure(*errors)
    Result.new(issue: nil, errors: errors)
  end

  def allowed?(original)
    @permissions.add_issue?(original.project, original.tracker) &&
      @user.allowed_to?(:manage_issue_relations, original.project)
  end

  # Redmine skips attributes the user may not set; a follow-up without its feature,
  # assignee or iteration would be no follow-up, so it is refused below.
  def build(original, target)
    days = @context.remaining_estimate_of(original) || @context.estimate_of(original)
    attributes = { 'subject' => l(:text_pi_board_follow_up_subject, subject: original.subject),
                   'parent_issue_id' => original.parent_id.to_s, 'assigned_to_id' => original.assigned_to_id.to_s,
                   'description' => l(:text_pi_board_follow_up_description, id: original.id) }
                 .merge(@context.estimate_attributes(days))
                 .deep_merge(@context.iteration_attributes(target))
                 .deep_merge(team_attributes(original))
    issue = PiBoardIssueBuilder.build(project: original.project, tracker: original.tracker, user: @user,
                                      attributes: attributes, priority: original.priority)
    raise_with([l(:text_pi_board_follow_up_forbidden)]) unless complete?(issue, original, target)
    issue
  end

  def complete?(issue, original, target)
    issue.parent_issue_id == original.parent_id && issue.assigned_to_id == original.assigned_to_id &&
      @context.iteration_of(issue)&.id == target.id
  end

  # The original's team for the new issue, which starts without one.
  def team_attributes(original)
    @context.team_attributes(Issue.new(project: original.project, tracker: original.tracker), @context.team_for(original)) || {}
  end

  def link(original, follow_up)
    relation = IssueRelation.new(issue_from: original, issue_to: follow_up, relation_type: IssueRelation::TYPE_DUPLICATES)
    relation.init_journals(@user) # in the history of both, as Redmine's relation form does
    raise_with(relation.errors.full_messages) unless relation.save
  end

  # Closes the original with the status through the board's write path.
  def close(original, status, lock_version)
    original.reload
    errors = PiBoardIssueUpdater.new(@context, @user).edit(original, { 'status_id' => status.id.to_s }, lock_version: lock_version)
    raise_with(errors) if errors.any?
    raise_with([]) unless original.reload.status_id == status.id
  end
end
