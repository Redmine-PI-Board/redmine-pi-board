# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_lane_stubs'

class BoardLanesTest < Redmine::ControllerTest
  include PiBoardDataSupport
  tests ProgramBoardsController
  include PiBoardRequestSupport
  include PiBoardBacklogSupport
  include PiBoardLaneStubs

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, extra = {})
    { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }.merge(extra)
  end

  def show(board, extra = {})
    get :show, params: params(board, extra)
    assert_response :success
  end

  def lane_cell(team, user, board, iteration = 1)
    cells_data.find do |cell|
      cell['team_id'] == team && cell['assignee_id'] == user&.id.to_s && cell['iteration_id'] == board.version(iteration).id.to_s
    end
  end

  # --- the view ---

  def test_without_person_lanes_the_board_shows_team_rows
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')

      show(board)

      assert_empty row_names('lane')
      assert_select '.pi-board-lane-switch', 0
      assert_includes row_names('team'), 'Alpha'
    end
  end

  def test_with_person_lanes_the_people_view_is_the_default
    with_backlog_board do |board|
      alpha, = board.context.teams
      anna = board.member
      board.task(iteration: 1, team: 'Alpha')
      stub_person_lanes(members: { alpha => [anna] }, team_of: { anna => alpha })

      show(board)

      assert_includes row_names('group'), 'Alpha'
      assert_includes row_names('lane'), anna.name
      assert_includes row_names('lane'), I18n.t(:label_pi_board_unassigned)
      assert_select '.pi-board-lane-switch a', 2
      assert_select '.pi-board-lane-switch a.selected', text: I18n.t(:label_pi_board_lanes_people)
    end
  end

  def test_a_card_is_in_the_lane_of_its_assignee_and_unassigned_cards_in_the_team_lane
    with_backlog_board do |board|
      alpha, = board.context.teams
      anna = board.member
      assigned = board.task(iteration: 1, assignee: anna, team: 'Alpha')
      loose = board.task(iteration: 1, team: 'Alpha')
      stub_person_lanes(members: { alpha => [anna] }, team_of: { anna => alpha })

      show(board)

      assert_equal [assigned.id], lane_cell('Alpha', anna, board)['cards']
      assert_equal [loose.id], lane_cell('Alpha', nil, board)['cards']
    end
  end

  def test_a_lane_shows_the_load_of_its_person_and_the_team_header_that_of_its_lanes
    with_backlog_board do |board|
      alpha, = board.context.teams
      anna = board.member
      board.task(iteration: 1, assignee: anna, team: 'Alpha').update_columns(estimated_hours: 8)
      board.task(iteration: 1, team: 'Alpha').update_columns(estimated_hours: 4)
      stub_person_lanes(members: { alpha => [anna] }, team_of: { anna => alpha })

      show(board)

      assert_equal '1 d', lane_cell('Alpha', anna, board)['load']['text']
      assert_equal '0.5 d', lane_cell('Alpha', nil, board)['load']['text']
      group = board_data['rows'].find { |row| row['type'] == 'group' && row['team_id'] == 'Alpha' }
      assert_equal '1.5 d', group['loads'].first['text']
    end
  end

  def test_the_teams_view_can_be_chosen
    with_backlog_board do |board|
      stub_person_lanes(members: {})

      show(board, lanes: 'teams')

      assert_empty row_names('lane')
      assert_select '.pi-board-lane-switch a.selected', text: I18n.t(:label_pi_board_lanes_teams)
    end
  end

  def test_the_choice_survives_the_refresh_and_the_pi_selection
    with_backlog_board do |board|
      stub_person_lanes

      show(board, lanes: 'teams')

      assert_select "#pi-board[data-grid-url*='lanes=teams']", 1
      assert_select "form.pi-board-selector input[name=lanes][value=teams]", 1
    end
  end

  def test_the_refreshed_grid_has_the_lanes
    with_backlog_board do |board|
      alpha, = board.context.teams
      stub_person_lanes(members: { alpha => [board.member] })

      get :grid, params: params(board, lanes: 'people')

      assert_response :success
      assert_not_empty row_names('lane')
    end
  end

  def test_editors_can_drop_on_lanes_and_read_only_users_cannot
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      stub_person_lanes

      show(board)
      assert board_data['editable']
      assert_not_empty row_names('lane')

      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id
      show(board)
      assert_not board_data['editable']
    end
  end

  # --- moving between lanes ---

  def move(board, task, extra = {})
    request_to PiBoardCardPlacesController, :patch, :update, params: params(board, { card_id: task.id, team_id: 'Alpha', iteration_id: board.version(2).id.to_s,
                                         lock_version: task.lock_version }.merge(extra))
  end

  def test_dropping_on_the_lane_of_a_person_assigns_the_task_and_changes_team_and_iteration
    with_backlog_board do |board|
      anna = board.member
      task = board.task(iteration: 1, team: 'Beta')

      move(board, task, assignee_id: anna.id.to_s)

      assert_response :success
      task.reload
      assert_equal anna.id, task.assigned_to_id
      assert_equal 'Alpha', task.custom_field_value(board.team_field)
      assert_equal board.version(2).id, task.fixed_version_id
      assert_equal 1, task.journals.count
    end
  end

  def test_dropping_on_the_unassigned_lane_removes_the_assignee
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', assignee: board.member)

      move(board, task, assignee_id: '')

      assert_response :success
      assert_nil task.reload.assigned_to_id
    end
  end

  def test_a_move_without_assignee_keeps_the_assignee
    with_backlog_board do |board|
      anna = board.member
      task = board.task(iteration: 1, team: 'Alpha', assignee: anna)

      move(board, task)

      assert_response :success
      assert_equal anna.id, task.reload.assigned_to_id
    end
  end

  def test_a_person_who_cannot_be_assigned_is_refused_and_nothing_changes
    with_backlog_board do |board|
      outsider = User.generate!
      task = board.task(iteration: 1, team: 'Beta')

      move(board, task, assignee_id: outsider.id.to_s)

      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_assignee_forbidden, name: outsider.name)], JSON.parse(response.body)['errors']
      task.reload
      assert_nil task.assigned_to_id
      assert_equal board.version(1).id, task.fixed_version_id
      assert_equal 0, task.journals.count
    end
  end

  def test_an_unknown_person_is_refused
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')

      move(board, task, assignee_id: '0')

      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_move_failed)], JSON.parse(response.body)['errors']
      assert_equal [board.version(1), nil], [task.reload.fixed_version, task.assigned_to]
    end
  end

  def test_the_position_in_a_lane_counts_only_the_cards_of_that_lane
    with_backlog_board do |board|
      alpha, = board.context.teams
      anna = board.member
      first = board.task(iteration: 2, team: 'Alpha', assignee: anna, rank: 1000)
      second = board.task(iteration: 2, team: 'Alpha', assignee: anna, rank: 2000)
      board.task(iteration: 2, team: 'Alpha', rank: 1200)
      moved = board.task(iteration: 1, team: 'Alpha', rank: 9000)
      stub_person_lanes(members: { alpha => [anna] }, team_of: { anna => alpha })

      move(board, moved, assignee_id: anna.id.to_s, after_id: second.id.to_s)

      assert_response :success
      assert_equal 1500.0, board.rank(moved)
      assert_equal [first.id, moved.id, second.id], board.grid.lane_cards(alpha, anna, board.grid.columns.last).map(&:id)
    end
  end
end
