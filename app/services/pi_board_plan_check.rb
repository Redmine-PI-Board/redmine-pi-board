# frozen_string_literal: true

# The plan check of a PI (PB-801): every planning problem the board knows of,
# so that the plan is complete and consistent at the end of PI Planning and of
# each Iteration Planning. It computes nothing of its own beyond the plain
# field checks; loads, dependency conflicts, forecast and absences come from
# the services that also flag them on the cards.
class PiBoardPlanCheck
  # The checks in the order they are listed.
  KINDS = [:no_tasks, :no_estimate, :no_assignee, :no_feature, :no_iteration, :dependency_red, :dependency_orange,
           :team_over, :person_over, :forecast, :undated_absence].freeze

  # kind: one of KINDS. issue: the feature, task or absence the finding is about, nil
  # for a team or a person. team, person and iteration name the cell of a load
  # finding (team nil: "No team"). detail: the dependency (or, for a red one
  # from the forecast, the forecast finding), the
  # PiBoardLoads::Load or the forecast finding behind it.
  Finding = Data.define(:kind, :issue, :team, :person, :iteration, :detail)

  attr_reader :grid, :people

  # people: whether the board shows lanes per person, so that a team's load is
  # that of its lanes, as in the team headers (PiBoardLoads#of_team_lanes).
  # features: the PI-Features of the board (PiBoardFeatures) when they are built
  # already, so the check does not load them a second time.
  def initialize(grid, people: false, features: nil)
    @grid = grid
    @context = grid.context
    @people = people
    @features = features
  end

  def findings
    @findings ||= feature_findings + task_findings + dependency_findings + team_findings + person_findings + forecast_findings +
                  absence_findings
  end

  def count
    findings.size
  end

  # The findings by check, in the order of KINDS, without empty checks.
  def by_kind
    findings.group_by(&:kind).sort_by { |kind, _| KINDS.index(kind) }
            .map { |kind, kind_findings| [kind, kind_findings.sort_by { |finding| order_of(finding) }] }
  end

  # What a finding is about, the same in every build: an update by changes
  # (PB-909) replaces findings by it.
  def self.key(finding)
    detail = finding.detail
    other = detail.respond_to?(:predecessor) ? detail.predecessor&.id : nil
    [finding.kind, finding.issue&.id, finding.team&.id, finding.person&.id, finding.iteration&.id, other].join(':')
  end

  # Where a finding goes within its check: by issue, team, iteration, person and,
  # for dependencies and forecasts, the predecessor.
  def order_of(finding)
    detail = finding.detail
    [finding.issue&.id || 0, team_order(finding.team), finding.iteration ? @grid.columns.index(finding.iteration) || 0 : -1,
     finding.person&.id || 0, (detail.respond_to?(:predecessor) ? detail.predecessor&.id : nil) || 0]
  end

  # The iteration a task of the check sits in, nil without one: the panel groups the findings by it (PB-220).
  def iteration_of(task)
    @iterations ||= open_tasks.to_h { |card, _, iteration| [card.id, iteration] }
    @iterations[task.id]
  end

  private

  def team_order(team)
    team ? @context.teams.index(team) || -1 : @context.teams.size
  end

  def finding(kind, issue: nil, team: nil, person: nil, iteration: nil, detail: nil)
    Finding.new(kind: kind, issue: issue, team: team, person: person, iteration: iteration, detail: detail)
  end

  # The open tasks of the PI: done work needs no estimate, assignee or iteration.
  def open_tasks
    @open_tasks ||= @grid.placed_cards.reject { |task, _, _| task.closed? }
  end

  # The open PI-Features of the PI without any task (PB-803), so that no feature is forgotten in
  # PI Planning. A task the user may not see, or one already done, still counts: the feature is
  # broken down.
  def feature_findings
    features = (@features || PiBoardFeatures.new(@context, @grid.pi, @grid.scope, @grid)).entries
                              .reject { |entry| entry.spillover || entry.issue.closed? }.map(&:issue)
    broken_down = Issue.where(parent_id: features.map(&:id), tracker_id: @context.settings.task_tracker_ids)
                       .distinct.pluck(:parent_id).to_set
    features.reject { |feature| broken_down.include?(feature.id) }.map { |feature| finding(:no_tasks, issue: feature) }
  end

  def task_findings
    checks = { no_estimate: ->(task, _) { @context.estimate_of(task).nil? },
               no_assignee: ->(task, _) { task.assigned_to_id.nil? },
               no_feature: ->(task, _) { !feature_ids.include?(task.parent_id) },
               no_iteration: ->(_, iteration) { iteration.nil? } }
    checks.flat_map do |kind, check|
      open_tasks.filter_map { |task, _, iteration| finding(kind, issue: task) if check.call(task, iteration) }
    end
  end

  # The parents of the open tasks that are PI-Features. A parent the user may
  # not see still counts: the task has a feature.
  def feature_ids
    @feature_ids ||= Issue.where(id: open_tasks.filter_map { |task, _, _| task.parent_id }.uniq,
                                 tracker_id: @context.settings.feature_tracker_ids).pluck(:id).to_set
  end

  # The red and orange dependencies (PB-608), each as a finding of its dependent
  # task. A red one that comes from the forecast (a start before the predecessor
  # is done) has that forecast finding as its detail and is listed here only.
  def dependency_findings
    levels = @grid.dependency_levels
    levels.flagged.map do |dependency, level|
      finding(:"dependency_#{level}", issue: dependency.dependent, detail: levels.early_start(dependency) || dependency)
    end
  end

  def team_findings
    teams = @people ? @context.teams + [nil] : @grid.teams
    teams.product(@grid.columns).filter_map do |team, iteration|
      load = @people ? @grid.loads.of_team_lanes(team, iteration) : @grid.loads.of_team(team, iteration)
      finding(:team_over, team: team, iteration: iteration, detail: load) if load.over?
    end
  end

  def person_findings
    @context.people.product(@grid.columns).filter_map do |person, iteration|
      load = @grid.loads.of_person(person, iteration)
      finding(:person_over, person: person, iteration: iteration, detail: load) if load.over?
    end
  end

  # The forecast's findings except the early starts, which are red dependencies.
  def forecast_findings
    @grid.forecast.findings.grep_v(PiBoardForecast::EarlyStart).map { |found| finding(:forecast, issue: found.task, detail: found) }
  end

  def absence_findings
    @context.absences.undated.map { |absence| finding(:undated_absence, issue: absence, person: absence.assigned_to) }
  end
end
