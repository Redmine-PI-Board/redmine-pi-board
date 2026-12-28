// What the load tests share (board.js, planning.js): the environment, a user's session, the board as the user's
// browser keeps it, with the same requests as the board's scripts, and a page of a real browser.
// See CONTRIBUTING.md, "Load test".
//
// Environment: BASE_URL, PROJECT (identifier), SIZE (760|2250), LOAD_PASSWORD (of the seeded users), BASIC_AUTH
// ("user:password" of a reverse proxy, optional), LIVE=1 when live updates are on, DEBUG=1 to log every failed request.
/* global document, performance, requestAnimationFrame, setTimeout, DataTransfer, DragEvent -- in the functions that run in the page */
import http from 'k6/http';
import ws from 'k6/ws';
import encoding from 'k6/encoding';
import { parseHTML } from 'k6/html';
import { check, fail } from 'k6';
import { Counter, Rate, Trend } from 'k6/metrics';

const PI = '2027-PI2'; // the PI of the seeded boards that is being planned (pi_board_load_test_seed.rb)
const BASE = __ENV.BASE_URL || fail('BASE_URL is missing');
const PASSWORD = __ENV.LOAD_PASSWORD || fail('LOAD_PASSWORD is missing');
const BASIC = __ENV.BASIC_AUTH ? `Basic ${encoding.b64encode(__ENV.BASIC_AUTH)}` : null;
const BOARD = `${BASE}/projects/${__ENV.PROJECT || 'pi-board-load-760'}/program_board?pi=${PI}`;
export const SIZE = __ENV.SIZE || '760';
export const LIVE = __ENV.LIVE === '1';

// When a board asks again (pi_board_refresh.js), in ms: after a random wait of up to SPREAD, and not before the pause that
// follows from how long its last answer took. With live updates it asks by itself only every RARELY.
export const pause = (took) => Math.min(3 * took, 2000);
export const SPREAD = 250;
export const RARELY = 15000;

const errors = new Rate('pi_errors');
const conflicts = new Counter('pi_conflicts');
// Everyone who came to the end of their part. Its limit is their number: k6 goes on without somebody whose script
// failed, and nobody would notice what was not measured.
export const finished = new Counter('pi_finished');
// A check that brought changes.
const refreshChanged = new Trend('pi_refresh_changed', true);
// Changes that came over the websocket, without a check.
const sent = new Counter('pi_sent');

// What the summary needs of every trend.
export const TREND_STATS = ['avg', 'min', 'med', 'p(75)', 'p(95)', 'max', 'count'];

function headers(extra = {}) {
  return Object.assign(BASIC ? { Authorization: BASIC } : {}, extra);
}

function ok(res, expected = [200]) {
  const good = expected.includes(res.status);
  errors.add(!good);
  if (!good && __ENV.DEBUG) { console.log(`${res.request.method} ${res.url} -> ${res.status} ${String(res.body).slice(0, 200)}`); }
  return good;
}

// The seeded users pi-load-01..25.
export function login(number) {
  const user = `pi-load-${String(number).padStart(2, '0')}`;
  const page = http.get(`${BASE}/login`, { headers: headers(), tags: { name: 'login_form' } });
  const token = parseHTML(page.body).find('input[name=authenticity_token]').attr('value');
  const res = http.post(`${BASE}/login`, { username: user, password: PASSWORD, authenticity_token: token },
                        { headers: headers(), redirects: 0, tags: { name: 'login' } });
  if (!ok(res, [302])) { fail(`login of ${user} failed: ${res.status}`); }
}

// The board page with what a user's browser reads from it: { csrf, projectId, gridUrl }, the parts of the board with
// their stamps (PiBoardParts), and the data they make up (PiBoardData). Null for a page that failed (an error page, a
// timeout), which the user opens again later.
export function openBoard() {
  const res = http.get(BOARD, { headers: headers(), tags: { name: 'board' } });
  const opened = check(res, { 'board opened': (r) => r.status === 200 && r.body.includes('id="pi-board"') });
  if (!ok(res) || !opened) { return null; }
  const doc = parseHTML(res.body);
  const board = { csrf: doc.find('meta[name=csrf-token]').attr('content'), projectId: doc.find('#pi-board-live').attr('data-project-id'),
                  gridUrl: doc.find('#pi-board').attr('data-grid-url'), seen: '', saved: 0, messages: [], stamps: {}, parts: {}, data: null };
  take(board, JSON.parse(doc.find('script#pi-board-data').text()));
  return board;
}

// Puts the parts of an answer into the board, as pi_board_grid.js does; true if there was something.
function take(board, { seen, stamps, parts }) {
  board.seen = seen;
  if (!Object.keys(stamps).length) { return false; }
  Object.assign(board.stamps, stamps);
  Object.assign(board.parts, parts);
  Object.keys(stamps).filter((name) => stamps[name] === null).forEach((name) => { delete board.stamps[name]; delete board.parts[name]; });
  const { frame, backlog } = board.parts;
  const kind = (start) => {
    const found = {};
    Object.keys(board.parts).filter((name) => name.startsWith(start)).forEach((name) => { found[board.parts[name].id] = board.parts[name]; });
    return found;
  };
  const rows = frame.rows.map((key) => board.parts[`row-${key}`]);
  board.data = Object.assign({}, frame, { cards: kind('card-'), features: kind('feature-'), rows, backlog });
  return true;
}

// Asks for what the board does not show yet; true if there was something.
export function refresh(board) {
  const res = http.post(`${BASE}${board.gridUrl}&seen=${board.seen}`, JSON.stringify(board.stamps), {
    headers: headers({ 'Content-Type': 'text/plain', 'X-CSRF-Token': board.csrf, 'X-Requested-With': 'XMLHttpRequest' }), tags: { name: 'refresh' },
  });
  if (!ok(res, [200, 204]) || res.status === 204 || !take(board, res.json())) { return false; }
  refreshChanged.add(res.timings.duration);
  return true;
}

// What the server had seen of the plan, and which of two is newer (pi_board_refresh.js).
const seenOf = (seen) => seen.split('-').map(Number);
function later(seen, than) {
  const before = seenOf(than);
  return seenOf(seen).map((number, i) => number - before[i]).find((difference) => difference) > 0;
}

// Whether the last change of this person is on the board; saved: how far the change log was with it.
export const contains = ({ seen, saved }) => seenOf(seen)[0] >= saved;

// Takes over what the websocket messages bring, as pi_board_refresh.js does; false if the board has to ask, undefined while the
// message with its own last change is still to come.
export function hear(board, message) {
  board.messages.push(message);
  const news = { seen: board.seen, stamps: {}, parts: {} };
  const answers = board.messages.map(({ answer }) => answer && JSON.parse(answer));
  answers.filter((answer) => answer && later(answer.seen, news.seen)).forEach((answer) => {
    Object.assign(news.stamps, answer.stamps);
    Object.assign(news.parts, answer.parts);
    Object.assign(news, { seen: answer.seen, version: answer.version });
  });
  const complete = answers.every(Boolean);
  if (complete && !contains({ seen: news.seen, saved: board.saved })) { return undefined; }
  board.messages = [];
  const version = Object.values(Object.assign({}, board.stamps, news.stamps)).reduce((sum, stamp) => sum + (Number.parseInt(stamp, 36) || 0), 0);
  if (!complete || (news.version !== undefined && news.version !== version)) { return false; }
  if (take(board, news)) { sent.add(1); }
  return true;
}

// The cells of the board as { iteration, team, assignee, cards: [id] }, and the PI-Features of its PI backlog.
export const cells = ({ data }) => data.rows.flatMap((row) => row.cells || [])
  .map((cell) => ({ iteration: cell.iteration_id, team: cell.team_id, assignee: cell.assignee_id, cards: cell.cards }));
export const features = ({ data }) => data.backlog.features.map((id) => data.features[id]);

// The breakdown of a PI-Feature, which the board's data has: its tasks as { id: { version, assignee_id, iteration_id } }.
export function breakdown({ data }, feature) {
  const tasks = {};
  const { task_ids: ids = [], elsewhere = [] } = data.features[feature] || {};
  ids.map((id) => data.cards[id]).concat(elsewhere).forEach((task) => {
    tasks[task.id] = { version: task.lock_version, assignee_id: task.assignee_id, iteration_id: task.iteration_id };
  });
  return tasks;
}

// A change to the plan: its answer, or null if it was refused. Conflicts are counted apart.
export function change(board, method, url, body, name) {
  const res = http.request(method, `${BASE}${url}`, body, {
    headers: headers({ Accept: 'application/json', 'X-CSRF-Token': board.csrf, 'X-Requested-With': 'XMLHttpRequest' }), tags: { name },
  });
  if (res.status === 409) {
    conflicts.add(1);
    if (__ENV.DEBUG) { console.log(`${url} -> 409 ${res.body}`); }
    return null;
  }
  if (!ok(res)) { return null; }
  board.saved = Math.max(board.saved, Number(res.headers['X-Pi-Board-Change'] || 0));
  return res.json();
}

// Gives a card another place ({ iteration_id, team_id, assignee_id }), starting from the version of it the user sees.
export function place(board, id, values, version, name) {
  const { urls } = board.data;
  return change(board, 'PATCH', urls.move.replace(urls.id, id), Object.assign({ pi: PI, lock_version: version }, values), name);
}

// Moves a card to another iteration of its lane: one of those for which mine(card, cell) is true. Returns
// { id, iteration_id, assignee_id } once it is saved, otherwise null.
export function moveCard(board, mine) {
  const all = cells(board);
  const lane = (cell) => `${cell.team}|${cell.assignee}`;
  const own = (cell) => cell.cards.filter((id) => mine(board.data.cards[id], cell));
  const from = pick(all.filter((cell) => own(cell).length > 0));
  const to = from && pick(all.filter((cell) => lane(cell) === lane(from) && cell.iteration !== from.iteration));
  if (!to) { return null; }
  const id = pick(own(from));
  const values = Object.assign({ iteration_id: to.iteration, team_id: to.team || '' }, to.assignee === undefined ? {} : { assignee_id: to.assignee });
  return place(board, id, values, board.data.cards[id].lock_version, 'move') && { id, iteration_id: to.iteration, assignee_id: to.assignee };
}

export function pick(list) {
  return list[Math.floor(Math.random() * list.length)];
}

// The board's subscription to its project (pi_board_live.js), until the socket is closed. onMessage gets the messages
// about changes.
export function listen(board, onOpen, onMessage) {
  const cookies = http.cookieJar().cookiesForURL(BASE);
  const cookie = Object.keys(cookies).map((name) => `${name}=${cookies[name][0]}`).join('; ');
  ws.connect(`${BASE.replace(/^http/, 'ws')}/pi_board/cable`, { headers: headers({ Cookie: cookie, Origin: BASE }) }, (socket) => {
    socket.on('open', () => {
      const identifier = JSON.stringify({ channel: 'PiBoardChannel', project_id: board.projectId, view: board.gridUrl.split('?')[1] });
      socket.send(JSON.stringify({ command: 'subscribe', identifier }));
    });
    socket.on('message', (data) => {
      const { type, message } = JSON.parse(data);
      if (type === 'confirm_subscription') { onOpen(socket); } else if (!type) { onMessage(message, socket); }
    });
  });
}

// The board in a real browser, opened by the first of the seeded users.
export async function inPage(browser, work) {
  const [username, ...password] = (__ENV.BASIC_AUTH || '').split(':');
  const context = await browser.newContext(username ? { httpCredentials: { username, password: password.join(':') } } : {});
  const page = await context.newPage();
  try {
    await page.goto(`${BASE}/login`);
    await page.locator('#username').fill('pi-load-01');
    await page.locator('#password').fill(PASSWORD);
    await Promise.all([page.waitForNavigation(), page.locator('#login-submit').click()]);
    await page.goto(BOARD, { waitUntil: 'load' });
    await page.locator('.pi-card').first().waitFor();
    await work(page);
    finished.add(1);
  } finally {
    await page.close();
    await context.close();
  }
}

// Drops a card whose number is divisible by divisor into another cell of its lane, and returns after how many
// milliseconds the page showed it there. k6 cannot drag on a page, so the page gets the events of a drag from a script.
// The browser's own measure of a reaction (INP) leaves such events out.
export function drop(page, divisor = 1) {
  return page.evaluate((number) => new Promise((resolve) => {
    const card = [...document.querySelectorAll('.pi-cell[data-iteration-id] .pi-card')].find((c) => Number(c.dataset.issueId) % number === 0);
    const from = card.closest('.pi-cell').dataset;
    const to = [...document.querySelectorAll('.pi-cell[data-iteration-id]')].find(({ dataset }) =>
      dataset.teamId === from.teamId && dataset.assigneeId === from.assigneeId && dataset.iterationId !== from.iterationId);
    const dataTransfer = new DataTransfer();
    const fire = (element, type) => element.dispatchEvent(new DragEvent(type, { bubbles: true, cancelable: true, dataTransfer }));
    fire(card, 'dragstart');
    fire(to, 'dragover');
    const started = performance.now();
    fire(to, 'drop');
    fire(card, 'dragend');
    requestAnimationFrame(() => setTimeout(() => resolve(performance.now() - started), 0)); // the frame has been drawn
  }), divisor);
}

// Adds a task to the PI-Feature whose breakdown is open, and returns after how many milliseconds the page showed it.
export function addTask(page, name) {
  return page.evaluate((subject) => new Promise((resolve) => {
    const form = document.querySelector('.pi-breakdown__form');
    form.elements.subject.value = subject;
    form.elements.days.value = '1';
    const started = performance.now();
    const look = () => {
      const there = [...document.querySelectorAll('.pi-breakdown__row')].some((row) => row.textContent.includes(subject));
      if (there) { resolve(performance.now() - started); } else { requestAnimationFrame(look); }
    };
    form.requestSubmit();
    requestAnimationFrame(look);
  }), name);
}

// Opens the breakdown of the last PI-Feature of the PI backlog.
export async function openBreakdown(page) {
  await page.evaluate(() => [...document.querySelectorAll('.pi-backlog__breakdown')].pop().click());
  await page.locator('.pi-breakdown__form').waitFor();
}

// A run's results for handleSummary: rows of [label, metric] as text, with the counts of these names and the limits
// that were missed, and everything in a file. A limit on something that was never measured is missed.
export function summary(data, title, file, rows, counts = {}) {
  const value = (name, stat) => (data.metrics[name] && data.metrics[name].values[stat]);
  const ms = (name, stat) => (value(name, 'count') ? `${Math.round(value(name, stat))} ms` : '–').padStart(8);
  const lines = rows.filter(([, name]) => data.metrics[name]).map(([label, name]) => `${label.padEnd(34)} p75 ${ms(name, 'p(75)')}   p95 ${ms(name, 'p(95)')}`);
  const missed = Object.keys(data.metrics).filter((name) => {
    const { thresholds, type } = data.metrics[name];
    return thresholds && (Object.values(thresholds).some((limit) => !limit.ok) || (type === 'trend' && !value(name, 'count')));
  });
  const counted = Object.entries({ conflicts: 'pi_conflicts', ...counts }).map(([label, name]) => `, ${label} ${value(name, 'count') || 0}`).join('');
  return {
    [`test/load/results/${file}-${new Date().toISOString().slice(0, 16).replace(/[:T]/g, '')}.json`]: JSON.stringify(data, null, 2),
    stdout: `\nLoad test: ${title}\n${lines.join('\n')}\nFailed requests ${(value('pi_errors', 'rate') * 100 || 0).toFixed(2)} %${counted}\n` +
      (missed.length ? `LIMITS MISSED: ${missed.join(', ')}\n` : 'All limits met.\n'),
  };
}
