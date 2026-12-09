# frozen_string_literal: true

require_relative '../../support/pi_board_system_case'
require_relative '../../support/pi_board_scenario_steps'
require_relative '../../support/pi_board_people_support'

# PI Planning against capacity: the Scrum Master enters how many days each person of the team can work in
# each iteration, and the Product Owner plans against it. The board shows every person's load against
# their capacity, marks the person who has too much even while the team as a whole fits, and the plan check
# lists that person until a task is moved to a later iteration.
class CapacityPlanningScenarioTest < PiBoardSystemCase
  include PiBoardScenarioSteps
  include PiBoardPeopleSupport

  def test_the_product_owner_plans_against_the_capacity_the_scrum_master_entered
    travel_to Time.zone.local(2026, 10, 28, 9) # PI Planning; the PI starts on 2 November
    with_backlog_board do |board|
      # Given team Alpha with Anna and Ben, and the tasks they took on in PI Planning
      with_people(board, 'Alpha', 'Alpha') do |anna, ben|
        feature = board.feature(subject: 'Online ordering')
        board.task(parent: feature, subject: 'Bake the bread', iteration: 1, team: 'Alpha', assignee: anna, estimate: 16)
        sell = board.task(parent: feature, subject: 'Sell the bread', iteration: 1, team: 'Alpha', assignee: anna, estimate: 16)
        board.task(parent: feature, subject: 'Deliver the bread', iteration: 1, team: 'Alpha', assignee: ben, estimate: 8)
        sara = person(board, 'Sara Huber', 'Scrum Master')
        paul = person(board, 'Paul Weber', 'Product Owner')
        i1 = board.version(1)
        i2 = board.version(2)

        # When Sara opens the capacity table from the board and enters the days Anna and Ben can work
        open_board(board, user: sara)
        find('summary', text: 'More').click
        click_link 'Capacity'
        { [anna, i1] => '3', [anna, i2] => '5', [ben, i1] => '4' }.each do |(user, version), days|
          fill_in "pi_board_capacity_#{user.id}_#{version.id}", with: days
        end
        click_button 'Save'

        # Then the table keeps them
        assert_selector '#flash_notice'
        assert_equal %w[3 5 4], [[anna, i1], [anna, i2], [ben, i1]].map { |user, version| capacity_field(user, version).value.sub(/\.0+\z/, '') }

        # When Paul opens the board in the People view
        open_board(board, user: paul)

        # Then each of Anna's and Ben's cells shows their load against their capacity, and Anna's iteration 1 is
        # marked as over capacity, while the team as a whole still fits
        assert_load lane_cell(anna, i1), '4 / 3 d', over: true
        assert_load lane_cell(anna, i2), '0 / 5 d', over: false
        assert_load lane_cell(ben, i1), '1 / 4 d', over: false
        assert_load team_line(i1), '5 / 7 d', over: false

        # And the plan check lists Anna in iteration 1
        find('#pi-side-tab-plan_check').click
        assert_selector '.pi-plan-check__check[data-kind=person_over]', text: "#{I18n.t(:label_pi_board_check_person_over)} (1)"
        assert_selector '.pi-plan-check__finding', text: I18n.t(:text_pi_board_check_person_over, person: anna.name, iteration: i1.name, load: '4 / 3 d')

        # When he drags "Sell the bread" to Anna's cell of iteration 2
        drag(sell, "#{lane_cell(anna, i2)} .pi-cell__cards")

        # Then the loads follow the move and no cell is over capacity any more
        assert_selector "#{lane_cell(anna, i2)} .pi-card[data-issue-id='#{sell.id}']"
        assert_no_selector '.pi-card--saving'
        assert_load lane_cell(anna, i1), '2 / 3 d', over: false
        assert_load lane_cell(anna, i2), '2 / 5 d', over: false
        assert_no_selector '.pi-cell__load--over'
        # And the plan check no longer lists Anna
        assert_no_selector '.pi-plan-check__check[data-kind=person_over]'
        assert_no_selector '.pi-plan-check__finding', text: anna.name

        # And in Redmine the task is in iteration 2, still Anna's, moved by Paul
        assert_redmine_shows sell, 'Target version' => i2.name, 'Assignee' => anna.name, 'Estimated time' => '16:00 h'
        assert_changed_by paul, "Target version changed from #{i1.name} to #{i2.name}"
      end
    end
  end

  private

  def capacity_field(user, version) = find_field("pi_board_capacity_#{user.id}_#{version.id}")

  def team_line(version) = ".pi-board__team-load[data-team-id='Alpha'][data-iteration-id='#{version.id}']"

  def assert_load(place, text, over:)
    assert_selector "#{place} .pi-cell__load#{'.pi-cell__load--over' if over}", text: /\A#{Regexp.escape(text)}/
    assert_no_selector "#{place} .pi-cell__load--over" unless over
  end
end
