# frozen_string_literal: true

# The plan check of a PI: every planning problem the board knows of,
# so that the plan is complete and consistent at the end of PI Planning and of
# each Iteration Planning. It computes nothing of its own beyond the plain
# field checks; loads, dependency conflicts, forecast and absences come from
# the services that also flag them on the cards. A finding about a task comes with its card (PiBoardCardData),
# the others with the board (PiBoardFindingData); the browser puts them together.
class PiBoardPlanCheck
  # The checks in the order they are listed.
  KINDS = [:no_tasks, :no_estimate, :no_assignee, :no_feature, :no_iteration, :dependency_red, :dependency_orange,
           :team_over, :person_over, :no_capacity, :forecast, :undated_absence].freeze

  # kind: one of KINDS. issue: the feature, task or absence the finding is about, nil
  # for a team or a person. team, person and iteration name the cell of a load
  # finding (team nil: "No team"). detail: the dependency (or, for a red one
  # from the forecast, the forecast finding), the
  # PiBoardLoads::Load or the forecast finding behind it.
  Finding = Data.define(:kind, :issue, :team, :person, :iteration, :detail)

  # people: whether the board shows lanes per person, so that a team's load is
  # that of its lanes, as in the team headers (PiBoardLoads#of_team_lanes).
  # snapshot: where the PI-Features are, so nothing is read.
  def initialize(grid, people: false, snapshot: nil)
    @grid = grid
    @snapshot = snapshot
    @context = grid.context
    @people = people
  end

  # The findings about one task of the PI. Done work needs no estimate, assignee or iteration.
  # A red dependency that comes from the forecast (a start before the predecessor is done) has that forecast
  # finding as its detail and is listed as a dependency only.
  def of_task(task, iteration)
    checks = task.closed? ? [] : missing(task, iteration)
    dependencies = @grid.dependency_levels.flagged_of(task).select { |dependency, _| dependency.dependent.id == task.id }
    checks.map { |kind| finding(kind, issue: task) } +
      dependencies.map { |dependency, level| dependency_finding(dependency, level) } +
      @grid.forecast.findings_of(task).grep_v(PiBoardForecast::EarlyStart).map { |found| finding(:forecast, issue: task, detail: found) }
  end

  # The other findings: about PI-Features, teams, people and absences, and about an issue that is no card but
  # depends on one.
  def of_plan
    cards = @grid.all_cards.to_set(&:id)
    outside = @grid.dependency_levels.flagged.reject { |dependency, _| cards.include?(dependency.dependent.id) }
    feature_findings + outside.map { |dependency, level| dependency_finding(dependency, level) } +
      team_findings + person_findings + absence_findings
  end

  # Whether the parent of a task is a PI-Feature. One the user may not see still counts: the task has a feature.
  def feature?(id)
    @feature_ids ||= @snapshot&.parents ||
                     Issue.where(id: @grid.all_cards.filter_map(&:parent_id).uniq,
                                 tracker_id: @context.settings.feature_tracker_ids).ids.to_set
    @feature_ids.include?(id)
  end

  # Where a finding goes within its check: by issue, team, iteration, person and,
  # for dependencies, the predecessor.
  def order_of(finding)
    detail = finding.detail
    [finding.issue&.id || 0, team_order(finding.team), finding.iteration ? @grid.columns.index(finding.iteration) || 0 : -1,
     finding.person&.id || 0, (detail.respond_to?(:predecessor) ? detail.predecessor&.id : nil) || 0]
  end

  private

  def team_order(team)
    team ? @context.teams.index(team) || -1 : @context.teams.size
  end

  def finding(kind, issue: nil, team: nil, person: nil, iteration: nil, detail: nil)
    Finding.new(kind: kind, issue: issue, team: team, person: person, iteration: iteration, detail: detail)
  end

  # The open PI-Features of the PI without any task, so that no feature is forgotten in
  # PI Planning. A task the user may not see, or one already done, still counts: the feature is
  # broken down.
  def feature_findings
    return @snapshot.childless.map { |id| finding(:no_tasks, issue: @snapshot.features[id]) } if @snapshot

    features = PiBoardFeatures.new(@context, @grid.pi, @grid.scope, @grid).pi_features
    open = features.open.ids
    broken_down = Issue.where(parent_id: open, tracker_id: @context.settings.task_tracker_ids).distinct.pluck(:parent_id)
    features.where(id: open - broken_down).map { |feature| finding(:no_tasks, issue: feature) }
  end

  # What a task still needs to be planned.
  def missing(task, iteration)
    [(:no_estimate if @context.estimate_of(task).nil?), (:no_assignee if task.assigned_to_id.nil?),
     (:no_feature unless feature?(task.parent_id)), (:no_iteration if iteration.nil?)].compact
  end

  def dependency_finding(dependency, level)
    finding(:"dependency_#{level}", issue: dependency.dependent, detail: @grid.dependency_levels.early_start(dependency) || dependency)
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
      kind = load.over? ? :person_over : (:no_capacity if load.unset?)
      finding(kind, person: person, iteration: iteration, detail: load) if kind
    end
  end

  def absence_findings
    @context.absences.undated.map { |absence| finding(:undated_absence, issue: absence, person: absence.assigned_to) }
  end
end
