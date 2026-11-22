# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# PB-907: after a change to an issue or a relation, the boards that can show it
# get a "changed" message, and only while live updates are switched on.
class PiBoardLiveUpdatesTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def live(board, &)
    with_settings(plugin_redmine_pi_board: board.settings.merge('live_updates' => '1'), &)
  end

  def expect_message(project)
    PiBoardCable.server.expects(:broadcast).with("pi_board:project:#{project.id}", { changed: true }).at_least_once
  end

  def test_live_updates_are_off_by_default
    assert_not PiBoardSettings.new({}).live_updates?
    assert PiBoardSettings.new('live_updates' => '1').live_updates?
  end

  def test_a_changed_issue_tells_the_board_of_its_project
    with_backlog_board do |board|
      task = board.task
      live(board) do
        expect_message(board.project)
        task.update!(subject: 'Changed elsewhere in Redmine')
      end
    end
  end

  def test_the_board_of_a_parent_project_is_told_too
    with_backlog_board do |board|
      child = Project.generate_with_parent!(board.project)
      child.trackers = board.project.trackers
      task = board.task
      task.update_column(:project_id, child.id)
      live(board) do
        expect_message(board.project)
        task.reload.update!(subject: 'Changed in the subproject')
      end
    end
  end

  def test_a_new_relation_tells_the_board
    with_backlog_board do |board|
      first = board.task
      second = board.task
      live(board) do
        expect_message(board.project)
        IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      end
    end
  end

  def test_nothing_is_sent_while_live_updates_are_off
    with_backlog_board do |board|
      PiBoardCable.server.expects(:broadcast).never
      board.task.update!(subject: 'Changed')
    end
  end

  def test_a_project_without_the_board_module_gets_nothing
    with_backlog_board do |board|
      board.project.enabled_module_names = board.project.enabled_module_names - ['program_board']
      task = board.task
      live(board) do
        PiBoardCable.server.expects(:broadcast).never
        task.update!(subject: 'Changed')
      end
    end
  end

  def test_a_failing_broadcast_does_not_stop_the_change
    with_backlog_board do |board|
      task = board.task
      live(board) do
        PiBoardCable.server.stubs(:broadcast).raises(IOError, 'adapter down')
        assert task.update(subject: 'Saved anyway')
      end
      assert_equal 'Saved anyway', task.reload.subject
    end
  end

  # IAEDP-160: the boards of a change are looked up once for the change log, the
  # live update and the pre-render.
  def test_the_boards_of_a_change_are_looked_up_once
    with_backlog_board do |board|
      task = board.task
      live(board) do
        PiBoardScope.expects(:boards_for).once.returns([board.project])
        task.update!(subject: 'Looked up once')
      end
    end
  end
end
