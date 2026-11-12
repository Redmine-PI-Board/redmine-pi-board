require_relative '../support/pi_board_features_board'

class ProgramBoardsFeaturesTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardFeaturesSupport

  def setup
    @request.session[:user_id] = 1
  end

  def show(board)
    get :show, params: { project_id: board.project.id, pi: PiBoardFeaturesBoard::PI }
    assert_response :success
  end

  def test_panel_lists_the_features_with_number_subject_tasks_and_estimates
    with_features_board do |board|
      feature = board.feature(subject: 'Login')
      board.task(parent: feature, estimate: 3, iteration: 1)
      board.task(parent: feature, estimate: 5, iteration: 2)

      show(board)

      assert_select '#pi-board-features .pi-feature', 1
      assert_select '.pi-feature a.pi-feature__id[href=?]', "/issues/#{feature.id}", text: "##{feature.id}"
      assert_select '.pi-feature__select', text: 'Login'
      assert_select '.pi-feature__stats', text: /2 tasks/
      assert_select '.pi-feature__stats', text: /8(?:[.:,]0+)?\s*h/
    end
  end

  def test_panel_shows_a_color_per_feature
    with_features_board do |board|
      board.feature

      show(board)

      assert_select ".pi-feature[style*='--pi-feature-color: hsl(']", 1
    end
  end

  def test_feature_lists_the_cards_to_highlight
    with_features_board do |board|
      feature = board.feature
      first = board.task(parent: feature, iteration: 1)
      second = board.task(parent: feature)

      show(board)

      ids = css_select('.pi-feature').first['data-task-ids'].split(',').map(&:to_i)
      assert_equal [first.id, second.id].sort, ids.sort
      ids.each { |id| assert_select ".pi-card[data-issue-id='#{id}']", 1 }
    end
  end

  def test_spillovers_are_marked_with_their_pi
    with_features_board do |board|
      board.feature(subject: 'Own')
      spill = board.feature(subject: 'Spill', pi: PiBoardFeaturesBoard::OTHER_PI)
      board.task(parent: spill, iteration: 1)

      show(board)

      assert_select '.pi-feature', 2
      assert_select '.pi-feature--spillover', 1
      assert_select '.pi-feature--spillover .pi-feature__pi', text: PiBoardFeaturesBoard::OTHER_PI
    end
  end

  def test_panel_without_features_says_so
    with_features_board do |board|
      show(board)

      assert_select '#pi-board-features .nodata', 1
    end
  end

  def test_features_action_renders_the_panel_content
    with_features_board do |board|
      board.feature(subject: 'Login')

      get :features, params: { project_id: board.project.id, pi: PiBoardFeaturesBoard::PI }

      assert_response :success
      assert_select '.pi-feature__select', text: 'Login'
    end
  end

  def test_features_action_answers_not_found_for_an_unknown_pi
    with_features_board do |board|
      get :features, params: { project_id: board.project.id, pi: '1999-PI1' }

      assert_response :not_found
    end
  end

  def test_features_action_needs_the_view_permission
    with_features_board do |board|
      @request.session[:user_id] = 2 # no member of this project

      get :features, params: { project_id: board.project.id, pi: PiBoardFeaturesBoard::PI }

      assert_response :forbidden
    end
  end
end
