# frozen_string_literal: true

require_relative '../support/pi_board_system_case'
require_relative '../support/pi_board_people_support'
require_relative '../support/pi_board_tags_support'

# What a card shows in the browser, and how large it and its controls are.
class BoardCardSystemTest < PiBoardSystemCase
  include PiBoardPeopleSupport
  include PiBoardTagsSupport

  # The iterations as wide as on the laptop the cards were designed for.
  def columns_of_228_px
    execute_script("document.getElementById('pi-board').style.setProperty('--pi-board-tracks', '228px 228px')")
    assert_in_delta 228, box(first('.pi-board__header'), 'width'), 1
  end

  # A card one line high is 42 px in both views, with text of 12 px and a second line of 11 px. A long
  # subject takes two lines and is cut after them; the tooltip holds all of it.
  def test_a_one_line_card_is_42_px_in_both_views_and_a_long_subject_is_cut_after_two_lines
    long = 'A subject far too long for one line of a card, so that it wraps onto a second line and is cut after that line'
    with_backlog_board do |board|
      with_people(board, 'Alpha') do |anna|
        # Iteration 2: a card of iteration 1, which has ended, has a third line with "Carry over".
        short = board.task(iteration: 2, team: 'Alpha', subject: 'Bake', assignee: anna)
        cut = board.task(iteration: 2, team: 'Alpha', subject: long, assignee: anna)

        %w[people teams].each do |lanes|
          open_board(board, lanes: lanes)
          assert_selector(lanes == 'people' ? '.pi-cell--lane' : '.pi-cell:not(.pi-cell--lane)', minimum: 1)
          columns_of_228_px

          assert_in_delta 42, box(card(short)), 2, "a one-line card in the #{lanes} view"
          assert_equal %w[12px 11px], [style(card(short).find('.pi-card__subject'), 'font-size'), style(card(short).find('.pi-card__meta'), 'font-size')]
          subject = card(cut).find('.pi-card__subject')
          assert_in_delta 32, box(subject), 1, 'two lines of 16 px'
          assert_operator subject.evaluate_script('this.scrollHeight'), :>, subject.evaluate_script('this.clientHeight'), 'the rest is cut'
          assert_in_delta 58, box(card(cut)), 2
        end
        subject = card(cut).find('.pi-card__subject')
        subject.hover
        assert_selector '#pi-board-tip', visible: true, text: long
      end
    end
  end

  # No dependencies, no button; one predecessor and no successor is "←1", and a click opens the dialog.
  def test_only_a_card_with_dependencies_has_the_button_and_it_opens_the_dialog
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      second = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      plain = board.task(iteration: 1, team: 'Alpha', subject: 'Sweep the floor')
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      open_board(board)

      within(card(plain)) { assert_no_selector '.pi-card__deps', visible: :all }
      card(second).find('.pi-card__deps', exact_text: '←1').click
      assert_selector '#pi-board-dependencies[open]'
      within('#pi-board-dependencies') { assert_text "##{first.id}" }
    end
  end

  # The People view does not repeat the person on the card; the Teams view shows initials, the full
  # name as their tooltip, and "U" for a task without one.
  def test_the_person_shows_as_initials_in_the_teams_view_and_not_in_the_people_view
    with_backlog_board do |board|
      with_people(board, 'Alpha') do |anna|
        owned = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread', assignee: anna)
        loose = board.task(iteration: 1, team: 'Alpha', subject: 'Sell the bread')

        open_board(board, lanes: 'teams')
        within(card(owned)) { assert_selector '.pi-card__assignee', exact_text: 'MT' }
        assert_equal anna.name, card(owned).find('.pi-card__assignee')['title']
        within(card(loose)) { assert_selector '.pi-card__assignee', exact_text: 'U' }
        assert_equal I18n.t(:label_pi_board_unassigned), card(loose).find('.pi-card__assignee')['title']

        open_board(board, lanes: 'people')
        assert_selector '.pi-board__lane', text: anna.name
        [owned, loose].each do |task|
          within(card(task)) { assert_no_selector '.pi-card__assignee' }
          assert_not_includes card(task).text, anna.name
        end
      end
    end
  end

  # The forecast leaves out the year, which the iteration header shows, in Redmine's date format;
  # its tooltip holds the full dates. The status is Redmine's name of it.
  def test_the_forecast_is_short_with_the_full_dates_in_its_tooltip_and_the_status_is_redmines
    with_backlog_board do |board|
      with_people(board, 'Alpha') do |anna|
        PiBoardCapacity.create!(user: anna, version: board.version(1), days: 10) # a day of work per working day
        task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread', assignee: anna, estimate: 16)
        open_board(board, lanes: 'teams')
        within(card(task)) { assert_selector '.pi-card__status', exact_text: task.status.name }

        { '%d.%m.%Y' => ['02.11 – 03.11', '02.11.2026 – 03.11.2026'], '%Y-%m-%d' => ['11-02 – 11-03', '2026-11-02 – 2026-11-03'] }
          .each do |format, (short, full)|
          with_settings(date_format: format) { open_board(board, lanes: 'teams') }
          forecast = card(task).find('.pi-card__forecast')
          assert_equal short, forecast.text
          forecast.hover
          assert_selector '#pi-board-tip', visible: true, text: full
        end
      end
    end
  end

  # "Carry over" on a card of an ended iteration moves it into the next iteration.
  def test_carry_over_moves_a_card_into_the_next_iteration
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread') # iteration 1 has ended
      open_board(board)

      card(task).find('.pi-card__carry-over', text: board.version(2).name).click

      assert_selector ".pi-cell[data-iteration-id='#{board.version(2).id}'] .pi-card[data-issue-id='#{task.id}']"
      assert_equal board.version(2).id, task.reload.fixed_version_id
    end
  end

  # While a card is dragged over a cell, a line marks the card it will be put before.
  def test_a_dragged_card_marks_where_it_will_go
    with_backlog_board do |board|
      target = board.task(iteration: 2, team: 'Alpha', rank: 1000)
      moved = board.task(iteration: 1, team: 'Alpha', rank: 2000)
      open_board(board)

      execute_script(<<~JS, card(moved), card(target))
        const [card, before] = arguments;
        const box = before.getBoundingClientRect();
        window.piBoardDrag = new DataTransfer();
        card.dispatchEvent(new DragEvent('dragstart', { bubbles: true, dataTransfer: window.piBoardDrag }));
        before.dispatchEvent(new DragEvent('dragover', { bubbles: true, cancelable: true, dataTransfer: window.piBoardDrag,
                                                         clientX: box.left + 2, clientY: box.top + 2 }));
      JS
      assert_selector ".pi-card--drop-before[data-issue-id='#{target.id}']"
      assert_equal ['rgb(91, 155, 213)', %w[0px -2px 0px 0px]], shadow(card(target))

      execute_script("arguments[0].dispatchEvent(new DragEvent('dragend', { bubbles: true, dataTransfer: window.piBoardDrag }))", card(moved))
      assert_no_selector '.pi-card--drop-before'
    end
  end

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
      execute_script("document.addEventListener('mousemove', () => document.dispatchEvent(new Event('scroll')), { once: true })")
      card(predecessor).find('.pi-card__subject').hover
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

  # A task without a PI-Feature has a grey edge and its own symbol, apart from the warning triangle, whose tip
  # says why.
  def test_a_task_without_a_feature_has_its_own_symbol
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'No feature')
      open_board(board)

      assert_equal 'rgb(158, 158, 158)', style(card(task), 'border-left-color')
      symbol = card(task).find('.pi-card__icon--no-feature', text: '◇')
      assert_equal I18n.t(:text_pi_board_no_feature), symbol['data-tip']
    end
  end

  # A card shows its priority only when it is not the default one, an overlap marker when the task may overlap,
  # and its forecast without the year, which its tooltip gives in full.
  def test_a_card_shows_its_priority_overlap_marker_and_forecast
    with_backlog_board do |board|
      overlap = IssueCustomField.create!(name: 'May overlap', field_format: 'bool', is_for_all: true, tracker_ids: [1, 2])
      person = board.member
      urgent = board.task(iteration: 1, team: 'Alpha', priority: 'High', assignee: person, estimate: 16)
      normal = board.task(iteration: 1, team: 'Alpha', priority: 'Normal')
      overlapping = board.task(iteration: 1, team: 'Alpha')
      overlapping.update!(custom_field_values: { overlap.id.to_s => '1' })
      with_settings(plugin_redmine_pi_board: board.settings.merge('overlap_field_id' => overlap.id.to_s),
                    date_format: '%d.%m.%Y') do
        open_board(board)

        within(card(urgent)) do
          assert_selector '.pi-card__priority', exact_text: 'High'
          assert_selector '.pi-card__forecast', exact_text: '02.11 – 03.11'
          assert_match(/: 02\.11\.2026 – 03\.11\.2026\z/, find('.pi-card__forecast')['data-tip'])
          assert_no_selector '.pi-card__icon--overlap'
        end
        within(card(normal)) { assert_no_selector '.pi-card__priority' }
        within(card(overlapping)) { assert_selector ".pi-card__icon--overlap[aria-label='#{I18n.t(:label_pi_board_may_overlap)}']", text: '↦' }
      end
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

  def left_edge(task, within = '#pi-board')
    find("#{within} .pi-card[data-issue-id='#{task.id}']")
      .evaluate_script("(s => [s.borderLeftWidth, s.borderLeftColor, s.borderTopWidth])(getComputedStyle(this))")
  end

  def color_of(feature) = find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__swatch").evaluate_script('getComputedStyle(this).backgroundColor')

  # The left edge is 4 px in the colour of the PI-Feature whatever the state of the card, with no bar on top.
  def test_the_left_edge_is_the_colour_of_the_feature_in_every_state
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')
      normal = board.task(parent: feature, iteration: 1, team: 'Alpha', subject: 'Normal')
      warned = board.task(parent: feature, iteration: 1, team: 'Alpha', subject: 'Before its predecessor')
      IssueRelation.create!(issue_from: board.task(parent: feature, iteration: 2, team: 'Alpha'), issue_to: warned, relation_type: 'precedes')
      cautioned = board.task(parent: feature, iteration: 1, team: 'Alpha', subject: 'Same iteration')
      IssueRelation.create!(issue_from: normal, issue_to: cautioned, relation_type: 'precedes')
      closed = board.task(parent: feature, iteration: 1, team: 'Alpha', subject: 'Closed', closed: true)
      open_board(board, q: 'Normal')

      assert_selector '#pi-board .pi-card--warning', minimum: 1
      [normal, warned, cautioned, closed].each { |task| assert_includes card(task)[:class], 'pi-card--featured' }
      assert_includes card(warned)[:class], 'pi-card--warning'
      assert_includes card(cautioned)[:class], 'pi-card--caution'
      assert_includes card(closed)[:class], 'pi-card--closed'
      assert_equal 'true', card(normal)['data-match']
      colour = color_of(feature)
      [normal, warned, cautioned, closed].each { |task| assert_equal ['4px', colour, '1px'], left_edge(task), "##{task.id}" }

      # An open task of the previous PI, before the next PI starts: an expected spillover in the Unplanned tab.
      travel_to Time.zone.local(2026, 11, 20) do
        Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::OTHER_PI}-I1", status: 'open', effective_date: Date.new(2026, 12, 11))
        open_board(board, pi: PiBoardBacklogBoard::OTHER_PI)
        find('#pi-side-tab-unplanned').click
        spillover = board.task(parent: feature, iteration: 2, team: 'Alpha', subject: 'Spills over')
        refresh
        assert_selector "#pi-side-unplanned .pi-card--expected-spillover[data-issue-id='#{spillover.id}']"
        assert_equal ['4px', colour, '1px'], left_edge(spillover, '#pi-side-unplanned')
      end
    end
  end

  # The Features and the Unplanned tab show a feature in the colour its cards have on the board.
  def test_the_feature_lists_use_the_colour_of_the_cards
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')
      planned = board.task(parent: feature, iteration: 1, team: 'Alpha')
      board.task(parent: feature, subject: 'Not planned yet')
      open_board(board)

      edge = card(planned).evaluate_script('getComputedStyle(this).borderLeftColor')
      assert_equal edge, color_of(feature)
      assert_equal edge, find(".pi-feature[data-feature-id='#{feature.id}']").evaluate_script('getComputedStyle(this).borderLeftColor')
      find('#pi-side-tab-unplanned').click
      group = find("#pi-side-unplanned .pi-backlog__feature[data-feature-id='#{feature.id}']")
      assert_equal edge, group.evaluate_script('getComputedStyle(this).borderLeftColor')
    end
  end

  # Everything a user can click on the board is a target of at least 24 x 24 px (WCAG 2.5.8): the cards
  # and their buttons, the row and iteration buttons, "+", "+ n more" and the releases. Two kinds are drawn
  # smaller and answer a click on a larger area around them, the absence bars and the number link of a card
  # (test_an_absence_bar_and_the_number_of_a_card_answer_a_click_on_24_px).
  def test_everything_clickable_is_at_least_24_px_except_the_absence_bars_and_the_number_link
    with_backlog_board do |board|
      board.project.trackers << Tracker.find(3)
      type = VersionCustomField.create!(name: 'Type', field_format: 'list', possible_values: ['Feature release'])
      Version.create!(project: board.project, name: 'Release 1', status: 'open', effective_date: Date.new(2026, 11, 9),
                      custom_field_values: { type.id.to_s => 'Feature release' })
      extra = { 'tracker_roles' => board.settings['tracker_roles'].merge('3' => 'absence'), 'absence_project_id' => board.project.id.to_s,
                'release_type_field_id' => type.id.to_s, 'release_types' => ['Feature release'] }
      with_people(board, 'Alpha', extra: extra) do |anna|
        Issue.generate!(project: board.project, tracker: Tracker.find(3), assigned_to: anna, subject: 'Holiday',
                        start_date: Date.new(2026, 11, 4), due_date: Date.new(2026, 11, 6))
        first = board.task(iteration: 2, team: 'Alpha', assignee: anna, subject: 'Bake the bread')
        IssueRelation.create!(issue_from: first, issue_to: board.task(iteration: 2, team: 'Alpha', assignee: anna), relation_type: 'precedes')
        6.times { board.task(iteration: 1, team: 'Alpha', assignee: anna) } # "+ 1 more" and "Carry over" (iteration 1 has ended)
        open_board(board)
        %w[.pi-milestone .pi-absence .pi-lane__absence .pi-lane-arrow .pi-col-toggle .pi-cell__add-task .pi-cell__more .pi-row__all
           .pi-card__deps .pi-card__carry-over .pi-card__id].each { |part| assert_selector "#pi-board #{part}", minimum: 1 }

        small = evaluate_script(<<~JS)
          [...document.querySelectorAll('#pi-board :is(a, button, summary, select, input, .pi-card)')]
            .filter((node) => node.getClientRects().length > 0)
            .map((node) => [node.classList[0] || node.tagName, node.getBoundingClientRect()])
            .filter(([, box]) => box.width < 24 || box.height < 24)
            .map(([kind, box]) => [kind, `${kind} ${Math.round(box.width)} x ${Math.round(box.height)}`])
        JS
        # Fails when a third kind gets too small, and when one of the two is drawn larger and this exception is stale.
        assert_equal %w[pi-absence pi-card__id], small.map(&:first).uniq.sort, small.map(&:last).uniq.inspect
      end
    end
  end

  # The number is a link to the issue; an unfinished task shows what remains of its estimate and the estimate.
  def test_the_number_links_to_the_issue_and_the_estimate_shows_what_remains
    with_backlog_board do |board|
      task = board.task(iteration: 2, team: 'Alpha', subject: 'Bake the bread', estimate: 16)
      task.update!(done_ratio: 25)
      with_settings(plugin_redmine_pi_board: board.settings.merge('remaining_estimate_field_id' => 'estimated_remaining_hours')) do
        open_board(board)

        link = card(task).find('a.pi-card__id', exact_text: "##{task.id}")
        assert link['href'].end_with?("/issues/#{task.id}")
        within(card(task)) { assert_selector '.pi-card__estimate', exact_text: '1.5 / 2 d' }
      end
    end
  end

  # A closed task is muted, in a lighter tint and grey text, and has the "done" tick.
  def test_a_closed_card_is_muted_with_a_done_symbol
    with_backlog_board do |board|
      open = board.task(iteration: 1, team: 'Alpha', subject: 'Still open')
      done = board.task(iteration: 1, team: 'Alpha', subject: 'Done already', closed: true)
      open_board(board)

      within(card(done)) { assert_selector '.pi-card__icon--done[aria-label="Done"]', text: '✓' }
      within(card(open)) { assert_no_selector '.pi-card__icon--done' }
      assert_not_equal style(card(open), 'background-color'), style(card(done), 'background-color')
      assert_equal 'rgb(107, 107, 107)', style(card(done).find('.pi-card__subject'), 'color')
      assert_not_equal style(card(open).find('.pi-card__subject'), 'color'), style(card(done).find('.pi-card__subject'), 'color')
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
