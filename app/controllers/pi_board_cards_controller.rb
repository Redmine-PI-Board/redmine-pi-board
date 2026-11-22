# frozen_string_literal: true

# A card's side panel (PB-303): its form, and saving what was changed in it.
class PiBoardCardsController < PiBoardBaseController
  helper :program_boards

  def show
    card = find_card(params[:id])
    return head :not_found unless card

    load_pi
    @grid = build_grid if @pi
    @features = build_features(@grid) if @grid
    render partial: 'program_boards/card_panel', locals: { card: card, dependencies: PiBoardDependencies.new(@context, [card]) }
  end

  def update
    load_pi
    card = find_card(params[:id]) if @pi
    return render_errors([l(:text_pi_board_not_found)], :not_found) unless card
    return render_errors([l(:text_pi_board_card_days_invalid)]) if invalid_days?

    team = params.key?(:team_id) ? find_team : :keep
    iteration = params.key?(:iteration_id) ? find_iteration : :keep
    return render_errors([l(:text_pi_board_cell_invalid)]) if unknown_cell?(team, iteration)

    errors = PiBoardIssueUpdater.new(@context).edit(card, changes, team: team, iteration: iteration,
                                                                    lock_version: params[:lock_version].presence)
    return render_errors(errors) if errors.any?

    render json: {}
  end

  private

  # Whether the estimate or the remaining estimate typed is no number of days.
  # Such a text is refused instead of being saved as 0.
  def invalid_days?
    [:estimated_hours, :remaining].any? { |key| PiBoardDays.invalid?(params[key]) }
  end

  # The fields of the panel that were sent. Only these are changed; nothing can be deleted.
  def changes
    allowed = %w[subject description parent_issue_id estimated_hours status_id assigned_to_id remaining]
    changes = params.permit(*allowed).to_h
    if changes['estimated_hours'].present?
      changes['estimated_hours'] = @context.estimate_attributes(PiBoardDays.parse(changes['estimated_hours']))['estimated_hours']
    end
    changes.delete('estimated_hours') if params.key?(:estimated_hours) && params[:estimated_hours].blank?
    changes
  end
end
