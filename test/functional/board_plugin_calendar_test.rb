# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../test_helper'
require_relative '../support/pi_board_data_support'

# A board as some installations run it: versions are releases, PI, PI year and
# iteration are issue custom fields, and the iterations with their dates come
# from the plugin's own calendar.
class BoardPluginCalendarTest < Redmine::ControllerTest
  include PiBoardDataSupport
  tests ProgramBoardsController
  include PiBoardRequestSupport

  def setup
    @project = Project.find(1)            # fixture "eCookbook"
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board, :edit_program_board, :manage_capacity)
    @request.session[:user_id] = 2        # jsmith, Manager in project 1
    field = lambda do |name, format, values = nil|
      IssueCustomField.create!(name: name, field_format: format, possible_values: values, is_for_all: true, trackers: Tracker.all)
    end
    @team = field.call('Team', 'list', %w[Red Blue])
    @year = field.call('PI Year', 'string')
    @pi_field = field.call('PI', 'string')
    @iteration = field.call('PI Iteration', 'int')
    Version.create!(project: @project, name: 'Product v1.0', effective_date: '2026-11-20')
    @i1 = PiBoardIteration.create!(pi: '2026-PI4', number: 1, start_date: '2026-11-02', end_date: '2026-11-13')
    @i2 = PiBoardIteration.create!(pi: '2026-PI4', number: 2, end_date: '2026-11-27')
    @settings = { 'tracker_roles' => { '1' => 'task', '2' => 'feature' }, 'team_field_id' => @team.id.to_s,
                  'pi_field_id' => @pi_field.id.to_s, 'pi_year_field_id' => @year.id.to_s,
                  'iteration_source' => 'custom_field', 'iteration_field_id' => @iteration.id.to_s,
                  'iteration_calendar' => 'plugin' }
  end

  def task(iteration: nil)
    Issue.generate!(project: @project, tracker_id: 1,
                    custom_field_values: { @team.id => 'Red', @year.id => '2026', @pi_field.id => '4', @iteration.id => iteration })
  end

  def get_board
    with_settings(plugin_redmine_pi_board: @settings) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }
    end
  end

  def move(issue, iteration)
    with_settings(plugin_redmine_pi_board: @settings) do
      request_to PiBoardCardPlacesController, :patch, :update, params: { project_id: @project.identifier, card_id: issue.id, pi: '2026-PI4',
                                                                          team_id: 'Red', iteration_id: iteration&.id.to_s }, xhr: true
    end
  end

  def cell(iteration)
    cells_data.find { |cell| cell['team_id'] == 'Red' && cell['iteration_id'] == iteration&.id.to_s }
  end

  def test_the_columns_are_the_iterations_of_the_plugin
    planned = task(iteration: '2')
    get_board
    assert_response :success
    columns = board_data['columns'].reject { |column| column['id'].nil? }
    assert_equal %w[2026-PI4-I1 2026-PI4-I2], columns.pluck('name')
    assert_equal '11/14/2026 – 11/27/2026', columns.last['dates'], 'the day after the previous iteration'
    assert_includes cell(@i2)['cards'], planned.id
  end

  def test_move_writes_the_iteration_fields
    spike = task
    move(spike, @i1)
    assert_response :success
    assert_equal %w[2026 4 1], [@year, @pi_field, @iteration].map { |f| spike.reload.custom_field_value(f) }
    assert_nil spike.fixed_version
  end

  def test_a_locked_iteration_takes_no_more_cards
    @i1.update!(locked: true)
    spike = task
    move(spike, @i1)
    assert_response :unprocessable_content
    assert_empty spike.reload.custom_field_value(@iteration).to_s
  end

  # Redmine knows nothing of the plugin's lock, so the board refuses a follow-up
  # in a locked iteration as it refuses a move there.
  def test_a_locked_iteration_takes_no_follow_up_task
    @i2.update!(locked: true)
    spike = task(iteration: '1')
    closed = IssueStatus.where(is_closed: true).first
    settings = @settings.merge('carry_over_mode' => 'follow_up', 'carry_over_close_status_id' => closed.id.to_s)
    @request.accept = 'application/json'

    assert_no_difference('Issue.count') do
      with_settings(plugin_redmine_pi_board: settings) do
        request_to PiBoardSpilloversController, :post, :carry_over, params: { project_id: @project.identifier, card_id: spike.id }
      end
    end
    assert_response :unprocessable_content
    assert_match(/locked/, response.parsed_body['errors'].first)
    assert_not spike.reload.closed?
  end

  def test_capacities_belong_to_the_iterations_of_the_plugin
    with_settings(plugin_redmine_pi_board: @settings) do
      request_to PiBoardCapacitiesController, :patch, :update,
                 params: { project_id: @project.identifier, pi: '2026-PI4', capacities: { '2' => { @i1.id.to_s => '7.5' } } }
    end
    assert_equal [[2, nil, @i1.id, 7.5]],
                 PiBoardCapacity.pluck(:user_id, :version_id, :pi_board_iteration_id, :days).map { |u, v, i, d| [u, v, i, d.to_f] }
    capacities = PiBoardCapacities.new(PiBoardContext.new(@project, settings: PiBoardSettings.new(@settings)),
                                       PiBoardCalendar.plugin_pis.first)
    assert_equal 7.5, capacities.of(User.find(2), capacities.pi.iterations.first)

    with_settings(plugin_redmine_pi_board: @settings) do
      request_to PiBoardCapacitiesController, :patch, :update,
                 params: { project_id: @project.identifier, pi: '2026-PI4', capacities: { '2' => { @i1.id.to_s => '' } } }
    end
    assert_equal 0, PiBoardCapacity.count, 'a blank value removes it'
  end
end
