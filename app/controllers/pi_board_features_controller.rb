# frozen_string_literal: true

# The PI-Features of a PI (PB-402, PB-404): finding candidates for the PI,
# creating one in it, and putting one at another place of the PI backlog.
class PiBoardFeaturesController < PiBoardBaseController
  before_action :load_pi

  def index
    return render json: [] unless @pi

    render json: PiBoardFeatureSearch.new(@context, @pi, scope).search(params[:q])
  end

  def create
    return render_errors([l(:text_pi_board_not_found)], :not_found) unless @pi

    project = scope.projects.find_by(id: params[:target_project_id])
    result = PiBoardFeatureCreator.new(@context).create(project, params[:subject], params[:description], params[:days], @pi.name)
    return render json: { id: result.issue.id } if result.issue

    render json: { errors: result.errors }, status: :unprocessable_content
  end

  # Another place in the PI backlog: only the rank changes.
  def update
    feature = find_feature(params[:id]) if @pi && @context.rankable?
    return render_errors([l(:text_pi_board_move_failed)], :not_found) unless feature

    siblings = build_features(build_grid).entries.map(&:issue).reject { |other| other.id == feature.id }
    errors = PiBoardIssueUpdater.new(@context).reorder(feature, siblings: siblings, after_id: params[:after_id].presence&.to_i,
                                                                lock_version: params[:lock_version].presence)
    return render_errors(errors) if errors.any?

    render json: {}
  end
end
