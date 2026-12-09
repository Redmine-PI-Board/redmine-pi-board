# frozen_string_literal: true

# The place of a card on the board: moving it into another cell (drag and drop),
# or onto the PI backlog (backlog=1), where the iteration goes and the team and
# the assignee stay. In the people view a cell is a lane: assignee_id
# names the person (empty: unassigned). A move into another team's project whose
# assignee cannot be assigned there is answered with the people who can
# (assignees), and saved when it is sent again with one of them or none.
class PiBoardCardPlacesController < PiBoardBaseController
  def update
    load_pi
    issue = find_card(params[:card_id]) if @pi
    return render_errors([l(:text_pi_board_move_failed)], :not_found) unless issue

    errors = params[:backlog].present? ? move_to_backlog(issue) : move_to_cell(issue)
    return render_assignee_question(errors) if updater.assignee_choices
    return render_errors(errors) if errors.any?

    render json: {}
  end

  private

  # Onto the PI backlog: the iteration goes, the team and the assignee stay.
  def move_to_backlog(issue)
    updater.move(issue, iteration: nil, lock_version: lock_version)
  end

  # Into a cell, and with after_id to a place among its cards.
  def move_to_cell(issue)
    team = find_team
    iteration = find_iteration
    assignee = assignee_of(params)
    return [l(:text_pi_board_move_failed)] if unknown_cell?(team, iteration) || assignee == :unknown

    place = { after_id: params[:after_id].presence&.to_i } if params.key?(:after_id) && @context.rankable?
    cell = place ? cell_cards(team, assignee, iteration, issue) : []
    updater.move(issue, iteration: iteration, team: team, assignee: assignee, cell: cell, place: place, lock_version: lock_version)
  end

  def updater
    @updater ||= PiBoardIssueUpdater.new(@context)
  end

  def render_assignee_question(errors)
    assignees = updater.assignee_choices.map { |person| { id: person.id, name: person.name } }
    render json: { errors: errors, assignees: assignees }, status: :unprocessable_content
  end

  def lock_version
    params[:lock_version].presence
  end

  # The other cards of the cell a task is dropped into, in order: the lane's in the
  # people view, the team's otherwise.
  def cell_cards(team, assignee, iteration, issue)
    grid = iteration ? PiBoardGrid.new(@context, @pi, scope, only: iteration) : build_grid
    cards = assignee == :keep ? grid.cards(team, iteration) : grid.lane_cards(team, assignee, iteration)
    cards.reject { |card| card.id == issue.id }
  end
end
