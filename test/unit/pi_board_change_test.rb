# frozen_string_literal: true

require_relative '../test_helper'

# The change log of the boards records which issue changed and reads
# the changes after a version.
class PiBoardChangeTest < ActiveSupport::TestCase
  def setup
    PiBoardChange.delete_all
  end

  def test_records_each_issue_once_and_skips_incomplete_pairs
    PiBoardChange.record([[1, 10], [1, 10], [2, 10], [nil, 11], [1, nil]], Time.current)

    assert_equal [[1, 10], [2, 10]], PiBoardChange.order(:id).pluck(:project_id, :issue_id)
  end

  # Each issue with its first and last change and the time the earliest of them was made.
  def test_reads_the_changes_of_the_projects_after_a_version
    PiBoardChange.record([[1, 10]], Time.current)
    version = PiBoardChange.latest
    made = Time.current.change(usec: 0)
    PiBoardChange.record([[1, 11], [2, 12], [1, 11]], made)
    PiBoardChange.record([[1, 11]], made - 1.minute)

    first, last = PiBoardChange.where(project_id: 1, issue_id: 11).order(:id).ids
    assert_equal [{ 11 => [first, last, made - 1.minute] }, last], PiBoardChange.since(version, [1])
    assert_equal [{}, PiBoardChange.latest], PiBoardChange.since(PiBoardChange.latest, [1])
  end

  # A change without the time it was made is not recorded as made now, which
  # would be after its commit.
  def test_a_change_without_the_time_it_was_made_is_refused
    assert_raises(ActiveRecord::NotNullViolation) { PiBoardChange.record([[1, 10]], nil) }
  end

  # Old changes are removed at most once an hour per process, not by
  # chance inside a save.
  def test_old_changes_are_pruned_once_an_hour
    PiBoardChange.instance_variable_set(:@pruned_at, nil)
    PiBoardChange.insert_all([{ project_id: 1, issue_id: 1, created_at: 2.days.ago }])
    PiBoardChange.record([[1, 2]], Time.current)
    assert_equal [2], PiBoardChange.pluck(:issue_id)

    PiBoardChange.insert_all([{ project_id: 1, issue_id: 3, created_at: 2.days.ago }])
    PiBoardChange.record([[1, 4]], Time.current)
    assert_equal [2, 3, 4], PiBoardChange.order(:issue_id).pluck(:issue_id), 'not again within the hour'

    travel(PiBoardChange::PRUNE_EVERY + 1.minute) { PiBoardChange.record([[1, 5]], Time.current) }
    assert_equal [2, 4, 5], PiBoardChange.order(:issue_id).pluck(:issue_id)
  end
end
