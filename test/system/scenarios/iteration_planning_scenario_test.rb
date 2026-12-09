# frozen_string_literal: true

require_relative '../../support/pi_board_system_case'
require_relative '../../support/pi_board_scenario_steps'

# The Product Owner's Iteration Planning: Mara re-plans the rest of the PI on the board, moving work
# between the coming iterations and handing a task to someone else, and corrects the iteration that has
# just ended. Afterwards Redmine holds the plan to the end of the PI and the correction, each as her
# change in the issue's history.
class IterationPlanningScenarioTest < PiBoardSystemCase
  include PiBoardScenarioSteps

  def test_the_product_owner_replans_the_rest_of_the_pi_and_redmine_reflects_it
    travel_to Time.zone.local(2026, 11, 16, 9) # the first iteration ended on Friday, 13.11.
    with_backlog_board do |board|
      # Given a PI of three iterations: the first has ended, the second and the third are planned
      i1 = board.version(1)
      i2 = board.version(2)
      i3 = Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::PI}-I3", effective_date: Date.new(2026, 12, 11))
      lea = person(board, 'Lea Brunner', 'Team member')
      nico = person(board, 'Nico Frei', 'Team member')
      mara = person(board, 'Mara Keller', 'Product Owner')
      feature = board.feature(subject: 'Gipfeli app')
      plan = ->(subject, iteration, assignee) { board.task(parent: feature, team: 'Alpha', subject:, iteration:, assignee:, estimate: 8) }
      recipe = plan.call('Write the recipe', 1, nico)
      dough = plan.call('Bake the dough', 2, lea)
      glaze = plan.call('Glaze the gipfeli', 2, nico)
      deliver = plan.call('Deliver to the shops', 2, lea).tap { |task| task.update!(fixed_version: i3) }

      # When Mara swaps two tasks of Lea between the coming iterations
      open_board(board, user: mara)
      move(dough, to: cell('Alpha', i3))
      move(deliver, to: cell('Alpha', i2))
      # And hands Nico's task in the next iteration to Lea
      edit_task(glaze) { select lea.name, from: 'pi-panel-assignee' }
      # And corrects the iteration that has ended: Lea, not Nico, wrote the recipe, and it is done
      edit_task(recipe) do
        select lea.name, from: 'pi-panel-assignee'
        select 'Closed', from: 'pi-panel-status'
      end

      # Then the board shows the new plan
      assert_selector card_in('Alpha', i3, dough)
      assert_selector card_in('Alpha', i2, deliver)
      within(card_in('Alpha', i2, glaze)) { assert_selector '.pi-card__assignee', exact_text: 'LB' }
      within(card_in('Alpha', i1, recipe)) do
        assert_selector '.pi-card__assignee', exact_text: 'LB'
        assert_selector '.pi-card__status', exact_text: 'Closed'
      end

      # And Redmine reflects the plan to the end of the PI, each change in the history by Mara
      assert_redmine_shows(dough, 'Target version' => i3.name, 'Assignee' => lea.name)
      assert_changed_by(mara, "Target version changed from #{i2.name} to #{i3.name}")
      assert_redmine_shows(deliver, 'Target version' => i2.name, 'Assignee' => lea.name)
      assert_changed_by(mara, "Target version changed from #{i3.name} to #{i2.name}")
      assert_redmine_shows(glaze, 'Target version' => i2.name, 'Assignee' => lea.name)
      assert_changed_by(mara, "Assignee changed from #{nico.name} to #{lea.name}")
      # And the correction of the iteration that has ended
      assert_redmine_shows(recipe, 'Target version' => i1.name, 'Assignee' => lea.name, 'Status' => 'Closed')
      assert_changed_by(mara, "Assignee changed from #{nico.name} to #{lea.name}", 'Status changed from New to Closed')
    end
  end

  private

  def edit_task(task)
    card(task).find('.pi-card__subject').click
    assert_field 'pi-panel-subject', with: task.subject
    yield
    click_button 'Save'
    assert_selector '.pi-card-panel__message.notice', text: I18n.t(:notice_successful_update)
  end
end
