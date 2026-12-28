# frozen_string_literal: true

require_relative '../support/pi_board_features_board'
require_relative '../support/pi_board_data_support'

class BoardFeaturesTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardFeaturesSupport
  include PiBoardDataSupport

  def setup
    @request.session[:user_id] = 1
  end

  def show(board)
    get :show, params: { project_id: board.project.id, pi: PiBoardFeaturesBoard::PI }
    assert_response :success
  end

  # Screen readers name each dialog of the board, and each list of the new-task form.
  def test_every_dialog_of_the_board_has_a_name
    with_features_board do |board|
      board.feature(subject: 'Login')

      show(board)

      dialogs = css_select('dialog')
      assert_operator dialogs.size, :>=, 6
      dialogs.each { |dialog| assert dialog['aria-label'] || dialog['aria-labelledby'], "##{dialog['id']} has no name" }
      %w[pi-cell-task pi-add-feature pi-new-feature].each { |name| assert_select "dialog[aria-labelledby=#{name}-title] h3##{name}-title" }
      assert_select '#pi-cell-task-feature[aria-label]'
    end
  end

  def test_panel_lists_the_features_with_number_subject_tasks_and_estimates
    with_features_board do |board|
      feature = board.feature(subject: 'Login')
      board.task(parent: feature, estimate: 3, iteration: 1)
      board.task(parent: feature, estimate: 5, iteration: 2)

      show(board)

      assert_equal [feature.id], shown_features.pluck('id')
      assert_equal ['Login', '2 tasks · 1 d'], feature_data(feature).values_at('subject', 'stats')
    end
  end

  def test_feature_lists_the_cards_to_highlight
    with_features_board do |board|
      feature = board.feature
      first = board.task(parent: feature, iteration: 1)
      second = board.task(parent: feature)

      show(board)

      ids = feature_data(feature)['task_ids']
      assert_equal [first.id, second.id].sort, ids.sort
      ids.each { |id| assert board_data['cards'][id.to_s] }
    end
  end

  def test_spillovers_are_marked_with_their_pi
    with_features_board do |board|
      own = board.feature(subject: 'Own')
      spill = board.feature(subject: 'Spill', pi: PiBoardFeaturesBoard::OTHER_PI)
      board.task(parent: spill, iteration: 1)

      show(board)

      assert_equal [[own.id, false, nil], [spill.id, true, PiBoardFeaturesBoard::OTHER_PI]],
                   shown_features.map { |feature| feature.values_at('id', 'spillover', 'pi') }
    end
  end

  def test_panel_without_features_says_so
    with_features_board do |board|
      show(board)

      assert_empty shown_features
      assert_equal 'No PI-Features for this PI.', board_data['texts']['features_empty']
    end
  end

  def test_the_page_draws_the_panel_from_the_data_only
    with_features_board do |board|
      board.feature(subject: 'Login')

      show(board)

      assert_select 'aside#pi-board-features', 1
      assert_select 'aside#pi-board-features *', 0
    end
  end
end
