# frozen_string_literal: true

# The spillover review (PB-701): the unfinished tasks of an iteration, by team.
# Everyone who may view the board may read it. Carrying a task over (PB-702)
# needs "Edit program board".
class PiBoardSpilloversController < ApplicationController
  menu_item :pi_board_spillovers
  helper :program_boards
  before_action :find_project_by_project_id, :authorize
  before_action :load_context
  before_action :load_review, only: :show

  def show
  end

  # Carries an unfinished task over to the iteration after its own, the first
  # of the next PI for the last one of a PI, through the board's write path:
  # only the iteration changes, as an ordinary Redmine change by the acting
  # user. With the setting "Carry-over mode" on "create a follow-up task"
  # (PB-703), a follow-up task goes to that iteration instead and the task is
  # closed where it is. Answers the board (JSON) or the review page (redirect
  # back to it).
  def carry_over
    issue = PiBoardScope.new(@project).tasks.find_by(id: params[:issue_id])
    iteration = issue && !issue.closed? && @context.iteration_of(issue)
    target = iteration && @context.iteration_after(iteration)
    @follow_up = nil
    errors = if !iteration then [l(:text_pi_board_carry_over_failed)]
             elsif !target then [l(:text_pi_board_carry_over_no_next)]
             elsif @context.settings.carry_over_mode == 'follow_up' then follow_up(issue, target)
             else
               PiBoardIssueUpdater.new(@context).move(issue, iteration: target, team: @context.team_for(issue),
                                                             lock_version: params[:lock_version].presence)
             end
    respond_to_carry_over(errors, issue, target, iteration)
  rescue ActiveRecord::StaleObjectError
    respond_to_carry_over([l(:notice_issue_update_conflict)], issue, target, iteration, :conflict)
  end

  private

  def follow_up(issue, target)
    result = PiBoardFollowUp.new(@context).create(issue, target, lock_version: params[:lock_version].presence)
    @follow_up = result.issue
    result.errors
  end

  def respond_to_carry_over(errors, issue, target, iteration, status = :unprocessable_content)
    respond_to do |format|
      format.json { errors.empty? ? render(json: {}) : render(json: { errors: errors }, status: status) }
      format.html do
        if errors.empty? && @follow_up
          flash[:notice] = l(:text_pi_board_followed_up, id: issue.id, follow_up: @follow_up.id, iteration: target.name)
        elsif errors.empty?
          flash[:notice] = l(:text_pi_board_carried_over, id: issue.id, iteration: target.name)
        else
          flash[:error] = errors.join(' ')
        end
        redirect_to project_pi_board_spillovers_path(@project, iteration: params[:iteration].presence || iteration&.id)
      end
    end
  end

  # Without a configured board there is nothing to show but the board's own
  # notice.
  def load_context
    @context = PiBoardContext.new(@project)
    return if @context.configured?

    respond_to do |format|
      format.json { render json: { errors: [l(:text_pi_board_carry_over_failed)] }, status: :not_found }
      format.html { redirect_to project_program_board_path(@project) }
    end
  end

  # The default iteration is the one that ended last.
  def load_review
    @permissions = PiBoardPermissions.new(@project)
    @iterations = @context.pis.flat_map(&:iterations)
    @iteration = @iterations.find { |iteration| iteration.id.to_s == params[:iteration] } ||
                 @context.last_ended_iteration
    @spillovers = PiBoardSpillovers.new(@context, @iteration, PiBoardScope.new(@project)) if @iteration
  end
end
