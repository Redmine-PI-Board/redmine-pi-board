# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# Dependencies in the Task tab and in the dialog of a card, and the lines that draw them on the board.
class BoardLinesSystemTest < PiBoardSystemCase
  # In the Task tab: adding a dependency updates the tab's list and keeps the focus there, and a refused one
  # (a circular dependency) shows Redmine's message in the tab.
  def test_dependencies_change_in_the_task_tab
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      open_board(board)

      card(second).find('.pi-card__subject').click
      within('#pi-board-card-panel') do
        fill_in 'Search the tasks of this PI by number or subject', with: 'Bake'
        find('.pi-deps__results li', text: 'Bake the bread').find('button[data-direction=predecessor]').click
        assert_selector '.pi-deps__list li', text: 'Bake the bread'
        # The button that was clicked is gone with the old list: the focus goes on to the search.
        assert_equal 'pi-deps__query', evaluate_script('document.activeElement.className')
        fill_in 'Search the tasks of this PI by number or subject', with: 'Bake'
        find('.pi-deps__results li', text: 'Bake the bread').find('button[data-direction=successor]').click
        assert_selector '.pi-deps__message', text: /circular/i
      end
      assert_equal [first.id], IssueRelation.where(issue_to: second).pluck(:issue_from_id)
    end
  end

  # In the dialog of a card: the button that removed a dependency is gone with the old list, and the focus goes on
  # to the search instead of falling back to the page.
  def test_a_dependency_removed_in_the_dialog_leaves_the_focus_in_the_dialog
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)

      card(second).find('.pi-card__deps').click
      within('#pi-board-dependencies') do
        find('.pi-deps__remove').click
        assert_no_selector '.pi-deps__remove'
        assert_equal 'pi-deps__query', evaluate_script('document.activeElement.className')
      end
      assert_empty IssueRelation.where(issue_to: second)
    end
  end

  # A click into the search box only searches; it is no choice of a task to add.
  def test_a_click_into_the_dependency_search_adds_nothing
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      open_board(board)

      card(second).find('.pi-card__subject').click
      within('#pi-board-card-panel') do
        find('.pi-deps__query').click
        find('.pi-deps__query').fill_in(with: 'Bake')
        assert_selector '.pi-deps__results li', text: 'Bake the bread'
        assert_no_selector '.pi-deps__message'
      end
    end
  end

  # A dependency between two tasks of the last column loops around the left
  # side of the column, so the board does not cut the curve and its arrow.
  def test_a_line_within_the_last_column_stays_inside_the_board
    with_backlog_board do |board|
      first = board.task(iteration: 2, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)

      find('summary', text: 'Lines').click
      select 'All', from: 'pi-board-lines-mode'
      control = line_path[/C ([\d.-]+)/, 1].to_f
      width = evaluate_script("document.querySelector('.pi-board-lines').getAttribute('width')").to_f
      assert_operator control, :<=, width, 'the curve stays inside the board'
      assert_operator control, :>=, 0
    end
  end

  # The lines menu has no "Problems only"; in the overview a click on the first line of a cell draws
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

  # A dependency line starts at
  # the dependent task and its arrowhead points at the predecessor.
  def test_a_dependency_line_runs_from_the_dependent_task_to_its_predecessor
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha')
      second = board.task(iteration: 2, team: 'Alpha')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)

      find('summary', text: 'Lines').click
      select 'All', from: 'pi-board-lines-mode'
      marker_end, marker_start = line_attributes('marker-end', 'marker-start')
      assert_match(/\Aurl\(#pi-board-arrow/, marker_end)
      assert_nil marker_start
      assert_line_starts_at second
    end
  end

  # Focus mode gives the board the whole window: the cards move while the grid stays as it is, and the lines follow.
  def test_the_lines_follow_focus_mode
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha')
      second = board.task(iteration: 2, team: 'Alpha')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)
      find('summary', text: 'Lines').click
      select 'All', from: 'pi-board-lines-mode'
      before = card_left(second)

      click_button 'Focus'
      assert_selector 'body.pi-board-focus'
      assert_not_in_delta before, card_left(second), 2, 'focus mode moves the card'
      assert_line_starts_at second
    end
  end

  # The lines follow the layout: a collapsed row hides its cards, so their lines go, and come back with the row.
  def test_the_lines_follow_a_collapsed_row
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha')
      second = board.task(iteration: 2, team: 'Alpha')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)
      find('summary', text: 'Lines').click
      select 'All', from: 'pi-board-lines-mode'
      assert_selector '.pi-board-lines path.pi-line', visible: :all

      find('.pi-board__team', text: 'Alpha').find('.pi-lane-arrow').click
      assert_no_selector '.pi-board-lines path.pi-line', visible: :all

      find('.pi-board__team', text: 'Alpha').find('.pi-lane-arrow').click
      assert_selector '.pi-board-lines path.pi-line', visible: :all
    end
  end

  # The line of a predecessor behind "+ n more" ends at that link instead of being left out.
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
      finish = line_path[/([\d.-]+) ([\d.-]+)\z/, 2].to_f
      link = evaluate_script(<<~JS)
        (() => {
          const more = document.querySelector('.pi-cell__more').getBoundingClientRect();
          return (more.top + more.bottom) / 2 - document.querySelector('.pi-board-canvas').getBoundingClientRect().top;
        })()
      JS
      assert_in_delta link, finish, 2, 'the line ends at "+ n more"'
    end
  end

  # The lines of the dependencies start with the selected card, and the mode is remembered.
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

  private

  # Where the card of the task begins, measured from the left edge of the board's canvas, as the lines are.
  def card_left(task)
    evaluate_script(<<~JS)
      (() => {
        const card = document.querySelector('.pi-card[data-issue-id="#{task.id}"]').getBoundingClientRect();
        return card.left - document.querySelector('.pi-board-canvas').getBoundingClientRect().left;
      })()
    JS
  end

  # Attributes of the line that is drawn, read by the page in one step: a redraw
  # puts a new element in its place, and an element that is gone has no attributes.
  def line_attributes(*names)
    assert_selector '.pi-board-lines path.pi-line', visible: :all
    evaluate_script("#{names.to_json}.map((name) => document.querySelector('.pi-board-lines path.pi-line').getAttribute(name))")
  end

  def line_path
    line_attributes('d').first
  end

  # Waits for the line that starts at the dependent task: the lines are drawn
  # anew a frame after the cards moved.
  def assert_line_starts_at(task)
    assert_selector('.pi-board-lines path.pi-line', visible: :all) do |line|
      start = line['d'].to_s[/\AM ([\d.-]+)/, 1]
      start && (start.to_f - card_left(task)).abs <= 2
    end
  end
end
