# frozen_string_literal: true

# The breakdown of a PI-Feature (PB-306): its tasks and the sum of their estimates.
class PiBoardBreakdownsController < PiBoardBaseController
  helper :program_boards

  def show
    feature = find_feature(params[:feature_id])
    return head :not_found unless feature

    load_pi
    @grid = build_grid if @pi
    render partial: 'program_boards/breakdown', locals: { breakdown: PiBoardBreakdown.new(@context, feature, scope) }
  end
end
