# frozen_string_literal: true

require_relative '../test_helper'

# The change log of the boards records which issue changed and reads
# the changes since a position.
class PiBoardChangeTest < ActiveSupport::TestCase
  def setup
    PiBoardChange.delete_all
  end

  def test_records_each_issue_once_and_skips_incomplete_pairs
    PiBoardChange.record([[1, 10], [1, 10], [2, 10], [nil, 11], [1, nil]])

    assert_equal [[1, 10], [2, 10]], PiBoardChange.order(:id).pluck(:project_id, :issue_id)
  end

  def test_reads_the_changes_of_the_projects_since_a_position
    PiBoardChange.record([[1, 10]])
    before = PiBoardChange.position([1])
    PiBoardChange.record([[1, 11], [2, 12]])

    ids, now = PiBoardChange.since(before, [1])
    assert_equal [11], ids
    assert_equal [[], now], PiBoardChange.since(now, [1])
    assert PiBoardChange.at?(now.number, now.size, [1])
    assert_not PiBoardChange.at?(before.number, before.size, [1])
  end

  def test_a_project_without_changes_has_a_position_too
    empty = PiBoardChange.position([1])
    assert PiBoardChange.at?(empty.number, empty.size, [1])

    PiBoardChange.record([[1, 10]])
    assert_not PiBoardChange.at?(empty.number, empty.size, [1])
    assert_equal [10], PiBoardChange.since(empty, [1]).first
  end

  # An entry gets its number when it is written and can be read when its transaction ends: a lower one may come later.
  def test_an_entry_that_appears_below_the_position_is_read_too
    PiBoardChange.record([[1, 10], [1, 11], [1, 12]])
    late = PiBoardChange.find_by!(issue_id: 11)
    late.delete
    before = PiBoardChange.position([1])
    PiBoardChange.insert_all([late.attributes])

    assert_not PiBoardChange.at?(before.number, before.size, [1])
    assert_equal [11], PiBoardChange.since(before, [1]).first
  end

  # Old changes are removed at most once an hour per process, not by
  # chance inside a save.
  def test_old_changes_are_pruned_once_an_hour
    PiBoardChange.instance_variable_set(:@pruned_at, nil)
    PiBoardChange.insert_all([{ project_id: 1, issue_id: 1, created_at: 2.days.ago }])
    PiBoardChange.record([[1, 2]])
    assert_equal [2], PiBoardChange.pluck(:issue_id)

    PiBoardChange.insert_all([{ project_id: 1, issue_id: 3, created_at: 2.days.ago }])
    PiBoardChange.record([[1, 4]])
    assert_equal [2, 3, 4], PiBoardChange.order(:issue_id).pluck(:issue_id), 'not again within the hour'

    travel(PiBoardChange::PRUNE_EVERY + 1.minute) { PiBoardChange.record([[1, 5]]) }
    assert_equal [2, 4, 5], PiBoardChange.order(:issue_id).pluck(:issue_id)
  end
end
