# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# What a card shows in the browser, and how large it and its controls are.
class BoardCardSystemTest < PiBoardSystemCase
  # The second line says only what is set: "→1" on the predecessor, "←1" on the dependent task,
  # the person as a letter in the Teams view, and the tooltip holds number, subject, status, person and estimate.
  def test_the_second_line_of_a_card_says_only_what_is_set
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)

      within(card(first)) { assert_selector '.pi-card__deps', exact_text: '→1' }
      within(card(second)) { assert_selector '.pi-card__deps', exact_text: '←1' }
      assert_match(/\A##{first.id} Bake the bread\n/, card(first)['data-tip'])
    end
  end

  # With follow-up tasks as the carry-over mode, "Carry over" on a card asks once before it closes
  # the task, and then creates the follow-up task in the next iteration.
  def test_a_follow_up_carry_over_asks_once
    with_backlog_board do |board|
      late = board.task(iteration: 1, team: 'Alpha', subject: 'Deliver the rolls')
      closed = IssueStatus.find_by!(is_closed: true)
      settings = board.settings.merge('carry_over_mode' => 'follow_up', 'carry_over_close_status_id' => closed.id.to_s)
      travel_to Date.new(2026, 11, 20) # iteration 1 has ended, iteration 2 has not
      with_settings(plugin_redmine_pi_board: settings) do
        open_board(board)

        question = accept_confirm { card(late).find('.pi-card__carry-over').click }

        assert_equal "Close ##{late.id} in its iteration and create a follow-up task in #{board.version(2).name}?", question
        # A second question would still be open here and fail the next step.
        assert_selector '#pi-board .pi-card .pi-card__subject', exact_text: 'Deliver the rolls (continued)'
        assert_predicate late.reload, :closed?
      end
    end
  end

  # The forecast of a card leaves out the year in every date format Redmine offers, and nothing else.
  def test_the_forecast_leaves_out_only_the_year_in_every_date_format
    short = { '%Y-%m-%d' => '11-02 – 11-03', '%d/%m/%Y' => '02/11 – 03/11', '%d.%m.%Y' => '02.11 – 03.11',
              '%d-%m-%Y' => '02-11 – 03-11', '%m/%d/%Y' => '11/02 – 11/03', '%d %b %Y' => '02 Nov – 03 Nov',
              '%d %B %Y' => '02 November – 03 November', '%b %d, %Y' => 'Nov 02 – Nov 03',
              '%B %d, %Y' => 'November 02 – November 03' }
    assert_equal Setting::DATE_FORMATS, short.keys

    with_backlog_board do |board|
      baker = User.find(2)
      Member.create!(project: board.project, principal: baker, roles: [Role.find(1)])
      PiBoardCapacity.create!(user: baker, version: board.version(1), days: 10) # a day of work per working day
      task = board.task(iteration: 1, team: 'Alpha', assignee: baker, estimate: 16)
      short.each do |format, text|
        with_settings(date_format: format) { open_board(board) }

        assert_equal text, card(task).find('.pi-card__forecast').text, format
      end
    end
  end

  # The warning of a card shows in the board's own tooltip, the same on hover and on keyboard focus, and
  # pointing at the icon shows the warning, not the card's tooltip.
  def test_a_warning_shows_in_the_boards_tooltip
    with_backlog_board do |board|
      predecessor = board.task(iteration: 2, team: 'Alpha', subject: 'Bake the bread')
      dependent = board.task(iteration: 1, team: 'Alpha', subject: 'Sell the bread')
      IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')
      open_board(board)

      warning = card(dependent).find('.pi-card__icon--warning')
      assert_no_selector '#pi-board .pi-card[title], #pi-board .pi-card__icon[title]', visible: :all
      warning.hover
      assert_selector '#pi-board-tip', visible: true, text: "##{predecessor.id}"
      assert_no_selector '#pi-board-tip', text: 'Sell the bread'

      card(dependent).find('.pi-card__subject').hover
      assert_selector '#pi-board-tip', visible: true, text: "##{dependent.id} Sell the bread"

      # A scroll hides it; it comes back when the pointer moves on the card again.
      execute_script("document.dispatchEvent(new Event('scroll'))")
      assert_no_selector '#pi-board-tip', visible: true
      card(dependent).find('.pi-card__meta').hover
      assert_selector '#pi-board-tip', visible: true, text: "##{dependent.id} Sell the bread"

      # A scroll while a tooltip is still waiting (the browser scrolls a card into view before the pointer
      # is on it) does not cancel it.
      find('body').send_keys(:escape)
      card(predecessor).find('.pi-card__subject').hover
      execute_script("document.dispatchEvent(new Event('scroll'))")
      assert_selector '#pi-board-tip', visible: true, text: "##{predecessor.id} Bake the bread"

      find('body').send_keys(:escape)
      assert_no_selector '#pi-board-tip', visible: true
      execute_script("document.querySelector(\"#pi-board .pi-card[data-issue-id='#{dependent.id}'] .pi-card__icon--warning\").focus()")
      assert_selector '#pi-board-tip', visible: true, text: "##{predecessor.id}"
    end
  end

  # Enter on a focused card opens its Task tab and selects its lines, as a click does; Enter on a
  # control inside the card (here its icon) does not.
  def test_enter_on_a_card_opens_its_task_tab
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      open_board(board)

      card(task).find('.pi-card__icon--no-feature').send_keys(:enter)
      assert_no_selector '#pi-side-tab-task'
      card(task).send_keys(:enter)

      assert_selector '#pi-side-tab-task[aria-selected="true"]'
      assert_field 'pi-panel-subject', with: 'Bake the bread'
      assert_selector "#pi-board .pi-card--line-selected[data-issue-id='#{task.id}']"
    end
  end

  # A slow answer for a card clicked first does not replace the Task tab of the card clicked after it.
  def test_the_task_tab_shows_the_card_clicked_last
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 1, team: 'Alpha', subject: 'Sell the bread')
      open_board(board)
      # The answer for the first card is held back until the test lets it go.
      execute_script(<<~JS, card(first)['data-panel-url'])
        const [held] = arguments;
        const http = window.PiBoard.http;
        const real = http.html;
        http.html = (url, fallback) => {
          if (url !== held) { return real(url, fallback); }
          const answer = real(url, fallback);
          return new Promise((resolve) => { window.piBoardRelease = () => answer.then(resolve); });
        };
      JS

      card(first).find('.pi-card__subject').click
      card(second).find('.pi-card__subject').click
      assert_field 'pi-panel-subject', with: 'Sell the bread'
      # A timer runs after every promise reaction queued before it, so the late answer has been handled.
      evaluate_async_script('window.piBoardRelease().then(() => setTimeout(arguments[0], 0))')

      assert_field 'pi-panel-subject', with: 'Sell the bread'
    end
  end

  # A tooltip still waiting for its pause does not show for a card that a refresh replaced meanwhile.
  def test_no_tooltip_shows_for_a_card_replaced_while_it_waits
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      open_board(board)

      execute_script(<<~JS, card(task).find('.pi-card__subject'))
        const [subject] = arguments;
        subject.dispatchEvent(new MouseEvent('mousemove', { bubbles: true }));
        const card = subject.closest('.pi-card');
        card.replaceWith(card.cloneNode(true));
      JS
      # Timers run in the order they are due: the tooltip's 300 ms pause is over before this one.
      evaluate_async_script('setTimeout(arguments[0], 400)')

      assert_no_selector '#pi-board-tip', visible: true
    end
  end

  # A selected PI-Feature dims the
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

  # A task without a PI-Feature has its own symbol, apart from the warning triangle.
  def test_a_task_without_a_feature_has_its_own_symbol
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'No feature')
      open_board(board)

      within(card(task)) { assert_selector '.pi-card__icon--no-feature', text: '◇' }
    end
  end

  # An absence bar is a few pixels high and the number of a card one line of text. Both look as before and
  # answer a click on at least 24 x 24 px (WCAG 2.5.8): the area of a bar reaches up over the load of the cell,
  # that of the number lies around it. A dependency button under the number keeps all of its own area.
  def test_an_absence_bar_and_the_number_of_a_card_answer_a_click_on_24_px
    with_backlog_board do |board|
      board.project.trackers << Tracker.find(3)
      field = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Alpha Beta])
      anna = board.member.tap { |user| user.update!(custom_field_values: { field.id.to_s => 'Alpha' }) }
      Issue.generate!(project: board.project, tracker: Tracker.find(3), assigned_to: anna, subject: 'Holiday',
                      start_date: Date.new(2026, 11, 4), due_date: Date.new(2026, 11, 4))
      task = board.task(iteration: 1, team: 'Alpha', estimate: 8) # nobody's: no forecast between estimate and button
      IssueRelation.create!(issue_from: task, issue_to: board.task(iteration: 2, team: 'Alpha'), relation_type: 'precedes')
      settings = board.settings.merge('person_team_field_id' => field.id.to_s, 'absence_project_id' => board.project.id.to_s,
                                      'tracker_roles' => board.settings['tracker_roles'].merge('3' => 'absence'))
      with_settings(plugin_redmine_pi_board: settings) do
        open_board(board)

        bar = find('#pi-board button.pi-absence')
        assert_operator bar.evaluate_script('this.getBoundingClientRect().height'), :<, 10, 'the bar is as thin as before'
        [bar, card(task).find('.pi-card__id')].each do |target|
          click_area(target).each { |side| assert_operator side, :>=, 24, target[:class] }
        end
        # A number of six digits reaches over the button under it.
        card(task).find('.pi-card__id').execute_script("this.textContent = '#123456'")
        corner = '(({ left, top }) => document.elementFromPoint(left + 2, top + 2) === this)(this.getBoundingClientRect())'
        assert card(task).find('.pi-card__deps').evaluate_script(corner), 'the dependency button answers at its corner'
      end
    end
  end

  # The dependency button of a card is a click target of at least 24 x 24 px (WCAG 2.5.8).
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

  # A compact card is one line of 22 px (±2), also with a dependency button, which
  # stays at least 24 px wide.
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

  private

  # How wide and high the area is that answers a click on an element: the points around its middle at which
  # the page finds the element itself, which also counts the area its style adds around what is drawn.
  def click_area(element)
    element.evaluate_script(<<~JS)
      (() => {
        this.scrollIntoView({ block: 'center', inline: 'center' });
        const box = this.getBoundingClientRect();
        const middle = [Math.round(box.left + box.width / 2), Math.round(box.top + box.height / 2)];
        const xs = [];
        const ys = [];
        for (let x = middle[0] - 30; x <= middle[0] + 30; x += 1) {
          for (let y = middle[1] - 30; y <= middle[1] + 30; y += 1) {
            if (document.elementFromPoint(x, y) === this) { xs.push(x); ys.push(y); }
          }
        }
        return [Math.max(...xs) - Math.min(...xs) + 1, Math.max(...ys) - Math.min(...ys) + 1];
      })()
    JS
  end
end
