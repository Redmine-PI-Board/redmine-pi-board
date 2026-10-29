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

  # PATCH: verschiebt ein Issue in eine Zelle. Leere team_id und iteration_id
  # entfernen die Platzierung (Issue zurück in "Ohne Team").
  def update_placement
    program_increment = PiBoardProgramIncrement.find_by(id: params[:pi_id], project_id: @project.id)
    issue = Issue.visible(User.current).find_by(id: params[:issue_id], project_id: @project.id)
    if program_increment.nil? || issue.nil?
      return render_placement_error(:not_found, l(:label_pi_board_move_failed))
    end

    team_id = params[:team_id].presence
    iteration_id = params[:iteration_id].presence
    team = team_id && PiBoardTeam.find_by(id: team_id, project_id: @project.id)
    iteration = iteration_id && program_increment.iterations.find_by(id: iteration_id)
    if (team_id && team.nil?) || (iteration_id && iteration.nil?)
      return render_placement_error(:unprocessable_entity, l(:label_pi_board_move_failed))
    end

    placement = PiBoardPlacement.find_or_initialize_by(issue_id: issue.id,
                                                       program_increment_id: program_increment.id)
    previous = [placement.team_id, placement.iteration_id]

    if team.nil? && iteration.nil?
      placement.destroy if placement.persisted?
    else
      placement.team = team
      placement.iteration = iteration
      unless placement.save
        return render_placement_error(:unprocessable_entity,
                                      placement.errors.full_messages.to_sentence)
      end
    end

    cells = [previous, [team&.id, iteration&.id]].uniq.filter_map do |t_id, i_id|
      next if t_id.nil? || i_id.nil?

      load_cell_json(program_increment, t_id, i_id)
    end
    render json: { ok: true, cells: cells }
  rescue ActiveRecord::RecordNotUnique
    render_placement_error(:conflict, l(:label_pi_board_move_failed))
  end

  private

  def find_project
    @project = Project.find(params[:project_id])
  rescue ActiveRecord::RecordNotFound
    render_404
  end

  def select_program_increment
    if params[:pi_id].present?
      selected = @program_increments.find { |pi| pi.id == params[:pi_id].to_i }
      return selected if selected
    end
    PiBoardProgramIncrement.default_among(@program_increments, User.current.today)
  end

  def build_cells
    placements = PiBoardPlacement.where(program_increment_id: @program_increment.id).index_by(&:issue_id)
    team_ids = @teams.map(&:id)
    iteration_ids = @iterations.map(&:id)
    placed_ids = placements.keys.presence || [0]

    issues = Issue.visible(User.current)
                  .where(project_id: @project.id)
                  .joins(:status)
                  .where("#{IssueStatus.table_name}.is_closed = ? OR #{Issue.table_name}.id IN (?)",
                         false, placed_ids)
                  .preload(:tracker, :status, :assigned_to)
                  .order(:id)

    @cells = {}
    issues.each do |issue|
      placement = placements[issue.id]
      team_id = placement&.team_id
      iteration_id = placement&.iteration_id
      team_id = nil unless team_ids.include?(team_id)
      iteration_id = nil if team_id.nil? || !iteration_ids.include?(iteration_id)
      (@cells[[team_id, iteration_id]] ||= []) << issue
    end
  end

  def cell_issues(team_id, iteration_id)
    @cells.fetch([team_id, iteration_id], [])
  end

  def cell_load(team_id, iteration_id)
    issues = cell_issues(team_id, iteration_id)
    {
      hours: issues.sum { |i| i.estimated_hours.to_f },
      unestimated: issues.count { |i| i.estimated_hours.nil? },
      capacity: @capacities[[team_id, iteration_id]]&.hours&.to_f
    }
  end

  # Load einer Zelle direkt aus der DB, mit denselben Sichtbarkeitsregeln wie die Seite.
  def load_cell_json(program_increment, team_id, iteration_id)
    issue_ids = PiBoardPlacement.where(program_increment_id: program_increment.id,
                                       team_id: team_id, iteration_id: iteration_id).pluck(:issue_id)
    issues = Issue.visible(User.current).where(project_id: @project.id, id: issue_ids)
    stats = {
      hours: issues.sum(:estimated_hours).to_f,
      unestimated: issues.where(estimated_hours: nil).count,
      capacity: PiBoardCapacity.find_by(team_id: team_id, iteration_id: iteration_id)&.hours&.to_f
    }
    {
      team_id: team_id,
      iteration_id: iteration_id,
      over_capacity: !stats[:capacity].nil? && stats[:hours] > stats[:capacity],
      html: render_to_string(partial: 'load', formats: [:html], locals: { stats: stats })
    }
  end

  def render_placement_error(status, message)
    render json: { ok: false, error: message }, status: status
  end
end