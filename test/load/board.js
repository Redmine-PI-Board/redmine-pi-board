// Load test of the program board with k6 (https://grafana.com/docs/k6/).
// 10 people edit and 25 view one board at the same time, and one real
// browser measures what a user sees. Run it with
// test/load/run.sh, which seeds the boards first; see CONTRIBUTING.md.
//
// Environment, besides that of client.js: DURATION (default 10m), REFRESH (seconds between a
// viewer's checks, default 30 as the board's default).
import { browser } from 'k6/browser';
import { sleep } from 'k6';
import { Trend } from 'k6/metrics';
import { LIVE, RARELY, SIZE, SPREAD, TREND_STATS, drop, hear, inPage, listen, login, moveCard, openBoard, pause, refresh, summary } from './client.js';

const DURATION = __ENV.DURATION || '10m';
const REFRESH = Number(__ENV.REFRESH || 30);

// The limits, at the 75th percentile like the Core Web Vitals
// (web.dev): opening the board 2.5 s (760 cards) or 4 s (2,250), the reaction to a
// drop 200 ms (as for INP), a saved move 1 s (Nielsen's flow limit), a refresh with
// changes within 1 s after the check, with websockets a change on the other boards
// within 2 s, fewer than 1 % failed requests.
const OPEN_LIMIT = SIZE === '2250' ? 4000 : 2500;

// Every card belongs to one virtual user, by its number, so that two never move the same one; those of number 0 are
// the browser's.
const OWNERS = 40;
const BROWSER_RUNS = 3;

const liveDelay = new Trend('pi_live_delay', true);
// With live updates: from a move until another board shows it (message, wait, refresh).
const liveShown = new Trend('pi_live_shown', true);
const dropped = new Trend('pi_drop', true);

export const options = {
  noCookiesReset: true, // each virtual user stays logged in across its iterations, as a browser does
  scenarios: {
    // People join over the first minute, as at the start of a planning session.
    viewers: { executor: 'ramping-vus', stages: [{ duration: '1m', target: 25 }, { duration: DURATION, target: 25 }],
               exec: 'viewer' },
    editors: { executor: 'ramping-vus', stages: [{ duration: '1m', target: 10 }, { duration: DURATION, target: 10 }],
               exec: 'editor' },
    browser: {
      executor: 'per-vu-iterations', vus: 1, iterations: BROWSER_RUNS, maxDuration: DURATION, exec: 'inBrowser',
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
    pi_drop: ['p(75)<200'],
    pi_conflicts: ['count==0'],
    pi_finished: [`count==${BROWSER_RUNS}`],
    pi_errors: ['rate<0.01'],
    ...(LIVE ? { pi_live_shown: ['p(75)<2000'] } : {}),
  },
  summaryTrendStats: TREND_STATS,
};

// The board each virtual user has open: opened in its first iteration, kept for the others, opened again if it failed.
let board = null;
let loggedIn = false;
function open() {
  if (loggedIn) { sleep(10); } else { login(__VU % 25 + 1); loggedIn = true; }
  board = openBoard();
}

// A viewer opens the board once and then checks for changes like the board does:
// every REFRESH seconds, or with live updates after each websocket message and by itself every RARELY.
export function viewer() {
  if (!board) { open(); return; }
  if (LIVE) {
    follow((socket) => {
      socket.setInterval(() => refresh(board), RARELY * (0.8 + Math.random() * 0.4));
      socket.setTimeout(() => socket.close(), 60000);
    });
    return;
  }
  sleep(REFRESH * (0.8 + Math.random() * 0.4));
  refresh(board);
}

// Listens to the board's live updates: onMessage runs for every one of them, onChange when the board is up to date
// again. If it has to ask, it does so once for the messages that arrive until then.
let next = 0;
function follow(onOpen, onChange = () => {}, onMessage = () => {}) {
  let waiting = false;
  listen(board, onOpen, (message, socket) => {
    onMessage();
    if (waiting) { return; }
    if (hear(board, message)) { onChange(socket); return; }
    waiting = true;
    socket.setTimeout(() => {
      waiting = false;
      const asked = Date.now();
      refresh(board);
      onChange(socket);
      next = Date.now() + pause(Date.now() - asked);
    }, Math.max(Math.random() * SPREAD, next - Date.now(), 1));
  });
}

const mine = (card) => card.id % OWNERS === __VU;

// An editor moves one of their cards to another iteration every
// 20 to 60 seconds, then refreshes as the board does after a move.
export function editor() {
  if (!board) { open(); return; }
  sleep(20 + Math.random() * 40);
  moveCard(board, mine);
  refresh(board);
}

// With live updates: how long after a move the websocket tells another board about it
// (pi_live_delay), and until that board shows the move (pi_live_shown).
export function listener() {
  if (!board) { open(); return; }
  let movedAt = null;
  let heard = false;
  follow((socket) => {
    socket.setTimeout(() => { movedAt = Date.now(); moveCard(board, mine); }, 1000);
    socket.setTimeout(() => socket.close(), 15000);
  }, (socket) => {
    if (!movedAt) { return; }
    liveShown.add(Date.now() - movedAt);
    movedAt = null;
    socket.close();
  }, () => {
    if (movedAt && !heard) { heard = true; liveDelay.add(Date.now() - movedAt); }
  });
  sleep(5);
}

// One real browser: what a user sees when opening the board (LCP), and how fast
// the board reacts to dropping a card.
export async function inBrowser() {
  await inPage(browser, async (page) => {
    for (let i = 0; i < 3; i += 1) {
      dropped.add(await drop(page, OWNERS));
      await page.waitForTimeout(3000);
    }
  });
}

export function handleSummary(data) {
  return summary(data, `board ${SIZE}${LIVE ? ' with live updates' : ''}`, `${SIZE}${LIVE ? '-live' : ''}`, [
    ['Open the board (server)', 'http_req_duration{name:board}'],
    ['Open the board (browser LCP)', 'browser_web_vital_lcp'],
    ['Reaction to a drop (browser)', 'pi_drop'],
    ['Save a move', 'http_req_duration{name:move}'],
    ['Refresh with changes', 'pi_refresh_changed'],
    ['Refresh without changes', 'http_req_duration{name:refresh}'],
    ['Live message on another board', 'pi_live_delay'],
    ['Live update shown there', 'pi_live_shown'],
  ]);
}
