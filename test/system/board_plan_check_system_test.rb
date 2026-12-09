# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# The plan check in the side panel and the proposals it makes.
class BoardPlanCheckSystemTest < PiBoardSystemCase
  # The features tab counts its features; a check of the plan check folds with a click on its heading,
  # and the filter leaves the findings of one iteration, with the number in the heading following.
  def test_the_plan_check_folds_its_checks_and_narrows_to_an_iteration
    with_backlog_board do |board|
      board.feature(subject: 'Gipfeli app')
      board.task(iteration: 1, team: 'Alpha', subject: 'First')
      board.task(iteration: 2, team: 'Alpha', subject: 'Second')
      open_board(board)

      assert_selector '#pi-side-features-count', text: '1'
      find('#pi-side-tab-plan_check').click
      heading = find('#pi-board-plan-check .pi-plan-check__check[data-kind=no_estimate]')
      assert_equal 'Tasks without estimate (2)', heading.text.sub(/\A\W+/, '')
      select board.pi.iterations.first.name, from: 'pi-plan-check-iteration'
      assert_equal 'Tasks without estimate (1)', heading.text.sub(/\A\W+/, '')
      assert_selector '.pi-plan-check__finding', text: 'First'
      assert_no_selector '.pi-plan-check__finding', text: 'Second'

      after = '#pi-board-plan-check .pi-plan-check__check[data-kind=no_estimate] + * .pi-plan-check__finding'
      heading.click
      assert_no_selector after
      heading.click
      assert_selector after, text: 'First'
    end
  end

  # The findings button of the toolbar opens the side panel on the plan check, also when it was closed.
  def test_the_findings_button_opens_the_plan_check
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha', subject: 'First')
      open_board(board)
      find('.pi-side__close').click
      assert_no_selector '#pi-board-side'

      find('#pi-board-findings').click

      assert_selector '#pi-side-tab-plan_check[aria-selected="true"]'
      assert_selector '#pi-board-plan-check .pi-plan-check__check[data-kind=no_estimate]'
    end
  end

  # "Propose fixes" lists a ticked move per red dependency; only the ticked ones are saved,
  # as changes by the user, and the board shows them.
  def test_propose_fixes_applies_the_ticked_moves
    travel_to Date.new(2026, 11, 2) # the test PI's iterations end in November and December 2026
    with_backlog_board do |board|
      i3 = Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::PI}-I3", effective_date: Date.new(2026, 12, 11))
      moved = board.task(iteration: 1, team: 'Alpha', subject: 'Moved')
      kept = board.task(iteration: 1, team: 'Alpha', subject: 'Kept')
      [moved, kept].each do |task|
        IssueRelation.create!(issue_from: board.task(iteration: 2, team: 'Alpha'), issue_to: task, relation_type: 'precedes')
      end
      open_board(board)

      find('#pi-side-tab-plan_check').click
      find('.pi-proposals-open', text: 'Propose fixes').click
      within('#pi-board-proposals') do
        assert_selector '.pi-proposals__tick:checked', count: 2
        uncheck "pi-proposal-#{kept.id}"
        click_on 'Apply the ticked moves'
        assert_selector "tr[data-id='#{moved.id}'] .pi-proposals__result", text: 'Saved'
        assert_text '1 of 1 moves saved.'
        click_on 'Close'
      end

      assert_selector ".pi-cell[data-team-id='Alpha'][data-iteration-id='#{i3.id}'] .pi-card[data-issue-id='#{moved.id}']"
      assert_equal i3.id, moved.reload.fixed_version_id
      assert_equal User.find(1), moved.journals.last.user
      assert_equal board.version(1).id, kept.reload.fixed_version_id
      assert evaluate_script("document.activeElement.classList.contains('pi-proposals-open')"), 'the focus returns to the button'
    end
  end

  # "Propose a plan" places the unplanned tasks of the PI's features; apply saves them.
  def test_propose_a_plan_places_the_unplanned_tasks
    travel_to Date.new(2026, 11, 2) # the test PI's iterations end in November and December 2026
    with_backlog_board do |board|
      task = board.task(parent: board.feature(subject: 'Gipfeli app'), team: 'Alpha', subject: 'Unplanned step', estimate: 8)
      open_board(board)

      find('#pi-side-tab-plan_check').click
      find('.pi-proposals-open', text: 'Propose a plan').click
      within('#pi-board-proposals') do
        assert_selector "tr[data-id='#{task.id}']", text: '2026-PI4-I1'
        click_on 'Apply the ticked moves'
        assert_selector "tr[data-id='#{task.id}'] .pi-proposals__result", text: 'Saved'
        click_on 'Close'
      end

      assert_selector ".pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(1).id}'] .pi-card[data-issue-id='#{task.id}']"
      assert_equal User.find(1), task.reload.journals.last.user
    end
  end

  # The findings of one person in one iteration are folded into a group of the plan check.
  def test_the_plan_check_folds_the_findings_of_a_person_in_an_iteration
    with_backlog_board do |board|
      2.times { |n| board.task(subject: "Loose #{n}") }
      open_board(board)

      find('#pi-side-tab-plan_check').click
      assert_selector '.pi-plan-check__group > summary', text: /Unplanned \(2\)/, minimum: 1
    end
  end
end
