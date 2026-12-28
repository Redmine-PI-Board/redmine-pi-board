# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_lane_stubs'
require_relative '../support/pi_board_state_support'

# Whatever changes, the board a browser shows after merging the
# changed parts is exactly the board a full build shows. Random sequences of
# every kind of change, in both views, each step compared with a full build.
class BoardStateEquivalenceTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport
  include PiBoardDataSupport
  include PiBoardLaneStubs
  include PiBoardStateSupport

  STEPS = Integer(ENV.fetch('PI_BOARD_EQUIVALENCE_STEPS', 40))
  # More seeds for a longer search: PI_BOARD_EQUIVALENCE_SEEDS=1..50.
  SEEDS = ENV['PI_BOARD_EQUIVALENCE_SEEDS'].then { |range| range ? Range.new(*range.split('..').map(&:to_i)).to_a : [1, 2] }

  def setup
    @request.session[:user_id] = 1
    setup_state_cache
  end

  def teardown
    teardown_state_cache
  end

  SEEDS.each do |seed|
    define_method(:"test_teams_view_seed_#{seed}") do
      with_backlog_board { |board| check_random_changes(board, seed: seed) }
    end

    define_method(:"test_filtered_teams_view_seed_#{seed}") do
      with_backlog_board { |board| check_random_changes(board, seed: seed, params: { hide_closed: '1', teams: ['Alpha'] }) }
    end

    define_method(:"test_people_view_seed_#{seed}") do
      with_backlog_board do |board|
        alpha, beta = board.context.teams
        @people = [board.member, board.member, board.member]
        stub_person_lanes(members: { alpha => @people.first(2), beta => [@people.last] },
                          team_of: { @people[0] => alpha, @people[1] => alpha, @people[2] => beta })
        check_random_changes(board, seed: seed, params: { lanes: 'people' })
      end
    end

    # Before the PI starts its backlog also lists the open tasks of the PI before.
    define_method(:"test_before_the_pi_starts_seed_#{seed}") do
      travel_to(Time.zone.local(2026, 10, 20)) do
        with_backlog_board { |board| check_random_changes(board, seed: seed) }
      end
    end
  end

  # With Redmine's estimated remaining time, a change of the % done changes the remaining
  # estimate of a card and the loads.
  def test_with_redmines_estimated_remaining_time
    with_backlog_board do |board|
      @done_ratio_changes = true
      settings = board.settings.merge('remaining_estimate_field_id' => PiBoardSettings::BUILTIN_REMAINING_ESTIMATE)
      with_settings(plugin_redmine_pi_board: settings) { check_random_changes(board, seed: 1) }
    end
  end

  private

  def check_random_changes(board, seed:, params: {})
    random = Random.new(seed)
    @people ||= [board.member, board.member]
    @features = [board.feature(subject: 'A', rank: 1000), board.feature(subject: 'B', rank: 2000)]
    @tasks = Array.new(8) { |n| random_task(board, random, "Task #{n}") }
    # Dependencies from the start, so partners without an assignee or an iteration are common.
    3.times { random_dependency(@tasks.sample(random: random), random) }
    # A task of the PI before that two cards precede: a finding about a dependent that is no card.
    earlier = earlier_task(board)
    @tasks.sample(2, random: random).each { |task| IssueRelation.create!(issue_from: task, issue_to: earlier, relation_type: 'precedes') }
    shown = refresh(board, nil, params)
    updates = 0
    STEPS.times do |step|
      change = random_change(board, random)
      # The change log alone tells of most changes; now and then, and after a change it does not know, the refresh
      # comes late enough to compare the board with Redmine.
      travel(change.start_with?('in bulk') || random.rand(3).zero? ? PiBoardState::CHECK_AFTER + 1.second : 1.second)
      counts = state_work { shown = merge_answer(shown, refresh(board, shown, params)) }
      updates += counts[:update]
      expected = full_data(board, params)
      differences = differences(expected, assemble_board(shown['parts']))
      assert_empty differences, "step #{step} (#{change}) differs from a full build"
    end
    assert_operator updates, :>, STEPS / 2, 'most changes were applied as updates, not rebuilds'
  end

  # A full build of the board as it is now, without the cache.
  def full_data(board, params)
    PiBoardCache.stubs(:enabled?).returns(false)
    assemble_board(refresh(board, nil, params)['parts'])
  ensure
    PiBoardCache.stubs(:enabled?).returns(true)
  end

  # Where two pieces of data differ: [[path, expected, actual], ...], a few.
  def differences(expected, actual, path = [], found = [])
    return found if found.size >= 5 || expected == actual

    if expected.is_a?(Hash) && actual.is_a?(Hash)
      (expected.keys | actual.keys).each { |key| differences(expected[key], actual[key], path + [key], found) }
    elsif expected.is_a?(Array) && actual.is_a?(Array) && expected.size == actual.size
      expected.each_index { |index| differences(expected[index], actual[index], path + [index], found) }
    else
      found << [path.join('.'), expected.to_s.first(300), actual.to_s.first(300)]
    end
    found
  end

  def random_task(board, random, subject)
    board.task(subject: subject, iteration: [1, 2, nil].sample(random: random), team: %w[Alpha Beta].sample(random: random),
               assignee: (@people + [nil]).sample(random: random), estimate: [nil, 4, 8, 16].sample(random: random),
               parent: (@features.reject { |feature| feature.reload.closed? } + [nil]).sample(random: random))
  end

  # A task planned in an iteration of the PI before the board's.
  def earlier_task(board)
    @earlier = Version.create!(project: board.project, name: '2026-PI3-I1', status: 'open', effective_date: Date.new(2026, 10, 30))
    board.task(subject: 'Earlier', team: 'Alpha').tap { |task| task.update!(fixed_version: @earlier) }
  end

  # A dependency from the task to another one, if Redmine allows it.
  def random_dependency(task, random)
    other = (@tasks - [task]).sample(random: random)
    relation = IssueRelation.new(issue_from: task, issue_to: other, relation_type: 'precedes')
    relation.save ? "dependency ##{task.id} -> ##{other.id}" : 'no dependency'
  end

  # One random change through Redmine, as on the board or in the issue form.
  def random_change(board, random)
    @tasks << random_task(board, random, 'Again') if @tasks.empty?
    task = @tasks.sample(random: random).reload
    if @done_ratio_changes && random.rand(3).zero?
      return task.update!(done_ratio: [0, 30, 80].sample(random: random)) && "% done of ##{task.id}"
    end

    case random.rand(15)
    when 0 then task.update!(fixed_version: [board.version(1), board.version(2), @earlier, nil].sample(random: random)) && "iteration of ##{task.id}"
    when 1 then task.update!(assigned_to: (@people + [nil]).sample(random: random)) && "assignee of ##{task.id}"
    when 2 then task.update!(estimated_hours: [nil, 4, 8, 16].sample(random: random)) && "estimate of ##{task.id}"
    when 3 then task.update!(parent_issue_id: (@features.reject { |feature| feature.reload.closed? } + [nil]).sample(random: random)&.id) && "feature of ##{task.id}"
    when 4 then task.update!(status: IssueStatus.where(is_closed: random.rand(2).zero?).first) && "status of ##{task.id}"
    when 5 then task.update!(subject: "Renamed #{random.rand(100)}") && "subject of ##{task.id}"
    when 6 then random_dependency(task, random)
    when 7
      relation = IssueRelation.where(issue_from_id: @tasks.map(&:id)).sample(random: random)
      relation ? relation.destroy && "removed dependency #{relation.id}" : 'no dependency to remove'
    when 8 then @tasks << random_task(board, random, "New #{random.rand(100)}") && 'new task'
    when 9 then board.set_team(task, ['Alpha', 'Beta', nil].sample(random: random)) && "team of ##{task.id}"
    when 10 then board.set_rank(task, [nil, 1, 2, 3].sample(random: random)) && "rank of ##{task.id}"
    when 11, 12 then random_feature_change(board, random)
    when 13 then change_without_callbacks(task, random)
    else
      @tasks.delete(task).destroy && "deleted ##{task.id}"
    end
  end

  # One random change of a PI-Feature.
  def random_feature_change(board, random)
    feature = @features.sample(random: random).reload
    case random.rand(4)
    when 0 then feature.update!(subject: "Feature #{random.rand(100)}") && "subject of feature ##{feature.id}"
    when 1 then board.set_rank(feature, [nil, 500, 1500, 2500].sample(random: random)) && "rank of feature ##{feature.id}"
    when 2 then board.set_pi(feature, [PiBoardBacklogBoard::PI, PiBoardBacklogBoard::OTHER_PI, nil].sample(random: random)) && "PI of feature ##{feature.id}"
    else feature.update!(status: IssueStatus.where(is_closed: random.rand(2).zero?).first) && "status of feature ##{feature.id}"
    end
  end

  # As Redmine changes issues in bulk: without callbacks, so without an entry in the change log. The
  # assignee of someone who leaves goes even without a new lock version.
  def change_without_callbacks(task, random)
    if random.rand(2).zero?
      Issue.where(id: task.id).update_all(assigned_to_id: @people.sample(random: random).id)
    else
      Issue.where(id: task.id).update_all(subject: 'In bulk', estimated_hours: 12, lock_version: task.lock_version + 1)
    end
    "in bulk ##{task.id}"
  end
end
