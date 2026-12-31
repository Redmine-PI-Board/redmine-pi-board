# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# A board whose requests fail, because the login has ended or Redmine does not answer.
class BoardConnectionSystemTest < PiBoardSystemCase
  TOKEN = "document.querySelector('meta[name=csrf-token]').content"

  # As in production: Redmine's tests go without tokens.
  def with_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  def test_who_signed_in_again_in_another_tab_goes_on_planning
    with_backlog_board do |board|
      with_forgery_protection do
        task = board.task(iteration: 1, team: 'Alpha')
        user = board.member
        Role.find(1).add_permission!(:view_program_board, :edit_program_board)
        open_board(board, user: user)
        within_window(open_new_window) do
          visit '/my/page'
          sign_out_user
          log_user(user.login, PASSWORD)
        end

        token = evaluate_script(TOKEN)
        refresh
        assert wait_for { evaluate_script(TOKEN) != token }, 'the page has the token of the new login'
        drag(task, cell('Alpha', board.version(2)))

        assert_selector "#{cell('Alpha', board.version(2))} .pi-card[data-issue-id='#{task.id}']:not(.pi-card--saving)"
        assert_equal board.version(2), task.reload.fixed_version
        within_window(open_new_window) do
          visit '/my/page'
          assert_current_path '/my/page'
        end
      end
    end
  end

  def test_a_board_whose_login_ended_leads_back_to_the_same_board
    with_backlog_board do |board|
      with_forgery_protection do
        task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
        open_board(board, lanes: 'people')
        card(task).find('.pi-card__subject').click
        fill_in 'pi-panel-subject', with: 'Bake the rolls'
        end_login
        refresh
        assert_notice :text_pi_board_signed_out

        address = current_url
        within_window(window_opened_by { find('.pi-board-connection').click_link(I18n.t(:label_pi_board_sign_in)) }) do
          fill_in 'username', with: 'admin'
          fill_in 'password', with: 'admin'
          find('input[name=login]').click
          assert_selector '#pi-board .pi-card'
          assert_equal address, current_url
        end

        show_page(true)
        assert_no_notice
        assert_field 'pi-panel-subject', with: 'Bake the rolls'
        find('.pi-card-panel__form [type=submit]').click
        assert_selector '.pi-card-panel__message', text: I18n.t(:notice_successful_update)
        assert_equal 'Bake the rolls', task.reload.subject
      end
    end
  end

  # One check without an answer is nothing yet: a laptop that wakes up has no network for a moment.
  def test_a_board_without_an_answer_says_so_and_goes_on_by_itself
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      open_board(board)
      answer('/grid', with: NO_ANSWER)
      refresh
      sleep 1
      assert_no_notice
      assert_notice :text_pi_board_unreachable

      task.reload.update!(subject: 'Changed meanwhile')
      answer('/grid')
      assert_no_notice
      assert_selector '#pi-board .pi-card__subject', text: 'Changed meanwhile'
    end
  end

  def test_a_board_its_user_may_no_longer_see_says_so
    with_backlog_board do |board|
      user = board.user_with(:view_issues, :view_program_board)
      open_board(board, user: user)
      user.members.first.roles.first.remove_permission!(:view_program_board)
      refresh
      assert_notice :text_pi_board_gone
    end
  end

  # It would move the board under the card that is dragged, when it comes and when it goes.
  def test_the_notice_waits_until_a_card_is_dropped
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      open_board(board)
      hold = lambda do |answer| # until the card is dragged
        execute_script('window.piBoardHold = new Promise((done) => { window.piBoardRelease = done; })')
        answer('/grid', with: "window.piBoardHold.then(() => #{answer})")
      end

      hold.call(response(403))
      refresh
      while_dragging { assert_no_notice }
      assert_notice :text_pi_board_gone

      hold.call('window.piBoardFetch(url, options)')
      refresh
      while_dragging { assert_notice :text_pi_board_gone }
      assert_no_notice
    end
  end

  # The answer to a check that was sent before comes during the drag.
  def while_dragging
    drag = ->(type) { find('.pi-card').execute_script("this.dispatchEvent(new DragEvent('#{type}', { bubbles: true, dataTransfer: new DataTransfer() }))") }
    drag.call('dragstart')
    execute_script('window.piBoardRelease()')
    sleep 1
    yield
    drag.call('dragend')
  end

  def assert_notice(text) = assert_selector('.pi-board-connection', text: I18n.t(text))
  def assert_no_notice = assert_no_selector('.pi-board-connection .flash')

  # Whoever only opened something has changed nothing.
  def test_a_card_that_cannot_be_opened_says_nothing_of_a_change
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      IssueRelation.create!(issue_from: task, issue_to: board.task(iteration: 2, team: 'Alpha'), relation_type: 'precedes')
      open_board(board)
      { NO_ANSWER => '.pi-card__subject', response(502) => '.pi-card__deps', response(500) => '.pi-card__subject' }.each do |answer, link|
        answer('/issues/', with: answer)
        card(task).find(link).click
        assert_equal I18n.t(:text_pi_board_open_failed), find('.pi-board-message').text
        find('.pi-board-message__close').click
      end

      answer('/issues/')
      card(task).find('.pi-card__subject').click
      assert_selector '.pi-card-panel__form'
      assert_no_selector '.pi-board-message'
    end
  end

  def test_a_change_says_why_it_was_not_saved
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      open_board(board)
      { response(403) => I18n.t(:text_pi_board_unsaved_forbidden),
        response(502, '<h1>Bad Gateway</h1>') => I18n.t(:text_pi_board_unsaved_unreachable),
        NO_ANSWER => I18n.t(:text_pi_board_unsaved_unreachable),
        response(200, '{ "ok": ') => I18n.t(:text_pi_board_unsaved_unreachable),
        response(500, '<h1>Error</h1>') => I18n.t(:text_pi_board_move_failed),
        response(422, { errors: ['The iteration is locked.'] }.to_json) => 'The iteration is locked.' }.each do |answer, text|
        answer('/place', with: answer)
        drag(task, cell('Alpha', board.version(2)))
        assert_equal text, find('.pi-board-message').text
        assert_selector "#{cell('Alpha', board.version(1))} .pi-card[data-issue-id='#{task.id}']"
        find('.pi-board-message__close').click
      end
    end
  end

  def test_a_change_after_the_login_ended_stays_typed_and_leads_to_the_login
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      open_board(board, lanes: 'people')
      card(task).find('.pi-card__subject').click
      within('#pi-board-card-panel') do
        fill_in 'subject', with: 'Bake the rolls'
        end_login
        find('.pi-card-panel__form [type=submit]').click

        assert_selector '.pi-card-panel__message', text: I18n.t(:text_pi_board_unsaved_signed_out)
        assert_field 'subject', with: 'Bake the rolls'
        assert_equal ['/login', URI(current_url).request_uri], sign_in_link('.pi-card-panel__message')
      end
      assert_equal 'Bake the bread', task.reload.subject
    end
  end

  # Where "Sign in again" in this message leads: the page and where that leads back to.
  def sign_in_link(message)
    uri = URI(find(message).find_link(I18n.t(:label_pi_board_sign_in))[:href])
    [uri.path, Rack::Utils.parse_query(uri.query)['back_url']]
  end

  # And the next search takes the message back.
  def test_a_search_that_fails_says_so
    with_backlog_board do |board|
      board.feature(subject: 'Gipfeli', pi: PiBoardBacklogBoard::OTHER_PI)
      first = board.task(iteration: 1, team: 'Alpha', subject: 'Bake Gipfeli')
      task = board.task(iteration: 2, team: 'Alpha', subject: 'Sell the bread')
      IssueRelation.create!(issue_from: first, issue_to: task, relation_type: 'precedes')
      open_board(board)

      card(task).find('.pi-card__deps').click
      search_fails('/tasks', 'pi-deps', '#pi-board-dependencies')
      first('.pi-cell__add-task').click
      search_fails('/tasks', 'pi-cell-task', '#pi-board-cell-task', query: 'pred-query')
      find('#pi-side-tab-unplanned').click
      find('.pi-backlog__add-feature').click
      search_fails('/features', 'pi-add-feature', '#pi-board-add-feature')
    end
  end

  def search_fails(request, name, dialog, query: 'query')
    within(dialog) do
      answer(request, with: response(500))
      find(".#{name}__#{query}").fill_in(with: 'Gip')
      assert_selector ".#{name}__message", text: I18n.t(:text_pi_board_search_failed)

      answer(request) # by Redmine
      find(".#{name}__#{query}").fill_in(with: 'Gipfeli')
      assert_selector ".#{name}__results li", text: 'Gipfeli'
      assert_no_selector ".#{name}__message"
      find('button', text: I18n.t(:label_pi_board_close)).click
    end
  end
end
