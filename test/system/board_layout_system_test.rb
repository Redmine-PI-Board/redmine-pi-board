# frozen_string_literal: true

require_relative '../support/pi_board_system_case'
require_relative '../support/pi_board_tags_support'
require_relative '../support/pi_board_people_support'
require_relative '../support/pi_board_window_support'

# How a user lays the board out: collapsed rows and iterations, compact cards, the
# cap of cards per cell, focus mode and the overview.
class BoardLayoutSystemTest < PiBoardSystemCase
  include PiBoardTagsSupport
  include PiBoardPeopleSupport
  include PiBoardWindowSupport

  # A row with more cards in a cell than the cap offers "show all" under its name; "all" per cell
  # shows every card. The overview shows every card anyway, so the cap is off there.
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

  # Compact cards are remembered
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

  # A compact card is one line of 22 px whatever its task carries: number, subject, symbols, buttons and, in the
  # Teams view, initials; the tags are left out, and the "Carry over" button of a task in an iteration that has
  # ended fits the line.
  def test_a_compact_card_with_tags_and_a_carry_over_button_is_one_line
    with_backlog_board do |board|
      with_people(board, 'Alpha') do |anna|
        late = board.task(iteration: 1, team: 'Alpha', subject: 'Deliver the rolls', assignee: anna)
        plain = board.task(iteration: 2, team: 'Alpha', subject: 'Bake the bread')
        travel_to Date.new(2026, 11, 20) # iteration 1 has ended, iteration 2 has not
        with_tags({ late.id => %w[api payment security] }) do
          open_board(board, lanes: 'teams')
          assert_selector "#pi-board .pi-card[data-issue-id='#{late.id}'] .pi-card__tag", count: 3

          select 'Compact', from: 'pi-board-level'
          assert_selector '#pi-board.pi-board--compact'
          parts = %w[.pi-card__id .pi-card__subject .pi-card__icon--no-feature .pi-card__carry-over .pi-card__assignee]
          parts.each { |part| assert_selector "#pi-board .pi-card[data-issue-id='#{late.id}'] #{part}", visible: true }
          assert_equal 'MT', card(late).find('.pi-card__assignee').text
          assert_no_selector "#pi-board .pi-card[data-issue-id='#{late.id}'] .pi-card__tag"
          [late, plain].each { |task| assert_in_delta 22, box(card(task)), 2, "card ##{task.id}" }
        end
      end
    end
  end

  # An iteration collapses to a narrow strip, per user and kept in this browser.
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
      default_window
    end
  end

  # "Collapse all" and "Expand all" act on every row.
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

  # A row shows how many cards it holds, under its name.
  def test_a_row_shows_how_many_cards_it_holds
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      board.task(iteration: 1, team: 'Alpha')
      open_board(board)

      assert_selector '.pi-board__team .pi-board__team-count', exact_text: '2 cards'
      # The first line of a cell counts its cards too.
      assert_includes all('.pi-cell > .pi-cell__load').pluck('data-summary'), '2 cards'
    end
  end

  # A cell shows its first cards and a link for the rest; the link opens the row.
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

  # Focus mode hides the header of Redmine, and the choice is kept for the next visit.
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

  # In the overview the squares of a cell sit side by side: a card dropped between two of them
  # gets the rank between theirs, whatever the height of the pointer in the row.
  def test_a_drop_between_two_squares_of_the_overview_ranks_the_card_between_them
    with_backlog_board do |board|
      first, second, third = [1000, 2000, 3000].map { |rank| board.task(iteration: 1, team: 'Alpha', rank: rank) }
      moved = board.task(iteration: 2, team: 'Alpha', rank: 4000)
      open_board(board)
      select 'Overview', from: 'pi-board-level'
      assert_selector '#pi-board.pi-board--overview'

      # Just left of the second square, in the lower half of the row.
      drag(moved, cell('Alpha', board.version(1)), near: card(second), x: -1, y: box(card(second)) * 0.75)
      assert_no_selector '.pi-card--saving'

      assert_operator board.rank(first), :<, board.rank(moved)
      assert_operator board.rank(moved), :<, board.rank(second)
      assert_operator board.rank(second), :<, board.rank(third)
    end
  end

  # The overview level draws squares, shows every card of a cell, and a click on a cell opens its row as cards.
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

  def scroll_board(by) = execute_script("document.getElementById('pi-board').scrollTop = #{by}")
  def stored(key) = evaluate_script("window.localStorage.getItem(#{key.to_json})")

  def cap(choice)
    find('.pi-menu--rows summary').click
    select choice, from: 'pi-board-cell-limit'
    find('.pi-menu--rows summary').click
  end

  # The next PI, with one iteration, and the switch to it in the PI list of the toolbar.
  def next_pi(board)
    Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::OTHER_PI}-I1", status: 'open', effective_date: Date.new(2026, 12, 11))
  end

  def switch_pi
    find("#pi option[value='#{PiBoardBacklogBoard::OTHER_PI}']").select_option
    assert_current_path(/pi=#{PiBoardBacklogBoard::OTHER_PI}/o)
    assert_selector '#pi-board .pi-board__corner'
  end

  def test_the_names_of_a_tall_row_stay_under_the_iteration_header_while_the_board_scrolls
    with_backlog_board do |board|
      with_people(board, 'Alpha') do |anna|
        30.times { board.task(iteration: 2, team: 'Alpha', assignee: anna) }

        open_board(board, lanes: 'teams')
        cap 'all'
        scroll_board(600)
        header = box(first('.pi-board__header'), 'bottom')
        assert_operator box(first('.pi-board__team'), 'top'), :<, header - 300, 'the row has scrolled under the header'
        assert_in_delta header, box(first('.pi-board__team-name'), 'top'), 1

        open_board(board, lanes: 'people')
        cap 'all'
        scroll_board(600)
        header = box(first('.pi-board__header'), 'bottom')
        assert_operator box(first('.pi-board__lane'), 'top'), :<, header - 300, 'the lane has scrolled under the header'
        assert_in_delta header, box(first('.pi-board__team-header'), 'top'), 1
        assert_in_delta header, box(first('.pi-board__team-load'), 'top'), 1
        assert_in_delta box(first('.pi-board__team-header'), 'bottom'), box(first('.pi-board__lane .pi-board__team-name'), 'top'), 1
      end
    end
  end

  # A team of the People view collapses to its own line, which keeps its loads and counts its people and
  # cards; it stays collapsed after a reload, a refresh and a switch to another PI of the project.
  def test_a_team_of_the_people_view_collapses_to_its_line_and_stays_collapsed
    with_backlog_board do |board|
      with_people(board, 'Alpha', 'Alpha') do |anna, ben|
        changed = board.task(iteration: 1, team: 'Alpha', assignee: anna)
        board.task(iteration: 1, team: 'Alpha', assignee: anna)
        board.task(iteration: 2, team: 'Alpha', assignee: ben)
        next_pi(board)
        open_board(board)
        team = find('.pi-board__team-header', text: 'Alpha')
        assert_equal '2 people · 3 cards', team.find('.pi-board__team-count').text
        assert_selector '.pi-board__lane', text: anna.name

        team.find('.pi-lane-arrow').click
        collapsed = lambda do
          assert_selector '.pi-board__team-header.pi-lane--collapsed', text: 'Alpha'
          assert_no_selector '.pi-board__lane', text: anna.name
          assert_no_selector '.pi-board__lane', text: ben.name
        end
        collapsed.call
        assert_equal '2 people · 3 cards', find('.pi-board__team-header .pi-board__team-count').text
        assert_selector '.pi-board__team-load .pi-cell__load', count: 2

        visit current_url
        collapsed.call
        changed.reload.update!(subject: 'Changed meanwhile')
        refresh
        assert_selector "#pi-board .pi-card[data-issue-id='#{changed.id}'] .pi-card__subject", text: 'Changed meanwhile', visible: :all
        collapsed.call
        switch_pi
        collapsed.call
      end
    end
  end

  # The arrow is a button of its own that collapses the row to its first line; "Add absence" sits beside it.
  def test_the_arrow_of_a_row_is_a_button_of_its_own_beside_add_absence
    with_backlog_board do |board|
      board.project.trackers << Tracker.find(3)
      extra = { 'tracker_roles' => board.settings['tracker_roles'].merge('3' => 'absence'), 'absence_project_id' => board.project.id.to_s }
      with_people(board, 'Alpha', extra: extra) do |anna|
        task = board.task(iteration: 1, team: 'Alpha', assignee: anna)
        open_board(board)

        name = find('.pi-board__lane .pi-board__team-name', text: anna.name)
        arrow = name.find(:css, ':scope > button.pi-lane-arrow')
        name.find(:css, ':scope > button.pi-lane__absence', text: 'Add absence')
        within(arrow) { assert_no_selector :css, '*', visible: :all } # nothing inside the arrow
        assert_equal 'true', arrow['aria-expanded']

        arrow.click
        assert_equal 'false', arrow['aria-expanded']
        assert_no_selector "#pi-board .pi-card[data-issue-id='#{task.id}']"
        assert_selector ".pi-cell.pi-lane--collapsed[data-assignee-id='#{anna.id}'] > .pi-cell__load", count: 2
      end
    end
  end

  def test_no_cell_scrolls_whatever_its_number_of_cards
    with_backlog_board do |board|
      30.times { board.task(iteration: 1, team: 'Alpha') }
      open_board(board)

      [5, 'all'].each do |choice|
        cap choice.to_s
        scrolling = evaluate_script(<<~JS)
          [...document.querySelectorAll('#pi-board .pi-cell, #pi-board .pi-cell__cards')].filter((node) =>
            ['auto', 'scroll'].includes(getComputedStyle(node).overflowY) || node.scrollHeight > node.clientHeight + 1).length
        JS
        assert_equal 0, scrolling, "cells that scroll with the cap #{choice}"
      end
      assert evaluate_script("(b => b.scrollHeight > b.clientHeight && getComputedStyle(b).overflowY === 'auto')(document.getElementById('pi-board'))"),
             'the board itself scrolls'
    end
  end

  def test_the_cap_offers_3_5_10_or_all_cards_and_starts_at_5
    with_backlog_board do |board|
      7.times { board.task(iteration: 1, team: 'Alpha') }
      5.times { board.task(iteration: 1, team: 'Beta') }
      open_board(board)

      assert_equal %w[3 5 10 all], all('#pi-board-cell-limit option', visible: :all).map { |option| option.text(:all) }
      assert_equal '5', find('#pi-board-cell-limit', visible: :all).value
      within(cell('Alpha', board.version(1))) do
        assert_selector '.pi-card', count: 5
        assert_selector '.pi-cell__more', exact_text: '+ 2 more'
      end
      within(cell('Beta', board.version(1))) do
        assert_selector '.pi-card', count: 5
        assert_no_selector '.pi-cell__more'
      end

      cap '3'
      within(cell('Beta', board.version(1))) { assert_selector '.pi-cell__more', exact_text: '+ 2 more' }
      within(cell('Alpha', board.version(1))) { assert_selector '.pi-card', count: 3 }
    end
  end

  # "+ n more" opens every cell of its row and only that row; the links then read "Show fewer".
  # "Show all" is offered only under rows with a cell over the cap.
  def test_more_opens_the_whole_row_and_no_other
    with_backlog_board do |board|
      7.times { board.task(iteration: 1, team: 'Alpha') }
      6.times { board.task(iteration: 2, team: 'Alpha') }
      7.times { board.task(iteration: 1, team: 'Beta') }
      board.task(iteration: 1)
      open_board(board)
      find('.pi-board__team', text: 'Beta').assert_selector('.pi-row__all', exact_text: 'Show all')
      find('.pi-board__team', text: 'No team').assert_no_selector('.pi-row__all') # no cell of the row is over the cap

      find(cell('Alpha', board.version(1))).find('.pi-cell__more').click
      [cell('Alpha', board.version(1)), cell('Alpha', board.version(2))].each do |selector|
        within(selector) do
          assert_no_selector '.pi-card--beyond', visible: :all
          assert_selector '.pi-cell__more', exact_text: 'Show fewer'
        end
      end
      find('.pi-board__team', text: 'Alpha').assert_selector('.pi-row__all', exact_text: 'Show fewer')
      within(cell('Beta', board.version(1))) { assert_selector '.pi-cell__more', exact_text: '+ 2 more' }
    end
  end

  # The cap and the opened rows are kept per project: after a reload, a refresh and a switch of PI.
  def test_the_cap_and_the_opened_rows_are_kept_per_project
    with_backlog_board do |board|
      changed = board.task(iteration: 1, team: 'Alpha')
      6.times { board.task(iteration: 1, team: 'Alpha') }
      7.times { board.task(iteration: 1, team: 'Beta') }
      later = next_pi(board)
      7.times { board.task(team: 'Beta').update!(fixed_version: later) }
      open_board(board)

      cap '3'
      find(cell('Beta', board.version(1))).find('.pi-cell__more').click
      kept = lambda do
        assert_equal '3', find('#pi-board-cell-limit', visible: :all).value
        assert_selector ".pi-cell[data-team-id='Beta'] .pi-cell__more", exact_text: 'Show fewer'
      end
      kept.call
      within(cell('Alpha', board.version(1))) { assert_selector '.pi-cell__more', exact_text: '+ 4 more' }

      visit current_url
      kept.call
      changed.reload.update!(subject: 'Changed meanwhile')
      refresh
      assert_selector "#pi-board .pi-card[data-issue-id='#{changed.id}'] .pi-card__subject", text: 'Changed meanwhile', visible: :all
      kept.call
      switch_pi
      kept.call

      id = board.project.id
      assert_equal '3', stored("piBoardCellLimit:#{id}")
      assert_includes JSON.parse(stored("piBoardCollapsedRows:#{id}")), 'all:team:Beta'
      assert_nil stored('piBoardCellLimit')
    end
  end

  # The first line of a cell: the load (red over capacity), the cards and the warnings, right after a move.
  def test_the_first_line_of_a_cell_shows_load_cards_and_warnings_and_follows_a_move
    with_backlog_board do |board|
      with_people(board, 'Alpha') do |anna| # the capacity of the team is that of its people
        PiBoardCapacity.create!(user: anna, version: board.version(2), days: 1)
        PiBoardCapacity.create!(user: anna, version: board.version(1), days: 10)
        # Without an assignee a task has no forecast, so the only warning is the dependency in the wrong order.
        moved = board.task(iteration: 1, team: 'Alpha', estimate: 8)
        dependent = board.task(iteration: 1, team: 'Alpha', estimate: 8)
        IssueRelation.create!(issue_from: board.task(iteration: 2, team: 'Alpha', estimate: 8), issue_to: dependent, relation_type: 'precedes')
        4.times { board.task(iteration: 2, team: 'Alpha', estimate: 8) }
        open_board(board, lanes: 'teams')
        load = ->(number) { find("#{cell('Alpha', board.version(number))} > .pi-cell__load") }
        summary = ->(number, text) { assert_selector "#{cell('Alpha', board.version(number))} > .pi-cell__load[data-summary='#{text}']" }
        after = ->(node) { node.evaluate_script("getComputedStyle(this, '::after').content") }

        summary.call(1, '2 cards · ⚠ 1')
        assert_equal '" · 2 cards · ⚠ 1"', after.call(load.call(1))
        summary.call(2, '5 cards · ⚠ 1')
        assert_includes load.call(2)[:class], 'pi-cell__load--over'
        assert_equal 'rgb(179, 38, 30)', style(load.call(2), 'color')
        assert_not_includes load.call(1)[:class], 'pi-cell__load--over'
        within(cell('Alpha', board.version(2))) { assert_no_selector '.pi-cell__more' }

        drag(moved, "#{cell('Alpha', board.version(2))} .pi-cell__cards")
        assert_no_selector '.pi-card--saving'
        assert_equal board.version(2).id, moved.reload.fixed_version_id
        within(cell('Alpha', board.version(2))) { assert_selector '.pi-cell__more', exact_text: '+ 1 more' }
        summary.call(2, '6 cards · ⚠ 1')
        summary.call(1, '1 card · ⚠ 1')
        assert_selector "#{cell('Alpha', board.version(2))} > .pi-cell__load", text: %r{\A6 / 1 d}
      end
    end
  end

  # "+" in a cell is a 24 x 24 px button named "Add task" that opens the form for that cell; a locked
  # iteration has none.
  def test_the_plus_of_a_cell_opens_add_task_for_that_cell_and_a_locked_iteration_has_none
    with_backlog_board do |board|
      board.version(2).update!(status: 'locked')
      open_board(board)

      assert_no_selector ".pi-cell[data-iteration-id='#{board.version(2).id}'] .pi-cell__add-task", visible: :all
      plus = find("#{cell('Beta', board.version(1))} .pi-cell__add-task")
      assert_equal ['Add task', 'Add task'], [plus['title'], plus['aria-label']]
      assert_operator box(plus, 'width'), :>=, 24
      assert_operator box(plus), :>=, 24

      plus.click
      within('#pi-board-cell-task[open]') do
        assert_equal 'Beta', find('#pi-cell-task-team').value
        assert_equal board.version(1).id.to_s, find('#pi-cell-task-iteration').value
      end
    end
  end

  # A card dropped into a full cell is saved; at the end it is counted by "+ n more", at the top it shows.
  def test_a_card_dropped_into_a_full_cell_is_saved_and_shown_or_counted
    with_backlog_board do |board|
      full = Array.new(5) { |n| board.task(iteration: 2, team: 'Alpha', rank: (n + 1) * 1000) }
      last, top = Array.new(2) { |n| board.task(iteration: 1, team: 'Alpha', rank: (n + 10) * 1000) }
      open_board(board)

      drag(last, "#{cell('Alpha', board.version(2))} .pi-cell__cards") # at the end of the cell
      assert_no_selector '.pi-card--saving'
      assert_equal board.version(2).id, last.reload.fixed_version_id
      within(cell('Alpha', board.version(2))) { assert_selector '.pi-cell__more', exact_text: '+ 1 more' }
      assert_selector "#pi-board .pi-card--beyond[data-issue-id='#{last.id}']", visible: :all

      drag(top, cell('Alpha', board.version(2)), near: card(full.first), x: 4, y: 2) # at the top of the cell
      assert_no_selector '.pi-card--saving'
      assert_equal board.version(2).id, top.reload.fixed_version_id
      assert_selector "#pi-board #{cell('Alpha', board.version(2))} .pi-card:not(.pi-card--beyond)[data-issue-id='#{top.id}']"
      within(cell('Alpha', board.version(2))) { assert_selector '.pi-cell__more', exact_text: '+ 2 more' }
    end
  end

  # The board fills the window down to 10 to 14 px above its lower edge, in both views, at the sizes of a
  # laptop and of a large screen, after every resize, also when the toolbar wraps.
  def test_the_board_ends_10_to_14_px_above_the_lower_edge_of_the_window
    with_backlog_board do |board|
      with_people(board, 'Alpha') do |anna|
        40.times { board.task(iteration: 1, team: 'Alpha', assignee: anna) }
        sizes = [[1280, 620], [1536, 750], [1920, 950], [1280, 620]]
        %w[teams people].each do |lanes|
          open_board(board, lanes: lanes)
          cap 'all'
          sizes.each do |width, height|
            window_of(width, height)
            gap = -> { evaluate_script("window.innerHeight - document.getElementById('pi-board').getBoundingClientRect().bottom") }
            assert wait_for { gap.call.between?(10, 14) },
                   "#{lanes} view at #{width} x #{height}: #{gap.call.round(1)} px, the board starts at " \
                   "#{box(find('#pi-board'), 'top').round} px of #{evaluate_script('window.innerHeight')} px"
          end
          assert_operator box(find('.pi-board-toolbar')), :>, 40, 'the toolbar wraps at 1280 px'
        end
      end
    ensure
      default_window
    end
  end

  # Focus mode hides Redmine's top menu, header and project menu, and its button shows as pressed, also after a reload.
  def test_focus_mode_hides_the_menus_of_redmine_and_shows_as_pressed
    with_backlog_board do |board|
      open_board(board)
      %w[#top-menu #header #main-menu].each { |part| assert_selector part }
      assert_equal 'false', find('#pi-board-focus')['aria-pressed']

      click_button 'Focus'
      2.times do
        %w[#top-menu #header #main-menu].each { |part| assert_no_selector part }
        assert_equal 'true', find('#pi-board-focus')['aria-pressed']
        visit current_url
      end
    end
  end

  # A refused move or carry-over shows its message right under the toolbar, inside a small window, with
  # a button that closes it.
  def test_a_refused_move_shows_its_message_under_the_toolbar_inside_the_window
    with_backlog_board do |board|
      40.times { board.task(iteration: 2, team: 'Alpha') }
      moved = board.task(iteration: 2, team: 'Alpha')
      carried = board.task(iteration: 1, team: 'Alpha') # iteration 1 has ended: "Carry over"
      open_board(board)
      window_of(1280, 620)
      cap 'all'
      message = '.pi-board-message[role="alert"]'
      placed = lambda do
        shown = find(message, visible: true)
        assert_in_delta box(find('.pi-board-toolbar'), 'bottom'), box(shown, 'top'), 12
        assert_operator box(shown, 'bottom'), :<=, evaluate_script('window.innerHeight')
        find('.pi-board-message__close').click
        assert_no_selector message, visible: true
      end

      moved.reload.update!(subject: 'Changed meanwhile') # its card is stale now
      drag(moved, "#{cell('Alpha', board.version(1))} .pi-cell__cards")
      placed.call
      assert_equal board.version(2).id, moved.reload.fixed_version_id

      # The board asks again after the refusal. Once it has, the next change is one it does not know of.
      assert_selector "#pi-board .pi-card[data-issue-id='#{moved.id}'] .pi-card__subject", text: 'Changed meanwhile', visible: :all
      carried.reload.update!(subject: 'Changed meanwhile')
      card(carried).find('.pi-card__carry-over').click
      placed.call
      assert_equal board.version(1).id, carried.reload.fixed_version_id
    ensure
      default_window
    end
  end

  def test_the_overview_draws_squares_of_8_px_in_the_colour_of_their_feature
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')
      normal = board.task(parent: feature, iteration: 2, team: 'Alpha')
      warned = board.task(parent: feature, iteration: 1, team: 'Alpha', estimate: 8)
      IssueRelation.create!(issue_from: board.task(parent: feature, iteration: 2, team: 'Alpha'), issue_to: warned, relation_type: 'precedes')
      closed = board.task(parent: feature, iteration: 2, team: 'Alpha', closed: true)
      loose = board.task(iteration: 2, team: 'Alpha')
      open_board(board)
      colour = find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__swatch").evaluate_script('getComputedStyle(this).backgroundColor')
      select 'Overview', from: 'pi-board-level'
      assert_selector '#pi-board.pi-board--overview'

      [normal, warned, closed, loose].each { |task| assert_equal [8, 8], [box(card(task), 'width'), box(card(task))], "##{task.id}" }
      assert_equal colour, style(card(normal), 'background-color')
      assert_equal 'rgb(179, 38, 30)', style(card(warned), 'border-top-color')
      assert_equal '0.35', style(card(closed), 'opacity')
      assert_equal ['rgb(255, 255, 255)', 'dotted'], [style(card(loose), 'background-color'), style(card(loose), 'border-top-style')]
      # Each cell still says its load, its cards and its warnings.
      assert_selector "#{cell('Alpha', board.version(1))} > .pi-cell__load[data-summary='1 card · ⚠ 1']", text: /\A1 d/
    end
  end

  # A square shows its card's tooltip and opens its Task tab; a selected PI-Feature or a search fades the other
  # squares and frames those that match.
  def test_a_square_has_the_tooltip_and_click_of_its_card_and_fades_with_a_feature_or_a_search
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app', rank: 1000)
      inside = board.task(parent: feature, iteration: 2, team: 'Alpha', subject: 'Bake the bread')
      outside = board.task(iteration: 2, team: 'Alpha', subject: 'Sweep the floor')
      open_board(board)
      select 'Overview', from: 'pi-board-level'
      assert_selector '#pi-board.pi-board--overview'

      card(inside).hover
      assert_selector '#pi-board-tip', visible: true, text: "##{inside.id} Bake the bread"
      card(inside).click
      assert_selector '#pi-side-tab-task[aria-selected="true"]'
      assert_field 'pi-panel-subject', with: 'Bake the bread'
      find('.pi-card-panel__close').click

      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click
      assert_selector '#pi-board.pi-board--feature-selected'
      assert_equal %w[1 0.25], [style(card(inside), 'opacity'), style(card(outside), 'opacity')]
      assert_equal 'rgb(17, 17, 17)', style(card(inside), 'border-top-color')
      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click
      assert_no_selector '#pi-board.pi-board--feature-selected'

      fill_in 'pi-card-filter-search', with: 'sweep'
      assert_selector "#pi-board .pi-card[data-match][data-issue-id='#{outside.id}']"
      assert_equal %w[0.3 1], [style(card(inside), 'opacity'), style(card(outside), 'opacity')]
      assert_equal ['rgb(17, 17, 17)', %w[0px 0px 0px 2px]], shadow(card(outside))
    end
  end

  # Collapsed rows are kept under the project's own key: another project's and the old key without the
  # project are not read.
  def test_collapsed_rows_are_kept_per_project_and_the_old_key_is_not_read
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      board.task(iteration: 1, team: 'Beta')
      open_board(board)
      id = board.project.id
      execute_script(<<~JS)
        window.localStorage.setItem('piBoardCollapsedRows', '["team:Alpha","team:Beta"]');
        window.localStorage.setItem('piBoardCollapsedRows:#{id + 1000}', '["team:Alpha","team:Beta"]');
      JS
      visit current_url
      assert_selector '.pi-board__team', text: 'Beta'
      assert_no_selector '.pi-lane--collapsed'

      find('.pi-board__team', text: 'Alpha').find('.pi-lane-arrow').click
      assert_selector '.pi-board__team.pi-lane--collapsed', text: 'Alpha'
      assert_equal ['team:Alpha'], JSON.parse(stored("piBoardCollapsedRows:#{id}"))
      assert_equal '["team:Alpha","team:Beta"]', stored("piBoardCollapsedRows:#{id + 1000}")
      visit current_url
      assert_selector '.pi-board__team.pi-lane--collapsed', text: 'Alpha'
      assert_no_selector '.pi-board__team.pi-lane--collapsed', text: 'Beta'
    end
  end

  # Tab reaches every control of the toolbar, the board and the side panel, and each one but the select
  # boxes shows an outline while it has the focus (Redmine's stylesheet only turns a select's border blue).
  def test_every_control_is_reached_with_tab_and_shows_a_focus_outline
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')
      first = board.task(parent: feature, iteration: 2, team: 'Alpha', subject: 'Bake the bread')
      IssueRelation.create!(issue_from: first, issue_to: board.task(iteration: 2, team: 'Beta'), relation_type: 'precedes')
      6.times { board.task(iteration: 1, team: 'Alpha') }
      open_board(board)
      count = evaluate_script(<<~JS)
        (() => {
          const roots = [...document.querySelectorAll('.pi-board-toolbar, #pi-board, #pi-board-side')];
          const nodes = roots.flatMap((root) => [...root.querySelectorAll('a[href], button, summary, select, input, textarea, [tabindex]')])
            .filter((node) => node.tabIndex >= 0 && !node.disabled && node.type !== 'hidden' && node.getClientRects().length > 0)
            // The content of a closed menu is reached once Enter has opened it.
            .filter((node) => !node.closest('details:not([open]) > :not(summary)'));
          nodes.forEach((node, index) => { node.dataset.tabProbe = index; });
          return nodes.length;
        })()
      JS
      execute_script('document.activeElement.blur()')

      reached = {}
      (count + 150).times do
        break if reached.size == count

        page.driver.browser.action.send_keys(:tab).perform
        probe, name, outlined = evaluate_script(<<~JS)
          (node => [node.dataset.tabProbe ?? null, `${node.tagName} ${node.className || node.id} ${node.textContent.trim().slice(0, 20)}`,
                    (s => s.outlineStyle !== 'none' && parseFloat(s.outlineWidth) > 0)(getComputedStyle(node))])(document.activeElement)
        JS
        reached[probe] = [name, outlined] if probe
      end
      missed = evaluate_script("[...document.querySelectorAll('[data-tab-probe]')].map((n) => n.dataset.tabProbe)") - reached.keys
      assert_empty missed.map { |probe| evaluate_script("document.querySelector('[data-tab-probe=\"#{probe}\"]').outerHTML.slice(0, 120)") },
                   'controls Tab does not reach'
      assert_empty reached.values.reject { |_name, outlined| outlined }.map(&:first).uniq,
                   'controls without a focus outline'
      assert_operator count, :>, 30
    end
  end
end
