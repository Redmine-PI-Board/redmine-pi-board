# frozen_string_literal: true

# What in Redmine's database decides what the users of open boards may see and do there: their sessions and accounts,
# their roles in the projects something on the board comes from, what the roles allow, which roles see the board's custom
# fields, and who is the author and the assignee of the board's private issues. The key of a state (PiBoardStateKey)
# names the rights of one user from the same tables: as long as these rows are what they were before a key was worked
# out, it is right. To tell that takes a few small queries, however many boards there are (PiBoardAudience).
class PiBoardRights
  # boards: of one project (PiBoardChannel). { board => rows }, nil for a board whose user is not signed in any more.
  def self.of(boards)
    new(boards).by_board
  end

  def initialize(boards)
    @boards = boards
    @users = boards.map { |board| board.current_user.id }.uniq
    project = boards.first.project
    beyond_roles = PiBoardStateStore.beyond_roles(project.id)
    @settings = PiBoardSettings.for(project)
    @projects = PiBoardStateKey.projects(project, beyond_roles, @settings).order(:id).pluck(:id, :status, :is_public)
    @private_ids = beyond_roles.filter_map { |kind, id| id if kind == :issue }
  end

  def by_board
    sessions = PiBoardConnection.sessions(@users)
    everybodys = [memberships[nil], @projects, roles, private_issues, PiBoardStateKey.hidden_fields(@settings)]
    @boards.index_with do |board|
      id = board.current_user.id
      [accounts[id], memberships[id], *everybodys] if sessions.nil? || sessions.include?([id, board.session_token])
    end
  end

  private

  # Each user's day decides which iterations are over, their groups which issues are assigned to them: that counts for
  # private ones and under a role for own issues only.
  def accounts
    @accounts ||= User.where(id: @users).preload(:preference, :groups).to_h do |user|
      [user.id, [user.today, user.status, user.admin, user.language, user.groups.map(&:id).sort]]
    end
  end

  # The roles of each user in the projects; under nil those Redmine gives everybody in public projects.
  def memberships
    @memberships ||= begin
      everybody = Group.non_member.id
      MemberRole.joins(:member).where(members: { project_id: @projects.map(&:first), user_id: [*@users, everybody] })
                .order(:id).pluck('members.user_id', 'members.project_id', :role_id).group_by { |user, *| user unless user == everybody }
    end
  end

  def roles = Role.order(:id).map { |role| role.attributes_before_type_cast.values_at(*PiBoardStateKey::ROLE) }

  def private_issues
    Issue.where(id: @private_ids).order(:id).pluck(:id, :project_id, :tracker_id, :is_private, :author_id, :assigned_to_id)
  end
end
