# Administration

## Requirements {#sec-requirements}

- Redmine 7.0 with Ruby 3.3, 3.4 or 4.0 and PostgreSQL (built and tested on
  Redmine 7.0.4, Rails 8.1 and PostgreSQL 17). MySQL 8.4 is tested as well but
  not promised yet.
- No additional gem, service or network access. The plugin makes no external
  requests; all data stays in Redmine's database.
- A browser with JavaScript; the board says "The program board needs
  JavaScript." otherwise.
- The plugin's texts are in English and German; users with another language
  see them in English.
- Optional: the plugin Additional Tags, for tags on cards.

## Installation {#sec-install}

```bash
cd /path/to/redmine/plugins
git clone <repository URL> redmine_pi_board   # the folder name must be redmine_pi_board
cd ..
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
```

Restart Redmine. Then:

1. Under Administration → Plugins → PI Board → **Configure**, set
   the trackers and fields ([Plugin settings](#sec-settings)).
2. Enable the module **Program board** in the Agile Release Train's parent
   project. Its active subprojects need no module of their
   own.
3. Grant the permissions under Administration → Roles and permissions
   ([Permissions of the plugin](permissions.md#sec-plugin-permissions)).

![Project settings fieldset Modules with Program board checked among Issue tracking, Wiki, Time tracking, News, Calendar and Gantt.](img/project-modules.png)
/// caption
    attrs: {id: fig-modules}
The module Program board in the project settings.
///

Until at least one feature tracker and one task tracker are chosen, the board
shows "The program board is not configured yet:" with the missing settings,
and for administrators a link to the plugin settings.

## Plugin settings {#sec-settings}

The settings are global: every project with the module uses the same
configuration. This fits one Agile Release Train per Redmine; separate
configurations per project are not supported yet. A configuration gap, such
as a field that is not enabled for all trackers or projects, is listed on
the board under "The program board is not configured yet:". The settings
page itself warns, next to the setting concerned, about a team of a person
that matches no team, an absence project without an absence tracker and
lines that are no holiday. The screenshots show an example configuration:
the PI is kept in the list fields "PI Year", "PI" and "PI Iteration", the
versions only give the iteration dates (*Calendar*: **Versions**).

### Trackers {#sec-settings-trackers}

Give each tracker at most one role:

- **Feature trackers**: their issues are PI-Features and the parents of
  tasks;
- **Task trackers**: their issues are the cards;
- **Absence trackers**: their issues are absences; as a tracker has one role
  only, an absence is never a card;
- **Not on the board**: the board ignores the tracker.

![Settings fieldset Trackers with a table of trackers and radio buttons for Not on the board, Feature trackers, Task trackers and Absence trackers.](img/settings-trackers.png)
/// caption
    attrs: {id: fig-settings-trackers}
Trackers: PI Feature is the feature tracker; Story, Spike, Bug and one more tracker are task trackers; Absence is the absence tracker.
///

### PIs and iterations {#sec-settings-iterations}

![Settings fieldset PIs and iterations with the iteration name pattern, an empty iteration start date field, Iteration of a task set to Custom fields, Iteration field PI Iteration, and start dates for 2026-PI4 to 2027-PI2.](img/settings-iterations.png)
/// caption
    attrs: {id: fig-settings-iterations}
PIs and iterations, with the iteration of a task kept in custom fields and a start date per PI.
///

| Setting | Meaning |
|:---|:---|
| Calendar | Where the PIs and iterations and their dates come from. **Versions** (default): the versions described by the next settings. **In the plugin**: the [PI Board calendar](#sec-calendar) under *Administration*, for installations whose versions are releases; it needs *Iteration of a task* set to **Custom fields**. In the plugin's calendar an iteration without a start date starts the day after the previous iteration ends, and an iteration is open unless it is locked. |
| Iteration name pattern | Versions calendar only. A regular expression with the named groups `pi` and `iteration`. Empty means the default, `\A(?<pi>\d{4}-PI\d+)-I(?<iteration>\d+)\z`, which matches names such as `2026-PI4-I2`. An invalid pattern is reported. |
| Iteration start date field | Versions calendar only. Optional date custom field on versions. Without it an iteration starts on the day after the previous iteration ends. |
| Iteration of a task | **Target version** (default): a task's iteration is its target version, so the task trackers need the target version enabled. **Custom fields**: a task's iteration is its PI (and PI year) field plus the iteration field; a move writes these fields and leaves the target version alone. The calendar then only defines the iterations and their dates. |
| Iteration field | With custom fields: a list or integer issue custom field with the number of the iteration in its PI, e.g. 2 for `2026-PI4-I2`. |
| Start date (per PI) | Versions calendar only. The start of the first iteration of each PI. |

/// caption | <
    attrs: {id: tbl-settings-iterations}
Settings for PIs and iterations
///

If several versions have the same iteration name, the project's own version
is used, otherwise the oldest one. Locked and closed versions are locked
iterations.

### PI Board calendar {#sec-calendar}

Where versions are releases, such as "Product v1.0", the iterations come from
the plugin's own calendar instead: choose **In the plugin** under *Calendar*
and **Custom fields** under *Iteration of a task*. Administrators maintain the
calendar under *Administration › PI Board calendar*, one row per iteration:

| Field | Meaning |
|:---|:---|
| PI | The PI as its issues name it: the value of the PI field, or with a PI year field `<year>-PI<number>`, for example `2026-PI4`. |
| Iteration number | The iteration's number in its PI, as the iteration field holds it. The board names the iteration `<PI>-I<number>`, for example `2026-PI4-I2`. |
| Start date | Optional. **Default: the day after the previous iteration ends**, also for the first iteration of a PI after the PI before it. |
| End date | The last day of the iteration. |
| Locked | **Default: open.** A locked iteration takes no more cards, as a locked version does. |

/// caption | <
    attrs: {id: tbl-settings-calendar}
Fields of an iteration in the PI Board calendar
///

The PIs are ordered by the end of their last iteration. Deleting an iteration
removes the capacities entered for it; the issues keep their field values.

### Teams {#sec-settings-teams}

![Settings fieldset Teams with Team source Custom field selected, Team field Team and Team of a person Team.](img/settings-teams.png)
/// caption
    attrs: {id: fig-settings-teams}
Teams: the team is the issue field Team, and a person's team the user field Team.
///

| Setting | Meaning |
|:---|:---|
| Team source | **Custom field** (default, recommended): every value of the team field is a team. **Subprojects**: every active direct subproject of the board's project is a team, including the projects below it. |
| Team field | List-type issue custom field. It must be enabled for all task trackers and all projects of the board. |
| Team of a person | Optional list-type user custom field with a single value, set on each user's account. Its values must be named like the teams; people whose value is no team, or who have none, are grouped under "No team", and the settings page lists such values as a warning. With this setting the board offers the People view. |

/// caption | <
    attrs: {id: tbl-settings-teams}
Settings for teams
///

With **Subprojects**, moving a card to another team changes the issue's
project. The iterations must then be shared with the subprojects, the task
trackers enabled in each of them, and cross-project subtasks allowed
(Administration → Settings → Issue tracking); otherwise the board refuses the
move instead of letting Redmine drop the iteration, tracker or feature.

### Absences {#sec-settings-absences}

**Absence project**: the project in which the board creates new absences. An
absence tracker must be enabled in it; if several are, new absences get the
first one. Existing absences may be in any project.

![Settings fieldset Absences with the Absence project selector set to Absences.](img/settings-absences.png)
/// caption
    attrs: {id: fig-settings-absences}
Absences: new absences are created in the project "Absences".
///

### Public holidays {#sec-settings-holidays}

**Use public holidays** (off by default) switches holidays on for every
project. **Holidays** has one holiday per line:

- `MM-DD name`: every year on that day, e.g. `08-01 Swiss National Day`;
- `easter+N name`: N days after Easter Sunday, or before with a minus, e.g.
  `easter+39 Ascension Day`, `easter-2 Good Friday`;
- `YYYY-MM-DD name`: on that day only, e.g. `2027-12-24 Christmas Eve`.

The list starts with the holidays most Swiss cantons share (New Year's Day,
Berchtold's Day, Good Friday, Easter Monday, Ascension Day, Whit Monday,
Swiss National Day, Christmas Day, St Stephen's Day). An empty list brings
these back. The page shows this year's dates and names any line it cannot
read. The list holds for the whole Redmine. Issues are never changed, and
turning the setting off undoes it all.

![Settings fieldset Public holidays with Use public holidays checked, a text area with nine holiday lines and the resulting dates for 2026.](img/settings-holidays.png)
/// caption
    attrs: {id: fig-settings-holidays}
Public holidays with the Swiss default list and this year's dates.
///

### Custom fields {#sec-settings-fields}

![Settings fieldset Custom fields with PI field PI, PI year field PI Year, Remaining estimate field, empty Feature estimate and Feature priority fields, Overlap field May overlap, Rank field Rank and Hours per day 8.](img/settings-fields.png)
/// caption
    attrs: {id: fig-settings-fields}
Custom fields of the example configuration.
///

| Setting | Meaning |
|:---|:---|
| PI field | Text or list issue custom field with the PI of a feature, e.g. `2026-PI4`. Enabled for all feature trackers (with iterations in custom fields also for all task trackers). |
| PI year field | Optional. With it, the PI field holds only the PI's number, and the PI is named `<year>-PI<number>`. |
| Remaining estimate field | Where a task's remaining estimate comes from: *None* (default), *Redmine estimated remaining time (built-in)*, which is the estimated time less the % done and follows the status where Redmine sets the % done by status (the board shows it but does not change it), or a numeric issue custom field of the tasks in the same unit as the estimated time. A float field is best: an integer field takes whole hours only, so 0.33 days are refused. Needed for the spillover review and carry-over. |
| Feature estimate field | Where the estimate of a PI-Feature comes from: *Redmine estimated time (built-in)* (default), the feature's own estimated time converted to days with *Hours per day*, or a numeric issue custom field that holds the estimate in days and is not converted. The board reads it, and writes it only when a PI-Feature is created on the board with an estimate ([Add and remove the features of a PI](planning.md#sec-pi-scope)). |
| Feature priority field | Where the priority of a PI-Feature comes from, for sorting and filtering the PI-Features tab ([Sort, group and filter the features](board.md#sec-features-sort)): *Redmine priority (built-in)* (default) or a list or integer issue custom field. List: the first value is the highest; integer: the smallest number. The board only reads it. |
| Overlap field | Optional boolean field of the tasks: a task with it set may run on into the next iteration. |
| Rank field | Optional float field that orders the cards in a cell and the features in the PI backlog. Enabled for all task and feature trackers. Without it cards are ordered by priority and issue number and cannot be reordered. |
| Hours per day | Converts Redmine's estimated time and the remaining estimate to days (default 8): the hours of estimated effort in one day, the same for everyone. Enter 1 if the teams type days into the estimated time. It applies to the board and to the page and form of the issues in projects with a board ([Estimates on an issue](#sec-issue-estimates)). Part-time work and maintenance belong in the capacities, not here ([Capacity](capacity.md#sec-capacity-table)). |

/// caption | <
    attrs: {id: tbl-settings-fields}
Custom field settings
///

Every field must be enabled for the trackers named and for all projects of
the board; the board lists any gap as a configuration problem.

Redmine can show a custom field to some roles only (*Visible* in the field's
own settings). The board keeps to it: whoever may not see a field sees the
board as if the field were empty, for example every task under "No team" if it
is the team field. That also holds for the fields of versions (*Iteration start
date field*, *Release type field*), for which the roles in the project of the
version count, and for *Team of a person*, which Redmine shows to
administrators only if it is not visible. The settings page names such fields
and what the others miss. Make the fields of the board visible to everybody who
plans with it.

!!! note "Priorities set on PI-Features"
    By default Redmine calculates the priority of a parent issue from its
    open subtasks, so a PI-Feature takes the highest priority of its open
    tasks and a priority set on the feature itself is overwritten. To set
    the priority of PI-Features by hand, choose *Independent of subtasks* for
    **Priority** under *Administration › Settings › Issue tracking ›
    Parent tasks attributes*.

### Estimates on an issue {#sec-issue-estimates}

In a project with the module *Program board*, and in its subprojects, Redmine's
own page of an issue shows the estimates in days, written as on the board
("0.5 d"), and the forms *New issue* and *Edit* take them in days:

| Value | On the page | In the form |
|:---|:---|:---|
| Estimated time, with the total of the subtasks | days | days |
| The remaining estimate field of the settings | days | days |
| Both in the lists of subtasks and related issues, and in the history | days | – |
| Feature estimate field | as entered: it is in days already | as entered |
| Spent time and *Log time* | hours | hours |

/// caption | <
    attrs: {id: tbl-issue-estimates}
Units on the page and in the form of an issue
///

Everybody sees the same unit there, also people who may not see the board. Issues
of other projects keep their hours. Redmine stores hours as before: an estimate
that nobody changes keeps its exact value, and issue lists, bulk edit, reports,
exports, mails and the API show and take hours. If you change *Hours per day*, the
stored hours stay, and the days shown change, on the board and on the issues.

The days are numbers such as "2", "1.5" or "0,5", as on the board; Redmine's
notation for hours ("2h30", "1:30") is refused there. The bulk edit form says
that it takes hours. Without JavaScript the form is Redmine's own and takes hours.

### Milestones {#sec-settings-milestones}

**Release type field**: an optional list custom field of versions.
**Release types**: the values of that field that mark a release; choose the
field and save to see its values. A version with one of these values and a
due date is a milestone.

![Settings fieldset Milestones with an empty Release type field selector and the note Choose the field and save to see its values.](img/settings-milestones.png)
/// caption
    attrs: {id: fig-settings-milestones}
Milestones (not configured in the example configuration).
///

### PI summary {#sec-settings-summary}

**What the statuses of PI-Features mean** on the [PI summary](summary.md), one
choice for each status:

- **Automatic** (default): the PI-Feature is completed when it or all its tasks
  are closed, otherwise planned. So a PI-Feature that is being worked on is
  shown as planned, with its progress.
- **Planned** or **Completed**: the status decides, whatever its tasks say.
  Choose **Completed** for statuses that mean done but are not closed in
  Redmine, such as "Implemented" or "Release".
- **Not shown**: PI-Features with this status are left out, and a line below the
  summary counts them. This suits ideas nobody has agreed on yet, and
  "Rejected", which is closed and would count as completed.

![Settings fieldset PI summary: a table of all statuses with the choices Automatic, Planned, Completed and Not shown; Rejected is not shown, all others are automatic.](img/settings-summary.png)
/// caption
    attrs: {id: fig-settings-summary}
PI summary: what the statuses of PI-Features mean.
///

### Carrying over spillovers {#sec-settings-carryover}

**Carry-over mode**: **Move the task to the next iteration (default)** or
**Create a follow-up task in the next iteration and close the task**
([Carry over](spillovers.md#sec-carryover)). **Status of a task with a follow-up**: the closed status
the original task gets in the follow-up mode; needed for that mode.

![Settings fieldset Carrying over spillovers with the two carry-over modes and the selector Status of a task with a follow-up.](img/settings-carry-over.png)
/// caption
    attrs: {id: fig-settings-carryover}
Carrying over spillovers.
///

### Board {#sec-settings-board}

| Setting | Meaning |
|:---|:---|
| Refresh interval (seconds) | How often an open board checks for changes while no live updates bring them (default 2). 0 turns it off; the minimum is 2 seconds. |
| Live updates over websockets | Every open board shows a change within about a second. On by default, except when Redmine runs on Passenger ([Live updates over websockets](#sec-websockets)). |
| Dependency relation type | "Precedes / follows" (default) or "Blocks / blocked by" ([Dependencies](dependencies.md)). |

/// caption | <
    attrs: {id: tbl-settings-board}
Board settings
///

![Settings fieldset Board with Refresh interval 2, ticked Live updates over websockets and the Dependency relation type Precedes / follows.](img/settings-board.png)
/// caption
    attrs: {id: fig-settings-board}
Board settings.
///

## Recommended settings {#sec-tuning}

All our recommendations for a fast board are here. A new installation already has
the recommended settings of the plugin, except on Passenger, where live updates
start switched off. Those of the server concern all of Redmine, and the board
works without them too.

| Recommendation | What it improves | Where to set it | How to check it |
|:---|:---|:---|:---|
| **Switch live updates on** | Others see a change after about a quarter of a second, and open boards hardly ask the server any more. | Plugin: [Board](#sec-settings-board). No reverse proxy is needed. If there is one, it must let websockets through, and Passenger needs a setting of its own ([Live updates over websockets](#sec-websockets)). | Leave an open board alone: the time after *Last updated* changes only every 15 seconds. If it changes every 2 seconds, the websocket does not get through. |
| **Refresh interval of 2 seconds** | Where live updates do not get through, others see a change within about 2 seconds. With a longer interval they wait longer. | Plugin: [Board](#sec-settings-board) | With live updates off, the time after *Last updated* changes every 2 seconds. |
| **Let people who plan together see the same issues** | The server works a change out once for all who see the same, but once more for everybody who sees only their own issues (see the note below). | Redmine: Administration → Roles and permissions, **Issues visibility** | Their role has *All issues* or *All non private issues*. |
| **Two Redmine processes** | Redmine starts with one, which uses one processor core. A second one answers while the first is busy; two fit a server with two processor cores. With one core, one process is enough as long as live updates are on. More than two do not make the board faster. They are worth it only if many people use other parts of Redmine at the same time (Puma's general advice is one per core). | Server: `WEB_CONCURRENCY=2` | Redmine's log says `Workers: 2` when it starts. |
| **YJIT**, Ruby's just-in-time compiler, if there is memory to spare | Every answer takes about a sixth less time. Each process needs about 420 instead of 320 MB. | Server: `RUBY_YJIT_ENABLE=1` | `ruby -v` shows `+YJIT`. |
| **jemalloc**, another memory allocator, if memory is short | Redmine needs about a fifth less memory and is as fast as before. | Server: an image of your own, see below | The command below prints `jemalloc`. |

/// caption | <
    attrs: {id: tbl-recommended}
Recommended settings
///

The numbers are from our load test: 25 people who plan at the same time on 760
cards. They kept less than one processor core busy, so more processors bring little.
Leave the number of threads and the settings of Ruby's garbage collector as they
are: other values brought nothing.

With Redmine's Docker image, the settings of the server are environment variables:

```yaml
# compose.yaml (excerpt)
services:
  redmine:
    image: redmine:7.0.4
    environment:
      WEB_CONCURRENCY: "2"
      RUBY_YJIT_ENABLE: "1"
```

After `docker compose up -d`, these commands show what is active:

```bash
docker compose logs redmine | grep Workers
docker compose exec redmine ruby -v
docker compose exec redmine ruby -e 'puts File.read("/proc/self/maps")[/jemalloc/] || "not loaded"'
```

Without Docker, set the variables where Redmine is started, for example in its
systemd service.

Redmine's image does not have jemalloc. This Dockerfile adds it:

```dockerfile
FROM redmine:7.0.4
RUN apt-get update && apt-get install -y --no-install-recommends libjemalloc2 \
    && rm -rf /var/lib/apt/lists/* \
    && ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 /usr/local/lib/libjemalloc.so
ENV LD_PRELOAD=/usr/local/lib/libjemalloc.so
```

If you do not want an image of your own, `MALLOC_ARENA_MAX: "2"` in the
environment saves about 8 %.

!!! note "After an update from version 2.1.0 or older"

    An update never changes saved settings. The refresh interval stays at 30
    seconds unless you changed it, and live updates stay as they were: set both
    once by hand. Then reload every board that was open during the update. Boards
    opened with a later version do that by themselves. If you used the setting
    *Speed up Ruby (YJIT)* of version 2.0.0 or older, set `RUBY_YJIT_ENABLE`
    instead: YJIT belongs to all of Redmine and not to one plugin.

### What the server keeps in memory {#sec-memory}

The board is drawn in the browser from data the server sends. After a change,
every open board gets what differs from what it shows and redraws only that.
Each Redmine process keeps the current state of each open board view in memory
(at most 20 states, about 3 MB each at 760 cards and 7 MB at 2,250; the least
recently used are dropped) and updates it by changes. People who see the same
share a state, whatever they filter. Nothing needs to be set up for this.
Pages and data are sent compressed (gzip).

!!! note "Roles that see only their own issues"

    Under a role with the issues visibility *Issues created by or assigned to the
    user*, nobody sees the same as somebody else, so each person needs a state.
    Where absences are set up, the same goes for a role with *Edit own issues* but
    without *Edit issues*. If more than 20 of them have a board open, a state is
    dropped before it is used again, and after each change the server works the
    board out in full for each of them, which takes it about ten times as long.
    More Redmine processes do not help, as each of them serves everybody. Better
    let people who plan together see all issues, or all but private ones.

## Live updates over websockets {#sec-websockets}

The plugin brings its own websocket server, Rails' Action Cable at
`/pi_board/cable` (below Redmine's sub-path if it has one). It needs no new
gem, no Redis and no other service: with PostgreSQL it uses the database's
LISTEN/NOTIFY, which reaches every Redmine process; with another database
the messages reach only the boards served by the same process, so all boards
keep polling as well. A message brings what changed to the people who see the
same on the board, after a look at whether they still may. Everybody else's board
is told that something changed and loads it with its user's permissions. While
its websocket is open, a board asks by itself at most every 15 seconds. When the
websocket cannot connect or drops, the board polls at the refresh interval: nothing is lost and the user
sees no error. The same goes for a restart of PostgreSQL: the websockets close,
and the boards connect again by themselves.

What the server must allow:

- **Application server:** Puma (the official Redmine Docker image) works as
  it is. Passenger needs `passenger_force_max_concurrent_requests_per_process
  0`, otherwise every open board holds a Redmine process. Unicorn has not
  been tried.
- **Reverse proxy:** none is needed: the browser can talk to Puma directly. If
  there is one, it must pass websocket upgrades and keep the original `Host`
  header and `X-Forwarded-Proto`. Caddy does this by itself. nginx needs the
  following in the location of Redmine:

  ```nginx
  proxy_http_version 1.1;
  proxy_set_header Upgrade $http_upgrade;
  proxy_set_header Connection "upgrade";
  ```

  Apache 2.4.47+ needs `upgrade=websocket` on its `ProxyPass` (older
  versions mod_proxy_wstunnel).
- **Firewalls and VPNs** that cut long-lived connections only cause
  reconnects.
- **PgBouncer** between Redmine and PostgreSQL must pool by session. In its
  transaction mode it does not pass LISTEN: the boards then hear of nothing and
  learn of a change only at their own check. Switch live updates off there.

Without these, the connection fails quietly and the boards keep polling.
Only Passenger with its default settings degrades Redmine instead. There live
updates are off until you switch them on.

## Size and speed {#sec-size}

The board is measured at the size it was designed for before each release with the
load test ([Load test](developers.md#sec-dev-loadtest)): about 760 cards in 5 iterations and the worst
case of 2,250 cards in 6 iterations, 25 people in 4 teams, 10 of them moving
cards and 25 viewing at the same time. The limits, at the 75th percentile
like Google's Core Web Vitals: the board opens within 2.5 s (760 cards) or 4 s
(2,250), a drop reacts within 200 ms, a move is saved and a refresh with
changes arrives within 1 s, with live updates another board shows a change
within 2 s, and under 1 % of requests fail.

![Load board with team Load A, lanes Load Person 01 and 02, five cards per cell and links such as plus 7 more, 7 warnings.](img/board-760-cards.png)
/// caption
    attrs: {id: fig-board-760}
The 760-card load board (2027-PI1) in the Cards level with five cards per cell.
///

Polling, measured on 22.11.2026 on a test server (4 vCPU, 8 GB, Redmine's
Docker image with one Puma process, YJIT off, PostgreSQL 17), 75th
percentile, 95th in brackets:

| Board | Open (server) | Open (browser) | Drop | Save a move | Refresh with changes | Failed |
|:---|---:|---:|---:|---:|---:|---:|
| 760 cards | 0.39 s (0.59) | 0.32 s (0.41) | 16 ms | 0.17 s (0.35) | 0.40 s (0.57) | 0 % |
| 2,250 cards | 0.80 s (1.5) | 0.52 s (0.57) | 16 ms | 0.17 s (0.49) | 0.57 s (1.2) | 0 % |

/// caption | <
    attrs: {id: tbl-speed-polling}
Measured speed with polling
///

Live updates, measured on 26.11.2026 on the same server with one Puma worker
per core (`WEB_CONCURRENCY=auto`, 4 workers) and YJIT, every viewer's board
refreshing after each change:

| Board | Open (server) | Open (browser) | Drop | Save a move | Refresh with changes | Shown on another board | Failed |
|:---|---:|---:|---:|---:|---:|---:|---:|
| 760 cards | 0.47 s (1.4) | 0.77 s (1.7) | 16 ms | 0.18 s (0.37) | 0.47 s (0.64) | 1.2 s (2.1) | 0 % |
| 2,250 cards | 0.54 s (1.2) | 0.49 s (0.67) | 16 ms | 0.15 s (0.48) | 0.72 s (1.0) | 1.2 s (1.4) | 0 % |

/// caption | <
    attrs: {id: tbl-speed-live}
Measured speed with live updates
///

Both boards meet every limit. When this was measured, live updates only told
every board to ask. In a single Redmine process without YJIT these refreshes
queued (760 cards: a move shown on another board after 2.6 s; 2,250 cards:
4.1 s). Now a change is worked out once for everybody who sees the same. The data of 2,250 cards with the panels is about 1.7 MB, sent
compressed as 0.11 MB.

A second scenario is PI Planning itself: 25 people have the board of 760 cards
open and all of them change the plan for five minutes, about 1,000 changes in
all. They break down the same PI-Features together, give tasks a person and an
iteration, and move cards. Measured on 28.12.2026 on the same server with four
Puma workers and YJIT, 75th percentile, 95th in brackets:

| | Live updates | Check every 2 seconds | Limit |
|:---|---:|---:|---:|
| A new task shows on another board | 0.25 s (0.35) | 1.6 s (2.1) | 2 s |
| The board reacts to a drop | 12 ms (18) | 7 ms (15) | 200 ms |
| Save a new task | 0.17 s (0.21) | 0.15 s (0.30) | 1 s |
| Save a person or an iteration | 0.12 s (0.15) | 0.11 s (0.15) | 1 s |
| Save a move | 0.12 s (0.16) | 0.11 s (0.16) | 1 s |
| Refresh with changes | 0.10 s (0.17) | 0.10 s (0.16) | 1 s |

/// caption | <
    attrs: {id: tbl-speed-planning}
Measured speed when 25 people plan at the same time
///

No request failed, and no change was refused or lost.

## Uninstall {#sec-uninstall}

```bash
bundle exec rake redmine:plugins:migrate NAME=redmine_pi_board VERSION=0 RAILS_ENV=production
rm -rf plugins/redmine_pi_board
```

Restart Redmine. Installing or removing the plugin never changes or deletes
an issue: the board works on ordinary Redmine issues, and the migrations touch
only the plugin's own tables (`pi_board_capacities`, `pi_board_changes`,
`pi_board_iterations`). Uninstalling removes the capacities and the plugin's
calendar.
