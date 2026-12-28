# frozen_string_literal: true

# What one user sees of a program board: the PI, the view chosen with
# the request's parameters (lanes, lane and card filters) and the grid with its
# panels. The board's page and its refresh both build it this way, so they share
# their state (PiBoardStateStore, keyed by PiBoardStateKey).
class PiBoardView
  # The request parameters a view is made of.
  PARAMS = [:pi, :lanes, :everyone, :hide_closed, :q, { teams: [], people: [], statuses: [] }].freeze

  attr_reader :project, :context, :permissions, :pi, :lanes, :lane_filter, :card_filter, :kept

  # params: the request's parameters, or those of #to_params. Without a PI in
  # them, the current one (current_pi: false for none).
  # snapshot: what the view is worked out from; without it, it is read from Redmine. kept: what the last view of the
  # same snapshot, but for the changed issues, was made of (PiBoardKept).
  def initialize(project, params, context: PiBoardContext.new(project),
                 permissions: PiBoardPermissions.new(project, settings: context.settings), current_pi: true,
                 snapshot: nil, kept: PiBoardKept.new)
    params = (params.respond_to?(:permit) ? params.permit(*PARAMS) : params).to_h.with_indifferent_access
    @project = project
    @context = context
    @permissions = permissions
    @lanes = context.person_lanes? && params[:lanes] != 'teams' ? 'people' : 'teams'
    @lane_filter = PiBoardLaneFilter.from_params(params, context)
    @card_filter = PiBoardCardFilter.from_params(params)
    @pi = context.pi(params[:pi]) || (context.current_pi if current_pi)
    @snapshot = snapshot
    @kept = kept
  end

  # This view worked out from a snapshot (PiBoardSnapshot).
  def of(snapshot, kept: PiBoardKept.new)
    self.class.new(project, to_params, context: PiBoardCardContext.new(snapshot.context), permissions: permissions,
                                       current_pi: false, snapshot: snapshot, kept: kept)
  end

  def people? = lanes == 'people'

  def grid
    @grid ||= PiBoardGrid.new(context, pi, scope, snapshot: @snapshot, kept: kept)
  end

  def features
    @features ||= PiBoardFeatures.new(context, pi, scope, grid, snapshot: @snapshot)
  end

  def backlog
    @backlog ||= PiBoardBacklog.new(features, grid)
  end

  def plan_check
    @plan_check ||= PiBoardPlanCheck.new(grid, people: people?, snapshot: @snapshot)
  end

  # The parameters that build this view again.
  def to_params
    { pi: pi&.name, lanes: lanes }.merge(lane_filter.to_params).merge(card_filter.to_params)
  end

  # The instance variables the board's templates and helpers read besides
  # the PI, the lanes and the filters, which the page sets also without a PI.
  def assigns
    { grid: grid, features: features, plan_check: plan_check }
  end

  # The issues the user sees on this board.
  def scope
    @scope ||= PiBoardScope.new(project)
  end
end
