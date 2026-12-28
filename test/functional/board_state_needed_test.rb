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

  # The page is made of the same state as its data, also the choices of its forms.
  def test_opening_a_page_reads_no_issue_that_is_in_memory
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login')
      board.task(iteration: 1, team: 'Alpha', parent: feature)
      refresh(board)

      assert_equal(0, issues_read { get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI } })
      assert_select "#pi-cell-task-feature option[value='#{feature.id}']", 1
    end
  end

  # Most checks find nothing new: they are answered from the change log, before anything of the board is read.
  def test_a_check_without_news_is_answered_from_the_change_log
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      shown = refresh(board)

      PiBoardContext.expects(:new).never
      assert_nil refresh(board, shown)
      assert_response :no_content

      PiBoardContext.unstub(:new)
      task.reload.update!(subject: 'Changed meanwhile')
      assert_equal 'Changed meanwhile', refresh(board, shown)['parts']["card-#{task.id}"]['subject']
    end
  end

  # Redmine still looks up the right to view the board each time; a right to less of it counts with the next change.
  def test_a_check_without_news_is_refused_to_who_may_no_longer_view_the_board
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      user = board.user_with(:view_issues, :view_program_board)
      @request.session[:user_id] = user.id
      shown = refresh(board)
      user.members.first.roles.first.remove_permission!(:view_program_board)

      post :grid, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI, seen: shown['seen'] }
      assert_response :forbidden
    end
  end

  # What the board had seen counts for as long as its comparison with Redmine; and what is no such text counts as nothing.
  def test_a_check_compares_with_redmine_after_a_while_and_when_it_does_not_say_what_was_seen
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      shown = refresh(board)

      ['', 'nonsense', "9#{'0' * 30}-1-#{1.year.from_now.to_i}"].each do |seen|
        assert_nil refresh(board, shown.merge('seen' => seen))
        assert_response :success, seen
      end
      travel(PiBoardState::CHECK_AFTER + 1.second) do
        assert_nil refresh(board, shown)
        assert_response :success
        assert_not_equal shown['seen'], JSON.parse(response.body)['seen']
      end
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
