# frozen_string_literal: true

# Who shares the state of a board view (PiBoardStateStore): one key per view and per everything its data depends on
# beyond the board's data, which is the user's rights, language and day. Whoever sees other issues, may do something
# else or reads another language gets a key and a state of their own. The rights are looked up for each key, so a
# state is never given to someone who lost them.
#
# What the user's roles allow is not worked out here but named: people with the same roles in the same projects see and
# may do the same, except for private issues, which only some of them see, and under roles that are about own issues.
class PiBoardStateKey
  include Redmine::I18n

  # What of a role decides what its members see and may do, as it is in the database.
  ROLE = %w[id permissions issues_visibility users_visibility settings].freeze

  # A digest of the plugin's server code, read once per process: a state made by
  # an older version of the code is never served after an update.
  def self.code_digest
    @code_digest ||= begin
      root = File.expand_path('../..', __dir__)
      files = Dir.glob(%w[init.rb app/**/*.{rb,erb} lib/**/*.rb config/**/*.{rb,yml}], base: root).sort
      Digest::SHA256.hexdigest(files.map { |file| File.read(File.join(root, file)) }.join("\0"))
    end
  end

  # The projects whose roles count: the board's active ones and the others the board shows something of.
  def self.projects(project, beyond_roles, settings = PiBoardSettings.for(project))
    others = beyond_roles.filter_map { |kind, id| id if kind == :project } << settings.absence_project&.id
    PiBoardScope.projects_of(project).or(Project.where(id: others.compact))
  end

  # Which roles see the board's custom fields that not all of them see.
  def self.hidden_fields(settings) = settings.hidden_fields.values.map { |field| [field.id, field.role_ids.sort] }

  attr_reader :beyond_roles

  # view: the PiBoardView. urls: the paths of its data (PiBoardUrls). beyond_roles: what the roles in the board's
  # projects do not decide on (PiBoardSnapshot#beyond_roles), as far as it is known.
  def initialize(view, urls, beyond_roles)
    @view = view
    @urls = urls
    @beyond_roles = beyond_roles
    @user = User.current
  end

  def to_s
    @to_s ||= Digest::SHA256.hexdigest([*view_parts, *user_parts, *rights].to_json)
  end

  # Whether the key follows from the roles of the user and the private issues of the board alone, which can be looked
  # up for many people together (PiBoardRights).
  def shared? = !own_only? && visible_people.nil?

  private

  def view_parts
    [@view.project.id, @view.pi&.name, @view.lanes, @view.lane_filter.everyone?, settings.to_h, self.class.code_digest]
  end

  def user_parts
    [current_language, @user.today, Setting.date_format, Setting.user_format, @urls.script_name]
  end

  def rights
    [@user.admin?, @user.logged?, places, roles.transform_values { |roles| roles.map(&:id).sort },
     roles.values.flatten.uniq(&:id).sort_by(&:id).map { |role| role.attributes_before_type_cast.values_at(*ROLE) },
     ([@user.id, *@user.group_ids.sort] if own_only?), visible_people, visible_private_issues,
     self.class.hidden_fields(settings)]
  end

  def settings = @view.context.settings
  def projects = @projects ||= @view.scope.projects.ids

  # The .projects: in a closed one nobody may change anything.
  def places = @places ||= self.class.projects(@view.project, beyond_roles, settings).order(:id).pluck(:id, :status, :is_public)

  # The user's roles there, { project id => [role, ...] }: those of their membership or, in a public project, those
  # Redmine gives everybody.
  def roles
    @roles ||= places.to_h do |id, _, open_to_all|
      mine = @user.project_ids_by_role.select { |_, ids| ids.include?(id) }.keys
      [id, mine.empty? && open_to_all ? [@user.builtin_role] : mine]
    end
  end

  # Whether a role sees or changes only the user's own issues. Changing them matters for absences, which the board
  # lets people edit.
  def own_only?
    return false if @user.admin?

    absences = settings.absence_tracker_ids.any?
    roles.values.flatten.any? do |role|
      role.issues_visibility == 'own' || (absences && role.allowed_to?(:edit_own_issues) && !edits_all?(role))
    end
  end

  def edits_all?(role) = role.allowed_to?(:edit_issues) && role.permissions_all_trackers?(:edit_issues)

  # The people of the board the user sees, if not all: Redmine shows everybody at least the members of the projects
  # they see, and they see those they have a role in.
  def visible_people
    @view.scope.members.ids.sort unless @user.admin? || roles.values_at(*projects).all?(&:any?)
  end

  # The private issues of the board the user sees: under Redmine's default visibility only their author and assignee do.
  def visible_private_issues
    ids = beyond_roles.filter_map { |kind, id| id if kind == :issue }
    ids.empty? ? ids : Issue.visible.where(id: ids).order(:id).ids
  end
end
