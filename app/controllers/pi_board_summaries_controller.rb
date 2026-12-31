# frozen_string_literal: true

# The PI summary: the planned and completed PI-Features of a PI by product and iteration, with the releases.
# Read-only; everyone who may view the board may read it. The products shown (products[]) are part of the
# address, so a view can be shared.
class PiBoardSummariesController < PiBoardBaseController
  menu_item :pi_board_summary

  def show
    return redirect_to project_program_board_path(@project) unless @context.configured?

    load_pi(fallback: true)
    return unless @pi

    @summary = PiBoardSummary.new(@context, @pi, scope, products: params[:products])
  end
end
