# frozen_string_literal: true

# A websocket connection to the plugin's cable server. It belongs to the
# user of the Redmine session cookie, with the checks Redmine makes for a page
# request: an active user and, unless Redmine is set not to, a valid session
# token, which Redmine also checks against its session lifetime and timeout.
# Without live updates switched on, or without such a user, it is refused, and the
# board keeps polling. An open connection ends when its session does
# (PiBoardChannel).
class PiBoardConnection < ActionCable::Connection::Base
  identified_by :current_user

  def connect
    reject_unauthorized_connection unless PiBoardSettings.current.live_updates?
    self.current_user = session_user || reject_unauthorized_connection
  end

  attr_reader :session_token

  # The valid sessions of these users by Redmine's session lifetime and timeout, [[user id, token], ...]; nil if Redmine is
  # set not to check them. Unlike User.verify_session_token it only reads, so an open board never keeps a session alive
  # that its user left.
  def self.sessions(user_ids)
    return if Rails.application.config.redmine_verify_sessions == false

    tokens = Token.where(user_id: user_ids, action: 'session')
    tokens = tokens.where(created_on: Setting.session_lifetime.to_i.minutes.ago..) if Setting.session_lifetime?
    tokens = tokens.where(updated_on: Setting.session_timeout.to_i.minutes.ago..) if Setting.session_timeout?
    tokens.pluck(:user_id, :value)
  end

  # Whether the user is still active and the session still valid.
  def session_active?
    sessions = self.class.sessions(current_user.id)
    User.active.exists?(id: current_user.id) && (sessions.nil? || sessions.include?([current_user.id, session_token]))
  end

  # Redmine's sub-path, below which the server is mounted (config/routes.rb).
  def script_name = env['SCRIPT_NAME'].to_s.delete_suffix('/pi_board/cable')

  private

  # The server is mounted in Redmine's routes, so the handshake passes Redmine's
  # session middleware and the session is the one of the page.
  def session_user
    session = request.session
    @session_token = session[:tk].to_s
    user = User.active.find_by(id: session[:user_id])
    return unless user
    return user if Rails.application.config.redmine_verify_sessions == false

    user if User.verify_session_token(user.id, session[:tk])
  end
end
