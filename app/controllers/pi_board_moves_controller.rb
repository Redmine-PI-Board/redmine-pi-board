# frozen_string_literal: true

# Several cards moved at once (PB-804): the moves the user ticked among the
# proposals of the plan check. Each goes through the board's write path
# (PiBoardIssueUpdater#move) on its own, with the lock version the proposal
# was made with, and keeps its team; the answer says per card whether it was
# saved or Redmine's messages why not.
class PiBoardMovesController < PiBoardBaseController
  def create
    load_pi
    return render_errors([l(:text_pi_board_move_failed)], :not_found) unless @pi

    results = moves.map { |move| { id: move[:id].to_i, errors: save(move) } }
    render json: { results: results }
  end

  private

  def moves
    list = params.permit(moves: [:id, :iteration_id, :assignee_id, :lock_version])[:moves]
    list.respond_to?(:map) ? list : []
  end

  def save(move)
    issue = find_card(move[:id])
    iteration = @pi.iterations.find { |found| found.id.to_s == move[:iteration_id].to_s }
    return [l(:text_pi_board_move_failed)] unless issue && iteration

    assignee = :keep
    if move.key?(:assignee_id)
      assignee = move[:assignee_id].present? ? Principal.active.find_by(id: move[:assignee_id]) : nil
      return [l(:text_pi_board_move_failed)] if move[:assignee_id].present? && assignee.nil?
    end
    PiBoardIssueUpdater.new(@context).move(issue, iteration: iteration, team: @context.team_for(issue), assignee: assignee,
                                                  lock_version: move[:lock_version].presence)
  rescue ActiveRecord::StaleObjectError
    [l(:notice_issue_update_conflict)]
  end
end
