# For developers

This page describes the architecture of the plugin, and
[Design decisions](decisions.md) the reasons behind it. How to set the plugin
up, test it and contribute is in the repository's `CONTRIBUTING.md`, the
reference for the way of working.

## Setup {#sec-dev-setup}

The plugin is developed inside a checkout of Redmine 7.0.4, in
`redmine/plugins/redmine_pi_board`, with Ruby 4.0.10 and PostgreSQL 17; only
files of the plugin are changed. The repository's `compose.yaml` starts the
database, or a complete Redmine with the plugin to look at the board.
`CONTRIBUTING.md`, "First-time setup", has the commands.

## Where code goes {#sec-dev-layout}

| Path | Contents |
|:---|:---|
| `init.rb` | registration, project module, permissions, menus, settings defaults; installs the change hooks of `lib/` on `Issue` and `IssueRelation`, and the days on Redmine's issue page and form |
| `config/routes.rb` | the board's routes: resourceful for the board's resources, written out for the spillover, summary, capacity and absence pages |
| `config/locales/en.yml`, `de.yml` | every user-visible text, in English and German |
| `app/controllers` | one thin controller per resource of the board on `PiBoardBaseController` ([Controllers](#sec-dev-controllers)); the administrators' calendar `PiBoardIterationsController` on `ApplicationController` |
| `app/views`, `app/helpers` | the board's page, dialogs and panels, the other pages and the settings, and what their templates need |
| `app/services/pi_board_data.rb` | the board as data for the browser ([The board's data](#sec-dev-data)) |
| `app/services` | logic: context, grid, loads, forecast, dependency levels, plan check, write paths, state ([Main services](#sec-dev-services)) |
| `app/models` | own tables: `PiBoardCapacity` (capacities), `PiBoardChange` (the change log), `PiBoardIteration` (the plugin's own calendar) |
| `app/channels` | `PiBoardConnection` and `PiBoardChannel`: the Action Cable connection and channel for live updates |
| `lib` | `pi_board_change_hooks.rb` (`PiBoardChangeHooks`, the callbacks on issues and relations, [Live updates](#sec-dev-live)), `pi_board_issue_estimates_hook.rb` (the listener of Redmine's issue form and bulk edit form), `tasks/pi_board_load_test.rake` (seeds and removes the load test's boards) |
| `assets/javascripts`, `assets/stylesheets` | the board's scripts and its stylesheet |
| `db/migrate` | migrations of the plugin's own tables |
| `test/unit`, `test/functional`, `test/integration`, `test/system` | tests; in `test/functional`, `board_*_test.rb` tests a feature of the board, `*_controller_test.rb` one controller; in `test/system`, `board_*_system_test.rb` tests a feature in the browser and `scenarios/*_scenario_test.rb` walks through a situation of PI Planning or an iteration as its users would |
| `test/acceptance` | the acceptance criteria of every story with the tests that prove them, one file per epic |
| `test/support`, `test/ci`, `test/load` | what several tests share (boards, request and browser helpers); the pipeline's helpers (coverage, Code Quality reports, the other plugins); the load test ([Tests and load test](#sec-dev-loadtest)) |

/// caption | <
    attrs: {id: tbl-dev-layout}
Code layout
///

Rules: file name = class name; classes and tables are prefixed with
`PiBoard`; permissions are checked with `User.current.allowed_to?` and
Redmine's own permissions; issues are changed only through Redmine
(`issue.save` as the acting user), never with raw SQL; every user-visible
text is in `en.yml`.

## Architecture {#sec-dev-arch}

``` mermaid
flowchart LR
  B[Browser: pi_board_grid.js, pi_board_render.js] -- "stamps of the parts shown" --> C[ProgramBoardsController]
  C --> V[PiBoardView / PiBoardState]
  V --> X[PiBoardContext: PIs, iterations, teams, fields]
  V --> G[PiBoardGrid, PiBoardLoads, PiBoardForecast, PiBoardDependencyLevels, PiBoardPlanCheck]
  B -- "move, edit, create" --> W[Write path: PiBoardIssueUpdater, PiBoardTaskCreator, PiBoardDependencyUpdater]
  W -- "issue.save as user" --> R[(Redmine issues and relations)]
  R -- "after commit hooks" --> L[PiBoardChange log]
  R -- "after commit hooks" --> A[Action Cable: PiBoardChannel]
  L --> V
  A -. "something changed" .-> B
```
/// caption
    attrs: {id: fig-architecture}
Main parts of the plugin and how a change flows through them.
///

### Architecture model {#sec-dev-model}

The repository's `architecture/` folder holds a model of the plugin in
[LikeC4](https://likec4.dev), as text. Its class level is generated from the
code, and the pipeline fails when the model falls behind the code or when the
code breaks a layer rule. The [interactive viewer](architecture/index.html)
shows every view, zooms from the plugin down to its classes and walks through
the stories step by step.
[architecture/README.md](https://github.com/Redmine-PI-Board/redmine-pi-board/blob/main/architecture/README.md)
says how to change the model and run its checks. Three of its views:

![Context: planners, developers and administrators use a web browser; it talks to the PI Board plugin and to Redmine core, both inside Redmine 7; both use PostgreSQL 17; a box of external services stands apart with no arrow to it.](img/architecture-index.png)
/// caption
    attrs: {id: fig-model-context}
The plugin inside Redmine: it reads and saves issues only through Redmine and calls no external service.
///

![The parts of the plugin: browser scripts, controllers, write path, grid, load and capacity, change hooks, live updates, state and refresh, the board's data, own tables, websocket channel, board context, panels and pages, forecast and dependencies, with arrows between them, Redmine core and PostgreSQL.](img/architecture-plugin.png)
/// caption
    attrs: {id: fig-model-parts}
The parts of the plugin, from the browser at the top to the board context at the bottom, and what each one calls.
///

![Life of a drag in seven numbered steps: you drop the card; your board sends the move; the plugin checks that you may make the change; Redmine saves the issue as you; Redmine tells the plugin which issue changed; your board shows the new loads; your colleagues' boards show the change.](img/architecture-drag-planner.png)
/// caption
    attrs: {id: fig-model-drag}
What happens when a planner drags a card into the next iteration, from the drop to the colleagues' boards.
///

### Main services {#sec-dev-services}

Every class of `app/services`, by what it does:

- **Board context**: `PiBoardContext` answers the PIs and iterations
  (`PiBoardCalendar`), teams and people (`PiBoardTeams`), trackers and field
  values (`PiBoardFieldValues`, which gives nothing of a field that the user
  may not see) of a project. All mapping of the settings lives here, so the rest
  of the plugin does not know whether teams are a field or subprojects, or
  whether iterations are target versions or custom fields. Whoever reads a field
  of versions or people asks `PiBoardFieldValues#shown?` first.
- **Settings**: `PiBoardSettings` (typed access, the only class that reads the
  stored settings), `PiBoardSettingsCheck` (what keeps the board from working).
- **Snapshot**: `PiBoardSnapshot` (everything a board is worked out from, read
  from Redmine once and then only the issues that changed), `PiBoardCard` (an
  issue of it, as plain values), `PiBoardCardContext` (the board context for
  such cards).
- **Grid**: `PiBoardView` (what one user sees: the PI, the lanes, the
  filters), `PiBoardGrid` (the cards of one PI grouped into cells, from a
  snapshot or, for a page of its own, from Redmine), `PiBoardScope` (which
  projects, issues and members a board covers), `PiBoardCardFilter` and
  `PiBoardLaneFilter` (the filters from the URL).
- **Load and capacity**: `PiBoardLoads`, `PiBoardCapacities`,
  `PiBoardAbsences`, `PiBoardHolidays`; the capacity sheet:
  `PiBoardCapacityImport`, `PiBoardCapacityTemplate`, `PiBoardSpreadsheet`.
- **Forecast and dependencies**: `PiBoardForecast`, `PiBoardDependencies`,
  `PiBoardDependencyLevels`: forecast and the three levels, shared by cards,
  lines and plan check.
- **Panels and pages**: `PiBoardPlanCheck`, `PiBoardBacklog`,
  `PiBoardFeatures`, `PiBoardBreakdown`, `PiBoardSpillovers`,
  `PiBoardSummary`, `PiBoardMilestones`; the searches of the dialogs:
  `PiBoardFeatureSearch`, `PiBoardTaskSearch`.
- **Write path**: `PiBoardIssueUpdater` (every change of an existing
  issue: permission check, overwrite protection, Redmine's validation errors
  returned, with `PiBoardRanking` for the order), `PiBoardVersion` (the
  version of an issue that a board shows and sends back) and
  `PiBoardConflict` (someone else changed the same,
  [Changes at the same time](#sec-dev-conflicts)),
  `PiBoardTaskCreator` and `PiBoardFeatureCreator` with `PiBoardIssueBuilder`
  (new issues as Redmine's "New issue" form sets them up),
  `PiBoardDependencyUpdater` (relations), `PiBoardFollowUp` (carry-over as
  follow-up); `PiBoardDays` reads the days people type. Carry-over and the
  proposals (`PiBoardPlanner`, `PiBoardFixProposals`, `PiBoardPlanProposals`)
  apply through this path; there is no second one.
- **The board's data**: `PiBoardData`, with its cards (`PiBoardCardData`),
  PI-Features (`PiBoardFeatureData`) and the findings that are not about a card
  (`PiBoardFindingData`), its texts (`PiBoardTexts`), paths (`PiBoardUrls`) and
  the tags of the cards (`PiBoardTags`) ([The board's data](#sec-dev-data)).
  `PiBoardIssueEstimates` gives Redmine's own issue page and form the same days
  ([Days on the board](decisions.md#dec-days)).
- **State and refresh**: `PiBoardState`, `PiBoardStateStore`,
  `PiBoardStateKey`, `PiBoardChecks` (whether the snapshot still is what Redmine
  has) and `PiBoardKept` (what need not be made again); what a board
  gets of it: `PiBoardParts`, `PiBoardFilteredParts`; `PiBoardCache` is Rails'
  own caching switch, which they ask
  ([Drawing, state and refresh](#sec-dev-state)).
- **Live updates**: `PiBoardLiveUpdates` (something changed),
  `PiBoardOpenBoards` (the boards of the process that listen),
  `PiBoardAudience` (what changed, once for all boards that show the same) and
  `PiBoardRights` (whether they still may see it), `PiBoardCable`
  ([Live updates](#sec-dev-live)).
- **Permissions**: `PiBoardPermissions`, who may do what; the data the browser
  gets contains a URL only for actions the user may take.

### Controllers {#sec-dev-controllers}

Each controller is thin: it finds the project and checks the permission
(`PiBoardBaseController`), calls the services and answers.

- **The board**: `ProgramBoardsController` (the page and its refresh).
- **Cards**: `PiBoardCardsController` (the Task tab and its changes),
  `PiBoardCardPlacesController` (moves and order), `PiBoardDependenciesController`,
  `PiBoardTasksController` (task search, a new task in a cell).
- **PI-Features**: `PiBoardFeaturesController` (search, new feature, order in
  the PI backlog), `PiBoardFeaturePisController` (add to and remove from the
  PI), `PiBoardFeatureTasksController` (new tasks of a breakdown).
- **Proposals**: `PiBoardProposalsController` (the dialog),
  `PiBoardMovesController` (the moves applied).
- **Pages**: `PiBoardCapacitiesController`, `PiBoardAbsencesController`,
  `PiBoardSpilloversController` (the review and carry-over),
  `PiBoardSummariesController`.
- **Administration**: `PiBoardIterationsController`, the plugin's own
  calendar, on `ApplicationController` and for administrators only.

### The four interfaces {#sec-dev-interfaces}

The plugin has two layers: board and interaction (grid, cards, drag and
drop, forms) and engine (configuration, calculations, rules, review pages).
Four interfaces connect them and change only after the maintainers agree:

1. **Board context**: for a project and PI, the iterations (dates, lock
   state), teams and configured trackers (`PiBoardContext`).
2. **Card payload**: issue number, subject, estimate, remaining estimate,
   assignee, status, feature, color and warnings of a card; the engine fills
   warnings and cell loads.
3. **Write path**: the single updater for every issue change of the board
   (permission check, concurrent-update detection, Redmine's validation
   errors). A change names only what the user changed; what it does not name
   stays as it is.
4. **Save responses**: a save answers whether it worked, and the board then
   asks for the parts that differ: the affected cards, cell loads and updated
   findings.

### Drawing, state and refresh {#sec-dev-state}

The grid is drawn in the browser. The server sends the board as data
(`PiBoardData`, in the page and as the answer to a refresh);
`pi_board_render.js` turns data into elements and `pi_board_grid.js` draws
the grid and, after a change, updates only the cards, cells and loads that
changed. After every drawing `#pi-board` fires `pi-board:rendered` with the
data in `event.detail.data`; the other scripts listen for it. Text from users
goes into the page as text (`textContent`), never as HTML.

Each Redmine process keeps the state of a board view (`PiBoardState`,
`PiBoardStateStore`): a snapshot of what the board is worked out from
(`PiBoardSnapshot`), and the data made of it. People share a state when they see
the same: the same PI, view and language, the same rights and the same private
issues (`PiBoardStateKey`, which looks the rights up for every answer;
`test/functional/board_state_sharing_test.rb` tries to catch it sharing too much,
with `PI_BOARD_SHARING_SEEDS=1..50` for longer). The filters of the toolbar are
no part of the state (`PiBoardFilteredParts`), so a filter costs no state of its
own. A refresh brings the state up to date in four steps:

1. **Did anything change?** Every change to an issue or relation, on the board or
   anywhere in Redmine, is logged in `pi_board_changes` with a number: only which
   issue changed, never its content, and only for a day. A board sends along how
   far the server had read that log for its last answer (`seen`). If nothing was
   added since, the answer is empty (204), before anything of the board is read.
   It also names the release its page was opened with and the user who opened it:
   after an update of the plugin, or when someone else has signed in since, it is
   only told to load itself again.
2. **What changed?** The issues logged since the last time are read again, each
   once, and replace the old ones in the snapshot. Redmine makes some changes
   without anybody being told (when an iteration is deleted, or someone leaves a
   project), and iterations, people, capacities and absences are not in the log. So
   every 15 seconds `PiBoardChecks` compares the snapshot with Redmine without
   reading a card. An issue that differs is read again; if anything else does, and
   at least every five minutes, the whole snapshot is.
3. **What does the board show now?** Everything is worked out anew from the
   snapshot, by the same code as at the first time: the cells, the loads, the
   forecast, the plan check. That is quick because the issues of a snapshot are
   plain values (`PiBoardCard`) and a piece whose inputs are the same is not made
   again (`PiBoardKept`). So nobody has to know what a change affects.
4. **What does this board not show yet?** The data is kept as named parts: every
   card, every PI-Feature, every row and so on, each with a stamp of its content
   (`PiBoardParts`). A board sends the stamps of what it shows and gets
   the parts that differ. So it does not matter how far behind a board is and which
   process answered it before, and the processes need to know nothing of each other.
   The stamps are too long for an address (about 20 kB for 760 cards), so a refresh
   is a POST. It only reads, so it needs no token against forged requests; Redmine
   would sign a user out whose open board still sends an old one. Its answer brings
   the current token, like the answer to every change (`X-CSRF-Token`). So a page
   that was open while its user signed in again goes on without being loaded again.

Whoever adds something to the board that comes from Redmine adds it in three
places: to `PiBoardCard` or the snapshot, so that it is read once; to
`PiBoardChecks`, unless it is a part of an issue, so that a change is noticed; and
to `PiBoardStateKey`, if two people may see it differently.

`test/functional/board_state_equivalence_test.rb` checks with random
changes that an updated board is the same as one read in full
(`PI_BOARD_EQUIVALENCE_SEEDS=1..50` for a longer search).

### Changes at the same time {#sec-dev-conflicts}

Every issue on the board has a version (`PiBoardVersion`): Redmine's lock
version and the number of its last journal, the two values that Redmine's own
issue form sends along. A change sends the version back that the user saw. If
the issue has another one by now, `PiBoardIssueUpdater` reads in the issue's
journals what happened since then:

- Someone else changed what the user changes, too: the change is refused
  (`PiBoardConflict`, 409) and the message says who changed what.
- Only other things changed, or the user changed it themselves before: the
  change is saved on top of it.
- The journals do not tell what changed (a change without a journal): it is
  refused, as nobody can say what it would overwrite.

Two changes that are saved in the same moment are still kept apart by Redmine's
lock version. The one that loses is not refused but made again, on what is
there now (`PiBoardBaseController`, `RUNS`), with the same questions.

In the browser every change goes through `PiBoard.save(key, work)`
(`pi_board_save.js`): the changes of one task are sent one after the other,
those of different tasks at the same time. It keeps the text that says whether
everything is saved, and refreshes the board after each change. A script that
changes something uses it and never sends a change by itself. The message of a
refusal carries the same key and stays until the same thing is changed again.

### When a request fails {#sec-dev-failures}

`PiBoard.http` (`pi_board_http.js`) is the only place that turns a failed request into
words. The scripts hand the error on as it is; it brings its text, its status and,
without a login, a link to Redmine's login page.

| The answer | What a change says | What opening or searching says |
|:---|:---|:---|
| `errors` | the server's reasons | |
| 401 | not saved, the login has ended | the text of the notice, in an open dialog only |
| none, 502 to 504, cut off | may not be saved, look first | the script's own text for reading |
| 403 without a reason | no longer allowed, or the project is closed | the same |
| anything else | the script's own text | the same |

/// caption | <
    attrs: {id: tbl-dev-failures}
What the user is told when a request fails
///

A script gets 401 when nobody is signed in and when its token is from an earlier
login (`PiBoardBaseController`). Redmine would answer 403 to the first and sign the
user out for the second, who may have just signed in again in another tab. A request
without `X-Requested-With` is treated as everywhere in Redmine.

The notice above the board (`.pi-board-connection`) is a state: `PiBoard.http.connection`
sets it, and any check that is answered clears it. While checks fail, the board asks
every five seconds, and it says "Redmine does not answer" only when none was answered
for that long.

No change is ever sent again by itself. Without an answer nobody knows whether it was
saved, and sent twice it could create a task twice.

### The board's data {#sec-dev-data}

`PiBoardData` builds what the browser draws, for one view of the board
(`PiBoardView`: the PI, teams or people), for the current user
and in their language. It needs no request and no view. Its parts:

| Part | Contents |
|:---|:---|
| `people`, `editable`, `rankable` | lanes per person or team rows; whether the user may change the board; whether cards have an order |
| `texts` | the texts the scripts need, translated; texts with a number come as `one` and `other` |
| `tags_shown` | how many tags a card shows directly; the others show on hover or keyboard focus |
| `urls` | the paths of a card and of a PI-Feature as patterns with a placeholder for its number: `issue`, `panel`, `dependencies`, and with "Edit program board" `move`, `carry_over`, `tasks` (new tasks of a PI-Feature), `feature` (its rank) and `feature_pi` |
| `assignees`, `trackers` | whom and of which trackers the breakdown lets a user create and assign tasks, by project, each as `[id, name]`; empty without "Edit program board" |
| `columns` | the iterations: `id`, `name`, `dates`, `locked`, `holidays` |
| `milestones` | the releases per column, or nothing |
| `rows` | `team` rows with `cells`, or per team a `group` with `loads` and a `lane` with `cells` per person; a cell has its `team_id`, `iteration_id`, `assignee_id`, `locked` (its iteration is locked), `load`, `absences`, `add_task` and the numbers of its `cards` |
| `cards` | by issue number: `subject`, `status`, `priority`, `estimate`, `forecast`, `assignee`, `color`, `tags`, `warnings`, `cautions`, `dependencies`, `carry_over`, `lock_version`, `findings` (what the plan check finds about it: `[check, text]`) and what else a card or the breakdown shows |
| `features` | by issue number, the PI-Features of the panel, the PI backlog and the breakdown: `subject`, `priority`, `color`, `planned`, `stats`, `cards` (its unplanned cards), `task_ids` (all its cards on the board), `elsewhere` (its tasks that are no cards here) and `sums` |
| `backlog` | the order of the PI-Features, and the unplanned cards that belong to `others` |
| `plan_check` | the findings that are not about a card, each with the check (`kind`), its text and where the board shows it (`target`); the browser adds those of the cards, then groups and counts them |
| `dependency_pairs` | `[predecessor, successor, level]` for the lines |
| `hidden`, `no_lanes` | the cards that the filters hide, and the note shown when the lane filter leaves no lane; `PiBoardFilteredParts` adds them |

/// caption | <
    attrs: {id: tbl-dev-data}
The data of a board
///

The data never holds what the user may not see, and an action the user may
not take has no URL in it. The page and a refresh get it as
`{ seen: …, stamps: …, parts: … }`: `card-<id>`, `feature-<id>`, `row-<key>`,
`backlog`, `dependency_pairs`, `plan_check` and `frame` for the rest; the stamp
of a part that is gone is `null`. `pi_board_grid.js` puts the data together
from them. Changing a part means changing the scripts that read it
(`pi_board_render.js`, `pi_board_grid.js`) and `test/unit/pi_board_data_test.rb`
in the same step.

### Live updates {#sec-dev-live}

After an issue or relation change is committed, the hooks
(`PiBoardChangeHooks` in `lib/`, installed by `init.rb`) log the change and
tell the Redmine processes over Action Cable that the plan changed
(`PiBoardLiveUpdates`, `PiBoardConnection`, `PiBoardChannel`, while live updates
are on). A user may listen only to a project whose board they may view.

Each process (`PiBoardOpenBoards`) works out what changed once for all its boards
that show the same, an audience (`PiBoardAudience`), and sends it to them: the
answer they would get if they asked, with a checksum of the whole board
(`PiBoardParts.version`). A board takes the changed parts over (`takeOver` in
`pi_board_refresh.js`). If it does not come to the same checksum, it missed
something and asks, with its own permissions (`PiBoard.refresh`). What comes
during a drag or a save is taken over right after it.

A board learns what follows from its own change, such as the loads, from the same
message. The answer to a save says how far the change log was with it
(`X-Pi-Board-Change`); the board waits for the message that has got that far, and
asks if none comes within two seconds (`settle`).

A board is only told that something changed, and asks, when it has just
connected, when its user's rights changed, after an error, and always when what
its user sees cannot be looked up for many people together: under a role for own
issues only, or without a role in every project of the board. A page of another
release may not listen, so it polls and is told to load itself again.

Nobody is sent what they may not see:

1. The changes are worked out as for a request of one member of the audience, who
   must be active, allowed to view the board, and have the state key
   (`PiBoardStateKey`) that all of them share.
2. After that, right before the message, `PiBoardRights` reads for all of them
   what decides their rights: session, account, day, groups, roles in the projects
   the board shows something of, what the roles allow, which of them see the
   board's custom fields, and the author and the assignee of private issues. Only
   who has the same rows as before their key was worked out gets the message. The
   rights are thus at least as new as what is sent.

`board_state_sharing_test.rb` changes a plan and the rights of twelve people at
random and checks every message against Redmine's own visibility, and every board
against one built for its user alone. A rule about who sees what that is added to
the state key belongs in `PiBoardRights` too, or its people into no audience
(`PiBoardStateKey#shared?`).

However many changes are announced, a board leaves the server alone after an
answer for three times as long as the answer took, at most two seconds: a busy
server is asked less often. With 25 people planning, a longer pause only delays
the changes, and none at all makes everybody's saves wait without showing a
change sooner. A process rests a tenth of a second between two messages
(`PiBoardOpenBoards::REST`): requests get their turn, and what changes meanwhile
goes into the next message. A browser rests after it has drawn a change, too. A
board that is told of changes asks by itself at most every 15 seconds, for what
no message tells of; without a websocket it asks at the refresh interval. When a
page is seen again, it asks at once: its timers stood still, and its user may have
signed in again in another tab. If the server closes the websocket because the
session has ended, Action Cable's client gives up. The board then connects once more,
and again when a check is answered after a failure.

## Tests and load test {#sec-dev-loadtest}

Behaviour in the browser is tested in `test/system` (Chrome), what the
board's data contains in `test/functional`, the services in `test/unit`. The
scenario tests in `test/system/scenarios` walk through PI Planning and an
iteration as the people of the train would, one test per customer requirement
or more, and check the result in Redmine itself. `test/acceptance` lists the
acceptance criteria of every story with the tests that prove them, and a test
fails when a criterion names none. The
pipeline runs all of them in a stock Redmine, once more next to the plugins
Additionals and Additional Tags, and RuboCop, ESLint, Brakeman and a check of
the commit messages. Node.js is needed only for linting.

Before a release, `test/load/run.sh` measures the board with k6 against the
limits of [Size and speed](administration.md#sec-size) and writes the full
results to `test/load/results/`: `test/load/board.js` at 760 and 2,250 cards with
10 people editing now and then and 25 viewing, and `test/load/planning.js` with
25 people who plan together at 760 cards. `test/load/client.js` plays the board
for both; whoever changes what the board and the server exchange changes it
there, too. The numbers are recorded in that section. `CONTRIBUTING.md` has the
commands for the tests and the load test.

## Working on the plugin {#sec-dev-contrib}

`CONTRIBUTING.md` describes it in full. In short:

- **Commits** are Conventional Commits, one logical step each, with the tests
  green on every commit; the pipeline rejects other messages.
- **Changes** come as merge requests into `main`, with a green pipeline and a
  maintainer's review.
- **Done** means covered by tests, every user text in `en.yml`, and the
  README, this guide and `CONTRIBUTING.md` up to date.
- **Releases** follow SemVer; the changelog is written by git-cliff from the
  commit messages, and the pipeline of a version tag creates the release.
- **AI coding assistants** follow `AGENTS.md` in the repository. Their changes
  go through the same tests, review and Definition of Done, and the person
  who submits a change is responsible for it.
