# frozen_string_literal: true

require_relative '../support/pi_board_features_board'

class PiBoardFeaturesTest < ActiveSupport::TestCase
  include PiBoardFeaturesSupport

  def ids(entries)
    entries.map { |entry| entry.issue.id }
  end

  def test_lists_the_features_of_the_pi_also_without_tasks
    with_features_board do |board|
      empty = board.feature(subject: 'No tasks yet')

      entries = board.features.entries
      assert_equal [empty.id], ids(entries)
      assert_equal 0, entries.first.task_count
      assert_not entries.first.spillover
    end
  end

  def test_features_of_other_pis_without_tasks_are_not_listed
    with_features_board do |board|
      board.feature(pi: PiBoardFeaturesBoard::OTHER_PI)

      assert_empty board.features.entries
    end
  end

  def test_feature_of_another_pi_with_tasks_in_this_pi_is_a_spillover_marked_with_its_pi
    with_features_board do |board|
      own = board.feature(subject: 'Own')
      spill = board.feature(subject: 'Spill', pi: PiBoardFeaturesBoard::OTHER_PI)
      board.task(parent: spill, iteration: 1)

      entries = board.features.entries
      assert_equal [own.id, spill.id], ids(entries)
      assert_equal [false, true], entries.map(&:spillover)
      assert_equal PiBoardFeaturesBoard::OTHER_PI, entries.last.pi_name
    end
  end

  def test_feature_without_a_pi_with_tasks_here_is_a_spillover_without_a_pi_name
    with_features_board do |board|
      feature = board.feature(pi: nil)
      board.task(parent: feature)

      entry = board.features.entries.first
      assert entry.spillover
      assert_nil entry.pi_name
    end
  end

  # Estimates are entered in hours and summed in days (8 hours per day).
  def test_counts_the_tasks_and_sums_their_estimates_in_days
    with_features_board do |board|
      feature = board.feature
      board.task(parent: feature, estimate: 3, iteration: 1)
      board.task(parent: feature, estimate: 5, iteration: 2)
      board.task(parent: feature)

      entry = board.features.entries.first
      assert_equal 3, entry.task_count
      assert_in_delta 1.0, entry.estimate
    end
  end

  def test_only_tasks_on_the_board_count
    with_features_board do |board|
      feature = board.feature
      on_board = board.task(parent: feature, estimate: 2, iteration: 1)
      unplanned = board.task(parent: feature, estimate: 1)
      board.task(parent: feature, estimate: 4, other_pi: true)
      board.task(parent: feature, estimate: 8, closed: true)

      entry = board.features.entries.first
      assert_equal [on_board.id, unplanned.id].sort, entry.task_ids.sort
      assert_in_delta 0.375, entry.estimate
    end
  end

  def test_a_spillover_counts_only_its_tasks_in_this_pi
    with_features_board do |board|
      spill = board.feature(pi: PiBoardFeaturesBoard::OTHER_PI)
      here = board.task(parent: spill, estimate: 2, iteration: 1)
      board.task(parent: spill, estimate: 6, other_pi: true)

      entry = board.features.entries.first
      assert_equal [here.id], entry.task_ids
      assert_in_delta 0.25, entry.estimate
    end
  end

  def test_color_is_stable_and_differs_between_features
    with_features_board do |board|
      first = board.feature
      second = board.feature

      colors = board.features.entries.map(&:color)
      assert_equal colors, board.features.entries.map(&:color)
      assert_equal 2, colors.uniq.size
      assert(colors.all? { |color| PiBoardFeatures::PALETTE.include?(color) })
      assert_equal [first.id, second.id], ids(board.features.entries)
    end
  end

  def test_features_the_user_may_not_see_are_left_out
    with_features_board do |board|
      visible = board.feature(subject: 'Public')
      board.feature(subject: 'Secret', secret: true)
      developer = User.generate!
      User.add_to_project(developer, board.project, Role.find(2))

      assert_equal [visible.id], ids(board.features(developer).entries)
    end
  end

  # The panel filters by how far a feature is planned.
  def test_a_feature_is_planned_partly_planned_or_not_broken_down
    with_features_board do |board|
      empty = board.feature(subject: 'Empty')
      partly = board.feature(subject: 'Partly')
      board.task(parent: partly, iteration: 1)
      board.task(parent: partly)
      planned = board.feature(subject: 'Planned')
      board.task(parent: planned, iteration: 2)

      states = board.features.entries.to_h { |entry| [entry.issue.id, entry.planned_state] }
      assert_equal({ empty.id => :none, partly.id => :partly, planned.id => :planned }, states)
    end
  end

  # Without a priority field the panel uses Redmine's issue priority, highest first.
  def test_the_priority_of_a_feature_is_its_issue_priority_without_a_field
    with_features_board do |board|
      high = board.feature(subject: 'High').tap { |issue| issue.update!(priority: IssuePriority.find_by!(name: 'High')) }
      low = board.feature(subject: 'Low').tap { |issue| issue.update!(priority: IssuePriority.find_by!(name: 'Low')) }
      context = PiBoardContext.new(board.project)

      assert_equal 'High', context.feature_priority_of(high).first
      assert_operator context.feature_priority_of(high).last, :<, context.feature_priority_of(low).last
    end
  end

  # With an integer field the smallest number is the highest priority; a feature without a value comes last.
  def test_with_an_integer_priority_field_the_smallest_number_comes_first
    with_features_board do |board|
      field = IssueCustomField.create!(name: 'Priority number', field_format: 'int', is_for_all: true, tracker_ids: [2])
      three = board.feature(subject: 'Three').tap { |issue| issue.update!(custom_field_values: { field.id.to_s => '3' }) }
      one = board.feature(subject: 'One').tap { |issue| issue.update!(custom_field_values: { field.id.to_s => '1' }) }
      none = board.feature(subject: 'None')
      with_settings(plugin_redmine_pi_board: board.settings.merge('feature_priority_field_id' => field.id.to_s)) do
        context = PiBoardContext.new(board.project)
        keys = [one, three, none].map { |issue| context.feature_priority_of(Issue.find(issue.id)).last }

        assert_equal [1, 3, Float::INFINITY], keys
      end
    end
  end

  # With a list field the first value is the highest priority; a feature without a value comes last.
  def test_the_priority_of_a_feature_comes_from_the_priority_field
    with_features_board do |board|
      field = IssueCustomField.create!(name: 'Feature priority', field_format: 'list', possible_values: %w[Top Middle Bottom],
                                       is_for_all: true, tracker_ids: [2])
      bottom = board.feature(subject: 'Bottom').tap { |issue| issue.update!(custom_field_values: { field.id.to_s => 'Bottom' }) }
      top = board.feature(subject: 'Top').tap { |issue| issue.update!(custom_field_values: { field.id.to_s => 'Top' }) }
      none = board.feature(subject: 'None')
      with_settings(plugin_redmine_pi_board: board.settings.merge('feature_priority_field_id' => field.id.to_s)) do
        context = PiBoardContext.new(board.project)
        keys = [top, bottom, none].map { |issue| context.feature_priority_of(Issue.find(issue.id)) }

        assert_equal [['Top', 0], ['Bottom', 2], [nil, Float::INFINITY]], keys
      end
    end
  end
end
