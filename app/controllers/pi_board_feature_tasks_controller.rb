# frozen_string_literal: true

# A task created in the breakdown of a PI-Feature (PB-306, PB-308): its name and
# its estimate in days, as a Redmine issue below the feature.
class PiBoardFeatureTasksController < PiBoardBaseController
  def create
    feature = find_feature(params[:feature_id])
    return render_errors([l(:text_pi_board_not_found)], :not_found) unless feature

    result = PiBoardTaskCreator.new(@context).create(feature, params[:subject], params[:days], params[:tracker_id])
    return render json: { id: result.issue.id } if result.issue

    full_form = new_project_issue_path(feature.project, issue: result.prefill) if result.prefill
    render json: { errors: result.errors, full_form_url: full_form }, status: :unprocessable_content
  end
end
