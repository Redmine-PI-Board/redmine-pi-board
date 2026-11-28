# frozen_string_literal: true

# Creates absences of the board's people and changes their dates, for the
# board's lanes. Answers like a card move: nothing on success, otherwise the
# reasons why Redmine refused. Absences are deleted in Redmine itself.
class PiBoardAbsencesController < PiBoardBaseController
  def create
    person = @context.people.find { |user| user.id.to_s == params[:user_id].to_s }
    return render_errors([l(:text_pi_board_absence_person_unknown)], :not_found) unless person

    render_result updater.create_absence(person, start_date: params[:start_date], due_date: params[:due_date])
  end

  def update
    absence = @context.absences.find(params[:id])
    return render_errors([l(:text_pi_board_absence_unknown)], :not_found) unless absence

    render_result updater.move_absence(absence, start_date: params[:start_date], due_date: params[:due_date],
                                                lock_version: params[:lock_version].presence)
  end

  private

  def updater
    PiBoardIssueUpdater.new(@context)
  end

  def render_result(errors)
    errors.empty? ? render(json: {}) : render_errors(errors)
  end
end
