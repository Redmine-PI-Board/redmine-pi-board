# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../load/pi_board_load_test_seed'

# The seed of the load test builds a board the plugin shows like any
# other, through Redmine and the board's own settings.
class PiBoardLoadTestSeedTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  SMALL = PiBoardLoadTestSeed::Size.new(key: 'small', iterations: 2, cards: ->(person) { person < 2 ? 3 : 0 }, to_break_down: 4)

  def test_the_seeded_board_has_the_cards_of_its_size
    with_backlog_board do
      project = PiBoardLoadTestSeed.new(password: 'load-test-1003', log: StringIO.new).seed(SMALL)
      context = PiBoardContext.new(project)
      pi = context.pi(PiBoardLoadTestSeed::PI)
      grid = PiBoardGrid.new(context, pi, PiBoardScope.new(project))

      assert_equal 2, pi.iterations.size
      assert_equal 12, grid.all_cards.size                     # 2 people x 2 iterations x 3 cards
      assert grid.all_cards.all?(&:parent_id)
      assert_equal 25, project.members.count
      assert_equal %w[Load\ A Load\ B Load\ C Load\ D], (PiBoardSettings.current.team_field.possible_values & PiBoardLoadTestSeed::TEAMS.keys)
    end
  end

  # Whatever the day, the load test measures the board as people plan the next PI while this one runs.
  def test_the_seeded_pi_is_about_to_start_and_the_one_before_it_runs
    with_backlog_board do
      project = PiBoardLoadTestSeed.new(password: 'load-test-1003', log: StringIO.new).seed(SMALL)
      context = PiBoardContext.new(project)
      planned = context.pi(PiBoardLoadTestSeed::PI)
      running = context.pi_before(planned)

      assert_operator planned.start_date, :>, Date.current + 14
      assert_equal [PiBoardLoadTestSeed::RUNNING_PI, context.current_pi], [running.name, running]
      assert_equal 10, PiBoardGrid.new(context, running, PiBoardScope.new(project)).all_cards.size # 2 people x 5 iterations
      assert_equal 4, project.issues.where('subject LIKE ?', 'To break down%').count
      assert project.issues.exists?(is_private: true)
    end
  end

  def test_the_two_sizes_are_760_cards_in_5_iterations_and_2250_cards_in_6
    cards = PiBoardLoadTestSeed::SIZES.transform_values do |size|
      [Array.new(PiBoardLoadTestSeed::PEOPLE) { |person| size.cards.call(person) }.sum * size.iterations, size.iterations]
    end

    assert_equal({ '760' => [760, 5], '2250' => [2250, 6] }, cards)
  end

  def test_the_seeded_people_are_in_four_teams_of_10_5_3_and_4
    with_backlog_board do |board|
      field = UserCustomField.create!(name: 'Team of a person', field_format: 'list', possible_values: %w[Alpha])
      with_settings(plugin_redmine_pi_board: board.settings.merge('person_team_field_id' => field.id.to_s)) do
        PiBoardLoadTestSeed.new(password: 'load-test-1003', log: StringIO.new).seed(SMALL)
      end
      teams = User.where(login: PiBoardLoadTestSeed.logins).map { |user| user.custom_field_value(field) }.tally

      assert_equal({ 'Load A' => 10, 'Load B' => 5, 'Load C' => 3, 'Load D' => 4, '' => 3 }, teams)
    end
  end

  # The seed's role gets the workflow of the trackers it works (copied from the role with the most
  # transitions), so plugins that assign only to roles with a workflow (Additionals) accept its people.
  def test_the_seed_role_has_the_workflow_of_the_task_tracker
    with_backlog_board do
      PiBoardLoadTestSeed.new(password: 'load-test-1003', log: StringIO.new).seed(SMALL)
      role = Role.find_by!(name: PiBoardLoadTestSeed::ROLE_NAME)
      tracker_id = PiBoardSettings.current.task_tracker_ids.first

      source_id = WorkflowTransition.where(tracker_id: tracker_id).where.not(role_id: role.id).group(:role_id).count.max_by(&:last).first
      assert_equal WorkflowTransition.where(tracker_id: tracker_id, role_id: source_id).count,
                   WorkflowTransition.where(tracker_id: tracker_id, role_id: role.id).count
    end
  end

  def test_seeding_again_replaces_the_board_and_remove_takes_everything_away
    with_backlog_board do
      seed = PiBoardLoadTestSeed.new(password: 'load-test-1003', log: StringIO.new)
      seed.seed(SMALL)
      project = seed.seed(SMALL)

      assert_equal 1, Project.where(identifier: project.identifier).count
      assert_equal 12, project.issues.where('subject LIKE ?', "% #{PiBoardLoadTestSeed::PI}-I%").count

      seed.remove
      assert_empty User.where(login: PiBoardLoadTestSeed.logins)
      assert_not Role.exists?(name: PiBoardLoadTestSeed::ROLE_NAME)
      assert_empty PiBoardSettings.current.team_field.possible_values & PiBoardLoadTestSeed::TEAMS.keys
    end
  end
end
