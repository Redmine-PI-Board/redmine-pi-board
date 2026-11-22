# frozen_string_literal: true

# What the board's caching builds on (PB-907, PB-908, PB-909): the board's state
# is kept per process (PiBoardStateStore) under a key made of the view and
# #pi_board_view_digest, and updated by changes (PiBoardStateHelper); the
# compressed data of a version is kept in Redmine's own cache store. Following
# the Rails caching guide (key-based expiration), a key that no longer matches
# simply misses, so nothing is ever deleted: a new version of the code, a changed
# role or setting gets a new key.
module PiBoardCacheHelper
  # A digest of the plugin's server code, read once per process: cached data made
  # by an older version of the code is never served after an update, even when
  # the version number stays the same (e.g. on a test server).
  def self.code_digest
    @code_digest ||= begin
      root = File.expand_path('../..', __dir__)
      files = Dir.glob(%w[init.rb app/**/*.{rb,erb} lib/**/*.rb config/**/*.{rb,yml}], base: root).sort
      Digest::SHA256.hexdigest(files.map { |file| File.read(File.join(root, file)) }.join("\0"))
    end
  end

  # The cached text of a key compressed with gzip (PB-908). The data of a large
  # board is about 2 MB; compressing it for every board that refreshes after a
  # change cost more than reading it, so it is compressed once per version. The
  # block gives the text when the compressed copy is missing.
  def pi_board_cache_gzip(key)
    return Zlib.gzip(yield) unless controller.perform_caching

    name = [cache_fragment_name(key, skip_digest: true), 'gzip']
    controller.read_fragment(name) || Zlib.gzip(yield).tap { |gzip| controller.write_fragment(name, gzip) }
  end

  private

  # What every cached part depends on beyond the board's data: the user's
  # language and day, their permissions, the plugin settings and the names
  # Redmine shows (statuses, priorities, people, iterations), which can change
  # without any issue changing. One short digest per request.
  def pi_board_view_digest
    @pi_board_view_digest ||= Digest::SHA256.hexdigest(
      [current_language, User.current.today, Setting.date_format, Setting.user_format,
       User.current.admin?, User.current.projects_by_role.map { |role, projects| [role.id, projects.map(&:id).sort] }.sort,
       pi_board_personal_view,
       # What the roles allow can change without any issue changing (PB-908).
       Role.order(:id).pluck(:id, :permissions, :issues_visibility),
       Setting.plugin_redmine_pi_board, IssueStatus.pluck(:id, :name, :is_closed),
       IssuePriority.pluck(:id, :name, :is_default), User.maximum(:updated_on),
       @context&.pis&.map { |pi| pi.iterations.map { |iteration| [iteration.id, iteration.name, iteration.dates] } },
       Redmine::Plugin.find(:redmine_pi_board).version, PiBoardCacheHelper.code_digest].to_json
    )
  end

  # The user's id where they see other issues than people with the same roles,
  # otherwise nil, so those people share the cached board. Redmine shows an issue
  # only to its author and assignee (and their groups) under a role that sees
  # "own" issues, and a private issue so under the default visibility
  # (Issue.visible_condition); administrators see everything.
  def pi_board_personal_view
    return if User.current.admin?

    projects = PiBoardScope.new(@project).projects.to_a
    visibilities = projects.flat_map { |project| User.current.roles_for_project(project) }.map(&:issues_visibility).uniq
    private_issues = visibilities.include?('default') && Issue.where(project_id: projects.map(&:id), is_private: true).exists?
    User.current.id if visibilities.include?('own') || private_issues
  end
end
