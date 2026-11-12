require_relative '../test_helper'

# PB-501: the capacity table of a PI.
class PiBoardCapacitiesControllerTest < Redmine::ControllerTest
  def setup
    @project = Project.find(1)            # members: jsmith (2, Manager), dlopper (3, Developer)
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board, :manage_capacity)
    Role.find(2).add_permission!(:view_program_board)
    team_field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue],
                                          is_for_all: true, trackers: [Tracker.find(1)])
    pi_field = IssueCustomField.create!(name: 'PI', field_format: 'string', is_for_all: true,
                                        trackers: [Tracker.find(2)])
    @person_field = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])
    { 2 => 'Red', 3 => 'Red', 8 => 'Blue' }.each do |id, team|
      User.find(id).update!(custom_field_values: { @person_field.id => team })
    end
    @i1 = Version.create!(project: @project, name: '2026-PI4-I1', effective_date: '2026-10-18')
    @i2 = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01')
    Version.create!(project: @project, name: '2026-PI5-I1', effective_date: '2027-01-10')
    @settings = { 'tracker_roles' => { '1' => 'task', '2' => 'feature' }, 'team_field_id' => team_field.id.to_s,
                  'pi_field_id' => pi_field.id.to_s, 'person_team_field_id' => @person_field.id.to_s }
    @request.session[:user_id] = 2
  end

  def show(params = {})
    with_settings(plugin_redmine_pi_board: @settings) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }.merge(params)
    end
  end

  def update(capacities)
    with_settings(plugin_redmine_pi_board: @settings) do
      patch :update, params: { project_id: @project.identifier, pi: '2026-PI4', capacities: capacities }
    end
  end

  def test_table_shows_people_by_team_and_the_iterations_of_the_pi
    show

    assert_response :success
    assert_select 'table.pi-capacity thead th', text: /2026-PI4-I1/
    assert_select 'table.pi-capacity thead th', text: /2026-PI5-I1/, count: 0
    assert_select 'tr.pi-capacity__team td.name', text: 'Red'
    assert_select 'tr.pi-capacity__team td.name', text: 'Blue'
    assert_select "tr.pi-capacity__team[data-team-id=''] td.name", text: 'No team'
    assert_select "tr.pi-capacity__person[data-user-id='1']", 1, 'Redmine Admin, member of a subproject, has no team'
    assert_select "tr.pi-capacity__person[data-user-id='3'] td.name a", text: 'Dave Lopper'
    assert_select "input[type=number][name='capacities[3][#{@i2.id}]']"
    assert_select 'form#pi-board-capacity-form input[type=submit]'
  end

  def test_table_shows_capacities_and_team_sums
    PiBoardCapacity.create!(user_id: 2, version: @i1, days: 8)
    PiBoardCapacity.create!(user_id: 3, version: @i1, days: 4.5)
    show

    assert_select "input[name='capacities[2][#{@i1.id}]'][value='8']"
    assert_select "input[name='capacities[3][#{@i1.id}]'][value='4.5']"
    assert_select "input[name='capacities[3][#{@i2.id}]']:not([value])"
    assert_select "tr.pi-capacity__team[data-team-id='Red'] td[data-iteration-id='#{@i1.id}']", text: '12.5 d'
    assert_select "tr.pi-capacity__team[data-team-id='Red'] td[data-iteration-id='#{@i2.id}']", text: '–'
  end

  def test_table_shows_what_is_left_after_absences
    @settings['tracker_roles']['3'] = 'absence'
    @settings['pi_start_dates'] = { '2026-PI4' => '2026-10-05' }
    Issue.generate!(project: @project, tracker_id: 3, assigned_to_id: 2, start_date: '2026-10-08', due_date: '2026-10-12')
    undated = Issue.generate!(project: @project, tracker_id: 3, assigned_to_id: 3, start_date: '2026-10-08')
    PiBoardCapacity.create!(user_id: 2, version: @i1, days: 8)
    PiBoardCapacity.create!(user_id: 3, version: @i1, days: 8)
    show

    assert_select "input[name='capacities[2][#{@i1.id}]'][value='8']"
    assert_select "tr.pi-capacity__person[data-user-id='2'] .pi-capacity__available", text: '5.6 d after absences'
    assert_select "tr.pi-capacity__person[data-user-id='3'] .pi-capacity__available", 0
    assert_select "tr.pi-capacity__team[data-team-id='Red'] td[data-iteration-id='#{@i1.id}']", text: '13.6 d'
    assert_select '#pi-board-undated-absences a[href=?]', "/issues/#{undated.id}"
  end

  def test_defaults_to_the_current_pi
    travel_to Time.zone.local(2026, 12, 1) do
      show(pi: nil)
    end
    assert_select 'table.pi-capacity thead th', text: /2026-PI5-I1/
  end

  def test_read_only_without_manage_capacity
    PiBoardCapacity.create!(user_id: 2, version: @i1, days: 8)
    @request.session[:user_id] = 3
    show

    assert_response :success
    assert_select 'input[type=number]', 0
    assert_select 'form#pi-board-capacity-form input[type=submit]', 0
    assert_select "tr.pi-capacity__person[data-user-id='2'] td", text: '8 d'
  end

  def test_update_saves_the_capacities
    update('2' => { @i1.id.to_s => '8', @i2.id.to_s => '' }, '3' => { @i1.id.to_s => '7.5' })

    assert_redirected_to "/projects/ecookbook/program_board/capacity?pi=2026-PI4"
    assert_equal [[2, @i1.id, 8], [3, @i1.id, 7.5]],
                 PiBoardCapacity.order(:user_id).map { |c| [c.user_id, c.version_id, c.days.to_f] }
  end

  def test_update_reports_invalid_values
    update('2' => { @i1.id.to_s => '-3' })

    assert_response :unprocessable_content
    assert_select '#errorExplanation li', text: /John Smith, 2026-PI4-I1/
    assert_equal 0, PiBoardCapacity.count
  end

  def test_update_needs_manage_capacity
    @request.session[:user_id] = 3
    update('2' => { @i1.id.to_s => '8' })

    assert_response :forbidden
    assert_equal 0, PiBoardCapacity.count
  end

  def test_needs_the_board
    @request.session[:user_id] = 7        # no member: the non-member role lacks "View program board"
    show
    assert_response :forbidden
  end

  def test_unconfigured_board_shows_its_notice_instead
    @settings.delete('pi_field_id')
    show
    assert_redirected_to '/projects/ecookbook/program_board'
  end

  def test_board_links_to_the_capacity_table
    @controller = ProgramBoardsController.new
    show
    assert_select '.contextual a[href=?]', '/projects/ecookbook/program_board/capacity?pi=2026-PI4'
  end

  # --- PB-506: fill the table quickly ---

  def test_each_row_offers_fill_row_to_users_who_manage_capacity
    show

    assert_select "tr.pi-capacity__person[data-user-id='2'] button.pi-capacity__fill-row[type=button]", 1
    assert_select "script[src*='pi_board_capacity']", 1
  end

  def test_copy_from_the_previous_pi_matches_iterations_by_number
    PiBoardCapacity.create!(user_id: 2, version: @i1, days: 8)
    PiBoardCapacity.create!(user_id: 3, version: @i2, days: 4.5)
    pi5_i1 = Version.find_by!(name: '2026-PI5-I1')
    show(pi: '2026-PI5')

    assert_select 'button.pi-capacity__copy-previous[type=button]', text: /2026-PI4/
    assert_select "input[name='capacities[2][#{pi5_i1.id}]'][data-previous='8']:not([value])"
    assert_select "input[name='capacities[3][#{pi5_i1.id}]']:not([data-previous])", 1,
                  'PI5 has no second iteration, so the 4.5 days of PI4-I2 have no field to go to'
  end

  def test_the_first_pi_has_nothing_to_copy_from
    show

    assert_select 'button.pi-capacity__copy-previous', 0
    assert_select 'input[data-previous]', 0
  end

  def test_read_only_users_get_neither_action
    @request.session[:user_id] = 3
    show(pi: '2026-PI5')

    assert_select 'button.pi-capacity__fill-row', 0
    assert_select 'button.pi-capacity__copy-previous', 0
  end
end
