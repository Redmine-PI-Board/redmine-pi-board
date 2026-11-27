# frozen_string_literal: true

# The proposals of the plan check (PB-804): moves that fix the red
# dependencies, as a dialog with a row per task. They only propose; the moves
# the user ticks are saved by PiBoardMovesController.
class PiBoardProposalsController < PiBoardBaseController
  helper :program_boards

  KINDS = { 'fixes' => PiBoardFixProposals }.freeze

  def show
    load_pi
    kind = KINDS[params[:id]]
    return head :not_found unless @pi && kind

    @grid = build_grid
    render partial: 'program_boards/proposals', locals: { kind: params[:id], proposals: kind.new(@grid).proposals }
  end
end
