# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_state_support'

# An update reads only the issues that changed, however many cards the board has (PiBoardSnapshot#with).
class BoardStateNeededTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport
  include PiBoardStateSupport

  def setup
    @request.session[:user_id] = 1
    setup_state_cache
  end

  def teardown
    teardown_state_cache
  end

  def test_after_a_change_one_issue_is_read_not_its_partners_nor_its_lane
    with_backlog_board do |board|
      anna = board.member
      task, partner, = Array.new(4) { board.task(iteration: 1, team: 'Alpha', assignee: anna) }
      IssueRelation.create!(issue_from: task, issue_to: partner, relation_type: 'precedes')
      shown = refresh(board)
      task.reload.update!(subject: 'Changed meanwhile')

      answer = nil
      assert_equal 1, issues_read { answer = refresh(board, shown) }
      assert_equal 'Changed meanwhile', answer['parts']["card-#{task.id}"]['subject']
    end
  end

  def test_nothing_is_read_while_nothing_changes
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      shown = refresh(board)

      assert_equal(0, issues_read { refresh(board, shown) })
      assert_equal(0, issues_read { refresh(board) }, 'nor for a board that shows nothing yet')
    end
  end

  private

  # The number of issues loaded while the block runs.
  def issues_read(&)
    read = 0
    counter = ->(*, payload) { read += payload[:record_count] if payload[:class_name] == 'Issue' }
    ActiveSupport::Notifications.subscribed(counter, 'instantiation.active_record', &)
    read
  end
end
