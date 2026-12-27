# frozen_string_literal: true

# Several cards moved at once: the moves the user ticked among the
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

  # A move that others overtake is made again like every other change (#refuse_or_run_again), but alone:
  # those before it are saved.
  def save(move, runs = 1)
    issue = find_card(move[:id])
    iteration = find_iteration(move[:iteration_id])
    return [l(:text_pi_board_move_failed)] unless issue && iteration

    assignee = assignee_of(move)
    return [l(:text_pi_board_move_failed)] if assignee == :unknown

    PiBoardIssueUpdater.new(@context).move(issue, iteration: iteration, assignee: assignee, lock_version: move[:lock_version].presence)
  rescue ActiveRecord::StaleObjectError => e
    return save(move, runs + 1) if runs < RUNS && !e.is_a?(PiBoardConflict)

    [conflict_text(e)]
  end
end
