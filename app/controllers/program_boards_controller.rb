# frozen_string_literal: true

class ProgramBoardsController < ApplicationController
  menu_item :program_board
  helper :program_boards, :pi_board_cache, :pi_board_data, :pi_board_panels, :pi_board_state
  # The board's pages and data are large (the data of 2,250 cards is about 0.7 MB)
  # and compress to a tenth; Rack's deflater compresses them for browsers that
  # accept gzip, unless a reverse proxy has compressed them already (PB-1003).
  use Rack::Deflater
  before_action :find_project_by_project_id, :authorize
  before_action :load_board
  before_action { PiBoardYjit.apply(@context.settings) }

  def show
    return unless @context.configured?

    view = PiBoardView.new(@project, params, context: @context, permissions: @permissions)
    @lanes = view.lanes
    @lane_filter = view.lane_filter
    @card_filter = view.card_filter
    @pi = view.pi
    return unless @pi

    use_view(view)
  end

  # The grid of a PI as data (PB-908), so the board can refresh it without
  # reloading the page: nothing if the board shows the current version, the
  # parts that changed since the version it shows, or the whole board (PB-909,
  # PiBoardStateHelper). The data brings the feature panel and the plan check along.
  def grid
    view = PiBoardView.new(@project, params, context: @context, permissions: @permissions, current_pi: false) if @context.configured?
    return head :not_found unless view&.pi

    use_view(view)
    state = helpers.pi_board_state
    answer = helpers.pi_board_state_answer(state, params[:version].presence)
    return head :no_content unless answer
    return render json: answer unless answer.equal?(state[:data]) && gzip_accepted?

    # The whole board, compressed once per version (PiBoardCacheHelper#pi_board_cache_gzip).
    response.headers['Content-Encoding'] = 'gzip'
    response.headers['Vary'] = 'Accept-Encoding'
    send_data helpers.pi_board_data_gzip(state), type: :json, disposition: :inline
  end

  # Moves a task into another cell (drag and drop), or onto the PI backlog
  # (backlog=1): the iteration goes, the team and the assignee stay. In the people
  # view (PB-208) a cell is a lane: assignee_id names the person (empty: unassigned).
  def move
    @pi = @context.pi(params[:pi]) if @context.configured?
    issue = PiBoardScope.new(@project).tasks.find_by(id: params[:issue_id]) if @pi
    return render_move_errors([l(:text_pi_board_move_failed)], :not_found) unless issue

    backlog = params[:backlog].present?
    team = backlog ? @context.team_for(issue) : find_team
    iteration = backlog ? nil : find_iteration
    if !backlog && ((params[:team_id].present? && !team) || (params[:iteration_id].present? && !iteration))
      return render_move_errors([l(:text_pi_board_move_failed)])
    end

    assignee = :keep
    if !backlog && params.key?(:assignee_id)
      assignee = params[:assignee_id].present? ? Principal.active.find_by(id: params[:assignee_id]) : nil
      return render_move_errors([l(:text_pi_board_move_failed)]) if params[:assignee_id].present? && assignee.nil?
    end

    place = { after_id: params[:after_id].presence&.to_i } if !backlog && params.key?(:after_id) && @context.rankable?
    cell = place ? move_cell(team, assignee, iteration, issue) : []
    errors = PiBoardIssueUpdater.new(@context).move(issue, iteration: iteration, team: team, assignee: assignee,
                                                         cell: cell, place: place,
                                                         lock_version: params[:lock_version].presence)
    return render_move_errors(errors) if errors.any?

    render json: {}
  rescue ActiveRecord::StaleObjectError
    render_move_errors([l(:notice_issue_update_conflict)], :conflict)
  end

  # Puts a PI-Feature at another place of the PI backlog: only its rank changes.
  def rank_feature
    @pi = @context.pi(params[:pi]) if @context.configured?
    feature = PiBoardScope.new(@project).features.find_by(id: params[:issue_id]) if @pi && @context.rankable?
    return render_move_errors([l(:text_pi_board_move_failed)], :not_found) unless feature

    siblings = build_features(build_grid).entries.map(&:issue).reject { |other| other.id == feature.id }
    errors = PiBoardIssueUpdater.new(@context).reorder(feature, siblings: siblings,
                                                                after_id: params[:after_id].presence&.to_i,
                                                                lock_version: params[:lock_version].presence)
    return render_move_errors(errors) if errors.any?

    render json: {}
  rescue ActiveRecord::StaleObjectError
    render_move_errors([l(:notice_issue_update_conflict)], :conflict)
  end

  # The dependencies of a card: the content of the board's dependencies dialog.
  def card_dependencies
    card = find_card
    return head :not_found unless card

    render partial: 'dependencies',
           locals: { card: card, dependencies: PiBoardDependencies.new(@context, [card]) }
  end

  # Makes a task a predecessor or successor of the card, as a Redmine relation.
  def create_dependency
    card = find_card
    other = PiBoardScope.new(@project).tasks.find_by(id: params[:other_id]) if card
    unless card && other && PiBoardDependencyUpdater::DIRECTIONS.include?(params[:direction])
      return render_move_errors([l(:text_pi_board_dependency_failed)], :not_found)
    end

    errors = PiBoardDependencyUpdater.new(@context).add(card, other, params[:direction])
    return render_move_errors(errors) if errors.any?

    render json: {}
  end

  def destroy_dependency
    card = find_card
    relation = IssueRelation.find_by(id: params[:relation_id]) if card
    return render_move_errors([l(:text_pi_board_dependency_failed)], :not_found) unless relation

    errors = PiBoardDependencyUpdater.new(@context).remove(card, relation)
    return render_move_errors(errors) if errors.any?

    render json: {}
  end

  # The candidates of a new dependency: the tasks of the PI on this board.
  def search_tasks
    @pi = @context.pi(params[:pi]) if @context.configured?
    return head :not_found unless @pi

    render json: PiBoardTaskSearch.new(build_grid).search(params[:q], exclude: params[:exclude].to_i)
  end

  # PB-402: the candidate features of a PI.
  def search_features
    @pi = @context.pi(params[:pi]) if @context.configured?
    return render json: [] unless @pi

    render json: PiBoardFeatureSearch.new(@context, @pi, PiBoardScope.new(@project)).search(params[:q])
  end

  def add_feature
    @pi = @context.pi(params[:pi]) if @context.configured?
    feature = PiBoardScope.new(@project).features.open.find_by(id: params[:issue_id]) if @pi
    return render_move_errors([l(:text_pi_board_move_failed)], :not_found) unless feature

    set_feature_pi(feature, @pi.name)
  end

  def remove_feature
    @pi = @context.pi(params[:pi]) if @context.configured?
    feature = PiBoardScope.new(@project).features.find_by(id: params[:issue_id]) if @pi
    return render_move_errors([l(:text_pi_board_move_failed)], :not_found) unless feature && @context.pi_of(feature) == @pi.name

    set_feature_pi(feature, nil)
  end

  def create_feature
    @pi = @context.pi(params[:pi]) if @context.configured?
    return render_move_errors([l(:text_pi_board_move_failed)], :not_found) unless @pi

    project = PiBoardScope.new(@project).projects.find_by(id: params[:target_project_id])
    result = PiBoardFeatureCreator.new(@context).create(project, params[:subject], params[:description],
                                                        params[:days], @pi.name)
    return render json: { id: result.issue.id } if result.issue

    render json: { errors: result.errors }, status: :unprocessable_content
  end

  # PB-301: creates a task in a cell of the board.
  def create_cell_task
    @pi = @context.pi(params[:pi]) if @context.configured?
    return render_move_errors([l(:text_pi_board_move_failed)], :not_found) unless @pi

    feature = PiBoardScope.new(@project).features.find_by(id: params[:feature_id])
    feature = nil unless feature && @context.pi_of(feature) == @pi.name
    team = find_team
    iteration = find_iteration
    if (params[:team_id].present? && !team) || (params[:iteration_id].present? && !iteration)
      return render_move_errors([l(:text_pi_board_move_failed)])
    end

    result = PiBoardTaskCreator.new(@context).create_in_cell(
      feature, subject: params[:subject], days: params[:days], assignee: Principal.active.find_by(id: params[:assignee_id]),
               team: team, iteration: iteration, tracker_id: params[:tracker_id], description: params[:description],
               predecessors: params[:predecessor_ids]
    )
    return render json: { id: result.issue.id } if result.issue

    if result.prefill
      project = Project.find(result.prefill[:project_id])
      full_form = new_project_issue_path(project, issue: result.prefill.except(:project_id))
    end
    render json: { errors: result.errors, fields: result.fields, full_form_url: full_form }, status: :unprocessable_content
  end

  # PB-303: the side panel of a card, and saving what was changed in it.
  def card_panel
    card = find_card
    return head :not_found unless card

    @pi = @context.pi(params[:pi]) if @context.configured?
    @grid = build_grid if @pi
    @features = build_features(@grid) if @grid
    render partial: 'card_panel', locals: { card: card, dependencies: PiBoardDependencies.new(@context, [card]) }
  end

  def update_card
    @pi = @context.pi(params[:pi]) if @context.configured?
    card = find_card if @pi
    return render_move_errors([l(:text_pi_board_move_failed)], :not_found) unless card

    return render_move_errors([l(:text_pi_board_card_days_invalid)]) if invalid_days_in_panel?

    team = params.key?(:team_id) ? find_team : :keep
    iteration = params.key?(:iteration_id) ? find_iteration : :keep
    if (params[:team_id].present? && team.nil?) || (params[:iteration_id].present? && iteration.nil?)
      return render_move_errors([l(:text_pi_board_move_failed)])
    end

    errors = PiBoardIssueUpdater.new(@context).edit(card, card_changes, team: team, iteration: iteration,
                                                                         lock_version: params[:lock_version].presence)
    return render_move_errors(errors) if errors.any?

    render json: {}
  rescue ActiveRecord::StaleObjectError
    render_move_errors([l(:notice_issue_update_conflict)], :conflict)
  end

  # The breakdown of a PI-Feature: its tasks and the sum of their estimates.
  def breakdown
    feature = find_feature
    return head :not_found unless feature

    @pi = @context.pi(params[:pi]) if @context.configured?
    @grid = build_grid if @pi
    render partial: 'breakdown',
           locals: { breakdown: PiBoardBreakdown.new(@context, feature, PiBoardScope.new(@project)) }
  end

  # Creates a task under the feature from a typed line, as a Redmine issue.
  def create_task
    feature = find_feature
    return render_move_errors([l(:text_pi_board_move_failed)], :not_found) unless feature

    result = PiBoardTaskCreator.new(@context).create(feature, params[:subject], params[:days], params[:tracker_id])
    return render json: { id: result.issue.id } if result.issue

    full_form = new_project_issue_path(feature.project, issue: result.prefill) if result.prefill
    render json: { errors: result.errors, full_form_url: full_form }, status: :unprocessable_content
  end

  private

  def set_feature_pi(feature, pi_name)
    errors = PiBoardIssueUpdater.new(@context).set_pi(feature, pi_name, lock_version: params[:lock_version].presence)
    return render_move_errors(errors) if errors.any?

    render json: {}
  rescue ActiveRecord::StaleObjectError
    render_move_errors([l(:notice_issue_update_conflict)], :conflict)
  end

  # Whether the estimate or the remaining estimate typed in the panel is no number of days. Such a
  # text is refused instead of being saved as 0.
  def invalid_days_in_panel?
    [:estimated_hours, :remaining].any? do |key|
      value = params[key].to_s.strip
      value.present? && !value.match?(PiBoardTaskCreator::DAYS)
    end
  end

  # The fields of the panel that were sent. Only these are changed; nothing can be deleted.
  def card_changes
    allowed = %w[subject description parent_issue_id estimated_hours status_id assigned_to_id remaining]
    changes = params.permit(*allowed).to_h
    changes['estimated_hours'] = @context.estimate_attributes(changes['estimated_hours'].to_s.tr(',', '.').to_f)['estimated_hours'] if changes['estimated_hours'].present?
    changes.delete('estimated_hours') if params.key?(:estimated_hours) && params[:estimated_hours].blank?
    changes
  end

  def find_feature
    PiBoardScope.new(@project).features.find_by(id: params[:issue_id])
  end

  # The other cards of the cell a task is dropped into, in order: the lane's in the
  # people view, the team's otherwise.
  def move_cell(team, assignee, iteration, issue)
    grid = iteration ? PiBoardGrid.new(@context, @pi, PiBoardScope.new(@project), only: iteration) : build_grid
    cards = assignee == :keep ? grid.cards(team, iteration) : grid.lane_cards(team, assignee, iteration)
    cards.reject { |card| card.id == issue.id }
  end

  def find_team
    params[:team_id].presence && @context.teams.find { |t| t.id == params[:team_id] }
  end

  def find_iteration
    params[:iteration_id].presence && @pi.iterations.find { |i| i.id.to_s == params[:iteration_id] }
  end

  # The PI-Features of the PI with their tasks on the board.
  def build_features(grid)
    PiBoardFeatures.new(@context, @pi, PiBoardScope.new(@project), grid)
  end

  def find_card
    PiBoardScope.new(@project).tasks.find_by(id: params[:issue_id])
  end

  def load_board
    @context = PiBoardContext.new(@project)
    @permissions = PiBoardPermissions.new(@project)
  end

  # Whether the browser takes a gzip-compressed answer (the Accept-Encoding header, with quality values).
  def gzip_accepted?
    encodings = Rack::Utils.q_values(request.headers['Accept-Encoding'].to_s)
    Rack::Utils.select_best_encoding(%w[gzip identity], encodings) == 'gzip'
  end

  # Shows a board view: its parts become the instance variables the templates
  # read, and the view is remembered for the pre-render after the next change.
  def use_view(view)
    view.assigns.except(:project, :context, :permissions).each { |name, value| instance_variable_set(:"@#{name}", value) }
    PiBoardPrerender.viewed(view)
  end

  def build_grid
    PiBoardGrid.new(@context, @pi, PiBoardScope.new(@project))
  end

  def render_move_errors(errors, status = :unprocessable_content)
    render json: { errors: errors }, status: status
  end
end
