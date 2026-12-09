# frozen_string_literal: true

require_relative '../support/pi_board_system_case'
require_relative '../support/pi_board_window_support'

# The side panel: its Task and Unplanned tabs, and when it is open.
class BoardSidePanelSystemTest < PiBoardSystemCase
  include PiBoardWindowSupport

  # Saving in the Task tab keeps the card open with the saved value, and closing the tab ends the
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
      assert_selector '.pi-card-panel__message.notice[role=status]', text: 'Successful update.'

      # Saving again changes nothing: a hint, not an error.
      click_button 'Save'
      assert_selector '.pi-card-panel__message.warning[role=status]', text: 'Nothing was changed.'
      assert_no_selector '.pi-card-panel__message.error'

      find('.pi-card-panel__close').click
      assert_no_selector '#pi-side-tab-task'
      assert_no_selector '#pi-board .pi-card--line-selected'
    end
  end

  # The Unplanned tab leaves out features with nothing unplanned until the user asks for them,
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

  # In a window narrower than 1700 px the side panel starts closed, until the user opens it.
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

  # The PI backlog lives in the Unplanned tab of the side panel.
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

  # The PI backlog lists the features in rank order with their priority and their unplanned tasks in
  # rank order. A feature dragged to another place gets a new rank and no other feature changes; a
  # planned card dropped on the backlog loses its iteration and keeps its person.
  def test_the_backlog_ranks_the_features_and_takes_back_a_planned_card
    with_backlog_board do |board|
      with_settings(parent_issue_priority: 'independent') do
        second = board.feature(subject: 'Second', rank: 2000)
        first = board.feature(subject: 'First', rank: 1000, priority: 'High')
        later = board.task(parent: first, subject: 'Later', rank: 2000)
        sooner = board.task(parent: first, subject: 'Sooner', rank: 1000)
        person = board.member
        planned = board.task(parent: second, subject: 'Planned', iteration: 1, team: 'Alpha', assignee: person)
        open_board(board)
        features = -> { all('#pi-backlog .pi-backlog__feature[data-feature-id]').map { |group| group['data-feature-id'].to_i } }

        find('#pi-side-tab-unplanned').click
        check 'pi-side-all-features'
        assert_equal [first.id, second.id], features.call
        within("#pi-backlog .pi-backlog__feature[data-feature-id='#{first.id}']") do
          assert_selector '.pi-backlog__priority', text: 'High'
          assert_equal [sooner.id, later.id], all('.pi-card').map { |task| task['data-issue-id'].to_i }
        end

        untouched = second.reload.lock_version
        section = find('#pi-backlog')
        drag(find(".pi-backlog__feature[data-feature-id='#{first.id}'] .pi-backlog__head"), section, near: section, x: 0, y: box(section) + 50)
        assert wait_for { board.rank(first) > 2000 }
        assert_equal untouched, second.reload.lock_version
        assert wait_for { features.call == [second.id, first.id] }

        drag(planned, '#pi-backlog')
        assert_selector "#pi-backlog .pi-backlog__feature[data-feature-id='#{second.id}'] .pi-card[data-issue-id='#{planned.id}']"
        planned.reload
        assert_equal [nil, person.id], [planned.fixed_version_id, planned.assigned_to_id]
      end
    end
  end

  # The Unplanned tab lists each feature's open tasks without an iteration, and last the tasks whose parent is no
  # feature of the PI; planned and closed tasks are not in it.
  def test_the_unplanned_tab_lists_the_open_unplanned_tasks_by_feature_and_the_others_last
    with_backlog_board do |board|
      feature = board.feature(subject: 'Checkout', rank: 1000)
      mine = board.task(parent: feature, subject: 'Pay by card')
      planned = board.task(parent: feature, subject: 'Planned', iteration: 1, team: 'Alpha')
      closed = board.task(parent: feature, subject: 'Closed', closed: true)
      loose = board.task(subject: 'Without a feature')
      open_board(board)

      find('#pi-side-tab-unplanned').click
      groups = all('#pi-backlog .pi-backlog__feature')
      assert_equal [feature.id.to_s, nil], groups.pluck('data-feature-id')
      assert_equal [mine.id.to_s], groups[0].all('.pi-card').pluck('data-issue-id')
      assert_includes groups[1].find('.pi-backlog__head').text, 'Tasks without a PI-Feature'
      assert_equal [loose.id.to_s], groups[1].all('.pi-card').pluck('data-issue-id')
      [planned, closed].each { |task| assert_no_selector "#pi-backlog .pi-card[data-issue-id='#{task.id}']" }
    end
  end

  # The card opens in the Task tab of the side panel, which does not block the board; Close closes the tab.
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

  # In a window of 1700 px or more the panel starts open, 352 px wide, with a number on its tabs. Its tab and whether it is open are kept through a reload and a refresh.
  def test_the_side_panel_starts_open_in_a_wide_window_and_keeps_its_tab_and_state
    with_backlog_board do |board|
      board.feature(subject: 'Gipfeli app')
      changed = board.task(iteration: 1, team: 'Alpha')
      board.task(subject: 'Not planned yet')
      window_of(1800, 900)
      page.driver.browser.execute_cdp('Network.clearBrowserCookies')
      log_user('admin', 'admin')
      execute_script('window.localStorage.clear()')
      visit "/projects/#{board.project.identifier}/program_board?pi=#{PiBoardBacklogBoard::PI}"

      side = find('#pi-board-side')
      assert_equal 'true', find('.pi-side-open')['aria-pressed']
      assert_in_delta 352, box(side, 'width'), 0.5
      assert_equal %w[1 1], [find('#pi-side-features-count').text, find('#pi-side-unplanned-count').text]
      assert_match(/\A\d+\z/, find('#pi-side-count').text)

      find('#pi-side-tab-plan_check').click
      visit current_url
      assert_selector '#pi-side-tab-plan_check[aria-selected="true"]'
      changed.reload.update!(subject: 'Changed meanwhile')
      find('.pi-board-refresh').click
      assert_selector "#pi-board .pi-card[data-issue-id='#{changed.id}'] .pi-card__subject", text: 'Changed meanwhile'
      assert_selector '#pi-side-tab-plan_check[aria-selected="true"]'

      find('.pi-side__close').click
      visit current_url
      assert_selector '#pi-board .pi-board__corner'
      assert_no_selector '#pi-board-side'
      assert_equal 'false', find('.pi-side-open')['aria-pressed']
    ensure
      default_window
    end
  end

  # A feature is one line: swatch, number, name, "n tasks · n d"; "Break down" shows under the selected one.
  def test_a_feature_is_one_line_with_its_tasks_and_days_and_break_down_under_the_selected_one
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')
      2.times { board.task(parent: feature, iteration: 1, team: 'Alpha', estimate: 8) }
      open_board(board)

      item = find(".pi-feature[data-feature-id='#{feature.id}']")
      parts = [item.find('.pi-feature__swatch'), item.find('.pi-feature__id', exact_text: "##{feature.id}"),
               item.find('.pi-feature__select', exact_text: 'Gipfeli app'), item.find('.pi-feature__stats', exact_text: '2 tasks · 2 d')]
      middles = parts.map { |part| part.evaluate_script('(b => b.top + b.height / 2)(this.getBoundingClientRect())') }
      assert_operator middles.max - middles.min, :<=, 3, 'on one line'
      assert_operator box(item), :<, 34
      within(item) { assert_no_selector '.pi-feature__breakdown' }

      item.find('.pi-feature__select').click
      breakdown = item.find('.pi-feature__breakdown', text: 'Break down')
      assert_operator box(breakdown, 'top'), :>=, box(parts.last, 'bottom')
    end
  end

  # A card dragged from the Unplanned tab into a cell is planned there; one dropped on the tab loses its iteration.
  def test_cards_are_planned_from_the_unplanned_tab_and_unplanned_on_it
    with_backlog_board do |board|
      loose = board.task(team: 'Alpha', subject: 'Not planned yet')
      planned = board.task(iteration: 1, team: 'Alpha', subject: 'Planned')
      open_board(board)
      find('#pi-side-tab-unplanned').click

      drag(find("#pi-side-unplanned .pi-card[data-issue-id='#{loose.id}']"), "#{cell('Alpha', board.version(2))} .pi-cell__cards")
      assert_selector "#{cell('Alpha', board.version(2))} .pi-card[data-issue-id='#{loose.id}']"
      assert_no_selector '.pi-card--saving'
      assert_equal board.version(2).id, loose.reload.fixed_version_id

      drag(planned, '#pi-side-unplanned #pi-backlog')
      assert_selector "#pi-side-unplanned .pi-card[data-issue-id='#{planned.id}']"
      assert_no_selector "#pi-board .pi-card[data-issue-id='#{planned.id}']"
      assert_nil planned.reload.fixed_version_id
    end
  end

  # A click frames the card and opens the Task tab at once with "Loading...", not a dialog; the form follows,
  # and Save and Close are inside a window of 1280 x 620 once the page is scrolled down.
  def test_a_click_frames_the_card_and_opens_the_task_tab_at_once_in_a_small_window
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      40.times { board.task(iteration: 1, team: 'Alpha') }
      open_board(board)
      window_of(1280, 620)
      # The answer with the form is held back until the test lets it go.
      execute_script(<<~JS, card(task)['data-panel-url'])
        const [held] = arguments;
        const http = window.PiBoard.http;
        const real = http.html;
        http.html = (url, fallback) => {
          if (url !== held) { return real(url, fallback); }
          const answer = real(url, fallback);
          return new Promise((resolve) => { window.piBoardRelease = () => answer.then(resolve); });
        };
      JS

      card(task).find('.pi-card__subject').click
      assert_selector '#pi-side-tab-task[aria-selected="true"]'
      assert_selector '#pi-board-card-panel', exact_text: 'Loading...'
      assert_selector "#pi-board .pi-card--line-selected[data-issue-id='#{task.id}']"
      assert_equal 'rgb(194, 65, 12) solid 2px', %w[outline-color outline-style outline-width].map { |part| style(card(task), part) }.join(' ')
      assert_no_selector 'dialog[open]'

      evaluate_async_script('window.piBoardRelease().then(() => setTimeout(arguments[0], 0))')
      assert_field 'pi-panel-subject', with: 'Bake the bread'
      # The panel is as high as the window, so it fits once the page is scrolled to its end.
      execute_script('window.scrollTo(0, document.documentElement.scrollHeight)')
      height = evaluate_script('window.innerHeight')
      [find('.pi-card-panel__buttons button', text: 'Save'), find('.pi-card-panel__close')].each do |button|
        assert_operator box(button, 'top'), :>=, 0
        assert_operator box(button, 'bottom'), :<=, height
      end
    ensure
      default_window
    end
  end

  # Without "Edit program board" the Task tab shows the card's fields read-only and offers no Save.
  def test_without_the_right_to_edit_the_task_tab_is_read_only
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      open_board(board, user: board.user_with(:view_issues, :view_program_board))

      card(task).find('.pi-card__subject').click
      assert_field 'pi-panel-subject', with: 'Bake the bread', readonly: true
      %w[pi-panel-assignee pi-panel-iteration pi-panel-team pi-panel-status].each { |id| assert_field id, disabled: true }
      assert_no_button 'Save'
      assert_selector '.pi-card-panel__close'
    end
  end

  def test_dragging_a_card_does_not_open_the_task_tab
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      open_board(board)

      drag(task, "#{cell('Alpha', board.version(2))} .pi-cell__cards")
      assert_selector "#{cell('Alpha', board.version(2))} .pi-card[data-issue-id='#{task.id}']"
      assert_no_selector '.pi-card--saving'
      assert_equal board.version(2).id, task.reload.fixed_version_id
      assert_no_selector '#pi-side-tab-task'
      assert_no_selector '.pi-card--line-selected'
    end
  end
end
