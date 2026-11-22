# frozen_string_literal: true

# Creates absences of the board's people and changes their dates, for the
# board's lanes. Answers like a card move: nothing on success, otherwise the
# reasons why Redmine refused. Absences are deleted in Redmine itself.
class PiBoardAbsencesController < ApplicationController
  before_action :find_project_by_project_id, :authorize
  before_action :load_board

  def create
    person = @context.people.find { |user| user.id.to_s == params[:user_id].to_s }
    return render_errors([l(:text_pi_board_absence_person_unknown)], :not_found) unless person

    render_result @updater.create_absence(person, start_date: params[:start_date], due_date: params[:due_date])
  end

  def update
    absence = @context.absences.find(params[:id])
    return render_errors([l(:text_pi_board_absence_unknown)], :not_found) unless absence

    render_result @updater.move_absence(absence, start_date: params[:start_date], due_date: params[:due_date],
                                                 lock_version: params[:lock_version].presence)
  rescue ActiveRecord::StaleObjectError
    render_errors([l(:notice_issue_update_conflict)], :conflict)
  end

  private

  def load_board
    @context = PiBoardContext.new(@project)
    @updater = PiBoardIssueUpdater.new(@context)
  end

  def render_result(errors)
    errors.empty? ? render(json: {}) : render_errors(errors)
  end

  def render_errors(errors, status = :unprocessable_content)
    render json: { errors: errors }, status: status
  end
end
