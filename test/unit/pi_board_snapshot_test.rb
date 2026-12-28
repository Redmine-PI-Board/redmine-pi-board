# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# What a board is worked out from: read once, and after a change only the changed issues again.
class PiBoardSnapshotTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def snapshot(board, user = User.current) = PiBoardSnapshot.new(board.context, board.pi, board.scope(user))

  # Those that are no cards stay listed when others change.
  def test_the_tasks_of_a_feature_are_all_the_user_may_see_by_number
    with_backlog_board do |board|
      feature = board.feature
      open = board.task(parent: feature, iteration: 1)
      done = board.task(parent: feature, closed: true)
      board.task(parent: board.feature)
      secret = board.task(parent: feature).tap { |task| task.update_column(:is_private, true) }

      whole = snapshot(board)
      assert_equal [open.id, done.id, secret.id], whole.tasks_of(feature.id).map(&:id)
      assert_equal [open.id, done.id, secret.id], whole.with([open.id], board.scope).tasks_of(feature.id).map(&:id)
      limited = board.user_with(:view_issues, :view_program_board)
      assert_equal [open.id, done.id], snapshot(board, limited).tasks_of(feature.id).map(&:id)
    end
  end

  def test_a_feature_that_comes_onto_the_board_brings_all_its_tasks
    with_backlog_board do |board|
      feature = board.feature(pi: PiBoardBacklogBoard::OTHER_PI)
      done = board.task(parent: feature, closed: true)
      task = board.task(iteration: 1, parent: board.feature)
      before = snapshot(board)
      task.update!(parent_issue_id: feature.id)

      assert_equal [done.id, task.id], before.with([task.id], board.scope).tasks_of(feature.id).map(&:id)
    end
  end

  def test_issues_share_the_records_they_have_in_common
    with_backlog_board do |board|
      first, second = Array.new(2) { board.task(iteration: 1) }
      before = snapshot(board)
      after = before.with([first.id], board.scope)

      [:project, :status, :priority].each { |name| assert_same before.card(second.id).public_send(name), after.card(first.id).public_send(name) }
    end
  end

  def test_after_a_change_only_the_changed_issues_are_read_again
    with_backlog_board do |board|
      changed, other = Array.new(2) { board.task(iteration: 1) }
      before = snapshot(board)
      [changed, other].each { |task| task.reload.update!(subject: 'New') }

      after = before.with([changed.id], board.scope)

      assert_equal %w[New Task], [changed, other].map { |task| after.tasks[task.id].subject }
      assert_equal 'Task', before.tasks[changed.id].subject, 'the snapshot itself never changes'
    end
  end

  # The board only learns of changes of its own issues. One that left it and changes meanwhile is read again when it
  # comes back.
  def test_an_issue_that_left_the_board_is_read_again_when_it_comes_back
    with_backlog_board do |board|
      feature = board.feature(pi: PiBoardBacklogBoard::OTHER_PI)
      task = board.task(iteration: 1, parent: feature)
      first = snapshot(board)
      task.update!(parent_issue_id: nil)
      without = first.with([task.id], board.scope)
      assert_nil without.card(feature.id)

      feature.reload.update!(subject: 'Renamed')
      task.reload.update!(parent_issue_id: feature.id)

      assert_equal 'Renamed', without.with([task.id], board.scope).features[feature.id].subject
    end
  end

  # Absences are part of what is kept with a snapshot, as the iterations are.
  def test_after_a_change_of_an_absence_it_is_read_in_full
    with_backlog_board do |board|
      board.project.trackers << Tracker.find(3)
      with_board_settings(board, 'tracker_roles' => board.settings['tracker_roles'].merge('3' => 'absence')) do
        before = snapshot(board)
        absence = Issue.generate!(project: board.project, tracker_id: 3, assigned_to: board.member, start_date: '2026-11-04', due_date: '2026-11-05')

        assert_nil before.with([absence.id], board.scope)
      end
    end
  end
end
