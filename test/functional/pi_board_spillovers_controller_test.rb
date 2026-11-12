require_relative '../support/pi_board_backlog_board'

# PB-701: the spillover review of an iteration.
class PiBoardSpilloversControllerTest < Redmine::ControllerTest
  include PiBoardBacklogSupport

  # Iteration 1 of the board ends on 13 November 2026, iteration 2 on 27 November.
  def setup
    @request.session[:user_id] = 1
  end

  def show(board, params = {})
    travel_to(Time.zone.local(2026, 11, 20)) do
      get :show, params: { project_id: board.project.id }.merge(params)
    end
  end

  def test_lists_the_open_tasks_of_the_iteration_that_ended_last_by_team
    with_backlog_board do |board|
      feature = board.feature(subject: 'Checkout')
      anna = board.member
      alpha = board.task(parent: feature, subject: 'Pay by card', iteration: 1, team: 'Alpha', assignee: anna, estimate: 12)
      beta = board.task(subject: 'Receipt', iteration: 1, team: 'Beta')
      closed = board.task(iteration: 1, team: 'Alpha', closed: true)
      later = board.task(iteration: 2, team: 'Alpha')
      unplanned = board.task(team: 'Alpha')

      show(board)

      assert_response :success
      assert_select "select#iteration option[selected][value='#{board.version(1).id}']"
      assert_select 'h3.pi-spillovers__team', text: 'Alpha'
      assert_select 'h3.pi-spillovers__team', text: 'Beta'
      assert_select "table.pi-spillovers[data-team-id='Alpha'] tr.pi-spillovers__task[data-issue-id='#{alpha.id}']" do
        assert_select 'td.subject', text: 'Pay by card'
        assert_select 'td.pi-spillovers__feature a', text: "##{feature.id} Checkout"
        assert_select 'td.assigned_to', text: anna.name
        assert_select 'td.status', text: alpha.status.name
        assert_select 'td.pi-spillovers__estimate', text: '1.5 d'
      end
      assert_select "table.pi-spillovers[data-team-id='Beta'] tr[data-issue-id='#{beta.id}']"
      [closed, later, unplanned].each { |task| assert_select "tr[data-issue-id='#{task.id}']", 0 }
    end
  end

  def test_another_iteration_can_be_chosen
    with_backlog_board do |board|
      later = board.task(iteration: 2, team: 'Alpha')

      show(board, iteration: board.version(2).id)

      assert_select "tr[data-issue-id='#{later.id}']"
    end
  end

  def test_says_so_when_no_iteration_has_ended
    with_backlog_board do |board|
      travel_to(Time.zone.local(2026, 11, 3)) { get :show, params: { project_id: board.project.id } }

      assert_response :success
      assert_select 'p.nodata', text: /No iteration has ended yet/
    end
  end

  def test_says_so_when_nothing_spilled_over
    with_backlog_board do |board|
      show(board)

      assert_select 'p.nodata', text: /No unfinished tasks/
    end
  end

  def test_without_a_remaining_estimate_field_a_notice_points_to_the_settings
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')

      show(board)

      assert_select '#pi-board-remaining-estimate-missing a[href=?]', '/settings/plugin/redmine_pi_board'
      assert_select 'th', text: 'Remaining estimate', count: 0
    end
  end

  def test_shows_the_remaining_estimate_in_days
    with_backlog_board do |board|
      field = IssueCustomField.create!(name: 'Remaining', field_format: 'float', is_for_all: true, trackers: Tracker.all)
      task = board.task(iteration: 1, team: 'Alpha', estimate: 16)
      task.update!(custom_field_values: { field.id => '4' })

      with_settings(plugin_redmine_pi_board: board.settings.merge('remaining_estimate_field_id' => field.id.to_s)) do
        show(board)
      end

      assert_select '#pi-board-remaining-estimate-missing', 0
      assert_select "tr[data-issue-id='#{task.id}'] td.pi-spillovers__remaining", text: '0.5 d'
    end
  end

  def test_read_only_users_may_review
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      show(board)

      assert_response :success
      assert_select "tr[data-issue-id='#{task.id}']"
    end
  end

  def test_needs_the_board_permission
    with_backlog_board do |board|
      @request.session[:user_id] = board.user_with(:view_issues).id

      show(board)

      assert_response :forbidden
    end
  end

  def test_the_board_links_to_the_review
    with_backlog_board do |board|
      @controller = ProgramBoardsController.new
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '.contextual a[href=?]', "/projects/#{board.project.identifier}/program_board/spillovers"
    end
  end
end
