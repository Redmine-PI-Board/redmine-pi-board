# frozen_string_literal: true

require_relative '../support/pi_board_people_support'
require_relative '../support/pi_board_system_case'
require_relative '../support/pi_board_window_support'

# Every dependency line starts and ends at its cards, whatever moves them: in every level and both views, on a board
# much higher than the window. The browser gives cells far out of view a placeholder height and lays them out later,
# without a scroll or a change of the grid, so a small board would not show a line that was left behind.
class BoardLineEndsSystemTest < PiBoardSystemCase
  include PiBoardPeopleSupport
  include PiBoardWindowSupport

  CARDS_PER_CELL = 8

  teardown { default_window }

  def test_the_lines_meet_the_cards_of_the_teams_view = lines_follow_everything('teams', 'cards')
  def test_the_lines_meet_the_compact_cards_of_the_teams_view = lines_follow_everything('teams', 'compact')
  def test_the_lines_meet_the_cells_of_the_overview_of_the_teams_view = lines_follow_everything('teams', 'overview')
  def test_the_lines_meet_the_cards_of_the_people_view = lines_follow_everything('people', 'cards')
  def test_the_lines_meet_the_compact_cards_of_the_people_view = lines_follow_everything('people', 'compact')
  def test_the_lines_meet_the_cells_of_the_overview_of_the_people_view = lines_follow_everything('people', 'overview')

  private

  def lines_follow_everything(view, level)
    with_tall_board do |board, people, tasks|
      open_with_all_lines(board, view, level)
      assert_lines_meet_cards 'after opening the board'
      %w[cards compact overview].without(level).each do |other|
        choose_level other
        assert_lines_meet_cards "in the level #{other}"
        choose_level level
        assert_lines_meet_cards "back from the level #{other}"
      end
      [700, 100_000, 0].each do |top|
        execute_script("document.getElementById('pi-board').scrollTop = #{top}")
        assert_lines_meet_cards "after scrolling to #{top}"
      end
      collapse_and_expand '.pi-lane-arrow', 'a row'
      collapse_and_expand '.pi-col-toggle', 'an iteration'
      window_of(1500, 700)
      assert_lines_meet_cards 'in a larger window'
      default_window
      assert_lines_meet_cards 'back in the first window'
      change_the_board(board, people, tasks, view)
    end
  end

  def change_the_board(board, people, tasks, view)
    target = view == 'people' ? lane_cell(people.first, board.version(2)) : cell('Alpha', board.version(2))
    drag(tasks.first, "#{target} .pi-cell__cards")
    assert_selector "#{target} .pi-card[data-issue-id='#{tasks.first.id}']"
    assert_no_selector '.pi-card--saving'
    assert_lines_meet_cards 'after moving a card'

    # Someone else plans two more tasks at the top: the board polls and every row below moves down.
    added = Array.new(2) { board.task(iteration: 1, team: 'Alpha', assignee: people.first) }
    added.each { |task| assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}']", visible: :all }
    assert_lines_meet_cards 'after an update in the background'
  end

  # Six people of two teams, each with a cell of many cards; the dependencies join cards near and far.
  def with_tall_board
    with_backlog_board do |board|
      with_people(board, *(['Alpha'] * 3), *(['Beta'] * 3), extra: { 'refresh_interval' => '2' }) do |*people|
        tasks = people.each_with_index.flat_map do |person, index|
          team = index < 3 ? 'Alpha' : 'Beta'
          Array.new(CARDS_PER_CELL + 1) do |n|
            board.task(iteration: n < CARDS_PER_CELL ? 1 : 2, team: team, assignee: person, subject: "Task #{index}-#{n}")
          end
        end
        [[0, 17], [3, 26], [12, 53], [20, 35], [30, 44], [47, 8], [38, 39]].each do |from, to|
          IssueRelation.create!(issue_from: tasks[from], issue_to: tasks[to], relation_type: 'precedes')
        end
        yield board, people, tasks
      end
    end
  end

  # The choices of the toolbar are set before the page opens, as after a visit before.
  def open_with_all_lines(board, view, level)
    open_board(board, lanes: view)
    { piBoardLinesMode: 'all', piBoardCellLimit: 'all',
      piBoardCompactCards: { 'cards' => '0', 'compact' => '1', 'overview' => '2' }[level] }.each do |key, value|
      execute_script('window.localStorage.setItem(arguments[0], arguments[1])', "#{key}:#{board.project.id}", value)
    end
    visit page.current_url
    assert_selector '.pi-lines-layer path', visible: :all, minimum: 1
  end

  def choose_level(level)
    find('#pi-board-level').select({ 'cards' => 'Cards', 'compact' => 'Compact', 'overview' => 'Overview' }[level])
  end

  def collapse_and_expand(button, what)
    first(button).click
    assert_lines_meet_cards "after collapsing #{what}"
    first(button).click
    assert_lines_meet_cards "after expanding #{what}"
  end

  # Each dependency whose two cards are drawn has a line from the dependent card to its predecessor; in the overview
  # one line joins the two cells. Compares with where the cards are once nothing moves any more.
  def assert_lines_meet_cards(situation)
    result = evaluate_async_script(<<~JS)
      const done = arguments[0];
      const layer = document.querySelector('.pi-lines-layer');
      const drawn = () => [...layer.querySelectorAll('path')].map((path) => path.getAttribute('d'));
      const card = (id) => document.querySelector(`#pi-board .pi-card[data-issue-id="${id}"]`);
      const expected = () => {
        const canvas = document.querySelector('.pi-board-canvas').getBoundingClientRect();
        const overview = document.getElementById('pi-board').classList.contains('pi-board--overview');
        const place = (node) => {
          const box = node.getBoundingClientRect();
          const list = overview ? box : node.closest('.pi-cell__cards').getBoundingClientRect();
          // A card the browser has not laid out lies beyond its cell: the line ends at the edge of the cell.
          const middle = (Math.max(box.top, list.top) + Math.min(box.bottom, list.bottom)) / 2;
          const y = box.bottom <= list.top ? list.top : (box.top >= list.bottom ? list.bottom : middle);
          return { left: box.left - canvas.left, right: box.right - canvas.left, y: y - canvas.top };
        };
        const ends = new Map();
        window.PiBoard.grid.data().dependency_pairs.forEach(([from, to]) => {
          let nodes = [card(to), card(from)];
          if (nodes.some((node) => !node || node.offsetParent === null)) { return; }
          if (overview) { nodes = nodes.map((node) => node.closest('.pi-cell')); }
          if (nodes[0] === nodes[1]) { return; }
          const places = nodes.map(place);
          ends.set(JSON.stringify(places), places);
        });
        return [...ends.values()];
      };
      const meets = (place, x, y) => Math.abs(y - place.y) <= 2 && Math.min(Math.abs(x - place.left), Math.abs(x - place.right)) <= 2;
      let last = null;
      let still = 0;
      const settle = () => {
        const wanted = expected();
        const lines = drawn();
        const state = JSON.stringify([wanted, lines]);
        still = state === last ? still + 1 : 0;
        last = state;
        if (still < 15) { requestAnimationFrame(settle); return; }
        const ends = lines.map((d) => d.match(/-?[\\d.]+/g).map(Number));
        const missed = wanted.filter(([start, end]) => !ends.some((n) => meets(start, n[0], n[1]) && meets(end, n.at(-2), n.at(-1))));
        done({ wanted: wanted.length, drawn: lines.length, missed: missed.length });
      };
      settle();
    JS
    assert_equal result['wanted'], result['drawn'], "one line per dependency #{situation}"
    assert_equal 0, result['missed'], "#{result['missed']} of #{result['wanted']} lines miss their cards #{situation}"
  end
end
