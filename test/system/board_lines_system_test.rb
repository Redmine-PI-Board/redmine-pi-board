# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# Dependencies in the Task tab and in the dialog of a card, and the lines that draw them on the board.
class BoardLinesSystemTest < PiBoardSystemCase
  # In the Task tab: adding a dependency updates the tab's list and keeps the focus there, and a refused one
  # (a circular dependency) shows the reason in the tab.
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
        assert_selector '.pi-deps__message', text: I18n.t(:text_pi_board_dependency_circular)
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
      IssueRelation.create!(issue_from: board.task(iteration: 1, team: 'Alpha'), issue_to: board.task(iteration: 2, team: 'Alpha'),
                            relation_type: 'precedes')
      open_board(board)
      find('.pi-menu--lines summary').click
      assert_equal 'selected', find('#pi-board-lines-mode').value
      next_frame
      assert_no_selector '.pi-board-lines path.pi-line', visible: :all # no card is selected

      select 'All', from: 'pi-board-lines-mode'
      visit page.current_url
      assert_selector '.pi-board-lines path.pi-line', visible: :all, count: 1 # the kept mode is applied
      find('.pi-menu--lines summary').click
      assert_equal 'all', find('#pi-board-lines-mode').value
    end
  end

  # From its card, a task of another team is found by the search and added as a successor: a Redmine relation.
  def test_a_task_of_another_team_is_added_as_a_successor_from_a_card
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      other = board.task(iteration: 2, team: 'Beta', subject: 'Deliver the bread')
      open_board(board)

      card(first).find('.pi-card__subject').click
      within('#pi-board-card-panel') do
        fill_in 'Search the tasks of this PI by number or subject', with: 'Deliver'
        result = find('.pi-deps__results li', text: 'Deliver the bread')
        assert_includes result.text, 'Beta'
        result.find('button[data-direction=successor]').click
        assert_selector '.pi-deps__list li', text: 'Deliver the bread'
      end
      assert_equal 'precedes', IssueRelation.find_by!(issue_from: first, issue_to: other).relation_type
      assert_selector "#pi-board .pi-card[data-issue-id='#{first.id}'] .pi-card__deps", exact_text: '→1'
    end
  end

  def test_an_older_task_is_found_by_its_number_and_added
    with_backlog_board do |board|
      later = Version.create!(project: board.project, name: '2026-PI5-I1', status: 'open', effective_date: Date.new(2026, 12, 11))
      older = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread', closed: true)
      task = board.task(team: 'Alpha', subject: 'Sell the bread')
      task.update!(fixed_version: later)
      open_board(board, pi: '2026-PI5')

      card(task).find('.pi-card__subject').click
      within('#pi-board-card-panel') do
        find('.pi-deps__query').fill_in(with: "##{older.id}")
        find('.pi-deps__results li', text: 'Bake the bread').find('button[data-direction=predecessor]').click
        assert_selector '.pi-deps__list li', text: 'Bake the bread'
      end
      assert IssueRelation.exists?(issue_from: older, issue_to: task, relation_type: 'precedes')
    end
  end

  def test_a_search_without_a_result_says_so
    with_backlog_board do |board|
      board.feature
      task = board.task(iteration: 1, team: 'Alpha')
      open_board(board)
      none = I18n.t(:text_pi_board_task_search_none)

      card(task).find('.pi-card__subject').click
      within('#pi-board-card-panel') do
        find('.pi-deps__query').fill_in(with: 'Nobody bakes this')
        assert_selector '.pi-deps__results li', exact_text: none
        find('.pi-deps__query').fill_in(with: ' ')
        assert_no_selector '.pi-deps__results li'
      end

      first('.pi-cell__add-task').click
      within('#pi-board-cell-task') do
        find('.pi-cell-task__pred-query').fill_in(with: 'Nobody bakes this')
        assert_selector '.pi-cell-task__results li', exact_text: none
        find('.pi-cell-task__pred-query').fill_in(with: ' ')
        assert_no_selector '.pi-cell-task__results li'
      end
    end
  end

  # A letter in the search is a next try, and so is a click whose answer is still to come.
  def test_the_message_of_a_refused_dependency_is_gone_with_the_next_try
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)

      card(second).find('.pi-card__deps').click
      within('#pi-board-dependencies') do
        refused = lambda do
          find('.pi-deps__add[data-direction=successor]').click
          assert_selector '.pi-deps__message', text: I18n.t(:text_pi_board_dependency_circular)
        end
        find('.pi-deps__query').fill_in(with: 'Bake')
        refused.call
        find('.pi-deps__query').send_keys(' ')
        assert_no_selector '.pi-deps__message'

        refused.call
        answer('/dependencies', with: 'new Promise(() => {})')
        find('.pi-deps__remove').click
        assert_no_selector '.pi-deps__message'
      end
    end
  end

  def test_a_saved_dependency_says_so_when_its_list_cannot_be_read
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      open_board(board)
      failed = "options.method ? window.piBoardFetch(url, options) : #{response(500)}"

      card(second).find('.pi-card__subject').click
      within('#pi-board-card-panel') do
        find('.pi-deps__query').fill_in(with: 'Bake')
        assert_selector '.pi-deps__results li', text: 'Bake the bread'
        answer('/dependencies', with: failed)
        find('.pi-deps__add[data-direction=predecessor]').click
        assert_selector '.pi-deps__message', text: I18n.t(:text_pi_board_dependency_list_failed)
      end
      assert_equal [first.id], IssueRelation.where(issue_to: second).pluck(:issue_from_id)
    end
  end

  # With "All" each dependency is drawn in the colour and pattern of its level, and its cards carry the symbol of
  # the level; other relation types draw nothing. A selected card keeps only its lines, drawn thicker. Off draws
  # no line, also for a selected card. The mode is kept for the project.
  def test_all_draws_each_dependency_in_its_level_and_off_draws_none
    with_backlog_board do |board|
      blue_from = board.task(iteration: 1, team: 'Alpha')
      blue_to = board.task(iteration: 2, team: 'Alpha')
      orange_from = board.task(iteration: 1, team: 'Alpha')
      orange_to = board.task(iteration: 1, team: 'Alpha')
      red_from = board.task(iteration: 2, team: 'Alpha')
      red_to = board.task(iteration: 1, team: 'Alpha')
      [[blue_from, blue_to], [orange_from, orange_to], [red_from, red_to]].each do |from, to|
        IssueRelation.create!(issue_from: from, issue_to: to, relation_type: 'precedes')
      end
      IssueRelation.create!(issue_from: blue_from, issue_to: red_from, relation_type: 'relates')
      IssueRelation.create!(issue_from: blue_to, issue_to: orange_to, relation_type: 'duplicates')
      open_board(board)

      find('.pi-menu--lines summary').click
      assert_selector '.pi-menu--lines .pi-lines-legend__item', count: 4
      select 'All', from: 'pi-board-lines-mode'
      assert_selector '.pi-board-lines path.pi-line', visible: :all, count: 3
      styles = %w[blue orange red].index_with { |level| line_style(".pi-line--#{level}") }
      assert_equal 3, styles.values.pluck('stroke').uniq.size, 'each level has its own colour'
      assert_equal 'none', styles['blue']['dash'], 'blue is solid'
      assert_not_equal 'none', styles['orange']['dash']
      assert_not_equal 'none', styles['red']['dash']
      assert_not_equal styles['orange']['dash'], styles['red']['dash']
      styles.each_value { |style| assert_operator style['width'], :>=, 2 }
      [red_from, red_to].each { |task| assert_selector "#{card_selector(task)} .pi-card__icon--warning", text: '⚠' }
      [orange_from, orange_to].each { |task| assert_selector "#{card_selector(task)} .pi-card__icon--caution", text: '⇄' }
      [blue_from, blue_to].each { |task| assert_no_selector "#{card_selector(task)} :is(.pi-card__icon--warning, .pi-card__icon--caution)" }
      assert_equal 'all', evaluate_script("window.localStorage.getItem('piBoardLinesMode:#{board.project.id}')")

      card(blue_to).find('.pi-card__subject').click
      assert_selector '.pi-board-lines path.pi-line', visible: :all, count: 1
      assert_selector '.pi-board-lines path.pi-line--blue.pi-line--focus', visible: :all
      assert_operator line_style('.pi-line--focus')['width'], :>, styles['blue']['width'], 'the lines of a selected card are thicker'

      find('body').send_keys(:escape)
      find('.pi-menu--lines summary').click
      select 'Off', from: 'pi-board-lines-mode'
      next_frame
      assert_no_selector '.pi-lines-layer path', visible: :all
      card(red_to).find('.pi-card__subject').click
      next_frame
      assert_no_selector '.pi-lines-layer path', visible: :all
    end
  end

  # The line and the arrowhead of each level, as the legend draws them with the board's stylesheet, have a contrast
  # of at least 3:1 against a white card, as WCAG asks of graphics.
  def test_the_line_of_each_level_has_a_contrast_of_three_to_one_against_a_white_card
    with_backlog_board do |board|
      open_board(board)
      find('.pi-menu--lines summary').click

      %w[blue orange red].each do |level|
        line = find(".pi-lines-legend path.pi-line--#{level}")
        arrowhead = find("#pi-board-arrow-#{level} path", visible: :all)

        assert_equal '1', style(line, 'opacity'), level
        assert_operator contrast_to_white(style(line, 'stroke')), :>=, 3.0, "the #{level} line"
        assert_operator contrast_to_white(style(arrowhead, 'fill')), :>=, 3.0, "the #{level} arrowhead"
      end
    end
  end

  # With "Selected card or cell" no line is drawn until a card is selected; then exactly its lines, each from the
  # dependent task to the task it waits for, and the connected cards get a dotted outline. Escape or a click next
  # to the cards ends it.
  def test_a_selected_card_draws_only_its_own_lines
    with_backlog_board do |board|
      selected = board.task(iteration: 1, team: 'Alpha')
      waited_for = board.task(iteration: 2, team: 'Alpha') # planned after the task that waits for it: red
      waiting = board.task(iteration: 2, team: 'Alpha')    # blue
      other_from = board.task(iteration: 1, team: 'Beta')
      other_to = board.task(iteration: 2, team: 'Beta')
      [[waited_for, selected], [selected, waiting], [other_from, other_to]].each do |from, to|
        IssueRelation.create!(issue_from: from, issue_to: to, relation_type: 'precedes')
      end
      open_board(board)
      next_frame
      assert_no_selector '.pi-lines-layer path', visible: :all

      card(selected).find('.pi-card__subject').click
      assert_selector '.pi-board-lines path.pi-line', visible: :all, count: 2
      assert_line_between selected, waited_for, 'red'
      assert_line_between waiting, selected, 'blue'
      assert_equal %w[dotted dotted solid none], [waited_for, waiting, selected, other_from].map { |task| outline_style(task) }

      find('body').send_keys(:escape)
      assert_no_selector '.pi-lines-layer path', visible: :all
      assert_no_selector '.pi-card--line-related'

      card(selected).find('.pi-card__subject').click
      assert_selector '.pi-board-lines path.pi-line', visible: :all, count: 2
      find('.pi-board__corner').click
      assert_no_selector '.pi-lines-layer path', visible: :all
      assert_no_selector '.pi-card--line-selected'
    end
  end

  # With "Selected card or cell" and nothing selected, scrolling the board draws no line.
  def test_scrolling_draws_no_line_while_nothing_is_selected
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha')
      second = board.task(iteration: 2, team: 'Alpha')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)

      execute_script(<<~JS)
        const grid = document.getElementById('pi-board');
        grid.scrollTop = 40;
        grid.dispatchEvent(new Event('scroll'));
        window.dispatchEvent(new Event('scroll'));
      JS
      next_frame
      assert_no_selector '.pi-lines-layer path', visible: :all

      find('.pi-menu--lines summary').click
      select 'All', from: 'pi-board-lines-mode'
      assert_selector '.pi-board-lines path.pi-line', visible: :all, count: 1
    end
  end

  # A selected card whose predecessor is behind "+ n more": its line ends at that link, which says how many
  # lines end there.
  def test_more_says_how_many_lines_of_the_selected_card_end_there
    with_backlog_board do |board|
      7.times { board.task(iteration: 1, team: 'Alpha') }
      hidden = board.task(iteration: 1, team: 'Alpha')
      second = board.task(iteration: 2, team: 'Alpha')
      IssueRelation.create!(issue_from: hidden, issue_to: second, relation_type: 'precedes')
      open_board(board)

      card(second).find('.pi-card__subject').click
      x, y = line_path.scan(/-?[\d.]+/).map(&:to_f).last(2)
      more = evaluate_script(<<~JS)
        (() => {
          const more = document.querySelector('.pi-cell__more');
          const box = more.getBoundingClientRect();
          const canvas = document.querySelector('.pi-board-canvas').getBoundingClientRect();
          return { left: box.left - canvas.left, right: box.right - canvas.left,
                   y: (box.top + box.bottom) / 2 - canvas.top, text: getComputedStyle(more, '::after').content };
        })()
      JS
      assert_in_delta more['y'], y, 2, 'the line ends at "+ n more"'
      assert_operator x, :>=, more['left'] - 2
      assert_operator x, :<=, more['right'] + 2
      assert_includes more['text'], '1 linked'
    end
  end

  # A card dropped into another iteration takes its line along; its level, its symbol and its forecast follow the move.
  def test_a_moved_card_takes_its_line_along_and_its_level_and_forecast_follow
    with_backlog_board do |board|
      anna = board.member
      ben = board.member
      predecessor = board.task(iteration: 1, team: 'Alpha', assignee: anna, estimate: 8)
      dependent = board.task(iteration: 1, team: 'Alpha', assignee: ben, estimate: 8)
      IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')
      with_settings(date_format: '%Y-%m-%d') do
        open_board(board)
        find('.pi-menu--lines summary').click
        select 'All', from: 'pi-board-lines-mode'
        assert_line_between dependent, predecessor, 'orange'
        assert_selector "#{card_selector(dependent)} .pi-card__icon--caution"
        assert_selector "#{card_selector(dependent)} .pi-card__forecast", exact_text: '11-02'

        drag(dependent, ".pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(2).id}'] .pi-cell__cards")

        assert_selector '.pi-board-lines path.pi-line--blue', visible: :all
        assert_no_selector '.pi-card--saving'
        assert_line_between dependent, predecessor, 'blue'
        assert_no_selector "#{card_selector(dependent)} .pi-card__icon--caution"
        assert_no_selector "#{card_selector(predecessor)} .pi-card__icon--caution"
        assert_selector "#{card_selector(dependent)} .pi-card__forecast", exact_text: '11-16'
      end
    end
  end

  private

  def card_selector(task) = "#pi-board .pi-card[data-issue-id='#{task.id}']"

  # Lets the board draw: the lines are drawn in the next animation frame.
  def next_frame
    evaluate_async_script('requestAnimationFrame(() => requestAnimationFrame(arguments[0]))')
  end

  # The colour, dash pattern and width of the first line that matches.
  def line_style(selector)
    evaluate_script(<<~JS)
      (() => {
        const style = getComputedStyle(document.querySelector('.pi-board-lines path#{selector}'));
        return { stroke: style.stroke, dash: style.strokeDasharray, width: parseFloat(style.strokeWidth) };
      })()
    JS
  end

  # The WCAG 2 contrast ratio of a colour the browser writes as rgb(r, g, b) against white.
  def contrast_to_white(rgb)
    channels = rgb.scan(/\d+/).first(3).map do |value|
      value = value.to_f / 255
      value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055)**2.4
    end
    luminance = [0.2126, 0.7152, 0.0722].zip(channels).sum { |weight, channel| weight * channel }
    1.05 / (luminance + 0.05)
  end

  def outline_style(task)
    evaluate_script("getComputedStyle(document.querySelector(\"#{card_selector(task)}\")).outlineStyle")
  end

  # Where a card is, measured from the board's canvas as the lines are: its left and right edge and its middle.
  def card_box(task)
    evaluate_script(<<~JS)
      (() => {
        const card = document.querySelector("#{card_selector(task)}").getBoundingClientRect();
        const canvas = document.querySelector('.pi-board-canvas').getBoundingClientRect();
        return { left: card.left - canvas.left, right: card.right - canvas.left, y: (card.top + card.bottom) / 2 - canvas.top };
      })()
    JS
  end

  # The line of the level runs from the dependent task to the task it waits for, with the arrowhead there.
  def assert_line_between(dependent, predecessor, level)
    path, marker_end = line_attributes('d', 'marker-end', kind: ".pi-line--#{level}")
    x1, y1, x2, y2 = path.scan(/-?[\d.]+/).map(&:to_f).values_at(0, 1, -2, -1)
    [[dependent, x1, y1, 'starts at the dependent task'], [predecessor, x2, y2, 'ends at the task it waits for']].each do |task, x, y, what|
      box = card_box(task)
      assert_operator x, :>=, box['left'] - 2, what
      assert_operator x, :<=, box['right'] + 2, what
      assert_in_delta box['y'], y, 2, what
    end
    assert_equal "url(#pi-board-arrow-#{level})", marker_end
  end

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
  def line_attributes(*names, kind: '.pi-line')
    assert_selector ".pi-board-lines path#{kind}", visible: :all
    evaluate_script("#{names.to_json}.map((name) => document.querySelector('.pi-board-lines path#{kind}').getAttribute(name))")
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
