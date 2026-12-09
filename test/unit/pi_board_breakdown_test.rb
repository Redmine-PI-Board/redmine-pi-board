# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

class PiBoardBreakdownTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def breakdown(board, feature, user = User.current)
    PiBoardBreakdown.new(board.context, feature, board.scope(user))
  end

  def test_lists_the_tasks_of_the_feature_by_number_open_and_closed
    with_backlog_board do |board|
      feature = board.feature
      first = board.task(parent: feature)
      second = board.task(parent: feature, closed: true)
      board.task(parent: board.feature)

      assert_equal [first.id, second.id], breakdown(board, feature).tasks.map(&:id)
    end
  end

  # Estimates are entered in hours and shown in days (8 hours per day).
  def test_sums_the_estimates_against_the_feature_estimate
    with_backlog_board do |board|
      feature = board.feature(estimate: 40)
      board.task(parent: feature, estimate: 16)
      board.task(parent: feature, estimate: 8)
      result = breakdown(board, feature)

      assert_in_delta 3.0, result.sum_days
      assert_in_delta 5.0, result.feature_days
      assert_in_delta 2.0, result.gap_days
    end
  end

  def test_the_feature_estimate_field_wins_over_the_estimated_time
    with_backlog_board do |board|
      field = IssueCustomField.create!(name: 'Feature days', field_format: 'float', is_for_all: true,
                                       trackers: Tracker.all)
      feature = board.feature(estimate: 40)
      feature.update!(custom_field_values: { field.id => '4' })
      board.task(parent: feature, estimate: 8)

      with_settings(plugin_redmine_pi_board: board.settings.merge('feature_estimate_field_id' => field.id.to_s)) do
        result = breakdown(board, feature)

        assert_in_delta 4.0, result.feature_days, 0.001, 'days as entered'
        assert_in_delta 3.0, result.gap_days
      end
    end
  end

  def test_with_the_feature_estimate_field_a_feature_without_a_value_has_only_the_sum
    with_backlog_board do |board|
      field = IssueCustomField.create!(name: 'Feature days', field_format: 'float', is_for_all: true,
                                       trackers: Tracker.all)
      feature = board.feature(estimate: 40)
      board.task(parent: feature, estimate: 8)

      with_settings(plugin_redmine_pi_board: board.settings.merge('feature_estimate_field_id' => field.id.to_s)) do
        assert_nil breakdown(board, feature).gap_days
      end
    end
  end

  def test_a_feature_without_an_estimate_has_only_the_sum
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, estimate: 8)
      result = breakdown(board, feature)

      assert_nil result.feature_days
      assert_nil result.gap_days
      assert_in_delta 1.0, result.sum_days
    end
  end

  # Less than a hundredth of a day either way counts as broken down completely.
  def test_the_gap_is_open_over_or_ok
    with_backlog_board do |board|
      states = [[40, 16], [8, 16], [8, 8.02]].map do |feature_hours, task_hours|
        feature = board.feature(estimate: feature_hours)
        board.task(parent: feature, estimate: task_hours)
        breakdown(board, feature).gap_state
      end

      assert_equal [:open, :over, :ok], states
      assert_nil breakdown(board, board.feature).gap_state
    end
  end

  def test_names_the_iteration_of_a_planned_task
    with_backlog_board do |board|
      feature = board.feature
      planned = board.task(parent: feature, iteration: 2)
      loose = board.task(parent: feature)
      result = breakdown(board, feature)

      assert_equal "#{PiBoardBacklogBoard::PI}-I2", result.iteration_name(planned)
      assert_nil result.iteration_name(loose)
    end
  end

  def test_tasks_the_user_may_not_see_are_left_out
    with_backlog_board do |board|
      feature = board.feature
      visible = board.task(parent: feature)
      secret = board.task(parent: feature)
      Issue.where(id: secret.id).update_all(is_private: true)
      limited = board.user_with(:view_issues, :view_program_board)

      assert_equal [visible.id], breakdown(board, feature, limited).tasks.map(&:id)
    end
  end
end
