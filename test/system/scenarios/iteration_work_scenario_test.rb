# frozen_string_literal: true

require_relative '../../support/pi_board_system_case'
require_relative '../../support/pi_board_scenario_steps'

# The developers' days during an iteration and the morning before Iteration Planning: Lea and Nico keep
# Redmine current, Lea on the board and Nico in Redmine's own forms, where he also adds a task the team
# found it needs. Before Iteration Planning their Product Owner finds all of it on the board: the
# current status, the remaining estimates and the new task in its iteration.
class IterationWorkScenarioTest < PiBoardSystemCase
  include PiBoardScenarioSteps

  def test_developers_keep_redmine_current_and_the_board_shows_it_before_iteration_planning
    travel_to Time.zone.local(2026, 11, 10, 9) # in the first iteration, which ends on 13.11.
    with_backlog_board do |board|
      with_remaining_estimate(board) do |remaining|
        # Given the team Alpha works on the feature "Gipfeli app" in the first iteration
        lea = person(board, 'Lea Brunner', 'Team member')
        nico = person(board, 'Nico Frei', 'Team member')
        mara = person(board, 'Mara Keller', 'Product Owner')
        feature = board.feature(subject: 'Gipfeli app')
        dough = board.task(parent: feature, iteration: 1, team: 'Alpha', subject: 'Bake the dough', assignee: lea, estimate: 16)
        glaze = board.task(parent: feature, iteration: 1, team: 'Alpha', subject: 'Glaze the gipfeli', assignee: nico, estimate: 8)
        [[dough, '16'], [glaze, '8']].each { |task, hours| task.reload.update!(custom_field_values: { remaining.id.to_s => hours }) }

        # When Lea sets the status and the remaining estimate of her task in the Task tab of the board
        open_board(board, user: lea)
        open_task(dough)
        select 'Assigned', from: 'pi-panel-status'
        fill_in 'pi-panel-remaining', with: '1'
        click_button 'Save'

        # Then the board confirms it and her card shows the new status and "remaining / estimate"
        assert_selector '.pi-card-panel__message.notice', text: I18n.t(:notice_successful_update)
        within(card(dough)) do
          assert_selector '.pi-card__status', exact_text: 'Assigned'
          assert_selector '.pi-card__estimate', exact_text: '1 / 2 d'
        end
        # And Redmine has the change, by Lea
        assert_redmine_shows(dough, 'Status' => 'Assigned', 'Remaining estimate' => '1 d')
        assert_changed_by(lea, 'Status changed from New to Assigned', 'Remaining estimate changed from 2 d to 1 d')

        # When Nico updates his task in Redmine's own issue form
        open_board(board, user: nico)
        edit_in_redmine(glaze) do
          select 'Resolved', from: 'Status'
          wait_for_redmine_form
          fill_in 'Remaining estimate', with: '0.25'
        end
        # And adds a task the team found it needs to Redmine itself, for the next iteration
        packing = add_task_in_redmine(board, parent: feature, subject: 'Pack the gipfeli', version: board.version(2),
                                             team: 'Alpha', assignee: nico, days: '0.5')

        # Then Redmine shows both
        assert_redmine_shows(glaze, 'Status' => 'Resolved', 'Remaining estimate' => '0.25 d')
        assert_changed_by(nico, 'Status changed from New to Resolved', 'Remaining estimate changed from 1 d to 0.25 d')
        assert_redmine_shows(packing, 'Target version' => board.version(2).name, 'Assignee' => nico.name, 'Team' => 'Alpha')

        # When Mara opens the board before Iteration Planning
        travel 3.days
        open_board(board, user: mara)

        # Then each card shows its current status and remaining estimate
        within(card_in('Alpha', board.version(1), dough)) do
          assert_selector '.pi-card__status', exact_text: 'Assigned'
          assert_selector '.pi-card__estimate', exact_text: '1 / 2 d'
        end
        within(card_in('Alpha', board.version(1), glaze)) do
          assert_selector '.pi-card__status', exact_text: 'Resolved'
          assert_selector '.pi-card__estimate', exact_text: '0.25 / 1 d'
        end
        # And the task added in Redmine is in its iteration's cell, with its estimate in days
        within(card_in('Alpha', board.version(2), packing)) do
          assert_selector '.pi-card__subject', exact_text: 'Pack the gipfeli'
          assert_selector '.pi-card__estimate', exact_text: '0.5 d'
        end
      end
    end
  end

  private

  def open_task(task)
    card(task).find('.pi-card__subject').click
    assert_field 'pi-panel-subject', with: task.subject
  end

  # Redmine's issue form reloads its fields after some changes; waits until it has.
  def wait_for_redmine_form
    assert wait_for { evaluate_script('window.jQuery.active').zero? }, "Redmine's issue form did not reload"
  end

  def edit_in_redmine(issue)
    visit "/issues/#{issue.id}/edit"
    yield
    click_button 'Submit'
    assert_selector '#flash_notice', text: I18n.t(:notice_successful_update)
  end

  # Creates the task with Redmine's "New issue" form and answers the issue.
  def add_task_in_redmine(board, parent:, subject:, version:, team:, assignee:, days:)
    visit "/projects/#{board.project.identifier}/issues/new"
    fill_in 'Parent task', with: parent.id
    find('#issue_parent_issue_id').send_keys(:tab)
    wait_for_redmine_form
    fill_in 'Subject', with: subject
    select version.name, from: 'Target version'
    select team, from: 'Team'
    select assignee.name, from: 'Assignee'
    fill_in 'Estimated time', with: days
    click_button 'Create'
    assert_selector '#flash_notice', text: /Issue #\d+ created/
    Issue.find_by!(subject: subject)
  end
end
