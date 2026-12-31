# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_request_support'

# The estimates on Redmine's own page and form of an issue, in days.
class IssueEstimatesTest < Redmine::ControllerTest
  include PiBoardBacklogSupport
  include PiBoardRequestSupport
  include ActiveJob::TestHelper

  tests IssuesController

  setup { @request.session[:user_id] = 1 }

  def test_the_page_shows_the_estimates_in_days
    with_estimates do |board|
      task = board.task(estimate: 2.64)
      set_remaining(task, '4')
      get :show, params: { id: task.id }

      assert_equal '0.33 d', text_of('.estimated-hours .value')
      assert_equal '0.5 d', text_of(".cf_#{@remaining.id} .value")
      User.find(1).update!(language: 'de')
      get :show, params: { id: task.id }
      assert_equal '0,33 T', text_of('.estimated-hours .value')
    end
  end

  def test_the_page_shows_what_the_board_shows
    with_estimates do |board|
      [0.33, 0.9, 1.13, 2, 0.125, 12.5].each do |days|
        task = board.task(estimate: (days * 8).round(2))
        get :show, params: { id: task.id }
        assert_equal PiBoardTexts.new(board.context).days(board.context.estimate_of(task)), text_of('.estimated-hours .value')
      end
    end
  end

  def test_a_feature_shows_the_total_and_its_subtasks_in_days_and_the_spent_time_in_hours
    with_estimates do |board|
      feature = board.feature(estimate: 40)
      task = board.task(parent: feature, estimate: 12)
      set_remaining(task, '6')
      TimeEntry.generate!(issue: task, hours: 3)
      columns = ['estimated_hours', 'total_estimated_hours', 'estimated_remaining_hours', 'spent_hours', "cf_#{@remaining.id}"]
      with_settings(related_issues_default_columns: columns) { get :show, params: { id: feature.id } }

      assert_equal '5 d (Total: 6.5 d)', text_of('.estimated-hours .value')
      assert_equal '(Total: 3:00 h)', text_of('.spent-time .value')
      row = css_select("#issue-#{task.id}").first
      assert_equal(['1.5 d', '1.5 d', '1.5 d', '3:00 h', '0.75 d'],
                   ['td.estimated_hours', 'td.total_estimated_hours', 'td.estimated_remaining_hours', 'td.spent_hours', "td.cf_#{@remaining.id}"]
                     .map { |cell| row.css(cell).text.strip })
      assert_equal '3:00', row.css('td.spent_hours a').text, 'still the link to the logged time'
    end
  end

  def test_related_issues_are_in_days_also_after_a_relation_was_added
    with_estimates do |board|
      task, other = board.task(estimate: 8), board.task(estimate: 4)
      with_settings(related_issues_default_columns: %w[estimated_hours]) do
        params = { issue_id: task.id, relation: { issue_to_id: other.id, relation_type: 'relates' } }
        request_to(IssueRelationsController, :post, :create, params: params, xhr: true)
        assert_match(/class=\\"estimated_hours\\">0.5 d</, response.body)
        get :show, params: { id: task.id }
        assert_equal '0.5 d', text_of('#relations td.estimated_hours')
      end
    end
  end

  def test_the_history_is_in_days
    with_estimates do |board|
      task = board.task
      change(task, estimated_hours: 8)
      change(task, estimated_hours: 2.64)
      set_remaining(task, '8')
      set_remaining(task, '4')
      change(task, estimated_hours: nil)
      change(task, subject: 'Other')
      get :show, params: { id: task.id }

      assert_equal ['Estimated time set to 1 d', 'Estimated time changed from 1 d to 0.33 d', 'Remaining set to 1 d',
                    'Remaining changed from 1 d to 0.5 d', 'Estimated time deleted (0.33 d)', 'Subject changed from Task to Other'],
                   css_select('#history .journal-details li').map { |line| line.text.squish }
    end
  end

  def test_a_remaining_estimate_that_the_user_may_not_see_stays_hidden
    with_estimates do |board|
      feature = board.feature
      task = board.task(parent: feature)
      [feature, task].each { |issue| set_remaining(issue, '4') }
      user = board.user_with(:view_issues)
      @request.session[:user_id] = user.id
      with_settings(related_issues_default_columns: ['status', "cf_#{@remaining.id}"]) do
        get :show, params: { id: feature.id }
        assert_equal 3, response.body.scan('0.5 d').size, 'on the page, in the list of subtasks and in the history'
        @remaining.update!(visible: false, roles: [Role.generate!])
        get :show, params: { id: feature.id }
        assert_select "#issue-#{task.id}"
        assert_not_includes response.body, '0.5 d'
        assert_not_includes response.body, @remaining.name
      end
    end
  end

  def test_a_value_of_an_issue_that_the_user_may_not_see_stays_blank
    with_estimates do |board|
      task, secret = board.task, board.task
      set_remaining(secret, '4')
      get :show, params: { id: task.id }
      value = secret.reload.custom_values.find_by!(custom_field: @remaining)
      assert_equal '0.5 d', @controller.view_context.format_object(value)
      secret.update!(is_private: true)
      User.current = board.user_with(:view_issues)
      assert_equal '', @controller.view_context.format_object(value.reload)
    end
  end

  def test_other_values_are_escaped_as_before
    with_estimates do |board|
      note = IssueCustomField.create!(name: 'Note', field_format: 'string', is_for_all: true, trackers: Tracker.all)
      feature = board.feature
      [feature, board.task(parent: feature)].each { |issue| change(issue, custom_field_values: { note.id.to_s => '<b>x</b>' }) }
      with_settings(related_issues_default_columns: ["cf_#{note.id}"]) { get :show, params: { id: feature.id } }

      assert_equal ['<b>x</b>'] * 2, [".details .cf_#{note.id} .value", "td.cf_#{note.id}"].map { |place| text_of(place) }
      assert_select '#history .journal-details li', text: 'Note set to <b>x</b>'
    end
  end

  def test_without_a_field_for_the_remaining_estimate_no_field_is_one
    with_backlog_board do |board|
      estimates = PiBoardIssueEstimates.for(board.project)
      assert_not estimates.field?(board.team_field)
      assert_not estimates.field?(nil), 'a value whose custom field is gone'
    end
  end

  def test_the_unit_does_not_depend_on_who_looks_at_the_issue
    with_estimates do |board|
      task = board.task(estimate: 4)
      user = board.user_with(:view_issues, :edit_issues)
      assert_not user.allowed_to?(:view_program_board, board.project)
      @request.session[:user_id] = user.id
      get :show, params: { id: task.id }

      assert_equal '0.5 d', text_of('.estimated-hours .value')
      assert_equal '0.5', days_field('issue_estimated_hours')['value']
    end
  end

  def test_the_form_gets_the_exact_hours_with_the_days
    with_estimates do |board|
      task = board.task(estimate: 1)
      set_remaining(task, '2.64')
      get :edit, params: { id: task.id }

      estimate, remaining = days_field('issue_estimated_hours'), days_field("issue_custom_field_values_#{@remaining.id}")
      assert_equal ['0.13', '1.0', '8.0'], [estimate['value'], estimate['data-hours'], estimate['data-hours-per-day']]
      assert_equal ['0.33', '2.64', '8.0'], [remaining['value'], remaining['data-hours'], remaining['data-hours-per-day']]
      assert_nil estimate['name'], 'only the hours are sent'
      assert_equal '1:00', css_select('#issue_estimated_hours').first['value'], "Redmine's own field, for a browser without JavaScript"
    end
  end

  def test_the_form_takes_the_days_that_the_board_takes
    pattern = /\A(?:#{PiBoardIssueEstimates.pattern})\z/
    ['2', '1.5', '0,5', ' 2 ', '2h', '1:30', 'x', '-1', '1.', '1 2'].each do |text|
      assert_equal PiBoardDays.parse(text).present?, pattern.match?(text), text
    end
  end

  def test_the_form_offers_no_field_that_the_user_may_not_change
    with_estimates do |board|
      task = board.task(estimate: 4)
      set_remaining(task, '4')
      user = board.user_with(:view_issues, :edit_issues)
      role = user.members.first.roles.first
      @remaining.update!(visible: false, roles: [Role.generate!])
      WorkflowPermission.create!(role: role, tracker: task.tracker, old_status: task.status, field_name: 'estimated_hours', rule: 'readonly')
      @request.session[:user_id] = user.id
      get :edit, params: { id: task.id }

      assert_response :success
      assert_select '.pi-board-estimate', 0
      assert_select '.estimated-hours', 0
      assert_not_includes response.body, 'data-hours'
      assert_select ".cf_#{@remaining.id}", 0
    end
  end

  def test_a_value_that_is_no_number_stays_in_redmines_own_field
    with_estimates do |board|
      task = board.task
      set_remaining(task, '4')
      task.custom_values.find_by!(custom_field: @remaining).update_column(:value, 'six')
      get :edit, params: { id: task.id }

      assert days_field('issue_estimated_hours')
      assert_nil days_field("issue_custom_field_values_#{@remaining.id}")
    end
  end

  def test_the_form_follows_the_project_that_is_chosen_in_it
    with_estimates do |board|
      other = Project.generate!
      other.trackers = board.project.trackers
      child = Project.generate_with_parent!(board.project, trackers: board.project.trackers)
      task = board.task(estimate: 4)
      { other => 0, child => 2, board.project => 2 }.each do |project, fields|
        patch :edit, params: { id: task.id, issue: { project_id: project.id, estimated_hours: '4.0' } }, xhr: true
        assert_equal fields, response.body.scan('class=\"pi-board-estimate\"').size, project.name
      end
      get :new, params: { project_id: child.id }
      assert_select '.pi-board-estimate', 2
      get :new, params: { project_id: other.id }
      assert_select '.pi-board-estimate', 0
    end
  end

  def test_a_project_without_a_board_keeps_its_hours
    with_estimates do |board|
      task = board.task(estimate: 12)
      set_remaining(task, '4')
      board.project.disable_module!(:program_board)
      get :show, params: { id: task.id }

      assert_equal '12:00 h', text_of('.estimated-hours .value')
      assert_equal '4.00', text_of(".cf_#{@remaining.id} .value")
      assert_equal 'Remaining set to 4.00', css_select('#history .journal-details li').first.text
      assert_select '.pi-board-estimate', 0
      assert_not_includes response.body, 'pi_board_issue_estimates'
    end
  end

  def test_lists_and_exports_keep_their_hours
    with_estimates do |board|
      task = board.task(estimate: 12)
      set_remaining(task, '4')
      change(task, estimated_hours: 8)
      get :index, params: { project_id: board.project.id, set_filter: 1, c: ['subject', 'estimated_hours', "cf_#{@remaining.id}"] }
      assert_equal ['8:00', '4.00'], ['td.estimated_hours', "td.cf_#{@remaining.id}"].map { |cell| text_of(cell) }

      get :show, params: { id: task.id, format: 'atom' }
      assert_includes response.body, '12:00 h'
      with_settings(rest_api_enabled: '1') { get :show, params: { id: task.id, format: 'json', include: 'journals' } }
      json = JSON.parse(response.body)['issue']
      assert_equal 8.0, json['estimated_hours']
      assert_equal '4', json['custom_fields'].find { |field| field['id'] == @remaining.id }['value']
      get :show, params: { id: task.id, format: 'pdf' }
      assert_response :success
    end
  end

  def test_mails_keep_their_hours
    with_estimates do |board|
      task = board.task(estimate: 8)
      task.add_watcher(User.find(2))
      Role.where(id: User.find(2).roles_for_project(board.project)).update_all(issues_visibility: 'all')
      with_settings(notified_events: %w[issue_updated]) do
        perform_enqueued_jobs { put :update, params: { id: task.id, issue: { estimated_hours: '4', notes: 'Smaller' } } }
      end
      mail = ActionMailer::Base.deliveries.last
      assert_includes mail.html_part.body.to_s, '4:00 h'
      assert_not_includes mail.html_part.body.to_s, '0.5 d'
    end
  end

  def test_the_form_writes_a_number_that_it_takes_in_every_language
    with_estimates do |board|
      task = board.task(estimate: 12)
      { 'de' => '1,5', 'fa' => '1.5' }.each do |language, text|
        User.find(1).update!(language: language)
        get :edit, params: { id: task.id }
        assert_equal text, days_field('issue_estimated_hours')['value']
      end
    end
  end

  def test_the_bulk_edit_form_says_that_it_takes_hours
    with_estimates do |board|
      tasks = [board.task, board.task]
      get :bulk_edit, params: { ids: tasks.map(&:id) }
      assert_select '#bulk_edit_form em.info', text: 'The estimated time and the remaining estimate are in hours here, not in days: 8 hours are one day.'

      board.project.disable_module!(:program_board)
      get :bulk_edit, params: { ids: tasks.map(&:id) }
      assert_select '#bulk_edit_form em.info', 0
    end
  end

  def test_the_bulk_edit_form_says_nothing_when_a_day_is_an_hour
    with_estimates('hours_per_day' => '1') do |board|
      get :bulk_edit, params: { ids: [board.task.id, board.task.id] }
      assert_select '#bulk_edit_form em.info', 0
    end
  end

  private

  def with_estimates(settings = {})
    with_backlog_board do |board|
      @remaining = IssueCustomField.create!(name: 'Remaining', field_format: 'float', is_for_all: true, trackers: Tracker.all)
      with_settings(plugin_redmine_pi_board: board.settings.merge('remaining_estimate_field_id' => @remaining.id.to_s, **settings)) { yield board }
    end
  end

  def change(issue, attributes)
    issue.reload.init_journal(User.find(1))
    issue.update!(attributes)
  end

  def set_remaining(issue, hours) = change(issue, custom_field_values: { @remaining.id.to_s => hours })

  def text_of(selector) = css_select(selector).first.text.squish

  def days_field(id) = css_select(".pi-board-estimate input[data-field=#{id}]").first
end
