# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_state_support'

# People with the same rights share the state of a board (PiBoardStateKey). Whoever they are, everyone gets
# exactly the board a build of their own would show: people with random roles in the board's project, in one
# with absences and in one with predecessors of the cards, and private issues among all of them.
class BoardStateSharingTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport
  include PiBoardDataSupport
  include PiBoardStateSupport

  # More seeds for a longer search: PI_BOARD_SHARING_SEEDS=1..50.
  SEEDS = ENV['PI_BOARD_SHARING_SEEDS'].then { |range| range ? Range.new(*range.split('..').map(&:to_i)).to_a : [1, 2] }
  PERMISSIONS = [:edit_program_board, :edit_issues, :edit_own_issues, :add_issues, :manage_issue_relations].freeze

  def setup
    setup_state_cache
  end

  def teardown
    teardown_state_cache
  end

  SEEDS.each do |seed|
    define_method(:"test_everyone_gets_their_own_board_seed_#{seed}") do
      with_random_board(Random.new(seed)) do |board, people|
        [{}, { lanes: 'people' }].each do |params|
          shared = people.index_with { |user| board_of(user, board, params) }
          people.each { |user| assert_equal own_build(user, board, params), shared[user], "#{user.login} with #{params}" }
        end
      end
    end
  end

  private

  def board_of(user, board, params)
    @request.session[:user_id] = user.id
    assemble_board(refresh(board, nil, params)['parts'])
  end

  def own_build(user, board, params)
    PiBoardCache.stubs(:enabled?).returns(false)
    board_of(user, board, params)
  ensure
    PiBoardCache.stubs(:enabled?).returns(true)
  end

  def with_random_board(random)
    with_backlog_board do |board|
      team_field = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Alpha Beta])
      absences = Project.generate!(trackers: [Tracker.find(3)])
      elsewhere = Project.generate!(trackers: [Tracker.find(1)])
      people = random_people([board.project, absences, elsewhere], team_field, random)
      settings = board.settings.merge('tracker_roles' => board.settings['tracker_roles'].merge('3' => 'absence'),
                                      'absence_project_id' => absences.id.to_s, 'person_team_field_id' => team_field.id.to_s)
      with_settings(plugin_redmine_pi_board: settings, cross_project_issue_relations: '1') do
        random_plan(board, people, absences, elsewhere, random)
        yield board, people
      end
    end
  end

  # Twelve people with a few random roles, so that some of them have the same rights: all in the first
  # project, about half of them in each of the others.
  def random_people(projects, team_field, random)
    roles = Array.new(3) { random_role(random) }
    Array.new(12) do
      User.generate!(custom_field_values: { team_field.id.to_s => %w[Alpha Beta].sample(random: random) }).tap do |user|
        projects.each_with_index { |project, i| User.add_to_project(user, project, roles.sample(random: random)) if i.zero? || random.rand(2).zero? }
      end
    end
  end

  def random_role(random)
    role = Role.generate!(permissions: [:view_issues, :view_program_board] + PERMISSIONS.select { random.rand(2).zero? },
                          issues_visibility: %w[all default default own].sample(random: random))
    role.copy_workflow_rules(Role.find(1))
    [:view_issues, :edit_issues].each { |permission| role.set_permission_trackers(permission, [1, 2]) if random.rand(4).zero? }
    role.tap(&:save!)
  end

  def random_plan(board, people, absence_project, elsewhere, random)
    feature = board.feature(subject: 'Feature')
    tasks = Array.new(12) do |n|
      board.task(subject: "Task #{n}", iteration: [1, 2, nil].sample(random: random), assignee: (people + [nil]).sample(random: random),
                 parent: [feature, nil].sample(random: random))
    end
    absences = (people & absence_project.assignable_users(Tracker.find(3))).sample(4, random: random).map { |user| absence(absence_project, user) }
    partners = Array.new(3) { |n| Issue.generate!(project: elsewhere, tracker: Tracker.find(1), subject: "Partner #{n}") }
    partners.each { |partner| IssueRelation.create!(issue_from: partner, issue_to: tasks.sample(random: random), relation_type: 'precedes') }
    { tasks => 10, absences + partners => 3 }.each do |issues, one_in|
      issues.each { |issue| issue.update_columns(author_id: people.sample(random: random).id, is_private: random.rand(one_in).zero?) }
    end
  end

  def absence(project, user)
    Issue.generate!(project: project, tracker: Tracker.find(3), subject: "Absence of #{user.login}", assigned_to: user,
                    start_date: Date.new(2026, 11, 4), due_date: Date.new(2026, 11, 6))
  end
end
