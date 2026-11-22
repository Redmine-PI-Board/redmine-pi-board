# frozen_string_literal: true

# The team rows of a board and the people in them (IAEDP-166, from
# PiBoardContext): teams are the values of a team field or the project's
# subprojects (PB-103), a person's team is a user field (PB-208).
class PiBoardTeams
  # values: PiBoardFieldValues; memo: PiBoardMemo; scope: PiBoardScope of the board.
  def initialize(project, settings, values:, memo:, scope:)
    @project = project
    @settings = settings
    @values = values
    @memo = memo
    @scope = scope
  end

  # The rows of the board, sorted by name. Tasks without a team belong to the
  # "No team" row, which is not part of this list (see #team_for).
  def teams
    @teams ||=
      if @settings.team_source == 'subprojects'
        @project.children.active.map { |child| PiBoardContext::Team.new(id: child.id.to_s, name: child.name, project: child, field_value: nil) }
      else
        (team_field&.possible_values || []).map { |value| PiBoardContext::Team.new(id: value, name: value, project: nil, field_value: value) }
      end.sort_by { |team| team.name.downcase }
  end

  # The team row an issue belongs to, or nil for "No team". For many issues,
  # preload what it reads: :project with subprojects as teams, :custom_values
  # with a team field.
  def team_for(issue)
    @memo.answer(:team_for, issue.id) do
      if @settings.team_source == 'subprojects'
        teams.find { |team| issue.project.is_or_is_descendant_of?(team.project) }
      else
        value = @values.value(issue, team_field)
        teams.find { |team| team.field_value == value }
      end
    end
  end

  # The issue attributes that move an issue into a team row (nil: "No team"),
  # for the write path to apply as the acting user. Empty if the issue is
  # already in that row, so an issue is never moved between projects needlessly,
  # and nil if no team field is configured. Check #team_change_errors first.
  def team_attributes(issue, team)
    if @settings.team_source == 'subprojects'
      team_for(issue) == team ? {} : { 'project_id' => team_project(team).id.to_s }
    elsif team_field
      team_for(issue) == team ? {} : { 'custom_field_values' => { team_field.id.to_s => team&.field_value.to_s } }
    end
  end

  # Locale keys of the reasons why moving the issue into the team row would
  # fail or lose data. With subprojects as teams the issue changes its project,
  # and Redmine then silently drops a project it may not move to, and resets the
  # tracker, target version or parent that the new project does not allow.
  def team_change_errors(issue, team, user = User.current)
    return [] if @settings.team_source != 'subprojects' || team_for(issue) == team

    target = team_project(team)
    errors = []
    errors << :text_pi_board_move_not_allowed unless issue.allowed_target_projects(user).include?(target)
    errors << :text_pi_board_move_tracker unless target.trackers.include?(issue.tracker)
    errors << :text_pi_board_move_version if issue.fixed_version && !target.shared_versions.include?(issue.fixed_version)
    errors << :text_pi_board_move_parent if issue.parent && !Issue.new(project: target).valid_parent_project?(issue.parent)
    errors
  end

  # True when "Team of a person" is configured. Without it the board shows
  # teams as rows only and offers no lanes per person.
  def person_lanes?
    person_team_field.present?
  end

  # The people of a team (nil: "No team"): the active members of the board's
  # project and its subprojects whose team is that row, sorted by name as
  # Redmine sorts users. Only people the current user may see.
  def members(team)
    members_by_team.fetch(team, [])
  end

  # Everyone on the board: the people of all teams and those without a team.
  def people
    members_by_team.values.flatten
  end

  # The team row of a user, or nil for "No team": the user has no team, or one
  # that is no row of the board. A person's team is matched to the rows by
  # name. For many users, preload :custom_values.
  def team_of(user)
    @memo.answer(:team_of, user.id) do
      name = person_team_field && user.custom_value_for(person_team_field)&.value.presence
      name && teams.find { |team| team.name == name }
    end
  end

  def team_field
    return @team_field if defined?(@team_field)

    @team_field = @settings.team_field
  end

  private

  def team_project(team)
    team ? team.project : @project
  end

  def members_by_team
    @members_by_team ||= @scope.members.sorted.preload(:custom_values).group_by { |user| team_of(user) }
  end

  def person_team_field
    return @person_team_field if defined?(@person_team_field)

    @person_team_field = @settings.person_team_field
  end
end
