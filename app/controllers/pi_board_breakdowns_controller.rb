# frozen_string_literal: true

# The breakdown of a PI-Feature: its tasks and the sum of their estimates.
class PiBoardBreakdownsController < PiBoardBaseController
  helper :program_boards

  def show
    feature = find_feature(params[:feature_id])
    return head :not_found unless feature

    load_pi
    @grid = build_grid if @pi
    # The task trackers the user may create a task of here; none without "Edit program board".
    trackers = @permissions.edit? ? PiBoardTaskCreator.new(@context).trackers(feature.project) : []
    render partial: 'program_boards/breakdown', locals: { breakdown: PiBoardBreakdown.new(@context, feature, scope), trackers: trackers }
  end
end
