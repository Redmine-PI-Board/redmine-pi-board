# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_lane_stubs'

class BoardGridTest < Redmine::ControllerTest
  include PiBoardDataSupport
  include PiBoardLaneStubs
  tests ProgramBoardsController

  def setup
    @project = Project.find(1)            # fixture "eCookbook"
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board)  # "Manager"
    Role.find(2).add_permission!(:view_program_board)  # "Developer"
    @request.session[:user_id] = 2        # jsmith, Manager in project 1
    @team = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue],
                                     is_for_all: true, trackers: [Tracker.find(1)])
    @pi_field = IssueCustomField.create!(name: 'PI', field_format: 'string', is_for_all: true,
                                         trackers: [Tracker.find(2)])
    @i1 = Version.create!(project: @project, name: '2026-PI4-I1', effective_date: '2026-10-18',
                         sharing: 'descendants')
    @i2 = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01', status: 'locked')
    @next = Version.create!(project: @project, name: '2026-PI5-I1', effective_date: '2027-01-10')
  end

  def settings
    { 'tracker_roles' => { '1' => 'task', '2' => 'feature' },
      'team_field_id' => @team.id.to_s, 'pi_field_id' => @pi_field.id.to_s,
      'pi_start_dates' => { '2026-PI4' => '2026-10-05' } }
  end

  def get_board(params = {})
    with_settings(plugin_redmine_pi_board: settings) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }.merge(params)
    end
  end

  def task(version: nil, team: nil, **attrs)
    Issue.generate!(project: @project, tracker_id: 1, fixed_version: version,
                    custom_field_values: { @team.id => team }, **attrs)
  end

  # The board's data from its page and from its refresh, asked with the same parameters.
  def page_and_refresh(params = {})
    get_board(params)
    page = board_data
    with_settings(plugin_redmine_pi_board: settings) do
      post :grid, params: { project_id: @project.identifier, pi: '2026-PI4' }.merge(params)
    end
    assert_response :success
    [page, board_data]
  end

  # The data of the cell of a team (by name) in an iteration, or nil.
  def cell(team, version)
    cells_data.find { |cell| cell['team_id'] == team && cell['iteration_id'] == version&.id.to_s }
  end

  def test_columns_are_the_iterations_of_the_pi_the_unplanned_tasks_are_in_the_backlog
    get_board
    assert_response :success
    assert_equal %w[2026-PI4-I1 2026-PI4-I2], board_data['columns'].pluck('name')
    assert board_data['backlog']
    assert_select "#pi-board[style*='--pi-board-columns: 2']", 1
    assert_equal '10/05/2026 – 10/18/2026', board_data['columns'].first['dates']
  end

  # Switched on, the public holidays show in the columns of their iterations; off, none do.
  def test_public_holidays_show_in_their_iteration_column
    get_board
    assert_equal [[], []], board_data['columns'].pluck('holidays')

    with_settings(plugin_redmine_pi_board: settings.merge('holidays_enabled' => '1', 'holidays' => "10-07 Founding Day")) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }
    end
    assert_equal [['10/07/2026 Founding Day'], []], board_data['columns'].pluck('holidays')
    assert_equal 'Public holiday', board_data['texts']['holiday']
  end

  def test_locked_iteration_is_marked
    get_board
    assert_equal [false, true], board_data['columns'].pluck('locked')
    assert_equal 'Locked', board_data['texts']['locked']
  end

  # The texts with a number reach the script in both forms, with the number left for it to fill.
  def test_texts_with_a_number_come_in_their_singular_and_plural_form
    get_board
    texts = board_data['texts']

    assert_equal({ 'one' => '1 match', 'other' => '%{count} matches' }, texts['cell_match'])
    assert_equal({ 'one' => '+ %{count} more', 'other' => '+ %{count} more' }, texts['cell_more'])
  end

  def test_read_only_board_has_no_drag_and_drop
    t = task(version: @i1, team: 'Red')
    get_board
    assert_not board_data['editable']
    assert_nil card_url('move', t)
  end

  def test_editors_drag_cards_into_every_cell_and_locked_ones_look_locked
    Role.find(1).add_permission!(:edit_program_board)
    t = task(version: @i1, team: 'Red')
    get_board
    assert board_data['editable']
    assert_equal "/projects/ecookbook/program_board/issues/#{t.id}/place", card_url('move', t)
    assert cell('Red', @i1)
    assert_nil cell('Red', nil)
    assert cell('Red', @i2)['locked']
  end

  # The refresh answers the very data the page embeds, so every part of the board (cards, rows,
  # dependencies, backlog, panels, milestones, tags) comes back as the page showed it.
  def test_the_refresh_answers_the_data_of_the_page
    feature = Issue.generate!(project: @project, tracker_id: 2, custom_field_values: { @pi_field.id => '2026-PI4' })
    first = task(version: @i1, team: 'Red', parent_issue_id: feature.id)
    second = task(version: @i1, team: 'Blue')
    IssueRelation.create!(issue_from: first, issue_to: second, relation_type: IssueRelation::TYPE_PRECEDES)
    task(team: 'Red')

    page, refresh = page_and_refresh

    assert_equal page, refresh
    assert_equal [[first.id, second.id, 'orange']], page['dependency_pairs']
  end

  # The same in the people view: the refresh keeps the lanes and the filters of the page.
  def test_the_refresh_answers_the_data_of_the_page_in_the_people_view_with_filters
    teams = with_settings(plugin_redmine_pi_board: settings) { PiBoardContext.new(@project).teams }.index_by(&:name)
    smith, dave, misc = User.find(2, 3, 8)
    stub_person_lanes(members: { teams['Red'] => [smith], teams['Blue'] => [dave], nil => [misc] })
    task(version: @i1, team: 'Red', assigned_to: smith)
    task(version: @i1, team: 'Blue', assigned_to: dave)

    # Only Dave and, as everyone is shown, Misc, who has neither a team nor work.
    page, refresh = page_and_refresh(lanes: 'people', people: [dave.id.to_s, misc.id.to_s], everyone: '1')

    assert_equal page, refresh
    lanes = page['rows'].select { |row| row['type'] == 'lane' }.pluck('name')
    assert_includes lanes, misc.name
    assert_not_includes lanes, smith.name
  end

  def test_rows_are_the_teams
    get_board
    assert_equal %w[Blue Red], lane_rows.pluck('name').sort
    assert_equal ['team'], lane_rows.pluck('type').uniq
  end

  def test_cards_are_in_the_cell_of_their_team_and_iteration
    planned = task(version: @i1, team: 'Red')
    unplanned = task(team: 'Blue')
    get_board
    assert_includes cell('Red', @i1)['cards'], planned.id
    assert_nil cell('Blue', nil)
    assert_includes backlog_card_ids, unplanned.id
    assert_equal "/issues/#{planned.id}", card_url('issue', planned)
  end

  def test_no_team_row_only_with_cards
    task(version: @i1, team: 'Red')
    get_board
    assert_not_includes lane_rows.pluck('name'), 'No team'

    task(version: @i1)
    get_board
    assert_includes lane_rows.pluck('name'), 'No team'
  end

  def test_closed_tasks_show_only_in_iterations
    closed = IssueStatus.where(is_closed: true).first
    in_iteration = task(version: @i1, team: 'Red', status: closed)
    unplanned = task(team: 'Red', status: closed)
    get_board
    assert card_data(in_iteration)
    assert_nil card_data(unplanned)
  end

  def test_only_tasks_and_only_visible_ones
    feature = Issue.generate!(project: @project, tracker_id: 2, fixed_version: @i1)
    private_task = task(version: @i1, team: 'Red', is_private: true, author: User.find(1))
    @request.session[:user_id] = 3        # dlopper, Developer: no private issues of others
    get_board
    assert_nil card_data(feature)
    assert_nil card_data(private_task)
    assert_not_includes grid_card_ids, private_task.id
    assert_not_includes response.body, private_task.subject
  end

  def test_subproject_tasks_are_on_the_board
    sub = task(version: @i1, team: 'Red', project: Project.find(3))
    get_board
    assert_includes cell('Red', @i1)['cards'], sub.id
  end

  def test_load_sums_the_estimates_of_a_cell
    task(version: @i1, team: 'Red', estimated_hours: 3)
    task(version: @i1, team: 'Red', estimated_hours: 5.5)
    task(version: @i1, team: 'Red')
    get_board
    assert_equal({ 'text' => '1.06 d', 'over' => false, 'title' => nil, 'unestimated' => '1 unestimated', 'percent' => nil },
                 cell('Red', @i1)['load'])
  end

  def test_load_counts_the_remaining_estimate_of_unfinished_tasks
    remaining = IssueCustomField.create!(name: 'Remaining', field_format: 'float', is_for_all: true,
                                         trackers: [Tracker.find(1)])
    task(version: @i1, team: 'Red', estimated_hours: 16, custom_field_values: { @team.id => 'Red', remaining.id => '4' })
    task(version: @i1, team: 'Red', estimated_hours: 8)
    with_settings(plugin_redmine_pi_board: settings.merge('remaining_estimate_field_id' => remaining.id.to_s)) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }
    end
    assert_equal '1.5 d', cell('Red', @i1)['load']['text']
  end

  def test_load_is_shown_against_the_capacity_of_the_team
    person_field = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])
    [2, 3].each { |id| User.find(id).update!(custom_field_values: { person_field.id => 'Red' }) }
    PiBoardCapacity.create!(user_id: 2, version: @i1, days: 1)
    PiBoardCapacity.create!(user_id: 3, version: @i1, days: 0.5)
    task(version: @i1, team: 'Red', estimated_hours: 8)
    task(version: @i1, team: 'Blue', estimated_hours: 8)
    with_settings(plugin_redmine_pi_board: settings.merge('person_team_field_id' => person_field.id.to_s)) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4', lanes: 'teams' }
      assert_equal ['1 / 1.5 d', false], cell('Red', @i1)['load'].values_at('text', 'over')
      assert_equal ['1 d', false], cell('Blue', @i1)['load'].values_at('text', 'over')

      task(version: @i1, team: 'Red', estimated_hours: 8)
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4', lanes: 'teams' }
      assert_equal ['2 / 1.5 d', true], cell('Red', @i1)['load'].values_at('text', 'over')
    end
  end

  def test_absences_are_never_cards_and_never_load
    Issue.generate!(project: @project, tracker_id: 3, fixed_version: @i1, assigned_to_id: 2, estimated_hours: 80,
                    start_date: '2026-10-08', due_date: '2026-10-12', custom_field_values: { @team.id => 'Red' })
    task(version: @i1, team: 'Red', estimated_hours: 8)
    with_settings(plugin_redmine_pi_board: settings.deep_merge('tracker_roles' => { '3' => 'absence' })) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }
    end
    assert_equal 1, cell('Red', @i1)['cards'].size
    assert_equal '1 d', cell('Red', @i1)['load']['text']
  end

  # What the board's state checks to find out whether something changed (PiBoardGrid#stamp_parts).
  def stamp(more = {})
    with_settings(plugin_redmine_pi_board: settings.deep_merge(more)) do
      PiBoardView.new(@project, { pi: '2026-PI4' }).grid.stamp_parts
    end
  end

  def test_stamp_changes_with_the_dependencies_and_absences
    absences = { 'tracker_roles' => { '3' => 'absence' } }
    first = task(version: @i1, team: 'Red')
    second = task(version: @i1, team: 'Red')
    before = stamp(absences)

    relation = IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
    assert_not_equal before[:relations], stamp(absences)[:relations]
    relation.destroy
    assert_equal before, stamp(absences)

    Issue.generate!(project: @project, tracker_id: 3, assigned_to_id: 2, start_date: '2026-10-08', due_date: '2026-10-12')
    assert_not_equal before[:rest], stamp(absences)[:rest]
  end

  def test_stamp_changes_with_the_capacities
    before = stamp
    assert_equal before, stamp

    capacity = PiBoardCapacity.create!(user_id: 2, version: @i1, days: 1)
    assert_not_equal before[:rest], stamp[:rest]

    capacity.destroy
    assert_equal before, stamp
  end

  def test_default_pi_contains_today_or_comes_next
    travel_to Date.new(2026, 10, 10) do
      get_board(pi: nil)
      assert_select 'select#pi option[selected]', text: /\A2026-PI4/
    end
    travel_to Date.new(2026, 12, 1) do
      get_board(pi: nil)
      assert_select 'select#pi option[selected]', text: /\A2026-PI5/
    end
    travel_to Date.new(2027, 2, 1) do
      get_board(pi: nil)
      assert_select 'script#pi-board-data', 0
      assert_select 'p.nodata', text: /No current or upcoming PI/
    end
  end

  def test_the_pi_selector_lists_every_pi
    get_board
    assert_equal %w[2026-PI4 2026-PI5], css_select('select#pi option').pluck('value')
    assert_select 'select#pi option[selected][value=?]', '2026-PI4'
  end

  def test_message_without_pis
    Version.where(id: [@i1, @i2, @next]).delete_all
    get_board
    assert_select 'p.nodata', text: /No PIs found/
  end
end
