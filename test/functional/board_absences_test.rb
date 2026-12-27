# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_request_support'

# Absences as bars on the lanes of the people view.
class BoardAbsencesTest < Redmine::ControllerTest
  include PiBoardDataSupport
  include PiBoardRequestSupport
  tests ProgramBoardsController

  def setup
    @project = Project.find(1)            # members: jsmith (2, Manager), dlopper (3, Developer)
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board, :edit_program_board)
    Role.find(2).add_permission!(:view_program_board)
    @request.session[:user_id] = 2
    @team = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue],
                                     is_for_all: true, trackers: [Tracker.find(1)])
    @pi_field = IssueCustomField.create!(name: 'PI', field_format: 'string', is_for_all: true,
                                         trackers: [Tracker.find(2)])
    @person_team = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])
    User.find(3).update!(custom_field_values: { @person_team.id => 'Red' })
    # I1 is 2026-10-05 to 2026-10-18 and I2 2026-10-19 to 2026-11-01: 14 days each.
    @i1 = Version.create!(project: @project, name: '2026-PI4-I1', effective_date: '2026-10-18')
    @i2 = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01')
  end

  def settings
    { 'tracker_roles' => { '1' => 'task', '2' => 'feature', '3' => 'absence' }, 'absence_project_id' => '1',
      'team_field_id' => @team.id.to_s, 'pi_field_id' => @pi_field.id.to_s,
      'person_team_field_id' => @person_team.id.to_s, 'pi_start_dates' => { '2026-PI4' => '2026-10-05' } }
  end

  def get_board(params = {})
    with_settings(plugin_redmine_pi_board: settings) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }.merge(params)
    end
    assert_response :success
  end

  def absence(from, to, user_id: 3)
    Issue.generate!(project: @project, tracker_id: 3, assigned_to_id: user_id, start_date: from, due_date: to)
  end

  def lane_cell(user_id, version)
    cells_data.find { |cell| cell['assignee_id'] == user_id.to_s && cell['iteration_id'] == version.id.to_s }
  end

  # The absence bars of a person's lane in an iteration; none without a lane.
  def bars(user_id, version)
    lane_cell(user_id, version)&.fetch('absences') || []
  end

  # Where the bar sits in the iteration's days, in percent.
  def bar_place(user_id, version)
    bars(user_id, version).first.values_at('left', 'width')
  end

  def all_bars
    cells_data.flat_map { |cell| cell['absences'] }
  end

  def absence_buttons
    board_data['rows'].filter_map { |row| row['absence'] }
  end

  def test_an_absence_is_a_bar_at_its_dates_on_the_lane_of_its_assignee
    away = absence('2026-10-08', '2026-10-12')

    get_board

    assert_equal [away.id], bars(3, @i1).pluck('id')
    assert_equal [21.43, 35.71], bar_place(3, @i1), 'days 4 to 8 of 14'
    assert_empty bars(3, @i2)
    assert_empty bars(2, @i1)
    assert_nil card_data(away)
  end

  def test_an_absence_over_two_iterations_has_a_bar_in_each
    absence('2026-10-17', '2026-10-20')

    get_board

    assert_equal [85.71, 14.29], bar_place(3, @i1)
    assert_equal [0.0, 14.29], bar_place(3, @i2)
  end

  def test_an_absence_outside_the_pi_or_without_dates_has_no_bar
    absence('2026-12-01', '2026-12-05')
    absence(nil, nil)

    get_board

    assert_empty all_bars
  end

  def test_an_editor_changes_the_dates_from_the_bar_and_adds_absences_from_a_lane
    away = absence('2026-10-08', '2026-10-12')

    get_board

    edit = bars(3, @i1).first['edit']
    assert edit['update_url'].end_with?("/program_board/absences/#{away.id}")
    assert_equal ['2026-10-08', '2026-10-12', "#{away.lock_version}-0"], edit.values_at('start_date', 'due_date', 'lock_version')
    assert_includes absence_buttons.pluck('user_id'), 3
    assert_equal I18n.t(:label_pi_board_absence_add), board_data['texts']['absence_add']
    assert_select "#pi-board-absence[data-create-url$='/program_board/absences']", 1
    assert_select "script[src*='pi_board_absences']", 1
  end

  def test_a_viewer_sees_the_bars_but_cannot_change_or_add_absences
    absence('2026-10-08', '2026-10-12')
    @request.session[:user_id] = 3

    get_board

    assert_equal 1, bars(3, @i1).size
    assert_nil bars(3, @i1).first['edit']
    assert_empty absence_buttons
    assert_select '#pi-board-absence', 0
  end

  def test_without_an_absence_project_nobody_adds_absences
    with_settings(plugin_redmine_pi_board: settings.except('absence_project_id')) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }
    end

    assert_empty absence_buttons
  end

  # An absence added on the board moves the forecast of the person's tasks, at the next refresh.
  def test_a_new_absence_moves_the_forecast_at_the_next_refresh
    task = Issue.generate!(project: @project, tracker_id: 1, fixed_version: @i1, assigned_to_id: 3, estimated_hours: 16,
                           custom_field_values: { @team.id => 'Red' })
    with_settings(plugin_redmine_pi_board: settings, date_format: '%Y-%m-%d') do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }
      assert_equal '2026-10-05 – 2026-10-06', card_data(task)['forecast']
      version = board_data['version']

      request_to PiBoardAbsencesController, :post, :create,
                 params: { project_id: @project.identifier, user_id: '3', start_date: '2026-10-05', due_date: '2026-10-06' }
      assert_response :success
      get :grid, params: { project_id: @project.identifier, pi: '2026-PI4', version: version }
    end

    assert_response :success
    assert_equal '2026-10-07 – 2026-10-08', card_data(task)['forecast']
  end

  def test_the_teams_view_has_no_bars
    absence('2026-10-08', '2026-10-12')

    get_board(lanes: 'teams')

    assert_empty all_bars
    assert_select '#pi-board-absence', 0
  end
end
