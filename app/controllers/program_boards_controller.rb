# frozen_string_literal: true

# The program board: its page and its data for the refresh. The board's other
# resources have controllers of their own (PiBoardBaseController).
class ProgramBoardsController < PiBoardBaseController
  helper :program_boards
  # The board's pages and data are large (the data of 2,250 cards is about 1.7 MB)
  # and compress to about a fifteenth; Rack's deflater compresses them for browsers that
  # accept gzip, unless a reverse proxy has compressed them already.
  use Rack::Deflater

  # A refresh only reads, so it goes without the token that protects changes from forged requests. A board
  # that is left open while its user signs in again elsewhere sends the old token, and Redmine answers an old
  # one by signing the user out: with every refresh.
  skip_before_action :verify_authenticity_token, only: :grid
  # Most refreshes find nothing new: they are answered before anything of the board is read.
  skip_before_action :load_board, only: :grid
  before_action :check_page, only: :grid

  def show
    return unless @context.configured?

    view = PiBoardView.new(@project, params, context: @context, permissions: @permissions)
    @lanes = view.lanes
    @lane_filter = view.lane_filter
    @card_filter = view.card_filter
    @pi = view.pi
    return unless @pi

    @view_params = view.to_params
    state = PiBoardState.for(view, request.script_name, since: Time.current)
    @board_data = state.answer({})
    # The page's own choices, the people and PI-Features of its forms, come from what the board was made of.
    view.of(state.current.snapshot).assigns.each { |name, value| instance_variable_set(:"@#{name}", value) }
  end

  # The grid of a PI as data, so the board can refresh it without
  # reloading the page: the parts that differ from those it shows, whose stamps
  # it sends (PiBoardParts), and an empty answer while nothing is new. The data brings the feature panel and
  # the plan check along.
  def grid
    return head(:no_content) if PiBoardState.nothing_new?(params[:seen], @project)

    load_board
    view = PiBoardView.new(@project, params, context: @context, permissions: @permissions, current_pi: false) if @context.configured?
    return head :not_found unless view&.pi

    render json: PiBoardState.for(view, request.script_name).answer(PiBoardParts.shown(request.raw_post))
  end

  private

  # A page that someone else opened, or that was opened with another release, is told to load itself again: it shows what
  # its user may see, and its scripts may not understand this release's data. On a public board nobody may be signed in
  # any more, which its user is told as on any other.
  def check_page
    same_user = params.fetch(:user, User.current.id).to_s == User.current.id.to_s
    return if same_user && params.fetch(:release, PiBoardParts.release) == PiBoardParts.release
    return require_login unless same_user || User.current.logged?

    render json: { reload: true }
  end
end
