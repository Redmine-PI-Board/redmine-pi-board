require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_lane_stubs'

class ProgramBoardsLaneFilterTest < Redmine::ControllerTest
  tests ProgramBoardsController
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

  # Two teams with a member each: Anna in Alpha, Bob in Beta.
  def people(board)
    alpha, beta = board.context.teams
    anna = board.member
    bob = board.member
    stub_person_lanes(members: { alpha => [anna], beta => [bob] }, team_of: { anna => alpha, bob => beta })
    [anna, bob]
  end

  def test_without_a_filter_all_lanes_are_shown
    with_backlog_board do |board|
      anna, bob = people(board)

      show(board)

      assert_select '.pi-board__lane', text: anna.name
      assert_select '.pi-board__lane', text: bob.name
      assert_select '.pi-board__team-header', text: 'Alpha'
      assert_select '.pi-board__team-header', text: 'Beta'
      assert_select '.pi-board-lane-filter a', 0
    end
  end

  def test_a_team_filter_hides_the_other_teams_but_not_headers_or_backlog
    with_backlog_board do |board|
      people(board)

      show(board, teams: ['Alpha'])

      assert_select '.pi-board__team-header', text: 'Alpha'
      assert_select '.pi-board__team-header', text: 'Beta', count: 0
      assert_select '.pi-board__header strong', 2
      assert_select '#pi-backlog', 1
    end
  end

  def test_only_me_is_offered_to_someone_with_a_lane_and_selects_that_lane
    with_backlog_board do |board|
      alpha, = board.context.teams
      me = User.find(1)
      stub_person_lanes(members: { alpha => [me] }, team_of: { me => alpha })

      show(board, teams: ['Alpha'])

      assert_select "form.pi-board-lane-filter a.pi-board-lane-filter__me[href*='people%5B%5D=1']",
                    text: I18n.t(:label_pi_board_filter_only_me)
      assert_select "form.pi-board-lane-filter a.pi-board-lane-filter__me[href*='teams']", 0
    end
  end

  def test_only_me_is_not_offered_in_the_teams_view
    with_backlog_board do |board|
      alpha, = board.context.teams
      me = User.find(1)
      stub_person_lanes(members: { alpha => [me] }, team_of: { me => alpha })

      show(board, lanes: 'teams')

      assert_select 'form.pi-board-lane-filter a.pi-board-lane-filter__me', 0
    end
  end

  def test_a_person_filter_shows_only_that_lane
    with_backlog_board do |board|
      anna, bob = people(board)

      show(board, people: [anna.id.to_s])

      assert_select '.pi-board__lane', text: anna.name
      assert_select '.pi-board__lane', text: bob.name, count: 0
      assert_select '.pi-board__lane', text: I18n.t(:label_pi_board_unassigned), count: 0
    end
  end

  def test_the_unassigned_lanes_can_be_chosen
    with_backlog_board do |board|
      anna, = people(board)
      board.task(iteration: 1, team: 'Alpha')
      board.task(iteration: 1, team: 'Beta')

      show(board, people: [PiBoardLaneFilter::UNASSIGNED])

      assert_select '.pi-board__lane', text: I18n.t(:label_pi_board_unassigned), count: 2
      assert_select '.pi-board__lane', text: anna.name, count: 0
    end
  end

  def test_cards_of_hidden_lanes_are_not_drawn_but_the_backlog_keeps_all_its_cards
    with_backlog_board do |board|
      anna, bob = people(board)
      hidden = board.task(iteration: 1, assignee: bob, team: 'Beta')
      shown = board.task(iteration: 1, assignee: anna, team: 'Alpha')
      in_backlog = board.task(assignee: bob)

      show(board, people: [anna.id.to_s])

      assert_select ".pi-cell .pi-card[data-issue-id='#{shown.id}']", 1
      assert_select ".pi-cell .pi-card[data-issue-id='#{hidden.id}']", 0
      assert_select "#pi-backlog .pi-card[data-issue-id='#{in_backlog.id}']", 1
    end
  end

  def test_the_filter_stays_in_the_refresh_address_the_pi_selection_and_the_switch
    with_backlog_board do |board|
      people(board)

      show(board, teams: ['Alpha'])

      assert_select "#pi-board[data-grid-url*='teams%5B%5D=Alpha']", 1
      assert_select "form.pi-board-selector input[name='teams[]'][value=Alpha]", 1
      assert_select ".pi-board-lane-switch a[href*='teams%5B%5D=Alpha']", 2
    end
  end

  def test_the_refreshed_grid_honours_the_filter
    with_backlog_board do |board|
      people(board)

      get :grid, params: params(board, lanes: 'people', teams: ['Beta'])

      assert_response :success
      assert_select '.pi-board__team-header', text: 'Beta'
      assert_select '.pi-board__team-header', text: 'Alpha', count: 0
    end
  end

  def test_the_form_shows_the_selection_and_a_link_to_remove_it
    with_backlog_board do |board|
      anna, = people(board)

      show(board, teams: ['Alpha'], people: [anna.id.to_s])

      assert_select "form.pi-board-lane-filter option[selected][value=Alpha]", 1
      assert_select "form.pi-board-lane-filter option[selected][value='#{anna.id}']", 1
      assert_select 'form.pi-board-lane-filter a', text: I18n.t(:label_pi_board_filter_reset)
    end
  end

  def test_an_unknown_team_is_ignored
    with_backlog_board do |board|
      people(board)

      show(board, teams: ['Nope'])

      assert_select '.pi-board__team-header', text: 'Alpha'
      assert_select '.pi-board__team-header', text: 'Beta'
      assert_select '.pi-board-lane-filter a', 0
    end
  end

  def test_a_filter_that_matches_no_lane_says_so
    with_backlog_board do |board|
      people(board)

      show(board, people: ['999999'])

      assert_select '.pi-board__no-lanes', 1
      assert_select '#pi-backlog', 1
    end
  end

  def test_the_team_filter_also_works_in_the_teams_view
    with_backlog_board do |board|
      show(board, teams: ['Beta'])

      assert_select '.pi-board__team', text: 'Beta'
      assert_select '.pi-board__team', text: 'Alpha', count: 0
      assert_select "select[name='people[]']", 0
    end
  end

  def test_the_people_choice_is_only_offered_in_the_people_view
    with_backlog_board do |board|
      people(board)

      show(board, lanes: 'teams')
      assert_select "select[name='people[]']", 0

      show(board, lanes: 'people')
      assert_select "select[name='people[]']", 1
    end
  end

  # Bob has no team; Carl has no team and no work (PB-212).
  def people_without_a_team(board)
    alpha, = board.context.teams
    anna = board.member
    bob = board.member
    carl = board.member
    board.task(iteration: 1, assignee: bob)
    stub_person_lanes(members: { alpha => [anna], nil => [bob, carl] }, team_of: { anna => alpha })
    [anna, bob, carl]
  end

  def test_people_without_a_team_and_without_work_get_no_lane_and_are_not_offered
    with_backlog_board do |board|
      anna, bob, carl = people_without_a_team(board)

      show(board)

      assert_select '.pi-board__lane', text: anna.name
      assert_select '.pi-board__lane', text: bob.name
      assert_select '.pi-board__lane', text: carl.name, count: 0
      assert_select '#pi-lane-filter-people option', text: carl.name, count: 0
      assert_select '#pi-lane-filter-people option', text: bob.name
      assert_select 'input#pi-lane-filter-everyone[type=checkbox][name=everyone]:not([checked])'
    end
  end

  def test_show_everyone_shows_all_lanes_and_stays_in_the_addresses
    with_backlog_board do |board|
      _, _, carl = people_without_a_team(board)

      show(board, everyone: '1')

      assert_select '.pi-board__lane', text: carl.name
      assert_select '#pi-lane-filter-people option', text: carl.name
      assert_select 'input#pi-lane-filter-everyone[checked]'
      assert_select '#pi-board[data-grid-url*="everyone=1"]'
      assert_select '.pi-board-selector input[type=hidden][name=everyone][value="1"]'
      assert_select '.pi-board-lane-switch a[href*="everyone=1"]', 2
    end
  end

  def test_the_refreshed_grid_honours_show_everyone
    with_backlog_board do |board|
      _, _, carl = people_without_a_team(board)

      get :grid, params: params(board, everyone: '1')

      assert_response :success
      assert_select '.pi-board__lane', text: carl.name
    end
  end

  def test_show_everyone_is_only_offered_in_the_people_view
    with_backlog_board do |board|
      people_without_a_team(board)

      show(board, lanes: 'teams')

      assert_select '#pi-lane-filter-everyone', 0
    end
  end
end
