# frozen_string_literal: true

# The board's write path for relations: creates and removes the dependencies,
# Redmine relations of the configured type, and links a follow-up to its
# original, as the acting user, so Redmine's validations (a cycle, a duplicate,
# relations between projects), the history of both issues and its permissions
# apply as in Redmine's own relation form.
class PiBoardDependencyUpdater
  include Redmine::I18n

  DIRECTIONS = %w[predecessor successor].freeze
  # Why Redmine refuses a relation, by the type of its error, in words that also say what can be done about it.
  # Anything else, such as a refusal of another plugin, is shown in the words it comes with.
  REASONS = {
    circular_dependency: :text_pi_board_dependency_circular,
    cant_link_an_issue_with_a_descendant: :text_pi_board_dependency_subtask,
    taken: :text_pi_board_dependency_exists,
    not_same_project: :text_pi_board_dependency_other_project
  }.freeze

  def initialize(context, user = User.current)
    @settings = context.settings
    @user = user
    @permissions = PiBoardPermissions.new(context.project, user, settings: @settings)
  end

  # Makes other a predecessor or successor of the card. Returns the error
  # messages, empty on success and also if it is one already, made by someone
  # else or by the same click sent twice.
  def add(card, other, direction)
    return [l(:text_pi_board_dependency_forbidden)] unless @permissions.manage_relation?(card, other)

    earlier, later = direction == 'predecessor' ? [other, card] : [card, other]
    dependency?(earlier, later) ? [] : link(earlier, later, @settings.dependency_relation_type)
  rescue ActiveRecord::RecordNotUnique # someone else related the two at the same moment
    dependency?(earlier, later) ? [] : [l(:text_pi_board_dependency_exists)]
  end

  # Saves a relation of the type from one issue to another, in the history of
  # both. Returns why it was refused, empty on success. The caller checks
  # that the user may relate the two.
  def link(from, to, type)
    relation = IssueRelation.new(issue_from: from, issue_to: to, relation_type: type)
    relation.init_journals(@user)
    return [] if relation.save

    relation.errors.map { |error| REASONS.key?(error.type) ? l(REASONS[error.type]) : error.full_message }
  end

  # Removes a dependency of the card. Only relations of the configured type that
  # involve the card can be removed here.
  def remove(card, relation)
    return [l(:text_pi_board_dependency_failed)] unless dependency_of?(card, relation)
    return [l(:text_pi_board_dependency_forbidden)] unless @permissions.remove_relation?(card, relation)

    relation.init_journals(@user)
    relation.destroy ? [] : relation.errors.full_messages
  end

  private

  def dependency?(earlier, later)
    IssueRelation.exists?(issue_from: earlier, issue_to: later, relation_type: @settings.dependency_relation_type)
  end

  def dependency_of?(card, relation)
    relation.relation_type == @settings.dependency_relation_type &&
      [relation.issue_from_id, relation.issue_to_id].include?(card.id)
  end
end
