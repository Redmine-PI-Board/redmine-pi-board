require_relative '../support/pi_board_backlog_board'

class ProgramBoardsCardColorsTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport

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
    "--pi-feature-color: #{PiBoardFeatures.color_for(feature.id)}"
  end

  def test_a_card_in_a_cell_carries_the_color_of_its_feature_without_a_selection
    with_backlog_board do |board|
      feature = board.feature
      planned = board.task(parent: feature, iteration: 1)

      show(board)

      assert_select ".pi-cell .pi-card--featured[data-issue-id='#{planned.id}'][style*='#{color(feature)}']", 1
    end
  end

  def test_a_closed_card_keeps_the_color
    with_backlog_board do |board|
      feature = board.feature
      done = board.task(parent: feature, iteration: 1, closed: true)

      show(board)

      assert_select ".pi-card--closed[data-issue-id='#{done.id}'][style*='#{color(feature)}']", 1
    end
  end

  def test_a_card_in_the_pi_backlog_carries_the_color_too
    with_backlog_board do |board|
      feature = board.feature
      unplanned = board.task(parent: feature)

      show(board)

      assert_select "#pi-backlog .pi-card[data-issue-id='#{unplanned.id}'][style*='#{color(feature)}']", 1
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
      assert_select ".pi-card[data-issue-id='#{one.id}'][style*='#{color(first)}']", 1
      assert_select ".pi-card[data-issue-id='#{two.id}'][style*='#{color(second)}']", 1
    end
  end

  def test_the_panel_is_the_legend_with_the_same_color
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, iteration: 1)

      show(board)

      assert_select ".pi-feature[data-feature-id='#{feature.id}'][style*='#{color(feature)}']", 1
    end
  end

  def test_a_task_without_a_feature_is_neutral_and_has_a_warning
    with_backlog_board do |board|
      loose = board.task(iteration: 1)

      show(board)

      assert_select ".pi-card--no-feature[data-issue-id='#{loose.id}'] .pi-card__icon--no-feature", 1
      assert_select ".pi-card[data-issue-id='#{loose.id}']:not([style*='--pi-feature-color'])", 1
      assert_select ".pi-card[data-issue-id='#{loose.id}'] .pi-card__icon--no-feature[title='#{I18n.t(:text_pi_board_no_feature)}']", 1
    end
  end

  def test_a_task_whose_parent_is_no_feature_counts_as_without_one
    with_backlog_board do |board|
      parent = board.task
      child = board.task(parent: parent, iteration: 1)

      show(board)

      assert_select ".pi-card--no-feature[data-issue-id='#{child.id}']", 1
    end
  end

  def test_a_task_of_a_feature_of_another_pi_has_the_color_of_that_feature
    with_backlog_board do |board|
      spill = board.feature(pi: PiBoardBacklogBoard::OTHER_PI)
      task = board.task(parent: spill, iteration: 1)

      show(board)

      assert_select ".pi-card--featured[data-issue-id='#{task.id}'][style*='#{color(spill)}']", 1
    end
  end

  def test_the_refreshed_grid_carries_the_color
    with_backlog_board do |board|
      feature = board.feature
      planned = board.task(parent: feature, iteration: 1)

      get :grid, params: params(board)

      assert_response :success
      assert_select ".pi-card[data-issue-id='#{planned.id}'][style*='#{color(feature)}']", 1
    end
  end
end
