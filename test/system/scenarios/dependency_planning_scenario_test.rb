# frozen_string_literal: true

require_relative '../../support/pi_board_system_case'
require_relative '../../support/pi_board_scenario_steps'

# PI Planning across two teams: the Product Owner of team Alpha records that a task of his team needs a task
# of team Beta first. Planned in the wrong order, the board marks the dependency and the plan check lists it;
# the Release Train Engineer lets the board propose a fix and applies it. The dependency is an ordinary
# relation between the two issues in Redmine, as the customer's planning requires dependencies to be optional
# but working across teams.
class DependencyPlanningScenarioTest < PiBoardSystemCase
  include PiBoardScenarioSteps

  def test_a_dependency_across_teams_planned_in_the_wrong_order_is_flagged_and_fixed
    travel_to Time.zone.local(2026, 10, 28, 9) # PI Planning; the PI starts on 2 November
    with_backlog_board do |board|
      # Given a PI with three iterations, team Alpha's "Pay in the app" in iteration 1 and team Beta's
      # "Provide the payment API" in iteration 2
      i3 = Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::PI}-I3", status: 'open',
                           effective_date: Date.new(2026, 12, 11))
      anna = person(board, 'Anna Keller', 'Team member')
      ben = person(board, 'Ben Frei', 'Team member')
      feature = board.feature(subject: 'Online ordering')
      app = board.task(parent: feature, subject: 'Pay in the app', iteration: 1, team: 'Alpha', assignee: anna, estimate: 8)
      api = board.task(parent: feature, subject: 'Provide the payment API', iteration: 2, team: 'Beta', assignee: ben, estimate: 8)
      paul = person(board, 'Paul Weber', 'Product Owner')
      rita = person(board, 'Rita Brunner', 'Release Train Engineer')
      i1 = board.version(1)

      # When Paul opens the card of "Pay in the app" and adds Beta's task as its predecessor
      open_board(board, user: paul)
      card(app).find('.pi-card__subject').click
      within('#pi-board-card-panel') do
        fill_in 'Search the tasks of this PI by number or subject', with: 'payment API'
        result = find('.pi-deps__results li', text: 'Provide the payment API')
        assert_includes result.text, 'Beta'
        result.find('button[data-direction=predecessor]').click
        assert_selector '.pi-deps__list li', text: "##{api.id}"
      end

      # Then both cards show the dependency, and as the dependent task is planned before its predecessor, both
      # are marked as wrong
      within(card(app)) do
        assert_selector '.pi-card__deps', exact_text: '←1'
        assert_selector '.pi-card__icon--warning', text: '⚠'
      end
      within(card(api)) do
        assert_selector '.pi-card__deps', exact_text: '→1'
        assert_selector '.pi-card__icon--warning', text: '⚠'
      end
      # And the board draws the line in red
      find('body').send_keys(:escape)
      find('.pi-menu--lines summary').click
      select 'All', from: 'pi-board-lines-mode'
      assert_selector '.pi-board-lines path.pi-line.pi-line--red', visible: :all, count: 1

      # And Redmine has the dependency as a relation of the two issues, added by Paul
      assert_redmine_shows app, 'Target version' => i1.name
      assert_selector '#relations', text: /Follows.*##{api.id}.*Provide the payment API/m
      assert_changed_by paul, /\AFollows /

      # When Rita opens the plan check
      open_board(board, user: rita)
      find('#pi-side-tab-plan_check').click

      # Then it lists the dependency in the wrong order
      assert_selector '.pi-plan-check__check[data-kind=dependency_red]', text: 'Dependencies in the wrong order'
      assert_selector ".pi-plan-check__finding[data-issue-id='#{app.id}']",
                      text: "before ##{api.id}, which it depends on"

      # When she lets the board propose fixes and applies the proposed move
      find('.pi-proposals-open', text: 'Propose fixes').click
      within('#pi-board-proposals') do
        assert_selector "tr[data-id='#{app.id}']", text: i3.name
        assert_selector '.pi-proposals__tick:checked', count: 1
        click_on 'Apply the ticked moves'
        assert_selector "tr[data-id='#{app.id}'] .pi-proposals__result", text: 'Saved'
        assert_text '1 of 1 moves saved.'
        click_on 'Close'
      end

      # Then the dependent task is in iteration 3, after its predecessor, and nothing is marked any more
      assert_selector "#{cell('Alpha', i3)} .pi-card[data-issue-id='#{app.id}']"
      assert_no_selector '#pi-board .pi-card__icon--warning'
      assert_no_selector '.pi-plan-check__check[data-kind=dependency_red]'
      find('.pi-menu--lines summary').click
      select 'All', from: 'pi-board-lines-mode'
      assert_selector '.pi-board-lines path.pi-line.pi-line--blue', visible: :all, count: 1

      # And in Redmine the task is in iteration 3, moved by Rita, and still follows Beta's task
      assert_redmine_shows app, 'Target version' => i3.name, 'Assignee' => anna.name
      assert_changed_by rita, "Target version changed from #{i1.name} to #{i3.name}"
      assert_selector '#relations', text: /Follows.*##{api.id}/m
    end
  end
end
