# The spillover review (PB-701): the unfinished tasks of an iteration, by team.
# Everyone who may view the board may read it.
class PiBoardSpilloversController < ApplicationController
  menu_item :pi_board_spillovers
  helper :program_boards
  before_action :find_project_by_project_id, :authorize
  before_action :load_review

  def show
  end

  private

  # Without a configured board there is nothing to show but the board's own
  # notice. The default iteration is the one that ended last.
  def load_review
    @context = PiBoardContext.new(@project)
    return redirect_to project_program_board_path(@project) unless @context.configured?

    @permissions = PiBoardPermissions.new(@project)
    @iterations = @context.pis.flat_map(&:iterations)
    @iteration = @iterations.find { |iteration| iteration.id.to_s == params[:iteration] } ||
                 @context.last_ended_iteration
    @spillovers = PiBoardSpillovers.new(@context, @iteration, PiBoardScope.new(@project)) if @iteration
  end
end
