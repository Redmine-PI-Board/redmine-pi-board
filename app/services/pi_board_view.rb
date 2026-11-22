# frozen_string_literal: true

# What one user sees of a program board (PB-908): the PI, the view chosen with
# the request's parameters (lanes, lane and card filters) and the grid with its
# panels. The board's page, its refresh and the pre-render after a change
# (PiBoardPrerender) all build it this way, so they share their cache entries.
class PiBoardView
  # The request parameters a view is made of.
  PARAMS = [:pi, :lanes, :everyone, :hide_closed, :q, { teams: [], people: [], statuses: [] }].freeze

  attr_reader :project, :context, :permissions, :pi, :lanes, :lane_filter, :card_filter

  # params: the request's parameters, or those of #to_params. Without a PI in
  # them, the current one (current_pi: false for none).
  # card_ids, rows: build the grid of these cards only, with the rows of the
  # whole board ({ lanes:, no_team: }, see PiBoardGrid) (PB-909, PiBoardStateHelper).
  def initialize(project, params, context: PiBoardContext.new(project), permissions: PiBoardPermissions.new(project),
                 current_pi: true, card_ids: nil, rows: {})
    params = (params.respond_to?(:permit) ? params.permit(*PARAMS) : params).to_h.with_indifferent_access
    @project = project
    @context = context
    @permissions = permissions
    @lanes = context.person_lanes? && params[:lanes] != 'teams' ? 'people' : 'teams'
    @lane_filter = PiBoardLaneFilter.from_params(params, context)
    @card_filter = PiBoardCardFilter.from_params(params)
    @pi = context.pi(params[:pi]) || (context.current_pi if current_pi)
    @card_ids = card_ids
    @rows = rows
  end

  def people? = lanes == 'people'

  def grid
    @grid ||= PiBoardGrid.new(context, pi, scope, ids: @card_ids, **@rows)
  end

  def features
    @features ||= PiBoardFeatures.new(context, pi, scope, grid)
  end

  def backlog
    @backlog ||= PiBoardBacklog.new(features, grid)
  end

  def plan_check
    @plan_check ||= PiBoardPlanCheck.new(grid, people: people?, features: features)
  end

  # The parameters that build this view again.
  def to_params
    { pi: pi&.name, lanes: lanes }.merge(lane_filter.to_params).merge(card_filter.to_params)
  end

  # The instance variables the board's templates and helpers read.
  def assigns
    { project: project, context: context, permissions: permissions, pi: pi, lanes: lanes, lane_filter: lane_filter,
      card_filter: card_filter, grid: grid, features: features, backlog: backlog, plan_check: plan_check }
  end

  private

  def scope
    @scope ||= PiBoardScope.new(project)
  end
end
