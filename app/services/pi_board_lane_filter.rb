# frozen_string_literal: true

# The lane filter of the board (PB-209): which teams and which people it shows.
# It comes from the URL (teams[] and people[]), so it survives a reload, a refresh
# and the choice of another PI, and can be shared. Nothing selected shows all.
# Column headers and the PI backlog are not filtered. everyone=1 also shows the
# lanes of people without a team and without work (PB-212).
class PiBoardLaneFilter
  UNASSIGNED = 'unassigned'

  attr_reader :team_ids, :people

  # Only teams the board knows are kept; a typo in the URL does not hide everything.
  def self.from_params(params, context)
    known = context.teams.map { |team| team.id.to_s }
    new(team_ids: Array(params[:teams]).map(&:to_s) & known, people: Array(params[:people]),
        everyone: params[:everyone] == '1')
  end

  def initialize(team_ids: [], people: [], everyone: false)
    @team_ids = Array(team_ids).map(&:to_s).reject(&:blank?).uniq
    @people = Array(people).map(&:to_s).reject(&:blank?).uniq
    @everyone = everyone
  end

  # Whether people without a team and without work get a lane too.
  def everyone?
    @everyone
  end

  def active?
    team_ids.any? || people.any?
  end

  # Whether the team row (nil: "No team") is shown. "No team" is hidden when teams
  # are selected.
  def show_team?(team)
    team_ids.empty? || (!team.nil? && team_ids.include?(team.id.to_s))
  end

  # Whether a lane (a PiBoardGrid::Lane) of the people view is shown.
  def show?(lane)
    return false unless show_team?(lane.team)
    return true if people.empty?

    lane.principal ? people.include?(lane.principal.id.to_s) : people.include?(UNASSIGNED)
  end

  # The URL parameters that keep the filter.
  def to_params
    { teams: team_ids, people: people }.reject { |_, value| value.empty? }
                                       .merge(everyone? ? { everyone: '1' } : {})
  end
end
