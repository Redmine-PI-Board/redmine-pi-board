# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# The milestones come from the versions' release type field.
class PiBoardMilestonesTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  TYPES = ['Feature release', 'Bugfix release', 'Product Increment'].freeze

  def type_field
    @type_field ||= VersionCustomField.create!(name: 'Type', field_format: 'list', possible_values: TYPES)
  end

  def release(board, name, type, date)
    version = Version.new(project: board.project, name: name, status: 'open', effective_date: date)
    version.custom_field_values = { type_field.id.to_s => type } if type
    version.save!
    version
  end

  def with_types(board, types = ['Feature release', 'Bugfix release'], &)
    values = board.settings.merge('release_type_field_id' => type_field.id.to_s, 'release_types' => types)
    with_settings(plugin_redmine_pi_board: values, &)
  end

  def milestones(board) = PiBoardMilestones.new(board.context, board.pi)
  def day(board, number) = board.pi.iterations[number - 1].end_date

  def test_without_the_setting_there_are_no_milestones
    with_backlog_board do |board|
      release(board, 'Release 1', 'Feature release', day(board, 1))

      assert_empty milestones(board).all
    end
  end

  def test_a_release_stands_in_the_iteration_of_its_date
    with_backlog_board do |board|
      release(board, 'Release 1', 'Feature release', day(board, 2))

      with_types(board) do
        found = milestones(board).all

        assert_equal ['Release 1'], found.map(&:name)
        assert_equal board.pi.iterations[1].id, found.first.iteration.id
        assert_equal [], milestones(board).in_iteration(board.pi.iterations[0])
      end
    end
  end

  # A list field may hold several values: one release type among them is enough.
  def test_a_version_with_several_types_is_a_milestone_if_one_of_them_is_a_release_type
    with_backlog_board do |board|
      type_field.update!(multiple: true)
      release(board, 'Release 1', ['Product Increment', 'Feature release'], day(board, 1))
      release(board, 'Increment', ['Product Increment'], day(board, 1))

      with_types(board) { assert_equal ['Release 1'], milestones(board).all.map(&:name) }
    end
  end

  def queries(&)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
    count
  end

  # The board builds the milestones on every request.
  def test_the_release_types_are_read_without_a_query_per_version
    with_backlog_board do |board|
      with_types(board) do
        release(board, 'Release 1', 'Feature release', day(board, 1))
        one_release = queries { milestones(board).all }
        release(board, 'Release 2', 'Bugfix release', day(board, 2))
        release(board, 'Release 3', 'Feature release', day(board, 2))

        assert_equal one_release, queries { milestones(board).all }
      end
    end
  end

  def test_only_the_chosen_types_are_milestones
    with_backlog_board do |board|
      release(board, 'Release 1', 'Feature release', day(board, 1))
      release(board, 'Increment', 'Product Increment', day(board, 1))
      release(board, 'Plain', nil, day(board, 1))

      with_types(board) { assert_equal ['Release 1'], milestones(board).all.map(&:name) }
    end
  end

  def test_a_version_without_a_due_date_is_no_milestone
    with_backlog_board do |board|
      release(board, 'Undated', 'Feature release', nil)

      with_types(board) { assert_empty milestones(board).all }
    end
  end

  def test_a_date_outside_the_pi_has_no_milestone
    with_backlog_board do |board|
      release(board, 'Late', 'Feature release', Date.new(2030, 1, 1))

      with_types(board) { assert_empty milestones(board).all }
    end
  end

  def test_a_release_on_a_weekend_between_two_iterations_stands_in_the_one_that_ended
    with_backlog_board do |board|
      start = VersionCustomField.create!(name: 'Start', field_format: 'date')
      Version.find(board.version(2).id).update!(custom_field_values: { start.id.to_s => '2026-11-16' })
      release(board, 'Saturday', 'Feature release', Date.new(2026, 11, 14))
      values = { 'iteration_start_field_id' => start.id.to_s, 'release_type_field_id' => type_field.id.to_s, 'release_types' => ['Feature release'] }

      with_board_settings(board, values) do
        assert_equal [['Saturday', 1]], milestones(board).all.map { |milestone| [milestone.name, milestone.iteration.number] }
      end
    end
  end

  def test_the_milestones_are_ordered_by_date
    with_backlog_board do |board|
      release(board, 'Second', 'Feature release', day(board, 2))
      release(board, 'First', 'Bugfix release', day(board, 1))

      with_types(board) { assert_equal %w[First Second], milestones(board).all.map(&:name) }
    end
  end

  def test_a_field_without_chosen_values_shows_nothing
    with_backlog_board do |board|
      release(board, 'Release 1', 'Feature release', day(board, 1))

      with_types(board, []) { assert_empty milestones(board).all }
    end
  end

  def test_values_that_the_field_does_not_have_are_ignored
    with_backlog_board do |board|
      with_types(board, ['Nonsense']) { assert_empty board.context.settings.release_types }
    end
  end

  def test_the_stamp_changes_with_a_milestone
    with_backlog_board do |board|
      version = release(board, 'Release 1', 'Feature release', day(board, 1))

      with_types(board) do
        before = milestones(board).stamp
        version.update!(effective_date: day(board, 2))
        version.update_columns(updated_on: 1.hour.from_now)

        assert_not_equal before, milestones(board).stamp
      end
    end
  end

  # Review fix: like the iterations, a release may be a version shared from a parent project.
  def test_a_release_shared_from_a_parent_project_is_a_milestone
    with_backlog_board do |board|
      parent = Project.generate!
      board.project.set_parent!(parent)
      version = Version.new(project: parent, name: 'Train release', status: 'open', sharing: 'descendants',
                            effective_date: day(board, 1))
      version.custom_field_values = { type_field.id.to_s => 'Feature release' }
      version.save!

      with_types(board) do
        # A fresh project, as in a request: the board's own object has its shared versions memoized.
        context = PiBoardContext.new(Project.find(board.project.id))
        assert_equal ['Train release'], PiBoardMilestones.new(context, board.pi).all.map(&:name)
      end
    end
  end
end
