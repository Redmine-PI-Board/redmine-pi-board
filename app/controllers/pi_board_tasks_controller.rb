# frozen_string_literal: true

# The tasks of a PI on the board: finding them (the candidates of a new
# dependency, PB-601) and creating one in a cell (PB-301).
class PiBoardTasksController < PiBoardBaseController
  before_action :load_pi

  def index
    return head :not_found unless @pi

    render json: PiBoardTaskSearch.new(build_grid).search(params[:q], exclude: params[:exclude].to_i)
  end

  # A task in a cell: under a PI-Feature of the PI, with the cell's team and
  # iteration, an assignee and, optionally, predecessors.
  def create
    return render_errors([l(:text_pi_board_not_found)], :not_found) unless @pi

    feature = find_feature(params[:feature_id])
    feature = nil unless feature && @context.pi_of(feature) == @pi.name
    team = find_team
    iteration = find_iteration
    return render_errors([l(:text_pi_board_cell_invalid)]) if unknown_cell?(team, iteration)

    result = PiBoardTaskCreator.new(@context).create_in_cell(
      feature, subject: params[:subject], days: params[:days], assignee: Principal.active.find_by(id: params[:assignee_id]),
               team: team, iteration: iteration, tracker_id: params[:tracker_id], description: params[:description],
               predecessors: params[:predecessor_ids]
    )
    return render json: { id: result.issue.id } if result.issue

    if result.prefill
      full_form = new_project_issue_path(Project.find(result.prefill[:project_id]), issue: result.prefill.except(:project_id))
    end
    render json: { errors: result.errors, fields: result.fields, full_form_url: full_form }, status: :unprocessable_content
  end
end
