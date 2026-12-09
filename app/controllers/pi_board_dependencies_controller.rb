# frozen_string_literal: true

# The dependencies of a card: their list for the dependencies dialog and the
# Task tab, and making or removing one as a Redmine relation.
class PiBoardDependenciesController < PiBoardBaseController
  before_action :find_the_card

  def index
    render partial: 'program_boards/dependencies', locals: { card: @card, dependencies: PiBoardDependencies.new(@context, [@card]) }
  end

  # Makes a task a predecessor or successor of the card.
  def create
    other = find_card(params[:other_id])
    return render_errors([l(:text_pi_board_dependency_failed)], :not_found) unless other
    return render_errors([l(:text_pi_board_dependency_failed)]) unless PiBoardDependencyUpdater::DIRECTIONS.include?(params[:direction])

    respond_with_errors(PiBoardDependencyUpdater.new(@context).add(@card, other, params[:direction]))
  end

  def destroy
    relation = IssueRelation.find_by(id: params[:id])
    return render_errors([l(:text_pi_board_dependency_failed)], :not_found) unless relation

    respond_with_errors(PiBoardDependencyUpdater.new(@context).remove(@card, relation))
  end

  private

  def find_the_card
    @card = find_card(params[:card_id])
    return if @card

    action_name == 'index' ? head(:not_found) : render_errors([l(:text_pi_board_dependency_failed)], :not_found)
  end

  def respond_with_errors(errors)
    errors.any? ? render_errors(errors) : render(json: {})
  end
end
