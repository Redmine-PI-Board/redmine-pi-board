# frozen_string_literal: true

require_relative '../support/pi_board_system_case'
require_relative '../support/pi_board_people_support'

# The people view in the browser: a lane per person under their team, moving cards between lanes, and the lane filter.
class BoardLanesSystemTest < PiBoardSystemCase
  include PiBoardPeopleSupport

  # The board with a lane per person: Anna in Alpha, Bob in Beta.
  def with_people_board(extra: {})
    with_backlog_board do |board|
      with_people(board, 'Alpha', 'Beta', extra: extra) { |anna, bob| yield board, anna, bob }
    end
  end

  def card_ids(selector) = all("#{selector} .pi-card").pluck('data-issue-id').map(&:to_i)

  # The names of the team headers and lanes, top to bottom.
  def row_labels = all('.pi-board__team-header .pi-board__team-label, .pi-board__lane .pi-board__team-label').map(&:text)

  def test_the_people_view_shows_a_lane_per_person_under_their_team_with_the_teams_load
    with_people_board(extra: { 'tracker_roles' => { '1' => 'task', '2' => 'feature', '3' => 'absence' } }) do |board, anna, bob|
      board.project.trackers << Tracker.find(3)
      Issue.generate!(project: board.project, tracker_id: 3, assigned_to: anna, start_date: '2026-11-17', due_date: '2026-11-18')
      PiBoardCapacity.create!(user_id: anna.id, version: board.version(1), days: 2)
      sell = board.task(iteration: 1, team: 'Alpha', assignee: anna, rank: 2000, estimate: 4, subject: 'Sell the bread')
      bake = board.task(iteration: 1, team: 'Alpha', assignee: anna, rank: 1000, estimate: 4, subject: 'Bake the bread')
      loose = board.task(iteration: 1, team: 'Alpha', estimate: 4, subject: 'Nobody yet')
      open_board(board)

      assert_selector '.pi-board-lane-switch a.selected', text: 'People'
      assert_equal ['Alpha', anna.name, I18n.t(:label_pi_board_unassigned), 'Beta', bob.name], row_labels
      team_load = ".pi-board__team-load[data-team-id='Alpha'][data-iteration-id='#{board.version(1).id}'] .pi-cell__load"
      assert_selector team_load, text: %r{\A1.5 / 2 d}
      assert_equal [bake.id, sell.id], card_ids(lane_cell(anna, board.version(1)))
      assert_equal [loose.id], card_ids(lane_cell(nil, board.version(1)))
      assert_selector "#{lane_cell(anna, board.version(2))} .pi-absence"
      assert_no_selector "#{lane_cell(anna, board.version(1))} .pi-absence"

      click_link 'Teams'
      assert_selector '.pi-board-lane-switch a.selected', text: 'Teams'
      assert_no_selector '.pi-board__team-header'
      assert_equal %w[Alpha Beta], all('#pi-board .pi-board__team .pi-board__team-label').map(&:text)
      assert_equal [bake.id, sell.id, loose.id],
                   card_ids(".pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(1).id}']")
    end
  end

  # A drop on another person's lane, also an empty one, gives the card that person, their team and the column's
  # iteration; a task of the PI backlog is planned the same way.
  def test_a_card_dropped_on_a_persons_lane_gets_that_person_their_team_and_the_iteration
    with_people_board do |board, anna, bob|
      task = board.task(iteration: 1, team: 'Alpha', assignee: anna, subject: 'Bake the bread')
      unplanned = board.task(subject: 'Plan me')
      open_board(board)
      within(lane_cell(bob, board.version(2))) { assert_no_selector '.pi-card' } # Bob's lane is there and empty

      drag(task, "#{lane_cell(bob, board.version(2))} .pi-cell__cards")

      assert_selector "#{lane_cell(bob, board.version(2))} .pi-card[data-issue-id='#{task.id}']"
      assert_no_selector '.pi-card--saving'
      task.reload
      assert_equal [bob.id, 'Beta', board.version(2).id],
                   [task.assigned_to_id, task.custom_field_value(board.team_field), task.fixed_version_id]

      find('#pi-side-tab-unplanned').click
      drag(find("#pi-backlog .pi-card[data-issue-id='#{unplanned.id}']"), "#{lane_cell(anna, board.version(1))} .pi-cell__cards")

      assert_selector "#{lane_cell(anna, board.version(1))} .pi-card[data-issue-id='#{unplanned.id}']"
      assert_no_selector '.pi-card--saving'
      unplanned.reload
      assert_equal [anna.id, 'Alpha', board.version(1).id],
                   [unplanned.assigned_to_id, unplanned.custom_field_value(board.team_field), unplanned.fixed_version_id]
      assert_equal 1, unplanned.journals.count
    end
  end

  # Carl has a lane in Alpha but a role that takes no issues.
  def test_a_move_to_a_person_who_cannot_be_assigned_is_refused_with_a_message
    with_people_board do |board, anna, _bob|
      carl = User.generate!(firstname: 'Carl', lastname: 'Viewer')
      User.add_to_project(carl, board.project, Role.generate!(assignable: false, permissions: [:view_issues]))
      carl.update!(custom_field_values: { UserCustomField.find_by!(name: 'Team').id.to_s => 'Alpha' })
      task = board.task(iteration: 1, team: 'Alpha', assignee: anna)
      open_board(board)

      drag(task, "#{lane_cell(carl, board.version(2))} .pi-cell__cards")

      assert_selector '.pi-board-message', visible: true, text: I18n.t(:text_pi_board_assignee_forbidden, name: carl.name)
      assert_selector "#{lane_cell(anna, board.version(1))} .pi-card[data-issue-id='#{task.id}']"
      assert_no_selector "#{lane_cell(carl, board.version(2))} .pi-card"
      task.reload
      assert_equal [anna.id, board.version(1).id], [task.assigned_to_id, task.fixed_version_id]
    end
  end

  # The lane filter hides the other lanes only: what others change still arrives, it survives a reload, and
  # "Show all lanes" brings the others back.
  def test_the_lane_filter_shows_only_the_chosen_lanes_until_all_are_shown_again
    with_people_board do |board, anna, bob|
      mine = board.task(iteration: 1, team: 'Alpha', assignee: anna, subject: 'Bake the bread')
      board.task(iteration: 1, team: 'Beta', assignee: bob, subject: 'Sell the bread')
      open_board(board, people: [anna.id])

      assert_equal ['Alpha', anna.name], row_labels
      assert_equal board.pi.iterations.map(&:name), all('.pi-board__header strong').map(&:text)

      # Changes by others: a new subject in the shown lane and a new task in the PI backlog.
      mine.reload.update!(subject: 'Bake the rolls')
      added = board.task(subject: 'Added by someone else')
      refresh
      assert_selector "#{lane_cell(anna, board.version(1))} .pi-card__subject", text: 'Bake the rolls'
      find('#pi-side-tab-unplanned').click
      assert_selector "#pi-backlog .pi-card[data-issue-id='#{added.id}']"

      visit current_url
      assert_equal ['Alpha', anna.name], row_labels
      assert_includes current_url, "people%5B%5D=#{anna.id}"

      click_link 'Show all lanes'
      assert_equal ['Alpha', anna.name, 'Beta', bob.name], row_labels
    end
  end

  # The iteration headers, the team's line and the person's name stay in view while the board scrolls both ways.
  def test_the_headers_stay_in_view_while_the_board_scrolls_both_ways
    with_people_board do |board, anna, _bob|
      30.times { board.task(iteration: 1, team: 'Alpha', assignee: anna) }
      # A third iteration makes the board wider than its box beside the side panel.
      Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::PI}-I3", status: 'open', effective_date: Date.new(2026, 12, 11))
      open_board(board)
      find('.pi-cell__more').click # all 30 cards: the lane is taller than the board
      execute_script("const b = document.getElementById('pi-board'); b.scrollTop = 400; b.scrollLeft = b.scrollWidth;")
      edges = lambda do |selector|
        evaluate_script("(() => { const r = document.querySelector(\"#{selector}\").getBoundingClientRect(); " \
                        'return [r.top, r.left]; })()')
      end
      board_top, board_left = edges.call('#pi-board')

      assert_operator evaluate_script("document.getElementById('pi-board').scrollTop"), :>, 0
      assert_operator evaluate_script("document.getElementById('pi-board').scrollLeft"), :>, 0
      assert_in_delta board_top, edges.call('.pi-board__header').first, 2, 'the iteration header stays on top'
      assert_in_delta board_left, edges.call('.pi-board__lane').last, 2, 'the person stays on the left'
      team_top, team_left = edges.call('.pi-board__team-header')
      assert_in_delta board_left, team_left, 2, 'the team stays on the left'
      assert_operator team_top, :>=, board_top
      assert_operator team_top, :<, board_top + 120, 'the team stays under the iteration header'
      lane_top = edges.call('.pi-board__lane .pi-board__team-name').first
      assert_operator lane_top, :>=, team_top
      assert_operator lane_top, :<, board_top + 160, 'the person stays under the team'
    end
  end
end
