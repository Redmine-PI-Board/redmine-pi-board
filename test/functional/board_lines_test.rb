# frozen_string_literal: true

require_relative '../support/pi_board_dependency_board'
require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'

# The lines between dependent cards; the level of a dependency decides the colour of its line.
class BoardLinesTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardDependencySupport
  include PiBoardBacklogSupport
  include PiBoardDataSupport

  def setup
    @request.session[:user_id] = 1
  end

  def params(board)
    { project_id: board.project.id, pi: PiBoardDependencyBoard::PI }
  end

  def show(board)
    get :show, params: params(board)
    assert_response :success
  end

  # The [predecessor, successor, level] triples the board draws its lines from.
  def pairs
    board_data['dependency_pairs']
  end

  def depend(predecessor, dependent)
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: IssueRelation::TYPE_PRECEDES)
  end

  def pair_of(board, predecessor, dependent)
    get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
    pairs = board_data['dependency_pairs']
    pairs.find { |pair| pair.first(2) == [predecessor.id, dependent.id] }
  end

  def test_pairs_list_the_dependencies_between_cards
    with_dependency_board do |board|
      first = board.task
      second = board.task(planned: false)
      board.relate(first, second)

      show(board)

      assert_equal [[first.id, second.id, nil]], pairs
    end
  end

  def test_a_dependency_in_the_same_iteration_is_orange
    with_dependency_board do |board|
      first = board.task
      second = board.task
      board.relate(first, second)

      show(board)

      assert_equal [[first.id, second.id, 'orange']], pairs
    end
  end

  def test_a_predecessor_in_an_earlier_iteration_is_blue
    with_backlog_board do |board|
      first = board.task(iteration: 1)
      second = board.task(iteration: 2)
      depend(first, second)

      assert_equal [first.id, second.id, 'blue'], pair_of(board, first, second)
    end
  end

  def test_two_tasks_of_the_same_person_in_order_within_the_iteration_are_blue
    with_backlog_board do |board|
      person = board.member
      first = board.task(iteration: 1, assignee: person, estimate: 8)
      second = board.task(iteration: 1, assignee: person, estimate: 8)
      depend(first, second)

      assert_equal 'blue', pair_of(board, first, second).last
    end
  end

  def test_a_dependent_task_in_an_earlier_iteration_is_red
    with_backlog_board do |board|
      first = board.task(iteration: 2)
      second = board.task(iteration: 1)
      depend(first, second)

      assert_equal 'red', pair_of(board, first, second).last
    end
  end

  def test_each_dependency_is_listed_once
    with_dependency_board do |board|
      hub = board.task
      one = board.task
      two = board.task
      three = board.task
      board.relate(hub, one)
      board.relate(hub, two)
      board.relate(three, hub)

      show(board)

      assert_equal [[hub.id, one.id], [hub.id, two.id], [three.id, hub.id]].sort, pairs.map { |pair| pair.first(2) }.sort
    end
  end

  def test_pairs_follow_the_configured_relation_type
    with_dependency_board(relation_type: 'blocks') do |board|
      blocker = board.task
      blocked = board.task
      other = board.task
      board.relate(blocker, blocked, 'blocks')
      board.relate(blocker, other, 'precedes')

      show(board)

      assert_equal [[blocker.id, blocked.id, 'orange']], pairs
    end
  end

  def test_other_relation_types_are_not_drawn
    with_dependency_board do |board|
      first = board.task
      second = board.task
      board.relate(first, second, 'relates')
      board.relate(second, first, 'duplicates')

      show(board)

      assert_equal [], pairs
    end
  end

  def test_dependencies_on_tasks_outside_the_pi_are_not_drawn
    with_dependency_board do |board|
      card = board.task
      elsewhere = board.task(other_pi: true)
      board.relate(card, elsewhere)

      show(board)

      assert_equal [], pairs
    end
  end

  def test_dependencies_on_tasks_the_user_may_not_see_are_not_drawn
    with_dependency_board do |board|
      card = board.task
      secret = board.task
      board.relate(card, secret)
      Issue.where(id: secret.id).update_all(is_private: true)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      show(board)

      assert_equal [], pairs
    end
  end

  def test_without_dependencies_the_pairs_are_empty
    with_dependency_board do |board|
      board.task

      show(board)

      assert_equal [], pairs
    end
  end

  def test_read_only_users_get_the_lines_too
    with_dependency_board do |board|
      first = board.task
      second = board.task
      board.relate(first, second)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      show(board)

      assert_equal [[first.id, second.id, 'orange']], pairs
    end
  end

  def test_board_offers_the_switch_and_the_drawing_area
    with_dependency_board do |board|
      board.task

      show(board)

      assert_select 'select#pi-board-lines-mode option', 3 # off, selected card or cell, all
      assert_select '.pi-board-canvas svg.pi-board-lines .pi-lines-layer', 1
      assert_select '.pi-board-lines marker#pi-board-arrow', 1
      assert_select '.pi-board-lines marker#pi-board-arrow-focus', 1
      assert_select '.pi-board-lines marker#pi-board-arrow-red', 1
      assert_select "script[src*='pi_board_lines']", 1
    end
  end

  def test_the_drawing_area_does_not_sit_inside_the_grid_that_refreshes
    with_dependency_board do |board|
      board.task

      show(board)

      assert_select '#pi-board svg', 0
    end
  end

  def test_a_legend_next_to_the_switch_explains_the_direction_and_the_levels
    with_dependency_board do |board|
      board.task

      show(board)

      assert_select '.pi-board-lines-control .pi-lines-legend' do
        assert_select 'path.pi-line:not(.pi-line--blue):not(.pi-line--orange):not(.pi-line--red)', 1
        %w[blue orange red].each { |level| assert_select ".pi-lines-legend__item path.pi-line.pi-line--#{level}", 1 }
        assert_select '.pi-lines-legend__item', text: /same iteration/
        assert_select '.pi-lines-legend__item', text: /waits for/
      end
      %w[blue orange red].each { |level| assert_select "marker#pi-board-arrow-#{level}", 1 }
    end
  end
end
