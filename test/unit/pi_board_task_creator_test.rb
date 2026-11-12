require_relative '../support/pi_board_backlog_board'

class PiBoardTaskCreatorTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def creator(board, user = User.current)
    PiBoardTaskCreator.new(board.context, user)
  end

  def test_creates_a_task_under_the_feature_from_a_name_and_days
    with_backlog_board do |board|
      feature = board.feature
      result = creator(board).create(feature, 'Login with Apple 2')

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

  def test_the_new_task_appears_under_its_feature_in_the_backlog
    with_backlog_board do |board|
      feature = board.feature
      creator(board).create(feature, 'Login with Apple 2')

      group = board.backlog.groups.find { |g| g.entry&.issue&.id == feature.id }

      assert_equal ['Login with Apple'], group.tasks.map(&:subject)
    end
  end

  def test_a_line_without_a_valid_estimate_creates_nothing
    with_backlog_board do |board|
      feature = board.feature

      ['No estimate', 'Free 0', ''].each do |line|
        assert_no_difference 'Issue.count' do
          assert_equal [I18n.t(:text_pi_board_task_line_invalid)], creator(board).create(feature, line).errors
        end
      end
    end
  end

  def test_a_user_who_may_not_add_issues_creates_nothing
    with_backlog_board do |board|
      feature = board.feature
      user = board.user_with(:view_issues, :view_program_board, :edit_program_board)

      assert_no_difference 'Issue.count' do
        assert_equal [I18n.t(:text_pi_board_task_forbidden)], creator(board, user).create(feature, 'Login 2').errors
      end
    end
  end

  def test_missing_required_fields_are_named_and_the_full_form_is_offered
    with_backlog_board do |board|
      feature = board.feature
      IssueCustomField.create!(name: 'Cost center', field_format: 'string', is_required: true,
                               is_for_all: true, tracker_ids: [1])

      assert_no_difference 'Issue.count' do
        result = creator(board).create(feature, 'Login 2')

        assert_match(/Cost center/, result.errors.join(' '))
        assert_equal({ tracker_id: 1, parent_issue_id: feature.id, subject: 'Login', estimated_hours: 16.0 }, result.prefill)
      end
    end
  end

  def test_the_estimate_is_converted_with_the_hours_per_day_setting
    with_backlog_board do |board|
      feature = board.feature
      with_settings(plugin_redmine_pi_board: board.settings.merge('hours_per_day' => '1')) do
        result = creator(board).create(feature, 'Login with Apple 2')

        assert_in_delta 2.0, result.issue.reload.estimated_hours
      end
    end
  end
end
