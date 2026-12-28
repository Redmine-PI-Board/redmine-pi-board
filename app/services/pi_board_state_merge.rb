# frozen_string_literal: true

# Merges the parts of a board that a change affects, built anew, into the
# board's state (PiBoardStateUpdate): the cards, the cells and loads they were
# and are in, the items of the two panels, the PI backlog and the dependency
# lines. Everything else of the state stays as it is.
class PiBoardStateMerge
  # state: the state before the change. part: a build of the cards the change
  # needs (PiBoardData#build). change: what the change does to the board
  # (PiBoardStateUpdate::Change).
  def initialize(view, urls, state, part, change)
    @view = view
    @panels = PiBoardPanels.new(view, urls)
    @state = state
    @part = part
    @change = change
    @changed = change.affected.to_a + change.removed
    # The PI-Features of the changed cards.
    @features = change.entries.filter_map { |entry| entry[:parent] }.uniq
  end

  # The state after the change, at this version of the change log and with
  # these checks (PiBoardGrid#stamp_parts).
  def state(version, checks)
    data = @state[:data].merge(cards: @state[:data][:cards].dup, rows: @state[:data][:rows].map(&:dup))
    merge_cards(data)
    merge_rows(data)
    feature_items = merged_features
    plan_check_items = merged_findings
    data[:backlog] = merged_backlog(data, feature_items)
    data[:dependency_pairs] = merged_pairs(data)
    data[:panels] = { features: @panels.features_panel(feature_items), plan_check: @panels.plan_check_panel(plan_check_items) }
    index = @change.index
    @state.merge(version: version, data: data, index: index.merge(@part[:index].slice(*index.keys)), checks: checks,
                 feature_items: feature_items, plan_check_items: plan_check_items)
  end

  private

  def people? = @view.people?

  def merge_cards(data)
    @changed.each do |id|
      card = @part[:data][:cards][id]
      card ? data[:cards][id] = card : data[:cards].delete(id)
    end
  end

  # The cells and team loads the changed cards were and are in, in the rows
  # the board shows; the part has the same rows (PiBoardStateUpdate#same_rows?).
  def merge_rows(data)
    columns = data[:columns].pluck(:id)
    part_rows = @part[:data][:rows].index_by { |row| row[:key] }
    rows = data[:rows].index_by { |row| row[:key] }
    @change.entries.select { |entry| entry[:iteration] }.each do |entry|
      col = columns.index(entry[:iteration])
      next unless col

      places_of(entry).each do |key, field|
        row = rows[key]
        next unless row

        row[field] = row[field].dup
        row[field][col] = part_rows[key][field][col]
      end
    end
  end

  # Where a card's entry shows on the board: its cell, and in the people view
  # the loads of its team's header. Each as [row key, field].
  def places_of(entry)
    return [[PiBoardData.team_key(entry[:team]), :cells]] unless people?

    [[PiBoardData.lane_key(entry[:lane_team], entry[:person]), :cells], [PiBoardData.group_key(entry[:lane_team]), :loads]]
  end

  def merged_features
    items = @state[:feature_items].dup
    @features.each { |id| @part[:feature_items][id] ? items[id] = @part[:feature_items][id] : items.delete(id) }
    items
  end

  # Findings of the affected cards and the changed issues (PiBoardStateUpdate::Change),
  # the cells and people they were and are in, and of the PI-Features; the others stay.
  def merged_findings
    @state[:plan_check_items].reject { |_, item| mine?(item) }.merge(@part[:plan_check_items].select { |_, item| mine?(item) })
  end

  # Whether a finding is about something the change affects.
  def mine?(item)
    case item[:kind]
    when :team_over then changed_teams.include?([item[:team], item[:iteration]])
    when :person_over then changed_people.include?([item[:person], item[:iteration]])
    when :undated_absence then false
    # Any task counts, also one that is not on the board (closed, another PI), and a
    # deleted issue no longer tells its feature: the few PI-Features are checked anew.
    when :no_tasks then true
    else changed_issues.include?(item[:issue])
    end
  end

  def changed_issues
    @changed_issues ||= @change.affected.to_set | @features | @change.issues
  end

  def changed_teams
    @changed_teams ||= @change.entries.filter_map do |entry|
      [people? ? entry[:lane_team] : entry[:team], entry[:iteration]] if entry[:iteration]
    end.to_set
  end

  def changed_people
    @changed_people ||= @change.entries.filter_map do |entry|
      [entry[:person], entry[:iteration]] if entry[:person] && entry[:iteration]
    end.to_set
  end

  # The groups of the PI backlog of the changed cards' PI-Features, and the
  # group of tasks without one, in the order of the feature panel.
  def merged_backlog(data, feature_items)
    groups = backlog_groups(data[:backlog])
    part_groups = backlog_groups(@part[:data][:backlog])
    touched_groups.each { |id| part_groups[id] ? groups[id] = part_groups[id] : groups.delete(id) }
    data[:backlog].merge(groups: in_panel_order(groups, feature_items))
  end

  # The groups of a PI backlog by the id of their PI-Feature, nil for the
  # group of tasks without one.
  def backlog_groups(backlog)
    backlog[:groups].index_by { |group| group[:feature]&.dig(:id) }
  end

  # The groups of the changed cards' PI-Features, and the group of tasks
  # without one if a changed card was or is in the PI backlog.
  def touched_groups
    touched = @features.to_set
    touched << nil if @change.entries.any? { |entry| entry[:iteration].nil? }
    touched
  end

  # The groups in the order of the feature panel, the group of tasks without
  # a PI-Feature last.
  def in_panel_order(groups, feature_items)
    ordered = groups.except(nil).values.sort_by { |group| feature_items[group[:feature][:id]][:order] }
    ordered << groups[nil] if groups[nil]
    ordered
  end

  # The dependency lines: those of the affected cards from the part, the others as they were.
  def merged_pairs(data)
    affected = @change.affected
    mine = ->(pair) { affected.include?(pair[0]) || affected.include?(pair[1]) }
    (data[:dependency_pairs].reject(&mine) + @part[:data][:dependency_pairs].select(&mine)).sort_by { |pair| pair.first(2) }
  end
end
