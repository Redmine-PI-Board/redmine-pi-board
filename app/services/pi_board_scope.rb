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
    Project.has_module(:program_board)
           .where('EXISTS (SELECT 1 FROM projects changed WHERE changed.id IN (?) ' \
                  'AND projects.lft <= changed.lft AND projects.rgt >= changed.rgt)', project_ids.compact)
           .to_a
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

  # Kept, as Redmine asks for the user's groups and roles each time it writes the condition.
  def issues
    @issues ||= Issue.visible(user).where(project_id: projects.select(:id))
  end

  # One of the #tasks or #features with its version (PiBoardVersion), nil if the user may not see it. Redmine checks the
  # rights to a single issue without the queries its condition for many of them needs.
  def task(id) = one(id, settings.task_tracker_ids)
  def feature(id) = one(id, settings.feature_tracker_ids)

  # Issues shown as cards.
  def tasks
    issues.where(tracker_id: settings.task_tracker_ids)
  end

  # PI-Features: shown in the feature panel and the possible parents of tasks.
  def features
    issues.where(tracker_id: settings.feature_tracker_ids)
  end

  private

  def one(id, tracker_ids)
    issue = PiBoardVersion.with(Issue.where(tracker_id: tracker_ids)).find_by(id: id)
    issue if issue&.visible?(user) && projects.exists?(id: issue.project_id)
  end
end
