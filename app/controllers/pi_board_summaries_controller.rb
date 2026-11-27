# frozen_string_literal: true

# The summary board (PB-210): the done PI-Features of a PI by product and
# iteration, with the releases. Read-only; everyone who may view the board may
# read it. PB-211: the products shown (products[]) and whether partly done
# features are shown too (partly=1) are part of the address, so a view can be shared.
class PiBoardSummariesController < ApplicationController
  menu_item :pi_board_summary
  helper :program_boards
  before_action :find_project_by_project_id, :authorize

  def show
    @context = PiBoardContext.new(@project)
    return redirect_to project_program_board_path(@project) unless @context.configured?

    @pi = @context.pi(params[:pi]) || @context.current_pi
    return unless @pi

    @summary = PiBoardSummary.new(@context, @pi, PiBoardScope.new(@project),
                                  products: params[:products], partly: params[:partly] == '1')
  end
end
