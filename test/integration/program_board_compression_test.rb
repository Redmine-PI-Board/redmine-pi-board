# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# The board's large pages and data are sent
# compressed to browsers that accept it, without any setup on the server.
class ProgramBoardCompressionTest < Redmine::IntegrationTest
  def setup
    Project.find(1).enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board)  # "Manager"
    log_user('jsmith', 'jsmith')                       # Manager in project 1
  end

  def teardown
    PiBoardStateStore.clear
  end

  def test_the_board_is_compressed_for_browsers_that_accept_gzip
    get '/projects/ecookbook/program_board', headers: { 'Accept-Encoding' => 'gzip, deflate, br' }

    assert_response :success
    assert_equal 'gzip', response.headers['Content-Encoding']
    assert_includes Zlib::GzipReader.new(StringIO.new(response.body)).read, 'Program board'
  end

  def test_the_refresh_sends_the_data_compressed
    board = PiBoardBacklogBoard.new
    task = board.task(iteration: 1, team: 'Alpha', subject: 'Sent compressed')
    reset!                     # signed out of the setup's user, to sign in as an administrator
    log_user('admin', 'admin')
    with_settings(plugin_redmine_pi_board: board.settings) do
      post "/projects/#{board.project.identifier}/program_board/grid?pi=#{PiBoardBacklogBoard::PI}", headers: { 'Accept-Encoding' => 'gzip' }
      assert_response :success
      assert_equal ['gzip', 'application/json'], [response.headers['Content-Encoding'], response.media_type]
      parts = JSON.parse(Zlib::GzipReader.new(StringIO.new(response.body)).read)['parts']
      assert_equal 'Sent compressed', parts["card-#{task.id}"]['subject']
    end
  end

  def test_the_board_is_plain_for_clients_that_do_not
    get '/projects/ecookbook/program_board', headers: { 'Accept-Encoding' => 'identity' }

    assert_response :success
    assert_nil response.headers['Content-Encoding']
    assert_includes response.body, 'Program board'
  end
end
