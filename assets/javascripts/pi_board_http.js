// The board's requests, the same way in every script: the user's
// session (same origin), Redmine's CSRF token for changes, JSON answers, and
// one place that says why a request failed: the messages the server sends with a
// refusal ({ errors: [...] }), or that nobody is signed in or Redmine does not
// answer. Included first; the other scripts use window.PiBoard.http.
(() => {
  'use strict';

  const HEADERS = { 'X-Requested-With': 'XMLHttpRequest' };
  // A request without an answer is given up after this time, as long as a proxy usually waits for Redmine.
  const TIMEOUT = 60000;
  const GATEWAY = [502, 503, 504]; // a proxy answers while Redmine does not

  const csrfMeta = () => document.querySelector('meta[name="csrf-token"]');

  // A refused or failed request: its text is the server's messages, or a text that says what went wrong; data is the
  // whole answer (e.g. its fields), status that of the answer (0: there was none) and action a link that leads on
  // ({ url, label }).
  class RequestError extends Error {
    constructor(messages, { data = {}, status = 0, action } = {}) {
      super(messages.join(' '));
      this.name = 'RequestError';
      this.messages = messages;
      this.data = data;
      this.status = status;
      this.action = action;
    }
  }

  // The notice above the board, with the texts for a lost connection (show.html.erb).
  const notice = () => document.querySelector('.pi-board-connection');

  // A link to Redmine's login page, which leads back to the board as it is shown now: a search changes its address.
  const signIn = () => {
    const { signIn: label, signInUrl } = notice().dataset;
    return { url: `${signInUrl}?back_url=${encodeURIComponent(window.location.pathname + window.location.search)}`, label };
  };

  // Whether the board is connected: '', 'signedOut' (nobody is signed in any more), 'unreachable' (Redmine does not answer)
  // or 'gone' (its user may no longer see it). The notice says so as long as it lasts.
  const connection = (state) => {
    const box = notice();
    if (box.dataset.state === state) { return; }
    box.dataset.state = state;
    box.replaceChildren();
    if (!state) { return; }
    const text = document.createElement('div');
    text.className = 'flash warning';
    showMessage(text, box.dataset[state], state === 'signedOut' ? signIn() : {});
    box.append(text);
  };

  // Every request of the board. Without an answer it resolves with one of status 0. Without a login the notice says so
  // at once, and the request fails with the text for this case (a key of the notice's texts).
  const request = (url, options, signedOut) =>
    fetch(url, { credentials: 'same-origin', signal: AbortSignal.timeout(TIMEOUT), ...options, headers: { ...HEADERS, ...options.headers } })
      .catch(() => Response.error())
      .then((response) => {
        if (response.status !== 401) { return response; }
        connection('signedOut');
        throw new RequestError([notice().dataset[signedOut]], { status: 401, action: signIn() });
      });

  // Something to read, as 'json' or 'text'. If it cannot be read, the error has the fallback text.
  const read = (url, as, fallback) =>
    request(url, { headers: { Accept: as === 'json' ? 'application/json' : 'text/html' } }, 'signedOut').then((response) => {
      const fail = () => { throw new RequestError([fallback], { status: response.status }); };
      return response.ok ? response[as]().catch(fail) : fail();
    });

  // A part of a page as HTML.
  const html = (url, fallback) => read(url, 'text', fallback);

  // A search while the user types. Answers can arrive out of order, so only the answer to the
  // latest search is shown. Each search field has its own: const find = latest(); then
  // find(url, fallback, show, fail) for each search, and find(null) to drop the answers still to come.
  const latest = () => {
    let last = 0;
    return (url, fallback, show, fail) => {
      last += 1;
      const mine = last;
      const ifLatest = (then) => (value) => { if (mine === last) { then(value); } };
      if (url) { void read(url, 'json', fallback).then(ifLatest(show), ifLatest(fail)); }
    };
  };

  // Why a change was not saved if the server gives no reason, or nothing. Redmine refuses without a word when the right
  // is gone or the project closed. Without Redmine's own answer nobody knows whether the change was saved: there is
  // none, a proxy's, or one that is cut off.
  const unsaved = ({ ok, status }) => {
    if (status === 403) { return notice().dataset.unsavedForbidden; }
    return ok || !status || GATEWAY.includes(status) ? notice().dataset.unsavedUnreachable : null;
  };

  // How far the change log was with the last change saved here (PiBoardBaseController#say_position).
  let saved = 0;

  // A change: method (POST, PATCH, DELETE), URL and body (URLSearchParams,
  // FormData or a text). Resolves with the JSON answer, or null if there is none;
  // rejects with a RequestError.
  const send = (method, url, body, fallback) =>
    request(url, { method, body, headers: { Accept: 'application/json', 'X-CSRF-Token': csrfMeta()?.content || '' } }, 'unsavedSignedOut')
      .then((response) => {
        const { status } = response;
        saved = Math.max(saved, Number(response.headers.get('X-Pi-Board-Change')));
        const token = response.headers.get('X-CSRF-Token');
        if (token && csrfMeta()) { csrfMeta().content = token; }
        if (status === 204) { return null; }
        return response.json().catch(() => null).then((data) => {
          if (response.ok && data) { return data; }
          throw new RequestError(data?.errors?.length ? data.errors : [unsaved(response) || fallback], { data: data || {}, status });
        });
      });

  // Shows a text or a RequestError in a message box, with a link (e.g. to Redmine's full "New
  // issue" form, { url, label }) when there is one; an error may bring its own. about: what was
  // not saved, as a key of PiBoard.save.
  const showMessage = (box, what, { url, label, about = '' } = {}) => {
    if (!box) { return; }
    const link = what.action || { url, label };
    box.textContent = what.message ?? what;
    box.dataset.about = about;
    if (link.url) {
      const anchor = document.createElement('a');
      anchor.href = link.url;
      anchor.target = '_blank';
      anchor.rel = 'noopener';
      anchor.textContent = link.label;
      box.append(' ', anchor);
    }
    box.hidden = false;
  };

  // Hides a message; before a change (about), only one about the same: what else was not saved
  // stays said while the user goes on.
  const hideMessage = (box, about = '') => {
    if (box && (!about || !box.dataset.about || box.dataset.about === about)) { box.hidden = true; }
  };

  // The board's own message box under the toolbar, for what goes wrong outside a dialog.
  const boardBox = () => document.querySelector('.pi-board-message');
  // Without a login the notice says all there is to say, unless a change (about) was not saved.
  const boardMessage = (what, about) => { if (what.status !== 401 || about) { showMessage(boardBox(), what, { about }); } };
  const hideBoardMessage = (about) => hideMessage(boardBox(), about);

  window.PiBoard = window.PiBoard || {};
  window.PiBoard.http = { html, latest, send, saved: () => saved, connection, showMessage, hideMessage, boardMessage, hideBoardMessage };
})();
