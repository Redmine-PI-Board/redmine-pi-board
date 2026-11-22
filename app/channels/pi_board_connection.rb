# frozen_string_literal: true

# A websocket connection to the plugin's cable server (PB-907). It belongs to the
# user of the Redmine session cookie, with the checks Redmine makes for a page
# request: an active user and, unless Redmine is set not to, a valid session
# token, which Redmine also checks against its session lifetime and timeout.
# Without live updates switched on, or without such a user, it is refused, and the
# board keeps polling. An open connection ends when its session does
# (PiBoardChannel, IAEDP-160).
class PiBoardConnection < ActionCable::Connection::Base
  identified_by :current_user

  def connect
    reject_unauthorized_connection unless PiBoardSettings.current.live_updates?
    self.current_user = session_user || reject_unauthorized_connection
  end

  # Whether the user is still active and the session still valid by Redmine's
  # session lifetime and timeout. Unlike User.verify_session_token it only reads,
  # so an open board never keeps a session alive that its user left.
  def session_active?
    return false unless User.active.exists?(id: current_user.id)
    return true if Rails.application.config.redmine_verify_sessions == false

    tokens = Token.where(user_id: current_user.id, value: @session_token.to_s, action: 'session')
    tokens = tokens.where(created_on: Setting.session_lifetime.to_i.minutes.ago..) if Setting.session_lifetime?
    tokens = tokens.where(updated_on: Setting.session_timeout.to_i.minutes.ago..) if Setting.session_timeout?
    tokens.exists?
  end

  private

  # The server is mounted in Redmine's routes, so the handshake passes Redmine's
  # session middleware and the session is the one of the page.
  def session_user
    session = request.session
    @session_token = session[:tk]
    user = User.active.find_by(id: session[:user_id])
    return unless user
    return user if Rails.application.config.redmine_verify_sessions == false

    user if User.verify_session_token(user.id, session[:tk])
  end
end
