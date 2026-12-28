# frozen_string_literal: true

# What a board says about efforts, dates and the problems of its tasks, in the
# user's language: "6 / 8 d", a card's estimate and forecast, its warnings and
# the findings of the plan check. One instance serves one build of a board's
# data, or one page, and keeps what it formatted: a large board shows the same
# few texts and dates thousands of times.
class PiBoardTexts
  include Redmine::I18n

  def initialize(context)
    @context = context
    @days = {}
    @texts = {}
    @dates = {}
  end

  # Efforts in days with the unit, e.g. "0.5 d"; several are compared as in
  # "6 / 8 d". At most two decimals, in the user's number format.
  def days(*days)
    @days[days] ||= begin
      numbers = days.map { |value| ActiveSupport::NumberHelper.number_to_rounded(value, precision: 2, strip_insignificant_zeros: true) }
      l(:label_pi_board_days, value: numbers.join(' / '))
    end
  end

  # A load against its capacity, e.g. "6 / 8 d", "6 d" without a capacity and "6 / ? d" where one is missing.
  def load(load)
    days(*[load.days, load.unset? ? '?' : load.capacity].compact)
  end

  # A text of the locale, looked up once: a card shows several, and a board has
  # hundreds of cards.
  def text(key, **values)
    @texts[[key, values]] ||= l(key, **values)
  end

  # A text with a number for the scripts, in its singular and its plural form, with %{count} left in for the
  # script to fill: without values I18n returns the text as written.
  def count_text(key)
    text = l(key)
    text.is_a?(Hash) ? text.slice(:one, :other) : { one: text, other: text }
  end

  # The task's estimate, e.g. "1 d", or nil without one. An unfinished task
  # with a remaining estimate shows both, e.g. "0.75 / 1 d".
  def estimate(task)
    estimate = @context.estimate_of(task)
    return unless estimate

    remaining = @context.remaining_estimate_of(task) unless task.closed?
    days(*[remaining, estimate].compact)
  end

  # A card's forecast, e.g. "10/12/2026 – 10/14/2026", or nil without one.
  def forecast(grid, task)
    forecast = grid.forecast.of(task)
    [forecast.start_date, forecast.end_date].uniq.map { |day| date(day) }.join(' – ') if forecast
  end

  # What is wrong with a card in the plan (red), as texts for the user:
  # its red dependencies, on both cards, and the forecast's findings. A dependent
  # task forecast to start before its predecessor is done has that as a forecast
  # finding of its own, so its dependency is not named twice.
  def warnings(grid, task)
    levels = grid.dependency_levels
    red = levels.flagged_of(task).filter_map { |dependency, level| dependency if level == :red }
    red.reject { |dependency| dependency.dependent == task && levels.early_start(dependency) }
       .map { |dependency| red_dependency(levels, dependency, task) } +
      grid.forecast.findings_of(task).map { |finding| forecast_finding(finding) }
  end

  # What deserves a look on a card (orange): dependencies within one
  # iteration, which are not wrong but need the right order inside it.
  def cautions(grid, task)
    grid.dependency_levels.flagged_of(task).select { |_, level| level == :orange }
        .map { |dependency, _| same_iteration(dependency, task) }
  end

  # What a finding of the plan check says. Findings about a task follow
  # the link to it: the check's heading says what is missing.
  def finding_text(finding)
    case finding.kind
    when :dependency_red
      finding.detail.is_a?(PiBoardForecast::EarlyStart) ? forecast_finding(finding.detail) : conflict(finding.detail, finding.issue)
    when :dependency_orange then same_iteration(finding.detail, finding.issue)
    when :forecast then forecast_finding(finding.detail)
    when :team_over then team_over(finding)
    when :person_over, :no_capacity then person_load(finding)
    when :undated_absence
      l(:text_pi_board_check_undated_absence, name: finding.person ? finding.person.name : l(:label_pi_board_unassigned))
    else finding.issue.subject
    end
  end

  private

  # A date in the user's format, formatted once.
  def date(date)
    @dates[date] ||= format_date(date)
  end

  # A team's load over its capacity in an iteration (finding of the plan check).
  def team_over(finding)
    l(:text_pi_board_check_team_over, team: finding.team ? finding.team.name : l(:label_pi_board_no_team),
                                      iteration: finding.iteration.name,
                                      load: load_with_unestimated(finding.detail))
  end

  # A person's load in an iteration that is over their capacity or without one (findings of the plan check).
  def person_load(finding)
    l(:text_pi_board_check_person_over, person: finding.person.name, iteration: finding.iteration.name,
                                        load: load_with_unestimated(finding.detail))
  end

  # The load of a finding, with the tasks that count for nothing in it.
  def load_with_unestimated(load)
    [load(load), (l(:label_pi_board_unestimated, count: load.unestimated) if load.unestimated.positive?)].compact.join(', ')
  end

  # Why a dependency is red, on one of its cards: its iterations are in the wrong
  # order, or (on the predecessor) the dependent task is forecast to start before
  # this task is done.
  def red_dependency(levels, dependency, task)
    early = levels.early_start(dependency)
    return conflict(dependency, task) if early.nil? || levels.wrong_order?(dependency)

    l(:text_pi_board_forecast_needed_early, id: early.task.id, date: date(early.start_date), done: date(early.predecessor_end))
  end

  def forecast_finding(finding)
    case finding
    in PiBoardForecast::LateEnd
      l(:text_pi_board_forecast_late_end, date: date(finding.end_date), iteration: finding.limit.name,
                                          limit: date(finding.limit.end_date))
    in PiBoardForecast::EarlyStart
      l(:text_pi_board_forecast_early_start, date: date(finding.start_date), id: finding.predecessor.id,
                                             done: date(finding.predecessor_end))
    end
  end

  # A dependency within one iteration (orange) as seen from one of its two cards.
  def same_iteration(dependency, task)
    if dependency.dependent == task
      l(:text_pi_board_same_iteration_depends_on, id: dependency.predecessor.id)
    else
      l(:text_pi_board_same_iteration_needed_by, id: dependency.dependent.id)
    end
  end

  # A dependency in the wrong order (red) as seen from one of its two cards.
  def conflict(conflict, task)
    if conflict.dependent == task
      l(:text_pi_board_conflict_depends_on, id: conflict.predecessor.id,
                                            iteration: @context.iteration_of(conflict.predecessor).name)
    else
      l(:text_pi_board_conflict_needed_by, id: conflict.dependent.id,
                                           iteration: @context.iteration_of(conflict.dependent).name)
    end
  end
end
