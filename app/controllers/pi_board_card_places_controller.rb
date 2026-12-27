# frozen_string_literal: true

# The place of a card on the board: moving it into another cell (drag and drop), onto the PI backlog
# (an empty iteration_id), or giving it a person or an iteration in the breakdown. Only what the
# request names is changed: iteration_id, team_id and assignee_id (empty: none). In the people view
# a cell is a lane of a person. A move into another team's project whose
# assignee cannot be assigned there is answered with the people who can
# (assignees), and saved when it is sent again with one of them or none.
class PiBoardCardPlacesController < PiBoardBaseController
  def update
    load_pi
    issue = find_card(params[:card_id]) if @pi
    return render_errors([l(:text_pi_board_move_failed)], :not_found) unless issue

    updater = PiBoardIssueUpdater.new(@context)
    errors = move(updater, issue)
    return render_assignee_question(errors, updater.assignee_choices) if updater.assignee_choices
    return render_errors(errors) if errors.any?

    render json: {}
  end

  private

  # With after_id to a place among the cards of the cell. A person brings their team along, unless
  # the request names one.
  def move(updater, issue)
    assignee = assignee_of(params)
    iteration = params.key?(:iteration_id) ? find_iteration : :keep
    team = params.key?(:team_id) ? find_team : team_of(assignee)
    return [l(:text_pi_board_move_failed)] if unknown_cell?(team, iteration) || assignee == :unknown

    place = { after_id: params[:after_id].presence&.to_i } if params.key?(:after_id) && @context.rankable?
    cell = place ? cell_cards(team, assignee, iteration, issue) : []
    updater.move(issue, iteration: iteration, team: team, assignee: assignee, cell: cell, place: place,
                        lock_version: params[:lock_version].presence)
  end

  def team_of(assignee)
    (@context.team_of(assignee) if assignee.is_a?(User)) || :keep
  end

  def render_assignee_question(errors, people)
    render json: { errors: errors, assignees: people.map { |person| { id: person.id, name: person.name } } }, status: :unprocessable_content
  end

  # The other cards of the cell a task is dropped into, in order: the lane's in the
  # people view, the team's otherwise. What the request does not name is the cell the task is in.
  def cell_cards(team, assignee, iteration, issue)
    team = @context.team_for(issue) if team == :keep
    iteration = @context.iteration_of(issue) if iteration == :keep
    grid = iteration ? PiBoardGrid.new(@context, @pi, scope, only: iteration) : build_grid
    cards = assignee == :keep ? grid.cards(team, iteration) : grid.lane_cards(team, assignee, iteration)
    cards.reject { |card| card.id == issue.id }
  end
end
