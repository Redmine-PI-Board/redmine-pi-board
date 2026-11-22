# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# PB-210: the summary board of done PI-Features by product (project) and iteration.
class PiBoardSummaryTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def summary(board) = PiBoardSummary.new(board.context, board.pi, board.scope)

  # Closes a task on a day; Redmine records when an issue was closed in closed_on.
  def close(task, on)
    task.update_columns(status_id: IssueStatus.where(is_closed: true).first.id, closed_on: on.to_time.change(hour: 12))
  end

  def placed(board)
    summary(board).rows.to_h { |row| [row.project, row.features.transform_values { |features| features.map(&:id) }] }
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
end
