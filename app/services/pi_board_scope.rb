# The part of Redmine a program board covers: the issues of its project and of
# all subprojects below it, as far as the user may see them. Subprojects need no
# program board module of their own.
class PiBoardScope
  attr_reader :project, :user

  def initialize(project, user = User.current)
    @project = project
    @user = user
  end

  def issues
    Issue.visible(user).where(project_id: project.self_and_descendants.select(:id))
  end
end
