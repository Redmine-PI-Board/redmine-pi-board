# frozen_string_literal: true

require_relative '../support/pi_board_system_case'
require_relative '../support/pi_board_people_support'

# The plan check in the side panel and the proposals it makes.
class BoardPlanCheckSystemTest < PiBoardSystemCase
  include PiBoardPeopleSupport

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
        assert_text I18n.t(:text_pi_board_proposals_applied, saved: 1, count: 1)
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
    travel_to Date.new(2026, 11, 2) # the test PI's iterations end in November 2026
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

  # Whether the user sees the middle of an element, not covered and not scrolled away.
  def in_view?(element)
    evaluate_script(<<~JS, element)
      (function (card) {
        const r = card.getBoundingClientRect();
        const top = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2);
        return Boolean(top && card.contains(top));
      })(arguments[0])
    JS
  end

  # "Show on the board" scrolls a card out of view to the middle and highlights it; the number of
  # findings in the toolbar and the plan check follow a change of the card.
  def test_a_finding_shows_its_card_and_the_findings_follow_a_change
    travel_to Date.new(2026, 11, 2) # the test PI's iterations end in November 2026
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')
      anna = board.member
      40.times { board.task(parent: feature, iteration: 1, team: 'Alpha', closed: true) } # done: no findings
      task = board.task(parent: feature, iteration: 2, team: 'Beta', assignee: anna, subject: 'No estimate yet')
      open_board(board)
      find('.pi-cell__more').click # all 40 cards of Alpha: Beta's row is below the window

      assert_selector '#pi-board-findings', text: '1 finding'
      assert_not in_view?(card(task))
      find('#pi-side-tab-plan_check').click
      find(".pi-plan-check__finding[data-issue-id='#{task.id}'] .pi-plan-check__show").click

      assert_selector ".pi-card.pi-plan-check-target[data-issue-id='#{task.id}']"
      assert wait_for { in_view?(card(task)) }

      card(task).find('.pi-card__subject').click
      fill_in 'pi-panel-estimate', with: '1'
      click_button 'Save'
      assert_selector '#pi-board-findings', text: 'no findings'
      find('#pi-side-tab-plan_check').click
      assert_no_selector '#pi-board-plan-check .pi-plan-check__finding'
    end
  end

  # The finding of a PI-Feature without tasks opens the feature's breakdown; the first task added
  # there ends the finding.
  def test_a_feature_without_tasks_opens_its_breakdown_from_the_plan_check
    with_backlog_board do |board|
      board.feature(subject: 'Gipfeli app')
      open_board(board)

      find('#pi-side-tab-plan_check').click
      find('#pi-board-plan-check .pi-plan-check__finding', text: 'Gipfeli app').find('.pi-plan-check__breakdown').click
      within('#pi-board-breakdown') do
        assert_text 'Gipfeli app'
        fill_in 'pi-breakdown-name', with: 'Sign in'
        fill_in 'pi-breakdown-days', with: '1'
        find('.pi-breakdown__tracker').send_keys(:enter)
        assert_text 'Sign in'
        click_button 'Close'
      end

      assert_no_selector '#pi-board-plan-check .pi-plan-check__check[data-kind=no_tasks]'
      assert_selector '#pi-board-plan-check .pi-plan-check__check[data-kind=no_iteration]'
    end
  end

  # A move whose task was changed by someone else after the dialog opened is not saved: its row
  # says why, while the other ticked move is saved. Nothing changes before "Apply".
  def test_a_proposed_move_changed_meanwhile_is_not_overwritten_and_its_row_says_why
    travel_to Date.new(2026, 11, 2) # the test PI's iterations end in November and December 2026
    with_backlog_board do |board|
      Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::PI}-I3", effective_date: Date.new(2026, 12, 11))
      moved = board.task(iteration: 1, team: 'Alpha', subject: 'Moved')
      changed = board.task(iteration: 1, team: 'Alpha', subject: 'Changed meanwhile')
      [moved, changed].each do |task|
        IssueRelation.create!(issue_from: board.task(iteration: 2, team: 'Alpha'), issue_to: task, relation_type: 'precedes')
      end
      open_board(board)

      find('#pi-side-tab-plan_check').click
      find('.pi-proposals-open', text: 'Propose fixes').click
      within('#pi-board-proposals') do
        assert_selector '.pi-proposals__tick:checked', count: 2
        assert_equal [board.version(1).id] * 2, [moved, changed].map { |task| task.reload.fixed_version_id }
        changed.reload.update!(description: 'Edited by someone else')
        click_on 'Apply the ticked moves'
        assert_selector "tr[data-id='#{moved.id}'] .pi-proposals__result", text: 'Saved'
        assert_selector "tr[data-id='#{changed.id}'] .pi-proposals__result--failed", text: I18n.t(:notice_issue_update_conflict)
        assert_text I18n.t(:text_pi_board_proposals_applied, saved: 1, count: 2)
      end

      assert_equal board.version(1).id, changed.reload.fixed_version_id
      assert_equal 'Edited by someone else', changed.description
      assert_not_equal board.version(1).id, moved.reload.fixed_version_id
    end
  end

  # "Propose a plan" changes nothing until the user applies, and then only the ticked moves.
  def test_propose_a_plan_applies_only_the_ticked_moves
    travel_to Date.new(2026, 11, 2) # the test PI's iterations end in November 2026
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')
      planned = board.task(parent: feature, team: 'Alpha', subject: 'Planned', estimate: 8, rank: 1)
      kept = board.task(parent: feature, team: 'Alpha', subject: 'Kept', estimate: 8, rank: 2)
      open_board(board)

      find('#pi-side-tab-plan_check').click
      find('.pi-proposals-open', text: 'Propose a plan').click
      within('#pi-board-proposals') do
        assert_selector '.pi-proposals__tick:checked', count: 2
        assert_equal [nil, nil], [planned, kept].map { |task| task.reload.fixed_version_id }
        uncheck "pi-proposal-#{kept.id}"
        click_on 'Apply the ticked moves'
        assert_selector "tr[data-id='#{planned.id}'] .pi-proposals__result", text: 'Saved'
        assert_text I18n.t(:text_pi_board_proposals_applied, saved: 1, count: 1)
      end

      assert_equal board.version(1).id, planned.reload.fixed_version_id
      assert_nil kept.reload.fixed_version_id
    end
  end

  def board_place = evaluate_script("(b => [b.top, b.left, b.width, window.scrollY])(document.getElementById('pi-board').getBoundingClientRect())")

  # Opening the plan check leaves the board where it is; the findings can be narrowed to a team.
  def test_opening_the_plan_check_does_not_move_the_board_and_findings_narrow_to_a_team
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'First')
      second = board.task(iteration: 1, team: 'Beta', subject: 'Second')
      open_board(board)
      before = board_place

      find('#pi-side-tab-plan_check').click
      assert_selector '#pi-board-plan-check .pi-plan-check__check'
      assert_equal before, board_place
      # A finding sits in the folded group of its person and iteration until that group opens.
      shown = ->(task) { ".pi-plan-check__finding[data-issue-id='#{task.id}']:not([hidden])" }
      assert_equal "#{all('.pi-plan-check__finding', visible: :all).size} findings", find('#pi-board-findings').text
      [first, second].each { |task| assert_selector shown.call(task), visible: :all }

      select 'Beta', from: 'pi-plan-check-team'
      assert_selector shown.call(second), visible: :all
      assert_no_selector shown.call(first), visible: :all
    end
  end

  def test_with_more_than_50_findings_every_check_starts_folded
    with_backlog_board do |board|
      26.times { board.task(iteration: 1, team: 'Alpha') } # each without estimate and without assignee
      open_board(board)
      find('#pi-side-tab-plan_check').click

      headings = all('#pi-board-plan-check .pi-plan-check__check', minimum: 2)
      assert_operator find('#pi-board-findings').text.to_i, :>, 50
      assert(headings.all? { |heading| heading['aria-expanded'] == 'false' })
      assert_no_selector '.pi-plan-check__group, .pi-plan-check__finding'
    end
  end

  # "Show on the board" opens a collapsed row of the Teams view and a collapsed team of the People view first.
  def test_show_on_the_board_opens_a_collapsed_row_or_team
    with_backlog_board do |board|
      with_people(board, 'Alpha') do |anna|
        task = board.task(iteration: 1, team: 'Alpha', assignee: anna, subject: 'No estimate yet')
        { 'teams' => '.pi-board__team', 'people' => '.pi-board__team-header' }.each do |lanes, row|
          open_board(board, lanes: lanes)
          find(row, text: 'Alpha').find('.pi-lane-arrow').click
          assert_selector "#{row}.pi-lane--collapsed", text: 'Alpha'

          find('#pi-side-tab-plan_check').click
          find(".pi-plan-check__finding[data-issue-id='#{task.id}'] .pi-plan-check__show", match: :first).click
          assert_no_selector "#{row}.pi-lane--collapsed", text: 'Alpha'
          assert_selector ".pi-card.pi-plan-check-target[data-issue-id='#{task.id}']"
          assert wait_for { in_view?(card(task)) }, lanes
        end
      end
    end
  end
end
