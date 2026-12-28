# frozen_string_literal: true

# A card in the Task tab of the side panel: its form, and saving what was changed in it.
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
    return render_errors([days_problem]) if days_problem

    team = params.key?(:team_id) ? find_team : :keep
    iteration = params.key?(:iteration_id) ? find_iteration : :keep
    return render_errors([l(:text_pi_board_cell_invalid)]) if unknown_cell?(team, iteration)

    errors = PiBoardIssueUpdater.new(@context).edit(card, changes, team: team, iteration: iteration,
                                                                    lock_version: params[:lock_version].presence)
    return render_errors(errors) if errors.any?

    render json: {}
  end

  private

  # Why the estimate or the remaining estimate typed is refused, or nil: a text that is no number of
  # days would be saved as 0, one with too many decimals would be shown as another number.
  def days_problem
    typed = params.values_at(:estimated_hours, :remaining)
    return l(:text_pi_board_card_days_invalid) if typed.any? { |text| PiBoardDays.invalid?(text) }

    l(:text_pi_board_days_too_fine) if typed.any? { |text| PiBoardDays.too_fine?(text) }
  end

  # The fields of the panel that were sent. Only these are changed. A blank estimate is
  # ignored; other blank fields are cleared. The panel's estimated_hours field holds days.
  def changes
    changes = params.permit(%w[subject description parent_issue_id estimated_hours status_id assigned_to_id remaining]).to_h
    estimate = changes.delete('estimated_hours')
    changes['estimate'] = estimate if estimate.present?
    changes
  end
end
