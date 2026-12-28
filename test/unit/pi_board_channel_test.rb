# frozen_string_literal: true

require_relative '../test_helper'

# A user listens only to the boards they may view.
class PiBoardChannelTest < ActionCable::Channel::TestCase
  tests PiBoardChannel

  # The channel test helpers use Rails' global cable server, which Redmine loads
  # without an adapter; the plugin's own server is not involved here.
  def before_setup
    ActionCable.server.config.cable ||= { 'adapter' => 'test' }
    super
  end

  def setup
    @project = Project.find(1)
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board)   # Manager, jsmith's role in project 1
  end

  def test_a_user_who_may_view_the_board_listens_to_its_project
    stub_connection current_user: User.find(2)
    subscribe project_id: @project.id

    assert subscription.confirmed?
    assert_has_stream "pi_board:project:#{@project.id}"
  end

  def test_a_user_without_the_permission_is_rejected
    stub_connection current_user: User.find(7)        # no member of project 1
    Project.find(1).update_column(:is_public, false)
    subscribe project_id: @project.id

    assert subscription.rejected?
  end

  def test_an_unknown_project_is_rejected
    stub_connection current_user: User.find(2)
    subscribe project_id: 0

    assert subscription.rejected?
  end

  # Which changes it is sent depends on what it shows (PiBoardAudience).
  def test_a_board_says_what_it_shows
    stub_connection current_user: User.find(2)
    subscribe project_id: @project.id, view: { pi: '2026-PI4', teams: ['Alpha', ''] }.to_query, language: 'de'

    assert_equal({ 'pi' => '2026-PI4', 'teams' => ['Alpha', ''] }, subscription.view_params.to_unsafe_h)
    assert_equal :en, subscription.locale(User.find(2)), 'the language of the account'
    assert_equal :de, subscription.locale(User.new(language: '')), 'of the page, as of the browser'
    subscribe project_id: @project.id, language: 'no-language'
    assert_equal 'en', subscription.locale(User.new(language: ''))
  end

  # Its scripts may not understand what this release sends; it polls, and is told to load itself again.
  def test_a_board_of_another_release_is_rejected
    stub_connection current_user: User.find(2)
    { PiBoardParts.release => true, '1.9.0' => false }.each do |release, listens|
      subscribe project_id: @project.id, view: { pi: '2026-PI4', release: release }.to_query
      assert_equal !listens, subscription.rejected?.present?
    end
  end

  def test_only_boards_that_listen_are_told
    stub_connection current_user: User.find(2)
    subscribe project_id: @project.id
    boards = PiBoardOpenBoards.instance_variable_get(:@boards)
    assert_includes boards, subscription

    unsubscribe
    assert_not_includes boards, subscription
  end

  # A board whose session expired stops listening for good.
  def test_an_expired_session_closes_the_connection
    stub_connection current_user: User.find(2)
    subscribe project_id: @project.id
    connection.define_singleton_method(:session_active?) { false }
    connection.expects(:close).with(reason: 'unauthorized', reconnect: false)

    subscription.send(:check_session)
  end

  def test_a_valid_session_keeps_listening
    stub_connection current_user: User.find(2)
    subscribe project_id: @project.id
    connection.define_singleton_method(:session_active?) { true }
    connection.expects(:close).never

    subscription.send(:check_session)
  end
end
