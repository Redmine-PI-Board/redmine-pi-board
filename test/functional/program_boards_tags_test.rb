require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_tags_support'

class ProgramBoardsTagsTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport
  include PiBoardTagsSupport

  def setup
    @request.session[:user_id] = 1
  end

  def open_board(board, action = :show)
    get action, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
    assert_response :success
  end

  def card_tags(task) = ".pi-card[data-issue-id='#{task.id}'] .pi-card__tags"

  def test_a_card_shows_the_tags_of_its_issue
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      with_tags({ task.id => %w[Beta Alpha] }) { open_board(board) }

      assert_select "#{card_tags(task)}[title='Alpha, Beta'][tabindex='0']", 1
      assert_select "#{card_tags(task)} .pi-card__tag", 2
    end
  end

  def test_more_than_three_tags_show_a_count_and_the_rest_on_hover_and_focus
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      with_tags({ task.id => %w[a b c d e] }) { open_board(board) }

      assert_select "#{card_tags(task)} .pi-card__tag", 6
      assert_select "#{card_tags(task)} .pi-card__tag--count", text: '+2'
      assert_select "#{card_tags(task)} .pi-card__tag--more", 2
    end
  end

  def test_without_the_plugin_the_board_works_as_before
    with_backlog_board do |board|
      board.task(iteration: 1)

      with_tags({}, present: false) { open_board(board) }

      assert_select '.pi-card', minimum: 1
      assert_select '.pi-card__tags', 0
    end
  end

  def test_a_user_who_may_not_see_tags_gets_none
    with_backlog_board do |board|
      task = board.task(iteration: 1)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      with_tags({ task.id => ['x'] }) { open_board(board) }

      assert_select '.pi-card__tags', 0
    end
  end

  def test_the_tags_of_all_cards_are_read_in_one_go
    with_backlog_board do |board|
      board.task(iteration: 1)
      board.task(iteration: 2)
      board.task

      with_tags({}) do |reads|
        open_board(board)
        assert_equal 1, reads.size
      end
    end
  end

  def test_the_refreshed_grid_carries_the_tags_too
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      with_tags({ task.id => ['x'] }) { open_board(board, :grid) }

      assert_select "#{card_tags(task)} .pi-card__tag", 1
    end
  end

  def test_a_tag_is_shown_as_text
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      with_tags({ task.id => ['<b>x</b>'] }) { open_board(board) }

      assert_select "#{card_tags(task)} b", 0
    end
  end
end
