# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'

class ProgramBoardsCardColorsTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport
  include PiBoardDataSupport

  def setup
    @request.session[:user_id] = 1
  end

  def params(board)
    { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
  end

  def show(board)
    get :show, params: params(board)
    assert_response :success
  end

  def color(feature)
    PiBoardFeatures.color_for(feature.id)
  end

  def test_a_card_in_a_cell_carries_the_color_of_its_feature_without_a_selection
    with_backlog_board do |board|
      feature = board.feature
      planned = board.task(parent: feature, iteration: 1)

      show(board)

      assert_includes grid_card_ids, planned.id
      assert_equal color(feature), card_data(planned)['color']
    end
  end

  def test_a_closed_card_keeps_the_color
    with_backlog_board do |board|
      feature = board.feature
      done = board.task(parent: feature, iteration: 1, closed: true)

      show(board)

      assert card_data(done)['closed']
      assert_equal color(feature), card_data(done)['color']
    end
  end

  def test_a_card_in_the_pi_backlog_carries_the_color_too
    with_backlog_board do |board|
      feature = board.feature
      unplanned = board.task(parent: feature)

      show(board)

      assert_includes backlog_card_ids, unplanned.id
      assert_equal color(feature), card_data(unplanned)['color']
    end
  end

  def test_the_cards_of_two_features_differ
    with_backlog_board do |board|
      first = board.feature
      second = board.feature
      one = board.task(parent: first, iteration: 1)
      two = board.task(parent: second, iteration: 1)

      show(board)

      assert_not_equal color(first), color(second)
      assert_equal color(first), card_data(one)['color']
      assert_equal color(second), card_data(two)['color']
    end
  end

  def test_the_panel_is_the_legend_with_the_same_color
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, iteration: 1)

      show(board)

      assert_select panel('features'), ".pi-feature[data-feature-id='#{feature.id}'][style*='--pi-feature-color: #{color(feature)}']", 1
    end
  end

  def test_a_task_without_a_feature_is_neutral_and_has_a_warning
    with_backlog_board do |board|
      loose = board.task(iteration: 1)

      show(board)

      assert_nil card_data(loose)['color']
      assert_equal I18n.t(:text_pi_board_no_feature), board_data['texts']['no_feature']
    end
  end

  def test_a_task_whose_parent_is_no_feature_counts_as_without_one
    with_backlog_board do |board|
      parent = board.task
      child = board.task(parent: parent, iteration: 1)

      show(board)

      assert_nil card_data(child)['color']
    end
  end

  def test_a_task_of_a_feature_of_another_pi_has_the_color_of_that_feature
    with_backlog_board do |board|
      spill = board.feature(pi: PiBoardBacklogBoard::OTHER_PI)
      task = board.task(parent: spill, iteration: 1)

      show(board)

      assert_equal color(spill), card_data(task)['color']
    end
  end

  def test_the_refreshed_grid_carries_the_color
    with_backlog_board do |board|
      feature = board.feature
      planned = board.task(parent: feature, iteration: 1)

      get :grid, params: params(board)

      assert_response :success
      assert_equal color(feature), card_data(planned)['color']
    end
  end
end
