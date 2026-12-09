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

  before_action :find_project_by_project_id, :authorize
  before_action :load_board
  # Someone else changed the issue since the board loaded it (lock version).
  rescue_from(ActiveRecord::StaleObjectError) { render_errors([l(:notice_issue_update_conflict)], :conflict) }

  private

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
    scope.tasks.find_by(id: id)
  end

  def find_feature(id)
    scope.features.find_by(id: id)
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

  def render_errors(errors, status = :unprocessable_content)
    render json: { errors: errors }, status: status
  end
end
