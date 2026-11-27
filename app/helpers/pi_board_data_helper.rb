# frozen_string_literal: true

# The board as data (PB-908): everything the grid shows, for the browser to draw
# (pi_board_render.js) and, after a change, to update card by card
# (pi_board_grid.js). The server still decides everything: which cards the user
# may see (PiBoardScope), what a card says (loads, warnings, forecast, colours)
# and what the user may do. An action the user may not take has no URL here, so
# the browser draws no control for it; the endpoints check every change again.
# Texts arrive translated and formatted, so the browser needs no locale of its own.
module PiBoardDataHelper
  # Stands in for a card's issue number in the URL patterns of #pi_board_data_urls.
  PI_BOARD_URL_ID = '__ID__'

  # A full build of a board (PB-909): its data, the items of its panels and an
  # index of every card, from which an update by changes works out what a change
  # affects (PiBoardState).
  def pi_board_build(grid)
    @context.memoizing do
      feature_items = @features ? pi_board_feature_items(@features) : {}
      plan_check_items = @plan_check ? pi_board_plan_check_items(@plan_check) : {}
      data = pi_board_data_hash(grid)
      data[:panels] = { features: (pi_board_features_panel(feature_items) if @features),
                        plan_check: (pi_board_plan_check_panel(plan_check_items) if @plan_check) }
      { data: data, feature_items: feature_items, plan_check_items: plan_check_items, index: pi_board_card_index(grid) }
    end
  end

  private

  # For every card of the grid (also those a filter hides): where it is and what
  # it depends on, as { id => { person:, lane_team:, team:, iteration:, parent:, partners: } }.
  # partners: the issues it has a dependency with, also those not on the board.
  def pi_board_card_index(grid)
    grid.placed_cards.to_h do |card, team, iteration|
      person = card.assigned_to
      lane_team = if person then (@context.team_of(person) if person.is_a?(User)) else team end
      partners = (grid.dependencies.predecessors(card) + grid.dependencies.successors(card)).map { |link| link.issue.id }.uniq
      [card.id, { person: person&.id, lane_team: lane_team&.id, team: team&.id, iteration: iteration&.id,
                  parent: card.parent_id, partners: partners }]
    end
  end

  def pi_board_data_hash(grid)
    people = @lanes == 'people'
    {
      stamp: grid.stamp,
      people: people,
      editable: @permissions.edit?,
      rankable: @context.rankable?,
      texts: pi_board_data_texts(people),
      tags_shown: PiBoardTags::SHOWN,
      urls: pi_board_data_urls,
      columns: grid.columns.map { |iteration| pi_board_data_column(iteration) },
      milestones: pi_board_data_milestones(grid),
      rows: people ? pi_board_data_people_rows(grid) : pi_board_data_team_rows(grid),
      cards: pi_board_data_cards(grid),
      backlog: (pi_board_data_backlog(grid, @backlog) if @backlog),
      dependency_pairs: pi_board_dependency_pairs(grid)
    }.tap { |data| data[:no_lanes] = pi_board_data_no_lanes(data[:rows]) }
  end

  # The URLs of a card as patterns with PI_BOARD_URL_ID for its issue number,
  # once per board instead of four route helpers per card (PB-908). No move URL
  # without "Edit program board": the browser then makes no card draggable.
  def pi_board_data_urls
    id = PI_BOARD_URL_ID
    { id: id, issue: issue_path(id),
      move: (project_program_board_card_place_path(@project, id) if @permissions.edit?),
      carry_over: (project_program_board_card_carry_over_path(@project, id) if @permissions.edit?),
      panel: project_program_board_card_path(@project, id, pi: @pi&.name),
      dependencies: project_program_board_card_dependencies_path(@project, id) }
  end

  # The texts every board needs once, instead of once per card.
  def pi_board_data_texts(people)
    {
      corner: l(people ? :label_pi_board_people : :label_pi_board_team),
      locked: l(:label_pi_board_locked), milestones: l(:label_pi_board_milestones), holiday: l(:label_pi_board_holiday),
      absence_add: l(:label_pi_board_absence_add), cards: l(:label_pi_board_cards),
      cell_more: pi_board_count_text(:label_pi_board_cell_more), cell_match: pi_board_count_text(:label_pi_board_cell_match),
      cell_warnings: pi_board_count_text(:label_pi_board_cell_warnings), cell_show_all: l(:label_pi_board_cell_show_all),
      cell_cards: pi_board_count_text(:label_pi_board_cell_cards), people_count: pi_board_count_text(:label_pi_board_people_count),
      row_show_all: l(:label_pi_board_row_show_all), lines_linked: pi_board_count_text(:label_pi_board_lines_linked),
      cell_show_fewer: l(:label_pi_board_cell_show_fewer),
      column_collapse: l(:label_pi_board_column_collapse, name: '%{name}'),
      column_expand: l(:label_pi_board_column_expand, name: '%{name}'),
      add_task: l(:label_pi_board_add_task),
      priority: l(:field_priority), may_overlap: l(:label_pi_board_may_overlap),
      no_feature: l(:text_pi_board_no_feature), done: l(:label_pi_board_card_done),
      forecast: l(:label_pi_board_forecast), dependencies: l(:label_pi_board_dependencies),
      backlog: l(:label_pi_board_backlog), add_feature: l(:label_pi_board_add_feature),
      new_feature: l(:label_pi_board_new_feature), backlog_empty: l(:text_pi_board_backlog_empty),
      backlog_no_feature: l(:label_pi_board_backlog_no_feature),
      backlog_group_empty: l(:text_pi_board_backlog_group_empty), breakdown: l(:label_pi_board_breakdown),
      remove_feature: l(:label_pi_board_remove_feature), feature_menu: l(:label_pi_board_feature_menu),
      other_pi: l(:text_pi_board_feature_other_pi),
      move_failed: l(:text_pi_board_move_failed)
    }
  end

  def pi_board_data_column(iteration)
    { id: iteration.id, name: iteration.name, locked: iteration.locked?,
      dates: "#{format_date(iteration.start_date)} – #{format_date(iteration.end_date)}",
      # PB-507: the public holidays within the iteration, at their dates.
      holidays: @context.settings.holidays.in(iteration.dates).map { |holiday| "#{format_date(holiday.date)} #{holiday.name}" } }
  end

  # The releases of the PI per column (PB-207), or nil without any.
  def pi_board_data_milestones(grid)
    milestones = PiBoardMilestones.new(@context, @pi)
    return unless milestones.any?

    grid.columns.map do |iteration|
      milestones.in_iteration(iteration).map do |milestone|
        { name: milestone.name, url: version_path(milestone.version),
          title: l(:text_pi_board_milestone_title, name: milestone.name, date: format_date(milestone.date)) }
      end
    end
  end

  # The teams view: a row per team with a cell per iteration.
  def pi_board_data_team_rows(grid)
    grid.teams.select { |team| @lane_filter.show_team?(team) }.map do |team|
      { type: 'team', key: "team:#{team&.id}", name: team ? team.name : l(:label_pi_board_no_team),
        cells: grid.columns.map { |iteration| pi_board_data_team_cell(grid, team, iteration) } }
    end
  end

  # The people view (PB-208): per team a header with the team's loads, then a lane
  # per person with a cell per iteration.
  def pi_board_data_people_rows(grid)
    absence_people = @permissions.add_absence? ? @context.people.to_set(&:id) : Set.new
    grid.lane_groups(everyone: @lane_filter.everyone?).flat_map do |group|
      lanes = group.lanes.select { |lane| @lane_filter.show?(lane) }
      next [] if lanes.empty?

      header = { type: 'group', key: "group:#{group.team&.id}", team_id: group.team&.id.to_s,
                 name: group.team ? group.team.name : l(:label_pi_board_no_team),
                 loads: grid.columns.map { |iteration| pi_board_data_load(grid.loads.of_team_lanes(group.team, iteration)) } }
      [header] + lanes.map { |lane| pi_board_data_lane(grid, lane, absence_people) }
    end
  end

  def pi_board_data_lane(grid, lane, absence_people)
    person = lane.principal
    { type: 'lane', key: "lane:#{lane.team&.id}:#{person&.id}",
      name: person ? person.name : l(:label_pi_board_unassigned),
      absence: ({ user_id: person.id, name: person.name } if person && absence_people.include?(person.id)),
      cells: grid.columns.map { |iteration| pi_board_data_lane_cell(grid, lane, iteration) } }
  end

  # Locked iterations take drops too, so the server can say why it refuses them.
  def pi_board_data_team_cell(grid, team, iteration)
    { team_id: team&.id.to_s, iteration_id: iteration.id.to_s, locked: iteration.locked?,
      load: pi_board_data_load(grid.loads.of_team(team, iteration)), absences: [],
      add_task: pi_board_data_add_task?(iteration), cards: pi_board_data_card_ids(grid.cards(team, iteration)) }
  end

  # A person's load against their capacity after absences; "Unassigned" has no capacity.
  def pi_board_data_lane_cell(grid, lane, iteration)
    person = lane.principal
    cards = grid.lane_cards(lane.team, person, iteration)
    { team_id: lane.team&.id.to_s, iteration_id: iteration.id.to_s, assignee_id: person&.id.to_s,
      locked: iteration.locked?,
      load: pi_board_data_load(person ? grid.loads.of_person(person, iteration) : grid.loads.of_tasks(cards)),
      absences: person ? pi_board_data_absences(person, iteration) : [],
      add_task: pi_board_data_add_task?(iteration), cards: pi_board_data_card_ids(cards) }
  end

  # "Add task" opens the form for a new task in a cell (PB-301); not for a locked iteration.
  def pi_board_data_add_task?(iteration)
    @permissions.edit? && !iteration.locked?
  end

  # load: a PiBoardLoads::Load of a cell, a person's lane or a team header.
  def pi_board_data_load(load)
    { text: pi_board_days(*[load.days, load.capacity].compact), over: load.over?,
      title: (l(:text_pi_board_over_capacity) if load.over?),
      unestimated: (l(:label_pi_board_unestimated, count: load.unestimated) if load.unestimated.positive?),
      percent: (load.capacity.to_f.positive? ? (load.days.to_f / load.capacity * 100).round : nil) }
  end

  # The absences of a person in an iteration (PB-505) as bars at their dates. A
  # bar can be changed by whoever may edit its issue in Redmine.
  def pi_board_data_absences(person, iteration)
    pi_board_absence_bars(person, iteration).map do |bar|
      absence = bar[:absence]
      edit = @permissions.edit_absence?(absence.issue)
      { id: absence.id, left: bar[:left], width: bar[:width],
        label: l(:label_pi_board_absence_bar, name: person.name, from: format_date(absence.start_date),
                                              to: format_date(absence.end_date)),
        edit: (if edit
                 { name: person.name, update_url: project_pi_board_absence_path(@project, absence.id),
                   issue_url: issue_path(absence.issue), lock_version: absence.issue.lock_version,
                   start_date: absence.start_date.iso8601, due_date: absence.end_date.iso8601 }
               end) }
    end
  end

  # The cards a filter hides (PB-205) are left out; they still count in the loads.
  def pi_board_data_card_ids(tasks)
    tasks.reject { |task| @card_filter&.hide?(task) }.map(&:id)
  end

  # Every card the grid and the PI backlog show, by issue number.
  def pi_board_data_cards(grid)
    spillovers = @backlog ? @backlog.groups.flat_map(&:spillovers).to_set(&:id) : Set.new
    tasks = grid.all_cards + (@backlog ? @backlog.groups.flat_map(&:spillovers) : [])
    tasks.reject { |task| @card_filter&.hide?(task) }
         .to_h { |task| [task.id, pi_board_data_card(grid, task, expected_spillover: spillovers.include?(task.id))] }
  end

  # expected_spillover: an open task of the previous PI, listed in the PI backlog
  # before the PI starts (PB-704).
  def pi_board_data_card(grid, task, expected_spillover:)
    deps = grid.dependencies.counts(task)
    target = pi_board_carry_over_target(task) if @permissions.edit?
    warnings = pi_board_warnings(grid, task)
    {
      id: task.id, lock_version: task.lock_version, subject: task.subject,
      status: task.status.name, priority: pi_board_priority(task), overlap: @context.may_overlap?(task),
      warnings: warnings,
      # Dependencies within one iteration (orange, PB-608); a card with warnings shows the red level only.
      cautions: warnings.empty? ? pi_board_cautions(grid, task) : [],
      color: pi_board_card_color(grid, task), closed: task.closed?,
      tags: pi_board_tags(grid, task),
      spillover: (pi_board_text(:label_pi_board_expected_spillover, iteration: @context.iteration_of(task)&.name) if expected_spillover),
      estimate: pi_board_estimate(task) || pi_board_text(:label_pi_board_no_estimate),
      forecast: pi_board_forecast(grid, task),
      assignee: task.assigned_to ? task.assigned_to.name : pi_board_text(:label_pi_board_unassigned),
      # "U" for "Unassigned": the card shows a letter in every case, the tooltip names it.
      assignee_initials: task.assigned_to ? pi_board_initials(task.assigned_to.name) : pi_board_text(:label_pi_board_unassigned)[0],
      carry_over: (if target
                     { text: "↷ #{target.name}", title: pi_board_text(:label_pi_board_carry_over_to, iteration: target.name),
                       # A follow-up task (PB-703) is asked for first.
                       confirm: (if @context.settings.carry_over_mode == 'follow_up'
                                   l(:text_pi_board_follow_up_confirm, id: task.id, iteration: target.name)
                                 end) }
                   end),
      dependencies: { predecessors: deps[:predecessors], successors: deps[:successors],
                      label: pi_board_text(:label_pi_board_dependency_counts, predecessors: deps[:predecessors],
                                                                             successors: deps[:successors]) },
      match: @card_filter&.match?(task) == true
    }
  end

  # A text with a number for the scripts, in its singular and its plural form, with %{count} left in for the
  # script to fill: without values I18n returns the text as written.
  def pi_board_count_text(key)
    text = l(key)
    text.is_a?(Hash) ? text.slice(:one, :other) : { one: text, other: text }
  end

  # The initials of a name for the card: the first letters of the first and the last word, or the first two
  # letters of a single word. The full name is the card's tooltip.
  def pi_board_initials(name)
    words = name.to_s.split
    return '' if words.empty?

    (words.size == 1 ? words.first[0, 2] : words.first[0] + words.last[0]).upcase
  end

  # The PI backlog (PB-404): the open tasks without an iteration, by PI-Feature.
  def pi_board_data_backlog(grid, backlog)
    reorder = @permissions.edit? && @context.rankable?
    { add_features: @permissions.edit? && @pi.present?,
      groups: backlog.groups.map do |group|
        { feature: (pi_board_data_backlog_feature(grid, group.entry, reorder) if group.entry),
          cards: pi_board_data_card_ids(group.tasks + group.spillovers) }
      end }
  end

  # A spillover feature of another PI keeps that PI's order: it cannot be dragged here.
  def pi_board_data_backlog_feature(grid, entry, reorder)
    feature = entry.issue
    { id: feature.id, lock_version: feature.lock_version, subject: feature.subject, url: issue_path(feature),
      color: entry.color, spillover: entry.spillover,
      rank_url: (project_program_board_feature_path(@project, feature) if reorder && !entry.spillover),
      breakdown_url: project_program_board_feature_breakdown_path(@project, feature, pi: @pi&.name),
      remove: (if @permissions.edit? && !entry.spillover
                 { url: project_program_board_feature_pi_path(@project, feature, pi: @pi&.name, lock_version: feature.lock_version),
                   confirm: pi_board_remove_confirm(grid, feature) }
               end),
      priority: feature.priority&.name,
      pi: (entry.pi_name || l(:label_pi_board_feature_no_pi) if entry.spillover) }
  end

  # The note shown when the lane filter leaves no lane.
  def pi_board_data_no_lanes(rows)
    l(:text_pi_board_filter_no_lanes) if rows.none? && @lane_filter.active?
  end
end
