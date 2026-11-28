# frozen_string_literal: true

# The board as data: everything the grid shows, for the browser to draw
# (pi_board_render.js) and, after a change, to update card by card
# (pi_board_grid.js). The server still decides everything: which cards the user
# may see (PiBoardScope), what a card says (loads, warnings, forecast, colours)
# and what the user may do. An action the user may not take has no URL here, so
# the browser draws no control for it; the endpoints check every change again.
# Texts arrive translated and formatted, so the browser needs no locale of its own.
#
# One instance builds the data of one board view (PiBoardView), for the current
# user and in the current language. The shape of the data is the contract with
# the scripts: docs/developers.md, "The board's data", describes it.
class PiBoardData
  include Redmine::I18n

  # Stands in for a card's issue number in the URL patterns of #card_urls.
  URL_ID = '__ID__'

  # view: the PiBoardView to build. urls: the paths (PiBoardUrls).
  def initialize(view, urls)
    @view = view
    @urls = urls
    @project = view.project
    @context = view.context
    @permissions = view.permissions
    @pi = view.pi
    @lane_filter = view.lane_filter
    @card_filter = view.card_filter
    @grid = view.grid
    @texts = PiBoardTexts.new(@context)
    @panels = PiBoardPanels.new(view, urls, @texts)
  end

  # A full build of a board: its data, the items of its panels and an
  # index of every card, from which an update by changes works out what a change
  # affects (PiBoardState).
  def build
    @context.memoizing do
      feature_items = @panels.feature_items(@view.features)
      plan_check_items = @panels.plan_check_items(@view.plan_check)
      data = board
      data[:panels] = { features: @panels.features_panel(feature_items), plan_check: @panels.plan_check_panel(plan_check_items) }
      { data: data, feature_items: feature_items, plan_check_items: plan_check_items, index: card_index }
    end
  end

  private

  # For every card of the grid (also those a filter hides): where it is and what
  # it depends on, as { id => { person:, lane_team:, team:, iteration:, parent:, partners: } }.
  # partners: the issues it has a dependency with, also those not on the board.
  def card_index
    @grid.placed_cards.to_h do |card, team, iteration|
      person = card.assigned_to
      lane_team = if person then (@context.team_of(person) if person.is_a?(User)) else team end
      partners = (@grid.dependencies.predecessors(card) + @grid.dependencies.successors(card)).map { |link| link.issue.id }.uniq
      [card.id, { person: person&.id, lane_team: lane_team&.id, team: team&.id, iteration: iteration&.id,
                  parent: card.parent_id, partners: partners }]
    end
  end

  def board
    people = @view.people?
    {
      stamp: @grid.stamp,
      people: people,
      editable: @permissions.edit?,
      rankable: @context.rankable?,
      texts: board_texts(people),
      tags_shown: PiBoardTags::SHOWN,
      urls: card_urls,
      columns: @grid.columns.map { |iteration| column(iteration) },
      milestones: milestones,
      rows: people ? people_rows : team_rows,
      cards: cards,
      backlog: backlog,
      dependency_pairs: dependency_pairs
    }.tap { |data| data[:no_lanes] = no_lanes(data[:rows]) }
  end

  # The URLs of a card as patterns with URL_ID for its issue number,
  # once per board instead of four route helpers per card. No move URL
  # without "Edit program board": the browser then makes no card draggable.
  def card_urls
    id = URL_ID
    { id: id, issue: @urls.issue_path(id),
      move: (@urls.project_program_board_card_place_path(@project, id) if @permissions.edit?),
      carry_over: (@urls.project_program_board_card_carry_over_path(@project, id) if @permissions.edit?),
      panel: @urls.project_program_board_card_path(@project, id, pi: @pi&.name),
      dependencies: @urls.project_program_board_card_dependencies_path(@project, id) }
  end

  # The texts every board needs once, instead of once per card, by part of the board.
  def board_texts(people)
    header_texts(people).merge(cell_texts, card_texts, backlog_texts)
  end

  # The headers of the grid: its corner, columns and rows.
  def header_texts(people)
    { corner: l(people ? :label_pi_board_people : :label_pi_board_team),
      locked: l(:label_pi_board_locked), milestones: l(:label_pi_board_milestones), holiday: l(:label_pi_board_holiday),
      absence_add: l(:label_pi_board_absence_add), cards: l(:label_pi_board_cards) }
  end

  # The cells, rows and columns: their counts, folding them, the dependency lines and adding a task.
  def cell_texts
    { cell_more: @texts.count_text(:label_pi_board_cell_more), cell_match: @texts.count_text(:label_pi_board_cell_match),
      cell_warnings: @texts.count_text(:label_pi_board_cell_warnings), cell_show_all: l(:label_pi_board_cell_show_all),
      cell_cards: @texts.count_text(:label_pi_board_cell_cards), people_count: @texts.count_text(:label_pi_board_people_count),
      row_show_all: l(:label_pi_board_row_show_all), lines_linked: @texts.count_text(:label_pi_board_lines_linked),
      cell_show_fewer: l(:label_pi_board_cell_show_fewer),
      column_collapse: l(:label_pi_board_column_collapse, name: '%{name}'),
      column_expand: l(:label_pi_board_column_expand, name: '%{name}'),
      add_task: l(:label_pi_board_add_task) }
  end

  # The labels of a card.
  def card_texts
    { priority: l(:field_priority), may_overlap: l(:label_pi_board_may_overlap),
      no_feature: l(:text_pi_board_no_feature), done: l(:label_pi_board_card_done),
      forecast: l(:label_pi_board_forecast), dependencies: l(:label_pi_board_dependencies) }
  end

  # The PI backlog and its PI-Features.
  def backlog_texts
    { backlog: l(:label_pi_board_backlog), add_feature: l(:label_pi_board_add_feature),
      new_feature: l(:label_pi_board_new_feature), backlog_empty: l(:text_pi_board_backlog_empty),
      backlog_no_feature: l(:label_pi_board_backlog_no_feature),
      backlog_group_empty: l(:text_pi_board_backlog_group_empty), breakdown: l(:label_pi_board_breakdown),
      remove_feature: l(:label_pi_board_remove_feature), feature_menu: l(:label_pi_board_feature_menu),
      other_pi: l(:text_pi_board_feature_other_pi),
      move_failed: l(:text_pi_board_move_failed) }
  end

  def column(iteration)
    { id: iteration.id, name: iteration.name, locked: iteration.locked?,
      dates: "#{format_date(iteration.start_date)} – #{format_date(iteration.end_date)}",
      # The public holidays within the iteration, at their dates.
      holidays: @context.settings.holidays.in(iteration.dates).map { |holiday| "#{format_date(holiday.date)} #{holiday.name}" } }
  end

  # The releases of the PI per column, or nil without any.
  def milestones
    milestones = PiBoardMilestones.new(@context, @pi)
    return unless milestones.any?

    @grid.columns.map do |iteration|
      milestones.in_iteration(iteration).map do |milestone|
        { name: milestone.name, url: @urls.version_path(milestone.version),
          title: l(:text_pi_board_milestone_title, name: milestone.name, date: format_date(milestone.date)) }
      end
    end
  end

  # The teams view: a row per team with a cell per iteration.
  def team_rows
    @grid.teams.select { |team| @lane_filter.show_team?(team) }.map do |team|
      { type: 'team', key: "team:#{team&.id}", name: team ? team.name : l(:label_pi_board_no_team),
        cells: @grid.columns.map { |iteration| team_cell(team, iteration) } }
    end
  end

  # The people view: per team a header with the team's loads, then a lane
  # per person with a cell per iteration.
  def people_rows
    absence_people = @permissions.add_absence? ? @context.people.to_set(&:id) : Set.new
    @grid.lane_groups(everyone: @lane_filter.everyone?).flat_map do |group|
      lanes = group.lanes.select { |lane| @lane_filter.show?(lane) }
      next [] if lanes.empty?

      header = { type: 'group', key: "group:#{group.team&.id}", team_id: group.team&.id.to_s,
                 name: group.team ? group.team.name : l(:label_pi_board_no_team),
                 loads: @grid.columns.map { |iteration| load_data(@grid.loads.of_team_lanes(group.team, iteration)) } }
      [header] + lanes.map { |lane| lane_row(lane, absence_people) }
    end
  end

  def lane_row(lane, absence_people)
    person = lane.principal
    { type: 'lane', key: "lane:#{lane.team&.id}:#{person&.id}",
      name: person ? person.name : l(:label_pi_board_unassigned),
      absence: ({ user_id: person.id, name: person.name } if person && absence_people.include?(person.id)),
      cells: @grid.columns.map { |iteration| lane_cell(lane, iteration) } }
  end

  # Locked iterations take drops too, so the server can say why it refuses them.
  def team_cell(team, iteration)
    { team_id: team&.id.to_s, iteration_id: iteration.id.to_s, locked: iteration.locked?,
      load: load_data(@grid.loads.of_team(team, iteration)), absences: [],
      add_task: add_task?(iteration), cards: card_ids(@grid.cards(team, iteration)) }
  end

  # A person's load against their capacity after absences; "Unassigned" has no capacity.
  def lane_cell(lane, iteration)
    person = lane.principal
    cards = @grid.lane_cards(lane.team, person, iteration)
    { team_id: lane.team&.id.to_s, iteration_id: iteration.id.to_s, assignee_id: person&.id.to_s,
      locked: iteration.locked?,
      load: load_data(person ? @grid.loads.of_person(person, iteration) : @grid.loads.of_tasks(cards)),
      absences: person ? absences(person, iteration) : [],
      add_task: add_task?(iteration), cards: card_ids(cards) }
  end

  # "Add task" opens the form for a new task in a cell; not for a locked iteration.
  def add_task?(iteration)
    @permissions.edit? && !iteration.locked?
  end

  # load: a PiBoardLoads::Load of a cell, a person's lane or a team header.
  def load_data(load)
    { text: @texts.days(*[load.days, load.capacity].compact), over: load.over?,
      title: (l(:text_pi_board_over_capacity) if load.over?),
      unestimated: (l(:label_pi_board_unestimated, count: load.unestimated) if load.unestimated.positive?),
      percent: (load.capacity.to_f.positive? ? (load.days.to_f / load.capacity * 100).round : nil) }
  end

  # The absences of a person in an iteration as bars at their dates. A
  # bar can be changed by whoever may edit its issue in Redmine.
  def absences(person, iteration)
    absence_bars(person, iteration).map do |bar|
      absence = bar[:absence]
      edit = @permissions.edit_absence?(absence.issue)
      { id: absence.id, left: bar[:left], width: bar[:width],
        label: l(:label_pi_board_absence_bar, name: person.name, from: format_date(absence.start_date),
                                              to: format_date(absence.end_date)),
        edit: (if edit
                 { name: person.name, update_url: @urls.project_pi_board_absence_path(@project, absence.id),
                   issue_url: @urls.issue_path(absence.issue), lock_version: absence.issue.lock_version,
                   start_date: absence.start_date.iso8601, due_date: absence.end_date.iso8601 }
               end) }
    end
  end

  # The parts of a person's absences that fall into an iteration, each
  # with its place in the iteration's days: left and width in percent. Nothing
  # for an iteration without dates.
  def absence_bars(person, iteration)
    dates = iteration.dates
    return [] unless dates

    days = (dates.end - dates.begin + 1).to_f
    @context.absences.of(person).filter_map do |absence|
      first = [absence.start_date, dates.begin].max
      last = [absence.end_date, dates.end].min
      next if first > last

      { absence: absence, left: ((first - dates.begin) / days * 100).round(2),
        width: ((last - first + 1) / days * 100).round(2) }
    end
  end

  # The cards a filter hides are left out; they still count in the loads.
  def card_ids(tasks)
    tasks.reject { |task| @card_filter&.hide?(task) }.map(&:id)
  end

  # Every card the grid and the PI backlog show, by issue number.
  def cards
    expected = @view.backlog.groups.flat_map(&:spillovers)
    spillovers = expected.to_set(&:id)
    (@grid.all_cards + expected).reject { |task| @card_filter&.hide?(task) }
                                .to_h { |task| [task.id, card(task, expected_spillover: spillovers.include?(task.id))] }
  end

  # expected_spillover: an open task of the previous PI, listed in the PI backlog
  # before the PI starts.
  def card(task, expected_spillover:)
    target = carry_over_target(task) if @permissions.edit?
    warnings = @texts.warnings(@grid, task)
    {
      id: task.id, lock_version: task.lock_version, subject: task.subject,
      status: task.status.name, priority: priority(task), overlap: @context.may_overlap?(task),
      warnings: warnings,
      # Dependencies within one iteration (orange); a card with warnings shows the red level only.
      cautions: warnings.empty? ? @texts.cautions(@grid, task) : [],
      color: card_color(task), closed: task.closed?,
      tags: tags(task),
      spillover: (@texts.text(:label_pi_board_expected_spillover, iteration: @context.iteration_of(task)&.name) if expected_spillover),
      estimate: @texts.estimate(task) || @texts.text(:label_pi_board_no_estimate),
      forecast: @texts.forecast(@grid, task),
      assignee: task.assigned_to ? task.assigned_to.name : @texts.text(:label_pi_board_unassigned),
      assignee_initials: assignee_initials(task),
      carry_over: carry_over(task, target),
      dependencies: dependency_counts(task),
      match: @card_filter&.match?(task) == true
    }
  end

  # How many predecessors and successors a card has, with the label that names both.
  def dependency_counts(task)
    deps = @grid.dependencies.counts(task)
    { predecessors: deps[:predecessors], successors: deps[:successors],
      label: @texts.text(:label_pi_board_dependency_counts, predecessors: deps[:predecessors], successors: deps[:successors]) }
  end

  # The "Carry over" action of a card, or nil without a target.
  def carry_over(task, target)
    return unless target

    { text: "↷ #{target.name}", title: @texts.text(:label_pi_board_carry_over_to, iteration: target.name),
      # A follow-up task is asked for first.
      confirm: (l(:text_pi_board_follow_up_confirm, id: task.id, iteration: target.name) if @context.settings.carry_over_mode == 'follow_up') }
  end

  # The iteration a card can be carried over to, or nil: for an open
  # task of an iteration that has ended, the iteration after it.
  def carry_over_target(task)
    return if task.closed?

    iteration = @context.iteration_of(task)
    return unless iteration&.end_date && iteration.end_date < (@today ||= User.current.today)

    @context.iteration_after(iteration)
  end

  # The name of a card's priority, only when it differs from the default one.
  def priority(task)
    return unless task.priority

    @default_priority = IssuePriority.default unless defined?(@default_priority)
    task.priority.name unless task.priority == @default_priority
  end

  # The tags of a card, read for all the cards of the board at once.
  def tags(task)
    @tags ||= PiBoardTags.new(@grid.all_cards + @grid.expected_spillovers)
    @tags.of(task)
  end

  # The color of a card's PI-Feature, or nil if its parent is no PI-Feature of the board:
  # the same entries and colors as the feature panel, so the panel is the legend of the cards.
  def card_color(task)
    @feature_entries ||= @view.features.entries.index_by { |entry| entry.issue.id }
    @feature_entries[task.parent_id]&.color
  end

  # "U" for "Unassigned": the card shows a letter in every case, the tooltip names it.
  def assignee_initials(task)
    task.assigned_to ? initials(task.assigned_to.name) : @texts.text(:label_pi_board_unassigned)[0]
  end

  # The initials of a name for the card: the first letters of the first and the last word, or the first two
  # letters of a single word. The full name is the card's tooltip.
  def initials(name)
    words = name.to_s.split
    return '' if words.empty?

    (words.size == 1 ? words.first[0, 2] : words.first[0] + words.last[0]).upcase
  end

  # The dependencies between the cards of the grid, as [predecessor, successor,
  # level] for the board to draw its lines: the issue numbers and the level of
  # the dependency ("red", "orange", "blue" or nil, see PiBoardDependencyLevels). Only
  # pairs of two cards on the board. The dependencies come from
  # PiBoardDependencies, so they are of the configured relation type and only
  # what the user may see.
  def dependency_pairs
    ids = @grid.all_cards.reject { |card| @card_filter&.hide?(card) }.to_set(&:id)
    pairs = @grid.dependencies.all.filter_map do |dependency|
      pair = [dependency.predecessor.id, dependency.dependent.id]
      next unless pair.all? { |id| ids.include?(id) }

      [*pair, @grid.dependency_levels.of(dependency)&.to_s]
    end
    pairs.sort_by { |pair| pair.first(2) }
  end

  # The PI backlog: the open tasks without an iteration, by PI-Feature.
  def backlog
    reorder = @permissions.edit? && @context.rankable?
    { add_features: @permissions.edit? && @pi.present?,
      groups: @view.backlog.groups.map do |group|
        { feature: (backlog_feature(group.entry, reorder) if group.entry),
          cards: card_ids(group.tasks + group.spillovers) }
      end }
  end

  # A spillover feature of another PI keeps that PI's order: it cannot be dragged here.
  def backlog_feature(entry, reorder)
    feature = entry.issue
    { id: feature.id, lock_version: feature.lock_version, subject: feature.subject, url: @urls.issue_path(feature),
      color: entry.color, spillover: entry.spillover,
      rank_url: (@urls.project_program_board_feature_path(@project, feature) if reorder && !entry.spillover),
      breakdown_url: @urls.project_program_board_feature_breakdown_path(@project, feature, pi: @pi&.name),
      remove: (if @permissions.edit? && !entry.spillover
                 { url: @urls.project_program_board_feature_pi_path(@project, feature, pi: @pi&.name, lock_version: feature.lock_version),
                   confirm: remove_confirm(feature) }
               end),
      priority: feature.priority&.name,
      pi: (entry.pi_name || l(:label_pi_board_feature_no_pi) if entry.spillover) }
  end

  # What the user is asked before a feature leaves the PI: the tasks of the feature that are
  # planned in an iteration of the PI are listed.
  def remove_confirm(feature)
    @planned_by_parent ||= @grid.placed_cards.select { |_task, _team, iteration| iteration }
                                .group_by { |task, _team, _iteration| task.parent_id }
    planned = @planned_by_parent.fetch(feature.id, [])
    text = l(:text_pi_board_remove_feature_confirm, id: feature.id, subject: feature.subject, pi: @pi.name)
    return text if planned.empty?

    lines = planned.sort_by { |task, _team, _iteration| task.id }
                   .map { |task, _team, iteration| "##{task.id} #{task.subject} (#{iteration.name})" }
    "#{text}\n\n#{l(:text_pi_board_remove_feature_tasks)}\n#{lines.join("\n")}"
  end

  # The note shown when the lane filter leaves no lane.
  def no_lanes(rows)
    l(:text_pi_board_filter_no_lanes) if rows.none? && @lane_filter.active?
  end
end
