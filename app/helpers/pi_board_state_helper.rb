# frozen_string_literal: true

# The board's state, updated by changes (PB-909). Instead of building a board's
# data anew after every change, the server keeps the last state of each board
# view (one per user's permissions, language and view) in the process
# (PiBoardStateStore), numbered with the change log (PiBoardChange). A refresh applies the changes
# since that number: only the parts a change affects are built again, from the
# complete lanes, cells and dependency partners they depend on, and merged into
# the state. A board then gets only what changed since the version it shows.
#
# Redmine stays the only place of the plan, and issues also change outside the
# board, sometimes without callbacks. So the state is rebuilt whenever it cannot
# be sure: when the board's stamp changed without a recorded change, when
# anything but cards and dependencies changed (iterations, lanes, features,
# capacities, absences), when the lanes would change, when a change affects
# much of the board, before the PI starts (the PI backlog then lists the
# previous PI's tasks) and at least every REBUILD_AFTER.
#
# Every part is built for the state's own user, with their permissions; the
# change log only says which issue changed and never reaches the browser.
# Full builds and updates are instrumented as "build.pi_board" and
# "update.pi_board" (ActiveSupport::Notifications), e.g. for logging.
module PiBoardStateHelper
  REBUILD_AFTER = 5.minutes
  # More changes than this at once are cheaper to rebuild.
  MAX_CHANGES = 200
  # A change that needs more than this share of the board (and more cards than
  # SMALL) is cheaper to rebuild; a small board is always updated.
  MAX_SHARE = 0.4
  SMALL = 200
  # Updates a board can catch up with; one further behind gets the whole board.
  HISTORY = 100
  # What the helpers keep for one grid; another grid needs its own.
  PI_BOARD_GRID_MEMOS = [:@pi_board_tags, :@pi_board_feature_entries, :@pi_board_planned_by_parent].freeze

  # The current state of this board view: { version:, data:, ... }.
  def pi_board_state
    return pi_board_state_build unless controller.perform_caching

    key = ActiveSupport::Cache.expand_cache_key(pi_board_state_key)
    state = PiBoardStateStore.read(key)
    # Most checks find nothing new: they need no lock, so they never wait (with
    # a database connection) behind another request's update.
    return state if state && pi_board_state_unchanged?(state)

    PiBoardStateStore.locked(key) do
      state = PiBoardStateStore.read(key)
      updated = pi_board_state_update(state)
      PiBoardStateStore.write(key, updated) unless updated.equal?(state)
      updated
    end
  end

  # What a board showing a version needs: nil if nothing changed, the changed
  # parts if the state can tell them, otherwise the whole data. A version is the
  # build it started from and the number of the last change applied, e.g.
  # "3f2a91c04b7e-1042": after a rebuild (another build) the board gets it whole.
  def pi_board_state_answer(state, version)
    build, number = version.to_s.split('-', 2)
    number = Integer(number, exception: false)
    return state[:data] unless build == state[:build] && number&.between?(state[:since], state[:version])
    return if number == state[:version]

    pi_board_state_delta(state, state[:history].select { |step| step[:version] > number })
  end

  private

  def pi_board_state_key
    ['pi_board/state', @project.id, @pi.name, @lanes, @lane_filter&.to_params, @card_filter&.to_params, pi_board_view_digest]
  end

  def pi_board_state_unchanged?(state)
    pi_board_state_fresh?(state) && PiBoardChange.since(state[:version], pi_board_state_projects).first.empty? &&
      @grid.stamp_parts == state[:checks]
  end

  def pi_board_state_fresh?(state)
    state[:built_at] >= REBUILD_AFTER.ago && !@grid.expected_spillovers?
  end

  def pi_board_state_update(state)
    return pi_board_state_build if state.nil? || !pi_board_state_fresh?(state)

    ids, version = PiBoardChange.since(state[:version], pi_board_state_projects)
    checks = @grid.stamp_parts
    return state if ids.empty? && checks == state[:checks]
    return pi_board_state_build if ids.empty? || ids.size > MAX_CHANGES || checks[:rest] != state[:checks][:rest]

    versions = @grid.versions
    return pi_board_state_build unless pi_board_state_explained?(state[:versions], versions, ids)

    pi_board_state_apply(state.merge(versions: versions), ids, version, checks) || pi_board_state_build
  end

  # A full build at the latest change, taken first: a change made meanwhile is
  # applied once more by the next update, which does no harm.
  def pi_board_state_build
    version = PiBoardChange.latest
    build = ActiveSupport::Notifications.instrument('build.pi_board', project: @project.id) { pi_board_build(@grid) }
    # Named by what it shows: a rebuild of the same board is the same build.
    name = @grid.stamp.first(12)
    build.merge(build: name, version: version, checks: @grid.stamp_parts, versions: @grid.versions, built_at: Time.current,
                since: version, history: [], data: build[:data].merge(version: "#{name}-#{version}"))
  end

  def pi_board_state_projects
    @pi_board_state_projects ||= PiBoardScope.new(@project).projects.ids
  end

  # Whether the logged changes explain every card and dependency that changed
  # since the state: a change made without the log (Redmine also changes issues
  # without callbacks) or logged late (its entry committed after a later one's)
  # leaves a card changed that is not among them, and the board is rebuilt. A
  # dependency needs one of its issues logged: Redmine removes the dependencies
  # of a deleted issue without callbacks, and the update reaches the other issue
  # through the dependency (#pi_board_state_apply).
  def pi_board_state_explained?(before, now, ids)
    ids = ids.to_set
    cards = (before[:cards].keys | now[:cards].keys).reject { |id| before[:cards][id] == now[:cards][id] }
    relations = (before[:relations].keys | now[:relations].keys).reject { |id| before[:relations][id] == now[:relations][id] }
    cards.all? { |id| ids.include?(id) } &&
      relations.all? { |id| ids.intersect?(before[:relations][id] || now[:relations][id]) }
  end

  # The state after the changes of these issues, or nil if they need a rebuild.
  def pi_board_state_apply(state, ids, version, checks)
    index = state[:index]
    now = pi_board_state_part_build(ids)[:index]
    removed = (ids & index.keys) - now.keys
    after = index.except(*removed).merge(now)
    return unless pi_board_state_same_rows?(state[:data], after)

    changed = (ids & (index.keys + now.keys)).to_set
    entries = changed.flat_map { |id| [index[id], now[id]].compact }
    lanes = entries.filter_map { |entry| [entry[:person], entry[:iteration]] if entry[:person] && entry[:iteration] }.to_set
    affected = changed | after.select { |_, entry| lanes.include?([entry[:person], entry[:iteration]]) }.keys
    affected |= (affected.flat_map { |id| (after[id] || index[id])&.dig(:partners) || [] } & after.keys)
    # Cards with a dependency on a changed issue, also one that is not on the board or is deleted.
    affected |= after.select { |_, entry| entry[:partners].intersect?(ids) }.keys
    needed = pi_board_state_needed(after, affected, entries)
    return if needed.size > SMALL && needed.size > after.size * MAX_SHARE

    ActiveSupport::Notifications.instrument('update.pi_board', project: @project.id, changes: ids.size, cards: needed.size) do
      part = pi_board_state_part_build(needed, pi_board_state_rows(after))
      pi_board_state_merge(state, part, after, affected, removed, entries, version, checks)
    end
  end

  # The cards the parts a change affects are built from: the affected cards with
  # the complete lanes of theirs and of their dependency partners (forecasts and
  # warnings), the complete cells and team loads they were and are in, all tasks
  # of their PI-Features (feature panel, PI backlog) and the PI backlog itself.
  def pi_board_state_needed(after, affected, entries)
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
  def pi_board_state_part_build(ids, rows = {})
    view = PiBoardView.new(@project, pi_board_state_params, permissions: @permissions, current_pi: false,
                                                            card_ids: ids.to_a, rows: rows)
    pi_board_with_view(view) { pi_board_build(view.grid) }
  end

  # The rows of the board with the cards where the index says they are.
  def pi_board_state_rows(index)
    planned = index.values.select { |entry| entry[:iteration] }
    { lanes: planned.map { |entry| [entry[:lane_team], entry[:person]] }.uniq,
      no_team: planned.any? { |entry| entry[:team].nil? } }
  end

  def pi_board_state_params
    { pi: @pi.name, lanes: @lanes }.merge(@lane_filter.to_params).merge(@card_filter.to_params)
  end

  # Runs the block with the instance variables of another board view.
  def pi_board_with_view(view)
    names = view.assigns.keys.map { |name| :"@#{name}" } + PI_BOARD_GRID_MEMOS
    saved = names.index_with { |name| instance_variable_get(name) }
    PI_BOARD_GRID_MEMOS.each { |name| instance_variable_set(name, nil) }
    view.assigns.each { |name, value| instance_variable_set(:"@#{name}", value) }
    yield
  ensure
    saved&.each { |name, value| instance_variable_set(name, value) }
  end

  # Whether the lanes (people) or team rows the board shows stay the same with
  # the cards where they are after the change.
  def pi_board_state_same_rows?(data, index)
    rows = pi_board_state_rows(index)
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

  def pi_board_state_merge(state, part, index, affected, removed, entries, version, checks)
    data = state[:data].merge(cards: state[:data][:cards].dup, rows: state[:data][:rows].map(&:dup),
                              version: "#{state[:build]}-#{version}")
    step = { version: version, cards: (affected.to_a + removed).uniq, cells: [], loads: [], parts: [] }
    (affected.to_a + removed).each do |id|
      card = part[:data][:cards][id]
      card ? data[:cards][id] = card : data[:cards].delete(id)
    end
    pi_board_state_merge_rows(data, part[:data], entries, step)
    features = entries.filter_map { |entry| entry[:parent] }.uniq
    feature_items = pi_board_state_merge_features(state[:feature_items], part[:feature_items], features)
    plan_check_items = pi_board_state_merge_findings(state[:plan_check_items], part[:plan_check_items], affected, entries, features)
    pi_board_state_merge_backlog(data, part[:data], feature_items, entries, features, step)
    pairs = data[:dependency_pairs].reject { |pair| affected.include?(pair[0]) || affected.include?(pair[1]) } +
            part[:data][:dependency_pairs].select { |pair| affected.include?(pair[0]) || affected.include?(pair[1]) }
    pairs.sort_by! { |pair| pair.first(2) }
    step[:parts] << :dependency_pairs unless pairs == data[:dependency_pairs]
    data[:dependency_pairs] = pairs
    panels = { features: (pi_board_features_panel(feature_items) if @features),
               plan_check: (pi_board_plan_check_panel(plan_check_items) if @plan_check) }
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
  def pi_board_state_merge_rows(data, part, entries, step)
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

  def pi_board_state_merge_features(items, part_items, features)
    items = items.dup
    features.each { |id| part_items[id] ? items[id] = part_items[id] : items.delete(id) }
    items
  end

  # Findings of the affected cards, the cells and people they were and are in,
  # and of the PI-Features; the others stay.
  def pi_board_state_merge_findings(items, part_items, affected, entries, features)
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
  def pi_board_state_merge_backlog(data, part, feature_items, entries, features, step)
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

  # The parts that changed in these steps, as the board's refresh sends them.
  def pi_board_state_delta(state, steps)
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
end
