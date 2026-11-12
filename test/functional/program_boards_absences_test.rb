require_relative '../test_helper'

# PB-505: absences as bars on the lanes of the people view.
class ProgramBoardsAbsencesTest < Redmine::ControllerTest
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
    ".pi-cell--lane[data-assignee-id='#{user_id}'][data-iteration-id='#{version.id}']"
  end

  def bar_style(user_id, version)
    css_select("#{lane_cell(user_id, version)} .pi-absence").first['style']
  end

  def test_an_absence_is_a_bar_at_its_dates_on_the_lane_of_its_assignee
    away = absence('2026-10-08', '2026-10-12')

    get_board

    assert_select "#{lane_cell(3, @i1)} .pi-absence[data-absence-id='#{away.id}']", 1
    assert_equal 'left: 21.43%; width: 35.71%', bar_style(3, @i1), 'days 4 to 8 of 14'
    assert_select "#{lane_cell(3, @i2)} .pi-absence", 0
    assert_select "#{lane_cell(2, @i1)} .pi-absence", 0
    assert_select ".pi-card[data-issue-id='#{away.id}']", 0
  end

  def test_an_absence_over_two_iterations_has_a_bar_in_each
    absence('2026-10-17', '2026-10-20')

    get_board

    assert_equal 'left: 85.71%; width: 14.29%', bar_style(3, @i1)
    assert_equal 'left: 0.0%; width: 14.29%', bar_style(3, @i2)
  end

  def test_an_absence_outside_the_pi_or_without_dates_has_no_bar
    absence('2026-12-01', '2026-12-05')
    absence(nil, nil)

    get_board

    assert_select '.pi-absence', 0
  end

  def test_an_editor_changes_the_dates_from_the_bar_and_adds_absences_from_a_lane
    away = absence('2026-10-08', '2026-10-12')

    get_board

    assert_select "button.pi-absence[data-update-url$='/program_board/absences/#{away.id}']" \
                  "[data-start-date='2026-10-08'][data-due-date='2026-10-12'][data-lock-version='#{away.lock_version}']", 1
    assert_select ".pi-lane__absence[data-user-id='3']", text: I18n.t(:label_pi_board_absence_add)
    assert_select "#pi-board-absence[data-create-url$='/program_board/absences']", 1
    assert_select "script[src*='pi_board_absences']", 1
  end

  def test_a_viewer_sees_the_bars_but_cannot_change_or_add_absences
    absence('2026-10-08', '2026-10-12')
    @request.session[:user_id] = 3

    get_board

    assert_select "#{lane_cell(3, @i1)} span.pi-absence", 1
    assert_select 'button.pi-absence', 0
    assert_select '.pi-lane__absence', 0
  end

  def test_without_an_absence_project_nobody_adds_absences
    with_settings(plugin_redmine_pi_board: settings.except('absence_project_id')) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }
    end

    assert_select '.pi-lane__absence', 0
  end

  def test_the_teams_view_has_no_bars
    absence('2026-10-08', '2026-10-12')

    get_board(lanes: 'teams')

    assert_select '.pi-absence', 0
    assert_select '#pi-board-absence', 0
  end
end
