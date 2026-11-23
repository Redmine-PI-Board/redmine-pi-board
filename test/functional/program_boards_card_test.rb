require_relative '../test_helper'

class ProgramBoardsCardTest < Redmine::ControllerTest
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

  def card_of(task)
    with_settings(plugin_redmine_pi_board: @settings) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }
    end
    ".pi-card[data-issue-id='#{task.id}']"
  end

  def task(remaining: nil, **attrs)
    Issue.generate!(project: @project, tracker_id: 1, fixed_version: @iteration,
                    custom_field_values: { @team.id => 'Red', @remaining.id => remaining }, **attrs)
  end

  def test_card_shows_number_subject_estimate_assignee_and_status
    t = task(subject: 'Bake the bread', estimated_hours: 8, assigned_to: User.find(3))
    card = card_of(t)
    assert_select "#{card} a.pi-card__id[href='/issues/#{t.id}']", text: "##{t.id}"
    assert_select "#{card}[title='Bake the bread'] .pi-card__subject", text: 'Bake the bread'
    assert_select "#{card} .pi-card__estimate", text: '1 d'
    assert_select "#{card} .pi-card__assignee", text: 'Dave Lopper'
    assert_select "#{card} .pi-card__status", text: t.status.name
  end

  def test_card_without_estimate_or_assignee
    card = card_of(task)
    assert_select "#{card} .pi-card__estimate", text: 'no estimate'
    assert_select "#{card} .pi-card__assignee", text: 'Unassigned'
  end

  def test_unfinished_task_shows_remaining_and_original_estimate
    assert_select "#{card_of(task(estimated_hours: 8, remaining: '6'))} .pi-card__estimate", text: '0.75 / 1 d'
  end

  def test_estimates_follow_the_hours_per_day_setting
    @settings['hours_per_day'] = '1'
    assert_select "#{card_of(task(estimated_hours: 2.5, remaining: '1'))} .pi-card__estimate", text: '1 / 2.5 d'
  end

  def test_closed_task_is_muted_with_a_done_symbol_and_no_remaining_estimate
    card = card_of(task(estimated_hours: 8, remaining: '6', status: IssueStatus.where(is_closed: true).first))
    assert_select "#{card}.pi-card--closed .pi-card__icon--done[aria-label='Done']"
    assert_select "#{card} .pi-card__estimate", text: '1 d'
  end

  def test_dependency_conflict_is_flagged_on_both_cards
    later = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01')
    predecessor = task(fixed_version: later)
    dependent = task
    fine = task
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')
    IssueRelation.create!(issue_from: fine, issue_to: predecessor, relation_type: 'precedes')

    assert_select "#{card_of(dependent)}.pi-card--warning .pi-card__icon--warning[title=?]",
                  "Depends on ##{predecessor.id}, which is planned in 2026-PI4-I2: not in an earlier iteration than this task."
    assert_select ".pi-card[data-issue-id='#{predecessor.id}'] .pi-card__icon--warning[title=?]",
                  "##{dependent.id} depends on this task but is planned in 2026-PI4-I1: not in a later iteration."
    assert_select ".pi-card[data-issue-id='#{fine.id}']:not(.pi-card--warning) .pi-card__icon--warning", 0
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
      assert_select "#{card_of(dependent)}.pi-card--warning .pi-card__icon--warning[title=?]",
                    "Forecast to start on 2026-10-12, before ##{predecessor.id}, which it depends on, is forecast to be done (2026-10-14)."
      assert_select ".pi-card[data-issue-id='#{predecessor.id}'].pi-card--warning .pi-card__icon--warning[title=?]",
                    "##{dependent.id} depends on this task and is forecast to start on 2026-10-12, before this task is forecast to be done (2026-10-14)."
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

    assert_select "#{card_of(predecessor)} .pi-card__icon--warning[title=?]",
                  "##{dependent.id} depends on this task but is planned in 2026-PI4-I1: not in a later iteration."
    assert_select ".pi-card[data-issue-id='#{dependent.id}'] .pi-card__icon--warning[title^=?]", 'Forecast to start on'
  end

  # PB-608: a dependency within one iteration is orange: its own symbol and class, no red warning.
  def test_dependency_within_one_iteration_is_a_caution_on_both_cards
    predecessor = task
    dependent = task
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')

    assert_select "#{card_of(dependent)}.pi-card--caution:not(.pi-card--warning) .pi-card__icon--caution[title=?]",
                  "Depends on ##{predecessor.id} in the same iteration: it has to be done first."
    assert_select ".pi-card[data-issue-id='#{predecessor.id}'].pi-card--caution .pi-card__icon--caution[title=?]",
                  "##{dependent.id} depends on this task and is planned in the same iteration."
    assert_select '.pi-card__icon--warning', 0
  end

  def test_task_that_may_overlap_shows_a_marker
    overlap = IssueCustomField.create!(name: 'May overlap', field_format: 'bool', is_for_all: true,
                                       trackers: [Tracker.find(1)])
    @settings['overlap_field_id'] = overlap.id.to_s
    marked = task(custom_field_values: { @team.id => 'Red', overlap.id => '1' })
    plain = task

    assert_select "#{card_of(marked)} .pi-card__icon--overlap[title='May run on into the next iteration']"
    assert_select ".pi-card[data-issue-id='#{plain.id}'] .pi-card__icon--overlap", 0
  end

  def test_card_offers_its_forecast_and_flags_forecast_findings
    @settings['pi_start_dates'] = { '2026-PI4' => '2026-10-05' }
    first = task(estimated_hours: 80, assigned_to: User.find(2))       # ten working days: to 16 October
    late = task(estimated_hours: 16, assigned_to: User.find(2))        # 19 and 20 October, after the iteration
    unassigned = task(estimated_hours: 8)

    with_settings date_format: '%Y-%m-%d' do
      assert_select "#{card_of(first)} .pi-card__forecast", text: '2026-10-05 – 2026-10-16'
      assert_select "#{card_of(first)} .pi-card__icon--warning", 0
      assert_select ".pi-card[data-issue-id='#{late.id}'] .pi-card__forecast", text: '2026-10-19 – 2026-10-20'
      assert_select ".pi-card[data-issue-id='#{late.id}'] .pi-card__icon--warning[title=?]",
                    'Forecast to end on 2026-10-20, after 2026-PI4-I1 ends (2026-10-18).'
      assert_select ".pi-card[data-issue-id='#{unassigned.id}'] .pi-card__forecast", 0
    end
  end

  def test_open_task_has_no_done_symbol
    card = card_of(task)
    assert_select "#{card}:not(.pi-card--closed)"
    assert_select "#{card} .pi-card__icon--done", 0
  end
end
