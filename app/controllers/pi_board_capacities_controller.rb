# The capacity table of a PI: each person's capacity per iteration, grouped by
# team. Everyone who may view the board may read it; "Manage capacity" edits it.
class PiBoardCapacitiesController < ApplicationController
  menu_item :program_board
  helper :program_boards
  before_action :find_project_by_project_id, :authorize
  before_action :load_capacities

  def show
  end

  def update
    @errors = @capacities.update(params.fetch(:capacities, {}).to_unsafe_h)
    if @errors.empty?
      flash[:notice] = l(:notice_successful_update)
      redirect_to project_pi_board_capacity_path(@project, pi: @pi.name)
    else
      render :show, status: :unprocessable_content
    end
  end

  private

  # Without a configured board or a PI there is nothing to show but the
  # board's own notice.
  def load_capacities
    @context = PiBoardContext.new(@project)
    @permissions = PiBoardPermissions.new(@project)
    @pi = (@context.pi(params[:pi]) || @context.current_pi) if @context.configured?
    return redirect_to project_program_board_path(@project) unless @pi

    @capacities = PiBoardCapacities.new(@context, @pi)
    previous_pi = @context.pi_before(@pi)
    @previous_capacities = PiBoardCapacities.new(@context, previous_pi) if previous_pi
  end
end
