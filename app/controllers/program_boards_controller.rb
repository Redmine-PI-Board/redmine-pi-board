class ProgramBoardsController < ApplicationController
  menu_item :program_board
  helper :program_boards
  before_action :find_project_by_project_id, :authorize
  before_action :load_board

  def show
    return unless @context.configured?

    @pi = @context.pi(params[:pi]) || current_pi
    @grid = build_grid if @pi
  end

  # Moves a task into another cell (drag and drop) and answers with the new
  # loads of its old and new cell, or the reasons why the move failed.
  def move
    @pi = @context.pi(params[:pi]) if @context.configured?
    issue = PiBoardScope.new(@project).tasks.find_by(id: params[:issue_id]) if @pi
    return render_move_errors([l(:text_pi_board_move_failed)], :not_found) unless issue

    team = params[:team_id].presence && @context.teams.find { |t| t.id == params[:team_id] }
    iteration = params[:iteration_id].presence && @pi.iterations.find { |i| i.id.to_s == params[:iteration_id] }
    if (params[:team_id].present? && !team) || (params[:iteration_id].present? && !iteration)
      return render_move_errors([l(:text_pi_board_move_failed)])
    end

    source = [@context.team_for(issue), @pi.iterations.find { |i| i.id == issue.fixed_version_id }]
    errors = PiBoardIssueUpdater.new(@context).move(issue, iteration: iteration, team: team)
    return render_move_errors(errors) if errors.any?

    grid = build_grid
    cells = [source, [team, iteration]].uniq.select(&:last).map do |cell_team, cell_iteration|
      { team_id: cell_team&.id.to_s, iteration_id: cell_iteration.id.to_s,
        html: render_to_string(partial: 'load', formats: [:html], locals: { load: grid.load(cell_team, cell_iteration) }) }
    end
    render json: { cells: cells }
  end

  private

  def load_board
    @context = PiBoardContext.new(@project)
    @permissions = PiBoardPermissions.new(@project)
  end

  def build_grid
    PiBoardGrid.new(@context, @pi, PiBoardScope.new(@project))
  end

  # The PI that contains today, otherwise the next one. PIs are ordered by end
  # date, so that is the first one that has not ended yet.
  def current_pi
    today = User.current.today
    @context.pis.find { |pi| pi.end_date && pi.end_date >= today }
  end

  def render_move_errors(errors, status = :unprocessable_content)
    render json: { errors: errors }, status: status
  end
end
