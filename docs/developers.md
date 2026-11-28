# For developers

This page summarises the architecture and the way of working. The
repository's `CONTRIBUTING.md` is the reference.

## Setup {#sec-dev-setup}

| What | Where | Pinned by |
|:---|:---|:---|
| PostgreSQL | Docker, `infrastructure` repository | image tag in `compose.yaml` |
| Ruby 4.0.10, Redmine 7.0.2 | natively (Debian/Ubuntu, or Ubuntu in WSL2) | `mise.toml` of the plugin, Redmine tag |
| The plugin | `redmine/plugins/redmine_pi_board` | this repository |
| Production | Docker, image `redmine:7.0.2` | `compose.server.yaml` |

/// caption | <
    attrs: {id: tbl-dev-setup}
Development setup
///

Only files in the plugin repository are changed; the Redmine checkout is read
only. First-time setup: start PostgreSQL from the infrastructure repository,
clone Redmine 7.0.2 and the plugin into `redmine/plugins/redmine_pi_board`,
then in `redmine/`:

```bash
mise use ruby@4.0.10
cp ../infrastructure/dev/database.yml config/database.yml   # before bundle install
bundle install
bin/rails db:create db:migrate redmine:plugins:migrate
bin/rails redmine:load_default_data REDMINE_LANG=en
bin/rails db:test:prepare
bin/rails server
```

## Where code goes {#sec-dev-layout}

| Path | Contents |
|:---|:---|
| `init.rb` | registration, project module, permissions, menu, settings defaults; hooks on `Issue` and `IssueRelation` |
| `config/routes.rb` | resourceful routes of the board's resources |
| `config/locales/en.yml` | every user-visible text |
| `app/controllers` | one controller per resource (cards, their place and dependencies, tasks, PI-Features, their PI, breakdowns, capacities, absences, spillovers, summary) on `PiBoardBaseController` |
| `app/helpers/pi_board_data_helper.rb` | the board as data for the browser |
| `app/services` | logic: context, grid, loads, forecast, dependency levels, plan check, write paths, state |
| `app/models` | own tables: `PiBoardCapacity`, `PiBoardChange` |
| `app/jobs` | `PiBoardPrerenderJob` |
| `app/channels` | Action Cable connection and channel for live updates |
| `assets/javascripts`, `assets/stylesheets` | the board's scripts and its stylesheet |
| `test/unit`, `test/functional`, `test/integration`, `test/system`, `test/load` | tests |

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
  B[Browser: pi_board_grid.js, pi_board_render.js] -- "GET data (version)" --> C[ProgramBoardsController]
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

Main services:

- **`PiBoardContext`** (board context): the PIs and iterations
  (`PiBoardCalendar`), teams and people (`PiBoardTeams`), trackers and field
  values (`PiBoardFieldValues`) of a project. All mapping of the settings
  lives here, so the rest of the plugin does not know whether teams are a
  field or subprojects, or whether iterations are target versions or custom
  fields.
- **`PiBoardGrid`**: the cards of one PI grouped into cells; read from
  Redmine each time it is built. **`PiBoardScope`**: which projects, issues
  and members a board covers.
- **`PiBoardLoads`**, **`PiBoardCapacities`**, **`PiBoardAbsences`**,
  **`PiBoardHolidays`**: load against capacity.
- **`PiBoardForecast`**, **`PiBoardDependencies`**,
  **`PiBoardDependencyLevels`**: forecast and the three levels, shared by
  cards, lines and plan check.
- **`PiBoardPlanCheck`**, **`PiBoardBacklog`**, **`PiBoardFeatures`**,
  **`PiBoardBreakdown`**, **`PiBoardSpillovers`**, **`PiBoardSummary`**,
  **`PiBoardMilestones`**: the panels and pages.
- **Write path**: `PiBoardIssueUpdater` (every change of an existing
  issue: permission check, overwrite protection with `lock_version`,
  Redmine's validation errors returned), `PiBoardTaskCreator` and
  `PiBoardFeatureCreator` with `PiBoardIssueBuilder` (new issues as
  Redmine's "New issue" form sets them up), `PiBoardDependencyUpdater`
  (relations), `PiBoardFollowUp` (carry-over as follow-up). Carry-over and
  the proposals (`PiBoardPlanner`, `PiBoardFixProposals`, `PiBoardPlanProposals`) apply through this
  path; there is no second one.
- **`PiBoardPermissions`**: who may do what; the data the browser gets
  contains a URL only for actions the user may take.

### The four interfaces {#sec-dev-interfaces}

The plugin was built by two developers along a layer split: board and
interaction (grid, cards, drag and drop, forms) and engine (configuration,
calculations, rules, review pages). Four interfaces connect them and change
only after both agree:

1. **Board context**: for a project and PI, the iterations (dates, lock
   state), teams and configured trackers (`PiBoardContext`).
2. **Card payload**: issue number, subject, estimate, remaining estimate,
   assignee, status, feature, color and warnings of a card; the engine fills
   warnings and cell loads.
3. **Write path**: the single updater for every issue change of the board
   (permission check, concurrent-update detection, Redmine's validation
   errors).
4. **Save responses**: every save returns the affected cards, cell loads and
   updated findings.

### Drawing, state and refresh {#sec-dev-state}

The grid is drawn in the browser. The server sends the board as data
(`PiBoardDataHelper`, in the page and as the answer to a refresh);
`pi_board_render.js` turns data into elements and `pi_board_grid.js` draws
the grid and, after a change, updates only the cards, cells and loads that
changed. After every drawing `#pi-board` fires `pi-board:rendered` with the
data in `event.detail.data`; the other scripts listen for it. Text from users
goes into the page as text (`textContent`), never as HTML.

Every change to an issue or relation, on the board or anywhere in Redmine,
is logged in `pi_board_changes` with a number: only which issue changed and
when, never its content, and only for a day. Each Redmine process keeps the
state of each board view (`PiBoardState`, `PiBoardStateStore`), separately
for each view, language and set of permissions. A board tells the server the
version it shows; the server applies the changes logged since then, rebuilds
only the cards they affect (with the lanes, cells and dependency partners
they depend on) and sends just those parts. `PiBoardPrerenderJob` does this
right after a change for the views open recently.

Redmine stays the only place of the plan, so the server rebuilds the whole
board whenever it cannot be sure an update is right: when the logged changes
do not explain every card and dependency that changed, when anything but
cards and dependencies changed (iterations, lanes, PI-Features, capacities,
absences), when the rows would change, when a change affects much of the
board, before the PI starts, and at least every five minutes.
`test/functional/program_boards_state_equivalence_test.rb` checks with random
changes that an update by changes gives the same as a full build
(`PI_BOARD_EQUIVALENCE_SEEDS=1..50` for a longer search).

### Live updates {#sec-dev-live}

After an issue or relation change is committed, the hooks in `init.rb` log
the change, tell the open boards over Action Cable (`PiBoardLiveUpdates`,
`PiBoardChannel`, while live updates are on) and start the pre-render. A
message only says that something changed; each board waits a random moment
of up to half a second and then refreshes with its own permissions. A user
may listen only to a project whose board they may view.

## Tests {#sec-dev-tests}

Run in `redmine/`:

| Task | Command |
|:---|:---|
| All plugin tests | `bin/rails test plugins/redmine_pi_board/test` |
| One file | `bin/rails test plugins/redmine_pi_board/test/functional/<file>_test.rb` |
| Browser tests | `bin/rails test plugins/redmine_pi_board/test/system` (Chrome; `GOOGLE_CHROME_OPTS_ARGS=headless=new` without a window) |
| Ruby style | `bundle exec rubocop -c plugins/redmine_pi_board/.rubocop.yml plugins/redmine_pi_board` |
| Script style | in the plugin folder: `npm ci` once, then `npm run lint` |

/// caption | <
    attrs: {id: tbl-dev-tests}
Test commands
///

Behaviour in the browser is tested in `test/system`; what the data contains
in `test/functional`. CI runs the tests on `redmine:7.0.2` with
`postgres:17`, the browser tests, RuboCop, ESLint and the commit message
check. Node.js is needed only for linting.

## Load test {#sec-dev-loadtest}

From the plugin folder, with k6 installed:

```bash
LOAD_PASSWORD=... BASIC_AUTH=user:password test/load/run.sh
```

It seeds two boards on the test server (`rake
redmine:pi_board:load_test:seed` in the Redmine container, over SSH): the
projects `pi-board-load-760` and `pi-board-load-2250`, the users
`pi-load-01` to `pi-load-25`, a role and four team values, touching nothing
else; `rake redmine:pi_board:load_test:remove` removes them. It then runs
`test/load/board.js` for each size, once with polling and once with live
updates, 10 minutes each. `test/load/run.sh 760` runs one size, `SEED=0`
skips seeding; `BASE_URL`, `SSH_HOST` and `CONTAINER` point it at another
Redmine. k6 checks the limits of [Size and speed](administration.md#sec-size), lists what missed its limit, and
writes the full results to `test/load/results/`. Record the numbers in
[Size and speed](administration.md#sec-size).

## Contributing {#sec-dev-contrib}

- **Commits**: Conventional Commits, `<type>(<scope>): <summary in lower
  case>`, types `feat`, `fix`, `test`, `docs`, `refactor`, `perf`, `ci`,
  `chore`, scope = story ID, e.g. `feat(pb-302): move card to another
  iteration`. No attribution lines. One logical step per commit, tests green
  on every commit. The pipeline job `commit-messages` fails on any other
  form.
- **Branches**: one per story from an up-to-date `main`, e.g.
  `pb-302-move-card`. Run all plugin tests before pushing. Merge request into
  `main`, titled like the story's commit, description: what changed and how
  to test it. Green pipeline; the other developer reviews; merge only after
  review. The manual job `deploy-test` puts a branch on the test server.
- **Definition of Done**: acceptance criteria met and covered by tests; all
  user texts in `en.yml`; `README.md` updated if installation, settings or
  behaviour changed, `CONTRIBUTING.md` if the way of working changed;
  reviewed and merged.

- **AI coding assistants** follow `AGENTS.md` in the repository; Claude Code
  reads it through `CLAUDE.md` and gets shared settings and a lint hook from
  `.claude/` (`CONTRIBUTING.md`, "AI-assisted development"). Their changes go
  through the same tests, review and Definition of Done.

## Release process {#sec-dev-release}

Versions follow SemVer. Tags are `vX.Y.Z` and must match `version` in
`init.rb`. Every merge to `main` is deployed to the test server, every tag to
the demo server. Releases are agreed between both developers.

```bash
git switch main && git pull
git cliff --bumped-version                 # next version
# set version 'X.Y.Z' in init.rb
git cliff --bump -o CHANGELOG.md
git add init.rb CHANGELOG.md
git commit -m "chore(release): prepare for vX.Y.Z"   # exact wording: skipped in the changelog
git tag -a vX.Y.Z -m "vX.Y.Z"
git push && git push origin vX.Y.Z
```

The pipeline of the tag creates the GitLab release (job `release`) with the
version's section of `CHANGELOG.md` as notes. It fails if `CHANGELOG.md` does
not start with the tagged version, so never tag without the release commit.

## The user guide {#sec-dev-guide}

This guide is written in plain Markdown in the repository's `docs/` folder
and built with [Zensical](https://zensical.org); `CONTRIBUTING.md` has the
commands. It was written in Quarto first and moved to Zensical in November
2026 because:

- **Plain Markdown.** The pages are ordinary Markdown files that also read
  well in the repository. Contributors need no knowledge of a framework or
  template language to fix a sentence or add a screenshot.
- **Little tooling.** Everything is in one file, `zensical.toml`. Search,
  light and dark mode and copy buttons on code are built in. The pipeline
  needs one `pip install` and builds the site in under a second.
- **Maintained.** Zensical is MIT-licensed and is the successor of Material
  for MkDocs, from the same team. Material for MkDocs reaches end of life on
  5 May 2027, and MkDocs itself has had no release since 2024.

Also considered: Jekyll with Just the Docs (Ruby-native, but no release
since January 2025 and nothing confirmed it works on Ruby 4.0), Quarto (a
heavy toolchain with its own Markdown dialect), Hugo (it would tie the guide
to a third-party theme) and Docusaurus (it would add a React and Node
stack). Zensical is still in beta (0.1, since 5 November 2026), so its
version is pinned.

