# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# The search and the filter menus above the board.
class BoardSearchSystemTest < PiBoardSystemCase
  # ‹ and › step through the matches like Shift+Enter and Enter. "Show on the board" opens the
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

  # A filter menu ticks all or none of its boxes, closes on Escape and on a click outside it,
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

  def test_a_search_marks_the_matching_card
    with_backlog_board do |board|
      match = board.task(subject: 'Zopf recipe', iteration: 1, team: 'Alpha')
      other = board.task(subject: 'Other', iteration: 1, team: 'Alpha')

      open_board(board, q: 'zopf')

      assert_equal 'true', card(match)['data-match']
      assert_nil card(other)['data-match']
    end
  end

  # A search cleared in the field stays cleared: a card that changes afterwards comes back from
  # the refresh without the mark of the search the page was opened with.
  def test_a_cleared_search_does_not_come_back_with_a_refresh
    with_backlog_board do |board|
      match = board.task(subject: 'Zopf recipe', iteration: 1, team: 'Alpha')
      open_board(board, q: 'zopf')
      assert_equal 'true', card(match)['data-match']

      find('#pi-card-filter-search').send_keys(:escape)
      assert_no_selector '.pi-card[data-match]'
      match.reload.update!(subject: 'Zopf recipe, revised')
      refresh

      assert_selector "#pi-board .pi-card[data-issue-id='#{match.id}'] .pi-card__subject", text: 'revised'
      assert_nil card(match)['data-match']
    end
  end

  # The search marks while typing, counts, steps with Enter, keeps the search in the address, and Escape clears it.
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
      # Its parts: browsers do not agree on the order within the whole value.
      frames = evaluate_script(<<~JS)
        [...document.querySelectorAll('.pi-card[data-match]')].map((card) => {
          const style = getComputedStyle(card);
          return [style.outlineColor, style.outlineStyle, style.outlineWidth].join(' ');
        })
      JS
      assert_equal ['rgb(17, 17, 17) solid 3px', 'rgb(224, 168, 0) solid 2px'], frames, 'the current match is framed dark, the other yellow'
      assert_includes page.current_url, 'q=bake'

      field.send_keys(:enter)
      field.send_keys(:enter)
      assert_selector '#pi-card-filter-count', text: '2 of 2'

      field.send_keys(:escape)
      assert_no_selector '.pi-card[data-match]'
      assert_not_includes page.current_url, 'q='

      # A term of digits only is an issue number, never a part of a subject.
      numbered = board.task(iteration: 1, team: 'Alpha', subject: 'Order 987654321 ovens')
      refresh
      field.fill_in with: 'order 987654321'
      assert_selector '.pi-card[data-match]', count: 1
      field.fill_in with: '987654321'
      assert_no_selector '.pi-card[data-match]'
      field.fill_in with: "##{numbered.id}"
      assert_selector ".pi-card[data-match][data-issue-id='#{numbered.id}']", count: 1
    end
  end
end
