# frozen_string_literal: true

require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_lane_stubs'

class BoardLaneFilterTest < Redmine::ControllerTest
  include PiBoardDataSupport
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

      assert_includes row_names('lane'), anna.name
      assert_includes row_names('lane'), bob.name
      assert_includes row_names('group'), 'Alpha'
      assert_includes row_names('group'), 'Beta'
      assert_select '.pi-board-lane-filter a', 0
    end
  end

  def test_a_team_filter_hides_the_other_teams_but_not_headers_or_backlog
    with_backlog_board do |board|
      people(board)

      show(board, teams: ['Alpha'])

      assert_includes row_names('group'), 'Alpha'
      assert_not_includes row_names('group'), 'Beta'
      assert_equal 2, board_data['columns'].size
      assert board_data['backlog']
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

      assert_includes row_names('lane'), anna.name
      assert_not_includes row_names('lane'), bob.name
      assert_not_includes row_names('lane'), I18n.t(:label_pi_board_unassigned)
    end
  end

  def test_the_unassigned_lanes_can_be_chosen
    with_backlog_board do |board|
      anna, = people(board)
      board.task(iteration: 1, team: 'Alpha')
      board.task(iteration: 1, team: 'Beta')

      show(board, people: [PiBoardLaneFilter::UNASSIGNED])

      assert_equal 2, row_names('lane').count(I18n.t(:label_pi_board_unassigned))
      assert_not_includes row_names('lane'), anna.name
    end
  end

  def test_cards_of_hidden_lanes_are_not_drawn_but_the_backlog_keeps_all_its_cards
    with_backlog_board do |board|
      anna, bob = people(board)
      hidden = board.task(iteration: 1, assignee: bob, team: 'Beta')
      shown = board.task(iteration: 1, assignee: anna, team: 'Alpha')
      in_backlog = board.task(assignee: bob)

      show(board, people: [anna.id.to_s])

      assert_includes grid_card_ids, shown.id
      assert_not_includes grid_card_ids, hidden.id
      assert_includes backlog_card_ids, in_backlog.id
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

  def test_the_form_shows_the_selection_and_a_link_to_remove_it
    with_backlog_board do |board|
      anna, = people(board)

      show(board, teams: ['Alpha'], people: [anna.id.to_s])

      assert_select "form.pi-board-lane-filter input[type=checkbox][checked][name='teams[]'][value=Alpha]", 1
      assert_select "form.pi-board-lane-filter input[type=checkbox][checked][name='people[]'][value='#{anna.id}']", 1
      assert_select 'form.pi-board-lane-filter a', text: I18n.t(:label_pi_board_filter_reset)
      # The menu's button says how many of how many, and is highlighted.
      assert_select 'details.pi-menu.pi-menu--active#pi-lane-filter-teams .pi-menu__count', text: '1 of 2'
    end
  end

  # The people menu offers the people of every team, also while the team filter shows only one.
  def test_the_people_menu_offers_the_people_of_every_team
    with_backlog_board do |board|
      anna, bob = people(board)

      show(board, teams: ['Alpha'])

      assert_not_includes row_names('lane'), bob.name
      [anna, bob].each do |person|
        assert_select "#pi-lane-filter-people input[type=checkbox][name='people[]'][value='#{person.id}']", 1
      end
    end
  end

  def test_an_unknown_team_is_ignored
    with_backlog_board do |board|
      people(board)

      show(board, teams: ['Nope'])

      assert_includes row_names('group'), 'Alpha'
      assert_includes row_names('group'), 'Beta'
      assert_select '.pi-board-lane-filter a', 0
    end
  end

  def test_a_filter_that_matches_no_lane_says_so
    with_backlog_board do |board|
      people(board)

      show(board, people: ['999999'])

      assert board_data['no_lanes']
      assert board_data['backlog']
    end
  end

  def test_the_team_filter_also_works_in_the_teams_view
    with_backlog_board do |board|
      show(board, teams: ['Beta'])

      assert_includes row_names('team'), 'Beta'
      assert_not_includes row_names('team'), 'Alpha'
      assert_select "details#pi-lane-filter-people", 0
    end
  end

  def test_the_people_choice_is_only_offered_in_the_people_view
    with_backlog_board do |board|
      people(board)

      show(board, lanes: 'teams')
      assert_select "details#pi-lane-filter-people", 0

      show(board, lanes: 'people')
      assert_select "details#pi-lane-filter-people", 1
    end
  end

  # Bob has no team; Carl has no team and no work.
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

      assert_includes row_names('lane'), anna.name
      assert_includes row_names('lane'), bob.name
      assert_not_includes row_names('lane'), carl.name
      assert_select '#pi-lane-filter-people label', text: /#{Regexp.escape(carl.name)}/, count: 0
      assert_select '#pi-lane-filter-people label', text: /#{Regexp.escape(bob.name)}/
      assert_select 'input#pi-lane-filter-everyone[type=checkbox][name=everyone]:not([checked])'
    end
  end

  def test_show_everyone_shows_all_lanes_and_stays_in_the_addresses
    with_backlog_board do |board|
      _, _, carl = people_without_a_team(board)

      show(board, everyone: '1')

      assert_includes row_names('lane'), carl.name
      assert_select '#pi-lane-filter-people label', text: /#{Regexp.escape(carl.name)}/
      assert_select 'input#pi-lane-filter-everyone[checked]'
      assert_select '#pi-board[data-grid-url*="everyone=1"]'
      assert_select '.pi-board-selector input[type=hidden][name=everyone][value="1"]'
      assert_select '.pi-board-lane-switch a[href*="everyone=1"]', 2
    end
  end

  def test_show_everyone_is_only_offered_in_the_people_view
    with_backlog_board do |board|
      people_without_a_team(board)

      show(board, lanes: 'teams')

      assert_select '#pi-lane-filter-everyone', 0
    end
  end

  # Several boxes, one reload: the boxes of a filter menu do not submit on their own, the menu's "Apply" does.
  def test_a_filter_menu_applies_with_its_button
    with_backlog_board do |board|
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '#pi-lane-filter-teams input[type=checkbox][data-pi-board-autosubmit]', 0
      assert_select '#pi-lane-filter-teams input[type=submit].pi-menu__apply', 1
      assert_select '#pi-lane-filter-teams [data-pi-menu-tick=all]', 1
      assert_select '#pi-lane-filter-teams [data-pi-menu-tick=none]', 1
      assert_select 'details.pi-menu.pi-menu--active#pi-lane-filter-teams', 0
      assert_select '#pi-lane-filter-teams .pi-menu__count', text: 'all'
    end
  end

  def test_the_filters_are_menus_with_checkboxes_in_one_toolbar
    with_backlog_board do |board|
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '.pi-board-toolbar details.pi-menu#pi-lane-filter-teams input[type=checkbox][name=?]', 'teams[]', minimum: 1
      assert_select '.pi-board-toolbar select#pi-board-level option', 3
      assert_select '.pi-board-toolbar details.pi-menu summary', text: /Lines/
    end
  end
end
