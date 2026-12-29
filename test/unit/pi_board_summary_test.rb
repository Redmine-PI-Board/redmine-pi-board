# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# The summary board of done PI-Features by product (project) and iteration.
# Partly done features on request, and a filter of the products.
class PiBoardSummaryTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def summary(board, **) = PiBoardSummary.new(board.context, board.pi, board.scope, **)

  # Closes a task on a day; Redmine records when an issue was closed in closed_on.
  def close(task, on)
    task.update_columns(status_id: IssueStatus.where(is_closed: true).first.id, closed_on: on.to_time.change(hour: 12))
  end

  def placed(board, **options)
    summary(board, **options).rows.to_h do |row|
      [row.project, row.features.transform_values { |entries| entries.map { |entry| entry.feature.id } }]
    end
  end

  # [closed, total, note] of each shown feature by id.
  def progress(board)
    summary(board, partly: true).rows.flat_map { |row| row.features.values.flatten }
                                .to_h { |entry| [entry.feature.id, [entry.closed, entry.total, entry.note]] }
  end

  def test_a_done_feature_stands_in_the_iteration_in_which_its_last_task_was_closed
    with_backlog_board do |board|
      feature = board.feature
      close(board.task(parent: feature), Date.new(2026, 11, 4))
      close(board.task(parent: feature), Date.new(2026, 11, 17))

      assert_equal({ board.project => { board.version(2).id => [feature.id] } }, placed(board))
    end
  end

  def test_a_feature_with_an_open_task_or_without_tasks_is_not_shown
    with_backlog_board do |board|
      partly = board.feature
      close(board.task(parent: partly), Date.new(2026, 11, 4))
      board.task(parent: partly)
      board.feature

      assert_equal({ board.project => {} }, placed(board))
    end
  end

  def test_each_project_is_a_row_of_its_own
    with_backlog_board do |board|
      product = Project.generate_with_parent!(board.project)
      product.trackers = board.project.trackers
      product.enable_module!(:program_board)
      own = board.feature
      other = board.feature
      other.update_column(:project_id, product.id)
      close(board.task(parent: own), Date.new(2026, 11, 4))
      close(board.task(parent: other), Date.new(2026, 11, 20))

      assert_equal({ board.project => { board.version(1).id => [own.id] }, product => { board.version(2).id => [other.id] } },
                   placed(board))
    end
  end

  def test_a_feature_done_outside_the_pi_has_no_place
    with_backlog_board do |board|
      close(board.task(parent: board.feature), Date.new(2026, 12, 15))

      assert_equal({ board.project => {} }, placed(board))
    end
  end

  def test_features_of_other_pis_are_not_shown
    with_backlog_board do |board|
      close(board.task(parent: board.feature(pi: PiBoardBacklogBoard::OTHER_PI)), Date.new(2026, 11, 4))

      assert_empty summary(board).rows
    end
  end

  def test_the_columns_are_as_wide_as_their_days
    with_backlog_board do |board|
      result = summary(board)

      assert_equal [12, 14], result.columns.map { |iteration| result.days(iteration) }
    end
  end

  def test_a_release_is_a_marker_at_its_date
    with_backlog_board do |board|
      field = VersionCustomField.create!(name: 'Type', field_format: 'list', possible_values: ['Release'])
      release = Version.new(project: board.project, name: 'R1', status: 'open', effective_date: Date.new(2026, 11, 20))
      release.custom_field_values = { field.id.to_s => 'Release' }
      release.save!

      settings = board.settings.merge('release_type_field_id' => field.id.to_s, 'release_types' => ['Release'])
      with_settings(plugin_redmine_pi_board: settings) do
        markers = PiBoardSummary.new(PiBoardContext.new(board.project), board.pi, board.scope).markers(board.pi.iterations[1])

        assert_equal ['R1'], markers.map { |marker| marker.milestone.name }
        assert_in_delta 46.4, markers.first.offset, 0.1   # day 7 of 14, at its middle
      end
    end
  end

  # The first iteration ends on a Friday, the second starts on the Monday after it.
  def test_a_release_on_a_weekend_stands_at_the_end_of_the_iteration_that_ended
    with_backlog_board do |board|
      start = VersionCustomField.create!(name: 'Start', field_format: 'date')
      type = VersionCustomField.create!(name: 'Type', field_format: 'list', possible_values: ['Release'])
      Version.find(board.version(2).id).update!(custom_field_values: { start.id.to_s => '2026-11-16' })
      Version.create!(project: board.project, name: 'R1', status: 'open', effective_date: Date.new(2026, 11, 15),
                      custom_field_values: { type.id.to_s => 'Release' })
      values = { 'iteration_start_field_id' => start.id.to_s, 'release_type_field_id' => type.id.to_s, 'release_types' => ['Release'] }

      with_board_settings(board, values) do
        assert_equal [100], summary(board).markers(board.pi.iterations.first).map(&:offset)
      end
    end
  end

  def test_a_partly_done_feature_stands_where_its_open_tasks_are_planned_to_end
    with_backlog_board do |board|
      done = board.feature
      close(board.task(parent: done), Date.new(2026, 11, 4))
      partly = board.feature
      close(board.task(parent: partly), Date.new(2026, 11, 4))
      board.task(parent: partly, iteration: 1)
      board.task(parent: partly, iteration: 2)
      board.task(parent: board.feature, iteration: 1) # nothing closed: not shown

      assert_equal({ board.project => { board.version(1).id => [done.id] } }, placed(board))
      assert_equal({ board.project => { board.version(1).id => [done.id], board.version(2).id => [partly.id] } },
                   placed(board, partly: true))
      assert_equal({ done.id => [1, 1, nil], partly.id => [1, 3, nil] }, progress(board))
    end
  end

  def test_a_partly_done_feature_without_planned_open_tasks_or_planned_later_stands_in_the_last_column
    with_backlog_board do |board|
      unplanned = board.feature
      close(board.task(parent: unplanned), Date.new(2026, 11, 4))
      board.task(parent: unplanned)
      later = board.feature
      close(board.task(parent: later), Date.new(2026, 11, 4))
      next_pi = Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::OTHER_PI}-I1", status: 'open',
                                effective_date: Date.new(2027, 1, 15))
      board.task(parent: later, iteration: 1).update_column(:fixed_version_id, next_pi.id)

      assert_equal({ board.project => { board.version(2).id => [unplanned.id, later.id] } }, placed(board, partly: true))
      assert_equal({ unplanned.id => [1, 2, :not_planned], later.id => [1, 2, :later] }, progress(board))
    end
  end

  def test_a_partly_done_feature_with_an_open_task_in_an_iteration_without_a_due_date_is_later
    with_backlog_board do |board|
      later = board.feature
      close(board.task(parent: later), Date.new(2026, 11, 4))
      board.task(parent: later, iteration: 1)
      undated = Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::OTHER_PI}-I1", status: 'open')
      board.task(parent: later, iteration: 1).update_column(:fixed_version_id, undated.id)

      assert_equal({ later.id => [1, 3, :later] }, progress(board))
    end
  end

  def test_a_partly_done_feature_whose_open_tasks_are_overdue_stands_in_the_first_column
    with_backlog_board do |board|
      overdue = board.feature
      close(board.task(parent: overdue), Date.new(2026, 11, 4))
      earlier = Version.create!(project: board.project, name: '2026-PI3-I1', status: 'open', effective_date: Date.new(2026, 10, 16))
      board.task(parent: overdue, iteration: 1).update_column(:fixed_version_id, earlier.id)

      assert_equal({ board.project => { board.version(1).id => [overdue.id] } }, placed(board, partly: true))
      assert_equal({ overdue.id => [1, 2, nil] }, progress(board))
    end
  end

  def test_the_products_shown_can_be_chosen_and_unknown_ones_are_ignored
    with_backlog_board do |board|
      product = Project.generate_with_parent!(board.project, name: 'Another product')
      product.trackers = board.project.trackers
      product.enable_module!(:program_board)
      board.feature
      board.feature.update_column(:project_id, product.id)

      assert_equal [board.project, product].sort_by { |p| p.name.downcase }, summary(board).products
      assert_equal [product], placed(board, products: [product.identifier, 'nonsense']).keys
      assert_equal [product.identifier], summary(board, products: [product.identifier, 'nonsense']).selected_products
      assert_equal 2, placed(board, products: ['nonsense']).size
    end
  end
end
