# frozen_string_literal: true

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

      assert_equal [apple.id], search(board, 'login').pluck(:id)
    end
  end

  def test_finds_a_task_by_its_number_with_or_without_hash
    with_dependency_board do |board|
      task = board.task(subject: 'Billing')

      assert_equal [task.id], search(board, task.id.to_s).pluck(:id)
      assert_equal [task.id], search(board, "##{task.id}").pluck(:id)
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

      assert_equal [other.id], search(board, 'Login', exclude: card.id).pluck(:id)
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

      ids = search(board, 'Login').pluck(:id)

      assert_equal 20, ids.size
      assert_equal tasks.map(&:id).sort.first(20), ids
    end
  end

  # A number matches the whole issue number, as in the board's search (PB-205):
  # "4" does not find #14 or #42.
  def test_a_number_finds_only_the_task_with_that_number
    with_dependency_board do |board|
      tasks = Array.new(3) { board.task(subject: 'Billing') }
      part = tasks.first.id.to_s[-1]

      assert_equal [tasks.first.id], search(board, tasks.first.id.to_s).pluck(:id)
      assert_equal tasks.select { |task| task.id.to_s == part }.map(&:id), search(board, part).pluck(:id)
    end
  end

  # The search asks the database for the matches and places only those, never
  # the whole board.
  def test_only_the_matching_tasks_are_loaded
    with_dependency_board do |board|
      login = board.task(subject: 'Login')
      Array.new(5) { board.task(subject: 'Billing') }
      loaded = []
      counter = ->(*, payload) { loaded << payload[:record_count] if payload[:class_name] == 'Issue' }

      ActiveSupport::Notifications.subscribed(counter, 'instantiation.active_record') do
        assert_equal [login.id], search(board, 'Login').pluck(:id)
      end
      assert_operator loaded.max, :<=, 1
    end
  end
end
