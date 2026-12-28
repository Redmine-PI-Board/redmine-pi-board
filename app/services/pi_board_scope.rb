# frozen_string_literal: true

# The part of Redmine a program board covers: the issues and members of its
# project and of all active subprojects below it, as far as the user may see them. Subprojects
# need no program board module of their own. Closed and archived subprojects are
# left out: Redmine allows no changes in them, so their issues cannot be planned.
class PiBoardScope
  attr_reader :project, :user, :settings

  # The projects whose program board can show issues of these projects: the
  # projects themselves and their parents, with the module.
  def self.boards_for(project_ids)
    projects = Project.where(id: project_ids.compact.uniq).to_a
    return [] if projects.empty?

    ids = projects.flat_map { |project| project.self_and_ancestors.pluck(:id) }.uniq
    Project.where(id: ids).has_module(:program_board).to_a
  end

  # A board's project (whatever its status) and its active subprojects.
  def self.projects_of(project)
    project.self_and_descendants.where(status: Project::STATUS_ACTIVE).or(Project.where(id: project.id))
  end

  def initialize(project, user = User.current, settings: PiBoardSettings.for(project))
    @project = project
    @user = user
    @settings = settings
  end

  def projects = self.class.projects_of(project)

  # The people of the board: the active users who are members of its projects,
  # as far as the user may see them.
  def members
    User.active.visible(user).where(id: Member.where(project_id: projects.select(:id)).select(:user_id))
  end

  def issues
    Issue.visible(user).where(project_id: projects.select(:id))
  end

  # Issues shown as cards.
  def tasks
    issues.where(tracker_id: settings.task_tracker_ids)
  end

  # PI-Features: shown in the feature panel and the possible parents of tasks.
  def features
    issues.where(tracker_id: settings.feature_tracker_ids)
  end
end
