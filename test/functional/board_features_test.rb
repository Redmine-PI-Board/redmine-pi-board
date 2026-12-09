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

      features = panel('features')
      assert_select features, '.pi-feature', 1
      assert_select features, '.pi-feature a.pi-feature__id[href=?]', "/issues/#{feature.id}", text: "##{feature.id}"
      assert_select features, '.pi-feature__select', text: 'Login'
      assert_select features, '.pi-feature__stats', text: /2 tasks/
      assert_select features, '.pi-feature__stats', text: /· 1 d/
    end
  end

  def test_feature_lists_the_cards_to_highlight
    with_features_board do |board|
      feature = board.feature
      first = board.task(parent: feature, iteration: 1)
      second = board.task(parent: feature)

      show(board)

      ids = panel('features').at_css('.pi-feature')['data-task-ids'].split(',').map(&:to_i)
      assert_equal [first.id, second.id].sort, ids.sort
      ids.each { |id| assert board_data['cards'][id.to_s] }
    end
  end

  def test_spillovers_are_marked_with_their_pi
    with_features_board do |board|
      board.feature(subject: 'Own')
      spill = board.feature(subject: 'Spill', pi: PiBoardFeaturesBoard::OTHER_PI)
      board.task(parent: spill, iteration: 1)

      show(board)

      features = panel('features')
      assert_select features, '.pi-feature', 2
      assert_select features, '.pi-feature--spillover', 1
      assert_select features, '.pi-feature--spillover .pi-feature__pi', text: PiBoardFeaturesBoard::OTHER_PI
    end
  end

  def test_panel_without_features_says_so
    with_features_board do |board|
      show(board)

      assert_select panel('features'), '.nodata', 1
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
