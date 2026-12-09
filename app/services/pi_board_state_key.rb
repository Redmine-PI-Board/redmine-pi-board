# frozen_string_literal: true

# Where the state of a board view is kept (PiBoardStateStore): one key per
# view and per everything else its data depends on. Users with the same
# permissions, language and view get the same key and share a state; whoever
# sees other issues, another language or other paths gets a key of their own.
# A key that no longer matches simply misses (key-based expiration, as the
# Rails caching guide describes it), so no state is ever deleted for being
# stale.
class PiBoardStateKey
  include Redmine::I18n

  # A digest of the plugin's server code, read once per process: a state made by
  # an older version of the code is never served after an update, even when the
  # version number stays the same (e.g. on a test server).
  def self.code_digest
    @code_digest ||= begin
      root = File.expand_path('../..', __dir__)
      files = Dir.glob(%w[init.rb app/**/*.{rb,erb} lib/**/*.rb config/**/*.{rb,yml}], base: root).sort
      Digest::SHA256.hexdigest(files.map { |file| File.read(File.join(root, file)) }.join("\0"))
    end
  end

  # view: the PiBoardView. urls: the paths of its data (PiBoardUrls).
  def initialize(view, urls)
    @view = view
    @urls = urls
  end

  def to_s
    @to_s ||= ActiveSupport::Cache.expand_cache_key(['pi_board/state', @view.project.id, @view.to_params, view_digest])
  end

  private

  # What the state depends on beyond the board's data: the user's language and
  # day, their permissions, the plugin settings and the names Redmine shows
  # (statuses, priorities, people, iterations), which can change without any
  # issue changing. The parts and their order make the key: changing them
  # invalidates every state kept.
  def view_digest
    Digest::SHA256.hexdigest((user_parts + redmine_parts).to_json)
  end

  # The user's language, day and formats, the paths, and what they may see.
  def user_parts
    [current_language, User.current.today, Setting.date_format, Setting.user_format, @urls.script_name,
     User.current.admin?, User.current.projects_by_role.map { |role, projects| [role.id, projects.map(&:id).sort] }.sort,
     personal_view]
  end

  # What the roles allow (it can change without any issue changing), the plugin
  # settings, the names Redmine shows, and the version of the plugin and its code.
  def redmine_parts
    [Role.order(:id).pluck(:id, :permissions, :issues_visibility),
     @view.context.settings.to_h, IssueStatus.pluck(:id, :name, :is_closed),
     IssuePriority.pluck(:id, :name, :is_default), User.maximum(:updated_on),
     @view.context.pis.map { |pi| pi.iterations.map { |iteration| [iteration.id, iteration.name, iteration.dates] } },
     Redmine::Plugin.find(:redmine_pi_board).version, self.class.code_digest]
  end

  # The user's id where they see other issues than people with the same roles,
  # otherwise nil, so those people share the state. Redmine shows an issue only
  # to its author and assignee (and their groups) under a role that sees "own"
  # issues, and a private issue so under the default visibility
  # (Issue.visible_condition); administrators see everything. Besides its own
  # projects the board shows dependency partners and absences of other
  # projects, so their projects count too. With "Edit own issues" alone only
  # the author may change an absence (Issue#attributes_editable?), which the
  # absences' edit controls show.
  def personal_view
    return if User.current.admin?

    board_projects = @view.grid.scope.projects.to_a
    absences = absence_projects
    projects = (board_projects + partner_projects(board_projects) + absences).uniq
    visibilities = projects.flat_map { |project| User.current.roles_for_project(project) }.map(&:issues_visibility).uniq
    private_issues = visibilities.include?('default') && Issue.where(project_id: projects.map(&:id), is_private: true).exists?
    User.current.id if visibilities.include?('own') || private_issues || own_absence_edits?(absences)
  end

  # The projects outside the board with an issue at the end of one of its dependencies.
  def partner_projects(board_projects)
    Project.where(id: @view.grid.dependency_ends.where.not(project_id: board_projects.map(&:id)).select(:project_id)).to_a
  end

  # The projects with absences of the board's people, if the board shows absences.
  def absence_projects
    tracker_ids = @view.context.settings.absence_tracker_ids
    return [] if tracker_ids.empty?

    absences = Issue.where(tracker_id: tracker_ids, assigned_to_id: @view.context.people.map(&:id))
    Project.where(id: absences.select(:project_id)).to_a
  end

  # Whether a role of the user may edit only their own issues in a project with absences.
  def own_absence_edits?(absence_projects)
    roles = absence_projects.flat_map { |project| User.current.roles_for_project(project) }
    roles.any? { |role| role.allowed_to?(:edit_own_issues) && !role.allowed_to?(:edit_issues) }
  end
end
