# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../support/pi_board_backlog_board'

# PB-907 (finding of PB-1003): the board's large pages and data are sent
# compressed to browsers that accept it, without any setup on the server.
class ProgramBoardCompressionTest < Redmine::IntegrationTest
  def setup
    Project.find(1).enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board)  # "Manager"
    log_user('jsmith', 'jsmith')                       # Manager in project 1
  end

  def test_the_board_is_compressed_for_browsers_that_accept_gzip
    get '/projects/ecookbook/program_board', headers: { 'Accept-Encoding' => 'gzip, deflate, br' }

    assert_response :success
    assert_equal 'gzip', response.headers['Content-Encoding']
    assert_includes Zlib::GzipReader.new(StringIO.new(response.body)).read, 'Program board'
  end

  # PB-908: the refresh sends the data compressed as it is in the cache.
  def test_the_refresh_sends_the_data_compressed_and_compresses_it_once
    caching, store = ProgramBoardsController.perform_caching, ProgramBoardsController.cache_store
    ProgramBoardsController.perform_caching = true
    ProgramBoardsController.cache_store = ActiveSupport::Cache::MemoryStore.new
    board = PiBoardBacklogBoard.new
    board.task(iteration: 1, team: 'Alpha', subject: 'Compressed once')
    reset!                     # signed out of the setup's user, to sign in as an administrator
    log_user('admin', 'admin')
    with_settings(plugin_redmine_pi_board: board.settings) do
      refresh = -> { get "/projects/#{board.project.identifier}/program_board/grid?pi=#{PiBoardBacklogBoard::PI}", headers: { 'Accept-Encoding' => 'gzip' } }
      refresh.call
      assert_response :success
      assert_equal ['gzip', 'application/json'], [response.headers['Content-Encoding'], response.media_type]
      data = JSON.parse(Zlib::GzipReader.new(StringIO.new(response.body)).read)
      assert_includes data['cards'].values.pluck('subject'), 'Compressed once'

      Zlib.expects(:gzip).never
      refresh.call
      assert_response :success
      assert_equal data, JSON.parse(Zlib::GzipReader.new(StringIO.new(response.body)).read)
    end
  ensure
    ProgramBoardsController.perform_caching = caching
    ProgramBoardsController.cache_store = store
  end

  def test_the_board_is_plain_for_clients_that_do_not
    get '/projects/ecookbook/program_board', headers: { 'Accept-Encoding' => 'identity' }

    assert_response :success
    assert_nil response.headers['Content-Encoding']
    assert_includes response.body, 'Program board'
  end
end
