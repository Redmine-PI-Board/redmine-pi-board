# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_tags_support'
require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_request_support'

class BoardTagsTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardRequestSupport
  include PiBoardBacklogSupport
  include PiBoardTagsSupport
  include PiBoardDataSupport

  def setup
    @request.session[:user_id] = 1
  end

  def open_board(board)
    get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
    assert_response :success
  end

  def card_tags(task) = card_data(task)['tags']

  def test_a_card_shows_the_tags_of_its_issue
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      with_tags({ task.id => %w[Beta Alpha] }) { open_board(board) }

      assert_equal %w[Alpha Beta], card_tags(task)
    end
  end

  def test_more_than_three_tags_show_a_count_and_the_rest_on_hover_and_focus
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      with_tags({ task.id => %w[a b c d e] }) { open_board(board) }

      assert_equal %w[a b c d e], card_tags(task)
      assert_equal 3, board_data['tags_shown'] # the browser shows three, "+2" and the rest on hover and focus
    end
  end

  def test_without_the_plugin_the_board_works_as_before
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      with_tags({}, present: false) { open_board(board) }

      assert_empty card_tags(task)
    end
  end

  def test_a_user_who_may_not_see_tags_gets_none
    with_backlog_board do |board|
      task = board.task(iteration: 1)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      with_tags({ task.id => ['x'] }) { open_board(board) }

      assert_empty card_tags(task)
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

  # The board only reads tags: showing a card and moving it keep the tags of its issue. Runs where the
  # plugin Additional Tags is installed (the pipeline's job "other-plugins").
  def test_a_card_shown_and_moved_on_the_board_keeps_its_tags
    skip 'needs the plugin Additional Tags' unless Issue.reflect_on_association(:tags)

    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      task.tag_list = %w[urgent Backend]
      task.save!

      with_settings(plugin_additional_tags: Setting.plugin_additional_tags.merge(active_issue_tags: '1')) do
        open_board(board)
        assert_equal %w[Backend urgent], card_tags(task)
        place = { project_id: board.project.id, card_id: task.id, pi: PiBoardBacklogBoard::PI, team_id: 'Alpha',
                  iteration_id: board.version(2).id.to_s, lock_version: task.reload.lock_version }
        request_to PiBoardCardPlacesController, :patch, :update, params: place, xhr: true
      end

      assert_response :success
      assert_equal board.version(2).id, task.reload.fixed_version_id
      assert_equal %w[Backend urgent], task.tags.map(&:name).sort
    end
  end

  # The browser puts tags in as text (test/system); in the page the data cannot end its script element.
  def test_a_tag_stays_text
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      with_tags({ task.id => ['<b>x</b>'] }) { open_board(board) }

      assert_equal ['<b>x</b>'], card_tags(task)
      assert_not_includes response.body, '<b>x</b>'
    end
  end
end
