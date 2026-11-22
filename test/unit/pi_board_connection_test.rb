# frozen_string_literal: true

require_relative '../test_helper'

# PB-907: a websocket connection belongs to the user of the Redmine session and
# is refused without live updates or without a valid session.
class PiBoardConnectionTest < ActionCable::Connection::TestCase
  tests PiBoardConnection

  def setup
    @user = User.find(2)
    @token = @user.generate_session_token
  end

  def session(user_id: @user.id, token: @token)
    { user_id: user_id, tk: token }
  end

  # Redmine's test environment switches the session token check off; these tests
  # switch it on, as it is in production.
  def verified_sessions(&)
    Rails.application.config.stubs(:redmine_verify_sessions).returns(true)
    yield
  end

  def test_connects_the_user_of_a_valid_session
    with_settings(plugin_redmine_pi_board: { 'live_updates' => '1' }) do
      verified_sessions { connect session: session }

      assert_equal @user, connection.current_user
    end
  end

  def test_refused_while_live_updates_are_off
    with_settings(plugin_redmine_pi_board: { 'live_updates' => '0' }) do
      assert_reject_connection { connect session: session }
    end
  end

  def test_refused_without_a_session_or_with_an_expired_one
    with_settings(plugin_redmine_pi_board: { 'live_updates' => '1' }) do
      assert_reject_connection { connect }

      verified_sessions { assert_reject_connection { connect session: session(token: 'not-a-token') } }
    end
  end

  def test_refused_for_a_locked_user
    with_settings(plugin_redmine_pi_board: { 'live_updates' => '1' }) do
      @user.update_column(:status, User::STATUS_LOCKED)
      assert_reject_connection { connect session: session }
    end
  end

  # IAEDP-160: an open connection asks again whether its session is still
  # valid, without keeping it alive.
  def test_the_session_of_an_open_connection_expires_with_redmine_s_timeout
    with_settings(plugin_redmine_pi_board: { 'live_updates' => '1' }, session_timeout: '60') do
      verified_sessions do
        connect session: session
        assert connection.session_active?

        travel(61.minutes) do
          assert_not connection.session_active?
          assert_operator Token.find_by(value: @token).updated_on, :<, 60.minutes.ago, 'the check did not renew the session'
        end
      end
    end
  end

  def test_a_locked_user_s_connection_is_no_longer_active
    with_settings(plugin_redmine_pi_board: { 'live_updates' => '1' }) do
      connect session: session
      @user.update_column(:status, User::STATUS_LOCKED)

      assert_not connection.session_active?
    end
  end
end
