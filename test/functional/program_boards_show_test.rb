require File.expand_path('../../test_helper', __FILE__)

class ProgramBoardsShowTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include Redmine::I18n
  include Redmine::I18n

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :enabled_modules, :issues, :issue_statuses, :trackers, :projects_trackers,
           :enumerations, :workflows

  PiSetup = Struct.new(:pi, :first_iteration, :second_iteration, :alpha, :beta)

  def setup
    super
    Project.find(1).enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board)
    @request.session[:user_id] = 2 # jsmith, Manager in Projekt 1
  end

  # --- Hilfen ---

  def today
    Date.today
  end

  def board_get(extra = {})
    get :show, params: { project_id: 1 }.merge(extra)
  end

  def create_pi(name, from, to, project_id: 1)
    PiBoardProgramIncrement.create!(project_id: project_id, name: name, start_date: from, end_date: to)
  end

  def create_iteration(pi, name, position, from, to)
    PiBoardIteration.create!(program_increment_id: pi.id, name: name, position: position,
                             start_date: from, end_date: to)
  end

  def create_team(name, position)
    group = Group.create!(name: name)
    PiBoardTeam.create!(project_id: 1, group_id: group.id, position: position)
  end

  def place(issue, pi, team: nil, iteration: nil)
    PiBoardPlacement.create!(issue_id: issue.id, program_increment_id: pi.id,
                             team_id: team&.id, iteration_id: iteration&.id)
  end

  def build_board
    pi = create_pi('PI Current', today - 10, today + 40)
    PiSetup.new(pi,
                create_iteration(pi, 'Iteration 1', 1, today - 10, today + 4),
                create_iteration(pi, 'Iteration 2', 2, today + 5, today + 19),
                create_team('Team Alpha', 1),
                create_team('Team Beta', 2))
  end

  def grant_edit
    Role.find(1).add_permission!(:edit_program_board)
  end

  def count_queries
    count = 0
    callback = lambda do |_name, _start, _finish, _id, payload|
      count += 1 unless payload[:name] == 'SCHEMA' || payload[:cached]
    end
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { yield }
    count
  end

  # --- Zugriff ---

  def test_show_accepts_project_identifier
    get :show, params: { project_id: 'ecookbook' }

    assert_response :success
  end

  # --- PB-104: PI-Selector ---

  def test_show_without_program_increments_renders_empty_state
    board_get

    assert_response :success
    assert_select 'p.nodata', 1
    assert_select '.pi-board', 0
  end

  def test_show_lists_all_program_increments_in_selector
    create_pi('PI Past', today - 100, today - 50)
    create_pi('PI Current', today - 10, today + 40)
    create_pi('PI Future', today + 60, today + 100)

    board_get

    assert_response :success
    assert_select 'select#pi_id option', 3
  end

  def test_show_selects_current_program_increment
    create_pi('PI Past', today - 100, today - 50)
    create_pi('PI Current', today - 10, today + 40)
    create_pi('PI Future', today + 60, today + 100)

    board_get

    assert_select 'select#pi_id option[selected]', 1
    assert_select 'select#pi_id option[selected]', text: /PI Current/
  end

  def test_show_selects_next_upcoming_program_increment_when_none_is_current
    create_pi('PI Past', today - 100, today - 50)
    create_pi('PI Later', today + 120, today + 160)
    create_pi('PI Next', today + 20, today + 60)

    board_get

    assert_select 'select#pi_id option[selected]', text: /PI Next/
  end

  def test_show_with_only_past_program_increments_renders_empty_state
    create_pi('PI Past', today - 100, today - 50)

    board_get

    assert_response :success
    assert_select '.pi-board', 0
    assert_select 'p.nodata', 1
  end

  def test_show_uses_requested_program_increment
    past = create_pi('PI Past', today - 100, today - 50)
    create_iteration(past, 'Past Iteration', 1, today - 100, today - 87)
    current = create_pi('PI Current', today - 10, today + 40)
    create_iteration(current, 'Current Iteration', 1, today - 10, today + 3)

    board_get(pi_id: past.id)

    assert_select 'select#pi_id option[selected]', text: /PI Past/
    assert_select '.pi-board__header strong', text: 'Past Iteration'
    assert_select '.pi-board__header strong', text: 'Current Iteration', count: 0
  end

  def test_show_ignores_program_increment_of_another_project
    create_pi('PI Current', today - 10, today + 40)
    foreign = create_pi('PI Foreign', today - 10, today + 40, project_id: 2)

    board_get(pi_id: foreign.id)

    assert_response :success
    assert_select 'select#pi_id option', 1
    assert_select 'select#pi_id option[selected]', text: /PI Current/
  end

  # --- PB-204: Iterationen und Unplanned ---

  def test_show_renders_iterations_in_order_with_dates_and_unplanned_column
    setup_data = build_board

    board_get

    headers = css_select('.pi-board__header strong').map { |n| n.text.strip }
    assert_equal ['Iteration 1', 'Iteration 2', l(:label_pi_board_unplanned)], headers

    first = setup_data.first_iteration
    second = setup_data.second_iteration
    assert_select '.pi-board__header span',
                  text: "#{format_date(first.start_date)} \u2013 #{format_date(first.end_date)}"
    assert_select '.pi-board__header span',
                  text: "#{format_date(second.start_date)} \u2013 #{format_date(second.end_date)}"
  end

  def test_show_column_count_follows_the_iterations
    pi = create_pi('PI Current', today - 10, today + 40)
    4.times { |i| create_iteration(pi, "It #{i + 1}", i + 1, today + i, today + i + 1) }

    board_get

    # 4 Iterationen + Unplanned
    assert_select ".pi-board[style*='--pi-board-columns: 5']", 1
  end

  # --- PB-103: Teams als Zeilen ---

  def test_show_renders_one_row_per_team_plus_a_row_without_team
    build_board

    board_get

    rows = css_select('.pi-board__team').map { |n| n.text.strip }
    assert_equal ['Team Alpha', 'Team Beta', l(:label_pi_board_no_team)], rows
    # (2 Teams + Zeile ohne Team) x (2 Iterationen + Unplanned)
    assert_select '.pi-cell', 9
  end

  # --- Karten in den Zellen ---

  def test_show_places_issue_in_its_team_and_iteration_cell
    setup_data = build_board
    grant_edit
    place(Issue.find(1), setup_data.pi, team: setup_data.alpha, iteration: setup_data.second_iteration)

    board_get

    assert_select ".pi-card[data-issue-id='1']", 1
    assert_select ".pi-cell[data-team-id='#{setup_data.alpha.id}']" \
                  "[data-iteration-id='#{setup_data.second_iteration.id}'] .pi-card[data-issue-id='1']", 1
  end

  def test_show_places_issue_without_iteration_in_unplanned_cell_of_its_team
    setup_data = build_board
    grant_edit
    place(Issue.find(1), setup_data.pi, team: setup_data.beta)

    board_get

    assert_select ".pi-cell[data-team-id='#{setup_data.beta.id}'][data-iteration-id=''] " \
                  ".pi-card[data-issue-id='1']", 1
  end

  def test_show_puts_open_issue_without_placement_in_cell_without_team
    build_board
    grant_edit

    board_get

    assert_select ".pi-cell[data-team-id=''][data-iteration-id=''] .pi-card[data-issue-id='1']", 1
  end

  def test_show_hides_closed_issue_without_placement
    build_board
    Issue.where(id: 1).update_all(status_id: IssueStatus.where(is_closed: true).first.id)

    board_get

    assert_select ".pi-card[data-issue-id='1']", 0
  end

  def test_show_displays_closed_issue_with_placement
    setup_data = build_board
    Issue.where(id: 1).update_all(status_id: IssueStatus.where(is_closed: true).first.id)
    place(Issue.find(1), setup_data.pi, team: setup_data.alpha, iteration: setup_data.first_iteration)

    board_get

    assert_select ".pi-card[data-issue-id='1']", 1
  end

  def test_show_does_not_leak_a_mismatched_team_or_iteration_of_another_pi
    setup_data = build_board
    other = create_pi('PI Other', today + 100, today + 170)
    other_iteration = create_iteration(other, 'Foreign Iteration', 1, today + 100, today + 113)
    grant_edit
    # Platzierung zeigt auf eine Iteration eines anderen PI -> nur Unplanned des Teams
    PiBoardPlacement.new(issue_id: 1, program_increment_id: setup_data.pi.id,
                         team_id: setup_data.alpha.id, iteration_id: other_iteration.id).save!(validate: false)

    board_get

    assert_response :success
    assert_select ".pi-cell[data-team-id='#{setup_data.alpha.id}'][data-iteration-id=''] " \
                  ".pi-card[data-issue-id='1']", 1
  end

  # --- Berechtigungen und private Issues ---

  def test_show_hides_private_issue_from_user_without_access
    build_board
    issue = Issue.find(1)
    Issue.where(id: 1).update_all(is_private: true, assigned_to_id: nil)
    Role.find(2).add_permission!(:view_program_board)
    @request.session[:user_id] = 3 # dlopper, Developer in Projekt 1

    board_get

    assert_response :success
    assert_select ".pi-card[data-issue-id='1']", 0
    assert_not_includes response.body, issue.subject
  end

  def test_show_displays_private_issue_to_user_with_access
    build_board
    Issue.where(id: 1).update_all(is_private: true)

    board_get

    assert_select ".pi-card[data-issue-id='1']", 1
  end

  def test_cards_are_not_draggable_without_edit_permission
    build_board

    board_get

    assert_select ".pi-card[draggable='false']", minimum: 1
    assert_select ".pi-card[draggable='true']", 0
    assert_select '.pi-cell[data-drop-target]', 0
  end

  def test_cards_are_draggable_with_edit_permission
    build_board
    grant_edit

    board_get

    assert_select ".pi-card[draggable='true']", minimum: 1
    assert_select '.pi-cell[data-drop-target]', minimum: 1
  end

  # --- Performance: keine N+1-Abfragen ---

  def test_number_of_queries_does_not_grow_with_the_number_of_issues
    setup_data = build_board
    3.times do |i|
      place(Issue.generate!(project_id: 1, subject: "Few #{i}"), setup_data.pi,
            team: setup_data.alpha, iteration: setup_data.first_iteration)
    end
    board_get # Warm-up (Einstellungen, Caches)
    few = count_queries { board_get }

    20.times do |i|
      place(Issue.generate!(project_id: 1, subject: "Many #{i}"), setup_data.pi,
            team: setup_data.beta, iteration: setup_data.second_iteration)
    end
    many = count_queries { board_get }

    assert_operator many, :<=, few + 3,
                    "Abfragen wachsen mit der Kartenzahl: #{few} -> #{many}"
  end
end