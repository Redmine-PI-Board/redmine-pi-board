# frozen_string_literal: true

require_relative '../support/pi_board_state_support'
require_relative '../support/pi_board_system_case'

# An open board follows changes made elsewhere: by polling, and with live updates over a websocket.
class BoardLiveUpdatesSystemTest < PiBoardSystemCase
  include PiBoardStateSupport

  teardown do
    page.driver.browser.execute_cdp('Page.removeScriptToEvaluateOnNewDocument', identifier: @socket_watch) if @socket_watch
  end

  def test_the_board_polls_and_shows_a_change_made_in_redmine_without_reloading
    with_backlog_board do |board|
      with_board_settings(board, 'refresh_interval' => '2') do
        task = board.task(iteration: 1, team: 'Alpha')
        open_board(board)
        execute_script('window.piBoardSamePage = true')
        shown = find('.pi-board-updated time').text
        assert_match(/\d/, shown, 'the time of the last update')

        task.reload.update!(status: IssueStatus.find(2)) # a developer sets the status in Redmine

        assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}'] .pi-card__status", text: IssueStatus.find(2).name
        assert evaluate_script('window.piBoardSamePage'), 'the page was not reloaded'
        assert_not_equal shown, find('.pi-board-updated time').text
      end
    end
  end

  # A board nobody sees asks for nothing, and for what it missed as soon as it is seen again.
  def test_a_board_in_the_background_waits_until_it_is_seen
    with_backlog_board do |board|
      with_board_settings(board, 'refresh_interval' => '5') do
        task = board.task(iteration: 1, team: 'Alpha')
        open_board(board)
        show_page(false)
        task.reload.update!(status: IssueStatus.find(2))

        assert_equal 0, checks_within(6)
        execute_script('const { http } = PiBoard, { send } = http; http.send = (...request) => { window.piBoardAsked = true; return send(...request); };')
        show_page(true)

        assert evaluate_script('window.piBoardAsked'), 'the board asks at once'
        assert_status task, 2
      end
    end
  end

  # How often a board asks for changes during the block, which may read the number so far.
  def checks
    count = 0
    counter = ActiveSupport::Notifications.subscribe('process_action.action_controller') { |event| count += 1 if event.payload[:action] == 'grid' }
    yield -> { count }
    count
  ensure
    ActiveSupport::Notifications.unsubscribe(counter)
  end

  # And in this many seconds after it. That it did not ask is certain after any time; what it did is waited for (checks).
  def checks_within(seconds)
    checks do
      yield if block_given?
      sleep seconds
    end
  end

  # A request that fails is for the notice above the board; an error of the script itself is for the console.
  def test_an_error_while_drawing_reaches_the_console
    with_backlog_board do |board|
      with_board_settings(board, 'refresh_interval' => '0') do
        open_board(board)
        execute_script(<<~JS)
          window.piBoardErrors = [];
          window.addEventListener('unhandledrejection', ({ reason }) => { window.piBoardErrors.push(reason.name); });
          PiBoard.http.send = () => Promise.reject(new Error('no network'));
          PiBoard.refresh({ now: true });
        JS
        sleep 0.2
        assert_empty evaluate_script('window.piBoardErrors')

        execute_script('PiBoard.http.send = () => Promise.resolve({ stamps: null });') # nothing that can be drawn
        2.times do |n| # the board goes on asking
          execute_script('PiBoard.refresh({ now: true })')
          assert wait_for { evaluate_script('window.piBoardErrors').size > n }
        end
        assert_equal ['TypeError'], evaluate_script('window.piBoardErrors').uniq
      end
    end
  end

  # Many changes, on a server that takes half a second to answer: three times as long until the next question.
  def test_a_board_waits_longer_for_a_server_that_answers_slowly
    with_backlog_board do |board|
      with_board_settings(board, 'refresh_interval' => '0') do
        open_board(board)
        execute_script(<<~JS)
          const { http } = window.PiBoard;
          const send = http.send;
          window.piBoardAsked = [];
          http.send = (...request) => {
            window.piBoardAsked.push(Date.now());
            return new Promise((answer) => { setTimeout(answer, 500); }).then(() => send(...request));
          };
          setInterval(() => window.PiBoard.refresh(), 50);
        JS
        asked = wait_for { evaluate_script('window.piBoardAsked').then { |times| times if times.size > 2 } }

        assert_operator asked.each_cons(2).map { |first, second| second - first }.min, :>=, 1990
      end
    end
  end

  # Keeps what arrives over the board's websocket in window.piBoardSocket; the first `failures`
  # connections fail before they open, as behind a proxy that does not pass websockets.
  def watch_websockets(failures: 0)
    @socket_watch = page.driver.browser.execute_cdp('Page.addScriptToEvaluateOnNewDocument', source: <<~JS)['identifier']
      (() => {
        const Real = window.WebSocket;
        const watch = window.piBoardSocket = { attempts: 0, messages: [] };
        window.WebSocket = function (url, protocols) {
          watch.attempts += 1;
          if (watch.attempts <= #{failures}) {
            const refused = { readyState: 3, protocol: '', close() {}, send() {} };
            setTimeout(() => refused.onclose && refused.onclose({ code: 1006 }), 10);
            return refused;
          }
          const socket = watch.socket = new Real(url, protocols);
          socket.addEventListener('message', (e) => watch.messages.push(JSON.parse(e.data)));
          return socket;
        };
        Object.assign(window.WebSocket, { CONNECTING: 0, OPEN: 1, CLOSING: 2, CLOSED: 3 });
      })();
    JS
  end

  def socket_messages = evaluate_script('window.piBoardSocket.messages')

  def subscribed?(wait: WAIT)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + wait
    until socket_messages.any? { |message| message['type'] == 'confirm_subscription' }
      return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.2
    end
    true
  end

  # What the server said about changes: true for "something changed", otherwise the names of the parts it sent.
  def messages_about_changes
    socket_messages.select { |message| message['identifier'] && message['message'] }
                   .map { |message| message['message']['changed'] || JSON.parse(message['message']['answer'])['parts'].keys }
  end

  # A board that is sent the changes, with one task in status 2. The first message only says that something changed: the
  # server looks up then who sees the same, for the next ones. States are shared as in production (PiBoardCache).
  def with_listening_board
    setup_state_cache
    with_backlog_board do |board|
      with_board_settings(board, 'live_updates' => '1', 'refresh_interval' => '0') do # no polling
        task = board.task(iteration: 1, team: 'Alpha')
        watch_websockets
        checks do |number|
          open_board(board)
          assert subscribed?, 'the board listens'
          assert wait_for { number.call.positive? }, 'it asks once for what changed before it listened'
        end
        task.reload.update!(status: IssueStatus.find(2))
        assert_status task, 2
        assert wait_for { PiBoardOpenBoards.instance_variable_get(:@boards).any?(&:audience) }
        yield task, board
      end
    end
  ensure
    teardown_state_cache
  end

  def assert_status(task, id)
    assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}'] .pi-card__status", text: IssueStatus.find(id).name
  end

  def test_with_live_updates_a_change_in_redmine_reaches_the_board_at_once
    with_listening_board do |task|
      asked = checks_within(1) { task.reload.update!(status: IssueStatus.find(3)) }

      assert_status task, 3
      assert_equal 0, asked
      assert_equal [true, ["card-#{task.id}"]], messages_about_changes
    end
  end

  # The checksum of the whole board in the next message tells it so.
  def test_a_board_that_missed_a_message_asks
    with_listening_board do |task, board|
      other = board.task(iteration: 1, team: 'Alpha')
      assert_selector "#pi-board .pi-card[data-issue-id='#{other.id}']"
      assert_equal(0, checks_within(1) do
        execute_script('const { hear } = PiBoard; PiBoard.hear = () => { PiBoard.hear = hear; window.piBoardLost = true; };') # the next one
        task.reload.update!(status: IssueStatus.find(3))
        assert wait_for { evaluate_script('window.piBoardLost') }
      end)

      assert_equal(1, checks do
        other.reload.update!(status: IssueStatus.find(3))
        assert_status task, 3
        assert_status other, 3
      end)
    end
  end

  # A message that was worked out before the board's own change would put the card back.
  def test_a_board_waits_for_the_message_that_has_its_own_change
    with_listening_board do |task, board|
      PiBoardLiveUpdates.stubs(:boards_changed)
      number, size, compared = evaluate_script('PiBoard.grid.seen()').split('-').map(&:to_i)
      hear([number, size, compared += 1]) # only a board that is sent the changes waits for the next message
      hold_patience
      drag(task, cell('Alpha', board.version(2)))
      assert wait_for { evaluate_script('PiBoard.saving() ? 0 : PiBoard.http.saved()') > number }
      hear([number, size, compared + 1])
      sleep 0.2

      assert_equal [number, size, compared].join('-'), evaluate_script('PiBoard.grid.seen()')
    end
  end

  # The board waits only so long for the message with its own change (PATIENCE), and a slow computer may need longer for
  # it. Here it goes on waiting until the test calls window.piBoardPatience.
  def hold_patience
    execute_script(<<~JS)
      const later = window.setTimeout;
      window.setTimeout = (work, ...rest) => {
        if (work !== PiBoard.refresh) { return later(work, ...rest); }
        window.piBoardPatience = work;
        return -1;
      };
    JS
  end

  # As if this came over the websocket: an answer that the server gave when it had seen this much of the plan.
  def hear(seen)
    execute_script(<<~JS)
      PiBoard.hear({ answer: JSON.stringify({ seen: '#{seen.join('-')}', version: PiBoard.grid.versionWith({}), stamps: {}, parts: {} }) })
    JS
  end

  # The server gives a number of the change log before the change can be read, so a lower one may appear after a higher one.
  def test_a_board_takes_over_what_is_newer
    with_listening_board do
      number, size, compared = evaluate_script('PiBoard.grid.seen()').split('-').map(&:to_i)
      { [number, size - 1, compared + 1] => false, [number - 1, size, compared] => false, [number, size, compared + 1] => true,
        [number, size + 1, compared] => true, [number + 1, 1, compared] => true }.each do |seen, newer|
        before = evaluate_script('PiBoard.grid.seen()')
        hear(seen)
        if newer
          assert wait_for { evaluate_script('PiBoard.grid.seen()') == seen.join('-') }, "#{seen} is newer than #{before}"
        else
          sleep 0.1
          assert_equal before, evaluate_script('PiBoard.grid.seen()')
        end
      end
    end
  end

  # What changes while no websocket is there, nobody tells the board: it asks as soon as there is one again. Action
  # Cable's client opens it after 6 to 12 seconds.
  def test_a_board_whose_websocket_closed_asks_for_what_it_missed
    with_listening_board do |task|
      checks do |number|
        execute_script('piBoardSocket.messages = []; piBoardSocket.socket.close();')
        assert wait_for { number.call.positive? }, 'it asks once because of that'
      end
      assert_equal(0, checks_within(1) { task.reload.update!(status: IssueStatus.find(3)) })
      assert_status task, 2

      assert subscribed?, 'the board connects again'
      assert_status task, 3
      assert_empty messages_about_changes
    end
  end

  # A message does not end the attempts of a board whose own question was not answered: only an answer clears the notice.
  def test_a_board_without_an_answer_goes_on_asking_although_it_is_told_of_a_change
    with_listening_board do |task|
      answer('/grid', with: NO_ANSWER)
      find('.pi-board-refresh').click
      assert_selector '.pi-board-connection', text: I18n.t(:text_pi_board_unreachable)

      answer('/grid')
      task.reload.update!(status: IssueStatus.find(3))
      assert_status task, 3
      assert_no_selector '.pi-board-connection .flash'
    end
  end

  # The server closes the websocket of an ended session for good (PiBoardChannel#check_session). Its user may have signed
  # in again before that, or does so later.
  def test_a_board_listens_again_after_its_session_ended
    with_listening_board do |task|
      close_websockets
      assert subscribed?, 'the board listens again'

      end_login
      close_websockets
      assert_selector '.pi-board-connection', text: I18n.t(:text_pi_board_signed_out)
      assert_not subscribed?(wait: 1)

      within_window(open_new_window) { log_user('admin', 'admin') }
      find('.pi-board-refresh').click
      assert subscribed?, 'the board listens again after the login'
      task.reload.update!(status: IssueStatus.find(3))
      assert_status task, 3
    end
  end

  # As the server does it when it finds that their session has ended.
  def close_websockets
    execute_script('piBoardSocket.messages = []')
    PiBoardOpenBoards.instance_variable_get(:@boards).to_a.each { |board| board.connection.close(reason: 'unauthorized', reconnect: false) }
  end

  # What is sent while a card is dragged is taken over afterwards, so nobody loses what is in their hand.
  def test_a_change_that_is_sent_during_a_drag_shows_after_it
    with_listening_board do |task|
      drag = lambda do |type|
        execute_script("document.querySelector('.pi-card')" \
                       ".dispatchEvent(new DragEvent('#{type}', { bubbles: true, dataTransfer: new DataTransfer() }))")
      end
      drag.call('dragstart')
      assert_equal(0, checks_within(1) { task.reload.update!(status: IssueStatus.find(3)) })
      assert_status task, 2

      assert_equal(0, checks_within(1) { drag.call('dragend') })
      assert_status task, 3
    end
  end

  # The message that tells everybody of a change tells the board it was made on, too: with what follows from it, such as
  # the load of the cell. If none comes, the board asks.
  def test_a_board_learns_what_follows_from_its_own_change_from_the_message_about_it
    with_listening_board do |task, board|
      task.reload.update!(status: IssueStatus.find(3)) # only a board that is sent the changes waits for the next message
      assert_status task, 3
      hold_patience
      shown = -> { evaluate_script("PiBoard.grid.data().cards[#{task.id}].iteration") }
      assert_equal(0, checks_within(1) do
        drag(task, cell('Alpha', board.version(2)))
        assert wait_for { shown.call == board.version(2).name }
      end)
      assert_equal board.version(2), task.reload.fixed_version

      PiBoardLiveUpdates.stubs(:boards_changed)
      execute_script('window.piBoardPatience = null')
      assert_equal(0, checks_within(1) do
        drag(task, cell('Alpha', board.version(1)))
        assert wait_for { evaluate_script('Boolean(window.piBoardPatience)') }, 'the board waits for the message'
      end)
      assert_equal(1, checks do
        execute_script('window.piBoardPatience()')
        assert wait_for { shown.call == board.version(1).name }
      end)
    end
  end

  def test_a_board_that_is_told_of_changes_asks_only_now_and_then
    with_backlog_board do |board|
      with_board_settings(board, 'live_updates' => '1', 'refresh_interval' => '2') do
        board.task(iteration: 1, team: 'Alpha')
        watch_websockets
        open_board(board)
        assert subscribed?, 'the board listens'
        assert wait_for { checks_within(3).zero? }, 'it asks for what changed before it listened, and no more'

        assert_equal 0, checks_within(5)
        checks do |number|
          execute_script('window.PiBoard.listen(false)') # as when the websocket is gone
          assert wait_for { number.call > 2 }
        end
      end
    end
  end

  # Action Cable's client tries again by itself after a pause of 6 to 12 seconds.
  def test_a_board_whose_websocket_fails_polls_without_an_error_and_reconnects
    with_backlog_board do |board|
      with_board_settings(board, 'live_updates' => '1', 'refresh_interval' => '2') do
        task = board.task(iteration: 1, team: 'Alpha')
        watch_websockets(failures: 1)
        open_board(board)

        task.reload.update!(status: IssueStatus.find(2))

        assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}'] .pi-card__status", text: IssueStatus.find(2).name
        assert_operator evaluate_script('window.piBoardSocket.attempts'), :>=, 1, 'the first connection has failed'
        assert_no_selector '.pi-board-message', visible: true
        assert subscribed?, 'the board connects again'
        assert_operator evaluate_script('window.piBoardSocket.attempts'), :>=, 2
        assert_no_selector '.pi-board-message', visible: true
      end
    end
  end
end
