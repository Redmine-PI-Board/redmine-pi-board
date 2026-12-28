# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_lane_stubs'

# Whether a board's snapshot still is what Redmine has: the issues that differ, or that it must be read in full.
class PiBoardChecksTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport
  include PiBoardLaneStubs

  # What the checks find after the block ran: the issues that differ from a snapshot taken before, nil for anything else.
  def found(board)
    snapshot = PiBoardSnapshot.new(board.context, board.pi, board.scope)
    rest = PiBoardChecks.new(board.grid).rest
    yield
    board.project.reload # as another request has it: a project keeps its versions
    PiBoardChecks.new(board.grid).changed_since(snapshot, rest)
  end

  def test_nothing_differs_without_a_change
    with_backlog_board do |board|
      feature = board.feature
      board.task(iteration: 1, parent: feature)
      board.task(parent: feature, closed: true)
      assert_empty(found(board) { nil })
    end
  end

  def test_names_a_changed_a_moved_a_new_and_a_deleted_task
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      board.task(iteration: 1, team: 'Alpha')

      assert_equal([task.id], found(board) { task.reload.update!(subject: 'Changed') })
      assert_equal([task.id], found(board) { task.reload.update!(fixed_version: nil) })
      added = nil
      new_ids = found(board) { added = board.task(iteration: 2, team: 'Alpha') }
      assert_equal([added.id], new_ids)
      assert_equal([added.id], found(board) { added.destroy })
    end
  end

  # Redmine clears the assignee in bulk, without a new version of the issue, when someone leaves a project: also of
  # a task that is no card but listed in a breakdown, and of the other end of a dependency.
  def test_names_a_task_that_lost_its_assignee_in_bulk
    with_backlog_board do |board|
      anna = board.member
      task = board.task(iteration: 1, assignee: anna)
      done = board.task(parent: board.feature, assignee: anna, closed: true)
      partner = board.task(assignee: anna, closed: true)
      IssueRelation.create!(issue_from: partner, issue_to: task, relation_type: 'precedes')
      assert_equal([task, done, partner].map(&:id), found(board) { Issue.where(assigned_to: anna).update_all(assigned_to_id: nil) }.sort)
    end
  end

  def test_names_a_changed_feature_and_both_ends_of_a_new_dependency
    with_backlog_board do |board|
      feature = board.feature
      first, second = Array.new(2) { board.task(iteration: 1) }

      assert_equal([feature.id], found(board) { feature.update!(subject: 'Renamed') })
      assert_equal([first.id, second.id], found(board) { IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes') }.sort)
    end
  end

  # What is not in the change log and no issue of the board: everything is read again.
  def test_anything_else_that_changed_is_no_list_of_issues
    with_backlog_board do |board|
      member = board.member
      PiBoardContext.any_instance.stubs(:people).returns([member])
      assert_nil(found(board) { PiBoardCapacity.create!(user_id: member.id, version: board.version(1), days: 1) })
      assert_nil(found(board) { board.version(1).update!(name: "#{PiBoardBacklogBoard::PI}-I3") })
      assert_nil(found(board) { IssueStatus.first.update!(name: 'Renamed') })
      assert_nil(found(board) { board.member }, 'a new person')
    end
  end

  def test_an_absence_and_the_members_of_a_team_are_no_list_of_issues_either
    with_backlog_board do |board|
      board.project.trackers << Tracker.find(3)
      anna = board.member
      with_board_settings(board, 'tracker_roles' => board.settings['tracker_roles'].merge('3' => 'absence')) do
        assert_nil(found(board) do
          Issue.generate!(project: board.project, tracker_id: 3, assigned_to: anna, start_date: '2026-11-04', due_date: '2026-11-05')
        end)
      end
      stub_person_lanes
      assert_nil(found(board) { stub_person_lanes(members: { board.context.teams.first => [anna] }) })
    end
  end
end
