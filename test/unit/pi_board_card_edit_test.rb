# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# The fields of a task are changed from the side panel through the board's write path.
class PiBoardCardEditTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def updater(board, user = User.current) = PiBoardIssueUpdater.new(board.context, user)
  def reload(task) = Issue.find(task.id)

  def remaining_field(format = 'float')
    IssueCustomField.create!(name: 'Remaining', field_format: format, is_for_all: true, tracker_ids: [1, 2])
  end

  def with_remaining_field(board, field, hours_per_day: '8', &)
    with_settings(plugin_redmine_pi_board: board.settings.merge('remaining_estimate_field_id' => field.id.to_s,
                                                                'hours_per_day' => hours_per_day), &)
  end

  def test_the_subject_description_and_estimate_are_changed_together
    with_backlog_board do |board|
      task = board.task(subject: 'Old', estimate: 8)

      errors = updater(board).edit(task, { 'subject' => 'New', 'description' => 'Why', 'estimate' => '2' })

      assert_empty errors
      assert_equal ['New', 'Why', 16.0], [reload(task).subject, reload(task).description, reload(task).estimated_hours]
    end
  end

  def test_the_change_is_one_ordinary_issue_change_with_a_history_entry
    with_backlog_board do |board|
      task = board.task

      assert_difference 'Journal.count', 1 do
        updater(board).edit(task, { 'subject' => 'New', 'estimate' => '0.5' })
      end
    end
  end

  def test_a_new_iteration_is_set_like_a_move
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      assert_empty updater(board).edit(task, {}, iteration: board.pi.iterations.last)

      assert_equal board.version(2).id, reload(task).fixed_version_id
    end
  end

  def test_a_locked_iteration_is_refused
    with_backlog_board do |board|
      task = board.task(iteration: 1)
      board.version(2).update!(status: 'locked')
      locked = board.pi.iterations.last

      assert_equal [I18n.t(:text_pi_board_iteration_locked)], updater(board).edit(task, {}, iteration: locked)
    end
  end

  def test_nothing_changed_saves_nothing
    with_backlog_board do |board|
      task = board.task

      assert_no_difference 'Journal.count' do
        assert_empty updater(board).edit(task, {})
      end
    end
  end

  def test_a_user_without_the_right_changes_nothing
    with_backlog_board do |board|
      task = board.task(subject: 'Old')
      user = board.user_with(:view_issues, :view_program_board)

      assert_equal [I18n.t(:text_pi_board_card_forbidden)], updater(board, user).edit(task, { 'subject' => 'New' })

      assert_equal 'Old', reload(task).subject
    end
  end

  def test_a_field_the_workflow_makes_read_only_is_refused
    with_backlog_board do |board|
      task = board.task(subject: 'Old', estimate: 8)
      user = board.user_with(:view_issues, :edit_issues, :view_program_board, :edit_program_board)
      role = user.roles_for_project(board.project).sole
      WorkflowPermission.create!(role: role, tracker_id: task.tracker_id, old_status_id: task.status_id,
                                 field_name: 'subject', rule: 'readonly')

      assert_equal [I18n.t(:text_pi_board_card_forbidden)], updater(board, user).edit(task, { 'subject' => 'New' })
      assert_empty updater(board, user).edit(task, { 'estimate' => '2' })

      assert_equal ['Old', 16.0], [reload(task).subject, reload(task).estimated_hours]
    end
  end

  def test_a_task_no_longer_needed_is_closed_with_a_closed_status
    with_backlog_board do |board|
      task = board.task(iteration: 1)
      closed = IssueStatus.where(is_closed: true).first

      assert_empty updater(board).edit(task, { 'status_id' => closed.id.to_s })

      assert reload(task).closed?
      assert Issue.exists?(task.id)
    end
  end

  def test_a_card_changed_in_the_meantime_is_not_overwritten
    with_backlog_board do |board|
      task = board.task
      stale = task.lock_version
      Issue.where(id: task.id).update_all('lock_version = lock_version + 1')

      assert_raises(ActiveRecord::StaleObjectError) do
        updater(board).edit(reload(task), { 'subject' => 'New' }, lock_version: stale)
      end
    end
  end

  def test_the_remaining_estimate_in_days_is_saved_in_hours_in_its_field
    with_backlog_board do |board|
      field = remaining_field
      task = board.task

      with_remaining_field(board, field, hours_per_day: '6') do
        assert_empty updater(board).edit(task, { 'remaining' => '1,5' })
      end

      assert_equal '9.0', reload(task).custom_field_value(field)
    end
  end

  def test_an_integer_field_takes_a_remaining_estimate_of_whole_hours
    with_backlog_board do |board|
      field = remaining_field('int')
      task = board.task

      with_remaining_field(board, field) do
        assert_empty updater(board).edit(task, { 'remaining' => '1.5' })
        assert_equal ['Remaining takes whole hours only: enter a number of days that makes whole hours.'],
                     updater(board).edit(reload(task), { 'subject' => 'New', 'remaining' => '0.33' })
        assert_equal '12', reload(task).custom_field_value(field)
        assert_not_equal 'New', reload(task).subject, 'nothing is saved'
        assert_empty updater(board).edit(task, { 'remaining' => '' })
      end

      assert_equal '', reload(task).custom_field_value(field).to_s
    end
  end

  def test_an_empty_remaining_estimate_clears_the_field
    with_backlog_board do |board|
      field = remaining_field
      task = board.task
      task.update!(custom_field_values: { field.id.to_s => '12' })

      with_remaining_field(board, field) do
        assert_empty updater(board).edit(reload(task), { 'remaining' => '' })
      end

      assert_equal '', reload(task).custom_field_value(field).to_s
    end
  end

  def test_without_a_remaining_estimate_field_the_remaining_estimate_saves_nothing
    with_backlog_board do |board|
      task = board.task

      assert_no_difference 'Journal.count' do
        assert_empty updater(board).edit(task, { 'remaining' => '2' })
      end
    end
  end
end
