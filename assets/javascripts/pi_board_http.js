// The board's requests, the same way in every script: the user's
// session (same origin), Redmine's CSRF token for changes, JSON answers, and
// the messages the server sends with a refusal ({ errors: [...] }), shown in a
// message box. Included first; the other scripts use window.PiBoard.http.
(() => {
  'use strict';

  const HEADERS = { 'X-Requested-With': 'XMLHttpRequest' };

  const csrfMeta = () => document.querySelector('meta[name="csrf-token"]');

  // A refused or failed request: its text is the server's messages, or the
  // fallback text of the script; data is the whole answer (e.g. its fields).
  class RequestError extends Error {
    constructor(messages, data = {}) {
      super(messages.join(' '));
      this.name = 'RequestError';
      this.messages = messages;
      this.data = data;
    }
  }

  // A part of a page as HTML.
  const html = (url, fallback) =>
    fetch(url, { credentials: 'same-origin', headers: HEADERS })
      .catch(() => { throw new RequestError([fallback]); })
      .then((response) => {
        if (!response.ok) { throw new RequestError([fallback]); }
        return response.text();
      });

  // JSON to read, such as search results; whatever fails gives the fallback value.
  const json = (url, fallback) =>
    fetch(url, { credentials: 'same-origin', headers: { ...HEADERS, Accept: 'application/json' } })
      .then((response) => (response.ok ? response.json() : fallback))
      .catch(() => fallback);

  // A search while the user types. Answers can arrive out of order, so only the answer to the
  // latest search is shown. Each search field has its own: const find = latest(); then
  // find(url, fallback, show) for each search, and find(null) to drop the answers still to come.
  const latest = () => {
    let last = 0;
    return (url, fallback, show) => {
      last += 1;
      const mine = last;
      // json() never rejects; void says that nothing waits for the answer.
      if (url) { void json(url, fallback).then((value) => { if (mine === last) { show(value); } }); }
    };
  };

  // How far the change log was with the last change saved here (PiBoardBaseController#say_position).
  let saved = 0;

  // A change: method (POST, PATCH, DELETE), URL and body (URLSearchParams,
  // FormData or a text). Resolves with the JSON answer, or null if there is none;
  // rejects with a RequestError.
  const send = (method, url, body, fallback) =>
    fetch(url, {
      method,
      credentials: 'same-origin',
      headers: { ...HEADERS, Accept: 'application/json', 'X-CSRF-Token': csrfMeta()?.content || '' },
      body
    })
      .catch(() => { throw new RequestError([fallback]); })
      .then((response) => {
        saved = Math.max(saved, Number(response.headers.get('X-Pi-Board-Change')));
        const token = response.headers.get('X-CSRF-Token');
        if (token && csrfMeta()) { csrfMeta().content = token; }
        if (response.status === 204) { return null; }
        if (!(response.headers.get('Content-Type') || '').includes('application/json')) {
          throw new RequestError([fallback]);
        }
        return response.json().then((data) => {
          if (!response.ok) { throw new RequestError(data.errors?.length ? data.errors : [fallback], data); }
          return data;
        });
      });

  // Shows a text in a message box, with a link (e.g. to Redmine's full "New
  // issue" form, { url, label }) when there is one. about: what was not saved, as
  // a key of PiBoard.save.
  const showMessage = (box, text, { url, label, about = '' } = {}) => {
    if (!box) { return; }
    box.textContent = text;
    box.dataset.about = about;
    if (url) {
      const anchor = document.createElement('a');
      anchor.href = url;
      anchor.target = '_blank';
      anchor.rel = 'noopener';
      anchor.textContent = label;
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
  const boardMessage = (text, about) => showMessage(boardBox(), text, { about });
  const hideBoardMessage = (about) => hideMessage(boardBox(), about);

  window.PiBoard = window.PiBoard || {};
  window.PiBoard.http = { html, json, latest, send, saved: () => saved, showMessage, hideMessage, boardMessage, hideBoardMessage };
})();
