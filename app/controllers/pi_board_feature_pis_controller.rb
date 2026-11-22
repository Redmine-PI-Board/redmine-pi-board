# frozen_string_literal: true

# The PI of a PI-Feature (PB-402): putting an open PI-Feature into the PI, or
# taking it out, as an ordinary change of its PI field.
class PiBoardFeaturePisController < PiBoardBaseController
  before_action :load_pi

  def create
    feature = scope.features.open.find_by(id: params[:feature_id]) if @pi
    return render_errors([l(:text_pi_board_not_found)], :not_found) unless feature

    set_pi(feature, @pi.name)
  end

  def destroy
    feature = find_feature(params[:feature_id]) if @pi
    return render_errors([l(:text_pi_board_not_found)], :not_found) unless feature && @context.pi_of(feature) == @pi.name

    set_pi(feature, nil)
  end

  private

  def set_pi(feature, pi_name)
    errors = PiBoardIssueUpdater.new(@context).set_pi(feature, pi_name, lock_version: params[:lock_version].presence)
    return render_errors(errors) if errors.any?

    render json: {}
  end
end
