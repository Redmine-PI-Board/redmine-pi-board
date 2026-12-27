# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'

# The spillover review of an iteration.
class PiBoardSpilloversControllerTest < Redmine::ControllerTest
  include PiBoardDataSupport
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

  def test_each_task_links_to_its_issue
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')

      show(board)

      assert_select 'table.pi-spillovers th', text: '#'
      assert_select "tr[data-issue-id='#{task.id}'] td.id a[href=?]", "/issues/#{task.id}", text: "##{task.id}"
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

  def test_shows_redmines_estimated_remaining_time_in_days
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', estimate: 16)
      task.update!(done_ratio: 25)

      with_settings(plugin_redmine_pi_board: board.settings.merge('remaining_estimate_field_id' => 'estimated_remaining_hours')) do
        show(board)
      end

      assert_select '#pi-board-remaining-estimate-missing', 0
      assert_select "tr[data-issue-id='#{task.id}'] td.pi-spillovers__remaining", text: '1.5 d'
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

  # --- Carry over ---

  # json: as the board asks, by the Accept header (a .json address would be an API request).
  def carry_over(board, task, json: false, **params)
    @request.accept = 'application/json' if json
    travel_to(Time.zone.local(2026, 11, 20)) do
      post :carry_over, params: { project_id: board.project.id, card_id: task.id }.merge(params)
    end
  end

  # A "Remaining estimate" field and the board's settings with it.
  def remaining_field(board)
    field = IssueCustomField.create!(name: 'Remaining', field_format: 'float', is_for_all: true, trackers: Tracker.all)
    [field, board.settings.merge('remaining_estimate_field_id' => field.id.to_s)]
  end

  # The load text of a team's cell in iteration 1 or 2, in the board's data.
  def load_of(board, team, number)
    cells_data.find { |cell| cell['team_id'] == team && cell['iteration_id'] == board.version(number).id.to_s }['load']['text']
  end

  def test_carrying_over_changes_only_the_iteration_as_a_redmine_change
    with_backlog_board do |board|
      anna = board.member
      feature = board.feature
      task = board.task(parent: feature, iteration: 1, team: 'Alpha', assignee: anna, estimate: 8)

      carry_over(board, task, lock_version: task.lock_version, iteration: board.version(1).id)

      assert_redirected_to "/projects/#{board.project.identifier}/program_board/spillovers?iteration=#{board.version(1).id}"
      assert_equal "##{task.id} was carried over to #{board.version(2).name}.", flash[:notice]
      task.reload
      assert_equal board.version(2), task.fixed_version
      assert_equal [anna.id, feature.id], [task.assigned_to_id, task.parent_id]
      assert_equal 'Alpha', board.context.team_for(task).name
      assert_equal %w[fixed_version_id], task.journals.last.details.map(&:prop_key)
      assert_equal User.find(1), task.journals.last.user
    end
  end

  # Redmine counts a version's spent time from the issues assigned to it, so the
  # hours follow the task while each entry keeps its date and its issue.
  def test_carrying_over_keeps_the_relations_and_leaves_the_time_entries_as_they_are
    with_backlog_board do |board|
      board.project.enable_module!(:time_tracking)
      anna = board.member
      task = board.task(iteration: 1, team: 'Alpha', assignee: anna, estimate: 16)
      other = board.task(iteration: 1, team: 'Beta')
      relation = IssueRelation.create!(issue_from: task, issue_to: other, relation_type: IssueRelation::TYPE_RELATES)
      entry = TimeEntry.generate!(issue: task, user: anna, spent_on: Date.new(2026, 11, 10), hours: 3)

      carry_over(board, task, lock_version: task.reload.lock_version, iteration: board.version(1).id)

      assert_equal board.version(2), task.reload.fixed_version
      assert_equal [relation], task.relations.to_a
      entry.reload
      assert_equal [task.id, Date.new(2026, 11, 10), 3.0], [entry.issue_id, entry.spent_on, entry.hours]
      assert_equal [0.0, 3.0], [Version.find(board.version(1).id).spent_hours, Version.find(board.version(2).id).spent_hours]
    end
  end

  def test_a_carried_over_task_counts_in_the_target_cell_with_its_remaining_estimate
    with_backlog_board do |board|
      field, settings = remaining_field(board)
      task = board.task(iteration: 1, team: 'Alpha', estimate: 16)
      task.update!(custom_field_values: { field.id => '4' })

      with_settings(plugin_redmine_pi_board: settings) do
        carry_over(board, task, lock_version: task.lock_version)
        board_page(board)
      end

      assert_equal board.version(2), task.reload.fixed_version
      assert_equal '0.5 d', load_of(board, 'Alpha', 2)
      assert_equal [board.version(2).id.to_s, 'Alpha'], cell_of(task).values_at('iteration_id', 'team_id')
    end
  end

  def test_the_last_iteration_of_a_pi_goes_to_the_first_of_the_next_pi
    with_backlog_board do |board|
      next_pi = Version.create!(project: board.project, name: '2026-PI5-I1', status: 'open', effective_date: Date.new(2027, 1, 15))
      task = board.task(iteration: 2, team: 'Alpha')

      carry_over(board, task, json: true)

      assert_response :success
      assert_equal next_pi, task.reload.fixed_version
    end
  end

  def test_without_a_next_iteration_nothing_changes
    with_backlog_board do |board|
      task = board.task(iteration: 2, team: 'Alpha')

      carry_over(board, task, json: true)

      assert_response :unprocessable_content
      assert_equal ['There is no next iteration to carry the task over to.'], response.parsed_body['errors']
      assert_equal board.version(2), task.reload.fixed_version
    end
  end

  def test_done_and_unplanned_tasks_cannot_be_carried_over
    with_backlog_board do |board|
      [board.task(iteration: 1, closed: true), board.task].each do |task|
        carry_over(board, task, json: true)

        assert_response :unprocessable_content
      end
    end
  end

  def test_a_done_task_is_refused_on_the_review_page_too
    with_backlog_board do |board|
      task = board.task(iteration: 1, closed: true)

      carry_over(board, task)

      assert_redirected_to "/projects/#{board.project.identifier}/program_board/spillovers"
      assert_equal 'The task could not be carried over. Reload the page and try again.', flash[:error]
    end
  end

  def test_a_task_that_is_not_on_the_board_is_not_found
    with_backlog_board do |board|
      @request.accept = 'application/json'
      post :carry_over, params: { project_id: board.project.id, card_id: 0 }

      assert_response :not_found
      assert_equal ['The task could not be carried over. Reload the page and try again.'], response.parsed_body['errors']
    end
  end

  def test_the_review_offers_no_carry_over_into_a_locked_iteration
    with_backlog_board do |board|
      board.version(2).update!(status: 'locked')
      task = board.task(iteration: 1, team: 'Alpha')

      show(board)

      assert_select "tr[data-issue-id='#{task.id}']"
      assert_select '.pi-spillovers__carry-over', 0
    end
  end

  def test_a_task_changed_meanwhile_is_refused
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')

      carry_over(board, task, json: true, lock_version: task.lock_version - 1)

      assert_response :conflict
      assert_equal board.version(1), task.reload.fixed_version
    end
  end

  # The second press must not carry the task on to the iteration after the next.
  def test_a_task_carried_over_twice_in_a_row_moves_one_iteration
    with_backlog_board do |board|
      Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::PI}-I3", effective_date: board.version(2).effective_date + 14)
      task = board.task(iteration: 1, team: 'Alpha')
      seen = { lock_version: "#{task.lock_version}-0", iteration: board.version(1).id }

      2.times { carry_over(board, task, json: true, **seen) }

      assert_response :conflict
      assert_equal board.version(2), task.reload.fixed_version
    end
  end

  def test_a_locked_target_iteration_refuses_the_task
    with_backlog_board do |board|
      board.version(2).update!(status: 'locked')
      task = board.task(iteration: 1, team: 'Alpha')

      carry_over(board, task, iteration: board.version(1).id)

      assert_match(/locked/, flash[:error])
      assert_equal board.version(1), task.reload.fixed_version
    end
  end

  def test_without_a_configured_board_nothing_is_carried_over
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')

      with_settings(plugin_redmine_pi_board: {}) do
        carry_over(board, task)

        assert_redirected_to "/projects/#{board.project.identifier}/program_board"

        carry_over(board, task, json: true)

        assert_response :not_found
        assert_equal ['The task could not be carried over. Reload the page and try again.'], response.parsed_body['errors']
      end
      assert_equal board.version(1), task.reload.fixed_version
    end
  end

  def test_carrying_over_needs_edit_program_board
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      @request.session[:user_id] = board.user_with(:view_issues, :edit_issues, :view_program_board).id

      carry_over(board, task, json: true)

      assert_response :forbidden
      assert_equal board.version(1), task.reload.fixed_version
    end
  end

  def test_the_review_offers_carry_over_to_editors_only
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')

      show(board)
      assert_select "tr[data-issue-id='#{task.id}'] form[action='/projects/#{board.project.identifier}/program_board/issues/#{task.id}/carry_over']" do
        assert_select "input[name=lock_version][value='#{task.lock_version}-0']"
        assert_select "input[type=submit][value='Carry over to #{board.version(2).name}']", 1
      end
      assert_select 'th .hidden-for-sighted', text: 'Carry over'

      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id
      show(board)
      assert_select "tr[data-issue-id='#{task.id}']"
      assert_select '.pi-spillovers__carry-over', 0
    end
  end

  def test_the_review_links_to_the_hours_of_the_iteration_by_date_and_by_version
    with_backlog_board do |board|
      show(board)

      path = "/projects/#{board.project.identifier}/time_entries/report"
      assert_select '.pi-spillovers__time a[href^=?]', path, 2
      by_date = css_select('.pi-spillovers__time a').first['href']
      assert_includes CGI.unescape(by_date), 'v[spent_on][]=2026-11-02'
      assert_includes CGI.unescape(by_date), 'v[spent_on][]=2026-11-13'
      assert_includes CGI.unescape(css_select('.pi-spillovers__time a').last['href']),
                      "v[issue.fixed_version_id][]=#{board.version(1).id}"
      assert_select '.pi-spillovers__time em', text: /By date/
    end
  end

  def board_page(board)
    @controller = ProgramBoardsController.new
    travel_to(Time.zone.local(2026, 11, 20)) do
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
    end
  end

  def test_open_cards_of_an_ended_iteration_offer_carry_over_on_the_board
    with_backlog_board do |board|
      spillover = board.task(iteration: 1, team: 'Alpha')
      done = board.task(iteration: 1, team: 'Alpha', closed: true)
      running = board.task(iteration: 2, team: 'Alpha')

      board_page(board)

      carry_over = card_data(spillover)['carry_over']
      assert_equal board.version(1).id, carry_over['iteration_id']
      assert_equal "/projects/#{board.project.identifier}/program_board/issues/#{spillover.id}/carry_over", card_url('carry_over', spillover)
      assert_match(/#{board.version(2).name}/, carry_over['text'])
      assert_nil card_data(done)['carry_over']
      assert_nil card_data(running)['carry_over'], 'its iteration has not ended'
      assert_select "script[src*='pi_board_carry_over']", 1
    end
  end

  def test_read_only_boards_offer_no_carry_over
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      board_page(board)

      assert card_data(task)
      assert_nil card_data(task)['carry_over']
    end
  end

  # With the carry-over mode "follow-up", the task is closed in its iteration
  # and continues as a new task in the next one.
  def follow_up_mode(board, status: IssueStatus.where(is_closed: true).first, &)
    with_settings(plugin_redmine_pi_board: board.settings.merge('carry_over_mode' => 'follow_up',
                                                                'carry_over_close_status_id' => status&.id.to_s), &)
  end

  def test_a_follow_up_task_continues_the_spillover_in_the_next_iteration
    with_backlog_board do |board|
      anna = board.member
      feature = board.feature
      task = board.task(parent: feature, subject: 'Pay by card', iteration: 1, team: 'Alpha', assignee: anna, estimate: 12)
      closed = IssueStatus.where(is_closed: true).first

      follow_up_mode(board) { carry_over(board, task, lock_version: task.lock_version, iteration: board.version(1).id) }

      follow_up = Issue.where(parent_id: feature.id).where.not(id: task.id).last
      assert_equal "##{task.id} was closed and continues as ##{follow_up.id} in #{board.version(2).name}.", flash[:notice]
      assert_equal 'Pay by card (continued)', follow_up.subject
      assert_equal [anna.id, board.version(2).id, 12.0], [follow_up.assigned_to_id, follow_up.fixed_version_id, follow_up.estimated_hours]
      assert_equal 'Alpha', board.context.team_for(follow_up).name
      task.reload
      assert_equal [closed, board.version(1)], [task.status, task.fixed_version], 'the task stays in its iteration, closed'
      relation = IssueRelation.find_by(issue_from_id: task.id, issue_to_id: follow_up.id)
      assert_equal IssueRelation::TYPE_DUPLICATES, relation.relation_type
      assert_equal User.find(1), task.journals.last.user
    end
  end

  def test_the_follow_up_is_estimated_with_the_remaining_estimate_and_the_spent_time_stays
    with_backlog_board do |board|
      board.project.enable_module!(:time_tracking)
      field, settings = remaining_field(board)
      anna = board.member
      task = board.task(iteration: 1, team: 'Alpha', assignee: anna, estimate: 16)
      task.update!(custom_field_values: { field.id => '4' })
      entry = TimeEntry.generate!(issue: task, user: anna, spent_on: Date.new(2026, 11, 10), hours: 12)

      with_settings(plugin_redmine_pi_board: settings.merge('carry_over_mode' => 'follow_up',
                                                            'carry_over_close_status_id' => IssueStatus.where(is_closed: true).first.id.to_s)) do
        carry_over(board, task, lock_version: task.reload.lock_version, iteration: board.version(1).id)
        board_page(board)
      end

      follow_up = IssueRelation.find_by!(issue_from_id: task.id).issue_to
      assert_in_delta 4.0, follow_up.estimated_hours
      assert_equal '0.5 d', load_of(board, 'Alpha', 2)
      assert_equal [task.id, board.version(1).id], [entry.reload.issue_id, task.reload.fixed_version_id]
      assert_equal [12.0, 0.0], [Version.find(board.version(1).id).spent_hours, Version.find(board.version(2).id).spent_hours]
    end
  end

  # The relation is in the history of both issues, as from
  # Redmine's own relation form.
  def test_the_relation_to_the_follow_up_is_in_both_histories
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', estimate: 8)
      follow_up_mode(board) { carry_over(board, task, json: true) }

      follow_up = IssueRelation.find_by!(issue_from_id: task.id).issue_to
      [[task, follow_up.id], [follow_up, task.id]].each do |issue, other|
        details = JournalDetail.where(journal_id: issue.journals.select(:id), property: 'relation')
        assert_equal [other.to_s], details.pluck(:value), "relation in the history of ##{issue.id}"
      end
    end
  end

  def test_the_follow_up_is_no_dependency
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', estimate: 8)
      follow_up_mode(board) { carry_over(board, task, json: true) }

      assert_response :success
      assert_empty board.grid.dependencies.all
    end
  end

  def test_without_a_closed_status_nothing_is_created_or_closed
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', estimate: 8)

      assert_no_difference('Issue.count') do
        follow_up_mode(board, status: nil) { carry_over(board, task, json: true) }
      end
      assert_response :unprocessable_content
      assert_match(/No closed status/, response.parsed_body['errors'].first)
      assert_not task.reload.closed?
    end
  end

  def test_a_closed_status_the_workflow_does_not_allow_creates_and_closes_nothing
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', estimate: 8)
      done = IssueStatus.create!(name: 'Done without transition', is_closed: true)

      assert_no_difference(%w[Issue.count IssueRelation.count]) do
        follow_up_mode(board, status: done) { carry_over(board, task, json: true) }
      end
      assert_response :unprocessable_content
      assert_match(/does not let you set the status Done without transition/, response.parsed_body['errors'].first)
      assert_not task.reload.closed?
    end
  end

  def test_a_stale_task_creates_no_follow_up
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', estimate: 8)
      stale = task.lock_version
      Issue.where(id: task.id).update_all('lock_version = lock_version + 1')

      assert_no_difference(%w[Issue.count IssueRelation.count]) do
        follow_up_mode(board) { carry_over(board, task, json: true, lock_version: stale) }
      end
      assert_response :conflict
    end
  end

  def test_the_buttons_ask_before_closing_in_follow_up_mode
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', estimate: 8)
      follow_up_mode(board) { show(board) }

      assert_select "form[action$='/issues/#{task.id}/carry_over'] [data-confirm*='create a follow-up task']", 1
    end
  end
end
