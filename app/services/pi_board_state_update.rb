# frozen_string_literal: true

# A board's state brought up to date by the logged changes of some issues
# (PiBoardState#update): instead of building the whole board again, only the
# parts these issues affect are built, from the complete lanes, cells and
# dependency partners they depend on, and merged into the state
# (PiBoardStateMerge). Whenever that cannot be right, #apply answers nil and the
# board is built again in full.
class PiBoardStateUpdate
  # A change that needs more than this share of the board (and more cards than
  # SMALL) is cheaper to rebuild; a small board is always updated.
  MAX_SHARE = 0.4
  SMALL = 200

  # What the changes of some issues do to a board. index: the card index after
  # them ({ id => { person:, lane_team:, team:, iteration:, parent:, partners: } },
  # PiBoardData). affected: the cards whose data changes. removed: the cards that
  # left the board. entries: the index entries of the changed cards, before and after.
  Change = Data.define(:index, :affected, :removed, :entries)

  # view: the PiBoardView. urls: the paths of its data (PiBoardUrls). state: the state to update.
  def initialize(view, urls, state)
    @view = view
    @urls = urls
    @state = state
  end

  # The state after the changes of these issues, at this version of the change
  # log and with these checks (PiBoardGrid#stamp_parts), or nil if they need a rebuild.
  def apply(ids, version, checks)
    versions = @view.grid.versions
    return unless explained?(@state[:versions], versions, ids)

    change = change_of(ids)
    needed = needed(change) if change
    return if needed.nil? || (needed.size > SMALL && needed.size > change.index.size * MAX_SHARE)

    ActiveSupport::Notifications.instrument('update.pi_board', project: @view.project.id, changes: ids.size, cards: needed.size) do
      part = part_build(needed, rows(change.index))
      PiBoardStateMerge.new(@view, @urls, @state.merge(versions: versions), part, change).state(version, checks)
    end
  end

  private

  # Whether the logged changes explain every card and dependency that changed
  # since the state: a change made without the log (Redmine also changes issues
  # without callbacks) or logged late (its entry committed after a later one's)
  # leaves a card changed that is not among them, and the board is rebuilt. A
  # dependency needs one of its issues logged: Redmine removes the dependencies
  # of a deleted issue without callbacks, and the update reaches the other issue
  # through the dependency (#affected).
  def explained?(before, now, ids)
    ids = ids.to_set
    cards = (before[:cards].keys | now[:cards].keys).reject { |id| before[:cards][id] == now[:cards][id] }
    relations = (before[:relations].keys | now[:relations].keys).reject { |id| before[:relations][id] == now[:relations][id] }
    cards.all? { |id| ids.include?(id) } &&
      relations.all? { |id| ids.intersect?(before[:relations][id] || now[:relations][id]) }
  end

  # What the changes of these issues do to the board, or nil if its rows would change.
  def change_of(ids)
    index = @state[:index]
    now = part_build(ids)[:index]
    removed = (ids & index.keys) - now.keys
    after = index.except(*removed).merge(now)
    return unless same_rows?(after)

    changed = (ids & (index.keys + now.keys)).to_set
    entries = changed.flat_map { |id| [index[id], now[id]].compact }
    Change.new(index: after, affected: affected(ids, changed, entries, after), removed: removed, entries: entries)
  end

  # The cards whose data changes: the changed ones, the others in their lanes
  # (their forecasts move), their dependency partners, and the cards with a
  # dependency on a changed issue, also one that is not on the board or is deleted.
  def affected(ids, changed, entries, after)
    index = @state[:index]
    lanes = entries.filter_map { |entry| [entry[:person], entry[:iteration]] if entry[:person] && entry[:iteration] }.to_set
    affected = changed | after.select { |_, entry| lanes.include?([entry[:person], entry[:iteration]]) }.keys
    affected |= (affected.flat_map { |id| (after[id] || index[id])&.dig(:partners) || [] } & after.keys)
    affected | after.select { |_, entry| entry[:partners].intersect?(ids) }.keys
  end

  # The cards the parts a change affects are built from: the affected cards with
  # the complete lanes of theirs and of their dependency partners (forecasts and
  # warnings), the complete cells and team loads they were and are in, all tasks
  # of their PI-Features (feature panel, PI backlog) and the PI backlog itself.
  def needed(change)
    after, affected, entries = change.index, change.affected, change.entries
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
    params = { pi: @view.pi.name, lanes: @view.lanes }.merge(@view.lane_filter.to_params).merge(@view.card_filter.to_params)
    part = PiBoardView.new(@view.project, params, permissions: @view.permissions, current_pi: false, card_ids: ids.to_a, rows: rows)
    PiBoardData.new(part, @urls).build
  end

  # The rows of the board with the cards where the index says they are.
  def rows(index)
    planned = index.values.select { |entry| entry[:iteration] }
    { lanes: planned.map { |entry| [entry[:lane_team], entry[:person]] }.uniq,
      no_team: planned.any? { |entry| entry[:team].nil? } }
  end

  # Whether the lanes (people) or team rows the board shows stay the same with
  # the cards where they are after the change.
  def same_rows?(index)
    rows = rows(index)
    filter = @view.lane_filter
    expected = if @view.people?
                 PiBoardGrid.lane_groups_of(@view.context, rows[:lanes], filter.everyone?).flat_map do |group|
                   lanes = group.lanes.select { |lane| filter.show?(lane) }
                   lanes.empty? ? [] : ["group:#{group.team&.id}"] + lanes.map { |lane| "lane:#{lane.team&.id}:#{lane.principal&.id}" }
                 end
               else
                 teams = @view.context.teams + (rows[:no_team] ? [nil] : [])
                 teams.select { |team| filter.show_team?(team) }.map { |team| "team:#{team&.id}" }
               end
    expected == @state[:data][:rows].pluck(:key)
  end
end
