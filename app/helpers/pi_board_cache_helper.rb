# Caching of the board (PB-907, finding of PB-1003). Every change makes all
# open boards load their grid again, and building hundreds of cards is by far
# the most expensive part of it. Following the Rails caching guide (key-based
# expiration), the grid's data (PB-908), the plan check and the feature panel
# are cached under the board's change stamp, which already changes with every card,
# feature, iteration, lane, capacity, absence and dependency (PiBoardGrid#stamp).
# After a change only the first board renders again; the others get it from the
# cache. A new key simply misses, so nothing is ever deleted, and the cache store
# is Redmine's own (a file store shared by all processes by default).
module PiBoardCacheHelper
  RENDER_WAIT = 10 # seconds a request waits for another one rendering the same fragment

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

  # Like Rails' cache helper (same keys, template digest included), but when
  # several requests miss the same fragment at once, as after a change when the
  # open boards refresh, only one renders it; the others wait for its result
  # instead of rendering it again, which would multiply the work (PB-1003).
  # skip_digest: for a key used outside a template (the plugin's code digest in
  # pi_board_view_digest stands in for the template digest).
  def pi_board_cache(key, skip_digest: false, &block)
    return capture(&block) unless controller.perform_caching

    name = cache_fragment_name(key, skip_digest: skip_digest)
    html = controller.read_fragment(name)
    return html if html

    lock = ActiveSupport::Cache.expand_cache_key(name, 'pi_board/rendering')
    if controller.cache_store.write(lock, true, unless_exist: true, expires_in: RENDER_WAIT * 3)
      begin
        html = capture(&block)
        controller.write_fragment(name, html)
        return html
      ensure
        controller.cache_store.delete(lock)
      end
    end
    pi_board_wait_for_fragment(name) || capture(&block)
  end

  # The cached text of a key compressed with gzip (PB-908). The data of a large
  # board is about 2 MB; compressing it for every board that refreshes after a
  # change cost more than reading it, so it is compressed once per change. The
  # block gives the text (from pi_board_cache) when the compressed copy is missing.
  def pi_board_cache_gzip(key)
    return Zlib.gzip(yield) unless controller.perform_caching

    name = [cache_fragment_name(key, skip_digest: true), 'gzip']
    controller.read_fragment(name) || Zlib.gzip(yield).tap { |gzip| controller.write_fragment(name, gzip) }
  end

  # The cache key of a grid for this request: the stamp of what the user sees and
  # everything else its data depends on.
  def pi_board_grid_cache_key(grid)
    ['pi_board/grid', grid.stamp, @lanes, @lane_filter&.to_params, @card_filter&.to_params, pi_board_view_digest]
  end

  # The plan check and the feature panel follow from the same data as the grid,
  # and every board reloads them after each change too.
  def pi_board_plan_check_cache_key(plan_check)
    ['pi_board/plan_check', plan_check.grid.stamp, plan_check.people, @lanes, pi_board_view_digest]
  end

  def pi_board_features_cache_key(features)
    ['pi_board/features', features.grid.stamp, @pi&.name, pi_board_view_digest]
  end

  private

  def pi_board_wait_for_fragment(name)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + RENDER_WAIT
    until (html = controller.read_fragment(name)) || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.05
    end
    html
  end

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
