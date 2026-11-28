# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_backlog_board'

# The tasks of a breakdown can be given a person and an iteration from the dialog.
class BoardBreakdownAssignTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardRequestSupport
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, feature)
    { project_id: board.project.id, feature_id: feature.id, pi: PiBoardBacklogBoard::PI }
  end

  def test_an_open_task_has_a_list_for_its_person_and_one_for_its_iteration
    with_backlog_board do |board|
      feature = board.feature
      task = board.task(parent: feature)

      request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)

      assert_select "select.pi-breakdown__assign[data-kind=assignee][data-issue-id='#{task.id}']", 1
      assert_select "select.pi-breakdown__assign[data-kind=iteration][data-issue-id='#{task.id}']", 1
    end
  end

  def test_the_lists_carry_what_the_move_of_a_card_needs
    with_backlog_board do |board|
      feature = board.feature
      task = board.task(parent: feature)

      request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)

      assert_select ".pi-breakdown__assign[data-move-url*='/issues/#{task.id}'][data-lock-version='#{task.lock_version}']" \
                    "[data-pi='#{PiBoardBacklogBoard::PI}']", 2
    end
  end

  def test_a_closed_task_has_no_lists
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, closed: true)

      request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)

      assert_select '.pi-breakdown__assign', 0
    end
  end

  def test_read_only_users_have_no_lists
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)

      assert_select '.pi-breakdown__assign', 0
    end
  end

  def test_the_iteration_list_has_the_iterations_of_the_pi_without_locked_ones
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature)

      request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)

      names = css_select('select[data-kind=iteration] option').map(&:text) - ['–']
      assert_equal board.pi.iterations.reject(&:locked?).map(&:name), names
    end
  end

  def test_the_list_selects_the_current_person_and_iteration
    with_backlog_board do |board|
      feature = board.feature
      task = board.task(parent: feature, iteration: 1)

      request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)

      assert_select "select[data-kind=iteration][data-issue-id='#{task.id}'] option[selected]", 1
    end
  end

  # Review fix: the move request always carries the person and the team, so the task's own
  # person and team must stay selected when only the other list is changed.
  def test_the_current_person_stays_selected_without_a_lane_of_their_own
    with_backlog_board do |board|
      feature = board.feature
      person = board.member
      task = board.task(parent: feature, assignee: person)

      request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)

      assert_select "select[data-kind=assignee][data-issue-id='#{task.id}'] option[selected][value='#{person.id}']", 1
    end
  end

  def test_the_person_list_carries_the_team_of_the_task
    with_backlog_board do |board|
      feature = board.feature
      task = board.task(parent: feature, team: 'Alpha')

      request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)

      assert_select "select[data-kind=assignee][data-issue-id='#{task.id}'][data-current-team='Alpha']", 1
    end
  end

  # The script sends the team of the chosen person with the move, so a person keeps their own team.
  def test_the_person_list_offers_the_team_members_with_their_team
    with_backlog_board do |board|
      person_team = UserCustomField.create!(name: 'Person team', field_format: 'list', possible_values: %w[Alpha Beta])
      person = board.member
      person.update!(custom_field_values: { person_team.id => 'Beta' })
      feature = board.feature
      task = board.task(parent: feature, team: 'Alpha')

      with_settings(plugin_redmine_pi_board: board.settings.merge('person_team_field_id' => person_team.id.to_s)) do
        request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)
      end

      select = "select[data-kind=assignee][data-issue-id='#{task.id}']"
      assert_select "#{select} option[value='#{person.id}']", text: person.name
      assert_equal 'Beta', JSON.parse(css_select(select).first['data-teams'])[person.id.to_s]
    end
  end

  def test_a_task_of_another_pi_has_no_lists
    with_backlog_board do |board|
      feature = board.feature
      other = Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::OTHER_PI}-I1", status: 'open',
                              effective_date: Date.new(2027, 2, 5))
      task = board.task(parent: feature)
      task.update_column(:fixed_version_id, other.id)

      request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)

      assert_select ".pi-breakdown__assign[data-issue-id='#{task.id}']", 0
    end
  end
end
