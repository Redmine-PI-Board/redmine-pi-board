# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../test_helper'

# Redmine is the only plan. A change on the board is an ordinary Redmine issue
# change, with history and Redmine's usual email notification, and the plugin keeps no
# copy of issue data.
class BoardRedmineOnlyTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardRequestSupport

  def setup
    @project = Project.find(1)            # fixture "eCookbook"
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board, :edit_program_board)  # "Manager"
    @request.session[:user_id] = 2        # jsmith, Manager in project 1
    @team = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue],
                                     is_for_all: true, trackers: [Tracker.find(1)])
    @pi_field = IssueCustomField.create!(name: 'PI', field_format: 'string', is_for_all: true,
                                         trackers: [Tracker.find(2)])
    @i1 = Version.create!(project: @project, name: '2026-PI4-I1', effective_date: '2026-10-18', sharing: 'descendants')
    @i2 = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01', sharing: 'descendants')
    @assignee = User.find(3)              # dlopper, developer in project 1, notified of everything
    @task = Issue.generate!(project: @project, tracker_id: 1, fixed_version: @i1, estimated_hours: 5,
                            assigned_to: @assignee, custom_field_values: { @team.id => 'Red' })
    @settings = { 'tracker_roles' => { '1' => 'task', '2' => 'feature' },
                  'team_field_id' => @team.id.to_s, 'pi_field_id' => @pi_field.id.to_s }
    ActionMailer::Base.deliveries.clear
  end

  def test_a_move_on_the_board_is_in_the_history_and_sends_the_usual_email
    with_settings(plugin_redmine_pi_board: @settings, notified_events: %w[issue_updated]) do
      request_to PiBoardCardPlacesController, :patch, :update, params: { project_id: @project.identifier, card_id: @task.id, pi: '2026-PI4',
                             team_id: 'Red', iteration_id: @i2.id.to_s }, xhr: true
    end

    assert_response :success
    journal = @task.reload.journals.last
    assert_equal User.find(2), journal.user
    assert_equal [['fixed_version_id', @i1.id.to_s, @i2.id.to_s]],
                 journal.details.map { |detail| [detail.prop_key, detail.old_value, detail.value] }

    mail = ActionMailer::Base.deliveries.find { |sent| sent.to.include?(@assignee.mail) }
    assert mail, 'the assignee gets the email Redmine sends for an issue change'
    assert_includes mail.subject, "##{@task.id}"
    assert_includes mail.text_part.body.to_s, @i2.name
  end

  def test_showing_the_board_writes_nothing
    counts = -> { [Issue.count, Journal.count, CustomValue.count, IssueRelation.count, PiBoardCapacity.count] }
    before = counts.call
    stamp = Issue.maximum(:updated_on)

    with_settings(plugin_redmine_pi_board: @settings) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }
    end

    assert_response :success
    assert_equal before, counts.call
    assert_equal stamp, Issue.maximum(:updated_on)
    assert_empty ActionMailer::Base.deliveries
  end

  # The plugin's own data is the capacity table, the plugin's own calendar and the
  # change log of the boards, which only says which issue changed when; settings
  # are Redmine's.
  # Feature colors are derived from the issue number, not stored.
  def test_the_plugin_keeps_no_copy_of_issue_data
    tables = ActiveRecord::Base.connection.tables.grep(/\Api_board/)

    assert_equal %w[pi_board_capacities pi_board_changes pi_board_iterations], tables.sort
    assert_equal %w[created_at days id pi_board_iteration_id updated_at user_id version_id],
                 ActiveRecord::Base.connection.columns('pi_board_capacities').map(&:name).sort
    assert_equal %w[created_at id issue_id project_id], ActiveRecord::Base.connection.columns('pi_board_changes').map(&:name).sort
    assert_equal %w[created_at end_date id locked number pi start_date updated_at],
                 ActiveRecord::Base.connection.columns('pi_board_iterations').map(&:name).sort
  end
end
