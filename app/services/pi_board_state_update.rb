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
  # issues: the changed issues and the dependency partners of the changed cards
  # that are no cards, whose plan-check findings change with them.
  Change = Data.define(:index, :affected, :removed, :entries, :issues)

  # Where the cards are that the parts a change affects are built from: these
  # lanes ([person, iteration]), cells ([team, iteration]), team loads
  # ([lane team, iteration]) and PI-Features, and the PI backlog if backlog.
  Places = Data.define(:lanes, :cells, :lane_teams, :features, :backlog) do
    def include?(entry)
      lanes.include?([entry[:person], entry[:iteration]]) || cells.include?([entry[:team], entry[:iteration]]) ||
        lane_teams.include?([entry[:lane_team], entry[:iteration]]) || features.include?(entry[:parent]) ||
        (backlog && entry[:iteration].nil?)
    end
  end

  # view: the PiBoardView. urls: the paths of its data (PiBoardUrls). state: the state to update.
  def initialize(view, urls, state)
    @view = view
    @urls = urls
    @state = state
  end

  # The state after the logged changes of some issues ({ issue id => [first,
  # last, made at] }, PiBoardChange.since), at this version of the change log and with
  # these checks (PiBoardGrid#stamp_parts), or nil if they need a rebuild.
  def apply(logged, version, checks)
    ids = logged.keys
    versions = @view.grid.versions
    return unless explained?(@state[:versions], versions, ids)

    change = change_of(ids)
    cards = needed(change) if change
    return if cards.nil? || (cards.size > SMALL && cards.size > change.index.size * MAX_SHARE)

    ActiveSupport::Notifications.instrument('update.pi_board', project: @view.project.id, changes: ids.size, cards: cards.size) do
      part = part_build(cards, rows(change.index), versions[:cards].slice(*cards).except(*ids))
      PiBoardStateMerge.new(@view, @urls, @state.merge(versions: versions), part, change).state(version, checks, logged) if part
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
    now = PiBoardData.new(part_view(ids), @urls).index
    removed = (ids & index.keys) - now.keys
    after = index.except(*removed).merge(now)
    return unless same_rows?(after)

    changed = (ids & (index.keys + now.keys)).to_set
    entries = changed.flat_map { |id| [index[id], now[id]].compact }
    issues = ids | (entries.flat_map { |entry| entry[:partners] } - after.keys)
    Change.new(index: after, affected: affected(issues, changed, entries, after), removed: removed, entries: entries, issues: issues)
  end

  # The cards whose data changes: the changed ones, the others in their lanes
  # (their forecasts move), their dependency partners, and the cards with a
  # dependency on one of the issues: a changed issue, also one that is not on the
  # board or is deleted, or a partner of a changed card that is no card (all its
  # dependencies on the board make its findings).
  def affected(issues, changed, entries, after)
    index = @state[:index]
    lanes = entries.filter_map { |entry| [entry[:person], entry[:iteration]] if entry[:person] && entry[:iteration] }.to_set
    cards = changed | after.select { |_, entry| lanes.include?([entry[:person], entry[:iteration]]) }.keys
    cards |= (cards.flat_map { |id| (after[id] || index[id])[:partners] } & after.keys)
    cards | after.select { |_, entry| entry[:partners].intersect?(issues) }.keys
  end

  # The cards the parts a change affects are built from: the affected cards and
  # their dependency partners with the complete lanes of those (forecasts and
  # warnings), the complete cells and team loads they were and are in, all tasks
  # of their PI-Features (feature panel, PI backlog) and the PI backlog itself.
  def needed(change)
    after = change.index
    cards = with_partners(after, change.affected)
    places = needed_places(change, cards)
    after.filter_map { |id, entry| id if cards.include?(id) || places.include?(entry) }
  end

  # The affected cards and their dependency partners on the board: the
  # dependency lines of the affected cards need both of their cards.
  def with_partners(after, affected)
    affected | (affected.flat_map { |id| after[id]&.dig(:partners) || [] } & after.keys)
  end

  # The lanes, cells, team loads and PI-Features a change needs complete.
  def needed_places(change, cards)
    entries = change.entries
    planned = entries.select { |entry| entry[:iteration] }
    Places.new(lanes: needed_lanes(change.index, cards),
               cells: planned.to_set { |entry| [entry[:team], entry[:iteration]] },
               # Only the people view shows the loads of a team's lanes.
               lane_teams: @view.people? ? planned.to_set { |entry| [entry[:lane_team], entry[:iteration]] } : Set.new,
               features: entries.filter_map { |entry| entry[:parent] }.to_set,
               backlog: entries.any? { |entry| entry[:iteration].nil? })
  end

  # The lanes of these cards with an assignee and an iteration. A card's
  # forecast depends on every card of its lane, and the warnings and
  # dependency levels of the card and of its partners on that forecast. A card
  # without an assignee or without an iteration has no forecast
  # (PiBoardForecast#lanes) and needs no other card of its "lane": the card
  # itself is among the cards (#with_partners), and a cell, a team's load or
  # the PI backlog is merged only for the changed cards, complete through
  # the cells, team loads and backlog of #needed_places.
  def needed_lanes(after, cards)
    cards.filter_map do |id|
      entry = after[id]
      [entry[:person], entry[:iteration]] if entry&.dig(:person) && entry[:iteration]
    end.to_set
  end

  # A build of the given cards only, as the user of this request; with the rows
  # of the whole board, so every row of the board is in it. Most of these cards
  # have no logged change: the build reads them for the parts of those that
  # have. others: their versions as read before the update (PiBoardGrid#versions).
  # Nil if one of them changed since: its change is logged later, and merged now
  # the card would be in the state ahead of it, so the change would find the
  # card where it is and leave it in the cell it was in.
  def part_build(ids, rows, others)
    part = PiBoardData.new(part_view(ids, rows), @urls).build
    part if @view.grid.versions_now(others.keys) == others
  end

  # The view of the board with the given cards only. It shares the board's
  # context: what the context keeps (PIs, teams, people, absences, the values
  # of the board's fields) does not depend on the cards, and its field values
  # are only added to, read in this request.
  def part_view(ids, rows = {})
    PiBoardView.new(@view.project, @view.to_params, context: @view.context, permissions: @view.permissions,
                                                    current_pi: false, card_ids: ids.to_a, rows: rows)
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
    expected = @view.people? ? lane_row_keys(rows[:lanes]) : team_row_keys(rows[:no_team])
    expected == @state[:data][:rows].pluck(:key)
  end

  # The keys of the rows of the people view with these lanes: of each team
  # group with a lane shown, its header and the lanes shown.
  def lane_row_keys(lanes)
    filter = @view.lane_filter
    PiBoardGrid.lane_groups_of(@view.context, lanes, filter.everyone?).flat_map do |group|
      shown = group.lanes.select { |lane| filter.show?(lane) }
      shown.empty? ? [] : [PiBoardData.group_key(group.team&.id)] + shown.map { |lane| PiBoardData.lane_key(lane.team&.id, lane.principal&.id) }
    end
  end

  # The keys of the rows of the team view: the teams shown, and the row
  # without a team if a planned card has none.
  def team_row_keys(no_team)
    teams = @view.context.teams + (no_team ? [nil] : [])
    teams.select { |team| @view.lane_filter.show_team?(team) }.map { |team| PiBoardData.team_key(team&.id) }
  end
end
