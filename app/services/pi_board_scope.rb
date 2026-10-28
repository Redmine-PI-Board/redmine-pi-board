# The part of Redmine a program board covers: the issues of its project and of
# all subprojects below it, as far as the user may see them. Subprojects need no
# program board module of their own.
class PiBoardScope
  attr_reader :project, :user, :settings

  def initialize(project, user = User.current, settings: PiBoardSettings.current)
    @project = project
    @user = user
    @settings = settings
  end

  def issues
    Issue.visible(user).where(project_id: project.self_and_descendants.select(:id))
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
