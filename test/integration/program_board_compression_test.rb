require_relative '../test_helper'

# PB-907 (finding of PB-1003): the board's large HTML is sent compressed to
# browsers that accept it, without any setup on the server.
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

  def test_the_board_is_plain_for_clients_that_do_not
    get '/projects/ecookbook/program_board', headers: { 'Accept-Encoding' => 'identity' }

    assert_response :success
    assert_nil response.headers['Content-Encoding']
    assert_includes response.body, 'Program board'
  end
end
