# frozen_string_literal: true

require_relative '../../../../test/application_system_test_case'
require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_capybara_chrome'

# PB-908: the board drawn in a real browser from the data the server sends
# (pi_board_render.js, pi_board_grid.js) and updated after a change. What the
# data contains is tested in test/functional; here: that the browser draws it as
# the stylesheet and the other scripts expect, safely, and updates only what changed.
class ProgramBoardTest < ApplicationSystemTestCase
  include PiBoardBacklogSupport

  PASSWORD = 'pi-board-system-test'

  def open_board(board, user: User.find(1), **params)
    user.update!(password: PASSWORD, password_confirmation: PASSWORD) unless user.admin?
    # A session left from the test before would skip the login: clearing the
    # browser between tests does not work on every Chrome version (CI, Chromium 156).
    page.driver.browser.execute_cdp('Network.clearBrowserCookies')
    log_user(user.login, user.admin? ? 'admin' : PASSWORD)
    execute_script('window.localStorage.clear()') # the board keeps collapsed rows and choices there
    visit "/projects/#{board.project.identifier}/program_board?#{{ pi: PiBoardBacklogBoard::PI }.merge(params).to_query}"
    assert_selector '#pi-board .pi-board__corner'
    # The test window (1024 px) is narrower than the width at which the side panel starts open.
    find('.pi-side-open').click unless has_css?('#pi-board-side', wait: 0)
  end

  def card(task) = find("#pi-board .pi-card[data-issue-id='#{task.id}']")

  def refresh
    find('.pi-board-refresh').click
  end

  # Moves a card onto a cell as a drag and drop by the user would (HTML5 drag events).
  def drag(task, cell_selector)
    execute_script(<<~JS, card(task), find(cell_selector))
      const [card, cell] = arguments;
      const data = new DataTransfer();
      const fire = (target, type) => target.dispatchEvent(new DragEvent(type, {
        bubbles: true, cancelable: true, dataTransfer: data, clientY: cell.getBoundingClientRect().bottom - 2 }));
      fire(card, 'dragstart'); fire(cell, 'dragover'); fire(cell, 'drop'); fire(card, 'dragend');
    JS
  end

  def test_the_grid_cards_and_panels_are_drawn_from_the_data
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')
      task = board.task(parent: feature, subject: 'Bake the bread', iteration: 1, team: 'Alpha', estimate: 8)
      loose = board.task(subject: 'Not planned yet')

      open_board(board)

      assert_equal board.pi.iterations.map(&:name), all('.pi-board__header strong').map(&:text)
      within(card(task)) do
        assert_selector '.pi-card__id', text: "##{task.id}"
        assert_selector '.pi-card__subject', text: 'Bake the bread'
        assert_selector '.pi-card__estimate', text: '1 d'
      end
      assert_selector '#pi-board-features .pi-feature__select', text: 'Gipfeli app'
      find('#pi-side-tab-unplanned').click
      assert_selector "#pi-backlog .pi-card[data-issue-id='#{loose.id}']"
      assert_selector '#pi-board-plan-check summary', text: /Plan check/, visible: :all
    end
  end

  # Nothing a user typed becomes markup: OWASP DOM based XSS prevention.
  def test_a_subject_with_markup_stays_text
    with_backlog_board do |board|
      attack = '<img src=x onerror="window.piBoardAttacked = true">'
      task = board.task(subject: attack, iteration: 1, team: 'Alpha')

      open_board(board)

      assert_equal attack, card(task).find('.pi-card__subject').text
      assert_no_selector '#pi-board img'
      assert_nil evaluate_script('window.piBoardAttacked')
    end
  end

  def test_a_refresh_replaces_only_the_cards_that_changed
    with_backlog_board do |board|
      changed = board.task(subject: 'Before', iteration: 1, team: 'Alpha')
      kept = board.task(subject: 'Untouched', iteration: 1, team: 'Alpha')
      open_board(board)
      execute_script("document.querySelectorAll('#pi-board .pi-card').forEach((c) => { c.dataset.seen = 'yes'; })")

      changed.reload.update!(subject: 'After')
      refresh

      assert_selector "#pi-board .pi-card[data-issue-id='#{changed.id}'] .pi-card__subject", text: 'After'
      assert_nil card(changed)['data-seen'], 'the changed card is drawn anew'
      assert_equal 'yes', card(kept)['data-seen'], 'the other card keeps its element'
    end
  end

  def test_a_card_dropped_on_another_iteration_is_saved
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      open_board(board)
      target = ".pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(2).id}'] .pi-cell__cards"

      drag(task, target)

      assert_selector "#{target} .pi-card[data-issue-id='#{task.id}']"
      assert_no_selector '.pi-card--saving'
      assert_equal board.version(2).id, task.reload.fixed_version_id
    end
  end

  def test_a_read_only_user_gets_no_controls_to_change_the_plan
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')

      open_board(board, user: board.user_with(:view_issues, :view_program_board))

      assert_equal 'false', card(task)['draggable']
      assert_nil card(task)['data-move-url']
      assert_no_selector '.pi-cell__add-task'
      assert_no_selector '.pi-cell[data-drop-target="true"]'
      assert_no_selector '.pi-backlog__add-feature'
    end
  end

  # PB-601 in the Task tab (E2E 26.11.2026): adding a dependency updates the tab's list, and a refused one
  # (a circular dependency) shows Redmine's message in the tab.
  def test_dependencies_change_in_the_task_tab
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      open_board(board)

      card(second).find('.pi-card__subject').click
      within('#pi-board-card-panel') do
        fill_in 'pi-deps-query', with: 'Bake'
        find('.pi-deps__results li', text: 'Bake the bread').find('button[data-direction=predecessor]').click
        assert_selector '.pi-deps__list li', text: 'Bake the bread'
        fill_in 'pi-deps-query', with: 'Bake'
        find('.pi-deps__results li', text: 'Bake the bread').find('button[data-direction=successor]').click
        assert_selector '.pi-deps__message', text: /circular/i
      end
      assert_equal [first.id], IssueRelation.where(issue_to: second).pluck(:issue_from_id)
    end
  end

  # PB-608 (Michael's review of !50): a dependency between two tasks of the last column loops around the left
  # side of the column, so the board does not cut the curve and its arrow.
  def test_a_line_within_the_last_column_stays_inside_the_board
    with_backlog_board do |board|
      first = board.task(iteration: 2, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)

      find('summary', text: 'Lines').click
      select 'All', from: 'pi-board-lines-mode'
      line = find('.pi-lines-layer path.pi-line', visible: :all)
      control = line['d'][/C ([\d.-]+)/, 1].to_f
      width = evaluate_script("document.querySelector('.pi-board-lines').getAttribute('width')").to_f
      assert_operator control, :<=, width, 'the curve stays inside the board'
      assert_operator control, :>=, 0
    end
  end

  # PB-610: the lines menu has no "Problems only"; in the overview a click on the first line of a cell draws
  # its strings, and with a card selected, "+ n more" says how many of its lines end there.
  def test_the_overview_draws_the_strings_of_a_selected_cell_and_more_counts_its_lines
    with_backlog_board do |board|
      7.times { board.task(iteration: 1, team: 'Alpha') }
      hidden = board.task(iteration: 1, team: 'Alpha')
      second = board.task(iteration: 2, team: 'Alpha')
      IssueRelation.create!(issue_from: hidden, issue_to: second, relation_type: 'precedes')
      open_board(board)

      assert_no_selector '#pi-board-lines-mode option[value=problems]', visible: :all
      card(second).find('.pi-card__subject').click
      assert_selector '.pi-cell__more[data-linked="1 linked"]'
      find('body').send_keys(:escape)
      assert_no_selector '.pi-cell__more[data-linked]'

      select 'Overview', from: 'pi-board-level'
      assert_no_selector '.pi-lines-layer path', visible: :all
      first('.pi-cell[data-iteration-id] > .pi-cell__load').click
      assert_selector '.pi-cell.pi-cell--line-selected'
      assert_selector '.pi-board-lines path.pi-line--string', visible: :all, count: 1
      assert_selector '.pi-board-lines text.pi-line__count', visible: :all, text: '1'
    end
  end

  # PB-221: ‹ and › step through the matches like Shift+Enter and Enter. PB-217: "Show on the board" opens the
  # row of a card behind "+ n more".
  def test_the_step_buttons_walk_the_matches_and_show_on_the_board_opens_a_hidden_card
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      board.task(iteration: 1, team: 'Alpha', subject: 'Bake the cake')
      5.times { board.task(iteration: 1, team: 'Alpha') }
      hidden = board.task(iteration: 1, team: 'Alpha', subject: 'Hidden task')
      open_board(board)

      fill_in 'pi-card-filter-search', with: 'Bake'
      assert_selector '#pi-card-filter-count', text: '1 of 2'
      find('.pi-search__step[data-step="1"]').click
      find('.pi-search__step[data-step="1"]').click
      assert_selector '#pi-card-filter-count', text: '2 of 2'
      find('.pi-search__step[data-step="-1"]').click
      assert_selector '#pi-card-filter-count', text: '1 of 2'

      assert_selector "#pi-board .pi-card--beyond[data-issue-id='#{hidden.id}']", visible: :all
      find('#pi-side-tab-plan_check').click
      # The finding sits in the folded group of its person and iteration: the button is clicked by script.
      execute_script("document.querySelector(\"#pi-board-plan-check li[data-issue-id='#{hidden.id}'] .pi-plan-check__show\").click()")
      assert_selector "#pi-board .pi-card[data-issue-id='#{hidden.id}']", visible: true
    end
  end

  # PB-220: saving in the Task tab keeps the card open with the saved value, and closing the tab ends the
  # card's selection, frame and lines.
  def test_the_task_tab_stays_open_after_a_save_and_close_ends_the_selection
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      open_board(board)

      card(task).find('.pi-card__subject').click
      assert_selector "#pi-board .pi-card--line-selected[data-issue-id='#{task.id}']"
      fill_in 'pi-panel-subject', with: 'Bake the rolls'
      click_button 'Save'
      assert_selector '#pi-board .pi-card__subject', text: 'Bake the rolls'
      assert_selector '#pi-side-tab-task[aria-selected="true"]'
      assert_field 'pi-panel-subject', with: 'Bake the rolls'

      find('.pi-card-panel__close').click
      assert_no_selector '#pi-side-tab-task'
      assert_no_selector '#pi-board .pi-card--line-selected'
    end
  end

  # PB-220: the Unplanned tab leaves out features with nothing unplanned until the user asks for them,
  # and counts its cards also when there are none.
  def test_the_unplanned_tab_lists_features_with_nothing_unplanned_on_request
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')
      open_board(board)

      find('#pi-side-tab-unplanned').click
      assert_selector '#pi-side-unplanned-count', text: '0'
      assert_no_selector "#pi-side-unplanned .pi-backlog__feature[data-feature-id='#{feature.id}']"
      check 'pi-side-all-features'
      assert_selector "#pi-side-unplanned .pi-backlog__feature[data-feature-id='#{feature.id}']"
    end
  end

  # PB-220: the features tab counts its features; a check of the plan check folds with a click on its heading,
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

  # PB-804: "Propose fixes" lists a ticked move per red dependency; only the ticked ones are saved,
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

  # PB-805: "Propose a plan" places the unplanned tasks of the PI's features; apply saves them.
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

  # PB-217: a row with more cards in a cell than the cap offers "show all" under its name; "all" per cell
  # shows every card. PB-219: the overview shows every card anyway, so the cap is off there.
  def test_a_row_offers_show_all_and_the_cap_can_show_every_card
    with_backlog_board do |board|
      7.times { board.task(iteration: 1, team: 'Alpha') }
      open_board(board)

      link = find('.pi-row__all', text: 'Show all')
      link.click
      assert_selector '.pi-row__all', text: 'Show fewer'
      assert_no_selector '.pi-card--beyond', visible: :all
      find('.pi-row__all').click
      assert_selector '.pi-card--beyond', visible: :all, count: 2

      find('.pi-menu--rows summary').click
      select 'all', from: 'pi-board-cell-limit'
      assert_no_selector '.pi-card--beyond', visible: :all
      assert_no_selector '.pi-row__all'
      select 'Overview', from: 'pi-board-level'
      assert find('#pi-board-cell-limit', visible: :all).disabled?
    end
  end

  # PB-218: a filter menu ticks all or none of its boxes, closes on Escape and on a click outside it,
  # and the × closes a message.
  def test_a_filter_menu_ticks_all_or_none_and_closes_on_escape
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      open_board(board)

      menu = find('#pi-lane-filter-teams')
      menu.find('summary').click
      menu.click_button 'All'
      assert menu.all('input[type=checkbox]').all?(&:checked?)
      menu.click_button 'None'
      assert menu.all('input[type=checkbox]').none?(&:checked?)
      find('body').send_keys(:escape)
      assert_no_selector '#pi-lane-filter-teams[open]'
      menu.find('summary').click
      find('#content > h2').click
      assert_no_selector '#pi-lane-filter-teams[open]'

      execute_script("const box = document.querySelector('.pi-board-message'); box.textContent = 'Refused'; box.hidden = false;")
      find('.pi-board-message__close').click
      assert_no_selector '.pi-board-message', visible: true
    end
  end

  # PB-215: the second line says only what is set: "→1" on the predecessor, "←1" on the dependent task,
  # the person as a letter in the Teams view, and the tooltip holds number, subject, status, person and estimate.
  def test_the_second_line_of_a_card_says_only_what_is_set
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)

      within(card(first)) { assert_selector '.pi-card__deps', exact_text: '→1' }
      within(card(second)) { assert_selector '.pi-card__deps', exact_text: '←1' }
      assert_match(/\A##{first.id} Bake the bread\n/, card(first)['title'])
    end
  end

  def test_a_search_marks_the_matching_card
    with_backlog_board do |board|
      match = board.task(subject: 'Zopf recipe', iteration: 1, team: 'Alpha')
      other = board.task(subject: 'Other', iteration: 1, team: 'Alpha')

      open_board(board, q: 'zopf')

      assert_equal 'true', card(match)['data-match']
      assert_nil card(other)['data-match']
    end
  end

  def test_a_collapsed_row_stays_collapsed_after_a_refresh
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      open_board(board)

      find('.pi-board__team', text: 'Alpha').find('.pi-lane-arrow').click
      assert_selector '.pi-board__team.pi-lane--collapsed', text: 'Alpha'
      task.reload.update!(subject: 'Changed meanwhile')
      refresh

      assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}'] .pi-card__subject", text: 'Changed meanwhile', visible: :all
      assert_selector '.pi-board__team.pi-lane--collapsed', text: 'Alpha'
    end
  end

  # IAEDP-159: the feature search of "Add task" takes non-matching features out
  # of the list (Safari shows hidden options), and they come back.
  def test_the_feature_search_of_add_task_narrows_the_list
    with_backlog_board do |board|
      login = board.feature(subject: 'Login', rank: 1000)
      board.feature(subject: 'Billing', rank: 2000)
      board.task(iteration: 1, team: 'Alpha', parent: login)
      open_board(board)

      first('.pi-cell__add-task').click
      within('#pi-board-cell-task') do
        fill_in 'pi-cell-task-feature-query', with: 'log'
        # Taken out of the list, not only hidden: Safari would still show a hidden option.
        assert_equal ["##{login.id} Login"], all('#pi-cell-task-feature option', visible: :all).map { |option| option.text(:all) }
        fill_in 'pi-cell-task-feature-query', with: '', fill_options: { clear: :backspace }
        assert_equal 2, all('#pi-cell-task-feature option', visible: :all).size
      end
    end
  end

  # IAEDP-159: an open breakdown follows the board's refresh instead of polling
  # on its own.
  def test_an_open_breakdown_follows_the_board
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      board.task(iteration: 1, team: 'Alpha', parent: feature, subject: 'First step')
      open_board(board)

      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click # "Break down" shows on the selected feature
      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
      within('#pi-board-breakdown') { assert_text 'First step' }
      board.task(iteration: 1, team: 'Alpha', parent: feature, subject: 'Second step')
      execute_script("document.querySelector('.pi-board-refresh').click()") # the dialog is modal

      within('#pi-board-breakdown') { assert_text 'Second step' }
    end
  end

  # PB-407: the features panel sorts by priority, groups by project and filters
  # by planned state, and remembers the choice.
  def test_the_features_panel_sorts_groups_and_filters
    with_backlog_board do |board|
      low = board.feature(subject: 'Low feature', rank: 1000, priority: 'Low')
      high = board.feature(subject: 'High feature', rank: 2000, priority: 'High')
      board.task(parent: high, iteration: 1, team: 'Alpha')
      open_board(board)
      names = -> { all('#pi-board-features .pi-feature:not([hidden]) .pi-feature__select').map(&:text) }

      assert_equal ['Low feature', 'High feature'], names.call
      select 'Priority', from: 'pi-features-sort'
      assert_equal ['High feature', 'Low feature'], names.call
      # Highest first; Redmine derives a parent's priority from its open task (Normal) by default.
      assert_equal %w[Normal Low], all('#pi-features-priority option').drop(1).map(&:text)
      select 'Not broken down', from: 'pi-features-planned'
      assert_equal ['Low feature'], names.call
      check 'pi-features-group'
      assert_selector '#pi-board-features .pi-features__group', text: board.project.name

      visit current_url
      assert_equal 'priority', find('#pi-features-sort').value
      assert_equal ['Low feature'], names.call
      assert_equal [low.id, high.id].size, all('#pi-board-features .pi-feature', visible: :all).size
    end
  end

  # PB-407: with a priority field, the priorities are offered in their order and
  # "No priority" shows only the features without a value.
  def test_the_features_panel_filters_by_the_priority_field
    with_backlog_board do |board|
      field = IssueCustomField.create!(name: 'Feature priority', field_format: 'list', possible_values: %w[Must Should Could],
                                       is_for_all: true, tracker_ids: [2])
      board.feature(subject: 'Could feature', rank: 1000).update!(custom_field_values: { field.id.to_s => 'Could' })
      board.feature(subject: 'Must feature', rank: 2000).update!(custom_field_values: { field.id.to_s => 'Must' })
      board.feature(subject: 'Open feature', rank: 3000)
      with_settings(plugin_redmine_pi_board: board.settings.merge('feature_priority_field_id' => field.id.to_s)) do
        open_board(board)
        names = -> { all('#pi-board-features .pi-feature:not([hidden]) .pi-feature__select').map(&:text) }

        assert_equal ['Must', 'Could', 'No priority'], all('#pi-features-priority option').drop(1).map(&:text)
        select 'No priority', from: 'pi-features-priority'
        assert_equal ['Open feature'], names.call
        select 'Must', from: 'pi-features-priority'
        assert_equal ['Must feature'], names.call
      end
    end
  end

  # PB-220, PB-407: a long project name in the features panel's project filter
  # does not widen the side panel beyond its 22rem.
  def test_a_long_project_name_does_not_widen_the_side_panel
    with_backlog_board do |board|
      board.project.update!(name: "Product with a deliberately long name #{'x' * 120}")
      board.feature(subject: 'Login', rank: 1000)
      open_board(board)
      assert_selector '#pi-features-project option', text: 'Product with', visible: :all

      assert_operator evaluate_script("document.getElementById('pi-board-side').getBoundingClientRect().width"), :<=, 22 * 16 + 1
    end
  end

  # PB-308: type, name and estimate stand in one line, each under its label, and
  # "Add" comes last, set apart from the data fields.
  def test_the_breakdown_form_is_one_line_with_add_set_apart
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      open_board(board)

      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click # "Break down" shows on the selected feature
      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
      within('#pi-board-breakdown') { find('#pi-breakdown-name') }
      boxes = evaluate_script(<<~JS)
        ['#pi-breakdown-tracker', '#pi-breakdown-name', '#pi-breakdown-days', '.pi-breakdown__actions button',
         'label[for="pi-breakdown-name"]'].map((selector) => {
          const box = document.querySelector(`#pi-board-breakdown ${selector}`).getBoundingClientRect();
          return { left: box.left, right: box.right, top: box.top, bottom: box.bottom };
        })
      JS
      type, name, days, add, label = boxes

      assert_equal 1, [type, name, days, add].map { |box| box['bottom'].round }.uniq.size, 'fields and Add share one line'
      assert_operator type['right'], :<, name['left']
      assert_operator name['right'], :<, days['left']
      assert_operator add['left'] - days['right'], :>=, 2 * (days['left'] - name['right']), 'Add is set apart'
      assert_operator label['bottom'], :<=, name['top'], 'the label stands above its field'
    end
  end

  # PB-308, IAEDP-164 (replaces a test that read the script): name and days are
  # separate fields, Enter in the type list adds the task, the focus goes back
  # to the name and the type stays.
  def test_the_breakdown_adds_a_task_from_its_name_and_days
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      board.task(iteration: 1, team: 'Alpha', parent: feature)
      open_board(board)

      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click # "Break down" shows on the selected feature
      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
      within('#pi-board-breakdown') do
        tracker = find('.pi-breakdown__tracker').value
        fill_in 'pi-breakdown-name', with: 'Sign in with Apple'
        fill_in 'pi-breakdown-days', with: '1,5'
        find('.pi-breakdown__tracker').send_keys(:enter)

        assert_text 'Sign in with Apple'
        assert_equal '', find('.pi-breakdown__name').value
        assert_equal tracker, find('.pi-breakdown__tracker').value
        assert_equal 'pi-breakdown-name', evaluate_script('document.activeElement.id')
      end
      task = Issue.find_by!(subject: 'Sign in with Apple')
      assert_equal [feature.id, 12.0], [task.parent_id, task.estimated_hours]
    end
  end

  # PB-307, IAEDP-164: a task's iteration chosen in the breakdown is saved (the
  # list sent the move with the wrong method before).
  def test_the_breakdown_plans_a_task_in_an_iteration
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      task = board.task(team: 'Alpha', parent: feature, subject: 'Unplanned step', assignee: board.member)
      open_board(board)

      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click # "Break down" shows on the selected feature
      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
      within('#pi-board-breakdown') do
        find(".pi-breakdown__assign[data-kind='iteration']").select(board.version(1).name)
      end

      assert_equal board.version(1).id, wait_for { task.reload.fixed_version_id }
    end
  end

  # PB-405 (replaces a test that read the script): a selected PI-Feature dims the
  # other cards, which stay usable; selecting it again or Escape ends it.
  def test_a_selected_feature_dims_the_other_cards_until_it_ends
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      inside = board.task(iteration: 1, team: 'Alpha', parent: feature)
      outside = board.task(iteration: 1, team: 'Alpha')
      open_board(board)
      select_feature = -> { find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click }

      select_feature.call
      assert_selector '#pi-board.pi-board--feature-selected'
      assert_selector "#pi-board .pi-card--feature[data-issue-id='#{inside.id}']"
      style = evaluate_script("getComputedStyle(document.querySelector('.pi-card[data-issue-id=\"#{outside.id}\"]'))" \
                              '.getPropertyValue("opacity")')
      assert_equal '1', style, 'a dimmed card stays readable and usable'
      select_feature.call
      assert_no_selector '#pi-board.pi-board--feature-selected'

      select_feature.call
      find('body').send_keys(:escape)
      assert_no_selector '#pi-board.pi-board--feature-selected'
    end
  end

  # PB-609 (replaces a test that read the script): a dependency line starts at
  # the dependent task and its arrowhead points at the predecessor.
  def test_a_dependency_line_runs_from_the_dependent_task_to_its_predecessor
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha')
      second = board.task(iteration: 2, team: 'Alpha')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)

      find('summary', text: 'Lines').click
      select 'All', from: 'pi-board-lines-mode'
      line = find('.pi-board-lines path.pi-line', visible: :all)
      assert_match(/\Aurl\(#pi-board-arrow/, line['marker-end'])
      assert_nil line['marker-start']
      start = line['d'][/\AM ([\d.-]+)/, 1].to_f
      dependent = evaluate_script(<<~JS)
        (() => {
          const card = document.querySelector('.pi-card[data-issue-id="#{second.id}"]').getBoundingClientRect();
          return card.left - document.querySelector('.pi-board-canvas').getBoundingClientRect().left;
        })()
      JS
      assert_in_delta dependent, start, 2, 'the line starts at the dependent task'
    end
  end

  # PB-610: the line of a predecessor behind "+ n more" ends at that link instead of being left out.
  def test_a_line_to_a_card_behind_more_ends_at_the_link
    with_backlog_board do |board|
      7.times { board.task(iteration: 1, team: 'Alpha') }
      hidden = board.task(iteration: 1, team: 'Alpha')
      second = board.task(iteration: 2, team: 'Alpha')
      IssueRelation.create!(issue_from: hidden, issue_to: second, relation_type: 'precedes')
      open_board(board)

      assert_selector "#pi-board .pi-card--beyond[data-issue-id='#{hidden.id}']", visible: :all
      find('summary', text: 'Lines').click
      select 'All', from: 'pi-board-lines-mode'
      line = find('.pi-board-lines path.pi-line', visible: :all)
      finish = line['d'][/([\d.-]+) ([\d.-]+)\z/, 2].to_f
      link = evaluate_script(<<~JS)
        (() => {
          const more = document.querySelector('.pi-cell__more').getBoundingClientRect();
          return (more.top + more.bottom) / 2 - document.querySelector('.pi-board-canvas').getBoundingClientRect().top;
        })()
      JS
      assert_in_delta link, finish, 2, 'the line ends at "+ n more"'
    end
  end

  # PB-213 (replaces tests that read the script): compact cards are remembered
  # for the next visit, and the arrow in a row header collapses the row by keyboard.
  def test_the_layout_choices_are_kept_and_rows_collapse_by_keyboard
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      open_board(board)

      select 'Compact', from: 'pi-board-level'
      visit current_url
      assert_selector '#pi-board.pi-board--compact'
      assert_equal 'compact', find('#pi-board-level', visible: :all).value
      # Kept per project: the key names the project, so another project keeps its own choice.
      keys = evaluate_script('Object.keys(window.localStorage)')
      assert_includes keys, "piBoardCompactCards:#{board.project.id}"
      assert_includes keys, "piBoardSideOpen:#{board.project.id}"
      assert_not_includes keys, 'piBoardCompactCards'

      arrow = first('.pi-board__team .pi-lane-arrow')
      arrow.send_keys(:enter)
      assert_equal 'false', arrow['aria-expanded']
      arrow.send_keys(:space)
      assert_equal 'true', arrow['aria-expanded']
    end
  end

  # Customer feedback 27.11.2026: an iteration collapses to a narrow strip, per user and kept in this browser.
  def test_an_iteration_collapses_to_a_strip_and_stays_collapsed
    with_backlog_board do |board|
      task = board.task(iteration: 2, team: 'Alpha')
      open_board(board)

      toggle = all('.pi-board__header .pi-col-toggle').last
      assert_equal 'true', toggle['aria-expanded']
      assert_equal "Collapse #{board.pi.iterations.last.name}", toggle['aria-label']
      toggle.click

      assert_selector '.pi-board__header.pi-col--collapsed', count: 1
      assert_no_selector "#pi-board .pi-card[data-issue-id='#{task.id}']" # hidden in its strip
      strip = 'document.querySelector(".pi-board__header.pi-col--collapsed").getBoundingClientRect().width'
      assert_operator evaluate_script(strip), :<=, 48
      assert_includes evaluate_script('Object.keys(window.localStorage)'), "piBoardCollapsedColumns:#{board.project.id}"

      visit current_url
      assert_selector '.pi-board__header.pi-col--collapsed', count: 1
      find('.pi-board__header.pi-col--collapsed .pi-col-toggle').click
      assert_no_selector '.pi-board__header.pi-col--collapsed'
      assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}']"
    end
  end

  # The open iterations share the freed width: where there is room, two cards sit side by side.
  def test_cards_sit_side_by_side_in_a_wide_iteration
    with_backlog_board do |board|
      first, second = Array.new(2) { board.task(iteration: 1, team: 'Alpha') }
      open_board(board)
      tops = lambda do
        [first, second].map { |task| evaluate_script("document.querySelector('#pi-board .pi-card[data-issue-id=\"#{task.id}\"]').getBoundingClientRect().top") }
      end
      page.driver.browser.manage.window.resize_to(1280, 900)
      assert_operator tops.call.uniq.size, :>, 1, 'one card per line while both iterations share the board'

      all('.pi-board__header .pi-col-toggle').last.click
      assert_selector '.pi-board__header.pi-col--collapsed'
      assert_equal 1, tops.call.uniq.size, 'the wide iteration puts the cards side by side'
    ensure
      page.driver.browser.manage.window.resize_to(1024, 900)
    end
  end

  # PB-213 review: "Collapse all" and "Expand all" act on every row.
  def test_collapse_all_and_expand_all_act_on_every_row
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      board.task(iteration: 1, team: 'Beta')
      open_board(board)

      find('summary', text: 'Rows').click
      click_button 'Collapse all'
      assert_selector '.pi-board__team.pi-lane--collapsed', text: 'Alpha'
      assert_selector '.pi-board__team.pi-lane--collapsed', text: 'Beta'

      click_button 'Expand all'
      assert_no_selector '.pi-board__team.pi-lane--collapsed'
    end
  end

  # PB-218: a message above the board pushes it down; the board is fitted again and still ends inside the window.
  def test_the_board_is_fitted_again_when_a_message_shows
    with_backlog_board do |board|
      40.times { board.task(iteration: 1, team: 'Alpha') }
      open_board(board)
      find('.pi-cell__more').click # all 40 cards: the board is taller than the window
      bottom = 'document.getElementById("pi-board").getBoundingClientRect().bottom <= window.innerHeight'

      assert evaluate_script(bottom)
      execute_script(<<~JS)
        const box = document.querySelector('.pi-board-message');
        box.textContent = 'A refused move gives a message of about 130 characters, which wraps on a small window. '.repeat(2);
        box.hidden = false;
      JS
      assert_selector '.pi-board-message', visible: true
      sleep 0.2 # the resize observer runs after the next layout
      assert evaluate_script(bottom)
    end
  end

  # PB-216: a row shows how many cards it holds, under its name.
  def test_a_row_shows_how_many_cards_it_holds
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      board.task(iteration: 1, team: 'Alpha')
      open_board(board)

      assert_selector '.pi-board__team .pi-board__team-count', exact_text: '2 cards'
      # PB-217: the first line of a cell counts its cards too.
      assert_includes all('.pi-cell > .pi-cell__load').pluck('data-summary'), '2 cards'
    end
  end

  # PB-217: a cell shows its first cards and a link for the rest; the link opens the row.
  def test_a_cell_shows_its_first_cards_and_a_link_for_the_rest
    with_backlog_board do |board|
      7.times { board.task(iteration: 1, team: 'Alpha') }
      open_board(board)

      assert_selector '.pi-cell__more', text: '+ 2 more'
      assert_selector '.pi-card--beyond', count: 2, visible: :all

      find('.pi-cell__more').click
      assert_no_selector '.pi-card--beyond', visible: :all
      assert_selector '.pi-cell__more', text: 'Show fewer'
    end
  end

  # PB-218: focus mode hides the header of Redmine, and the choice is kept for the next visit.
  def test_focus_mode_hides_the_header_of_redmine_and_is_kept
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      open_board(board)

      assert_selector '#header'
      click_button 'Focus'
      assert_no_selector '#header'
      visit current_url
      assert_no_selector '#header'
      click_button 'Focus'
      assert_selector '#header'
    end
  end

  # PB-219: the overview level draws squares, shows every card of a cell, and a click on a cell opens its row as cards.
  def test_the_overview_shows_all_squares_and_a_click_on_a_cell_opens_its_row
    with_backlog_board do |board|
      7.times { board.task(iteration: 1, team: 'Alpha') }
      open_board(board)

      select 'Overview', from: 'pi-board-level'
      assert_selector '#pi-board.pi-board--overview'
      assert_no_selector '.pi-card--beyond', visible: :all
      assert_no_selector '.pi-cell__more'

      execute_script("document.querySelector('.pi-cell').dispatchEvent(new MouseEvent('click', { bubbles: true }))")
      assert_selector '.pi-cell.pi-row--cards'
      assert_selector '.pi-cell__more', text: '+ 2 more'
    end
  end

  # PB-220: the features sit in a tab of the side panel, with a filter; the panel can be closed and opened again.
  def test_the_side_panel_filters_the_features_and_can_be_closed
    with_backlog_board do |board|
      board.feature(subject: 'Gipfeli app')
      open_board(board)
      assert_selector '#pi-board-side [role="tab"][aria-selected="true"]', text: 'Features'
      assert_selector '#pi-board-features .pi-feature'

      fill_in 'pi-side-feature-filter', with: 'zzzzqqqq'
      assert_no_selector '#pi-board-features .pi-feature'
      fill_in 'pi-side-feature-filter', with: ''
      assert_selector '#pi-board-features .pi-feature'

      find('.pi-side__close').click
      assert_no_selector '#pi-board-side'
      find('.pi-side-open').click
      assert_selector '#pi-board-side'
    end
  end

  # PB-220: in a window narrower than 1700 px the side panel starts closed, until the user opens it.
  def test_the_side_panel_starts_closed_in_a_narrow_window
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      page.driver.browser.execute_cdp('Network.clearBrowserCookies')
      log_user('admin', 'admin')
      execute_script('window.localStorage.clear()')
      visit "/projects/#{board.project.identifier}/program_board?pi=#{PiBoardBacklogBoard::PI}"

      assert_selector '.pi-side-open'
      assert_no_selector '#pi-board-side'
      find('.pi-side-open').click
      assert_selector '#pi-board-side'
      visit current_url
      assert_selector '#pi-board-side'
    end
  end

  # PB-220: the findings of one person in one iteration are folded into a group of the plan check.
  def test_the_plan_check_folds_the_findings_of_a_person_in_an_iteration
    with_backlog_board do |board|
      2.times { |n| board.task(subject: "Loose #{n}") }
      open_board(board)

      find('#pi-side-tab-plan_check').click
      assert_selector '.pi-plan-check__group > summary', text: /Unplanned \(2\)/, minimum: 1
    end
  end

  # PB-220: the PI backlog lives in the Unplanned tab of the side panel.
  def test_the_unplanned_tab_holds_the_backlog
    with_backlog_board do |board|
      loose = board.task(subject: 'Not planned yet')
      open_board(board)

      find('#pi-side-tab-unplanned').click
      assert_selector "#pi-side-unplanned #pi-backlog .pi-card[data-issue-id='#{loose.id}']"
      assert_selector '#pi-side-unplanned-count', text: '1'
      assert_no_selector '#pi-board #pi-backlog', visible: :all
    end
  end

  # PB-220: the card opens in the Task tab of the side panel, which does not block the board; Close closes the tab.
  def test_a_click_on_a_card_opens_the_task_tab
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread', estimate: 8)
      open_board(board)

      execute_script("document.querySelector(\".pi-card[data-issue-id='#{task.id}']\").dispatchEvent(new MouseEvent('click', { bubbles: true }))")
      assert_selector '#pi-side-tab-task[aria-selected="true"]'
      assert_field 'pi-panel-subject', with: 'Bake the bread'

      find('.pi-card-panel__close').click
      assert_no_selector '#pi-side-tab-task'

      # Escape closes the tab as well.
      execute_script("document.querySelector(\".pi-card[data-issue-id='#{task.id}']\").dispatchEvent(new MouseEvent('click', { bubbles: true }))")
      assert_selector '#pi-side-tab-task[aria-selected="true"]'
      find('body').send_keys(:escape)
      assert_no_selector '#pi-side-tab-task'
    end
  end

  # PB-221: the search marks while typing, counts, steps with Enter, keeps the search in the address, and Escape clears it.
  def test_the_search_marks_while_typing_and_steps_through_the_matches
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      board.task(iteration: 1, team: 'Alpha', subject: 'Bake the cake')
      board.task(iteration: 1, team: 'Alpha', subject: 'Sell')
      open_board(board)

      field = find('#pi-card-filter-search')
      field.fill_in with: 'bake'
      assert_selector '#pi-card-filter-count', text: '1 of 2'
      assert_selector '.pi-card[data-match]', count: 2
      assert_selector '.pi-card--current-match', count: 1
      assert_includes page.current_url, 'q=bake'

      field.send_keys(:enter)
      field.send_keys(:enter)
      assert_selector '#pi-card-filter-count', text: '2 of 2'

      field.send_keys(:escape)
      assert_no_selector '.pi-card[data-match]'
      assert_not_includes page.current_url, 'q='
    end
  end

  # PB-610: the lines of the dependencies start with the selected card, and the mode is remembered.
  def test_the_lines_menu_defaults_to_the_selected_card_and_remembers_the_mode
    with_backlog_board do |board|
      open_board(board)
      find('.pi-menu--lines summary').click
      assert_equal 'selected', find('#pi-board-lines-mode').value

      select 'All', from: 'pi-board-lines-mode'
      visit page.current_url
      find('.pi-menu--lines summary').click
      assert_equal 'all', find('#pi-board-lines-mode').value
    end
  end

  # PB-222: a task without a PI-Feature has its own symbol, apart from the warning triangle.
  def test_a_task_without_a_feature_has_its_own_symbol
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'No feature')
      open_board(board)

      within(card(task)) { assert_selector '.pi-card__icon--no-feature', text: '◇' }
    end
  end

  # PB-223: the dependency button of a card is a click target of at least 24 x 24 px (WCAG 2.5.8).
  def test_the_dependency_button_of_a_card_is_at_least_24_px
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)

      within(card(first)) do
        button = find('.pi-card__deps')
        assert_operator button.evaluate_script('this.getBoundingClientRect().height'), :>=, 24
        assert_operator button.evaluate_script('this.getBoundingClientRect().width'), :>=, 24
      end
    end
  end

  # PB-215 AC5: a compact card is one line of 22 px (±2), also with a dependency button, which
  # stays at least 24 px wide (PB-223).
  def test_a_compact_card_is_22_px_high_with_and_without_a_dependency_button
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      plain = board.task(iteration: 1, team: 'Alpha', subject: 'Sweep the floor')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)
      select 'Compact', from: 'pi-board-level'
      assert_selector '#pi-board.pi-board--compact'

      [first, plain].each do |task|
        assert_in_delta 22, card(task).evaluate_script('this.getBoundingClientRect().height'), 2, "card ##{task.id}"
      end
      button = card(first).find('.pi-card__deps')
      assert_operator button.evaluate_script('this.getBoundingClientRect().width'), :>=, 24
    end
  end

  # PB-406: "Remove from PI" sits in a menu on the feature in the Features tab, not in the backlog.
  def test_remove_from_pi_sits_in_a_menu_on_the_feature
    with_backlog_board do |board|
      board.feature(subject: 'Gipfeli app')
      open_board(board)

      assert_no_selector '.pi-backlog__remove-feature', visible: :all
      within('#pi-board-features') do
        find('.pi-feature__menu summary').click
        assert_selector '.pi-feature__remove'
      end
    end
  end

  # PB-211: the summary board's switch for partly done features and its product filter, both kept in the address.
  def test_the_summary_board_shows_partly_done_features_and_chosen_products
    with_backlog_board do |board|
      product = Project.generate_with_parent!(board.project, name: 'Zebra app')
      product.trackers = board.project.trackers
      product.enable_module!(:program_board)
      partly = board.feature(subject: 'Half baked')
      board.task(parent: partly).update_columns(status_id: IssueStatus.where(is_closed: true).first.id,
                                                closed_on: Time.zone.local(2026, 11, 4, 12))
      board.task(parent: partly, iteration: 2)
      board.feature.update_column(:project_id, product.id)
      open_board(board)
      visit "/projects/#{board.project.identifier}/program_board/summary?pi=#{PiBoardBacklogBoard::PI}"

      assert_no_selector '.pi-summary__feature'
      check 'Show partly done features'
      assert_selector '.pi-summary__feature--partly', text: "Half baked\n1 of 2 tasks done"
      assert_includes current_url, 'partly=1'

      find('#pi-summary-products summary').click
      within('#pi-summary-products') do
        check board.project.name
        click_button 'Apply'
      end
      assert_selector '.pi-summary__label', text: board.project.name
      assert_no_selector '.pi-summary__label', text: 'Zebra app'
      assert_selector '.pi-summary__feature--partly', text: 'Half baked'
      assert_includes current_url, "products%5B%5D=#{board.project.identifier}"
      assert_includes current_url, 'partly=1'
    end
  end

  # PB-210, PB-211: a long product name wraps in its row label instead of squeezing the time axis.
  def test_a_long_product_name_wraps_on_the_summary_board
    with_backlog_board do |board|
      board.project.update!(name: "Product with a deliberately long name #{'word ' * 30}")
      done = board.feature(subject: 'Done feature')
      board.task(parent: done, iteration: 1).update_columns(status_id: IssueStatus.where(is_closed: true).first.id,
                                                             closed_on: Time.zone.local(2026, 11, 4, 12))
      open_board(board)
      visit "/projects/#{board.project.identifier}/program_board/summary?pi=#{PiBoardBacklogBoard::PI}"

      label = evaluate_script("document.querySelector('.pi-summary__label').getBoundingClientRect().width")
      assert_operator label, :<=, 16 * 16 + 1
    end
  end

  private

  # Waits a moment for a value the page saves in the background.
  def wait_for
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + Capybara.default_max_wait_time
    loop do
      value = yield
      return value if value || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.1
    end
  end
end
