# frozen_string_literal: true

require_relative '../test_helper'

# The capacity table of a PI.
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
    assert_select "input[inputmode=decimal][name='capacities[3][#{@i2.id}]']"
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
    assert_select 'input[inputmode=decimal]', 0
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

  # --- Fill the table quickly ---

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

  # Importing the capacities from a spreadsheet.
  def upload(content, mode: 'fill', name: 'capacity.csv')
    file = Rack::Test::UploadedFile.new(StringIO.new(content), 'text/csv', original_filename: name)
    with_settings(plugin_redmine_pi_board: @settings) do
      post :import, params: { project_id: @project.identifier, pi: '2026-PI4', file: file, mode: mode }
    end
  end

  def test_import_shows_a_preview_and_saves_nothing
    upload("Redmine User;Capa IT 1;Capa IT 2;Capa IT 6\njsmith;6,5;7\nnobody;5;5\n")

    assert_response :success
    assert_select '.pi-import__columns li', text: /Capa IT 1 → 2026-PI4-I1/
    assert_select '.pi-import__columns li', text: /Capa IT 6 → no such iteration/
    assert_select '.pi-import__changes tbody tr', 2
    assert_select '#pi-board-import-warnings ul[data-kind=unknown] li', text: /Row 3: "nobody" is unknown/
    assert_select 'form#pi-board-capacity-import-confirm input[name=rows]', 1
    assert_equal 0, PiBoardCapacity.count
  end

  # The import fills only empty capacities unless the user chose to overwrite; the preview shows
  # each change with its old and new value.
  def test_the_preview_shows_old_and_new_values_in_the_mode_chosen
    show
    assert_select "input[type=radio][name=mode][value=fill][checked]", 1
    assert_select "input[type=radio][name=mode][value=overwrite]:not([checked])", 1

    PiBoardCapacity.create!(user_id: 2, version: @i1, days: 8)
    upload("Redmine User,Capa IT 1\njsmith,6\n", mode: 'fill')
    assert_select '.pi-import__changes', 0

    upload("Redmine User,Capa IT 1\njsmith,6\n", mode: 'overwrite')
    assert_select '.pi-import__changes tbody tr', 1 do
      assert_select 'td', text: 'John Smith'
      assert_select 'td', text: '2026-PI4-I1'
      assert_select 'td', text: '8 d'
      assert_select 'td', text: '6 d'
    end
    assert_select "form#pi-board-capacity-import-confirm input[name=mode][value=overwrite]", 1
    assert_equal 8, PiBoardCapacity.sole.days
  end

  def confirm(rows)
    with_settings(plugin_redmine_pi_board: @settings) do
      post :import_confirm, params: { project_id: @project.identifier, pi: '2026-PI4', rows: rows.to_json, mode: 'fill' }
    end
  end

  # After the import the capacity table says who got which capacities and lists every warning.
  def test_confirming_the_preview_saves_the_importable_values_and_summarizes_them
    confirm([['Redmine User', 'Capa IT 1', 'Capa IT 2'], %w[jsmith 6.5 20000], %w[nobody 5 5]])

    assert_response :success
    assert_equal [[2, @i1.id, 6.5]], PiBoardCapacity.pluck(:user_id, :version_id, :days).map { |u, v, d| [u, v, d.to_f] }
    assert_select '#pi-board-import-result strong', text: '1 capacity imported:'
    assert_select '#pi-board-import-result li', text: 'John Smith: 2026-PI4-I1 6.5 d'
    assert_select '#pi-board-import-warnings ul[data-kind=unknown] li', text: /Row 3: "nobody" is unknown/
    assert_select '#pi-board-import-warnings ul[data-kind=invalid] li', text: /Row 2: John Smith, 2026-PI4-I2: Days must be less than 10000/
    assert_select '#pi-board-import-warnings ul[data-kind=missing] li', text: /not in the file.*Dave Lopper/
    assert_select "input[name='capacities[2][#{@i1.id}]'][value='6.5']" # the table shows the new value
  end

  def test_an_import_that_changes_nothing_says_so
    PiBoardCapacity.create!(user_id: 2, version_id: @i1.id, days: 8)
    confirm([['Redmine User', 'Capa IT 1'], %w[jsmith 8]])

    assert_select '#pi-board-import-result strong', text: 'No capacity imported.'
    assert_select '#pi-board-import-result p', text: 'Already up to date: John Smith'
  end

  # Best effort: a file in the wrong layout or one that cannot be read gives the preview with a warning, never an error.
  def test_a_badly_formatted_file_is_a_warning_in_the_preview
    { ["Name,Days\njsmith,4\n", 'capacity.csv'] => /no header row/,
      ["Redmine User,Days\njsmith,4\n", 'capacity.csv'] => /no column "Capa IT 1"/,
      ["PK\x03\x04broken".b, 'capacity.xlsx'] => /could not be read/,
      ["\x00\x81\xFFnot a workbook".b, 'capacity.xlsx'] => /could not be read/ }.each do |(content, name), text|
      upload(content, name: name)

      assert_response :success
      assert_nil flash[:error]
      assert_select '#pi-board-import-warnings ul[data-kind=format] li', text: text
      assert_select 'form#pi-board-capacity-import-confirm input[type=submit][disabled]', 1
    end
  end

  def test_an_import_without_a_file_asks_for_one
    with_settings(plugin_redmine_pi_board: @settings) do
      post :import, params: { project_id: @project.identifier, pi: '2026-PI4', mode: 'fill' }
    end

    assert_redirected_to '/projects/ecookbook/program_board/capacity?pi=2026-PI4'
    assert_equal 'Choose a file to import.', flash[:error]
  end

  # The rows come back from the preview form; rows that are not a list of rows are not saved.
  def test_a_confirmation_with_broken_rows_saves_nothing_and_asks_to_start_again
    [{ 'rows' => 'not json' }, ['jsmith', '6']].each do |rows|
      confirm(rows)

      assert_redirected_to '/projects/ecookbook/program_board/capacity?pi=2026-PI4'
      assert_equal 'The import was not saved. Please start it again.', flash[:error]
    end
    assert_equal 0, PiBoardCapacity.count
  end

  def test_importing_needs_manage_capacity
    @request.session[:user_id] = 3   # dlopper: may view the board, not manage capacity
    upload("Redmine User,Capa IT 1\njsmith,4\n")

    assert_response :forbidden
  end

  def test_the_template_is_the_capacity_table_as_csv
    with_settings(plugin_redmine_pi_board: @settings) do
      PiBoardCapacity.create!(user_id: 2, version_id: @i1.id, days: 8)
      get :template, params: { project_id: @project.identifier, pi: '2026-PI4' }
    end

    assert_response :success
    assert_equal 'text/csv', response.media_type
    assert_includes response.body.lines.first, 'Redmine User,Capa IT 1,Capa IT 2'
    assert_includes response.body, "jsmith,8,\n"
  end

  def test_the_table_offers_import_only_with_manage_capacity
    show
    assert_select 'form#pi-board-capacity-import input[type=file][name=file]', 1
    assert_select 'a[href*="capacity/template"]', 1

    @request.session[:user_id] = 3
    show
    assert_select 'form#pi-board-capacity-import', 0
  end
end
