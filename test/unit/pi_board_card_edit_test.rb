# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# PB-303: the fields of a task are changed from the side panel through the board's write path.
class PiBoardCardEditTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def updater(board, user = User.current) = PiBoardIssueUpdater.new(board.context, user)
  def reload(task) = Issue.find(task.id)

  def test_the_subject_description_and_estimate_are_changed_together
    with_backlog_board do |board|
      task = board.task(subject: 'Old', estimate: 8)

      errors = updater(board).edit(task, { 'subject' => 'New', 'description' => 'Why', 'estimated_hours' => 16.0 })

      assert_empty errors
      assert_equal ['New', 'Why', 16.0], [reload(task).subject, reload(task).description, reload(task).estimated_hours]
    end
  end

  def test_the_change_is_one_ordinary_issue_change_with_a_history_entry
    with_backlog_board do |board|
      task = board.task

      assert_difference 'Journal.count', 1 do
        updater(board).edit(task, { 'subject' => 'New', 'estimated_hours' => 4.0 })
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

      assert_equal [I18n.t(:text_pi_board_move_forbidden)], updater(board, user).edit(task, { 'subject' => 'New' })

      assert_equal 'Old', reload(task).subject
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

  def test_the_panel_has_no_way_to_delete
    assert_not_includes PiBoardIssueUpdater.instance_methods(false), :destroy
    assert_not_includes PiBoardIssueUpdater.instance_methods(false), :delete
  end
end
