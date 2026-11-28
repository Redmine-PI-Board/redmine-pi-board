# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# A spillover is carried over as a follow-up task: a new task in the next iteration, linked
# to the original, which is closed. Everything or nothing is saved.
class PiBoardFollowUpTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def closed = IssueStatus.find(5)

  def with_follow_up_board(&)
    with_backlog_board do |board|
      settings = board.settings.merge('carry_over_mode' => 'follow_up', 'carry_over_close_status_id' => closed.id.to_s)
      with_settings(plugin_redmine_pi_board: settings) { yield board }
    end
  end

  def follow_up(board, original, lock_version: nil)
    PiBoardFollowUp.new(board.context).create(original, board.pi.iterations.last, lock_version: lock_version)
  end

  def test_the_follow_up_continues_the_task_in_the_next_iteration_and_closes_the_original
    with_follow_up_board do |board|
      anna = board.member
      feature = board.feature
      original = board.task(parent: feature, subject: 'Login', iteration: 1, team: 'Alpha', assignee: anna, estimate: 8)

      result = follow_up(board, original, lock_version: original.lock_version)

      assert_empty result.errors
      issue = result.issue.reload
      assert_equal I18n.t(:text_pi_board_follow_up_subject, subject: 'Login'), issue.subject
      assert_equal [feature.id, anna.id, board.version(2).id], [issue.parent_id, issue.assigned_to_id, issue.fixed_version_id]
      assert_equal 'Alpha', board.context.team_for(issue).name
      relation = IssueRelation.find_by!(issue_from_id: original.id, issue_to_id: issue.id)
      assert_equal IssueRelation::TYPE_DUPLICATES, relation.relation_type
      assert_equal closed, original.reload.status
      assert_equal board.version(1).id, original.fixed_version_id
    end
  end

  def test_without_a_close_status_nothing_is_created
    with_backlog_board do |board|
      original = board.task(iteration: 1, team: 'Alpha', assignee: board.member, estimate: 8)

      assert_no_difference 'Issue.count' do
        result = follow_up(board, original)

        assert_nil result.issue
        assert_equal [I18n.t(:text_pi_board_follow_up_no_status)], result.errors
      end
    end
  end

  def test_a_follow_up_redmine_refuses_creates_nothing_and_gives_redmines_reason
    with_follow_up_board do |board|
      original = board.task(iteration: 1, team: 'Alpha', assignee: board.member, estimate: 8)
      IssueCustomField.create!(name: 'Customer', field_format: 'string', is_required: true, is_for_all: true, tracker_ids: [1])

      assert_no_difference ['Issue.count', 'IssueRelation.count'] do
        result = follow_up(board, original)

        assert_nil result.issue
        assert_equal ['Customer cannot be blank'], result.errors
      end
      assert_not original.reload.closed?
    end
  end

  # The workflow requires a due date to close a task: the follow-up is already saved and
  # linked when closing the original fails, and is taken back with it.
  def test_an_original_that_cannot_be_closed_leaves_no_follow_up
    with_follow_up_board do |board|
      original = board.task(iteration: 1, team: 'Alpha', assignee: board.member, estimate: 8)
      Role.all.select(&:consider_workflow?).each do |role|
        WorkflowPermission.create!(role: role, tracker_id: 1, old_status: closed, field_name: 'due_date', rule: 'required')
      end

      assert_no_difference ['Issue.count', 'IssueRelation.count'] do
        result = follow_up(board, original, lock_version: original.lock_version)

        assert_nil result.issue
        assert_equal ['Due date cannot be blank'], result.errors
      end
      assert_not original.reload.closed?
    end
  end

  def test_an_original_changed_in_the_meantime_leaves_no_follow_up
    with_follow_up_board do |board|
      original = board.task(iteration: 1, team: 'Alpha', assignee: board.member, estimate: 8)
      stale = original.lock_version
      Issue.where(id: original.id).update_all('lock_version = lock_version + 1')

      assert_no_difference ['Issue.count', 'IssueRelation.count'] do
        assert_raises(ActiveRecord::StaleObjectError) { follow_up(board, original, lock_version: stale) }
      end
      assert_not original.reload.closed?
    end
  end
end
