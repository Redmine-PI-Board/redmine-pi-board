# frozen_string_literal: true

# The tasks of a PI on the board: finding them (the candidates of a new
# dependency) and creating one in a cell.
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

    feature = pi_feature(params[:feature_id])
    team = find_team
    iteration = find_iteration
    return render_errors([l(:text_pi_board_cell_invalid)]) if unknown_cell?(team, iteration)

    result = create_in_cell(feature, team, iteration)
    return render json: { id: result.issue.id } if result.issue

    render json: { errors: result.errors, fields: result.fields, full_form_url: full_form_url(result.prefill) },
           status: :unprocessable_content
  end

  private

  # The task in the cell, with the subject, days, assignee, tracker, description and predecessors of the request.
  def create_in_cell(feature, team, iteration)
    PiBoardTaskCreator.new(@context).create_in_cell(
      feature, subject: params[:subject], days: params[:days], assignee: Principal.active.find_by(id: params[:assignee_id]),
               team: team, iteration: iteration, tracker_id: params[:tracker_id], description: params[:description],
               predecessors: params[:predecessor_ids]
    )
  end

  # A PI-Feature of the PI by an issue id parameter; nil for a feature of another PI.
  def pi_feature(id)
    feature = find_feature(id)
    feature if feature && @context.pi_of(feature) == @pi.name
  end

  # Redmine's full "New issue" form, filled with what was typed (prefill), or nil without it.
  def full_form_url(prefill)
    new_project_issue_path(Project.find(prefill[:project_id]), issue: prefill.except(:project_id)) if prefill
  end
end
