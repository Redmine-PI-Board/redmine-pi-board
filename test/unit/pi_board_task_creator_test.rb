# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

class PiBoardTaskCreatorTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def creator(board, user = User.current)
    PiBoardTaskCreator.new(board.context, user)
  end

  def test_creates_a_task_under_the_feature_from_a_name_and_days
    with_backlog_board do |board|
      feature = board.feature
      result = creator(board).create(feature, 'Login with Apple', '2')

      assert_empty result.errors
      task = result.issue.reload
      assert_equal 'Login with Apple', task.subject
      assert_in_delta 16.0, task.estimated_hours
      assert_equal feature.id, task.parent_id
      assert_equal feature.project_id, task.project_id
      assert_equal 1, task.tracker_id
      assert_nil task.fixed_version_id
    end
  end

  def test_the_task_gets_the_tracker_chosen_among_several_and_no_iteration_or_assignee
    with_backlog_board do |board|
      board.project.trackers << Tracker.find(3)
      roles = board.settings['tracker_roles'].merge('3' => 'task')
      with_settings(plugin_redmine_pi_board: board.settings.merge('tracker_roles' => roles)) do
        feature = board.feature

        assert_equal [1, 3], creator(board).trackers(feature.project).map(&:id).sort
        task = creator(board).create(feature, 'Login with Apple', '2', '3').issue.reload
        assert_equal [3, feature.id, feature.project_id], [task.tracker_id, task.parent_id, task.project_id]
        assert_nil task.fixed_version_id
        assert_nil task.assigned_to_id
      end
    end
  end

  def test_the_estimate_is_not_read_from_the_name
    with_backlog_board do |board|
      feature = board.feature
      assert_no_difference 'Issue.count' do
        result = creator(board).create(feature, 'Login with Apple 2', '')

        assert_equal [I18n.t(:text_pi_board_task_days_invalid)], result.errors
      end
    end
  end

  def test_a_comma_and_a_point_are_decimal_marks
    with_backlog_board do |board|
      feature = board.feature

      assert_in_delta 12.0, creator(board).create(feature, 'Fix', '1,5').issue.reload.estimated_hours
      assert_in_delta 4.0, creator(board).create(feature, 'Fix again', ' 0.5 ').issue.reload.estimated_hours
    end
  end

  def test_the_new_task_appears_under_its_feature_in_the_backlog
    with_backlog_board do |board|
      feature = board.feature
      creator(board).create(feature, 'Login with Apple', '2')

      group = board.backlog.groups.find { |g| g.entry&.issue&.id == feature.id }

      assert_equal ['Login with Apple'], group.tasks.map(&:subject)
    end
  end

  def test_a_missing_name_creates_nothing
    with_backlog_board do |board|
      feature = board.feature

      ['', '   ', nil].each do |subject|
        assert_no_difference 'Issue.count' do
          assert_equal [I18n.t(:text_pi_board_task_subject_missing)], creator(board).create(feature, subject, '2').errors
        end
      end
    end
  end

  def test_an_estimate_that_is_no_number_above_zero_creates_nothing
    with_backlog_board do |board|
      feature = board.feature

      ['', '0', '0,0', '-1', 'abc', '1,5,5', nil].each do |days|
        assert_no_difference 'Issue.count' do
          assert_equal [I18n.t(:text_pi_board_task_days_invalid)], creator(board).create(feature, 'Login', days).errors
        end
      end
    end
  end

  def test_a_user_who_may_not_add_issues_creates_nothing
    with_backlog_board do |board|
      feature = board.feature
      user = board.user_with(:view_issues, :view_program_board, :edit_program_board)

      assert_no_difference 'Issue.count' do
        assert_equal [I18n.t(:text_pi_board_task_forbidden)], creator(board, user).create(feature, 'Login', '2').errors
      end
    end
  end

  def test_missing_required_fields_are_named_and_the_full_form_is_offered
    with_backlog_board do |board|
      feature = board.feature
      IssueCustomField.create!(name: 'Cost center', field_format: 'string', is_required: true,
                               is_for_all: true, tracker_ids: [1])

      assert_no_difference 'Issue.count' do
        result = creator(board).create(feature, 'Login', '2')

        assert_match(/Cost center/, result.errors.join(' '))
        assert_equal({ project_id: feature.project_id, tracker_id: 1, parent_issue_id: feature.id, subject: 'Login', estimated_hours: 16.0 },
                     result.prefill)
      end
    end
  end

  def test_the_estimate_is_converted_with_the_hours_per_day_setting
    with_backlog_board do |board|
      feature = board.feature
      with_settings(plugin_redmine_pi_board: board.settings.merge('hours_per_day' => '1')) do
        result = creator(board).create(feature, 'Login with Apple', '2')

        assert_in_delta 2.0, result.issue.reload.estimated_hours
      end
    end
  end

  def test_an_estimate_with_more_than_two_decimals_is_refused_with_the_reason
    with_backlog_board do |board|
      feature = board.feature
      too_fine = I18n.t(:text_pi_board_days_too_fine)
      assert_no_difference 'Issue.count' do
        assert_equal [too_fine], creator(board).create(feature, 'Fix', '0.333').errors
        result = creator(board).create_in_cell(feature, subject: 'Fix', days: '0.333', assignee: board.member)
        assert_equal({ days: too_fine }, result.fields)
      end
    end
  end
end
