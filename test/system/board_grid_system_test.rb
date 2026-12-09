# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# The board drawn in a real browser from the data the server sends
# (pi_board_render.js, pi_board_grid.js) and updated after a change. What the
# data contains is tested in test/functional; here: that the browser draws it as
# the stylesheet and the other scripts expect, safely, and updates only what changed.
class BoardGridSystemTest < PiBoardSystemCase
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
      assert_selector '#pi-board-plan-check summary', text: /Plan check/, visible: :all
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
end
