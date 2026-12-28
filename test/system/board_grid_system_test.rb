# frozen_string_literal: true

require_relative '../support/pi_board_system_case'
require_relative '../support/pi_board_tags_support'

# The board drawn in a real browser from the data the server sends
# (pi_board_render.js, pi_board_grid.js) and updated after a change. What the
# data contains is tested in test/functional; here: that the browser draws it as
# the stylesheet and the other scripts expect, safely, and updates only what changed.
class BoardGridSystemTest < PiBoardSystemCase
  include PiBoardTagsSupport

  # Redmine gives every element with a title a tooltip of its own and looks for a field to focus when the page
  # is ready. With a full board on the page that takes more than a second on a slow laptop.
  def test_the_board_is_drawn_after_redmines_own_page_scripts
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')

      open_board(board)

      assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}'] [title]"
      in_the_board, elsewhere = evaluate_script(<<~JS)
        (() => {
          const seen = [...document.querySelectorAll('[title]')].filter((element) => jQuery(element).tooltip('instance'));
          const inTheBoard = seen.filter((element) => element.closest('#pi-board')).length;
          return [inTheBoard, seen.length - inTheBoard];
        })()
      JS
      assert_equal 0, in_the_board
      assert_operator elsewhere, :>, 0, 'Redmine does this no longer: the test proves nothing any more'
    end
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
      find('#pi-side-tab-plan_check').click
      assert_selector '#pi-board-plan-check .pi-plan-check__finding', text: 'Not planned yet'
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

  # The second drop does not wait for the first to be saved, and is not refused because of it.
  def test_a_card_moved_twice_in_a_row_ends_where_it_was_dropped_last
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      open_board(board)
      cells = [2, 1, 2].map { |number| "#{cell('Alpha', board.version(number))} .pi-cell__cards" }

      execute_script(<<~JS, task.id.to_s, cells)
        const [id, cells] = arguments;
        cells.forEach((selector) => {
          const card = document.querySelector(`#pi-board .pi-card[data-issue-id='${id}']`);
          const target = document.querySelector(selector);
          const dataTransfer = new DataTransfer();
          const clientY = target.getBoundingClientRect().bottom - 2;
          const fire = (node, type) => node.dispatchEvent(new DragEvent(type, { bubbles: true, cancelable: true, dataTransfer, clientY }));
          fire(card, 'dragstart'); fire(target, 'dragover'); fire(target, 'drop'); fire(card, 'dragend');
        });
      JS

      assert_selector '.pi-save-state', text: I18n.t(:label_pi_board_saved)
      assert_selector "#{cells.last} .pi-card[data-issue-id='#{task.id}']"
      assert_no_selector '.pi-board-message', visible: true
      assert_equal board.version(2).id, task.reload.fixed_version_id
      assert_equal 3, task.journals.count
    end
  end

  def test_a_locked_iteration_shows_a_lock_and_takes_no_dropped_card
    with_backlog_board do |board|
      board.version(2).update!(status: 'locked')
      task = board.task(iteration: 1, team: 'Alpha')
      open_board(board)
      locked = ".pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(2).id}']"

      assert_selector ".pi-board__header[data-name='#{board.version(2).name}'] .pi-board__locked[aria-label='Locked']", text: '🔒'
      assert_no_selector ".pi-board__header[data-name='#{board.version(1).name}'] .pi-board__locked"

      drag(task, "#{locked} .pi-cell__cards")

      assert_selector '.pi-board-message', visible: true, text: /locked or closed/
      assert_selector ".pi-cell[data-iteration-id='#{board.version(1).id}'] .pi-card[data-issue-id='#{task.id}']"
      assert_no_selector "#{locked} .pi-card"
      assert_equal board.version(1).id, task.reload.fixed_version_id
    end
  end

  # Without a field for a person's team the rows are the teams; "No team" is a row only while it holds cards.
  def test_the_rows_are_the_teams_and_no_team_only_while_it_has_cards
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      open_board(board)

      assert_equal %w[Alpha Beta], all('#pi-board .pi-board__team-label').map(&:text)
      assert_no_selector '.pi-board-lane-switch'

      loose = board.task(iteration: 1)
      refresh

      assert_selector '#pi-board .pi-board__team-label', text: 'No team'
      assert_selector ".pi-cell[data-team-id=''][data-iteration-id='#{board.version(1).id}'] .pi-card[data-issue-id='#{loose.id}']"
    end
  end

  # One drag changes team and iteration in one issue change by the user, and the loads of both cells follow.
  def test_a_card_dragged_to_another_team_and_iteration_is_saved_and_the_loads_follow
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', estimate: 8)
      open_board(board)
      source = ".pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(1).id}']"
      target = ".pi-cell[data-team-id='Beta'][data-iteration-id='#{board.version(2).id}']"
      assert_selector "#{source} .pi-cell__load", text: '1 d'
      assert_no_selector "#{target} .pi-cell__load", text: '1 d'

      drag(task, "#{target} .pi-cell__cards")

      assert_selector "#{target} .pi-card[data-issue-id='#{task.id}']"
      assert_selector "#{target} .pi-cell__load", text: '1 d'
      assert_no_selector "#{source} .pi-cell__load", text: '1 d'
      task.reload
      assert_equal [board.version(2).id, 'Beta'], [task.fixed_version_id, task.custom_field_value(board.team_field)]
      assert_equal [User.find(1)], task.journals.map(&:user)
    end
  end

  # Subprojects as teams: Anna is in team Alpha only. Her task dropped on Beta asks who takes it over there;
  # Cancel (Escape) puts the card back, a choice saves the move and the new assignee in one change.
  def test_a_card_dragged_to_a_team_its_assignee_cannot_join_asks_for_a_new_assignee
    with_backlog_board do |board|
      alpha, beta = %w[Alpha Beta].map { |name| Project.generate_with_parent!(board.project, name: name, tracker_ids: [1, 2]) }
      [1, 2].each { |number| board.version(number).update!(sharing: 'descendants') }
      anna = User.generate!(firstname: 'Anna', lastname: 'Alpha')
      ben = User.generate!(firstname: 'Ben', lastname: 'Beta')
      User.add_to_project(anna, alpha, Role.find(2))
      User.add_to_project(ben, beta, Role.find(2))
      task = Issue.generate!(project: alpha, tracker_id: 1, fixed_version: board.version(1), assigned_to: anna)
      with_board_settings(board, 'team_source' => 'subprojects') do
        open_board(board)
        target = "#{cell(beta.id, board.version(2))} .pi-cell__cards"

        drag(task, target)
        within('#pi-board-assignee') do
          assert_text 'Anna Alpha cannot be assigned in Beta'
          assert_equal ['Nobody (leave unassigned)', 'Ben Beta'], all('option').map(&:text)
          assert_button 'Cancel'
          find_field('New assignee', focused: true).send_keys(:escape)
        end
        assert_selector "#{cell(alpha.id, board.version(1))} .pi-card[data-issue-id='#{task.id}']"
        assert_equal [alpha.id, anna.id], task.reload.values_at(:project_id, :assigned_to_id)

        drag(task, target)
        within('#pi-board-assignee') do
          select 'Ben Beta', from: 'New assignee'
          click_on 'Move'
        end
        assert_no_selector '#pi-board-assignee', visible: true
        assert_selector "#{target} .pi-card[data-issue-id='#{task.id}']"
        assert_no_selector '.pi-card--saving'
        assert_equal [beta.id, ben.id, board.version(2).id], task.reload.values_at(:project_id, :assigned_to_id, :fixed_version_id)
        assert_equal 1, task.journals.count
      end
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

  # A release above the rows is a link on a line of its own, high enough to hit.
  def test_a_milestone_is_a_link_big_enough_to_hit
    with_backlog_board do |board|
      type = VersionCustomField.create!(name: 'Type', field_format: 'list', possible_values: ['Feature release'])
      Version.create!(project: board.project, name: 'Release 1', status: 'open', effective_date: board.iteration(2).start_date,
                      custom_field_values: { type.id.to_s => 'Feature release' })
      settings = board.settings.merge('release_type_field_id' => type.id.to_s, 'release_types' => ['Feature release'])
      with_settings(plugin_redmine_pi_board: settings) do
        open_board(board)

        link = find('#pi-board a.pi-milestone', text: 'Release 1')
        assert_operator evaluate_script('arguments[0].getBoundingClientRect().height', link), :>=, 24
      end
    end
  end

  # A release stands in the row above the teams, in the column of the iteration of its date. The row takes
  # no dropped card and the version stays as it was.
  def test_a_release_stands_above_the_teams_in_the_iteration_of_its_date_and_takes_no_drop
    with_backlog_board do |board|
      type = VersionCustomField.create!(name: 'Type', field_format: 'list', possible_values: ['Feature release'])
      release = Version.create!(project: board.project, name: 'Release 1', status: 'open', effective_date: Date.new(2026, 11, 20),
                                custom_field_values: { type.id.to_s => 'Feature release' })
      task = board.task(iteration: 1, team: 'Alpha')
      settings = board.settings.merge('release_type_field_id' => type.id.to_s, 'release_types' => ['Feature release'])
      with_settings(plugin_redmine_pi_board: settings) do
        open_board(board)

        assert_no_selector ".pi-board__milestones[data-iteration-id='#{board.version(1).id}'] .pi-milestone"
        row = ".pi-board__milestones[data-iteration-id='#{board.version(2).id}']"
        link = find("#{row} a.pi-milestone", exact_text: '⚑ Release 1')
        assert link['href'].end_with?("/versions/#{release.id}")
        top = ->(selector) { evaluate_script("document.querySelector(\"#{selector}\").getBoundingClientRect().top") }
        assert_operator top.call('.pi-board__milestones-label'), :<, top.call('#pi-board .pi-board__team')

        before = release.reload.attributes
        drag(task, row)
        assert_no_selector '.pi-card--saving', wait: 0 # a card taken by a drop starts saving at once
        assert_selector ".pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(1).id}'] .pi-card[data-issue-id='#{task.id}']"
        assert_equal board.version(1).id, task.reload.fixed_version_id
        assert_equal before, release.reload.attributes
      end
    end
  end

  # Each iteration's header names it and gives its dates; each cell holds the cards of its team and
  # iteration under the cell's load.
  def test_each_header_shows_its_iteration_and_dates_and_each_cell_its_cards_and_load
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha', estimate: 8)
      second = board.task(iteration: 2, team: 'Beta', estimate: 4)
      open_board(board)

      headers = all('#pi-board .pi-board__header')
      assert_equal ['2026-PI4-I1', '2026-PI4-I2'], headers.map { |header| header.find('strong').text }
      assert_includes headers[0].text, '11/02/2026 – 11/13/2026'
      assert_includes headers[1].text, '11/14/2026 – 11/27/2026'
      { first => ['Alpha', 1, '1 d'], second => ['Beta', 2, '0.5 d'] }.each do |task, (team, number, load)|
        cell = ".pi-cell[data-team-id='#{team}'][data-iteration-id='#{board.version(number).id}']"
        assert_selector "#{cell} > .pi-cell__load", text: /\A#{Regexp.escape(load)}/
        assert_equal [task.id.to_s], all("#{cell} .pi-card").pluck('data-issue-id')
      end
    end
  end

  # Opened again, the board shows what was changed in Redmine meanwhile.
  def test_a_reload_shows_what_was_changed_in_redmine_meanwhile
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Before')
      open_board(board)
      assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}'] .pi-card__subject", text: 'Before'

      task.reload.update!(subject: 'After', fixed_version_id: board.version(2).id)
      added = board.task(iteration: 1, team: 'Beta', subject: 'Added in Redmine')
      visit current_url

      moved = ".pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(2).id}'] .pi-card[data-issue-id='#{task.id}']"
      assert_selector "#{moved} .pi-card__subject", text: 'After'
      assert_selector ".pi-cell[data-team-id='Beta'][data-iteration-id='#{board.version(1).id}'] .pi-card[data-issue-id='#{added.id}']"
    end
  end

  # A message above the board pushes it down; the board is fitted again and still ends inside the window.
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
      assert wait_for { evaluate_script(bottom) } # the resize observer runs after the next layout
    end
  end

  # Someone else changed the task after the board was loaded: Redmine's lock version refuses the move,
  # the card goes back to its place with the other change, and a message says why.
  def test_a_move_of_a_task_changed_meanwhile_is_refused_and_the_card_shows_the_other_change
    with_backlog_board do |board|
      task = board.task(subject: 'Before', iteration: 1, team: 'Alpha')
      open_board(board)
      task.reload.update!(subject: 'Changed by someone else')

      drag(task, ".pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(2).id}'] .pi-cell__cards")

      assert_selector '.pi-board-message', text: I18n.t(:notice_issue_update_conflict), visible: true
      source = ".pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(1).id}']"
      assert_selector "#{source} .pi-card[data-issue-id='#{task.id}'] .pi-card__subject", text: 'Changed by someone else'
      assert_equal board.version(1).id, task.reload.fixed_version_id
    end
  end

  # What was not saved stays said while the user goes on with other cards.
  def test_the_message_of_a_refused_move_stays_until_the_same_card_is_moved_again
    with_backlog_board do |board|
      refused, other = Array.new(2) { board.task(iteration: 1, team: 'Alpha') }
      open_board(board)
      refused.reload.update!(subject: 'Changed by someone else')
      target = ".pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(2).id}'] .pi-cell__cards"

      drag(refused, target)
      assert_selector '.pi-board-message', text: I18n.t(:notice_issue_update_conflict), visible: true
      drag(other, target)
      assert wait_for { other.reload.fixed_version_id == board.version(2).id }
      assert_selector '.pi-board-message', text: I18n.t(:notice_issue_update_conflict), visible: true

      assert_selector ".pi-card[data-issue-id='#{refused.id}'] .pi-card__subject", text: 'Changed by someone else'
      drag(refused, target)
      assert wait_for { refused.reload.fixed_version_id == board.version(2).id }
      assert_no_selector '.pi-board-message', visible: true
    end
  end

  # A page that is open while the plugin is updated loads itself again, but takes nobody's text away.
  def test_a_board_opened_before_an_update_loads_itself_again_once_nothing_typed_would_be_lost
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      open_board(board)
      execute_script(<<~JS)
        document.body.dataset.opened = 'before the update';
        const { dataset } = document.getElementById('pi-board');
        dataset.gridUrl = dataset.gridUrl.replace(/release=[^&]+/, 'release=1.9.0');
        const { fetch } = window;
        window.fetch = (...request) => fetch(...request).finally(() => setTimeout(() => { document.body.dataset.told = 'yes'; }, 100));
      JS

      first('.pi-cell__add-task').click
      stays_when_told
      execute_script("document.querySelector('dialog[open]').close()")
      card(task).find('.pi-card__subject').click
      fill_in 'pi-panel-subject', with: 'Half a sen'
      stays_when_told
      assert_field 'pi-panel-subject', with: 'Half a sen'

      find('.pi-card-panel__close').click
      execute_script('window.PiBoard.refresh({ now: true })')
      assert_no_selector 'body[data-opened]'
      assert_selector '#pi-board .pi-card'
    end
  end

  def stays_when_told
    execute_script("delete document.body.dataset.told; window.PiBoard.refresh({ now: true })")
    assert_selector 'body[data-told][data-opened]'
  end

  def test_a_refresh_keeps_the_scroll_position_and_the_focus
    with_backlog_board do |board|
      tasks = Array.new(40) { |i| board.task(subject: "Task #{i}", iteration: 1, team: 'Alpha') }
      open_board(board)
      find('.pi-cell__more').click # all 40 cards: the board scrolls
      focused = tasks[20]
      card(focused).execute_script('this.focus({ preventScroll: true })')
      execute_script("document.getElementById('pi-board').scrollTop = 300")

      tasks[21].reload.update!(subject: 'Changed meanwhile')
      execute_script('window.PiBoard.refresh()') # as the polling does: a click on Refresh would take the focus

      assert_selector "#pi-board .pi-card[data-issue-id='#{tasks[21].id}'] .pi-card__subject", text: 'Changed meanwhile'
      assert_equal 300, evaluate_script("document.getElementById('pi-board').scrollTop")
      assert_equal focused.id.to_s, evaluate_script('document.activeElement.dataset.issueId')
    end
  end

  # Names and tags as well as subjects (above): OWASP DOM based XSS prevention.
  def test_a_name_and_a_tag_with_markup_stay_text
    with_backlog_board do |board|
      attack = '<img src=x onerror="window.piBoardAttacked = true">'
      person = board.member
      person.update!(lastname: attack)
      task = board.task(iteration: 1, team: 'Alpha', assignee: person)

      with_tags({ task.id => [attack] }) { open_board(board) }

      assert_equal person.name, card(task).find('.pi-card__assignee')['title']
      assert_equal attack, card(task).find('.pi-card__tag').text
      assert_no_selector '#pi-board img'
      assert_nil evaluate_script('window.piBoardAttacked')
    end
  end

  # The board's texts, also those the browser draws from the data, follow the language of the user's account.
  def test_the_board_speaks_the_language_of_the_users_account
    with_backlog_board do |board|
      task = board.task(iteration: 1, estimate: 8)
      user = board.user_with(:view_issues, :view_program_board)
      user.update!(language: 'de')

      open_board(board, user: user)

      assert_equal '1 T', card(task).find('.pi-card__estimate').text
      assert_selector '#pi-board .pi-board__team-label', text: 'Kein Team'
      assert_selector '.pi-board-refresh', text: 'Aktualisieren'
    end
  end
end
