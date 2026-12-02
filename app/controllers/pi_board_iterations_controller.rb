# frozen_string_literal: true

# Administration › PI Board calendar: the PIs and iterations of the plugin's own
# calendar, for installations whose versions are releases (setting "Calendar").
# Only administrators maintain it, like Redmine's other administration pages.
class PiBoardIterationsController < ApplicationController
  layout 'admin'
  self.main_menu = false
  menu_item :pi_board_iterations

  before_action :require_admin
  before_action :find_iteration, only: [:edit, :update, :destroy]

  def index
    @pis = PiBoardCalendar.plugin_pis
    @calendar_used = PiBoardSettings.current.iteration_calendar == 'plugin'
  end

  # A new iteration follows the last one of the PI it is added to.
  def new
    pi = params[:pi].to_s
    @iteration = PiBoardIteration.new(pi: pi, number: (PiBoardIteration.where(pi: pi).maximum(:number) || 0) + 1)
  end

  def create
    @iteration = PiBoardIteration.new(iteration_params)
    if @iteration.save
      flash[:notice] = l(:notice_successful_create)
      redirect_to pi_board_iterations_path
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit; end

  def update
    if @iteration.update(iteration_params)
      flash[:notice] = l(:notice_successful_update)
      redirect_to pi_board_iterations_path
    else
      render :edit, status: :unprocessable_content
    end
  end

  # Removes the iteration and the capacities entered for it; issues keep their field values.
  def destroy
    @iteration.destroy
    flash[:notice] = l(:notice_successful_delete)
    redirect_to pi_board_iterations_path
  end

  private

  def find_iteration
    @iteration = PiBoardIteration.find(params[:id])
  rescue ActiveRecord::RecordNotFound
    render_404
  end

  def iteration_params
    params.expect(pi_board_iteration: [:pi, :number, :start_date, :end_date, :locked])
  end
end
