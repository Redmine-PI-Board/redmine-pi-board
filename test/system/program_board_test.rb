# frozen_string_literal: true

require_relative '../../../../test/application_system_test_case'
require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_capybara_chrome'

# PB-908: the board drawn in a real browser from the data the server sends
# (pi_board_render.js, pi_board_grid.js) and updated after a change. What the
# data contains is tested in test/functional; here: that the browser draws it as
# the stylesheet and the other scripts expect, safely, and updates only what changed.
class ProgramBoardTest < ApplicationSystemTestCase
  include PiBoardBacklogSupport

  PASSWORD = 'pi-board-system-test'

  def open_board(board, user: User.find(1), **params)
    user.update!(password: PASSWORD, password_confirmation: PASSWORD) unless user.admin?
    log_user(user.login, user.admin? ? 'admin' : PASSWORD)
    execute_script('window.localStorage.clear()') # the board keeps collapsed rows and choices there
    visit "/projects/#{board.project.identifier}/program_board?#{{ pi: PiBoardBacklogBoard::PI }.merge(params).to_query}"
    assert_selector '#pi-board .pi-board__corner'
  end

  def card(task) = find("#pi-board .pi-card[data-issue-id='#{task.id}']")

  def refresh
    find('.pi-board-refresh').click
  end

  # Moves a card onto a cell as a drag and drop by the user would (HTML5 drag events).
  def drag(task, cell_selector)
    execute_script(<<~JS, card(task), find(cell_selector))
      const [card, cell] = arguments;
      const data = new DataTransfer();
      const fire = (target, type) => target.dispatchEvent(new DragEvent(type, {
        bubbles: true, cancelable: true, dataTransfer: data, clientY: cell.getBoundingClientRect().bottom - 2 }));
      fire(card, 'dragstart'); fire(cell, 'dragover'); fire(cell, 'drop'); fire(card, 'dragend');
    JS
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
      assert_selector "#pi-backlog .pi-card[data-issue-id='#{loose.id}']"
      assert_selector '#pi-board-features .pi-feature__select', text: 'Gipfeli app'
      assert_selector '#pi-board-plan-check summary', text: /Plan check/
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

  def test_a_search_marks_the_matching_card
    with_backlog_board do |board|
      match = board.task(subject: 'Zopf recipe', iteration: 1, team: 'Alpha')
      other = board.task(subject: 'Other', iteration: 1, team: 'Alpha')

      open_board(board, q: 'zopf')

      assert_equal 'true', card(match)['data-match']
      assert_nil card(other)['data-match']
    end
  end

  def test_a_collapsed_row_stays_collapsed_after_a_refresh
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      open_board(board)

      find('.pi-board__team', text: 'Alpha').click
      assert_selector '.pi-board__team.pi-lane--collapsed', text: 'Alpha'
      task.reload.update!(subject: 'Changed meanwhile')
      refresh

      assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}'] .pi-card__subject", text: 'Changed meanwhile', visible: :all
      assert_selector '.pi-board__team.pi-lane--collapsed', text: 'Alpha'
    end
  end

  # IAEDP-159: the feature search of "Add task" takes non-matching features out
  # of the list (Safari shows hidden options), and they come back.
  def test_the_feature_search_of_add_task_narrows_the_list
    with_backlog_board do |board|
      login = board.feature(subject: 'Login', rank: 1000)
      board.feature(subject: 'Billing', rank: 2000)
      board.task(iteration: 1, team: 'Alpha', parent: login)
      open_board(board)

      first('.pi-cell__add-task').click
      within('#pi-board-cell-task') do
        fill_in 'pi-cell-task-feature-query', with: 'log'
        # Taken out of the list, not only hidden: Safari would still show a hidden option.
        assert_equal ["##{login.id} Login"], all('#pi-cell-task-feature option', visible: :all).map { |option| option.text(:all) }
        fill_in 'pi-cell-task-feature-query', with: '', fill_options: { clear: :backspace }
        assert_equal 2, all('#pi-cell-task-feature option', visible: :all).size
      end
    end
  end

  # IAEDP-159: an open breakdown follows the board's refresh instead of polling
  # on its own.
  def test_an_open_breakdown_follows_the_board
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      board.task(iteration: 1, team: 'Alpha', parent: feature, subject: 'First step')
      open_board(board)

      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
      within('#pi-board-breakdown') { assert_text 'First step' }
      board.task(iteration: 1, team: 'Alpha', parent: feature, subject: 'Second step')
      execute_script("document.querySelector('.pi-board-refresh').click()") # the dialog is modal

      within('#pi-board-breakdown') { assert_text 'Second step' }
    end
  end
end
