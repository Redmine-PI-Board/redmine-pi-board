// Load test of planning together with k6 (https://grafana.com/docs/k6/): PEOPLE people have the board open and all
// change the plan, as when a train breaks its PI-Features down. Each of them opens a PI-Feature that others break down
// as well, adds tasks, gives every one a person and right after it an iteration, and then moves some cards. Measured
// are the times the board promises, and that no change is refused or lost:
//   pi_shown      from adding a task until the board of another person shows it
//   pi_drop       in a real browser: from dropping a card until the page shows it in its new cell
//   pi_added      in a real browser: from Enter until the page shows the new task
//   pi_conflicts  changes refused because of someone else's. Nobody changes the tasks of others here, so there are none.
//   pi_lost       values a person chose that the breakdown or the board does not show at the end
//   pi_finished   the people who compared this at the end, and the browser
// Run it with test/load/run.sh planning, which seeds the board first; see CONTRIBUTING.md.
//
// Environment, besides that of client.js: PEOPLE (default 25), PACE (seconds between two changes of a person, default
// 10), REFRESH (seconds between two checks of a board, default 2 as the board's default), MINUTES (default 5).
import { browser } from 'k6/browser';
import exec from 'k6/execution';
import { sleep } from 'k6';
import { Counter, Trend } from 'k6/metrics';
import { LIVE, RARELY, SIZE, SPREAD, TREND_STATS, addTask, breakdown, cells, change, contains, drop, features, finished, hear, inPage, listen, login,
         moveCard, openBoard, openBreakdown, pause, pick, place, refresh, summary } from './client.js';

const PEOPLE = Number(__ENV.PEOPLE || 25);
const PACE = Number(__ENV.PACE || 10) * 1000;
const REFRESH = LIVE ? RARELY : Number(__ENV.REFRESH || 2) * 1000;
const DURATION = Number(__ENV.MINUTES || 5) * 60;
const TOGETHER = 3; // people who break down the same PI-Feature
const TASKS = 3; // that each of them adds to it
const MOVES = 2; // of cards, before the next PI-Feature
const QUICK = 700; // ms between the person and the iteration of a task: before the board shows the first of them
const ADDED = /^Added at (\d+) by (\d+)$/; // the name of a task says when it was added and by whom

const shown = new Trend('pi_shown', true);
const dropped = new Trend('pi_drop', true);
const added = new Trend('pi_added', true);
const changes = new Counter('pi_changes');
const lost = new Counter('pi_lost');

export const options = {
  scenarios: {
    planners: { executor: 'per-vu-iterations', vus: PEOPLE, iterations: 1, maxDuration: `${DURATION + 120}s`, exec: 'planner' },
    browser: { executor: 'per-vu-iterations', vus: 1, iterations: 1, startTime: '20s', maxDuration: `${DURATION + 60}s`, exec: 'inBrowser',
               options: { browser: { type: 'chromium' } } },
  },
  thresholds: {
    // Without live updates the interval decides when a change is shown, not the server.
    ...(LIVE || REFRESH <= 2000 ? { pi_shown: ['p(75)<2000'] } : {}),
    pi_drop: ['p(75)<200'],
    pi_added: ['p(75)<200'],
    'http_req_duration{name:add}': ['p(75)<1000'],
    'http_req_duration{name:choose}': ['p(75)<1000'],
    'http_req_duration{name:move}': ['p(75)<1000'],
    pi_refresh_changed: ['p(75)<1000'],
    pi_conflicts: ['count==0'],
    pi_lost: ['count==0'],
    pi_finished: [`count==${PEOPLE + 1}`],
    pi_errors: ['rate<0.01'],
  },
  summaryTrendStats: TREND_STATS,
};

// A person at their board, whose changes and checks take turns.
export function planner() {
  const number = exec.scenario.iterationInTest + 1;
  sleep(Math.random() * 10); // people do not sit down in the same second
  login(number);
  let board = openBoard();
  while (!board) { sleep(10); board = openBoard(); }
  const lanes = [...new Set(cells(board).map((cell) => cell.assignee).filter(Boolean))];
  // chosen: what this person chose last, { task => values }, and breakdowns: of which PI-Feature, { task => number }.
  // versions: of the tasks added here, until the board shows them. known: the tasks this board has shown.
  const me = { board, number, id: lanes[(number - 1) % lanes.length], chosen: {}, breakdowns: {}, versions: {},
               known: new Set(Object.keys(board.data.cards)) };
  const until = Date.now() + DURATION * 1000;
  const work = plan(me);
  let next = 0;
  let checkAt = Date.now() + REFRESH;
  let inAudience = false;
  const PATIENCE = 2000; // ms a board waits for the message with its own change before it asks
  let workAt = Date.now() + Math.random() * PACE;
  const soon = () => { checkAt = Math.min(checkAt, Math.max(Date.now() + Math.random() * SPREAD, next)); };
  const told = (message) => {
    inAudience = Boolean(message.answer);
    const heard = hear(board, message);
    if (heard === undefined) { return; }
    if (!heard) { soon(); return; }
    look(me);
    checkAt = Date.now() + REFRESH;
  };
  const turn = () => {
    if (Date.now() >= checkAt) {
      const asked = Date.now();
      if (refresh(board)) { look(me); }
      next = Date.now() + pause(Date.now() - asked);
      checkAt = Date.now() + REFRESH;
    }
    if (Date.now() >= workAt) {
      workAt = Date.now() + work.next().value;
      if (inAudience && !contains(board)) { checkAt = Math.min(checkAt, Date.now() + PATIENCE); } else { soon(); }
    }
  };
  while (Date.now() < until) {
    if (LIVE) {
      listen(board, (socket) => socket.setInterval(() => { if (Date.now() < until) { turn(); } else { socket.close(); } }, 50), told);
    } else { turn(); }
    sleep(0.05);
  }
  sleep(15); // until the last change of the others is on the board
  compare(me);
}

// What a person does, one change after the other; each yields the milliseconds until the next.
function* plan(me) {
  const wait = () => PACE * (0.6 + Math.random() * 0.8);
  for (let round = 0; ; round += 1) {
    const open = features(me.board).filter((feature) => feature.subject.startsWith('To break down'));
    const { id: feature } = open[(Math.floor((me.number - 1) / TOGETHER) + round * Math.ceil(PEOPLE / TOGETHER)) % open.length];
    const tasks = [];
    for (let i = 0; i < TASKS; i += 1) { tasks.push(add(me, feature)); yield wait(); }
    for (const id of tasks.filter(Boolean)) {
      choose(me, id, { assignee_id: me.id });
      yield QUICK;
      choose(me, id, { iteration_id: pick(me.board.data.columns.filter((column) => !column.locked)).id });
      yield wait();
    }
    for (let i = 0; i < MOVES; i += 1) { move(me); yield wait(); }
  }
}

function add(me, feature) {
  const { urls } = me.board.data;
  const answer = change(me.board, 'POST', urls.tasks.replace(urls.id, feature), { subject: `Added at ${Date.now()} by ${me.number}`, days: '1' }, 'add');
  if (!answer) { return null; }
  changes.add(1);
  me.breakdowns[answer.id] = feature;
  me.versions[answer.id] = answer.lock_version;
  me.chosen[answer.id] = {};
  return answer.id;
}

function choose(me, id, values) {
  Object.assign(me.chosen[id], values);
  const { version } = breakdown(me.board, me.breakdowns[id])[id] || { version: me.versions[id] };
  if (place(me.board, id, values, version, 'choose')) { changes.add(1); }
}

// Every card belongs to one of the people or to the browser, so that nobody moves it at the same time.
function move(me) {
  const moved = moveCard(me.board, (card) => card.id % (PEOPLE + 1) === me.number && !ADDED.test(card.subject));
  if (moved) { changes.add(1); me.chosen[moved.id] = moved; }
}

// Which tasks of others the board shows for the first time.
function look(me) {
  const { cards } = me.board.data;
  Object.keys(cards).filter((id) => !me.known.has(id)).forEach((id) => {
    me.known.add(id);
    const [, at, by] = cards[id].subject.match(ADDED) || [];
    if (at && Number(by) !== me.number) { shown.add(Date.now() - Number(at)); }
  });
}

// At the end the breakdowns and the board show what this person chose last. The board is asked several times, as each
// Redmine process answers from a state of its own.
function compare(me) {
  const wrong = new Set();
  const expect = (where, id, found) => ['iteration_id', 'assignee_id'].filter((field) => me.chosen[id][field] !== undefined)
    .filter((field) => String(found?.[field]) !== String(me.chosen[id][field])).forEach((field) => wrong.add(`${field} of ${id} ${where}`));
  for (let i = 0; i < 8; i += 1) {
    refresh(me.board);
    Object.entries(me.breakdowns).forEach(([id, feature]) => expect('in the breakdown', id, breakdown(me.board, feature)[id]));
    const places = {};
    cells(me.board).forEach((cell) => cell.cards.forEach((id) => { places[id] = { iteration_id: cell.iteration, assignee_id: cell.assignee }; }));
    Object.keys(me.chosen).filter((id) => me.chosen[id].iteration_id).forEach((id) => expect('on the board', id, places[id]));
  }
  lost.add(wrong.size);
  finished.add(1);
  if (wrong.size && __ENV.DEBUG) { console.log(`${me.number} misses ${[...wrong].join(', ')}`); }
}

export async function inBrowser() {
  await inPage(browser, async (page) => {
    for (let i = 0; i < 6; i += 1) {
      dropped.add(await drop(page, PEOPLE + 1));
      await page.waitForTimeout(3000);
    }
    await openBreakdown(page);
    for (let i = 0; i < 6; i += 1) {
      added.add(await addTask(page, `Added in the browser ${i + 1}`));
      await page.waitForTimeout(3000);
    }
  });
}

export function handleSummary(data) {
  return summary(data, `${PEOPLE} people planning together on the board ${SIZE}${LIVE ? ' with live updates' : `, a check every ${REFRESH / 1000} s`}`,
    `planning-${SIZE}${LIVE ? '-live' : ''}`, [
      ['Shown on the boards of the others', 'pi_shown'],
      ['Reaction to a drop (browser)', 'pi_drop'],
      ['Reaction to a new task (browser)', 'pi_added'],
      ['Save a new task', 'http_req_duration{name:add}'],
      ['Save a person or an iteration', 'http_req_duration{name:choose}'],
      ['Save a move', 'http_req_duration{name:move}'],
      ['Refresh with changes', 'pi_refresh_changed'],
    ], { changes: 'pi_changes', 'values lost': 'pi_lost', 'updates without asking': 'pi_sent' });
}
