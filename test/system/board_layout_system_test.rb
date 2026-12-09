# frozen_string_literal: true

require_relative '../support/pi_board_system_case'
require_relative '../support/pi_board_tags_support'

# How a user lays the board out: collapsed rows and iterations, compact cards, the
# cap of cards per cell, focus mode and the overview.
class BoardLayoutSystemTest < PiBoardSystemCase
  include PiBoardTagsSupport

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

  # A compact card is one line whatever its task carries: the tags are left out, and the
  # "Carry over" button of a task in an iteration that has ended fits the line.
  def test_a_compact_card_with_tags_and_a_carry_over_button_is_one_line
    with_backlog_board do |board|
      late = board.task(iteration: 1, team: 'Alpha', subject: 'Deliver the rolls')
      plain = board.task(iteration: 2, team: 'Alpha', subject: 'Bake the bread')
      travel_to Date.new(2026, 11, 20) # iteration 1 has ended, iteration 2 has not
      with_tags({ late.id => %w[api payment security] }) do
        open_board(board)
        assert_selector "#pi-board .pi-card[data-issue-id='#{late.id}'] .pi-card__tag", count: 3

        select 'Compact', from: 'pi-board-level'
        assert_selector "#pi-board .pi-card[data-issue-id='#{late.id}'] .pi-card__carry-over"
        assert_no_selector "#pi-board .pi-card[data-issue-id='#{late.id}'] .pi-card__tag"
        [late, plain].each do |task|
          assert_in_delta 22, evaluate_script('arguments[0].getBoundingClientRect().height', card(task)), 2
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
      page.driver.browser.manage.window.resize_to(1024, 900)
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
      execute_script(<<~JS, card(moved), card(second), find(".pi-cell[data-iteration-id='#{board.version(1).id}'][data-team-id='Alpha']"))
        const [card, before, cell] = arguments;
        const box = before.getBoundingClientRect();
        const data = new DataTransfer();
        const fire = (target, type) => target.dispatchEvent(new DragEvent(type, {
          bubbles: true, cancelable: true, dataTransfer: data, clientX: box.left - 1, clientY: box.top + box.height * 0.75 }));
        fire(card, 'dragstart'); fire(cell, 'dragover'); fire(cell, 'drop'); fire(card, 'dragend');
      JS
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
end
