# frozen_string_literal: true

# The proposals of the plan check: moves that fix the red dependencies
# (PB-804) and a plan for the unplanned tasks (PB-805), as a dialog with a row
# per task. They only propose; the moves the user ticks are saved by
# PiBoardMovesController.
class PiBoardProposalsController < PiBoardBaseController
  helper :program_boards

  KINDS = { 'fixes' => PiBoardFixProposals, 'plan' => PiBoardPlanProposals }.freeze

  def show
    load_pi
    kind = KINDS[params[:id]]
    return head :not_found unless @pi && kind

    @grid = build_grid
    render partial: 'program_boards/proposals', locals: { kind: params[:id], proposals: kind.new(@grid).proposals }
  end
end
