# frozen_string_literal: true

require_relative '../../support/pi_board_system_case'
require_relative '../../support/pi_board_scenario_steps'

# PI Planning, a developer's day: team Alpha breaks its PI-Feature down into tasks right in the cells of the
# board, each with its feature, estimate, assignee and iteration, and plans the unfinished task of the last PI
# into the new one. Afterwards Redmine holds the plan: an ordinary issue for every new task, and the spillover
# is still its old issue.
class PiPlanningScenarioTest < PiBoardSystemCase
  include PiBoardScenarioSteps

  def test_a_team_breaks_a_feature_down_into_the_iterations_and_plans_its_spillover
    travel_to Time.zone.local(2026, 10, 28, 9) # PI Planning; the PI starts on 2 November
    with_backlog_board do |board|
      # Given the PI with the feature "Online ordering", not broken down yet
      ordering = board.feature(subject: 'Online ordering', rank: 1000)
      # And the task "Pay by card" of the PI before, not finished in its last iteration
      last_iteration = Version.create!(project: board.project, name: '2026-PI3-I2', status: 'open', effective_date: Date.new(2026, 10, 30))
      anna = person(board, 'Anna Keller', 'Team member')
      checkout = board.feature(subject: 'Checkout', pi: '2026-PI3')
      pay = board.task(parent: checkout, subject: 'Pay by card', team: 'Alpha', assignee: anna, estimate: 8)
      pay.update!(fixed_version: last_iteration)
      i1 = board.version(1)
      i2 = board.version(2)

      # When Anna adds a task in her team's cell of iteration 1 with only a subject
      open_board(board, user: anna)
      open_add_task('Alpha', i1)
      within('#pi-board-cell-task') do
        assert_equal ['Alpha', i1.id.to_s], [find_field('pi-cell-task-team').value, find_field('pi-cell-task-iteration').value]
        fill_in 'pi-cell-task-subject', with: 'Show the menu'
        click_button 'Create task'

        # Then the form refuses it and names each missing field next to it
        assert_selector '.pi-cell-task__error[data-field=feature]', text: I18n.t(:text_pi_board_task_feature_missing)
        assert_selector '.pi-cell-task__error[data-field=days]', text: I18n.t(:text_pi_board_task_days_invalid)
        assert_selector '.pi-cell-task__error[data-field=assignee]', text: I18n.t(:text_pi_board_task_assignee_missing)
      end
      assert_not Issue.exists?(subject: 'Show the menu')

      # When she picks the PI-Feature, enters the estimate, takes the task herself, adds a description and creates it
      within('#pi-board-cell-task') do
        fill_in 'pi-cell-task-feature-query', with: 'ordering'
        select "##{ordering.id} Online ordering", from: 'pi-cell-task-feature'
        fill_in 'pi-cell-task-days', with: '2'
        select anna.name, from: 'pi-cell-task-assignee'
        fill_in 'pi-cell-task-description', with: 'The menu of the day, from the bakery.'
        click_button 'Create task'
      end

      # Then the card is in the cell
      assert_selector "#{cell('Alpha', i1)} .pi-card .pi-card__subject", exact_text: 'Show the menu'
      menu = Issue.find_by!(subject: 'Show the menu')

      # When she adds a second task in iteration 2, without a description, after the first one
      open_add_task('Alpha', i2)
      within('#pi-board-cell-task') do
        select "##{ordering.id} Online ordering", from: 'pi-cell-task-feature'
        fill_in 'pi-cell-task-subject', with: 'Order a croissant'
        fill_in 'pi-cell-task-days', with: '1.5'
        select anna.name, from: 'pi-cell-task-assignee'
        fill_in 'pi-cell-task-pred-query', with: 'menu'
        find('.pi-cell-task__results li', text: "##{menu.id} Show the menu").find('button.pi-cell-task__pick').click
        click_button 'Create task'
      end

      # Then its card is in iteration 2 and waits for the first task
      assert_selector "#{cell('Alpha', i2)} .pi-card .pi-card__subject", exact_text: 'Order a croissant'
      croissant = Issue.find_by!(subject: 'Order a croissant')
      assert_selector "#{cell('Alpha', i2)} .pi-card[data-issue-id='#{croissant.id}'] .pi-card__deps", exact_text: '←1'

      # When she drags the expected spillover from the Unplanned tab into her team's cell of iteration 1
      issues_before = Issue.count
      find('#pi-side-tab-unplanned').click
      assert_selector "#pi-backlog .pi-card--expected-spillover[data-issue-id='#{pay.id}']"
      drag(find("#pi-backlog .pi-card[data-issue-id='#{pay.id}']"), "#{cell('Alpha', i1)} .pi-cell__cards")

      # Then its card is in the cell, no longer marked as expected spillover, and no issue was created for it
      assert_selector "#{cell('Alpha', i1)} .pi-card[data-issue-id='#{pay.id}']"
      assert_no_selector '.pi-card--saving'
      assert_no_selector "#{cell('Alpha', i1)} .pi-card__spillover"
      assert_no_selector "#pi-backlog .pi-card[data-issue-id='#{pay.id}']"
      assert_equal issues_before, Issue.count

      # And the plan check finds nothing: no task without estimate, assignee, PI-Feature or iteration
      assert_selector '#pi-board-findings', exact_text: 'no findings'
      find('#pi-board-findings').click
      assert_no_selector '#pi-board-plan-check .pi-plan-check__check'

      # And Redmine has an ordinary issue for each new task: a child of the feature, in the iteration's version,
      # with its estimated time and assignee, added by Anna; the description where she gave one
      assert_redmine_shows menu, 'Target version' => i1.name, 'Estimated time' => '16:00 h', 'Assignee' => anna.name
      assert_subtask_of ordering
      assert_added_by anna
      assert_selector '#content div.issue.details .description', text: 'The menu of the day, from the bakery.'
      assert_redmine_shows croissant, 'Target version' => i2.name, 'Estimated time' => '12:00 h', 'Assignee' => anna.name
      assert_subtask_of ordering
      assert_added_by anna
      assert_selector '#relations', text: /Follows.*##{menu.id}/m
      # And the spillover is still its old issue, now in iteration 1 of the new PI, moved by Anna
      assert_redmine_shows pay, 'Target version' => i1.name, 'Estimated time' => '8:00 h', 'Assignee' => anna.name
      assert_subtask_of checkout
      assert_changed_by anna, "Target version changed from #{last_iteration.name} to #{i1.name}"
    end
  end

  private

  def open_add_task(team, version)
    find("#{cell(team, version)} .pi-cell__add-task").click
    assert_selector '#pi-board-cell-task[open]'
  end
end
