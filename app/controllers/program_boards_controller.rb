# frozen_string_literal: true

# The program board: its page and its data for the refresh. The board's other
# resources have controllers of their own (PiBoardBaseController).
class ProgramBoardsController < PiBoardBaseController
  helper :program_boards
  # The board's pages and data are large (the data of 2,250 cards is about 2.2 MB)
  # and compress to about a fifteenth; Rack's deflater compresses them for browsers that
  # accept gzip, unless a reverse proxy has compressed them already.
  use Rack::Deflater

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
    PiBoardPrerender.viewed(view)
    @board_state = PiBoardState.for(view, request.script_name).current(own_check: true)
  end

  # The grid of a PI as data, so the board can refresh it without
  # reloading the page: nothing if the board shows the current version, the
  # parts that changed since the version it shows, or the whole board
  # (PiBoardState). The data brings the feature panel and the plan check along.
  def grid
    view = PiBoardView.new(@project, params, context: @context, permissions: @permissions, current_pi: false) if @context.configured?
    return head :not_found unless view&.pi

    PiBoardPrerender.viewed(view)
    board_state = PiBoardState.for(view, request.script_name)
    state = board_state.current
    answer = PiBoardState.answer(state, params[:version])
    return head :no_content unless answer
    return render json: answer unless answer.equal?(state[:data]) && gzip_accepted?

    # The whole board, compressed once per version (PiBoardState#gzip).
    response.headers['Content-Encoding'] = 'gzip'
    response.headers['Vary'] = 'Accept-Encoding'
    send_data board_state.gzip(state), type: :json, disposition: :inline
  end

  private

  # Whether the browser takes a gzip-compressed answer (the Accept-Encoding header, with quality values).
  def gzip_accepted?
    encodings = Rack::Utils.q_values(request.headers['Accept-Encoding'].to_s)
    Rack::Utils.select_best_encoding(%w[gzip identity], encodings) == 'gzip'
  end
end
