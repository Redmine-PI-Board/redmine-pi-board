# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'

class BoardBreakdownTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardRequestSupport
  include PiBoardDataSupport
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, feature, extra = {})
    { project_id: board.project.id, feature_id: feature.id, pi: PiBoardBacklogBoard::PI }.merge(extra)
  end

  def show(board)
    get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
    assert_response :success
  end

  # What the breakdown of a feature lists (pi_board_breakdown.js): its tasks on the board and the others.
  def tasks_of(feature)
    data = board_data
    feature = data['features'][feature.id.to_s]
    (feature['task_ids'].map { |id| data['cards'][id.to_s] } + feature['elsewhere']).sort_by { |task| task['id'] }
  end

  def test_the_page_brings_the_dialog_and_the_address_for_new_tasks
    with_backlog_board do |board|
      board.feature

      show(board)

      assert_equal "/projects/#{board.project.identifier}/program_board/features/#{board_data['urls']['id']}/tasks", board_data['urls']['tasks']
      assert_select 'dialog#pi-board-breakdown form.pi-breakdown__form', 1
    end
  end

  def test_a_feature_brings_its_tasks_and_their_sum_in_days
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', estimate: 40)
      apple = board.task(parent: feature, subject: 'Apple', estimate: 16)
      google = board.task(parent: feature, subject: 'Google', estimate: 8, closed: true)

      show(board)

      assert_equal [apple.id, google.id], tasks_of(feature).pluck('id')
      assert_equal ['3 d', '5 d', 'open'], feature_data(feature)['sums'].values_at('tasks', 'estimate', 'state')
      assert_match(/2 d/, feature_data(feature)['sums']['gap'])
    end
  end

  def test_a_feature_without_an_estimate_has_only_the_sum
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, estimate: 8)

      show(board)

      assert_equal({ 'tasks' => '1 d', 'estimate' => nil, 'state' => nil, 'gap' => nil }, feature_data(feature)['sums'])
    end
  end

  def test_read_only_users_get_the_tasks_but_nothing_to_add_or_choose
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      show(board)

      assert_equal 1, tasks_of(feature).size
      assert_equal [false, [], {}], board_data.values_at('editable', 'assignees', 'trackers')
      assert_nil board_data['urls']['tasks']
      assert_select 'dialog#pi-board-breakdown', 1
      assert_select '.pi-breakdown__form', 0
    end
  end

  # The board has them on the card already, or, for a task that is no card, with the feature.
  def test_a_task_brings_its_subject_estimate_person_and_iteration
    with_backlog_board do |board|
      feature = board.feature
      person = board.member
      board.task(parent: feature, subject: 'Apple', estimate: 16, assignee: person, iteration: 1)
      board.task(parent: feature, subject: 'Google')
      done = board.task(parent: feature, subject: 'Done before', closed: true)

      show(board)

      assert_equal [['Apple', '2 d', person.id, person.name, board.version(1).id, board.version(1).name, false],
                    ['Google', nil, nil, 'Unassigned', nil, nil, false],
                    ['Done before', nil, nil, 'Unassigned', nil, nil, true]],
                   tasks_of(feature).map { |task| task.values_at('subject', 'days', 'assignee_id', 'assignee', 'iteration_id', 'iteration', 'closed') }
      assert_equal [done.id], feature_data(feature)['elsewhere'].pluck('id')
    end
  end

  # A change of the board needs the version of the task it was made to (PiBoardVersion).
  def test_a_task_brings_its_version
    with_backlog_board do |board|
      feature = board.feature
      done = board.task(parent: feature, closed: true)
      open = board.task(parent: feature)

      show(board)

      versions = [done, open].map { |task| PiBoardVersion.of(PiBoardVersion.with(Issue).find(task.id)).to_s }
      assert_equal versions, tasks_of(feature).pluck('lock_version')
    end
  end

  def test_the_form_has_the_type_the_name_and_the_estimate_in_this_order
    with_backlog_board do |board|
      show(board)

      fields = css_select('form.pi-breakdown__form select, form.pi-breakdown__form input, form.pi-breakdown__form button')

      assert_equal %w[tracker_id subject days], fields.first(3).pluck('name')
      assert_equal 'submit', fields.last['type']
      assert_equal 4, fields.size
      assert_select 'input.pi-breakdown__days[name=days]', 1
      assert_select 'form.pi-breakdown__form [tabindex]', 0
    end
  end

  def test_the_add_button_stands_apart_from_the_data_fields
    with_backlog_board do |board|
      show(board)

      assert_select 'form.pi-breakdown__form .pi-breakdown__actions button[type=submit]', 1
      assert_select 'form.pi-breakdown__form .pi-breakdown__fields .pi-breakdown__field button', 0
    end
  end

  def test_the_types_of_new_tasks_come_with_the_project_of_the_feature
    with_backlog_board do |board|
      board.feature

      show(board)

      assert_equal({ board.project.id.to_s => [[1, Tracker.find(1).name]] }, board_data['trackers'])
    end
  end

  def test_creating_a_task_makes_a_redmine_issue_under_the_feature
    with_backlog_board do |board|
      feature = board.feature

      assert_difference 'Issue.count', 1 do
        request_to PiBoardFeatureTasksController, :post, :create, params: params(board, feature, subject: 'Login with Apple', days: '2')
      end

      assert_response :success
      task = Issue.find(JSON.parse(response.body)['id'])
      assert_equal 'Login with Apple', task.subject
      assert_in_delta 16.0, task.estimated_hours
      assert_equal feature.id, task.parent_id
    end
  end

  def test_a_comma_in_the_estimate_is_accepted
    with_backlog_board do |board|
      request_to PiBoardFeatureTasksController, :post, :create, params: params(board, board.feature, subject: 'Fix', days: '1,5')

      assert_response :success
      assert_in_delta 12.0, Issue.find(JSON.parse(response.body)['id']).estimated_hours
    end
  end

  def test_a_missing_name_is_refused_with_a_message
    with_backlog_board do |board|
      feature = board.feature

      assert_no_difference 'Issue.count' do
        request_to PiBoardFeatureTasksController, :post, :create, params: params(board, feature, subject: '', days: '2')
      end

      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_task_subject_missing)], JSON.parse(response.body)['errors']
    end
  end

  def test_an_estimate_that_is_no_number_above_zero_is_refused_with_a_message
    with_backlog_board do |board|
      feature = board.feature

      %w[abc 0 -1].each do |days|
        assert_no_difference 'Issue.count' do
          request_to PiBoardFeatureTasksController, :post, :create, params: params(board, feature, subject: 'Login', days: days)
        end

        assert_response :unprocessable_content
        assert_equal [I18n.t(:text_pi_board_task_days_invalid)], JSON.parse(response.body)['errors']
      end
    end
  end

  def test_creating_a_task_needs_the_edit_permission
    with_backlog_board do |board|
      feature = board.feature
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      assert_no_difference 'Issue.count' do
        request_to PiBoardFeatureTasksController, :post, :create, params: params(board, feature, subject: 'Login', days: '2')
      end

      assert_response :forbidden
    end
  end

  def test_an_unknown_feature_is_not_found
    with_backlog_board do |board|
      request_to PiBoardFeatureTasksController, :post, :create, params: { project_id: board.project.id, feature_id: 0, subject: 'Login', days: '2' }

      assert_response :not_found
    end
  end

  # The lists send only what was chosen; whoever gets a task brings their team along.
  def test_a_person_chosen_for_a_task_brings_their_team_and_an_iteration_keeps_both
    with_backlog_board do |board|
      person_team = UserCustomField.create!(name: 'Person team', field_format: 'list', possible_values: %w[Alpha Beta])
      person = board.member
      person.update!(custom_field_values: { person_team.id => 'Beta' })
      feature = board.feature
      task = board.task(parent: feature, team: 'Alpha')

      with_settings(plugin_redmine_pi_board: board.settings.merge('person_team_field_id' => person_team.id.to_s)) do
        show(board)
        assert_includes board_data['assignees'], [person.id, person.name]

        [{ assignee_id: person.id }, { iteration_id: board.version(1).id }].each do |choice|
          request_to PiBoardCardPlacesController, :patch, :update,
                     params: { project_id: board.project.id, card_id: task.id, pi: PiBoardBacklogBoard::PI, **choice }
          assert_response :success
        end
      end

      task.reload
      assert_equal [person, 'Beta', board.version(1)], [task.assigned_to, task.custom_field_value(board.team_field), task.fixed_version]
    end
  end

  # As without the setting: the task would tell the team of the person otherwise.
  def test_a_person_brings_no_team_for_whoever_may_not_see_the_teams_of_people
    with_backlog_board do |board|
      person_team = UserCustomField.create!(name: 'Person team', field_format: 'list', possible_values: %w[Alpha Beta], visible: false)
      person = board.member
      person.update!(custom_field_values: { person_team.id => 'Beta' })
      Role.find(1).add_permission!(:view_program_board, :edit_program_board)
      task = board.task(team: 'Alpha')
      with_board_settings(board, 'person_team_field_id' => person_team.id.to_s) do
        @request.session[:user_id] = person.id
        request_to PiBoardCardPlacesController, :patch, :update,
                   params: { project_id: board.project.id, card_id: task.id, pi: PiBoardBacklogBoard::PI, assignee_id: person.id }
      end

      assert_response :success
      assert_equal [person, 'Alpha'], [task.reload.assigned_to, task.custom_field_value(board.team_field)]
    end
  end
end
