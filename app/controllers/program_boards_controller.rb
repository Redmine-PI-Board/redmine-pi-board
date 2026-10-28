class ProgramBoardsController < ApplicationController
  before_action :find_project
  before_action :authorize

  helper_method :cell_issues, :cell_load

  def show
    @program_increments = PiBoardProgramIncrement.where(project_id: @project.id).ordered.to_a
    @program_increment = select_program_increment
    return if @program_increment.nil?

    @iterations = @program_increment.iterations.to_a
    @teams = PiBoardTeam.where(project_id: @project.id).includes(:group).ordered.to_a
    @capacities = PiBoardCapacity.where(team_id: @teams.map(&:id),
                                        iteration_id: @iterations.map(&:id))
                                 .index_by { |c| [c.team_id, c.iteration_id] }
    build_cells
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

  # Serverseitige Sichtbarkeit: ausschließlich Issue.visible (Rollen, private Issues).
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
end