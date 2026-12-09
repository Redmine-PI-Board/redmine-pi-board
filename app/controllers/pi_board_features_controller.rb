# frozen_string_literal: true

# The PI-Features of a PI: finding candidates for the PI,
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

  # Another place in the PI backlog: only the rank changes. Only the PI's own features are
  # ranked here; a feature of another PI listed for its tasks here (a spillover) keeps the rank
  # of its own PI's backlog, so it cannot be moved and is no neighbour of a moved feature.
  def update
    feature = find_feature(params[:id]) if @pi && @context.rankable?
    entries = feature ? build_features(build_grid).entries : []
    own = entries.reject(&:spillover).map(&:issue)
    return render_errors([l(:text_pi_board_feature_move_failed)], :not_found) unless own.any? { |other| other.id == feature.id }

    errors = reorder(feature, own, own_feature_at(entries, feature))
    return render_errors(errors) if errors.any?

    render json: {}
  end

  private

  # Puts the feature before the own feature with the id after_id (nil: at the end) among the
  # other own features.
  def reorder(feature, own, after_id)
    siblings = own.reject { |other| other.id == feature.id }
    PiBoardIssueUpdater.new(@context).reorder(feature, siblings: siblings, after_id: after_id,
                                                       lock_version: params[:lock_version].presence)
  end

  # The id of the own feature the moved one goes before: the one it was dropped before, or,
  # dropped before a spillover, the next own feature after that (nil: at the end).
  def own_feature_at(entries, feature)
    after_id = params[:after_id].presence&.to_i
    index = after_id && entries.index { |entry| entry.issue.id == after_id }
    return unless index

    entries.drop(index).find { |entry| !entry.spillover && entry.issue.id != feature.id }&.issue&.id
  end
end
