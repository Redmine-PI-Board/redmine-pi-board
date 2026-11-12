# The part of Redmine a program board covers: the issues and members of its
# project and of all active subprojects below it, as far as the user may see them. Subprojects
# need no program board module of their own. Closed and archived subprojects are
# left out: Redmine allows no changes in them, so their issues cannot be planned.
class PiBoardScope
  attr_reader :project, :user, :settings

  def initialize(project, user = User.current, settings: PiBoardSettings.current)
    @project = project
    @user = user
    @settings = settings
  end

  # The board's project (whatever its status) and its active subprojects.
  def projects
    project.self_and_descendants.where(status: Project::STATUS_ACTIVE).or(Project.where(id: project.id))
  end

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
