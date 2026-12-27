# frozen_string_literal: true

# The spillover review: the unfinished tasks of an iteration, by team.
# Everyone who may view the board may read it. Carrying a task over
# needs "Edit program board".
class PiBoardSpilloversController < PiBoardBaseController
  menu_item :pi_board_spillovers
  helper :program_boards
  before_action :require_configured_board
  before_action :load_review, only: :show

  def show
  end

  # Carries an unfinished task over to the iteration after its own, the first
  # of the next PI for the last one of a PI, through the board's write path:
  # only the iteration changes, as an ordinary Redmine change by the acting
  # user. With the setting "Carry-over mode" on "create a follow-up task",
  # a follow-up task goes to that iteration instead and the task is
  # closed where it is. Answers the board (JSON) or the review page (redirect
  # back to it).
  def carry_over
    issue = find_card(params[:card_id])
    iteration = @context.iteration_of(issue) if issue && !issue.closed?
    target = iteration && @context.iteration_after(iteration)
    # Pressed twice, or moved meanwhile: from there the next iteration is another one than the user saw.
    raise PiBoardConflict, issue if iteration && params[:iteration].present? && params[:iteration] != iteration.id.to_s

    problem = carry_over_problem(iteration, target)
    return respond_to_carry_over(iteration, errors: [l(problem)], status: issue ? :unprocessable_content : :not_found) if problem

    respond_to_carry_over(iteration, **carry(issue, target))
  rescue ActiveRecord::StaleObjectError => e
    respond_to_carry_over(iteration, errors: [conflict_text(e)], status: :conflict)
  end

  private

  # Why the task cannot be carried over, as a locale key, or nil. A locked target refuses
  # both modes: with iterations in a custom field Redmine knows nothing of the lock.
  def carry_over_problem(iteration, target)
    if !iteration then :text_pi_board_carry_over_failed
    elsif !target then :text_pi_board_carry_over_no_next
    elsif target.locked? then :text_pi_board_iteration_locked
    end
  end

  # Carries the task over in the configured mode: { errors: } if refused, { notice: } if done.
  def carry(issue, target)
    lock_version = params[:lock_version].presence
    if @context.settings.carry_over_mode == 'follow_up'
      result = PiBoardFollowUp.new(@context).create(issue, target, lock_version: lock_version)
      return { errors: result.errors } unless result.issue

      { notice: l(:text_pi_board_followed_up, id: issue.id, follow_up: result.issue.id, iteration: target.name) }
    else
      errors = PiBoardIssueUpdater.new(@context).move(issue, iteration: target, lock_version: lock_version)
      errors.any? ? { errors: errors } : { notice: l(:text_pi_board_carried_over, id: issue.id, iteration: target.name) }
    end
  end

  def respond_to_carry_over(iteration, errors: [], notice: nil, status: :unprocessable_content)
    respond_to do |format|
      format.json { errors.empty? ? render(json: {}) : render_errors(errors, status) }
      format.html do
        if errors.empty?
          flash[:notice] = notice
        else
          flash[:error] = errors.join(' ')
        end
        redirect_to project_pi_board_spillovers_path(@project, iteration: params[:iteration].presence || iteration&.id)
      end
    end
  end

  # Without a configured board there is nothing to show but the board's own
  # notice.
  def require_configured_board
    return if @context.configured?

    respond_to do |format|
      format.json { render json: { errors: [l(:text_pi_board_carry_over_failed)] }, status: :not_found }
      format.html { redirect_to project_program_board_path(@project) }
    end
  end

  # The default iteration is the one that ended last.
  def load_review
    iterations = @context.pis.flat_map(&:iterations)
    @iteration = iterations.find { |iteration| iteration.id.to_s == params[:iteration] } ||
                 @context.last_ended_iteration
    @spillovers = PiBoardSpillovers.new(@context, @iteration, scope) if @iteration
  end
end
