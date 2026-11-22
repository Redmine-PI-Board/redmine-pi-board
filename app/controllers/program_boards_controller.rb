# frozen_string_literal: true

# The program board: its page and its data for the refresh. The board's other
# resources have controllers of their own (PiBoardBaseController, IAEDP-163).
class ProgramBoardsController < PiBoardBaseController
  helper :program_boards, :pi_board_data, :pi_board_panels
  # The board's pages and data are large (the data of 2,250 cards is about 0.7 MB)
  # and compress to a tenth; Rack's deflater compresses them for browsers that
  # accept gzip, unless a reverse proxy has compressed them already (PB-1003).
  use Rack::Deflater

  def show
    return unless @context.configured?

    view = PiBoardView.new(@project, params, context: @context, permissions: @permissions)
    @lanes = view.lanes
    @lane_filter = view.lane_filter
    @card_filter = view.card_filter
    @pi = view.pi
    return unless @pi

    use_view(view)
    @board_state = PiBoardState.for(self, view).current
  end

  # The grid of a PI as data (PB-908), so the board can refresh it without
  # reloading the page: nothing if the board shows the current version, the
  # parts that changed since the version it shows, or the whole board (PB-909,
  # PiBoardState). The data brings the feature panel and the plan check along.
  def grid
    view = PiBoardView.new(@project, params, context: @context, permissions: @permissions, current_pi: false) if @context.configured?
    return head :not_found unless view&.pi

    use_view(view)
    board_state = PiBoardState.for(self, view)
    state = board_state.current
    answer = PiBoardState.answer(state, params[:version].presence)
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

  # Shows a board view: its parts become the instance variables the templates
  # read, and the view is remembered for the pre-render after the next change.
  def use_view(view)
    view.assigns.except(:project, :context, :permissions).each { |name, value| instance_variable_set(:"@#{name}", value) }
    PiBoardPrerender.viewed(view)
  end
end
