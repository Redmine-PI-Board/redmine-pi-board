# Life of a drag: narration

What to say while showing the dynamic views `drag_planner` (seven steps, the
parts of the plugin) and `drag_technical` (every class, step numbers in
brackets). In both, the last step ends at "Colleagues' browsers": the same
board open for other people, a separate element from your own board. The case: a planner drags a card into the next iteration. Teams
are a custom field and iterations are versions (the plugin's defaults).

Decision records are in the plugin's `docs/decisions.md`, cited here as
`#dec-…`.

## 1. You drop the card into the next iteration

**For the planner.** You drag the card as usual. The board has not changed
anything yet. It only knows where you dropped the card.

**For the coaches.** [1] `pi_board.js` handles the drop. It reads the target
cell (team, iteration; the assignee in the people view), the card's `lock_version` and, where
cards have a rank field, the card it now goes before (`after_id`). The change
goes through `PiBoard.save`, which sends the changes of one task one after the
other and says in the toolbar whether everything is saved. No framework, no
build step (`#dec-scripts`).

## 2. The board sends the move to Redmine

**For the planner.** Your browser sends Redmine one short message: this card,
that team, that iteration. It is an ordinary request to your own Redmine,
logged in as you.

**For the coaches.** [2] `PATCH` to `PiBoardCardPlacesController` (form body,
JSON answer), through `pi_board_http.js` (session cookie, Redmine's CSRF token). [3]
`PiBoardBaseController` finds the project and lets Redmine check the
permission "Edit program board". [4] `PiBoardScope` finds the issue only
among the issues the user may see (`Issue.visible`, `#dec-query`).

## 3. Checks that you may make this change

**For the planner.** The board never lets you do more than Redmine itself
would. If you may not change the version or the team field of this issue in
Redmine, you cannot do it on the board either.

**For the coaches.** [5] `PiBoardIssueUpdater#move` is the only write path
(`#dec-write-path`). [6] `PiBoardContext` turns the cell into Redmine fields
(`fixed_version_id`, the team custom field). That mapping is hidden behind
one facade (`#dec-context`). [7] `PiBoardRanking` gives the card a rank
between its new neighbours. [8] `PiBoardPermissions` checks every attribute
against Redmine's workflow and field permissions (`#dec-permissions`).

## 4. Redmine saves the issue as you, with history

**For the planner.** Redmine saves the change exactly as if you had edited
the issue: same rules, same history entry under your name, same email
notifications. If a colleague moved the same card a moment earlier, you are
told who changed what, and nothing is overwritten.

**For the coaches.** [9] `Issue.transaction { init_journal(user);
safe_attributes = …; issue.save }`. If the issue has another version than the
planner saw, its journals decide: someone else changed the same, and the move
is refused with 409 Conflict; otherwise it is saved on top (`#dec-conflicts`).
[10] Redmine's own
`after_save :create_journal` writes the journal. Notifications are Redmine's
own (`Journal after_create_commit`). The plugin keeps no copy of the issue
(`#dec-one-plan`).

## 5. Redmine tells the board which issue changed

**For the planner.** The board writes down only that issue 1042 changed, and
when. It does not store the issue's content. Redmine stays the only plan.

**For the coaches.** [11] `PiBoardChangeHooks`: `after_save` stamps
`made_at`. [12] `after_commit` calls [13] `PiBoardChange.record`, a row with
the issue id and time only, and [14] `PiBoardLiveUpdates.boards_changed`
(broadcasts `{changed: true}` if live updates are on). The same hooks fire for
any change made anywhere in Redmine, not only on the board.

## 6. Your board shows the new loads and warnings

**For the planner.** A moment later your board updates the card, the two
cells, their loads and the plan-check warnings. It updates only what
changed, not the whole board.

**For the coaches.** [15] 200 `{}` "saved", then `PiBoard.refresh()`. [16]
`GET` grid with the version the board shows. [17]
`PiBoardState.for(view).current`: [18] reads the changes logged since the
state's number, [19] `PiBoardStateUpdate#apply` rebuilds only the affected
cards, lanes, cells and loads [20] through `PiBoardData`, [21] and
`PiBoardStateMerge` merges them. [22] `PiBoardState.answer` returns nothing
(204), a delta, or the whole board as gzip. [23] `pi_board_grid.js` redraws
the parts. The board is rebuilt in full when unsure (more than 200 changes,
every 5 min, a change it cannot explain, before the PI starts)
(`#dec-state`, `#dec-data`).

## 7. Your colleagues' boards show it within seconds

**For the planner.** Everyone else with the board open sees your move
within seconds with live updates, or at the next refresh (every 30 s by
default) without them. Each person sees only what they may see.

**For the coaches.** [24–25] With live updates on, `PiBoardChannel`
streams "changed" (no data) to `pi_board_live.js` in the colleagues'
browsers. [26] It waits a random 50–500 ms so that the boards do not all ask
at once, [27] then each of those boards asks through the same grid request,
with its own version and its own permissions. Without live updates, polling
does the same (`#dec-live`).

## Likely questions

1. **Does the plugin keep its own copy of the plan?** No. It has three
   tables: capacities, the change log (issue id and time only, kept one day)
   and an optional holiday calendar. Cards are read from Redmine on every
   build. The per-process state is a cache that can be thrown away.

2. **Does it call anything outside our Redmine?** The plugin code does not.
   A search for HTTP clients and URLs found only XML namespace names in the
   spreadsheet export and the homepage in `init.rb`. Live updates run on the
   plugin's own Action Cable server inside Redmine. The rendered diagram
   site is a different matter: LikeC4's bundle references a web font and
   mermaid on cdn.jsdelivr.net. We saw no such request while making the
   screenshots, but the URLs are in the bundle. See the README.

3. **What if two people move the same card at once?** The second move is
   refused with 409. Their card goes back, the message under the toolbar says
   who moved it where, and the board shows the other person's move. Nothing is
   silently overwritten. If one moved the card and the other gave it a person,
   both are saved.

4. **Why are there so many classes in one services folder?** `app/services`
   is flat on purpose (`#dec-prefix`): a subfolder would be a namespace for
   Rails' loader, and a plugin cannot change that. The nine layers are by
   name only. This model groups them as the developer guide does. Being
   honest: the grouping is a convention, not something Ruby enforces.

5. **How do you know the layers are kept?** `tools/class_refs.rb --check`
   checks three rules: issue and relation writes happen only in the write
   path, only `PiBoardSettings` reads the stored settings, and there are no
   controller-to-controller or service-to-controller references. Rule 1 is a
   heuristic. Ruby has no static types, so it recognizes issues by receiver
   name (`issue`, `card`, `task`, …). A save on a variable called `x` would
   pass. `--verbose` lists the writes it did not judge.

6. **Are the arrows in the class diagrams drawn by hand?** The class-level
   arrows are generated from the code (Ruby's own lexer, comments and
   strings ignored). The arrows from scripts to controllers, the
   context-level arrows and the drag stories are hand-written, checked
   against the code (`data-*-url` attributes, method calls).

7. **What happens when Redmine runs in several processes or servers?** Each
   process keeps its own board states in memory. They are lost on restart,
   by design. The change log brings any process up to date
   (`two_processes`). The weak spot: placing a board's version relies on
   comparing timestamps across processes, so several servers need clocks in
   sync and one time zone. When a process cannot place a version, it sends
   the whole board, which is safe but slower.

8. **Why polling, and not only websockets?** Not every proxy passes
   websockets. Polling always works. Websockets are an optional extra that
   only says "something changed" (`#dec-live`). The cost is a request every
   30 s per open board.

9. **Is this "C4" level 2 in the strict sense?** Not quite. C4 containers
   are things you deploy separately. The whole plugin runs inside the
   Redmine process. Level 2 here shows the plugin's parts (scripts,
   controllers, the nine service layers, tables, channel, hooks), not
   deployables.

10. **How large a board does this handle?** The design target is 500 cards.
    The load test seeds 2,250. A full build of a big board costs seconds,
    which is why refreshes send only changes. More than 40% of a board over
    200 cards changed, or more than 200 logged changes, falls back to a full
    build.
