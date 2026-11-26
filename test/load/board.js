// PB-1003: load test of the program board with k6 (https://grafana.com/docs/k6/).
// 10 people edit and 25 view one board at the same time (the customer's numbers of
// 16.11.2026), and one real browser measures what a user sees. Run it with
// test/load/run.sh, which seeds the boards first; see CONTRIBUTING.md.
//
// Environment: BASE_URL, PROJECT (identifier), PI, SIZE (760|2250, picks the limits),
// LOAD_PASSWORD (of the seeded users), BASIC_AUTH ("user:password" of a reverse proxy,
// optional), LIVE=1 when live updates are on, DURATION (default 10m),
// REFRESH (seconds between a viewer's checks, default 30 as the board's default), WAIT
// ("min-max" in ms: how long a board waits after a live message before it refreshes,
// default 50-500 as pi_board_live.js), DEBUG=1 to log every failed request.
import http from 'k6/http';
import ws from 'k6/ws';
import encoding from 'k6/encoding';
import { browser } from 'k6/browser';
import { parseHTML } from 'k6/html';
import { check, fail, sleep } from 'k6';
import { Counter, Rate, Trend } from 'k6/metrics';

const BASE = __ENV.BASE_URL || 'https://pi-test.dvpdev.me';
const PROJECT = __ENV.PROJECT || 'pi-board-load-760';
const PI = __ENV.PI || '2027-PI1';
const SIZE = __ENV.SIZE || '760';
const PASSWORD = __ENV.LOAD_PASSWORD || fail('LOAD_PASSWORD is missing');
const LIVE = __ENV.LIVE === '1';
const DURATION = __ENV.DURATION || '10m';
const REFRESH = Number(__ENV.REFRESH || 30);
const [WAIT_MIN, WAIT_MAX] = (__ENV.WAIT || '50-500').split('-').map(Number);
const BASIC = __ENV.BASIC_AUTH ? `Basic ${encoding.b64encode(__ENV.BASIC_AUTH)}` : null;
const BOARD = `${BASE}/projects/${PROJECT}/program_board?pi=${encodeURIComponent(PI)}`;

// The limits confirmed on 20.11.2026, at the 75th percentile like the Core Web Vitals
// (web.dev): opening the board 2.5 s (760 cards) or 4 s (2,250), the reaction to a
// drop 200 ms (INP), a saved move 1 s (Nielsen's flow limit), a refresh with
// changes within 1 s after the check, with websockets a change on the other boards
// within 2 s, fewer than 1 % failed requests.
const OPEN_LIMIT = SIZE === '2250' ? 4000 : 2500;

const errors = new Rate('pi_errors');
const conflicts = new Counter('pi_conflicts');
const liveDelay = new Trend('pi_live_delay', true);
// With live updates: from a move until another board shows it (message, wait, refresh).
const liveShown = new Trend('pi_live_shown', true);
// A check that brought changes: the board then replaces its grid.
const refreshChanged = new Trend('pi_refresh_changed', true);

export const options = {
  noCookiesReset: true, // each virtual user stays logged in across its iterations, as a browser does
  scenarios: {
    // People join over the first minute, as at the start of a planning session.
    viewers: { executor: 'ramping-vus', stages: [{ duration: '1m', target: 25 }, { duration: DURATION, target: 25 }],
               exec: 'viewer' },
    editors: { executor: 'ramping-vus', stages: [{ duration: '1m', target: 10 }, { duration: DURATION, target: 10 }],
               exec: 'editor' },
    browser: {
      executor: 'per-vu-iterations', vus: 1, iterations: 3, maxDuration: DURATION, exec: 'inBrowser',
      startTime: '30s', options: { browser: { type: 'chromium' } },
    },
    ...(LIVE ? { listener: { executor: 'per-vu-iterations', vus: 1, iterations: 10, maxDuration: DURATION,
                             exec: 'listener', startTime: '15s' } } : {}),
  },
  thresholds: {
    'http_req_duration{name:board}': [`p(75)<${OPEN_LIMIT}`],
    'http_req_duration{name:move}': ['p(75)<1000'],
    pi_refresh_changed: ['p(75)<1000'],
    browser_web_vital_lcp: [`p(75)<${OPEN_LIMIT}`],
    browser_web_vital_inp: ['p(75)<200'],
    pi_errors: ['rate<0.01'],
    ...(LIVE ? { pi_live_shown: ['p(75)<2000'] } : {}),
  },
  summaryTrendStats: ['avg', 'min', 'med', 'p(75)', 'p(95)', 'max'],
};

function headers(extra = {}) {
  return Object.assign(BASIC ? { Authorization: BASIC } : {}, extra);
}

function ok(res, expected = [200]) {
  const good = expected.includes(res.status);
  errors.add(!good);
  if (!good && __ENV.DEBUG) { console.log(`${res.request.method} ${res.url} -> ${res.status} ${String(res.body).slice(0, 200)}`); }
  return good;
}

// The seeded users: viewers take pi-load-01..25, editors pi-load-01..10.
function login(number) {
  const user = `pi-load-${String(number).padStart(2, '0')}`;
  const page = http.get(`${BASE}/login`, { headers: headers(), tags: { name: 'login_form' } });
  const token = parseHTML(page.body).find('input[name=authenticity_token]').attr('value');
  const res = http.post(`${BASE}/login`, { username: user, password: PASSWORD, authenticity_token: token },
                        { headers: headers(), redirects: 0, tags: { name: 'login' } });
  if (!ok(res, [302])) { fail(`login of ${user} failed: ${res.status}`); }
  return user;
}

// The board page with what a user's browser reads from it.
function openBoard() {
  const res = http.get(BOARD, { headers: headers(), tags: { name: 'board' } });
  check(res, { 'board opened': (r) => r.status === 200 && r.body.includes('id="pi-board"') });
  ok(res);
  return readPage(res.body);
}

// The board as k6 needs it: the cells with the cards an editor may move, from the
// board's data (PB-908), which the page carries and a refresh answers with.
function readBoard(data, page) {
  const cells = data.rows.filter((row) => row.cells).flatMap((row) => row.cells).map((cell) => ({
    team: cell.team_id || '', iteration: cell.iteration_id, assignee: cell.assignee_id,
    cards: data.urls.move ? cell.cards.map((id) => data.cards[id]).filter(Boolean)
      .map((card) => ({ id: String(card.id), lock: card.lock_version, url: data.urls.move.replace(data.urls.id, card.id) })) : [],
  }));
  return { csrf: page ? page.csrf : null, gridUrl: page ? page.gridUrl : null, projectId: page ? page.projectId : null,
           version: data.version, data, cells };
}

// The board's data with the parts that changed since (PB-909), as the board merges them.
function merge(data, answer) {
  const { delta } = answer;
  const cards = Object.assign({}, data.cards);
  Object.entries(delta.cards || {}).forEach(([id, card]) => { if (card) { cards[id] = card; } else { delete cards[id]; } });
  const rows = data.rows.map((row) => Object.assign({}, row));
  const byKey = {};
  rows.forEach((row) => { byKey[row.key] = row; });
  [['cells', 'cells'], ['loads', 'loads']].forEach(([part, field]) => (delta[part] || []).forEach(([key, col, value]) => {
    if (!byKey[key]) { return; }
    byKey[key][field] = byKey[key][field].slice();
    byKey[key][field][col] = value;
  }));
  return Object.assign({}, data, { version: answer.version, cards, rows });
}

// A page that failed (an error page, a timeout) gives a board without grid URL,
// which the virtual user opens again later.
function readPage(html) {
  const doc = parseHTML(html || '');
  const page = { csrf: doc.find('meta[name=csrf-token]').attr('content'), gridUrl: doc.find('#pi-board').attr('data-grid-url'),
                 projectId: doc.find('#pi-board-live').attr('data-project-id') };
  try {
    return readBoard(JSON.parse(doc.find('script#pi-board-data').text()), page);
  } catch {
    return { csrf: page.csrf, gridUrl: null, projectId: null, version: null, data: null, cells: [] };
  }
}

// The board each virtual user has open: opened in its first iteration, kept for the others.
let board = null;

// A viewer opens the board once and then checks for changes like the board does:
// every REFRESH seconds, and with live updates also after each websocket message.
export function viewer() {
  if (!board) { login(__VU % 25 + 1); }
  if (!board || !board.gridUrl) { if (board) { sleep(10); } board = openBoard(); return; } // reload one that failed
  if (LIVE) {
    listen(board, (socket) => {
      socket.setInterval(() => refresh(board), REFRESH * 1000 * (0.8 + Math.random() * 0.4));
      socket.setTimeout(() => socket.close(), 60000);
    }, () => refresh(board));
    return;
  }
  sleep(REFRESH * (0.8 + Math.random() * 0.4));
  refresh(board);
}

// The board's subscription to its project (pi_board_live.js): onChange runs after the
// board's random wait, once for messages that arrive within that wait; onMessage at once.
function listen(board, onOpen, onChange, onMessage = () => {}) {
  const cookies = http.cookieJar().cookiesForURL(BASE);
  const cookie = Object.keys(cookies).map((name) => `${name}=${cookies[name][0]}`).join('; ');
  const url = `${BASE.replace(/^http/, 'ws')}/pi_board/cable`;
  let waiting = false;
  ws.connect(url, { headers: headers({ Cookie: cookie, Origin: BASE }) }, (socket) => {
    socket.on('open', () => {
      socket.send(JSON.stringify({ command: 'subscribe',
                                   identifier: JSON.stringify({ channel: 'PiBoardChannel', project_id: board.projectId }) }));
    });
    socket.on('message', (data) => {
      const message = JSON.parse(data);
      if (message.type === 'confirm_subscription') { onOpen(socket); return; }
      if (message.type || !message.message || !message.message.changed) { return; }
      onMessage();
      if (waiting) { return; }
      waiting = true;
      socket.setTimeout(() => { waiting = false; onChange(socket); }, WAIT_MIN + Math.random() * (WAIT_MAX - WAIT_MIN));
    });
  });
}

function refresh(board) {
  const url = `${BASE}${board.gridUrl}&version=${encodeURIComponent(board.version || '')}`;
  const res = http.get(url, { headers: headers({ 'X-Requested-With': 'XMLHttpRequest' }),
                              tags: { name: 'refresh' } });
  if (!ok(res, [200, 204])) { return; }
  if (res.status === 200) {
    const answer = res.json();
    const data = readBoard(answer.delta ? merge(board.data, answer) : answer, null);
    board.version = data.version;
    board.data = data.data;
    board.cells = data.cells;
    refreshChanged.add(res.timings.duration);
  }
}

// An editor moves one of the cards in their own lane to another iteration every
// 20 to 60 seconds, then refreshes as the board does after a move.
export function editor() {
  if (!board) { login(__VU % 10 + 1); }
  if (!board || !board.gridUrl) { if (board) { sleep(10); } board = openBoard(); return; }
  sleep(20 + Math.random() * 40);
  move(board);
  refresh(board);
}

// Each editor works in a lane of its own (the lanes with cards, one per editor), so two
// editors rarely move the same card; when they do, the conflict is counted apart.
function move(board) {
  const lanes = [...new Set(board.cells.filter((cell) => cell.cards.length > 0).map((cell) => `${cell.team}|${cell.assignee}`))].sort();
  const mine = lanes[(__VU - 1) % Math.max(lanes.length, 1)];
  const own = board.cells.filter((cell) => cell.cards.length > 0 && `${cell.team}|${cell.assignee}` === mine);
  if (own.length === 0) { return; }
  const from = own[Math.floor(Math.random() * own.length)];
  const targets = board.cells.filter((cell) => cell.team === from.team && cell.assignee === from.assignee &&
                                               cell.iteration !== from.iteration);
  if (targets.length === 0) { return; }
  const to = targets[Math.floor(Math.random() * targets.length)];
  const card = from.cards[Math.floor(Math.random() * from.cards.length)];
  const body = { pi: PI, team_id: to.team, iteration_id: to.iteration, lock_version: card.lock };
  if (to.assignee !== undefined) { body.assignee_id = to.assignee; }
  const res = http.patch(`${BASE}${card.url}`, body, {
    headers: headers({ Accept: 'application/json', 'X-CSRF-Token': board.csrf, 'X-Requested-With': 'XMLHttpRequest' }),
    tags: { name: 'move' },
  });
  if (res.status === 409) { conflicts.add(1); return; }
  ok(res);
}

// With live updates: how long after a move the websocket tells another board about it
// (pi_live_delay), and until that board shows the move (pi_live_shown).
export function listener() {
  if (!board) { login(11); }
  if (!board || !board.gridUrl) { board = openBoard(); }
  let movedAt = null;
  let heard = false;
  listen(board, (socket) => {
    socket.setTimeout(() => { movedAt = Date.now(); move(board); }, 1000);
    socket.setTimeout(() => socket.close(), 15000);
  }, (socket) => {
    if (!movedAt) { return; }
    refresh(board);
    liveShown.add(Date.now() - movedAt);
    movedAt = null;
    socket.close();
  }, () => {
    if (movedAt && !heard) { heard = true; liveDelay.add(Date.now() - movedAt); }
  });
  sleep(5);
}

// One real browser: what a user sees when opening the board (LCP), and how fast
// the board reacts to dropping a card (INP).
export async function inBrowser() {
  const context = await browser.newContext(__ENV.BASIC_AUTH ? {
    httpCredentials: { username: __ENV.BASIC_AUTH.split(':')[0], password: __ENV.BASIC_AUTH.split(':').slice(1).join(':') },
  } : {});
  const page = await context.newPage();
  try {
    await page.goto(`${BASE}/login`);
    await page.locator('#username').fill('pi-load-01');
    await page.locator('#password').fill(PASSWORD);
    await Promise.all([page.waitForNavigation(), page.locator('#login-submit').click()]);
    await page.goto(BOARD, { waitUntil: 'load' });
    await page.locator('.pi-card').first().waitFor();
    await page.dragAndDrop('.pi-cell .pi-card[data-move-url]', '.pi-cell[data-iteration-id]:last-of-type');
    await page.waitForTimeout(3000);
  } finally {
    await page.close();
    await context.close();
  }
}

export function handleSummary(data) {
  const file = `test/load/results/${SIZE}${LIVE ? '-live' : ''}-${new Date().toISOString().slice(0, 16).replace(/[:T]/g, '')}.json`;
  return { [file]: JSON.stringify(data, null, 2), stdout: textSummary(data) };
}

function textSummary(data) {
  const pick = (name, stat) => (data.metrics[name] && data.metrics[name].values[stat]);
  const ms = (value) => (value === undefined ? '–' : `${Math.round(value)} ms`);
  const rows = [
    ['Open the board (server)', 'http_req_duration{name:board}'],
    ['Open the board (browser LCP)', 'browser_web_vital_lcp'],
    ['Reaction to a drop (INP)', 'browser_web_vital_inp'],
    ['Save a move', 'http_req_duration{name:move}'],
    ['Refresh with changes', 'pi_refresh_changed'],
    ['Refresh without changes', 'http_req_duration{name:refresh}'],
    ['Live message on another board', 'pi_live_delay'],
    ['Live update shown there', 'pi_live_shown'],
  ];
  const lines = rows.filter(([, name]) => data.metrics[name])
    .map(([label, name]) => `${label.padEnd(32)} p75 ${ms(pick(name, 'p(75)')).padStart(8)}   p95 ${ms(pick(name, 'p(95)')).padStart(8)}`);
  const failed = Object.entries(data.metrics).filter(([, m]) => m.thresholds &&
    Object.values(m.thresholds).some((t) => !t.ok)).map(([name]) => name);
  return `\nPB-1003 board ${SIZE}${LIVE ? ' with live updates' : ''}\n${lines.join('\n')}\n` +
    `Failed requests ${(pick('pi_errors', 'rate') * 100 || 0).toFixed(2)} %, conflicts ${pick('pi_conflicts', 'count') || 0}\n` +
    (failed.length ? `LIMITS MISSED: ${failed.join(', ')}\n` : 'All limits met.\n');
}
