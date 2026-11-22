# frozen_string_literal: true

# The place of a card on the board: moving it into another cell (drag and drop),
# or onto the PI backlog (backlog=1), where the iteration goes and the team and
# the assignee stay. In the people view (PB-208) a cell is a lane: assignee_id
# names the person (empty: unassigned).
class PiBoardCardPlacesController < PiBoardBaseController
  def update
    load_pi
    issue = find_card(params[:card_id]) if @pi
    return render_errors([l(:text_pi_board_move_failed)], :not_found) unless issue

    backlog = params[:backlog].present?
    team = backlog ? @context.team_for(issue) : find_team
    iteration = backlog ? nil : find_iteration
    return render_errors([l(:text_pi_board_move_failed)]) if !backlog && unknown_cell?(team, iteration)

    assignee = :keep
    if !backlog && params.key?(:assignee_id)
      assignee = params[:assignee_id].present? ? Principal.active.find_by(id: params[:assignee_id]) : nil
      return render_errors([l(:text_pi_board_move_failed)]) if params[:assignee_id].present? && assignee.nil?
    end

    place = { after_id: params[:after_id].presence&.to_i } if !backlog && params.key?(:after_id) && @context.rankable?
    cell = place ? cell_cards(team, assignee, iteration, issue) : []
    errors = PiBoardIssueUpdater.new(@context).move(issue, iteration: iteration, team: team, assignee: assignee,
                                                           cell: cell, place: place, lock_version: params[:lock_version].presence)
    return render_errors(errors) if errors.any?

    render json: {}
  end

  private

  # The other cards of the cell a task is dropped into, in order: the lane's in the
  # people view, the team's otherwise.
  def cell_cards(team, assignee, iteration, issue)
    grid = iteration ? PiBoardGrid.new(@context, @pi, scope, only: iteration) : build_grid
    cards = assignee == :keep ? grid.cards(team, iteration) : grid.lane_cards(team, assignee, iteration)
    cards.reject { |card| card.id == issue.id }
  end
end
