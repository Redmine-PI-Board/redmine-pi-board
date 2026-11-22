# frozen_string_literal: true

require_relative '../test_helper'

# PB-909: the change log of the boards records which issue changed and reads
# the changes after a version.
class PiBoardChangeTest < ActiveSupport::TestCase
  def setup
    PiBoardChange.delete_all
  end

  def test_records_each_issue_once_and_skips_incomplete_pairs
    PiBoardChange.record([[1, 10], [1, 10], [2, 10], [nil, 11], [1, nil]])

    assert_equal [[1, 10], [2, 10]], PiBoardChange.order(:id).pluck(:project_id, :issue_id)
  end

  def test_reads_the_changes_of_the_projects_after_a_version
    PiBoardChange.record([[1, 10]])
    version = PiBoardChange.latest
    PiBoardChange.record([[1, 11], [2, 12], [1, 11]])
    PiBoardChange.record([[1, 11]])

    assert_equal [[11], PiBoardChange.where(project_id: 1).maximum(:id)], PiBoardChange.since(version, [1])
    assert_equal [[], PiBoardChange.latest], PiBoardChange.since(PiBoardChange.latest, [1])
  end
end
