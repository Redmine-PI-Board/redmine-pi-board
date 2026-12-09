# frozen_string_literal: true

require_relative '../support/pi_board_system_case'
require_relative '../support/pi_board_people_support'

# The search and the filter menus above the board.
class BoardSearchSystemTest < PiBoardSystemCase
  include PiBoardPeopleSupport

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

  # A board opened with a search brings its first match into view, here from far down a long row.
  def test_a_search_brings_the_first_match_into_view
    with_backlog_board do |board|
      30.times { board.task(iteration: 1, team: 'Alpha') }
      far = board.task(iteration: 1, team: 'Alpha', subject: 'Zopf recipe')
      board.task(iteration: 2, team: 'Beta', subject: 'Zopf for Sunday')
      open_board(board, q: 'zopf')

      assert_selector "#pi-board .pi-card--current-match[data-issue-id='#{far.id}']"
      inside = <<~JS
        (() => {
          const box = document.getElementById('pi-board').getBoundingClientRect();
          const card = document.querySelector("#pi-board .pi-card[data-issue-id='#{far.id}']").getBoundingClientRect();
          return card.top >= box.top && card.bottom <= box.bottom && card.top < window.innerHeight;
        })()
      JS
      assert wait_for { evaluate_script(inside) }
      assert_operator evaluate_script("document.getElementById('pi-board').scrollTop"), :>, 0
    end
  end

  def assert_count(text) = assert_selector('#pi-card-filter-count', exact_text: text, visible: :all)

  # Typing marks the matches and shows the count within 0.3 s, measured in the page from the input to the mark.
  def test_typing_marks_the_matches_and_counts_them_within_0_3_s
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      board.task(iteration: 2, team: 'Beta', subject: 'Bake the cake')
      20.times { board.task(iteration: 1, team: 'Alpha') }
      open_board(board)

      elapsed = evaluate_async_script(<<~JS)
        const done = arguments[0];
        const field = document.getElementById('pi-card-filter-search');
        const start = performance.now();
        field.value = 'bake';
        field.dispatchEvent(new Event('input', { bubbles: true }));
        const wait = () => {
          if (document.querySelectorAll('#pi-board .pi-card[data-match]').length === 2 &&
              document.getElementById('pi-card-filter-count').textContent !== '') { done(performance.now() - start); } else { requestAnimationFrame(wait); }
        };
        wait();
      JS
      assert_operator elapsed, :<=, 300
      assert_count '1 of 2'
    end
  end

  # Digits find exactly that issue number, not a number that starts with them; other terms ignore case.
  def test_digits_find_one_issue_number_exactly_and_words_ignore_case
    with_backlog_board do |board|
      bread = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      board.task(iteration: 1, team: 'Alpha', subject: 'Sell')
      open_board(board)
      field = find('#pi-card-filter-search')

      field.fill_in with: 'BAKE'
      assert_selector ".pi-card[data-match][data-issue-id='#{bread.id}']", count: 1
      field.fill_in with: bread.id.to_s[0..-2]
      assert_no_selector '.pi-card[data-match]'
      field.fill_in with: bread.id.to_s
      assert_selector '.pi-card[data-match]', count: 1
      assert_selector ".pi-card[data-match][data-issue-id='#{bread.id}']"
    end
  end

  # Enter and Shift+Enter wrap at the ends; the current match has a dark frame and is shown, also when it
  # is behind "+ n more" or in a collapsed row. "+ n more" names the matches it hides.
  def test_enter_wraps_and_the_current_match_is_framed_and_opened_where_it_hides
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Zopf one')
      4.times { board.task(iteration: 1, team: 'Alpha') }
      beyond = board.task(iteration: 1, team: 'Alpha', subject: 'Zopf two') # the sixth card: behind "+ 1 more"
      collapsed = board.task(iteration: 1, team: 'Beta', subject: 'Zopf three')
      open_board(board)
      find('.pi-board__team', text: 'Beta').find('.pi-lane-arrow').click
      assert_selector '.pi-board__team.pi-lane--collapsed', text: 'Beta'

      field = find('#pi-card-filter-search')
      field.fill_in with: 'zopf'
      assert_count '1 of 3'
      assert_selector '.pi-cell__more', exact_text: '+ 1 more · 1 match'

      field.send_keys(:enter)
      assert_selector "#pi-board .pi-card--current-match[data-issue-id='#{first.id}']"
      field.send_keys(:enter)
      assert_count '2 of 3'
      assert_selector "#pi-board .pi-card--current-match[data-issue-id='#{beyond.id}']", visible: true
      field.send_keys(:enter)
      assert_count '3 of 3'
      assert_no_selector '.pi-board__team.pi-lane--collapsed', text: 'Beta'
      assert_selector "#pi-board .pi-card--current-match[data-issue-id='#{collapsed.id}']", visible: true
      field.send_keys(:enter)
      assert_count '1 of 3'
      field.send_keys([:shift, :enter])
      assert_count '3 of 3'
      assert_selector "#pi-board .pi-card--current-match[data-issue-id='#{collapsed.id}']"
      frame = card(collapsed).evaluate_script("['Color', 'Style', 'Width'].map((part) => getComputedStyle(this)['outline' + part]).join(' ')")
      assert_equal 'rgb(17, 17, 17) solid 3px', frame
    end
  end

  # A jump to a match in a collapsed team of the People view opens the team; a match in the Unplanned tab
  # is counted and opens the tab.
  def test_a_jump_opens_a_collapsed_team_and_unplanned_cards_are_searched
    with_backlog_board do |board|
      with_people(board, 'Alpha') do |anna|
        in_team = board.task(iteration: 1, team: 'Alpha', assignee: anna, subject: 'Zopf one')
        loose = board.task(subject: 'Zopf two')
        open_board(board)
        find('.pi-board__team-header', text: 'Alpha').find('.pi-lane-arrow').click
        assert_selector '.pi-board__team-header.pi-lane--collapsed', text: 'Alpha'

        search = find('#pi-card-filter-search')
        search.fill_in with: 'zopf'
        assert_count '1 of 2'
        search.send_keys(:enter)
        assert_no_selector '.pi-board__team-header.pi-lane--collapsed', text: 'Alpha'
        assert_selector "#pi-board .pi-card--current-match[data-issue-id='#{in_team.id}']", visible: true
        search.send_keys(:enter)
        assert_count '2 of 2'
        assert_selector '#pi-side-tab-unplanned[aria-selected="true"]'
        assert_selector "#pi-side-unplanned .pi-card--current-match[data-issue-id='#{loose.id}']", visible: true
      end
    end
  end

  # Escape empties the field and the count and takes the marks away.
  def test_escape_clears_the_field_the_count_and_the_marks
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      open_board(board)
      field = find('#pi-card-filter-search')
      field.fill_in with: 'bake'
      assert_count '1 of 1'

      field.send_keys(:escape)
      assert_equal '', field.value
      assert_count ''
      assert_no_selector '.pi-card[data-match], .pi-card--current-match'
    end
  end

  # The address with q shows the same marks and count; a refresh that brings a new match keeps them right.
  def test_the_marks_and_the_count_stay_right_after_a_refresh_and_from_the_address
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      later = board.task(iteration: 2, team: 'Alpha', subject: 'Sell')
      open_board(board)
      find('#pi-card-filter-search').fill_in with: 'bake'
      assert_count '1 of 1'

      later.reload.update!(subject: 'Bake the cake')
      refresh
      assert_selector "#pi-board .pi-card[data-match][data-issue-id='#{later.id}']"
      assert_count '1 of 2'

      visit current_url
      assert_equal 'bake', find('#pi-card-filter-search').value
      assert_selector '#pi-board .pi-card[data-match]', count: 2
      assert_count '1 of 2'
    end
  end

  # A filter menu opens with Enter or Space and closes with Escape; Apply sends the ticked teams in the address
  # as before, and the menu's button then reads "1 of 2" and is highlighted.
  def test_a_filter_menu_works_by_keyboard_and_apply_puts_the_teams_into_the_address
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      open_board(board)
      menu = '#pi-lane-filter-teams'
      summary = find("#{menu} > summary")

      summary.send_keys(:enter)
      assert_selector "#{menu}[open]"
      summary.send_keys(:escape)
      assert_no_selector "#{menu}[open]"
      summary.send_keys(:space)
      assert_selector "#{menu}[open]"

      find("#{menu} input[value='Alpha']").check
      find("#{menu} .pi-menu__apply").click
      assert_selector "#{menu}.pi-menu--active .pi-menu__count", exact_text: '1 of 2'
      assert_includes URI.decode_www_form_component(page.current_url), 'teams[]=Alpha'
      assert_no_selector "#{menu}[open]"
    end
  end
end
