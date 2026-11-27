# frozen_string_literal: true

module ProgramBoardsHelper
  def pi_board_pi_label(pi)
    "#{pi.name} (#{format_date(pi.start_date)} – #{format_date(pi.end_date)})"
  end

  # Parameters of Redmine's time report with one filter (PB-702 AC5), by user
  # and issue.
  def pi_board_time_report_params(field, operator, values)
    { set_filter: 1, f: [field], op: { field => operator }, v: { field => values.map(&:to_s) },
      criteria: %w[user issue], columns: 'week' }
  end

  # The iteration a card can be carried over to (PB-702), or nil: for an open
  # task of an iteration that has ended, the iteration after it.
  def pi_board_carry_over_target(task)
    return if task.closed?

    iteration = @context.iteration_of(task)
    return unless iteration&.end_date && iteration.end_date < (@pi_board_today ||= User.current.today)

    @context.iteration_after(iteration)
  end

  # The path of an issue with one route lookup per request: the plan check of a
  # large board lists over a thousand issues (PB-908).
  def pi_board_issue_path(issue)
    "#{@pi_board_issues_path ||= issue_path(0).delete_suffix('0')}#{issue.id}"
  end

  # PB-804: the person of a proposed move; a person the proposal picks is marked.
  def pi_board_proposal_person(proposal)
    name = proposal.assignee&.name || l(:label_pi_board_unassigned)
    proposal.assign && proposal.assignee ? l(:label_pi_board_proposal_new_person, name: name) : name
  end

  # Where a proposed move goes: "from → to", or only where the task is when nothing fits.
  def pi_board_proposal_move(proposal)
    from = proposal.from&.name || l(:label_pi_board_unplanned)
    proposal.to ? "#{from} → #{proposal.to.name}" : from
  end

  # Why a task goes where it is proposed for, or why it cannot be placed.
  def pi_board_proposal_reason(proposal)
    case proposal.problem
    when :no_room then l(:text_pi_board_proposal_no_room)
    when :predecessor_unplaced then l(:text_pi_board_proposal_unplaced, ids: proposal.waits_for.map { |issue, *| "##{issue.id}" }.join(', '))
    else
      return l(:text_pi_board_proposal_first_room) if proposal.waits_for.empty?

      items = proposal.waits_for.map do |issue, iteration, done|
        key = done ? :text_pi_board_proposal_after_done : :text_pi_board_proposal_after_item
        l(key, id: issue.id, iteration: iteration.name, date: (format_date(done) if done))
      end
      l(:text_pi_board_proposal_after, list: items.join('; '))
    end
  end

  def pi_board_iteration_label(iteration)
    "#{iteration.name} (#{format_date(iteration.start_date)} – #{format_date(iteration.end_date)})"
  end

  # Efforts in days with the unit, e.g. "0.5 d"; several are compared as in
  # "6 / 8 d". At most two decimals, in the user's number format.
  def pi_board_days(*days)
    (@pi_board_days ||= {})[days] ||= begin
      numbers = days.map { |value| number_with_precision(value, precision: 2, strip_insignificant_zeros: true) }
      l(:label_pi_board_days, value: numbers.join(' / '))
    end
  end

  # A text of the locale, looked up once per request: a card shows several, and a
  # board has hundreds of cards (PB-1003).
  def pi_board_text(key, **values)
    (@pi_board_texts ||= {})[[key, values]] ||= l(key, **values)
  end

  # A date in the user's format, formatted once per request: the cards of a large
  # board show the same few dozen dates thousands of times (PB-908).
  def pi_board_date(date)
    (@pi_board_dates ||= {})[date] ||= format_date(date)
  end

  # What is wrong with a card in the plan (red, PB-608), as texts for the user:
  # its red dependencies, on both cards, and the forecast's findings. A dependent
  # task forecast to start before its predecessor is done has that as a forecast
  # finding of its own, so its dependency is not named twice.
  def pi_board_warnings(grid, task)
    levels = grid.dependency_levels
    red = levels.flagged_of(task).filter_map { |dependency, level| dependency if level == :red }
    red.reject { |dependency| dependency.dependent == task && levels.early_start(dependency) }
       .map { |dependency| pi_board_red_dependency_text(levels, dependency, task) } +
      grid.forecast.findings_of(task).map { |finding| pi_board_forecast_finding_text(finding) }
  end

  # Why a dependency is red, on one of its cards: its iterations are in the wrong
  # order, or (on the predecessor) the dependent task is forecast to start before
  # this task is done.
  def pi_board_red_dependency_text(levels, dependency, task)
    early = levels.early_start(dependency)
    return pi_board_conflict_text(dependency, task) if early.nil? || levels.wrong_order?(dependency)

    l(:text_pi_board_forecast_needed_early, id: early.task.id, date: pi_board_date(early.start_date),
                                            done: pi_board_date(early.predecessor_end))
  end

  # What deserves a look on a card (orange, PB-608): dependencies within one
  # iteration, which are not wrong but need the right order inside it.
  def pi_board_cautions(grid, task)
    grid.dependency_levels.flagged_of(task).select { |_, level| level == :orange }
        .map { |dependency, _| pi_board_same_iteration_text(dependency, task) }
  end

  def pi_board_forecast_finding_text(finding)
    case finding
    in PiBoardForecast::LateEnd
      l(:text_pi_board_forecast_late_end, date: pi_board_date(finding.end_date), iteration: finding.limit.name,
                                          limit: pi_board_date(finding.limit.end_date))
    in PiBoardForecast::EarlyStart
      l(:text_pi_board_forecast_early_start, date: pi_board_date(finding.start_date), id: finding.predecessor.id,
                                             done: pi_board_date(finding.predecessor_end))
    end
  end

  # What a finding of the plan check (PB-801) says. Findings about a task follow
  # the link to it: the check's heading says what is missing.
  def pi_board_finding_text(finding)
    case finding.kind
    when :dependency_red
      if finding.detail.is_a?(PiBoardForecast::EarlyStart)
        pi_board_forecast_finding_text(finding.detail)
      else
        pi_board_conflict_text(finding.detail, finding.issue)
      end
    when :dependency_orange then pi_board_same_iteration_text(finding.detail, finding.issue)
    when :forecast then pi_board_forecast_finding_text(finding.detail)
    when :team_over
      l(:text_pi_board_check_team_over, team: finding.team ? finding.team.name : l(:label_pi_board_no_team),
                                        iteration: finding.iteration.name,
                                        load: pi_board_days(finding.detail.days, finding.detail.capacity))
    when :person_over
      l(:text_pi_board_check_person_over, person: finding.person.name, iteration: finding.iteration.name,
                                          load: pi_board_days(finding.detail.days, finding.detail.capacity))
    when :undated_absence
      l(:text_pi_board_check_undated_absence, name: finding.person ? finding.person.name : l(:label_pi_board_unassigned))
    else finding.issue.subject
    end
  end

  # Where the board shows what a finding is about, as data attributes for the
  # panel's "Show" button: a card, a team's cell or header, or a person's lane
  # cell. nil if the board shows no such place: an absence and a feature are no
  # card (a feature without tasks opens its breakdown instead), and a person has
  # a lane only in the people view.
  def pi_board_finding_target(finding)
    case finding.kind
    when :undated_absence, :no_tasks then nil
    when :team_over then { team_id: finding.team&.id.to_s, iteration_id: finding.iteration.id }
    when :person_over then ({ assignee_id: finding.person.id, iteration_id: finding.iteration.id } if @lanes == 'people')
    else { issue_id: finding.issue.id }
    end
  end

  # A card's forecast, e.g. "10/12/2026 – 10/14/2026", or nil without one.
  def pi_board_forecast(grid, task)
    forecast = grid.forecast.of(task)
    [forecast.start_date, forecast.end_date].uniq.map { |date| pi_board_date(date) }.join(' – ') if forecast
  end

  # A dependency within one iteration (orange) as seen from one of its two cards.
  def pi_board_same_iteration_text(dependency, task)
    if dependency.dependent == task
      l(:text_pi_board_same_iteration_depends_on, id: dependency.predecessor.id)
    else
      l(:text_pi_board_same_iteration_needed_by, id: dependency.dependent.id)
    end
  end

  # A dependency in the wrong order (red) as seen from one of its two cards.
  def pi_board_conflict_text(conflict, task)
    if conflict.dependent == task
      l(:text_pi_board_conflict_depends_on, id: conflict.predecessor.id,
                                            iteration: @context.iteration_of(conflict.predecessor).name)
    else
      l(:text_pi_board_conflict_needed_by, id: conflict.dependent.id,
                                           iteration: @context.iteration_of(conflict.dependent).name)
    end
  end

  # The parts of a person's absences that fall into an iteration (PB-505), each
  # with its place in the iteration's days: left and width in percent. Nothing
  # for an iteration without dates.
  def pi_board_absence_bars(person, iteration)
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

  # The task's estimate, e.g. "1 d", or nil without one. An unfinished task
  # with a remaining estimate shows both, e.g. "0.75 / 1 d".
  def pi_board_estimate(task)
    estimate = @context.estimate_of(task)
    return unless estimate

    remaining = @context.remaining_estimate_of(task) unless task.closed?
    pi_board_days(*[remaining, estimate].compact)
  end

  # The name of a card's priority, only when it differs from the default one.
  def pi_board_priority(task)
    return unless task.priority

    @pi_board_default_priority = IssuePriority.default unless defined?(@pi_board_default_priority)
    task.priority.name unless task.priority == @pi_board_default_priority
  end

  # The people a task created in a cell can be given to (PB-301): everyone with a lane, also those without
  # work yet, as [name, id].
  def pi_board_cell_assignees
    return [] unless @grid

    people = @grid.lane_groups(everyone: true).flat_map(&:lanes).filter_map(&:principal).uniq
    people.sort_by { |person| person.name.to_s.downcase }.map { |person| [person.name, person.id] }
  end

  # The statuses the user may set on the card in the side panel (PB-303): the current one and the
  # transitions Redmine's workflow allows.
  def pi_board_panel_statuses(card)
    allowed = card.new_statuses_allowed_to(User.current)
    ([card.status] + allowed).uniq.map { |status| [status.name, status.id] }
  end

  # The people a card can be given to in the panel: those of the cell form, and its current person,
  # also if that one has no lane (a group, someone who left, a person with only unplanned tasks).
  def pi_board_panel_assignees(card)
    list = pi_board_cell_assignees
    current = card.assigned_to
    list += [[current.name, current.id]] if current && list.none? { |_, id| id == current.id }
    [['–', '']] + list
  end

  # The features a card can belong to in the panel: those of the PI, and its current one.
  def pi_board_panel_features(card)
    entries = @features&.entries || []
    list = entries.reject(&:spillover).map { |entry| ["##{entry.issue.id} #{entry.issue.subject}", entry.issue.id] }
    current = card.parent
    list.unshift(["##{current.id} #{current.subject}", current.id]) if current && list.none? { |_, id| id == current.id }
    [[l(:label_pi_board_card_no_feature), '']] + list
  end

  # The card filters of the board (PB-205) as hidden fields, for the forms that reload the board.
  def pi_board_card_filter_hidden_fields
    filter = @card_filter
    return ''.html_safe unless filter

    fields = filter.status_ids.map { |id| hidden_field_tag('statuses[]', id, id: nil) }
    fields << hidden_field_tag(:hide_closed, '1', id: nil) if filter.hide_closed?
    fields << hidden_field_tag(:q, filter.query, id: nil) if filter.searching?
    safe_join(fields)
  end

  # The tags of a card (PB-214), read for all the cards of the board at once.
  def pi_board_tags(grid, task)
    @pi_board_tags ||= PiBoardTags.new(grid.all_cards + grid.expected_spillovers)
    @pi_board_tags.of(task)
  end

  # The dependencies between the cards of the grid, as [predecessor, successor,
  # level] for the board to draw its lines: the issue numbers and the level of
  # the dependency ("red", "orange", "blue" or nil, see PiBoardDependencyLevels). Only
  # pairs of two cards on the board. The dependencies come from
  # PiBoardDependencies, so they are of the configured relation type and only
  # what the user may see.
  def pi_board_dependency_pairs(grid)
    ids = grid.all_cards.reject { |card| @card_filter&.hide?(card) }.to_set(&:id)
    pairs = grid.dependencies.all.filter_map do |dependency|
      pair = [dependency.predecessor.id, dependency.dependent.id]
      next unless pair.all? { |id| ids.include?(id) }

      [*pair, grid.dependency_levels.of(dependency)&.to_s]
    end
    pairs.sort_by { |pair| pair.first(2) }
  end

  # The people a task of the breakdown can be given to (PB-307): those with a lane of their own,
  # as in the lane filter, so the person's team is known. Each as [name, id, team id].
  def pi_board_assignee_options
    return [] unless @grid

    lanes = @grid.lane_groups(everyone: false).flat_map(&:lanes).select(&:principal)
    lanes.uniq(&:principal).sort_by { |lane| lane.principal.name.to_s.downcase }.map do |lane|
      [lane.principal.name, lane.principal.id, (@context.team_of(lane.principal) || lane.team)&.id.to_s]
    end
  end

  # The iterations of the PI a task can be planned into: not the locked or closed ones.
  def pi_board_iteration_options
    return [] unless @pi

    @pi.iterations.reject(&:locked?).map { |iteration| [iteration.name, iteration.id] }
  end

  # Whether the breakdown offers the lists for a task (PB-307): an open task without an iteration or
  # in an iteration of this PI. A task of another PI keeps its plain text, because the request of a
  # drop always sets the iteration and would take the task out of the other PI.
  def pi_board_breakdown_assignable?(task)
    return false if task.closed? || @pi.nil?

    iteration = @context.iteration_of(task)
    iteration.nil? || @pi.iterations.any? { |candidate| candidate.id == iteration.id }
  end

  # The list for a task's person or iteration in the breakdown (PB-307). It carries what the script
  # needs to send the same request as a drop on a lane: the move address, the lock version and the
  # PI. The choice "none" is the empty entry. The task's current person and iteration are always in
  # the list, also without a lane or in a locked iteration, so changing the other list keeps them,
  # and current_team keeps the task's team when the person has none.
  def pi_board_assign_select(task, kind, breakdown)
    people = kind == :assignee
    options = people ? pi_board_assignee_options : pi_board_iteration_options
    current = people ? task.assigned_to : @context.iteration_of(task)
    if current && options.none? { |_name, id, _team| id == current.id }
      options += [people ? [current.name, current.id, @context.team_of(current)&.id.to_s] : [current.name, current.id]]
    end
    choices = options.map { |name, id, _team| [name, id] }
    select_tag("assign_#{kind}_#{task.id}", options_for_select([['–', '']] + choices, current&.id),
               class: 'pi-breakdown__assign', 'aria-label': l(people ? :field_assigned_to : :label_pi_board_iteration),
               data: { kind: kind, issue_id: task.id, lock_version: task.lock_version, pi: @pi&.name,
                       move_url: project_program_board_card_place_path(@project, task),
                       teams: (options.to_h { |_name, id, team| [id, team] }.to_json if people),
                       current_team: (@context.team_for(task)&.id.to_s if people) })
  end

  # What the user is asked before a feature leaves the PI (PB-402): the tasks of the feature that are
  # planned in an iteration of the PI are listed.
  def pi_board_remove_confirm(grid, feature)
    @pi_board_planned_by_parent ||= grid.placed_cards.select { |_task, _team, iteration| iteration }
                                       .group_by { |task, _team, _iteration| task.parent_id }
    planned = @pi_board_planned_by_parent.fetch(feature.id, [])
    text = l(:text_pi_board_remove_feature_confirm, id: feature.id, subject: feature.subject, pi: @pi.name)
    return text if planned.empty?

    lines = planned.sort_by { |task, _team, _iteration| task.id }
                   .map { |task, _team, iteration| "##{task.id} #{task.subject} (#{iteration.name})" }
    "#{text}\n\n#{l(:text_pi_board_remove_feature_tasks)}\n#{lines.join("\n")}"
  end

  # The projects a new feature can be created in, as [name, id].
  def pi_board_feature_projects
    creator = PiBoardFeatureCreator.new(@context)
    PiBoardScope.new(@project).projects.select { |project| creator.tracker_for(project) }
                .sort_by { |project| project.name.downcase }.map { |project| [project.name, project.id] }
  end

  # The PI-Feature entries of the board by issue number (PB-203): the same entries and colors as
  # the feature panel, so the panel is the legend of the cards.
  def pi_board_feature_entries(grid)
    @pi_board_feature_entries ||= (@features || PiBoardFeatures.new(@context, @pi, PiBoardScope.new(@project), grid))
                                  .entries.index_by { |entry| entry.issue.id }
  end

  # The color of a card's PI-Feature, or nil if its parent is no PI-Feature of the board.
  def pi_board_card_color(grid, task)
    pi_board_feature_entries(grid)[task.parent_id]&.color
  end
end
