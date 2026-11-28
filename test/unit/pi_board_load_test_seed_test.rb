# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../load/pi_board_load_test_seed'

# The seed of the load test builds a board the plugin shows like any
# other, through Redmine and the board's own settings.
class PiBoardLoadTestSeedTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  SMALL = PiBoardLoadTestSeed::Size.new(key: 'small', pi: '2031-PI1', start: Date.new(2031, 1, 6), iterations: 2,
                                        cards: ->(person) { person < 2 ? 3 : 0 })

  def test_the_seeded_board_has_the_cards_of_its_size
    with_backlog_board do
      project = PiBoardLoadTestSeed.new(password: 'load-test-1003', log: StringIO.new).seed(SMALL)
      context = PiBoardContext.new(project)
      pi = context.pi(SMALL.pi)
      grid = PiBoardGrid.new(context, pi, PiBoardScope.new(project))

      assert_equal 2, pi.iterations.size
      assert_equal Date.new(2031, 1, 6), pi.iterations.first.start_date
      assert_equal 12, grid.all_cards.size                     # 2 people x 2 iterations x 3 cards
      assert grid.all_cards.all?(&:parent_id)
      assert_equal 25, project.members.count
      assert_equal %w[Load\ A Load\ B Load\ C Load\ D], (PiBoardSettings.current.team_field.possible_values & PiBoardLoadTestSeed::TEAMS.keys)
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
      assert_equal 12, Issue.where(project: project).joins(:tracker).where(tracker_id: PiBoardSettings.current.task_tracker_ids).count

      seed.remove
      assert_empty User.where(login: PiBoardLoadTestSeed.logins)
      assert_not Role.exists?(name: PiBoardLoadTestSeed::ROLE_NAME)
      assert_empty PiBoardSettings.current.team_field.possible_values & PiBoardLoadTestSeed::TEAMS.keys
    end
  end
end
