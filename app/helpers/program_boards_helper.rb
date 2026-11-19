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
    return unless iteration&.end_date && iteration.end_date < User.current.today

    @context.iteration_after(iteration)
  end

  def pi_board_iteration_label(iteration)
    "#{iteration.name} (#{format_date(iteration.start_date)} – #{format_date(iteration.end_date)})"
  end

  # Efforts in days with the unit, e.g. "0.5 d"; several are compared as in
  # "6 / 8 d". At most two decimals, in the user's number format.
  def pi_board_days(*days)
    numbers = days.map { |value| number_with_precision(value, precision: 2, strip_insignificant_zeros: true) }
    l(:label_pi_board_days, value: numbers.join(' / '))
  end

  # What is wrong with a card in the plan, as texts for the user.
  def pi_board_warnings(grid, task)
    grid.dependencies.conflicts_of(task).map { |conflict| pi_board_conflict_text(conflict, task) } +
      grid.forecast.findings_of(task).map { |finding| pi_board_forecast_finding_text(finding) }
  end

  def pi_board_forecast_finding_text(finding)
    case finding
    in PiBoardForecast::LateEnd
      l(:text_pi_board_forecast_late_end, date: format_date(finding.end_date), iteration: finding.limit.name,
                                          limit: format_date(finding.limit.end_date))
    in PiBoardForecast::EarlyStart
      l(:text_pi_board_forecast_early_start, date: format_date(finding.start_date), id: finding.predecessor.id,
                                             done: format_date(finding.predecessor_end))
    end
  end

  # What a finding of the plan check (PB-801) says. Findings about a task follow
  # the link to it: the check's heading says what is missing.
  def pi_board_finding_text(finding)
    case finding.kind
    when :dependency then pi_board_conflict_text(finding.detail, finding.issue)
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
  # cell. nil if the board shows no such place: an absence is no card, and a
  # person has a lane only in the people view.
  def pi_board_finding_target(finding)
    case finding.kind
    when :undated_absence then nil
    when :team_over then { team_id: finding.team&.id.to_s, iteration_id: finding.iteration.id }
    when :person_over then ({ assignee_id: finding.person.id, iteration_id: finding.iteration.id } if @lanes == 'people')
    else { issue_id: finding.issue.id }
    end
  end

  # A card's forecast, e.g. "10/12/2026 – 10/14/2026", or nil without one.
  def pi_board_forecast(grid, task)
    forecast = grid.forecast.of(task)
    [forecast.start_date, forecast.end_date].uniq.map { |date| format_date(date) }.join(' – ') if forecast
  end

  # A dependency conflict as seen from one of its two cards.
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

  # The dependencies between the cards of the grid, as [predecessor, successor,
  # flagged] for the board to draw its lines: the issue numbers and whether the
  # plan violates the dependency (PB-603, or the forecast of PB-606 AC4a). Only
  # pairs of two cards on the board. The dependencies come from
  # PiBoardDependencies, so they are of the configured relation type and only
  # what the user may see.
  def pi_board_dependency_pairs(grid)
    ids = grid.all_cards.to_set(&:id)
    early = pi_board_early_starts(grid)
    pairs = grid.dependencies.all.filter_map do |dependency|
      pair = [dependency.predecessor.id, dependency.dependent.id]
      next unless pair.all? { |id| ids.include?(id) }

      [*pair, pi_board_dependency_level(grid, dependency.predecessor, dependency.dependent, early)]
    end
    ERB::Util.json_escape(pairs.sort_by { |pair| pair.first(2) }.to_json)
  end

  # The level of a dependency for its line (PB-609, with the levels of PB-608): "red" if the dependent task
  # is planned in an earlier iteration than its predecessor or is forecast to start before it ends, "orange"
  # if both are in the same iteration, "blue" if the predecessor is planned in an earlier iteration, and nil
  # if one of them has no iteration in this PI (the line keeps its neutral color).
  def pi_board_dependency_level(grid, predecessor, dependent, early)
    return 'red' if early.include?([predecessor.id, dependent.id])

    order = grid.columns.map(&:id)
    first = order.index(@context.iteration_of(predecessor)&.id)
    second = order.index(@context.iteration_of(dependent)&.id)
    return unless first && second
    return 'red' if second < first

    second == first ? 'orange' : 'blue'
  end

  # [predecessor, dependent] issue numbers of the tasks the forecast starts before their predecessor is done.
  def pi_board_early_starts(grid)
    grid.forecast.findings.grep(PiBoardForecast::EarlyStart).map { |f| [f.predecessor.id, f.task.id] }.to_set
  end

  # [predecessor, dependent] issue numbers of the dependencies the plan violates.
  def pi_board_flagged_dependencies(grid)
    conflicts = grid.dependencies.conflicts.map { |conflict| [conflict.predecessor.id, conflict.dependent.id] }
    early = grid.forecast.findings.grep(PiBoardForecast::EarlyStart).map { |f| [f.predecessor.id, f.task.id] }
    (conflicts + early).to_set
  end
end
