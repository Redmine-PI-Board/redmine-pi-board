# frozen_string_literal: true

# Reads the tags of issues for the cards of the board from the tags plugin Additional Tags
# (additional_tags). The plugin is optional: without it nothing is read and the board works as before.
# The board only reads tags and never changes them, and only for users who may see them.
class PiBoardTags
  PERMISSION = :view_issue_tags
  # The tags a card shows directly; the others show on hover or keyboard focus.
  SHOWN = 3

  class << self
    # The tests replace these: present, instead of looking for the plugin, and reader, a callable that
    # takes issue numbers and returns { issue number => [tag names] } instead of asking the plugin.
    attr_writer :present, :reader

    def present?
      return @present unless @present.nil?

      Redmine::AccessControl.permission(PERMISSION).present? && Issue.reflect_on_association(:tags).present? &&
        issue_tags_active?
    end

    # Additional Tags can switch the tags of issues off in its own settings; Redmine then shows none,
    # so the board shows none either.
    def issue_tags_active?
      !defined?(::AdditionalTags) || ::AdditionalTags.setting?(:active_issue_tags)
    end

    def reader
      @reader || method(:read_from_plugin)
    end

    # The tag names of the issues, through the plugin's tags association of an issue.
    # Runs only with Additional Tags installed, so the coverage of the plain suite leaves it out;
    # the pipeline's job "other-plugins" runs the suite with the plugin.
    # :nocov:
    def read_from_plugin(ids)
      Issue.where(id: ids).preload(:tags).to_h { |issue| [issue.id, issue.tags.map(&:name)] }
    end
    # :nocov:
  end

  def initialize(issues, user = User.current)
    @issues = issues
    @user = user
  end

  # The tag names of an issue, sorted; empty without the plugin, without tags, or if the user may not see
  # the tags of the issue's project.
  def of(issue)
    return [] unless shown? && permitted_projects.include?(issue.project_id)

    names.fetch(issue.id, []).sort_by(&:downcase)
  end

  private

  # Whether tags are shown at all, worked out once for all the cards.
  def shown?
    @shown = self.class.present? if @shown.nil?
    @shown
  end

  # One read for all the cards of the board.
  def names
    @names ||= self.class.reader.call(@issues.map(&:id).uniq)
  end

  def permitted_projects
    @permitted_projects ||= Project.where(id: @issues.map(&:project_id).uniq)
                                   .select { |project| @user.allowed_to?(PERMISSION, project) }.to_set(&:id)
  end
end
