# frozen_string_literal: true

require_relative '../../support/pi_board_system_case'
require_relative '../../support/pi_board_scenario_steps'

# The Scrum Master's morning before Iteration Planning: Tom opens the spillover review of the iteration
# that has just ended and carries the unfinished work over, so that each spillover gets a task for the
# same person in the next iteration. The train either moves the task itself or closes it and continues
# it in a follow-up task; one journey per way.
class SpilloverReviewScenarioTest < PiBoardSystemCase
  include PiBoardScenarioSteps

  def test_the_scrum_master_carries_a_spillover_over_by_moving_the_task
    travel_to Time.zone.local(2026, 11, 16, 9) # the first iteration ended on Friday, 13.11.
    with_backlog_board do |board|
      with_remaining_estimate(board) do |remaining|
        # Given the first iteration has ended with two unfinished tasks of Lea and Nico and a finished one
        lea, nico, tom, dough, glaze, done = iteration_with_spillovers(board, remaining)

        # When Tom opens the spillover review from the board
        open_board(board, user: tom)
        open_spillover_review

        # Then it shows the iteration that ended, with the unfinished tasks and their remaining estimates
        assert_equal board.version(1).id.to_s, find('#iteration').value
        assert_spillover(dough, lea, estimate: '2 d', remaining: '1 d')
        assert_spillover(glaze, nico, estimate: '1 d', remaining: '0.5 d')
        assert_no_selector "tr[data-issue-id='#{done.id}']"

        # When he carries Lea's task over
        carry_over(dough, to: board.version(2))

        # Then the review confirms it and lists only Nico's task
        assert_selector '#flash_notice', exact_text: "##{dough.id} was carried over to #{board.version(2).name}."
        assert_no_selector "tr[data-issue-id='#{dough.id}']"
        assert_selector "tr[data-issue-id='#{glaze.id}']"

        # And the board shows the same task in the next iteration, counted with its remaining estimate
        within('#content .contextual') { click_link 'Program board' }
        within(card_in('Alpha', board.version(2), dough)) do
          assert_selector '.pi-card__estimate', exact_text: '1 / 2 d'
          assert_selector '.pi-card__assignee', exact_text: 'LB'
        end
        # And in Redmine it is the same issue, still Lea's, now in the next iteration, changed by Tom
        assert_redmine_shows(dough, 'Target version' => board.version(2).name, 'Assignee' => lea.name, 'Status' => 'New')
        assert_changed_by(tom, "Target version changed from #{board.version(1).name} to #{board.version(2).name}")
      end
    end
  end

  def test_the_scrum_master_carries_a_spillover_over_as_a_follow_up_task
    travel_to Time.zone.local(2026, 11, 16, 9) # the first iteration ended on Friday, 13.11.
    closed = IssueStatus.find_by!(name: 'Closed')
    with_backlog_board do |board|
      # Given the train carries spillovers over as follow-up tasks
      settings = { 'carry_over_mode' => 'follow_up', 'carry_over_close_status_id' => closed.id.to_s }
      with_remaining_estimate(board, settings) do |remaining|
        # And the first iteration has ended with unfinished tasks of Lea and Nico
        lea, nico, tom, dough, glaze, = iteration_with_spillovers(board, remaining)

        # When Tom opens the spillover review and carries Lea's task over, confirming the follow-up task
        open_board(board, user: tom)
        open_spillover_review
        assert_spillover(dough, lea, estimate: '2 d', remaining: '1 d')
        message = accept_confirm { carry_over(dough, to: board.version(2)) }

        # Then the review asked first, and confirms the follow-up task
        assert_equal "Close ##{dough.id} in its iteration and create a follow-up task in #{board.version(2).name}?", message
        follow_up = wait_for { Issue.find_by(subject: 'Bake the dough (continued)') }
        assert_selector '#flash_notice',
                        exact_text: "##{dough.id} was closed and continues as ##{follow_up.id} in #{board.version(2).name}."
        assert_no_selector "tr[data-issue-id='#{dough.id}']"
        assert_spillover(glaze, nico, estimate: '1 d', remaining: '0.5 d')

        # And the board shows the follow-up task in the next iteration with the remaining estimate as its
        # estimate, and the closed task where the work was done
        within('#content .contextual') { click_link 'Program board' }
        within(card_in('Alpha', board.version(2), follow_up)) do
          assert_selector '.pi-card__estimate', exact_text: '1 d'
          assert_selector '.pi-card__assignee', exact_text: 'LB'
        end
        within(card_in('Alpha', board.version(1), dough)) { assert_selector '.pi-card__status', exact_text: 'Closed' }

        # And Redmine has a new task for Lea in the next iteration, under the same feature, added by Tom,
        # linked to the old one
        assert_redmine_shows(follow_up, 'Target version' => board.version(2).name, 'Assignee' => lea.name, 'Estimated time' => '8:00 h',
                             'Team' => 'Alpha')
        assert_selector '.author', text: "Added by #{tom.name}"
        assert_selector '.parent', exact_text: "Feature request ##{dough.parent_id}"
        assert_selector '#relations', text: /Has duplicate.*##{dough.id}/
        # And the old task is closed in its iteration, by Tom
        assert_redmine_shows(dough, 'Target version' => board.version(1).name, 'Status' => 'Closed')
        assert_changed_by(tom, 'Status changed from New to Closed')
      end
    end
  end

  private

  # The first iteration of team Alpha at its end: Lea's and Nico's tasks unfinished, with their
  # remaining estimates, and a finished one.
  def iteration_with_spillovers(board, remaining)
    lea = person(board, 'Lea Brunner', 'Team member')
    nico = person(board, 'Nico Frei', 'Team member')
    tom = person(board, 'Tom Huber', 'Scrum Master')
    feature = board.feature(subject: 'Gipfeli app')
    dough = board.task(parent: feature, iteration: 1, team: 'Alpha', subject: 'Bake the dough', assignee: lea, estimate: 16)
    glaze = board.task(parent: feature, iteration: 1, team: 'Alpha', subject: 'Glaze the gipfeli', assignee: nico, estimate: 8)
    done = board.task(parent: feature, iteration: 1, team: 'Alpha', subject: 'Buy flour', assignee: nico, estimate: 4, closed: true)
    [[dough, '8'], [glaze, '4']].each { |task, hours| task.reload.update!(custom_field_values: { remaining.id.to_s => hours }) }
    [lea, nico, tom, dough, glaze, done]
  end

  def open_spillover_review
    find('.pi-menu--more summary').click
    within('.pi-menu--more') { click_link 'Spillovers' }
    assert_selector 'h2', exact_text: 'Spillover review'
  end

  def assert_spillover(task, person, estimate:, remaining:)
    within("table.pi-spillovers[data-team-id='Alpha'] tr[data-issue-id='#{task.id}']") do
      assert_selector '.subject', exact_text: task.subject
      assert_selector '.assigned_to', exact_text: person.name
      assert_selector '.status', exact_text: 'New'
      assert_selector '.pi-spillovers__estimate', exact_text: estimate
      assert_selector '.pi-spillovers__remaining', exact_text: remaining
    end
  end

  def carry_over(task, to:)
    within("tr[data-issue-id='#{task.id}']") { click_button "Carry over to #{to.name}" }
  end
end
