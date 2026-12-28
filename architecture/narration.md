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

**For the coaches.** [11] `PiBoardChangeHooks`: `after_commit` calls [12]
`PiBoardChange.record`, a row with the issue id and time only, and [13]
`PiBoardLiveUpdates.boards_changed` (broadcasts `{changed: true}` if live
updates are on). The same hooks fire for any change made anywhere in Redmine,
not only on the board.

## 6. Your board shows the new loads and warnings

**For the planner.** A moment later your board updates the card, the two
cells, their loads and the plan-check warnings. It updates only what
changed, not the whole board.

**For the coaches.** [14] 200 `{}` "saved", then `PiBoard.settle()`: with live
updates the board waits for the message of step 26, without them it asks. [15]
`POST` grid with the stamps of the parts the board shows. [16]
`PiBoardState.for(view).answer(stamps)`: [17] asks the change log which issues changed,
[18] `PiBoardSnapshot#with` reads only those again, [19] and `PiBoardData`
works the board out anew from what is in memory. [20] `PiBoardParts.answer`
returns the parts whose stamps differ. [21]
`pi_board_grid.js` redraws them. The snapshot is compared with Redmine every
15 seconds, and read in full every 5 minutes and when iterations, people,
capacities or absences changed
(`#dec-state`, `#dec-data`).

## 7. Your colleagues' boards show it within seconds

**For the planner.** Everyone else with the board open sees your move
within about a second. Where live updates do not work, their boards check every
2 seconds instead. Each person sees only what they may see.

**For the coaches.** [22–24] With live updates on, `PiBoardAudience` works out what
changed once for all colleagues who see the same, [25] looks up whether they still
have the same rights, and [26] sends it to `pi_board_live.js` in their browsers, which
take it over. The planner's own board learns the new loads from the same message.
[27] A board whose user sees something else is only told "changed", and one that missed
a message notices it by a checksum: both wait a short random time, so that they do not
all ask at once, and ask through the same grid request, with their own stamps and their
own permissions. Without live updates, or when the websocket does not work, polling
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
   by design. The change log brings any process up to date, and a board says
   what it shows, so no process needs to know what another one sent
   (`two_processes`). The cost: each process works out a change once for
   itself.

8. **Why polling, and not only websockets?** Not every proxy passes
   websockets, and polling always works. So a board polls as long as it has no
   websocket. With one it is sent what changed and stops asking by
   itself, except every 15 s at most (`#dec-live`).

9. **Is this "C4" level 2 in the strict sense?** Not quite. C4 containers
   are things you deploy separately. The whole plugin runs inside the
   Redmine process. Level 2 here shows the plugin's parts (scripts,
   controllers, the nine service layers, tables, channel, hooks), not
   deployables.

10. **How large a board does this handle?** The design target is 500 cards.
    The load test seeds 2,250. A full build of a big board costs seconds,
    which is why a refresh reads only what changed and sends only what differs.
