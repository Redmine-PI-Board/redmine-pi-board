# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# The PI summary: the planned and completed PI-Features of a PI by product (project) and iteration, and its releases.
class PiBoardSummaryTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def summary(board, **) = PiBoardSummary.new(board.context, board.pi, board.scope, **)

  # Gives an issue a status in the database; closed_on is the day on which Redmine recorded its last closing. Not
  # through the loaded record: its lock version may be older than the one of a parent, and then nothing is saved.
  def set_status(issue, name, on: nil)
    values = { status_id: IssueStatus.find_by!(name: name).id }
    values[:closed_on] = on.to_time.change(hour: 12) if on
    Issue.where(id: issue.id).update_all(values)
  end

  def close(task, on) = set_status(task, 'Closed', on: on)

  # Plans a task for a version that is no iteration of the board's PI.
  def plan_in(board, task, name, due)
    version = Version.create!(project: board.project, name: name, status: 'open', effective_date: due)
    Issue.where(id: task.id).update_all(fixed_version_id: version.id)
  end

  # With these statuses chosen in the settings: { status name => 'planned', 'completed' or 'hidden' }.
  def with_states(board, states, &)
    with_board_settings(board, { 'feature_states' => states.transform_keys { |name| IssueStatus.find_by!(name: name).id.to_s } }, &)
  end

  # Where the shown features are: by project the ids per iteration number, nil outside the iterations.
  def placed(board, **)
    numbers = board.pi.iterations.to_h { |iteration| [iteration.id, iteration.number] }
    summary(board, **).rows.to_h do |row|
      [row.project, row.features.to_h { |id, entries| [numbers[id], entries.map { |entry| entry.feature.id }] }]
    end
  end

  # What the summary says about a feature: [state, closed, total, unplanned, the day it was done or its last iteration].
  def said(board, feature)
    entry = summary(board).rows.flat_map { |row| row.features.values.flatten }.find { |one| one.feature == feature }
    [entry.state, entry.closed, entry.total, entry.unplanned, entry.done_on || entry.last_iteration&.name]
  end

  def test_a_completed_feature_stands_in_the_iteration_in_which_its_last_task_was_closed
    with_backlog_board do |board|
      feature = board.feature
      close(board.task(parent: feature, iteration: 1), Date.new(2026, 11, 4))
      close(board.task(parent: feature, iteration: 1), Date.new(2026, 11, 17))

      assert_equal({ board.project => { 2 => [feature.id] } }, placed(board))
      assert_equal [:completed, 2, 2, 0, Date.new(2026, 11, 17)], said(board, feature)
    end
  end

  def test_a_planned_feature_stands_in_the_last_iteration_of_its_open_tasks
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, iteration: 1)
      board.task(parent: feature, iteration: 2)
      nearly_done = board.feature
      close(board.task(parent: nearly_done, iteration: 2), Date.new(2026, 11, 4))
      board.task(parent: nearly_done, iteration: 1)
      board.task(parent: nearly_done)

      assert_equal({ board.project => { 1 => [nearly_done.id], 2 => [feature.id] } }, placed(board))
      assert_equal [:planned, 0, 2, 0, board.version(2).name], said(board, feature)
      assert_equal [:planned, 1, 3, 1, board.version(1).name], said(board, nearly_done)
    end
  end

  # Nobody chose statuses: Redmine knows only open and closed.
  def test_without_chosen_statuses_a_feature_is_completed_when_it_or_all_its_tasks_are_closed
    with_backlog_board do |board|
      closed_with_open_task, all_tasks_closed, closed_without_tasks, open_without_tasks = Array.new(4) { board.feature }
      close(board.task(parent: closed_with_open_task, iteration: 2), Date.new(2026, 11, 4))
      board.task(parent: closed_with_open_task, iteration: 2)
      close(closed_with_open_task, Date.new(2026, 11, 20))
      close(board.task(parent: all_tasks_closed), Date.new(2026, 11, 4))
      close(closed_without_tasks, Date.new(2026, 11, 20))

      assert_equal({ board.project => { 1 => [closed_with_open_task.id, all_tasks_closed.id], 2 => [closed_without_tasks.id],
                                        nil => [open_without_tasks.id] } }, placed(board))
      assert_equal [:completed, 1, 2, 0, Date.new(2026, 11, 4)], said(board, closed_with_open_task)
      assert_equal [:completed, 0, 0, 0, Date.new(2026, 11, 20)], said(board, closed_without_tasks)
      assert_equal [:planned, 0, 0, 0, nil], said(board, open_without_tasks)
    end
  end

  def test_what_is_chosen_for_a_status_decides_alone_and_other_statuses_are_shown_as_before
    with_backlog_board do |board|
      planned, completed, hidden, in_progress, nowhere = Array.new(5) { board.feature }
      close(board.task(parent: planned, iteration: 1), Date.new(2026, 11, 17))
      board.task(parent: completed, iteration: 1)
      close(board.task(parent: hidden, iteration: 1), Date.new(2026, 11, 4))
      close(board.task(parent: in_progress, iteration: 1), Date.new(2026, 11, 4))
      board.task(parent: in_progress, iteration: 2)
      close(board.task(parent: nowhere), Date.new(2026, 11, 4))
      [planned, nowhere].each { |feature| set_status(feature, 'Assigned') }
      set_status(completed, 'Resolved', on: Date.new(2026, 11, 20)) # closed once and opened again
      set_status(hidden, 'Closed')
      set_status(in_progress, 'Feedback')

      with_states(board, { 'Assigned' => 'planned', 'Resolved' => 'completed', 'Closed' => 'hidden' }) do
        # All tasks closed, but its status says planned: where the last of them was planned.
        assert_equal [:planned, 1, 1, 0, board.version(1).name], said(board, planned)
        assert_equal [:planned, 1, 1, 1, nil], said(board, nowhere)
        # Its status says completed, but neither a task nor the feature is closed: nobody knows when it was done.
        assert_equal [:completed, 0, 1, 0, nil], said(board, completed)
        assert_equal [:planned, 1, 2, 0, board.version(2).name], said(board, in_progress)
        assert_equal({ board.project => { nil => [completed.id, nowhere.id], 1 => [planned.id], 2 => [in_progress.id] } }, placed(board))
        assert_equal [hidden], summary(board).left_out
      end
      assert_empty summary(board).left_out
    end
  end

  def test_a_feature_without_a_place_in_the_iterations_is_shown_outside_them
    with_backlog_board do |board|
      late, unplanned, after, before = Array.new(4) { board.feature }
      close(board.task(parent: late, iteration: 2), Date.new(2026, 12, 15))
      board.task(parent: unplanned)
      board.task(parent: after, iteration: 1)
      plan_in(board, board.task(parent: after), "#{PiBoardBacklogBoard::OTHER_PI}-I1", Date.new(2027, 1, 15))
      plan_in(board, board.task(parent: before), '2026-PI3-I1', Date.new(2026, 10, 16))

      assert summary(board).outside?
      assert_equal({ board.project => { nil => [late.id, unplanned.id, after.id, before.id] } }, placed(board))
      assert_equal [:completed, 1, 1, 0, Date.new(2026, 12, 15)], said(board, late)
      assert_equal [:planned, 0, 1, 1, nil], said(board, unplanned)
      assert_equal [:planned, 0, 2, 0, "#{PiBoardBacklogBoard::OTHER_PI}-I1"], said(board, after)
      assert_equal [:planned, 0, 1, 0, '2026-PI3-I1'], said(board, before)
    end
  end

  def test_an_iteration_without_dates_has_no_column_and_counts_as_the_last
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, iteration: 2)
      plan_in(board, board.task(parent: feature), "#{PiBoardBacklogBoard::PI}-I3", nil)

      assert_equal 2, summary(board).columns.size
      assert_equal({ board.project => { nil => [feature.id] } }, placed(board))
      assert_equal "#{PiBoardBacklogBoard::PI}-I3", said(board, feature).last
    end
  end

  # An open task may have been closed before; the day of that closing is still in Redmine.
  def test_a_reopened_task_does_not_say_when_a_feature_was_completed
    with_backlog_board do |board|
      feature = board.feature
      close(board.task(parent: feature, iteration: 1), Date.new(2026, 11, 4))
      reopened = board.task(parent: feature, iteration: 1)
      set_status(reopened, 'New', on: Date.new(2026, 11, 20))
      set_status(feature, 'Closed')

      assert_equal [:completed, 1, 2, 0, Date.new(2026, 11, 4)], said(board, feature)
    end
  end

  # The first iteration ends on a Friday, the second starts on the Monday after it.
  def test_a_weekend_between_two_iterations_counts_for_the_one_that_ended
    with_backlog_board do |board|
      start = VersionCustomField.create!(name: 'Start', field_format: 'date')
      type = VersionCustomField.create!(name: 'Type', field_format: 'list', possible_values: ['Release'])
      Version.find(board.version(2).id).update!(custom_field_values: { start.id.to_s => '2026-11-16' })
      Version.create!(project: board.project, name: 'R1', status: 'open', effective_date: Date.new(2026, 11, 15), custom_field_values: { type.id.to_s => 'Release' })
      feature = board.feature
      close(board.task(parent: feature), Date.new(2026, 11, 15))
      values = { 'iteration_start_field_id' => start.id.to_s, 'release_type_field_id' => type.id.to_s, 'release_types' => ['Release'] }

      with_board_settings(board, values) do
        assert_equal({ board.project => { 1 => [feature.id] } }, placed(board))
        # The release stands at the end of the iteration, not beyond it.
        assert_equal [100], summary(board).markers(board.pi.iterations.first).map(&:offset)
      end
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

      assert_equal({ board.project => { 1 => [own.id] }, product => { 2 => [other.id] } },
                   placed(board))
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

  def queries(&)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
    count
  end

  def test_the_number_of_queries_does_not_grow_with_the_features
    with_backlog_board do |board|
      add = -> { board.feature.tap { |feature| 2.times { |n| board.task(parent: feature, iteration: n + 1) } } }
      add.call
      summary(board).rows # what Redmine keeps for all requests is read now
      one = queries { summary(board).rows }
      3.times { add.call }

      assert_equal one, queries { summary(board).rows }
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
        marker = -> { summary(board).markers(board.pi.iterations[1]).sole }

        assert_equal 'R1', marker.call.milestone.name
        assert_in_delta 46.4, marker.call.offset, 0.1   # day 7 of 14, at its middle
        # Only a closed version is achieved, not a locked one.
        achieved = %w[open locked closed].map do |status|
          release.update!(status: status)
          marker.call.achieved?
        end
        assert_equal [false, false, true], achieved
      end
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
