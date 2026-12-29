# frozen_string_literal: true

require_relative '../../support/pi_board_system_case'
require_relative '../../support/pi_board_scenario_steps'

# A stakeholder follows the train without planning: Sina may only view the program board. She reads the
# board, a task, the spillover review and the PI summary, and finds no control that changes the plan.
# Paul, who is no member of the project, does not get the board at all.
class ReadOnlyScenarioTest < PiBoardSystemCase
  include PiBoardScenarioSteps

  def test_a_stakeholder_reads_the_plan_and_cannot_change_it
    travel_to Time.zone.local(2026, 11, 16, 9) # the first iteration has ended
    with_backlog_board do |board|
      # Given a PI with a finished feature and an unfinished task of the iteration that ended
      sina = person(board, 'Sina Graf', 'Stakeholder')
      done = board.feature(subject: 'Gipfeli app')
      board.task(parent: done, iteration: 1, team: 'Alpha', subject: 'Bake the dough', estimate: 8, closed: true)
           .update_columns(closed_on: Time.zone.local(2026, 11, 12, 12))
      open = board.feature(subject: 'Delivery')
      dough = board.task(parent: open, iteration: 1, team: 'Alpha', subject: 'Plan the route', estimate: 8)
      board.task(parent: open, team: 'Alpha', subject: 'Buy a van', estimate: 8)

      # When Sina opens the board
      open_board(board, user: sina)

      # Then she sees the plan, but cannot move a card, add a task or carry a spillover over
      assert_selector card_in('Alpha', board.version(1), dough)
      assert_equal 'false', card(dough)['draggable']
      assert_no_selector '.pi-cell__add-task'
      assert_no_selector '.pi-card__carry-over'
      assert_no_selector '[data-drop-target="true"]'
      # And the Unplanned tab and the plan check offer nothing to change
      find('#pi-side-tab-unplanned').click
      assert_selector '#pi-side-unplanned .pi-card', text: 'Buy a van'
      assert_no_button 'Add feature'
      assert_no_button 'New feature'
      find('#pi-side-tab-plan_check').click
      assert_selector '#pi-board-plan-check'
      assert_no_selector '.pi-proposals-open'

      # When she opens a task
      card(dough).find('.pi-card__subject').click

      # Then the Task tab shows it read-only, without Save, with the way to Redmine
      within('#pi-board-card-panel') do
        assert_field 'pi-panel-subject', with: 'Plan the route', readonly: true
        assert_field 'pi-panel-estimate', with: '1', readonly: true
        %w[pi-panel-feature pi-panel-assignee pi-panel-iteration pi-panel-team pi-panel-status].each do |field|
          assert_field field, disabled: true
        end
        assert_no_button 'Save'
        assert_link 'Open in Redmine'
      end

      # When she opens the spillover review
      open_from_more('Spillovers')

      # Then it lists the unfinished task without a button to carry it over
      assert_selector 'h2', exact_text: 'Spillover review'
      assert_selector "tr[data-issue-id='#{dough.id}'] .subject", exact_text: 'Plan the route'
      assert_no_selector 'button', text: 'Carry over'

      # When she opens the PI summary
      within('#content .contextual') { click_link 'Program board' }
      open_from_more('PI summary')

      # Then it shows what is finished and what is still planned, and where
      assert_selector 'h2', exact_text: 'PI summary'
      assert_selector '.pi-summary__feature--completed', text: 'Gipfeli app'
      assert_selector '.pi-summary__feature--planned', text: "Delivery\nPlanned, 0 of 2 tasks done, 1 task without an iteration"
    end
  end

  def test_someone_outside_the_project_does_not_get_the_board
    with_backlog_board do |board|
      # Given Paul has an account but is no member of the project
      paul = User.generate!(firstname: 'Paul', lastname: 'Weber')
      paul.update!(password: PASSWORD, password_confirmation: PASSWORD)
      board.task(iteration: 1, team: 'Alpha', subject: 'Plan the route')

      # When Paul opens the project (its issues: other plugins replace the overview page)
      log_user(paul.login, PASSWORD)
      visit "/projects/#{board.project.identifier}/issues"

      # Then its menu has no program board, spillovers or PI summary
      within('#main-menu') do
        assert_link 'Overview'
        assert_no_link 'Program board'
        assert_no_link 'Spillovers'
        assert_no_link 'PI summary'
      end
      # And their addresses refuse him
      %w[program_board program_board/spillovers program_board/summary].each do |path|
        visit "/projects/#{board.project.identifier}/#{path}"
        assert_selector '#errorExplanation', text: I18n.t(:notice_not_authorized)
        assert_no_selector '#pi-board'
      end
    end
  end

  private

  def open_from_more(link)
    find('.pi-menu--more summary').click
    within('.pi-menu--more') { click_link link }
  end
end
