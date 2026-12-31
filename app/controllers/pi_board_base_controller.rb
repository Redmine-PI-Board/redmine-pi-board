# frozen_string_literal: true

# What every controller of the program board shares: the board's
# project with Redmine's permission check, its context and permissions, a PI from
# the request, the lookups of cards, PI-Features, teams, iterations and people, and the
# answers for errors and conflicts. Each resource of the board has a controller
# of its own on top of it.
class PiBoardBaseController < ApplicationController
  # Redmine keeps the menu item per controller.
  def self.inherited(controller)
    super
    controller.menu_item :program_board
  end

  helper :issues, :custom_fields # Redmine's words for a change (#conflict_text)
  before_action :find_project_by_project_id, :authorize
  before_action :load_board
  after_action :say_position, if: -> { !request.get? && action_name != 'grid' }
  after_action :renew_token, if: -> { request.xhr? && !request.get? }
  rescue_from ActiveRecord::StaleObjectError, with: :refuse_or_run_again

  # How often a change is tried that others overtake (#refuse_or_run_again).
  RUNS = 3

  private

  # A script whose user is no longer signed in gets 401, and the board says how to go on. Redmine answers a request for
  # JSON with 403, as if the user lacked the right.
  def require_login
    return super if User.current.logged? || !request.xhr?

    head :unauthorized
    false
  end

  # A change with the token of an earlier login is refused like one without a login. Redmine would also sign the user
  # out, who may just have signed in again in another tab. This is safe for scripts only: another website cannot send
  # the header that makes a request theirs (X-Requested-With) without the browser asking this server first.
  def handle_unverified_request
    request.xhr? ? head(:unauthorized) : super
  end

  # The token a script sends its next change with. The page has an old one after its user signed in again, in another tab
  # or by "Stay logged in". A refused request brings none: Rails skips this then.
  def renew_token
    response.set_header('X-CSRF-Token', form_authenticity_token)
  end

  # How far the change log is with this change in it: a message about a later position contains it (pi_board_refresh.js).
  def say_position
    response.set_header('X-Pi-Board-Change', PiBoardChange.latest(PiBoardScope.projects_of(@project).select(:id)).to_s)
  end

  def load_board
    @context = PiBoardContext.new(@project)
    @permissions = PiBoardPermissions.new(@project, settings: @context.settings)
  end

  # The PI the request names, or nil (also on a board that is not set up). With
  # fallback, the current PI when the request names none.
  def load_pi(fallback: false)
    return unless @context.configured?

    @pi = @context.pi(params[:pi])
    @pi ||= @context.current_pi if fallback
  end

  def scope
    @scope ||= PiBoardScope.new(@project)
  end

  # A card of the board by an issue id parameter.
  def find_card(id)
    scope.task(id)
  end

  def find_feature(id)
    scope.feature(id)
  end

  def find_team
    params[:team_id].presence && @context.teams.find { |t| t.id == params[:team_id] }
  end

  def find_iteration(id = params[:iteration_id])
    id.presence && @pi.iterations.find { |iteration| iteration.id.to_s == id.to_s }
  end

  # Whether a team or an iteration was asked for that the board does not have.
  def unknown_cell?(team, iteration)
    (params[:team_id].present? && !team) || (params[:iteration_id].present? && !iteration)
  end

  # The person a move names in assignee_id, for PiBoardIssueUpdater#move: :keep
  # without the parameter, nil for nobody, and :unknown for a person Redmine
  # does not have (the move is then refused).
  def assignee_of(move)
    return :keep unless move.key?(:assignee_id)
    return if move[:assignee_id].blank?

    Principal.active.find_by(id: move[:assignee_id]) || :unknown
  end

  def build_grid
    PiBoardGrid.new(@context, @pi, scope)
  end

  # The PI-Features of the PI with their tasks on the board.
  def build_features(grid)
    PiBoardFeatures.new(@context, @pi, scope, grid)
  end

  # Redmine's full "New issue" form, filled with what was typed (prefill), or nil without it.
  def full_form_url(prefill)
    new_project_issue_path(Project.find(prefill[:project_id]), issue: prefill.except(:project_id)) if prefill
  end

  # A change is refused if someone else changed the same since the user saw it (PiBoardConflict). If someone
  # saved the issue just between its reading and its saving here, which Redmine's lock version tells, nothing
  # of the change is saved yet: the action runs again, on what is there now.
  def refuse_or_run_again(error)
    @runs = (@runs || 1) + 1
    return refuse(error) if error.is_a?(PiBoardConflict) || @runs > RUNS

    load_board
    load_pi
    public_send(action_name)
  rescue ActiveRecord::StaleObjectError => e
    refuse_or_run_again(e)
  end

  def refuse(error)
    render_errors([conflict_text(error)], :conflict)
  end

  # Why a change was refused: who changed the same meanwhile and how, in the words of Redmine's history and
  # as far as the user may see it.
  def conflict_text(error)
    details = error.is_a?(PiBoardConflict) ? error.details.select { |detail| detail.journal.visible_details.include?(detail) } : []
    return l(:notice_issue_update_conflict) if details.empty?

    l(:text_pi_board_changed_meanwhile, id: error.record.id, who: details.map { |detail| detail.journal.user.name }.uniq.to_sentence,
                                        changes: helpers.details_to_strings(details, true).join('; '))
  end

  def render_errors(errors, status = :unprocessable_content)
    render json: { errors: errors }, status: status
  end
end
