# frozen_string_literal: true

# The program board: its page and its data for the refresh. The board's other
# resources have controllers of their own (PiBoardBaseController).
class ProgramBoardsController < PiBoardBaseController
  helper :program_boards
  # The board's pages and data are large (the data of 2,250 cards is about 2.2 MB)
  # and compress to about a fifteenth; Rack's deflater compresses them for browsers that
  # accept gzip, unless a reverse proxy has compressed them already.
  use Rack::Deflater

  # A refresh only reads, so it goes without the token that protects changes from forged requests. A board
  # that is left open while its user signs in again elsewhere sends the old token, and Redmine answers an old
  # one by signing the user out: with every refresh.
  skip_before_action :verify_authenticity_token, only: :grid

  def show
    return unless @context.configured?

    view = PiBoardView.new(@project, params, context: @context, permissions: @permissions)
    @lanes = view.lanes
    @lane_filter = view.lane_filter
    @card_filter = view.card_filter
    @pi = view.pi
    return unless @pi

    @view_params = view.to_params
    view.assigns.each { |name, value| instance_variable_set(:"@#{name}", value) }
    @parts = PiBoardState.for(view, request.script_name, since: Time.current).parts
  end

  # The grid of a PI as data, so the board can refresh it without
  # reloading the page: the parts that differ from those it shows, whose stamps
  # it sends (PiBoardParts), or nothing. The data brings the feature panel and
  # the plan check along.
  def grid
    view = PiBoardView.new(@project, params, context: @context, permissions: @permissions, current_pi: false) if @context.configured?
    return head :not_found unless view&.pi

    parts = PiBoardState.for(view, request.script_name).parts
    answer = PiBoardParts.answer(parts, PiBoardParts.shown(request.raw_post))
    answer ? render(json: answer) : head(:no_content)
  end
end
