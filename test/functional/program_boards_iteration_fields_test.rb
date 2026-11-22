# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../test_helper'
require_relative '../support/pi_board_data_support'

# A board whose tasks keep their PI and iteration in custom fields, as in the
# customer's Redmine, including a task tracker without target version.
class ProgramBoardsIterationFieldsTest < Redmine::ControllerTest
  include PiBoardDataSupport
  tests ProgramBoardsController
  include PiBoardRequestSupport

  def setup
    @project = Project.find(1)            # fixture "eCookbook"
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board, :edit_program_board)
    @request.session[:user_id] = 2        # jsmith, Manager in project 1
    spike = Tracker.find(3)
    spike.update!(core_fields: spike.core_fields - ['fixed_version_id'])
    field = lambda do |name, values|
      IssueCustomField.create!(name: name, field_format: 'list', possible_values: values, is_for_all: true, trackers: Tracker.all)
    end
    @team = field.call('Team', %w[Red Blue])
    @year = field.call('PI Year', %w[2026 2027])
    @pi_field = field.call('PI', %w[4 5])
    @iteration = field.call('PI Iteration', %w[1 2])
    @i1 = Version.create!(project: @project, name: '2026-PI4-I1', effective_date: '2026-10-18')
    @i2 = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01')
    @settings = { 'tracker_roles' => { '1' => 'task', '3' => 'task', '2' => 'feature' },
                  'team_field_id' => @team.id.to_s, 'pi_field_id' => @pi_field.id.to_s,
                  'pi_year_field_id' => @year.id.to_s, 'iteration_source' => 'custom_field',
                  'iteration_field_id' => @iteration.id.to_s }
  end

  def task(year: '2026', pi: '4', iteration: nil, tracker_id: 3)
    Issue.generate!(project: @project, tracker_id: tracker_id,
                    custom_field_values: { @team.id => 'Red', @year.id => year, @pi_field.id => pi,
                                           @iteration.id => iteration })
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

  def cell(version)
    cells_data.find { |cell| cell['team_id'] == 'Red' && cell['iteration_id'] == version&.id.to_s }
  end

  def test_tasks_are_in_the_iteration_of_their_fields
    planned = task(iteration: '2')
    unplanned = task
    other_pi = task(pi: '5')
    other_year = task(year: '2027', iteration: '2')
    get_board
    assert_response :success
    assert_includes cell(@i2)['cards'], planned.id
    assert_includes backlog_card_ids, unplanned.id
    assert_nil card_data(other_pi)
    assert_nil card_data(other_year)
  end

  def test_move_writes_the_iteration_fields
    spike = task
    move(spike, @i1)
    assert_response :success
    spike.reload
    assert_equal %w[2026 4 1], [@year, @pi_field, @iteration].map { |f| spike.custom_field_value(f) }
    assert_nil spike.fixed_version
    assert_equal [@iteration.id.to_s], spike.journals.last.details.map(&:prop_key)

    move(spike, nil)
    assert_response :success
    assert_equal '', spike.reload.custom_field_value(@iteration).to_s
  end
end
