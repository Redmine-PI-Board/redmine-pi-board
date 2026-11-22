# frozen_string_literal: true

# A websocket connection to the plugin's cable server (PB-907). It belongs to the
# user of the Redmine session cookie, with the checks Redmine makes for a page
# request: an active user and, unless Redmine is set not to, a valid session
# token. Without live updates switched on, or without such a user, it is refused,
# and the board keeps polling.
class PiBoardConnection < ActionCable::Connection::Base
  identified_by :current_user

  def connect
    reject_unauthorized_connection unless PiBoardSettings.current.live_updates?
    self.current_user = session_user || reject_unauthorized_connection
  end

  private

  # The server is mounted in Redmine's routes, so the handshake passes Redmine's
  # session middleware and the session is the one of the page.
  def session_user
    session = request.session
    user = User.active.find_by(id: session[:user_id])
    return unless user
    return user if Rails.application.config.redmine_verify_sessions == false

    user if User.verify_session_token(user.id, session[:tk])
  end
end
