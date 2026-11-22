# frozen_string_literal: true

# The live updates of the boards of one project (PB-907). A user may listen only
# to a project whose board they may view. The messages only say that something
# changed and carry no issue data, so every board then loads the change with its
# own user's permissions.
class PiBoardChannel < ActionCable::Channel::Base
  # How often a listening board checks that its session is still valid (IAEDP-160).
  SESSION_CHECK = 5.minutes

  periodically :check_session, every: SESSION_CHECK

  def self.stream(project)
    "pi_board:project:#{project.id}"
  end

  def subscribed
    project = Project.find_by(id: params[:project_id])
    return reject unless project && current_user.allowed_to?(:view_program_board, project)

    stream_from self.class.stream(project)
  end

  private

  # An expired session or a locked user ends the connection for good; the board
  # keeps polling, and its requests meet Redmine's login.
  def check_session
    return if connection.session_active?

    connection.close(reason: ActionCable::INTERNAL[:disconnect_reasons][:unauthorized], reconnect: false)
  end
end
