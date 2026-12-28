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

  # The keys of the rows ("The board's data"): a team row, a team's header in
  # the people view and a person's lane (by the ids, nil for none).
  def self.team_key(team_id) = "team:#{team_id}"
  def self.group_key(team_id) = "group:#{team_id}"
  def self.lane_key(team_id, person_id) = "lane:#{team_id}:#{person_id}"

  # view: the PiBoardView to build. urls: the paths (PiBoardUrls).
  def initialize(view, urls)
    @view = view
    @urls = urls
    @project = view.project
    @context = view.context
    @permissions = view.permissions
    @pi = view.pi
    @grid = view.grid
    @kept = view.kept
    @texts = @kept.piece(:texts) { PiBoardTexts.new(@context) }
  end

  # The parts of the board for the browser (PiBoardParts), and the data of those that say what is where.
  def build
    data = board
    cards = cards_data.parts
    features = @view.backlog.groups.select(&:entry).to_h { |group| [PiBoardParts.feature_name(group.entry.issue.id), feature_part(group)] }
    { data: data, parts: PiBoardParts.of(data).merge(cards, features) }
  end

  private

  def board
    people = @view.people?
    @kept.piece(:frame) { frame(people) }.merge(choices, rows: people ? people_rows : team_rows, backlog: backlog,
                                              dependency_pairs: dependency_pairs, plan_check: plan_check)
  end

  def cards_data = @cards_data ||= PiBoardCardData.new(@view, @texts)

  # Whom a task can be given to in the breakdown, those with a lane, and of which trackers a task can be created there by
  # project, each as [id, name]. Nothing for who may not edit.
  def choices
    return { assignees: [], trackers: {} } unless @permissions.edit?

    { assignees: @grid.people.map { |person| [person.id, person.name] },
      trackers: @view.features.entries.map { |entry| entry.issue.project }.uniq.to_h { |project| [project.id, @kept.piece([:trackers, project.id]) { trackers(project) }] } }
  end

  def trackers(project)
    PiBoardTaskCreator.new(@context).trackers(project).map { |tracker| [tracker.id, tracker.name] }
  end

  # What does not change with an issue.
  def frame(people)
    { people: people, editable: @permissions.edit?, rankable: @context.rankable?, texts: board_texts(people), tags_shown: PiBoardTags::SHOWN,
      urls: card_urls.merge(feature_urls), columns: @grid.columns.map { |iteration| column(iteration) }, milestones: milestones }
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

  # The URLs of a PI-Feature, as patterns too: its new tasks, its rank and its PI.
  def feature_urls
    id = URL_ID
    { tasks: (@urls.project_program_board_feature_tasks_path(@project, id) if @permissions.edit?),
      feature: (@urls.project_program_board_feature_path(@project, id) if @permissions.edit? && @context.rankable?),
      feature_pi: (@urls.project_program_board_feature_pi_path(@project, id, pi: @pi&.name) if @permissions.edit?) }
  end

  # The texts every board needs once, instead of once per card, by part of the board.
  def board_texts(people)
    header_texts(people).merge(cell_texts, card_texts, backlog_texts, plan_check_texts)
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
      features_empty: l(:text_pi_board_no_features),
      remove_feature: l(:label_pi_board_remove_feature), feature_menu: l(:label_pi_board_feature_menu),
      remove_confirm: l(:text_pi_board_remove_feature_confirm, id: '%{id}', subject: '%{subject}', pi: @pi&.name),
      remove_tasks: l(:text_pi_board_remove_feature_tasks),
      other_pi: l(:text_pi_board_feature_other_pi),
      feature_pi_failed: l(:text_pi_board_feature_pi_failed) }
  end

  # The plan check: its checks in their order, and what its groups and findings are called.
  def plan_check_texts
    { plan_check: l(:label_pi_board_plan_check), plan_check_none: l(:text_pi_board_plan_check_none), plan_check_count: @texts.count_text(:label_pi_board_plan_check_count),
      show: l(:label_pi_board_plan_check_show), unplanned: l(:label_pi_board_unplanned), unassigned: l(:label_pi_board_unassigned),
      checks: PiBoardPlanCheck::KINDS.map { |kind| [kind, l(:"label_pi_board_check_#{kind}")] } }
  end

  def column(iteration)
    { id: iteration.id, name: iteration.name, locked: iteration.locked?,
      dates: "#{format_date(iteration.start_date)} – #{format_date(iteration.end_date)}",
      # The public holidays within the iteration, at their dates.
      holidays: @context.settings.holidays.in(iteration.dates).map { |holiday| "#{format_date(holiday.date)} #{holiday.name}" } }
  end

  # The releases of the PI per column, or nil without any.
  def milestones
    milestones = @grid.milestones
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
    @grid.teams.map do |team|
      { type: 'team', key: self.class.team_key(team&.id), name: team ? team.name : l(:label_pi_board_no_team),
        cells: @grid.columns.map { |iteration| team_cell(team, iteration) } }
    end
  end

  # The people view: per team a header with the team's loads, then a lane
  # per person with a cell per iteration.
  def people_rows
    absence_people = @permissions.add_absence? ? @context.people.to_set(&:id) : Set.new
    @grid.lane_groups(everyone: @view.lane_filter.everyone?).flat_map do |group|
      next [] if group.lanes.empty?

      header = { type: 'group', key: self.class.group_key(group.team&.id), team_id: group.team&.id.to_s,
                 name: group.team ? group.team.name : l(:label_pi_board_no_team),
                 loads: @grid.columns.map { |iteration| load_data(@grid.loads.of_team_lanes(group.team, iteration)) } }
      [header] + group.lanes.map { |lane| lane_row(lane, absence_people) }
    end
  end

  def lane_row(lane, absence_people)
    person = lane.principal
    { type: 'lane', key: self.class.lane_key(lane.team&.id, person&.id),
      name: person ? person.name : l(:label_pi_board_unassigned),
      absence: ({ user_id: person.id, name: person.name } if person && absence_people.include?(person.id)),
      cells: @grid.columns.map { |iteration| lane_cell(lane, iteration) } }
  end

  # Locked iterations take drops too, so the server can say why it refuses them.
  def team_cell(team, iteration)
    { team_id: team&.id.to_s, iteration_id: iteration.id.to_s, locked: iteration.locked?,
      load: load_data(@grid.loads.of_team(team, iteration)), absences: [],
      add_task: add_task?(iteration), cards: @grid.cards(team, iteration).map(&:id) }
  end

  # A person's load against their capacity after absences; "Unassigned" has no capacity.
  def lane_cell(lane, iteration)
    person = lane.principal
    cards = @grid.lane_cards(lane.team, person, iteration)
    { team_id: lane.team&.id.to_s, iteration_id: iteration.id.to_s, assignee_id: person&.id.to_s,
      locked: iteration.locked?,
      load: load_data(person ? @grid.loads.of_person(person, iteration) : @grid.loads.of_tasks(cards)),
      absences: person ? @kept.piece([:absences, person.id, iteration.id]) { absences(person, iteration) } : [],
      add_task: add_task?(iteration), cards: cards.map(&:id) }
  end

  # "Add task" opens the form for a new task in a cell; not for a locked iteration.
  def add_task?(iteration)
    @permissions.edit? && !iteration.locked?
  end

  # load: a PiBoardLoads::Load of a cell, a person's lane or a team header.
  def load_data(load)
    @kept.piece([:load, load]) { load_texts(load) }
  end

  def load_texts(load)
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
                   issue_url: @urls.issue_path(absence.issue), lock_version: PiBoardVersion.of(absence.issue),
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

  # The dependencies between the cards of the grid, as [predecessor, successor,
  # level] for the board to draw its lines: the issue numbers and the level of
  # the dependency ("red", "orange", "blue" or nil, see PiBoardDependencyLevels). Only
  # pairs of two cards on the board. The dependencies come from
  # PiBoardDependencies, so they are of the configured relation type and only
  # what the user may see.
  def dependency_pairs
    ids = @grid.all_cards.to_set(&:id)
    pairs = @grid.dependencies.all.filter_map do |dependency|
      pair = [dependency.predecessor.id, dependency.dependent.id]
      next unless pair.all? { |id| ids.include?(id) }

      [*pair, @grid.dependency_levels.of(dependency)&.to_s]
    end
    pairs.sort_by { |pair| pair.first(2) }
  end

  # The PI-Features in their order, and the open tasks without an iteration that belong to none of them. The others
  # are listed with their feature (#feature_part).
  def backlog
    others = @view.backlog.groups.find { |group| group.entry.nil? }
    { add_features: @permissions.edit? && @pi.present?, features: @view.backlog.groups.filter_map { |group| group.entry&.issue&.id },
      others: (cards_of(others) if others) }
  end

  def cards_of(group) = (group.tasks + group.spillovers).map(&:id)

  # A PI-Feature, for the feature panel, the PI backlog and its breakdown.
  def feature_part(group)
    entry = group.entry
    cards = cards_of(group)
    @kept.piece([:feature, entry.issue.id], entry, cards) { PiBoardParts.part(PiBoardParts.feature_name(entry.issue.id), feature(entry).merge(cards: cards)) }
  end

  # planned, project and priority_key let the panel sort, group and filter the features.
  def feature(entry)
    feature = entry.issue
    priority, priority_key = @context.feature_priority_of(feature)
    { id: feature.id, lock_version: PiBoardVersion.of(feature), subject: feature.subject, color: entry.color, spillover: entry.spillover,
      pi: (entry.pi_name || l(:label_pi_board_feature_no_pi) if entry.spillover), project_id: feature.project_id, project: feature.project.name,
      priority: priority, priority_key: priority_key.to_s, issue_priority: feature.priority&.name, planned: entry.planned_state, task_ids: entry.task_ids,
      stats: "#{l(:label_pi_board_feature_tasks, count: entry.task_count)} · #{@texts.days(entry.estimate)}",
      elsewhere: entry.tasks.reject { |task| entry.task_ids.include?(task.id) }.map { |task| cards_data.row(task) }, sums: sums(entry) }
  end

  # The sums of its breakdown: what its tasks add up to against its own estimate, and what is left (open, over or ok).
  def sums(entry)
    breakdown = PiBoardBreakdown.new(@context, entry.issue, entry.tasks)
    gap = breakdown.gap_days && @texts.days(breakdown.gap_days.abs)
    state = breakdown.gap_state
    { tasks: @texts.days(breakdown.sum_days), estimate: (@texts.days(breakdown.feature_days) if gap), state: state,
      gap: ({ open: l(:text_pi_board_breakdown_open, value: gap), over: l(:text_pi_board_breakdown_over, value: gap), ok: l(:text_pi_board_breakdown_complete) }[state] if gap) }
  end

  # The findings of the plan check that are not about a card, in their order; the others are on their cards
  # (PiBoardCardData). target: where the board shows what a finding is about, if it does. group: the person and the
  # iteration under which the finding about a task is listed, with its place among the groups.
  def plan_check
    check = @view.plan_check
    check.of_plan.sort_by { |finding| check.order_of(finding) }.map { |finding| @kept.piece([:finding, finding]) { finding(finding) } }
  end

  def finding(finding)
    target = target_of(finding)
    { kind: finding.kind, id: finding.issue&.id, text: @texts.finding_text(finding), target: target,
      group: (group_of(finding.issue) if target&.key?(:issue_id)) }.compact
  end

  # A task, a team's cell or header, or a person's lane, which only the people view has.
  def target_of(finding)
    case finding.kind
    when :undated_absence, :no_tasks then nil
    when :team_over then { team_id: finding.team&.id.to_s, iteration_id: finding.iteration.id }
    when :person_over then ({ assignee_id: finding.person.id, iteration_id: finding.iteration.id } if @view.people?)
    else { issue_id: finding.issue.id }
    end
  end

  def group_of(task)
    iteration = @context.iteration_of(task)
    person = task.assigned_to&.name
    [iteration ? @grid.columns.index(iteration) || 0 : -1, person.to_s,
     "#{person || l(:label_pi_board_unassigned)}, #{iteration ? iteration.name : l(:label_pi_board_unplanned)}"]
  end
end
