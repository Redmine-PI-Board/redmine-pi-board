# frozen_string_literal: true

# The team rows of a board and the people in them (from
# PiBoardContext): teams are the values of a team field or the project's
# subprojects, a person's team is a user field.
class PiBoardTeams
  # A row of the board. For a custom field team, field_value is the field's value;
  # for a subproject team, project is the subproject.
  Team = Data.define(:id, :name, :project, :field_value) do
    # A key of a hash by its id: all its values would be hashed otherwise.
    def hash = id.hash
  end

  # The settings memoize the fields they name.
  delegate :team_field, to: :@settings, private: true

  # values: PiBoardFieldValues; scope: PiBoardScope of the board.
  def initialize(project, settings, values:, scope:)
    @project = project
    @settings = settings
    @values = values
    @scope = scope
  end

  # The rows of the board, sorted by name. Tasks without a team belong to the
  # "No team" row, which is not part of this list (see #team_for).
  def teams
    @teams ||=
      if @settings.team_source == 'subprojects'
        @project.children.active.map { |child| Team.new(id: child.id.to_s, name: child.name, project: child, field_value: nil) }
      else
        (team_field&.possible_values || []).map { |value| Team.new(id: value, name: value, project: nil, field_value: value) }
      end.sort_by { |team| team.name.downcase }
  end

  # The team row an issue belongs to, or nil for "No team". For many issues,
  # preload what it reads: :project with subprojects as teams, :custom_values
  # with a team field.
  def team_for(issue)
    return teams.find { |team| issue.project.is_or_is_descendant_of?(team.project) } if @settings.team_source == 'subprojects'

    value = @values.value(issue, team_field)
    teams.find { |team| team.field_value == value }
  end

  # The issue attributes that move an issue into a team row (nil: "No team"),
  # for the write path to apply as the acting user. Empty if the issue is
  # already in that row, so an issue is never moved between projects needlessly,
  # and nil if no team field is configured. Check #team_change_errors first.
  def team_attributes(issue, team)
    if @settings.team_source == 'subprojects'
      team_for(issue) == team ? {} : { 'project_id' => row_project(team).id.to_s }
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

    target = row_project(team)
    errors = []
    errors << :text_pi_board_move_not_allowed unless issue.allowed_target_projects(user).include?(target)
    errors << :text_pi_board_move_tracker unless target.trackers.include?(issue.tracker)
    errors << :text_pi_board_move_version if issue.fixed_version && !target.shared_versions.include?(issue.fixed_version)
    errors << :text_pi_board_move_parent if issue.parent && !Issue.new(project: target).valid_parent_project?(issue.parent)
    errors
  end

  # The project a team row stands for when teams are subprojects: the
  # subproject, or the board's project for "No team". Nil when teams are values
  # of a field, as such a row has no project of its own.
  def row_project(team)
    (team ? team.project : @project) if @settings.team_source == 'subprojects'
  end

  # True when "Team of a person" is configured and the user may see it. Without it
  # the board shows teams as rows only and offers no lanes per person.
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
    @team_of ||= {}
    @team_of.fetch(user.id) { @team_of[user.id] = (team_in(person_team_field, user) if person_lanes?) }
  end

  # Whether a person has no team although "Team of a person" is configured, also if the current user may not see that
  # field: what is refused for people without a team stays refused.
  def known_teamless?(user)
    field = @settings.person_team_field
    !field.nil? && team_in(field, user).nil?
  end

  private

  def person_team_field
    field = @settings.person_team_field
    field if field && @values.shown?(field, @project)
  end

  def team_in(field, user)
    name = user.custom_value_for(field)&.value.presence
    name && teams.find { |team| team.name == name }
  end

  def members_by_team
    @members_by_team ||= @scope.members.sorted.preload(:custom_values).group_by { |user| team_of(user) }
  end
end
