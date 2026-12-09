# frozen_string_literal: true

require_relative '../../support/pi_board_system_case'
require_relative '../../support/pi_board_scenario_steps'

# A week before PI Planning, the Product Manager prepares the next PI: she picks the candidate PI-Features,
# one that already exists in Redmine and one she creates, and checks that the board of that PI shows them
# together with the unfinished tasks of the running PI that will come over, so the teams find all their work.
class PiPreparationScenarioTest < PiBoardSystemCase
  include PiBoardScenarioSteps

  NEXT_PI = '2026-PI5'

  def test_the_product_manager_prepares_the_candidate_features_and_sees_the_expected_spillovers
    travel_to Time.zone.local(2026, 11, 20, 9) # the running PI ends on 27 November, the next one starts the day after
    with_backlog_board do |board|
      # Given the running PI with a feature whose task "Pay by card" is not finished and one that is done
      next_i1 = Version.create!(project: board.project, name: "#{NEXT_PI}-I1", status: 'open', effective_date: Date.new(2026, 12, 11))
      Version.create!(project: board.project, name: "#{NEXT_PI}-I2", status: 'open', effective_date: Date.new(2026, 12, 25))
      anna = person(board, 'Anna Keller', 'Team member')
      checkout = board.feature(subject: 'Checkout')
      pay = board.task(parent: checkout, subject: 'Pay by card', iteration: 2, team: 'Alpha', assignee: anna, estimate: 16)
      basket = board.task(parent: checkout, subject: 'Show the basket', iteration: 2, team: 'Alpha', assignee: anna, closed: true)
      # And a feature in Redmine that is not in any PI yet
      delivery = board.feature(subject: 'Gipfeli delivery', pi: nil)
      pi_field = IssueCustomField.find_by!(name: 'PI')
      paula = person(board, 'Paula Meier', 'Product Manager')
      issues_before = Issue.count

      # When Paula opens the board of the next PI and adds the existing feature from the Unplanned tab
      open_board(board, user: paula, pi: NEXT_PI)
      add_existing_feature('delivery', delivery)

      # Then the feature is a PI-Feature of the next PI
      assert_feature_listed 'Gipfeli delivery'

      # When she creates a new feature for the PI
      create_feature('Order ahead', days: '10')

      # Then it is listed too
      assert_feature_listed 'Order ahead'
      order_ahead = Issue.find_by!(subject: 'Order ahead')

      # And the Unplanned tab lists the unfinished task of the running PI under its feature, marked as expected
      # spillover from its iteration; the done task is not listed
      find('#pi-side-tab-unplanned').click
      group = find("#pi-backlog .pi-backlog__feature--spillover[data-feature-id='#{checkout.id}']")
      group.assert_selector '.pi-backlog__pi', exact_text: PiBoardBacklogBoard::PI
      within(group.find(".pi-card--expected-spillover[data-issue-id='#{pay.id}']")) do
        assert_selector '.pi-card__subject', exact_text: 'Pay by card'
        assert_selector '.pi-card__spillover', exact_text: "Expected spillover from #{board.version(2).name}"
      end
      assert_no_selector "#pi-backlog .pi-card[data-issue-id='#{basket.id}']"
      # And no cell of the next PI holds it yet
      assert_no_selector "#{cell('Alpha', next_i1)} .pi-card[data-issue-id='#{pay.id}']"
      # And its feature is listed with the PI-Features, marked as coming from another PI
      find('#pi-side-tab-features').click
      assert_selector "#pi-board-features .pi-feature--spillover[data-feature-id='#{checkout.id}']", text: 'Checkout'

      # And Redmine has the existing feature in the next PI, changed by Paula
      assert_redmine_shows delivery, pi_field.name => NEXT_PI
      assert_changed_by paula, "PI set to #{NEXT_PI}"
      # And the new feature as an issue of the feature tracker in the next PI, with its estimate, added by Paula
      assert_redmine_shows order_ahead, 'Estimated time' => '80:00 h', pi_field.name => NEXT_PI
      assert_added_by paula
      assert_equal Tracker.find(2), order_ahead.tracker
      # And the expected spillover is still the same issue in its iteration of the running PI: only the new feature
      # was created
      assert_redmine_shows pay, 'Target version' => board.version(2).name, 'Assignee' => anna.name, 'Estimated time' => '16:00 h'
      assert_subtask_of checkout
      assert_equal issues_before + 1, Issue.count
    end
  end

  private

  def add_existing_feature(query, feature)
    find('#pi-side-tab-unplanned').click
    find('.pi-backlog__add-feature').click
    within('#pi-board-add-feature') do
      fill_in 'pi-add-feature-query', with: query
      find('.pi-add-feature__results li', text: "##{feature.id} #{feature.subject}").find('button.pi-add-feature__add').click
    end
    assert_no_selector '#pi-board-add-feature[open]'
  end

  def create_feature(subject, days:)
    find('#pi-side-tab-unplanned').click
    find('.pi-backlog__new-feature').click
    within('#pi-board-new-feature') do
      fill_in 'pi-new-feature-subject', with: subject
      fill_in 'pi-new-feature-days', with: days
      click_button 'Create'
    end
    assert_no_selector '#pi-board-new-feature[open]'
  end

  def assert_feature_listed(subject)
    find('#pi-side-tab-features').click
    assert_selector '#pi-board-features .pi-feature__select', exact_text: subject
  end
end
