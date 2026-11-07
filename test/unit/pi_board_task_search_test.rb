require_relative '../support/pi_board_dependency_board'

class PiBoardTaskSearchTest < ActiveSupport::TestCase
  include PiBoardDependencySupport

  def search(board, query, exclude: nil)
    PiBoardTaskSearch.new(board.grid).search(query, exclude: exclude)
  end

  def test_finds_tasks_by_subject_ignoring_case
    with_dependency_board do |board|
      apple = board.task(subject: 'Login with Apple')
      board.task(subject: 'Billing')

      assert_equal [apple.id], search(board, 'login').map { |r| r[:id] }
    end
  end

  def test_finds_a_task_by_its_number_with_or_without_hash
    with_dependency_board do |board|
      task = board.task(subject: 'Billing')

      assert_equal [task.id], search(board, task.id.to_s).map { |r| r[:id] }
      assert_equal [task.id], search(board, "##{task.id}").map { |r| r[:id] }
    end
  end

  def test_searches_over_all_teams_and_names_team_and_iteration
    with_dependency_board do |board|
      alpha = board.task(subject: 'Login A', team: 'Alpha')
      beta = board.task(subject: 'Login B', team: 'Beta')
      loose = board.task(subject: 'Login C', planned: false)

      results = search(board, 'Login').to_h { |r| [r[:id], r.values_at(:team, :iteration)] }

      assert_equal [I18n.t(:label_pi_board_no_team), I18n.t(:label_pi_board_unplanned)], results[loose.id]
      assert_equal ['Alpha', "#{PiBoardDependencyBoard::PI}-I1"], results[alpha.id]
      assert_equal 'Beta', results[beta.id].first
    end
  end

  def test_the_card_itself_is_excluded
    with_dependency_board do |board|
      card = board.task(subject: 'Login A')
      other = board.task(subject: 'Login B')

      assert_equal [other.id], search(board, 'Login', exclude: card.id).map { |r| r[:id] }
    end
  end

  def test_tasks_outside_this_pi_are_not_found
    with_dependency_board do |board|
      board.task(subject: 'Login elsewhere', other_pi: true)

      assert_empty search(board, 'Login')
    end
  end

  def test_a_blank_query_finds_nothing
    with_dependency_board do |board|
      board.task

      assert_empty search(board, '')
      assert_empty search(board, '   ')
    end
  end

  def test_at_most_twenty_results_ordered_by_number
    with_dependency_board do |board|
      tasks = Array.new(25) { board.task(subject: 'Login') }

      ids = search(board, 'Login').map { |r| r[:id] }

      assert_equal 20, ids.size
      assert_equal tasks.map(&:id).sort.first(20), ids
    end
  end
  
  def test_finds_tasks_whose_number_contains_the_typed_digits
    with_dependency_board do |board|
      tasks = Array.new(3) { board.task(subject: 'Billing') }
      digit = tasks.first.id.to_s[-1]

      ids = search(board, digit).map { |r| r[:id] }

      assert_includes ids, tasks.first.id
      assert(ids.all? { |id| id.to_s.include?(digit) })
    end
  end
end