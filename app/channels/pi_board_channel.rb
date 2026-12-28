# frozen_string_literal: true

# One open board that listens for changes of its project's plan. A user may listen only to a project whose board they
# may view. It is sent what changed, if the server has looked up that the user may see it (PiBoardAudience), and
# otherwise only that something changed: then the board loads the change with its own user's permissions.
class PiBoardChannel < ActionCable::Channel::Base
  include Redmine::I18n

  # How often a listening board checks that its session is still valid.
  SESSION_CHECK = 5.minutes

  periodically :check_session, every: SESSION_CHECK

  attr_reader :project
  # The other boards that show the same (PiBoardAudience) and the rights it has looked up for this one.
  attr_accessor :audience, :rights

  delegate :session_token, :script_name, to: :connection

  def self.stream(project)
    "pi_board:project:#{project.id}"
  end

  def subscribed
    @project = Project.find_by(id: params[:project_id])
    return reject unless project && current_user.allowed_to?(:view_program_board, project)
    # A page of another release goes on polling, which tells it to load itself again.
    return reject unless view_params.fetch(:release, PiBoardParts.release) == PiBoardParts.release

    PiBoardOpenBoards.listen(self)
    stream_from(self.class.stream(project)) { PiBoardOpenBoards.changed(project) }
  end

  def unsubscribed = PiBoardOpenBoards.leave(self)

  # What the board shows: the PI, the lanes and the filters (PiBoardView::PARAMS), as in its address,
  # and its release.
  def view_params = ActionController::Parameters.new(Rack::Utils.parse_nested_query(params[:view].to_s))

  # The language of the user's requests: the one of their account, else what their browser asked for, as in the page.
  def locale(user) = find_language(user.language) || find_language(params[:language]) || Setting.default_language

  def deliver(message) = transmit(message)

  private

  # An expired session or a locked user ends the connection for good; the board
  # keeps polling, and its requests meet Redmine's login.
  def check_session
    return if connection.session_active?

    connection.close(reason: ActionCable::INTERNAL[:disconnect_reasons][:unauthorized], reconnect: false)
  end
end
