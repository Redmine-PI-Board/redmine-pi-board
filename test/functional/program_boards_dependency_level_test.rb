# frozen_string_literal: true

require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_backlog_board'

# PB-609: the level of a dependency decides the colour of its line (PB-608).
class ProgramBoardsDependencyLevelTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardDataSupport
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def depend(predecessor, dependent)
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: IssueRelation::TYPE_PRECEDES)
  end

  def pair_of(board, predecessor, dependent)
    get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
    pairs = board_data['dependency_pairs']
    pairs.find { |pair| pair.first(2) == [predecessor.id, dependent.id] }
  end

  def test_a_predecessor_in_an_earlier_iteration_is_blue
    with_backlog_board do |board|
      first = board.task(iteration: 1)
      second = board.task(iteration: 2)
      depend(first, second)

      assert_equal [first.id, second.id, 'blue'], pair_of(board, first, second)
    end
  end

  def test_two_tasks_in_the_same_iteration_are_orange
    with_backlog_board do |board|
      first = board.task(iteration: 1)
      second = board.task(iteration: 1)
      depend(first, second)

      assert_equal 'orange', pair_of(board, first, second).last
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

  def test_a_task_without_an_iteration_keeps_a_neutral_line
    with_backlog_board do |board|
      first = board.task(iteration: 1)
      second = board.task
      depend(first, second)

      assert_nil pair_of(board, first, second).last
    end
  end

  def test_the_legend_explains_the_direction_and_the_three_levels
    with_backlog_board do |board|
      board.task(iteration: 1)

      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      %w[blue orange red].each do |level|
        assert_select ".pi-lines-legend__item .pi-line--#{level}", 1
        assert_select "marker#pi-board-arrow-#{level}", 1
      end
      assert_select '.pi-lines-legend__item', text: /waits for/
    end
  end
end
