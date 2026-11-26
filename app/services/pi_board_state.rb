# frozen_string_literal: true

# The board's state, updated by changes (PB-909). Instead of building a board's
# data anew after every change, each Redmine process keeps the last state of
# each board view (one per user's permissions, language and view) in memory
# (PiBoardStateStore), numbered with the change log (PiBoardChange). A refresh
# applies the changes since that number: only the parts a change affects are
# built again, from the complete lanes, cells and dependency partners they
# depend on, and merged into the state. A board then gets only what changed
# since the version it shows.
#
# Redmine stays the only place of the plan, and issues also change outside the
# board, sometimes without callbacks. So the state is rebuilt whenever it cannot
# be sure: when the logged changes do not explain every card that changed, when
# anything but cards and dependencies changed (iterations, lanes, features,
# capacities, absences), when the lanes would change, when a change affects
# much of the board, before the PI starts (the PI backlog then lists the
# previous PI's tasks) and at least every REBUILD_AFTER.
#
# Every part is built for the state's own user, with their permissions; the
# change log only says which issue changed and never reaches the browser.
# A build of the board's data (PiBoardDataHelper) needs a view context for its
# URLs, texts and the HTML of the panels: each build gets a fresh one with the
# assigns of its board view (IAEDP-165), so what the helpers keep for one grid
# never reaches another. Full builds and updates are instrumented as
# "build.pi_board" and "update.pi_board" (ActiveSupport::Notifications).
class PiBoardState
  include Redmine::I18n

  REBUILD_AFTER = 5.minutes
  # More changes than this at once are cheaper to rebuild.
  MAX_CHANGES = 200
  # A change that needs more than this share of the board (and more cards than
  # SMALL) is cheaper to rebuild; a small board is always updated.
  MAX_SHARE = 0.4
  SMALL = 200
  # Updates a board can catch up with; one further behind gets the whole board.
  HISTORY = 100
  # After an update by logged changes, how long its check of what the log does
  # not record (Grid#stamp_parts: capacities, absences, iterations, ...) also
  # answers the other refreshes of the same board view. With live updates every
  # open board refreshes within two seconds of a change; one check instead of
  # one each keeps them from queueing on the server. Other refreshes check for
  # themselves, as before.
  CHECK_SHARED_FOR = 2.seconds

  # A digest of the plugin's server code, read once per process: a state made by
  # an older version of the code is never served after an update, even when the
  # version number stays the same (e.g. on a test server). Following the Rails
  # caching guide (key-based expiration), a key that no longer matches simply
  # misses, so nothing is ever deleted.
  def self.code_digest
    @code_digest ||= begin
      root = File.expand_path('../..', __dir__)
      files = Dir.glob(%w[init.rb app/**/*.{rb,erb} lib/**/*.rb config/**/*.{rb,yml}], base: root).sort
      Digest::SHA256.hexdigest(files.map { |file| File.read(File.join(root, file)) }.join("\0"))
    end
  end

  # The state of a board view as a controller sees it: builds in view contexts
  # of the controller, kept while the controller caches.
  def self.for(controller, view)
    contexts = ->(board_view) { controller.view_context_class.new(controller.lookup_context, board_view.assigns, controller) }
    new(view, contexts, caching: controller.perform_caching, cache: controller.cache_store)
  end

  # view: the PiBoardView. contexts: a view context with the assigns of a board view.
  def initialize(view, contexts, caching:, cache:)
    @view = view
    @contexts = contexts
    @caching = caching
    @cache = cache
    @project, @context, @permissions, @pi, @lanes = view.project, view.context, view.permissions, view.pi, view.lanes
    @lane_filter, @card_filter, @grid = view.lane_filter, view.card_filter, view.grid
    @features, @plan_check = view.features, view.plan_check
  end

  # The current state of this board view: { version:, data:, ... }.
  def current
    return build_state unless @caching

    key = self.key
    state = PiBoardStateStore.read(key)
    # Most checks find nothing new: they need no lock, so they never wait (with
    # a database connection) behind another request's update.
    return state if state && unchanged?(state)

    PiBoardStateStore.locked(key) do
      state = PiBoardStateStore.read(key)
      # Another refresh of this view may have brought it up to date meanwhile.
      next state if state && unchanged?(state)

      updated = update(state)
      PiBoardStateStore.write(key, updated) unless updated.equal?(state)
      # Brought to logged changes: the other boards are about to refresh as well.
      PiBoardStateStore.updated(key, updated[:version]) if state && updated[:version] != state[:version]
      updated
    end
  end

  # What a board showing a version needs: nil if nothing changed, the changed
  # parts if the state can tell them, otherwise the whole data. A version is the
  # build it started from and the number of the last change applied, e.g.
  # "3f2a91c04b7e-1042": after a rebuild (another build) the board gets it whole.
  def self.answer(state, version)
    build, number = version.to_s.split('-', 2)
    number = Integer(number, exception: false)
    return state[:data] unless build == state[:build] && number&.between?(state[:since], state[:version])
    return if number == state[:version]

    delta(state, state[:history].select { |step| step[:version] > number })
  end

  # The parts that changed in these steps, as the board's refresh sends them.
  def self.delta(state, steps)
    data = state[:data]
    cards = steps.flat_map { |step| step[:cards] }.uniq.index_with { |id| data[:cards][id] }
    rows = data[:rows].index_by { |row| row[:key] }
    parts = steps.flat_map { |step| step[:parts] }.uniq
    { version: data[:version],
      delta: { cards: cards,
               cells: steps.flat_map { |step| step[:cells] }.uniq.filter_map { |key, col| rows[key] && [key, col, rows[key][:cells][col]] },
               loads: steps.flat_map { |step| step[:loads] }.uniq.filter_map { |key, col| rows[key] && [key, col, rows[key][:loads][col]] },
               backlog: (data[:backlog] if parts.include?(:backlog)),
               dependency_pairs: (data[:dependency_pairs] if parts.include?(:dependency_pairs)),
               panels: (data[:panels] if parts.include?(:panels)) }.compact }
  end
  private_class_method :delta

  # Where the state of this view is kept (PiBoardStateStore), also the name of
  # its compressed data in Redmine's cache.
  def key
    @key ||= ActiveSupport::Cache.expand_cache_key(
      ['pi_board/state', @project.id, @pi.name, @lanes, @lane_filter&.to_params, @card_filter&.to_params, view_digest]
    )
  end

  # The data of a state as JSON, escaped for HTML as well, so the page can carry
  # it in a script element; it stays valid JSON.
  def self.json(state)
    ERB::Util.json_escape(state[:data].to_json).html_safe
  end

  # The same compressed with gzip, made once per version of the board: every
  # board that is behind gets it after a rebuild. A large board's data is about
  # 2 MB; compressing it for every board that refreshes cost more than reading it.
  def gzip(state)
    return Zlib.gzip(self.class.json(state)) unless @caching

    @cache.fetch(['pi_board/full', key, state[:version], state[:built_at].to_f]) { Zlib.gzip(self.class.json(state)) }
  end

  private

  def unchanged?(state)
    fresh?(state) && PiBoardChange.since(state[:version], projects).first.empty? && checks_unchanged?(state)
  end

  # Whether what the change log does not record is as in the state: checked by
  # this request, or by the update of this state within CHECK_SHARED_FOR.
  def checks_unchanged?(state)
    PiBoardStateStore.updated_after?(key, state[:version], CHECK_SHARED_FOR.ago) || @grid.stamp_parts == state[:checks]
  end

  def fresh?(state)
    state[:built_at] >= REBUILD_AFTER.ago && !@grid.expected_spillovers?
  end

  def update(state)
    return build_state if state.nil? || !fresh?(state)

    ids, version = PiBoardChange.since(state[:version], projects)
    checks = @grid.stamp_parts
    return state if ids.empty? && checks == state[:checks]
    return build_state if ids.empty? || ids.size > MAX_CHANGES || checks[:rest] != state[:checks][:rest]

    versions = @grid.versions
    return build_state unless explained?(state[:versions], versions, ids)

    apply(state.merge(versions: versions), ids, version, checks) || build_state
  end

  # A full build at the latest change, taken first: a change made meanwhile is
  # applied once more by the next update, which does no harm.
  def build_state
    version = PiBoardChange.latest
    build = ActiveSupport::Notifications.instrument('build.pi_board', project: @project.id) { build_of(@view) }
    # Named by what it shows: a rebuild of the same board is the same build.
    name = @grid.stamp.first(12)
    build.merge(build: name, version: version, checks: @grid.stamp_parts, versions: @grid.versions, built_at: Time.current,
                since: version, history: [], data: build[:data].merge(version: "#{name}-#{version}"))
  end

  def projects
    @projects ||= PiBoardScope.new(@project).projects.ids
  end

  # Whether the logged changes explain every card and dependency that changed
  # since the state: a change made without the log (Redmine also changes issues
  # without callbacks) or logged late (its entry committed after a later one's)
  # leaves a card changed that is not among them, and the board is rebuilt. A
  # dependency needs one of its issues logged: Redmine removes the dependencies
  # of a deleted issue without callbacks, and the update reaches the other issue
  # through the dependency (#apply).
  def explained?(before, now, ids)
    ids = ids.to_set
    cards = (before[:cards].keys | now[:cards].keys).reject { |id| before[:cards][id] == now[:cards][id] }
    relations = (before[:relations].keys | now[:relations].keys).reject { |id| before[:relations][id] == now[:relations][id] }
    cards.all? { |id| ids.include?(id) } &&
      relations.all? { |id| ids.intersect?(before[:relations][id] || now[:relations][id]) }
  end

  # The state after the changes of these issues, or nil if they need a rebuild.
  def apply(state, ids, version, checks)
    index = state[:index]
    now = part_build(ids)[:index]
    removed = (ids & index.keys) - now.keys
    after = index.except(*removed).merge(now)
    return unless same_rows?(state[:data], after)

    changed = (ids & (index.keys + now.keys)).to_set
    entries = changed.flat_map { |id| [index[id], now[id]].compact }
    lanes = entries.filter_map { |entry| [entry[:person], entry[:iteration]] if entry[:person] && entry[:iteration] }.to_set
    affected = changed | after.select { |_, entry| lanes.include?([entry[:person], entry[:iteration]]) }.keys
    affected |= (affected.flat_map { |id| (after[id] || index[id])&.dig(:partners) || [] } & after.keys)
    # Cards with a dependency on a changed issue, also one that is not on the board or is deleted.
    affected |= after.select { |_, entry| entry[:partners].intersect?(ids) }.keys
    needed = needed(after, affected, entries)
    return if needed.size > SMALL && needed.size > after.size * MAX_SHARE

    ActiveSupport::Notifications.instrument('update.pi_board', project: @project.id, changes: ids.size, cards: needed.size) do
      part = part_build(needed, rows(after))
      merge(state, part, after, affected, removed, entries, version, checks)
    end
  end

  # The cards the parts a change affects are built from: the affected cards with
  # the complete lanes of theirs and of their dependency partners (forecasts and
  # warnings), the complete cells and team loads they were and are in, all tasks
  # of their PI-Features (feature panel, PI backlog) and the PI backlog itself.
  def needed(after, affected, entries)
    partners = affected.flat_map { |id| after[id]&.dig(:partners) || [] } & after.keys
    lanes = (affected.to_a + partners).filter_map { |id| (entry = after[id]) && [entry[:person], entry[:iteration]] }.to_set
    cells = entries.filter_map { |entry| [entry[:team], entry[:iteration]] if entry[:iteration] }.to_set
    lane_teams = entries.filter_map { |entry| [entry[:lane_team], entry[:iteration]] if entry[:iteration] }.to_set
    features = entries.filter_map { |entry| entry[:parent] }.to_set
    backlog = entries.any? { |entry| entry[:iteration].nil? }
    after.filter_map do |id, entry|
      id if affected.include?(id) || lanes.include?([entry[:person], entry[:iteration]]) ||
            cells.include?([entry[:team], entry[:iteration]]) || lane_teams.include?([entry[:lane_team], entry[:iteration]]) ||
            features.include?(entry[:parent]) || (backlog && entry[:iteration].nil?)
    end
  end

  # A build of the given cards only, as the user of this request; with the rows
  # of the whole board, so every row of the board is in it.
  def part_build(ids, rows = {})
    build_of(PiBoardView.new(@project, params, permissions: @permissions, current_pi: false, card_ids: ids.to_a, rows: rows))
  end

  # The rows of the board with the cards where the index says they are.
  def rows(index)
    planned = index.values.select { |entry| entry[:iteration] }
    { lanes: planned.map { |entry| [entry[:lane_team], entry[:person]] }.uniq,
      no_team: planned.any? { |entry| entry[:team].nil? } }
  end

  def params
    { pi: @pi.name, lanes: @lanes }.merge(@lane_filter.to_params).merge(@card_filter.to_params)
  end

  # Whether the lanes (people) or team rows the board shows stay the same with
  # the cards where they are after the change.
  def same_rows?(data, index)
    rows = rows(index)
    expected = if @lanes == 'people'
                 PiBoardGrid.lane_groups_of(@context, rows[:lanes], @lane_filter.everyone?).flat_map do |group|
                   lanes = group.lanes.select { |lane| @lane_filter.show?(lane) }
                   lanes.empty? ? [] : ["group:#{group.team&.id}"] + lanes.map { |lane| "lane:#{lane.team&.id}:#{lane.principal&.id}" }
                 end
               else
                 teams = @context.teams + (rows[:no_team] ? [nil] : [])
                 teams.select { |team| @lane_filter.show_team?(team) }.map { |team| "team:#{team&.id}" }
               end
    expected == data[:rows].pluck(:key)
  end

  def merge(state, part, index, affected, removed, entries, version, checks)
    data = state[:data].merge(cards: state[:data][:cards].dup, rows: state[:data][:rows].map(&:dup),
                              version: "#{state[:build]}-#{version}")
    step = { version: version, cards: (affected.to_a + removed).uniq, cells: [], loads: [], parts: [] }
    (affected.to_a + removed).each do |id|
      card = part[:data][:cards][id]
      card ? data[:cards][id] = card : data[:cards].delete(id)
    end
    merge_rows(data, part[:data], entries, step)
    features = entries.filter_map { |entry| entry[:parent] }.uniq
    feature_items = merge_features(state[:feature_items], part[:feature_items], features)
    plan_check_items = merge_findings(state[:plan_check_items], part[:plan_check_items], affected, entries, features)
    merge_backlog(data, part[:data], feature_items, entries, features, step)
    pairs = data[:dependency_pairs].reject { |pair| affected.include?(pair[0]) || affected.include?(pair[1]) } +
            part[:data][:dependency_pairs].select { |pair| affected.include?(pair[0]) || affected.include?(pair[1]) }
    pairs.sort_by! { |pair| pair.first(2) }
    step[:parts] << :dependency_pairs unless pairs == data[:dependency_pairs]
    data[:dependency_pairs] = pairs
    panels = { features: (helpers.pi_board_features_panel(feature_items) if @features),
               plan_check: (helpers.pi_board_plan_check_panel(plan_check_items) if @plan_check) }
    step[:parts] << :panels unless panels == data[:panels]
    data[:panels] = panels
    data[:stamp] = @grid.stamp
    history = state[:history] + [step]
    dropped = history.shift(history.size - HISTORY) if history.size > HISTORY
    state.merge(version: version, data: data, index: index.merge(part[:index].slice(*index.keys)), checks: checks,
                feature_items: feature_items, plan_check_items: plan_check_items, history: history,
                since: dropped ? dropped.last[:version] : state[:since])
  end

  # The cells and team loads the changed cards were and are in.
  def merge_rows(data, part, entries, step)
    columns = data[:columns].pluck(:id)
    part_rows = part[:rows].index_by { |row| row[:key] }
    rows = data[:rows].index_by { |row| row[:key] }
    entries.select { |entry| entry[:iteration] }.each do |entry|
      col = columns.index(entry[:iteration])
      next unless col

      cell_key = @lanes == 'people' ? "lane:#{entry[:lane_team]}:#{entry[:person]}" : "team:#{entry[:team]}"
      [[cell_key, :cells, step[:cells]], (["group:#{entry[:lane_team]}", :loads, step[:loads]] if @lanes == 'people')].compact
        .each do |key, field, changes|
          row = rows[key]
          next unless row && part_rows[key]

          row[field] = row[field].dup
          row[field][col] = part_rows[key][field][col]
          changes << [key, col] unless changes.include?([key, col])
        end
    end
  end

  def merge_features(items, part_items, features)
    items = items.dup
    features.each { |id| part_items[id] ? items[id] = part_items[id] : items.delete(id) }
    items
  end

  # Findings of the affected cards, the cells and people they were and are in,
  # and of the PI-Features; the others stay.
  def merge_findings(items, part_items, affected, entries, features)
    issues = affected.to_set | features
    teams = entries.filter_map { |entry| [@lanes == 'people' ? entry[:lane_team] : entry[:team], entry[:iteration]] if entry[:iteration] }.to_set
    people = entries.filter_map { |entry| [entry[:person], entry[:iteration]] if entry[:person] && entry[:iteration] }.to_set
    mine = lambda do |item|
      case item[:kind]
      when :team_over then teams.include?([item[:team], item[:iteration]])
      when :person_over then people.include?([item[:person], item[:iteration]])
      when :undated_absence then false
      # Any task counts, also one that is not on the board (closed, another PI), and a
      # deleted issue no longer tells its feature: the few PI-Features are checked anew.
      when :no_tasks then true
      else issues.include?(item[:issue])
      end
    end
    items.reject { |_, item| mine.call(item) }.merge(part_items.select { |_, item| mine.call(item) })
  end

  # The groups of the PI backlog of the changed cards' PI-Features, and the
  # group of tasks without one, in the order of the feature panel.
  def merge_backlog(data, part, feature_items, entries, features, step)
    return unless data[:backlog] && part[:backlog]

    touched = features.to_set
    touched << nil if entries.any? { |entry| entry[:iteration].nil? }
    groups = data[:backlog][:groups].index_by { |group| group[:feature]&.dig(:id) }
    part_groups = part[:backlog][:groups].index_by { |group| group[:feature]&.dig(:id) }
    touched.each { |id| part_groups[id] ? groups[id] = part_groups[id] : groups.delete(id) }
    ordered = groups.except(nil).values.sort_by { |group| feature_items.dig(group[:feature][:id], :order) || [Float::INFINITY] }
    ordered << groups[nil] if groups[nil]
    backlog = data[:backlog].merge(groups: ordered)
    step[:parts] << :backlog unless backlog == data[:backlog]
    data[:backlog] = backlog
  end

  # A full build of a board view, in a view context of its own.
  def build_of(view)
    @contexts.call(view).pi_board_build(view.grid)
  end

  # A view context of this board view, for the HTML of the panels.
  def helpers
    @helpers ||= @contexts.call(@view)
  end

  # What the state depends on beyond the board's data: the user's language and
  # day, their permissions, the plugin settings and the names Redmine shows
  # (statuses, priorities, people, iterations), which can change without any
  # issue changing.
  def view_digest
    Digest::SHA256.hexdigest(
      [current_language, User.current.today, Setting.date_format, Setting.user_format,
       User.current.admin?, User.current.projects_by_role.map { |role, projects| [role.id, projects.map(&:id).sort] }.sort,
       personal_view,
       # What the roles allow can change without any issue changing (PB-908).
       Role.order(:id).pluck(:id, :permissions, :issues_visibility),
       Setting.plugin_redmine_pi_board, IssueStatus.pluck(:id, :name, :is_closed),
       IssuePriority.pluck(:id, :name, :is_default), User.maximum(:updated_on),
       @context.pis.map { |pi| pi.iterations.map { |iteration| [iteration.id, iteration.name, iteration.dates] } },
       Redmine::Plugin.find(:redmine_pi_board).version, self.class.code_digest].to_json
    )
  end

  # The user's id where they see other issues than people with the same roles,
  # otherwise nil, so those people share the state. Redmine shows an issue only
  # to its author and assignee (and their groups) under a role that sees "own"
  # issues, and a private issue so under the default visibility
  # (Issue.visible_condition); administrators see everything.
  def personal_view
    return if User.current.admin?

    projects = PiBoardScope.new(@project).projects.to_a
    visibilities = projects.flat_map { |project| User.current.roles_for_project(project) }.map(&:issues_visibility).uniq
    private_issues = visibilities.include?('default') && Issue.where(project_id: projects.map(&:id), is_private: true).exists?
    User.current.id if visibilities.include?('own') || private_issues
  end
end
