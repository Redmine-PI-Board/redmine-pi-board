# frozen_string_literal: true

# The lane filter of the board: which teams and which people it shows.
# It comes from the URL (teams[] and people[]), so it survives a reload, a refresh
# and the choice of another PI, and can be shared. Nothing selected shows all.
# Column headers and the PI backlog are not filtered. everyone=1 also shows the
# lanes of people without a team and without work.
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

  # Whether the row of the team with this id (blank: "No team") is shown. "No team" is hidden when
  # teams are selected.
  def show_team?(team_id)
    team_ids.empty? || team_ids.include?(team_id.to_s)
  end

  # Whether the lane of a person (blank: "Unassigned") in a team is shown in the people view.
  def show?(team_id, person_id)
    show_team?(team_id) && (people.empty? || people.include?(person_id.to_s.presence || UNASSIGNED))
  end

  # The URL parameters that keep the filter.
  def to_params
    { teams: team_ids, people: people }.reject { |_, value| value.empty? }
                                       .merge(everyone? ? { everyone: '1' } : {})
  end
end
