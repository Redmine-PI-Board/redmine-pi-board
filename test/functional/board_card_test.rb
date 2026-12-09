# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../support/pi_board_data_support'

class BoardCardTest < Redmine::ControllerTest
  include PiBoardDataSupport
  tests ProgramBoardsController

  def setup
    @project = Project.find(1)            # fixture "eCookbook"
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board)
    @request.session[:user_id] = 2        # jsmith, Manager in project 1
    @team = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red],
                                     is_for_all: true, trackers: [Tracker.find(1)])
    @remaining = IssueCustomField.create!(name: 'Remaining estimate', field_format: 'float',
                                          is_for_all: true, trackers: [Tracker.find(1)])
    pi_field = IssueCustomField.create!(name: 'PI', field_format: 'string', is_for_all: true,
                                        trackers: [Tracker.find(2)])
    @iteration = Version.create!(project: @project, name: '2026-PI4-I1', effective_date: '2026-10-18')
    @settings = { 'tracker_roles' => { '1' => 'task', '2' => 'feature' }, 'team_field_id' => @team.id.to_s,
                  'pi_field_id' => pi_field.id.to_s, 'remaining_estimate_field_id' => @remaining.id.to_s }
  end

  # The data of a task's card on the board.
  def card_of(task)
    with_settings(plugin_redmine_pi_board: @settings) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }
    end
    card_data(task)
  end

  def task(remaining: nil, **attrs)
    Issue.generate!(project: @project, tracker_id: 1, fixed_version: @iteration,
                    custom_field_values: { @team.id => 'Red', @remaining.id => remaining }, **attrs)
  end

  def test_card_shows_number_subject_estimate_assignee_and_status
    t = task(subject: 'Bake the bread', estimated_hours: 8, assigned_to: User.find(3))
    card = card_of(t)
    assert_equal t.id, card['id']
    assert_equal "/issues/#{t.id}", card_url('issue', t)
    assert_equal 'Bake the bread', card['subject']
    assert_equal '1 d', card['estimate']
    assert_equal 'Dave Lopper', card['assignee']
    assert_equal t.status.name, card['status']
  end

  def test_card_without_estimate_or_assignee
    card = card_of(task)
    assert_equal 'no estimate', card['estimate']
    assert_equal 'Unassigned', card['assignee']
  end

  def test_unfinished_task_shows_remaining_and_original_estimate
    assert_equal '0.75 / 1 d', card_of(task(estimated_hours: 8, remaining: '6'))['estimate']
  end

  def test_unfinished_task_shows_redmines_estimated_remaining_time
    @settings['remaining_estimate_field_id'] = 'estimated_remaining_hours'
    assert_equal '0.25 / 1 d', card_of(task(estimated_hours: 8, done_ratio: 75))['estimate']
  end

  def test_estimates_follow_the_hours_per_day_setting
    @settings['hours_per_day'] = '1'
    assert_equal '1 / 2.5 d', card_of(task(estimated_hours: 2.5, remaining: '1'))['estimate']
  end

  def test_closed_task_is_done_and_shows_no_remaining_estimate
    card = card_of(task(estimated_hours: 8, remaining: '6', status: IssueStatus.where(is_closed: true).first))
    assert card['closed']
    assert_equal 'Done', board_data['texts']['done']
    assert_equal '1 d', card['estimate']
  end

  def test_open_task_is_not_done
    assert_not card_of(task)['closed']
  end

  def test_dependency_conflict_is_flagged_on_both_cards
    later = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01')
    predecessor = task(fixed_version: later)
    dependent = task
    fine = task
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')
    IssueRelation.create!(issue_from: fine, issue_to: predecessor, relation_type: 'precedes')

    assert_equal ["Depends on ##{predecessor.id}, which is planned in 2026-PI4-I2: not in an earlier iteration than this task."],
                 card_of(dependent)['warnings']
    assert_equal ["##{dependent.id} depends on this task but is planned in 2026-PI4-I1: not in a later iteration."],
                 card_data(predecessor)['warnings']
    assert_empty card_data(fine)['warnings']
  end

  # Both cards of a red dependency get the warning also when the forecast flags it:
  # the dependent task by its forecast finding, the predecessor by the dependency.

  def test_red_dependency_flagged_by_the_forecast_is_a_warning_on_both_cards
    later = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01')
    predecessor = task
    dependent = task(fixed_version: later)
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')
    early = PiBoardForecast::EarlyStart.new(task: dependent, start_date: Date.new(2026, 10, 12), predecessor: predecessor,
                                            predecessor_end: Date.new(2026, 10, 14))
    PiBoardForecast.any_instance.stubs(:findings).returns([early])

    with_settings date_format: '%Y-%m-%d' do
      assert_equal ["Forecast to start on 2026-10-12, before ##{predecessor.id}, which it depends on, is forecast to be done (2026-10-14)."],
                   card_of(dependent)['warnings']
      assert_equal ["##{dependent.id} depends on this task and is forecast to start on 2026-10-12, before this task is forecast to be done (2026-10-14)."],
                   card_data(predecessor)['warnings']
    end
  end

  def test_dependency_in_the_wrong_order_and_flagged_by_the_forecast_names_the_order_on_the_predecessor
    later = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01')
    predecessor = task(fixed_version: later)
    dependent = task
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')
    early = PiBoardForecast::EarlyStart.new(task: dependent, start_date: Date.new(2026, 10, 5), predecessor: predecessor,
                                            predecessor_end: Date.new(2026, 10, 23))
    PiBoardForecast.any_instance.stubs(:findings).returns([early])

    assert_equal ["##{dependent.id} depends on this task but is planned in 2026-PI4-I1: not in a later iteration."],
                 card_of(predecessor)['warnings']
    assert_match(/\AForecast to start on/, card_data(dependent)['warnings'].sole)
  end

  # A dependency within one iteration is orange: a caution, no red warning.

  def test_dependency_within_one_iteration_is_a_caution_on_both_cards
    predecessor = task
    dependent = task
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')

    card = card_of(dependent)
    assert_equal ["Depends on ##{predecessor.id} in the same iteration: it has to be done first."], card['cautions']
    assert_empty card['warnings']
    assert_equal ["##{dependent.id} depends on this task and is planned in the same iteration."], card_data(predecessor)['cautions']
    assert_empty card_data(predecessor)['warnings']
  end

  # One person who works both tasks in order within the iteration needs no caution.
  def test_dependency_of_one_person_in_order_within_the_iteration_shows_nothing
    @settings['pi_start_dates'] = { '2026-PI4' => '2026-10-05' }
    predecessor = task(estimated_hours: 8, assigned_to: User.find(3))
    dependent = task(estimated_hours: 8, assigned_to: User.find(3))
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')

    card = card_of(dependent)
    assert_empty card['cautions']
    assert_empty card['warnings']
    assert_empty card_data(predecessor)['cautions']
    assert_empty card_data(predecessor)['warnings']
  end

  def test_task_that_may_overlap_is_marked
    overlap = IssueCustomField.create!(name: 'May overlap', field_format: 'bool', is_for_all: true,
                                       trackers: [Tracker.find(1)])
    @settings['overlap_field_id'] = overlap.id.to_s
    marked = task(custom_field_values: { @team.id => 'Red', overlap.id => '1' })
    plain = task

    assert card_of(marked)['overlap']
    assert_equal 'May run on into the next iteration', board_data['texts']['may_overlap']
    assert_not card_data(plain)['overlap']
  end

  def test_card_offers_its_forecast_and_flags_forecast_findings
    @settings['pi_start_dates'] = { '2026-PI4' => '2026-10-05' }
    first = task(estimated_hours: 80, assigned_to: User.find(2))       # ten working days: to 16 October
    late = task(estimated_hours: 16, assigned_to: User.find(2))        # 19 and 20 October, after the iteration
    unassigned = task(estimated_hours: 8)

    with_settings date_format: '%Y-%m-%d' do
      assert_equal '2026-10-05 – 2026-10-16', card_of(first)['forecast']
      assert_empty card_data(first)['warnings']
      assert_equal '2026-10-19 – 2026-10-20', card_data(late)['forecast']
      assert_equal ['Forecast to end on 2026-10-20, after 2026-PI4-I1 ends (2026-10-18).'], card_data(late)['warnings']
      assert_nil card_data(unassigned)['forecast']
    end
  end

  def test_card_carries_the_initials_of_its_assignee
    assert_equal 'DL', card_of(task(assigned_to: User.find(3)))['assignee_initials']
  end

  def test_card_without_assignee_shows_the_first_letter_of_unassigned
    assert_equal 'U', card_of(task)['assignee_initials']
  end

  def test_card_shows_its_priority_only_when_it_differs_from_the_default
    high = task(priority: IssuePriority.find_by!(name: 'High'))
    normal = task(priority: IssuePriority.find_by!(name: 'Normal'))

    assert_equal 'High', card_of(high)['priority']
    assert_nil card_data(normal)['priority']
  end
end
