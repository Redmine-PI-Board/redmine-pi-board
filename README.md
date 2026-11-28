# Redmine PI Board

A program board for Redmine 7: PI Planning and Iteration Planning as the
Scaled Agile Framework (SAFe®) describes them, on ordinary Redmine issues.

## User guide

The user guide, for the people who plan with the board, for administrators and
for developers, is in [docs/](docs/index.md). GitLab Pages publishes it from
`main` and from every release tag (job `pages` in `.gitlab-ci.yml`); the
project's **Deploy → Pages** shows its address.

To preview it while you edit it (Python 3.11 or newer):

    pip install zensical==0.1.3
    zensical serve      # http://localhost:8000, reloads on every save

`zensical build --strict` builds it into `public/` and fails on a broken link
or a missing image, as the pipeline does.

### Why Zensical

The guide was written in Quarto first. We moved it to
[Zensical](https://zensical.org) in November 2026 because:

- **Plain Markdown.** The pages in `docs/` are ordinary Markdown files that
  also read well on GitLab. Contributors need no knowledge of a framework or
  template language to fix a sentence or add a screenshot.
- **Little tooling.** Everything is in one file, `zensical.toml`. Search, light
  and dark mode and copy buttons on code are built in. The pipeline needs one
  `pip install`, builds the site in under a second, and runs next to the
  tests, so it doesn't make the pipeline slower.
- **Maintained.** Zensical is MIT-licensed and is the successor of Material
  for MkDocs, from the same team. Material for MkDocs reaches end of life on
  5 May 2027, and MkDocs itself has had no release since 2024.

We also considered:

- **Jekyll with Just the Docs:** Ruby-native, but Jekyll has had no release
  since January 2025, and nothing confirmed it works on Ruby 4.0.
- **Quarto:** our previous format, but it's a heavy toolchain with its own
  Markdown dialect.
- **Hugo:** it would tie the guide to a third-party theme.
- **Docusaurus:** it would add a React and Node stack.

Zensical is still in beta (0.1, since 5 November 2026). Its version is
therefore pinned here and in `.gitlab-ci.yml`. To upgrade, change both and run
`zensical build --strict`.

## Install

    cd /path/to/redmine/plugins
    git clone <repository URL> redmine_pi_board   # folder name must be redmine_pi_board
    cd ..
    bundle exec rake redmine:plugins:migrate RAILS_ENV=production

Restart Redmine, then enable the "Program board" module in a project and
grant the permissions under Administration → Roles and permissions.

Enable the module in the Agile Release Train's parent project: the board covers
the issues of that project and of all its active subprojects, which need no
module of their own. Closed and archived subprojects are left out, as Redmine
allows no changes in them. Users see only the issues Redmine lets them see.

## Settings

Administration → Plugins → PI Board → Configure.

The settings are global: every project with the program board module uses the
same configuration. This fits one Agile Release Train per Redmine; separate
configurations per project are not supported yet.

- **Trackers:** give each tracker at most one role. Issues of a *task tracker*
  are cards on the board, issues of a *feature tracker* are PI-Features and the
  parents of tasks. Until at least one of each is chosen, the board shows a
  notice instead of the grid. Issues of an *absence tracker* are absences (see
  Absences); as a tracker has one role only, an absence is never a card.
- **Absences:** the *absence project* is the project in which the board creates
  new absences. An absence tracker must be enabled in it; if several are, new
  absences get the first one.
- **Public holidays:** off by default; see Public holidays.
- **PIs and iterations:** an iteration is a version available to the board's
  project (its own or shared) whose name matches the *iteration name pattern*, a
  regular expression with the named groups `pi` and `iteration`. The default
  matches names such as `2026-PI4-I2`. An iteration ends on the version's due
  date and starts on the date in the optional *iteration start date field* (a
  date custom field on versions), otherwise on the day after the previous
  iteration ends. The first iteration of a PI starts on the PI's *start date*,
  entered per PI. Iterations may differ in length. Locked and closed versions
  are locked iterations: the board refuses to move cards into them. If several versions
  have the same iteration name, the project's own version is used, otherwise the
  oldest one.
  *Iteration of a task* says where a task's iteration is stored. With *Target
  version* (default) it is the task's target version, so the task trackers need
  the target version enabled. With *Custom fields* it is the task's PI (and PI
  year) field plus the *iteration field*, a list or integer issue custom field
  with the iteration's number (2 for `2026-PI4-I2`); a move writes these fields
  and leaves the target version alone. The versions then only define the
  iterations and their dates, and the PI fields and the iteration field must be
  enabled for all task trackers.
- **Teams:** the rows of the board. With the team source *Custom field*
  (recommended), every value of the chosen list-type issue custom field is a
  team. With *Subprojects*, every active direct subproject of the board's project
  is a team, including the projects below it. Moving a card to another row sets
  the field value or moves the issue to that subproject. Tasks without a team
  appear in a "No team" row. Rows are sorted by name.
  The team field must be enabled for all task trackers and all projects of the
  board. With *Subprojects*, moving a card changes the issue's project, so the
  iterations must be shared with the subprojects, the task trackers enabled in
  each of them, and cross-project subtasks allowed (Administration → Settings →
  Issue tracking). Otherwise the board refuses the move instead of letting
  Redmine drop the iteration, tracker or feature.
  *Team of a person* (optional) is a list-type user custom field with a single
  value, so every person belongs to exactly one team; set it on the user's
  account. Its values must be named like the teams: people whose value is no
  team, or who have none, are grouped under "No team", and the settings page
  lists such values as a warning. The people of a board are the active members
  of its project and subprojects, as far as the viewer may see them. With this
  setting the board can show a lane per person; without it the rows are the
  teams.
- **Custom fields:** the *PI field* (text or list issue custom field) holds the
  PI a feature is planned for, e.g. `2026-PI4`. If the PI's year is kept in a
  field of its own, choose it as the *PI year field*: the PI field then holds
  only the number, and the PI is named `<year>-PI<number>`, as the default
  iteration name pattern expects. The optional *remaining estimate
  field* (numeric issue custom field) holds a task's remaining work. Without it,
  the spillover functions show a notice. A task's estimate is its Redmine
  *Estimated time*. The teams plan in days, so the board shows estimates,
  remaining estimates and loads in days, e.g. "0.75 / 1 d", and converts
  Redmine's hours with *Hours per day* (default 8). Set it to 1 if the teams
  type days into the estimated time; the remaining estimate field uses the same
  unit as the estimated time. The optional *feature estimate field* (numeric
  issue custom field) holds the estimate of a PI-Feature in days, for
  configurations whose feature tracker has no estimated time; it is not converted
  with *Hours per day*, and the board only reads it. Without it, a feature's
  estimate is its estimated time. The optional *feature priority field* (list
  or integer issue custom field) holds the priority of a PI-Feature for sorting
  and filtering the features panel: for a list the first value is the highest
  priority, for an integer the smallest number; features without a value come
  last. Without it the panel uses Redmine's issue priority. The board only reads
  it. The optional *overlap field* (boolean issue custom
  field) marks a task that may run on from its iteration into the next: its
  card shows a marker, and it still counts in the load of the iteration it is
  planned in. Without the field no task may overlap. The optional *rank field*
  (float issue custom field) holds the order of the cards in a cell and of the
  PI-Features in the PI backlog, lower ranks first; without it the work is
  ordered by priority and then by issue number. The PI field must be enabled
  for all feature trackers, as is the feature estimate field, the remaining estimate and overlap fields for all
  task trackers, the rank field for all task and feature trackers, and all of
  them for all projects of the board; the board lists any gap as a
  configuration problem.
  - **Board:** the *dependency relation type* decides how a dependency between two
  tasks is stored as a Redmine relation: "precedes / follows" (default) or
  "blocks / blocked by". Only relations of this type are dependencies of the
  board; other types, such as "relates to" or "duplicates", are neither shown
  nor changed by it. Between tasks of different projects, for example with
  subprojects as teams, Redmine must allow cross-project relations
  (Administration → Settings → Issue tracking). *Speed up Ruby (YJIT)* (off by
  default) turns on Ruby's just-in-time compiler for all of Redmine; read
  "Many open boards" below before using it.

## The board

The board shows one PI at a time; the selector lists every PI found in the
version names and starts with the PI that contains today, otherwise the next
one. The columns are the PI's iterations, each with its dates. The rows are the
teams. The cards are the tasks: those whose target version is one of the PI's
iterations (open or closed), and the open tasks without a target version, which
are in the PI backlog below the rows. Every cell
of an iteration shows its load against the capacity, e.g. "6 / 8 d", or only
the load if no capacity is set. The load is the sum of its tasks: an unfinished
task with a remaining estimate counts with that, every other task with its
estimate. A team's capacity is the sum of its people (see Capacity). A cell
whose load exceeds the capacity is highlighted. Loads follow every change of a
task or a capacity. The board reads everything from Redmine each time it is
opened and keeps no copy of it.

Redmine stays the only plan: every change made on the board (moving, creating or
editing a task, a dependency, a feature's PI) is an ordinary Redmine issue
change by the acting user, with its history and Redmine's usual email
notifications. Opening the board changes nothing. The plugin stores only its
own data: its settings and the capacities (see Capacity). Feature colors are
derived from the issue number and not stored.

Milestones, such as releases, are read from the versions: the setting *Release
type field* names a list custom field of versions and *Release types* the values
that mark a release. Every version the board's project can use (its own, its
subprojects' and those shared with it) with one of these values and a due date
is shown above the teams, in the iteration whose dates contain its date. The row
is display only, and without the setting no milestones are shown.

A large board scrolls inside the window: the iteration headers stay on top and
the row headers on the left while the board is scrolled. The height follows the
window, so a large screen or a projector shows more. "Compact cards" shows one
line per card, and the arrow in a team or person header collapses its row, and the arrow of a team in the people view hides the rows of its people.
"Collapse all" and "Expand all" do it for every row. The arrow in an iteration
header collapses that iteration to a narrow strip with its name; the other
iterations share the freed width, and where a cell is wide enough its cards sit
side by side. A collapsed iteration shows no cards and takes no drops; the search
and "Show on the board" open it again when they need a card in it. These choices, and the
collapsed rows, the cards per cell, the level, focus mode, the dependency lines and the side panel,
are kept per project for the next visit in the same browser, for each user on their own. A cell never scrolls: it shows its first 3, 5 or 10 cards
and a link "+ n more" for the rest, which opens the whole row. The level "Overview" draws every card as a square in the colour of its PI-Feature, and a click on a cell opens its row as cards. "Focus" hides the header and the menu of Redmine, so the board starts near the top.

With "Edit program board", cards can be dragged to another cell. The move is
saved at once as a normal issue update by the acting user, so it appears in the
issue's history: the target version becomes the cell's iteration and the team
becomes the cell's row. If Redmine refuses the change,
for example for missing permissions, a read-only field or a validation error,
the card returns to its place and the board shows the reason. Locked and closed
iterations accept no cards.

If someone else changed the issue since the board was loaded, the move is
refused with Redmine's "updated by another user" message and the board shows
the current state. "Refresh" loads the current state without reloading the
page; after every move the board refreshes itself.

An open board checks for changes every 30 seconds (setting *Refresh interval*,
0 turns it off) and shows them without reloading the page: moves by others and
changes made in Redmine itself, such as a developer's status update. It shows
when it last checked, and it never refreshes while a card is being dragged.

### Live updates over websockets

With the setting *Live updates over websockets* (off by default), every open
board also refreshes within about a second after a change to an issue or a
relation of its project or subprojects, made on the board or anywhere else in
Redmine. The websocket message only says that something changed; the board then
loads the change with its user's permissions, exactly as when it checks at the
refresh interval. That check keeps running, so if the websocket cannot connect
or drops, nothing is lost and the user sees no error; the connection is retried
in the background.

The plugin brings its own websocket server, Rails' Action Cable at
`/pi_board/cable` (below Redmine's sub-path if it has one). It needs no new
gem, no Redis and no other service: with PostgreSQL it uses the database's
LISTEN/NOTIFY, which reaches every Redmine process; with another database the
messages reach the boards served by the same process only, and the others keep
polling. What the server must allow:

- **Application server:** Puma (the official Redmine Docker image) works as it
  is. Passenger needs `passenger_force_max_concurrent_requests_per_process 0`,
  otherwise every open board holds a Redmine process. Unicorn is not suited.
- **Reverse proxy:** it must pass websocket upgrades and keep the original
  `Host` header and `X-Forwarded-Proto`. Caddy does this by itself. nginx needs
  `proxy_http_version 1.1;`, `proxy_set_header Upgrade $http_upgrade;` and
  `proxy_set_header Connection "upgrade";` in the location of Redmine. Apache
  2.4.47+ needs `upgrade=websocket` on its `ProxyPass` (older versions
  mod_proxy_wstunnel).
- **Firewalls and VPNs** that cut long-lived connections only cause reconnects.

Without these, the connection fails quietly and the boards keep polling. Only
Passenger with its default settings degrades Redmine instead, which is why the
setting is off by default.

### Many open boards

The board is drawn in the browser from data the server sends (PB-908). After a
change, every open board asks for the data again, at its next check or, with
live updates, within about a second (each board waits a random moment of up to
half a second, so they do not all ask at once), and then only redraws the cards, cells and loads
that changed: scroll positions and focus stay where they are. The data of 2,250
cards with the panels is about 2.2 MB, sent compressed as 0.14 MB.

So that this stays fast with many people on a large board, each Redmine
process keeps the board's current state in memory, separately for each view,
language and set of permissions (at most 20 states of about 5 MB each at 2,250
cards, the least recently used are dropped), and updates it by changes (PB-909). Every
change to an issue or a relation, on the board or anywhere else in Redmine, is
logged in the plugin's table `pi_board_changes` with a number: only which issue
changed and when, never its content, and only for a day. A board tells the
server the version it shows; the server applies the changes logged since then,
builds only the cards they affect again (with the complete lanes, cells and
dependency partners they depend on, and with the permissions of the state's
user), and sends the board just those parts. A background job does this right
after a change for the views that were open recently, so the boards usually find
their state up to date; otherwise the first board does it and the others wait
for its result. The boards that refresh within two seconds of such an update
share its check of what the change log does not record (capacities, absences,
iterations), instead of each repeating it; other refreshes check for themselves.

Redmine stays the only place of the plan, so the server builds the whole board
again whenever it cannot be sure an update is right. After every update the
logged changes must explain every card and dependency that changed; when they
do not (Redmine also changes issues without callbacks, for example when a user
is deleted), the board is rebuilt. It is also rebuilt when anything but cards
and dependencies changed (iterations, lanes, PI-Features, capacities,
absences), when the rows of the board would change, when a change affects much
of the board, before the PI starts, and at least every five minutes. A board
that is too far behind gets the whole board.
Nothing needs to be set up: the compressed data of each version goes to
Redmine's default cache, a file store in `tmp/cache`, and the job runs in
Redmine's own job queue, by default in the Redmine process itself. The board's pages and data are sent compressed (gzip) to every
browser that accepts it; a reverse proxy that compresses already is left to it.
The browser skips drawing the cards of cells out of view (`content-visibility`).

Two settings of the server help further. With live updates on a board of the
customer's size they are needed, because every open board refreshes right after
each change (see "Size and speed"):

- **Puma's clustered mode**: Ruby runs one thread at a time per process, so a
  single Redmine process uses one CPU core; workers let Redmine use all of them.
  Puma reads the number from the environment variable `WEB_CONCURRENCY` (e.g. `4`,
  or `auto` for one per core), so Redmine's Docker image needs no configuration
  file; elsewhere `workers` in `config/puma.rb` does the same.
- **YJIT**, Ruby's built-in just-in-time compiler, typically 15 to 30 % less
  processor time per request for about 20 % more memory per process. Start
  Redmine with the environment variable `RUBY_YJIT_ENABLE=1` (for the Docker
  image: `environment: RUBY_YJIT_ENABLE: "1"`). Where that is not possible, the
  plugin setting *Speed up Ruby (YJIT)* turns it on in each Redmine process with
  its next board request. It is off by default because it is not a plugin
  setting at heart: it applies to all of Redmine and every plugin, and once on it
  stays on until Redmine is restarted. The settings page says so in a red box
  and shows whether YJIT is on.

Next to the board, a panel lists the PI-Features of the selected PI: the issues
of the feature trackers whose PI field is that PI. Features of other PIs, or
without a PI, that have tasks on this board, such as spillovers, are listed as
well and marked with their PI. The features are in rank order, as in the PI
backlog. Each feature shows its number (a link to the issue), its subject, a
color derived from its number, the number of its tasks and the sum of their
estimates. Only the tasks the board shows count: those of the PI's iterations
and the open ones without an iteration. Selecting a feature highlights its
cards in its color; selecting it again clears the highlight. The panel follows
the board's refresh.

Above the list, the features can be sorted by rank (the default), project or
priority (the *feature priority field*, or Redmine's issue priority without
it), grouped by project, and narrowed by words, project, priority and how far
they are planned: all tasks in an iteration, some tasks still unplanned, or not
broken down yet (no tasks). The choices are kept per project in the browser.

With a rank field, the cards of a cell are in rank order and can be dragged to
another position, also into another cell, where they keep the position they
are dropped at. A reorder saves only the moved card, as a normal issue update
with its history; ranks are spaced apart (1000, 2000, …). Cards without a rank
follow the ranked ones, by priority and issue number, and keep having none: a
card dropped behind some of them gives a rank only to those before it. Only if
no gap is left between two cards are the ranked cards of the cell renumbered,
in one step. A
card shows its priority if it is not the default priority. Without a rank
field, cards are ordered by priority and issue number and stay in place.

Each card shows how many predecessors and successors it has. Clicking this
button opens the card's dependencies: the tasks it depends on and the tasks that
depend on it, each linked to its issue. Users with "Edit program board" (and
Redmine's permission to manage issue relations) add a predecessor or successor
by searching the tasks of the PI over all teams by number or subject, and remove
a dependency with its button. Each change is an ordinary Redmine relation of
the configured type, recorded in the history of both issues. If Redmine
refuses it, for example because it would create a circular dependency, nothing
is created and Redmine's message is shown. Dependencies created in Redmine
appear on the board too. With "precedes / follows", Redmine may move the start
date of the successor, as in its own relation form; "blocks / blocked by" never
changes dates.

The checkbox "Show dependency lines" draws the dependencies between the cards as
arrows from the dependent task to its predecessor, with the arrowhead at the
predecessor; the browser remembers whether it is on. The color of a line
follows its level: blue if the predecessor is planned in an earlier iteration
(or one person works both in order within the same iteration), orange if both
tasks are in the same iteration otherwise, and red if the dependent task
is planned in an earlier iteration than its predecessor or is forecast to start
before it is done (see Dependencies and Forecast). The levels also differ in
line style (solid, dotted, dashed), so they do not differ by color alone, and
a legend next to the checkbox explains the direction and the levels. Clicking a card (or pressing Enter on it)
shows only that card's lines, drawn thicker, and marks the cards it is connected
to; clicking it again, clicking next to the cards or pressing Escape shows all
lines again. The lines follow the cards when they are moved, scrolled or
refreshed, and a line to a card scrolled out of its cell ends fainter at the
cell's edge. Only dependencies of the configured
relation type between two cards of the board are drawn, so the other relation
types, such as "relates to" or "duplicates", never appear as lines.

The columns are the PI's iterations and the rows are the teams. Below them, the
PI backlog lists the PI-Features of the PI, as in the feature panel, in rank
order and each with its Redmine priority; features of other PIs that have tasks
here, such as spillovers, are in it too and marked with their PI. Under each
feature are its open tasks without an iteration, in rank order, of all teams;
tasks whose feature is not listed are in a last group. Before the PI starts,
each feature also lists the open tasks still planned in the iterations of the
previous PI, marked "Expected spillover from <iteration>", so the teams plan them
together with the new work; their features appear in the feature panel too.
They count in no load and no plan check of the new PI. Dragging one onto a row
or lane and an iteration carries it over, as an ordinary change of its
iteration: no new issue is created. Tasks are planned by
dragging them onto a row and an iteration. Dropping a card on the backlog removes
its iteration and keeps its assignee and its team. With a rank field and the
permission "Edit program board", the features can be reordered by dragging their
heads; only the moved feature is saved, as an ordinary issue change with its
history, and the ranks follow the rules of the cards above. Only the PI's own
features are ranked in its backlog: a feature of another PI listed here for its
tasks keeps the order of its own PI, so it cannot be dragged here, and a
feature dropped before it goes before the next feature of this PI.

The PI backlog can add an open feature to the PI by number or subject, create a new feature for the PI, and remove a feature from the PI. Removing asks first and lists the tasks of the feature that are planned in the PI; no issue is deleted. Each of the three is an ordinary change of the feature's PI field.

Selecting a PI-Feature in the feature panel dims all other cards, so that the cards of that feature stand out. The dimmed cards stay readable and can still be opened and moved. Selecting the feature again, or pressing Escape, ends the highlight.

Every card carries the color of its PI-Feature as a bar on top, also when no feature is selected. The colors come from a fixed palette and are derived from the feature's issue number, so they are the same for every user and are stored nowhere; the feature panel is the legend. A task without a PI-Feature has a grey bar and a warning symbol.

### Lanes per person

When the setting "Team of a person" is configured, the board shows a lane per
person instead of one row per team; the switch "Lanes: People | Teams" above the
board chooses (People is the default, the choice is in the URL). Under the header
of each team there is a lane for each member of the team and, while the team has
cards without assignee, an "Unassigned" lane for them. A card is in the lane of its assignee; an
assignee who is no member of a team (a group, someone who left) gets a lane too,
so no card disappears. A person without a team has a lane only while cards of the
PI's iterations are assigned to them, so stakeholders, coaches and viewers, who are
project members too, do not fill the board with empty lanes; "No team" appears only
while it has a lane. "Show everyone" in the lane filter shows the lanes of all
people; it is part of the address (`everyone=1`) like the filter. Dragging a card onto the lane of a person assigns it to
that person and puts it in that person's team and the iteration of the cell, in
one change with its history; the "Unassigned" lane removes the assignee. If
Redmine does not allow the person as assignee of the task, the move is refused and
nothing changes. With a rank field, the order of the cards is that of the lane.

### Filtering the lanes

The filter above the board chooses which teams and, in the people view, which
people the board shows ("Unassigned" is one of the choices); nothing selected
shows everything. "Only me" shows the own lane alone and is offered to everyone
who has a lane. Column headers and the PI backlog are always shown. The filter is
part of the address (`teams[]` and `people[]`), so it survives a reload, the
refresh of the board, the choice of another PI and the switch between People and
Teams, and it can be shared as a link. A team that does not exist is ignored.
"Show all lanes" removes the filter. The filter offers only the people who have a
lane; the capacity table still lists everyone.

The card filters narrow the board: by status, and by hiding closed tasks. They only hide cards, so the loads, the capacities and the plan check still count them. The search by issue number or subject highlights the matching cards and scrolls the first one into view. The filters are part of the address, shown below the filter form, and "Reset card filters" removes them in one step.

### Breaking a PI-Feature down

The "Break down" button on a PI-Feature, in the PI backlog and in the feature panel,
opens its breakdown: the feature with its estimate and all its tasks with subject,
estimate, assignee and iteration, and the sum of the task estimates against the
feature's own (from the feature estimate field if one is configured), so a gap
shows at once (for a feature without an estimate, only the sum). Users with "Edit program board" add tasks in separate fields: the type (a task tracker), the name and the estimate in days, in this order. Tab moves through the fields, Enter in any field adds the task, and afterwards the focus is in the name again and the type stays. The number of a task opens its issue in a new tab. Each open task has a list for its person and one for its iteration, so a task can be assigned without leaving the dialog. A change is saved like a drop on a lane. The
task is an ordinary Redmine issue with the feature as parent, in the feature's
project, with a task tracker (a choice if several can be used), without iteration
and assignee, and appears under its feature in the PI backlog. Redmine's
permissions, validations and workflow rules apply; if the tracker requires more
fields, the message names them and links to Redmine's own "New issue" form, filled
in with what was typed. While the breakdown is open, it shows tasks others create,
at the board's refresh interval, without touching what is being typed.

Each open cell has an "Add task" action that opens a short form for a new task. Team and iteration are prefilled from the cell and can be changed, and in the people view the person of the lane too. The subject, the PI-Feature (searched among the features of the selected PI), the estimate in days and the person are required, the description and the predecessors are optional. The task is an ordinary Redmine issue under the feature, in the project of its team if teams are subprojects, and a predecessor is a relation. Redmine's own rules and messages apply, and if one of them refuses the task, nothing is created.

A click on a card opens a side panel with its subject, PI-Feature, estimate,
remaining estimate, person, iteration, team, status, description and
dependencies, and a link to the issue in Redmine. The fields can be changed as
far as the user's Redmine permissions and workflow allow, and only the allowed
status transitions are offered. The panel changes the issue in one step, with
the same protection against overwriting as a move. The board offers no way to
delete an issue: a task that is no longer needed is closed with a suitable
status.

If the tags plugin Additional Tags is installed, each card shows the tags of its issue: a few in a compact form, and all of them on hover or keyboard focus. Only users who may view issue tags see them, and the board only reads tags and never changes them. Without the plugin the board works as before and shows no tags.

## Dependencies

A dependency between two tasks is a Redmine relation of the configured type:
"precedes / follows" (default) or "blocks / blocked by". Each dependency has
one of three levels, the same on the cards, the dependency lines and in the plan
check:

- **red**: the dependent task is planned in an earlier iteration than its
  predecessor, or is forecast to start before its predecessor is done (see
  Forecast). Both cards get the warning symbol ⚠ and a red edge; the tooltip
  names the other task and its iteration;
- **orange**: both tasks are in the same iteration, the order is not violated,
  and they are not the blue case below: different people, unassigned, or the
  forecast cannot tell (no estimate, a task ending after the iteration). Both
  cards get the symbol ⇄ and a dashed orange edge, so the levels differ not
  only by color;
- **blue**: the predecessor is planned in an earlier iteration, also of an
  earlier PI, and nothing is violated; or both tasks are in the same iteration,
  assigned to the same person, and the forecast has the person work them in
  order and within the iteration. The cards show nothing.

Tasks without an iteration have no level, and neither do other relations; in
particular a follow-up task linked as a duplicate of its original never causes a
warning. The levels follow every change of a task or relation, on the board or
in Redmine.

## Forecast

For every person and iteration, the board forecasts when each task is worked
on. The tasks assigned to the person are scheduled one after another from the
iteration's start date, in rank order (see the rank field). A task takes the
days that count as its load: the remaining estimate if it is unfinished and
has one, otherwise the estimate. Per working day the person gets done their
capacity for the iteration divided by its working days, or one day if no
capacity is set. Redmine's non-working days, public holidays (if switched on)
and the person's absences are skipped. Each card shows its forecast start and
end date.

Two findings are flagged on the cards:

- the task is forecast to end after its iteration. A task that may overlap
  (see the overlap field) may end in the next iteration and is flagged only if
  it ends after that one;
- the task is forecast to start before a task it depends on is forecast to be
  done, also across people and teams. This checks dependencies by day, where
  the levels above check them by iteration; such a dependency is red.

A task has no forecast without an estimate, without an assignee who is on the
board, or while its iteration has no start date. The forecast is only computed
and shown, after every change on the board or in Redmine: it never changes an
issue's start or due date.

## Plan check

The panel "Plan check" above the board shows how many planning problems the
selected PI has and, opened, lists them by check:

- open PI-Features of the PI without any task, done or not, so that no feature is
  forgotten in PI Planning; "Break down" opens the feature's breakdown;
- open tasks without estimate, without assignee, without a PI-Feature as parent,
  or without an iteration (those in the PI backlog);
- dependencies in the wrong order (red) and within one iteration (orange, not
  for one person who works them in order), see
  Dependencies; a forecast start before the predecessor is done is a red one;
- teams over capacity in an iteration: the team cells, or with lanes per person
  the team headers;
- people over capacity in an iteration, after absences;
- the findings of the forecast (a task ending after its iteration);
- absences without a start or due date.

Each finding links to its issue, and "Show on the board" scrolls to the card,
the cell or the lane and highlights it (nothing happens if the lane filter hides
it). Done tasks are not checked. The panel follows every change, on the board or
in Redmine, with the board's refresh; whether it is open stays as it is.

### Proposals

With "Edit program board", the plan check offers two buttons that propose moves.
Each opens a dialog with one row per task: the task, its person, where it is and
where it would go, and why. Every move is ticked; untick the ones you do not
want and click "Apply the ticked moves". Nothing changes before that click.
Each ticked move is saved on its own as an ordinary issue change by the acting
user through the board's write path, so Redmine's permissions, workflow,
validations and history apply, and a task someone changed since the dialog
opened is not overwritten. The dialog says per row whether the move was saved
or gives Redmine's message, and the board refreshes.

- **Propose fixes** moves the dependent task of every red dependency (see
  Dependencies) to the first iteration of the PI after its predecessors that is
  open (neither locked nor closed) and not over yet, starts after the predecessor's forecast end
  where the forecast knows it, and in which the task's person still has room
  for the task's load (their capacity after absences, minus their cards there
  and the moves proposed before). An unassigned task only needs an open, later
  iteration. Chains are fixed in one go: tasks are taken in dependency order,
  and a task whose predecessor is moved up to or past its iteration moves too.
  If no iteration of the PI fits, the row says so and offers no move.
- **Propose a plan** places every open task of the PI's PI-Features that has
  no iteration yet, by the rank of its feature in the PI backlog and then the
  task's own rank. Each task goes to the first open iteration of the PI after
  all its predecessors (planned, or proposed earlier in the same plan) in which
  its person still has room; the capacity the tasks before it take counts. A
  task keeps its assignee. One without an assignee gets the person of its team
  (needs "Team of a person") who has room the earliest, and of those the one
  with the most room left; a task without a team stays unassigned and only gets
  an iteration. A task without an estimate takes no room but still waits for
  its predecessors. A task that waits for a task without an iteration, or that
  fits no iteration, says so and offers no move.

Neither button ever proposes an iteration that is locked, closed or already
over. The proposals are a greedy heuristic: they take one task after the other and
the first iteration that fits, and they know nothing about who is best at
what or what else matters to the teams. A person without a capacity for an
iteration counts as having room, as on the board. Check the moves before you
apply them.

## Spillovers

"Spillovers", in the project menu and on the board, opens the spillover review
for the Iteration Planning: the unfinished tasks of an iteration, by team, each
with its issue, subject, PI-Feature, assignee, status, estimate and remaining
estimate in days. It starts with the iteration that ended last; any other one
can be chosen. The tasks are those the board shows in that iteration, so the
review and the board always agree. Everyone who may view the board can open it.
Without a remaining estimate field, the review says so and links to the plugin
settings.

With "Edit program board", "Carry over to <iteration>" in the review, and on the
card of an unfinished task of an iteration that has ended, carries the task over
to the next iteration in one action; after the last iteration of a PI that is
the first iteration of the next PI. Only the iteration changes, as an ordinary
issue change by the acting user through the board's write path: issue number,
assignee, team, PI-Feature, relations and history stay, and the task counts in
the load of its new cell with its remaining estimate. Time entries are not
touched: each keeps its date and its issue. Redmine reports a version's spent
time from the issues assigned to it, so a carried-over task's earlier hours
then count for the new iteration. The review therefore links to Redmine's time
report for the iteration twice: by date range (the hours logged between the
iteration's start and end, which stay with the iteration where the work was
done, but include work on other issues in that time) and, with iterations as
target versions, by version.

The setting *Carry-over mode* can instead create a follow-up task, the
customer's literal wording of R6: "Carry over" then asks for confirmation,
creates a new task in the next iteration with the same subject plus
"(continued)", the same PI-Feature, assignee and team and the remaining
estimate (or, without one, the estimate) as its estimate, and closes the
original task with the status set in *Status of a task with a follow-up*. The
original stays in its iteration with its spent time; the follow-up counts in
the load of its new cell. The two are linked by Redmine's "duplicated /
duplicate" relation, so the commits and merge requests of the original stay
reachable from the follow-up; that relation has no date behaviour and is no
dependency, so it causes no dependency line and no warning. Everything or
nothing is saved. Redmine's workflow must allow the people who carry over to set
that status from the statuses an unfinished task has (for example a transition
from "New" and "In progress" to "Done"); otherwise "Carry over" says so and
changes nothing. Moving the task stays the default, because commits and merge
requests are linked to the issue number.

## PI summary

The page "PI summary" (project menu, with "View program board") shows what the
train has delivered in a PI, for stakeholders. Its rows are the products, which
are the projects of the PI's PI-Features; its columns are the PI's iterations on
a time axis, each as wide as its dates. A PI-Feature is shown once all its tasks
are closed, in its project's row and in the iteration in which its last task was
closed; a feature without tasks or without a closed task is not shown. The
releases (see the setting *Release type field*) are markers at their dates. The
page is read-only, shows only issues the user may see, and links each feature to
its issue.

"Products" chooses the rows shown; nothing ticked shows all. "Show partly done
features" also shows each PI-Feature with some but not all tasks closed, dashed
and grey and with the text "3 of 5 tasks done": in the iteration in which it is
expected to be done, the latest iteration of its open tasks. If no open task has
an iteration it stands in the last column, "not planned"; if one is planned
after the PI, in the last column, "planned after this PI"; if they are all
planned before the PI, in the first column. Done features keep their place.
Like the PI, both choices are part of the page address, so a filtered view can
be bookmarked or shared. The counts include tasks the user may not see, as the
rule for done features does.

## Capacity

"Capacity" on the board opens the capacity table of the selected PI: one row per
person, grouped by team, and one column per iteration. A capacity is the net
number of days the person can work in the whole iteration: part-time work,
vacation, public holidays and maintenance are already taken off. Short-term
absences are taken off automatically (see Absences). Empty
means "not set"; 0 means the person cannot work at all. A team's capacity in an
iteration is the sum of its people. Everyone who may view the board can read
the table, "Manage capacity" allows editing it. To fill the table quickly, "Fill
row" next to a person puts the first value of the row into its empty fields, and
"Copy from <previous PI>" puts each person's capacity in the iteration with the
same number of the previous PI into the empty fields. Both only fill the form:
values already entered are kept, and nothing is saved before "Save". Capacities are the only planning
data the plugin stores itself (table `pi_board_capacities`); they are removed with
their user or version. Its only other table is the short-lived change log of the
boards (`pi_board_changes`, see "Many open boards").

With "Manage capacity", the capacities of a PI can also be imported from a
spreadsheet: a CSV file or an Excel workbook (.xlsx, of which the first sheet is
read) in the layout of the customer's simplified sheet, a header row "Redmine
User", "Capa IT 1", "Capa IT 2" and so on, and one row per person with net days.
A person is found by login, or by name if exactly one person of the board has
it; "Capa IT n" is the n-th iteration of the PI, and columns without such an
iteration are ignored. Decimal points and commas are accepted, values are
rounded to two decimals, 0 is a value and an empty cell never clears a
capacity. Before anything is saved, a preview shows which iteration each column
maps to and every value that would change with its old and new value. By default
only empty capacities are filled; "Also overwrite set capacities" replaces the
others too. "Download as template (CSV)" gives the table in this layout.

The import is best effort: it imports what it can and warns about the rest,
never failing as a whole. The preview and, after "Import", the capacity table
list the warnings by kind: the file (it cannot be read, has no header row "Redmine
User" with "Capa IT n" columns in its first 10 rows, or a column twice), unknown
people (no Redmine user with that login and no person of the board with that name,
or a Redmine user who is not a person of the board), invalid values (no number of
days of zero or more, or a value Redmine refuses when saving), skipped rows (a name
several people have, a person without a team in the people view, a person's second
row, a row without values, and set capacities kept because only empty ones are
filled) and the people of the board missing from the file. After the import the
capacity table says how many capacities were imported, lists each person with the
values they got and names the people who were already up to date. The import only
writes capacities, never an issue.

## Public holidays

With *Use public holidays* switched on in the plugin settings, the board knows
the public holidays of the list below it, for every project. The forecast skips
them like Redmine's non-working days, so the capacity of an iteration is spread
over the days left; a holiday never reduces a capacity, which is entered net of
holidays already, and is never an absent day. Each iteration column lists its
holidays under its dates. Issues are never changed, and turning the setting off
undoes it all.

The list has one holiday per line:

- `MM-DD name`: every year on that day, e.g. `08-01 Swiss National Day`;
- `easter+N name`: N days after Easter Sunday, or before with a minus, e.g.
  `easter+39 Ascension Day`, `easter-2 Good Friday`;
- `YYYY-MM-DD name`: on that day only, e.g. `2027-12-24 Christmas Eve`.

It starts with the holidays most Swiss cantons share (New Year's Day,
Berchtold's Day, Good Friday, Easter Monday, Ascension Day, Whit Monday, Swiss
National Day, Christmas Day, St Stephen's Day); delete or add lines for yours.
An empty list brings these back. The settings page shows this year's dates and
names any line it cannot read. The list holds for the whole Redmine: teams in
places with other holidays share it.

## Absences

An absence is an ordinary Redmine issue of an absence tracker, in any project:
its assignee is away from the start date to the due date, both included.
Absences are for short-term, unplanned time away such as sickness. Planned time
off such as vacation is already part of the net capacity, so entering it as an
absence would count it twice. So
absences keep Redmine's history and permissions, and the plugin stores nothing
about them. Only absences the viewer may see in Redmine are shown and counted;
a private absence stays private. An absence without a start or due date counts
nowhere; the capacity table lists such absences.

An absence reduces the person's capacity in every iteration it overlaps, in
proportion to the working days it removes: 3 absent days in an iteration of 10
working days leave 70 % of the capacity. Redmine's non-working days
(Administration → Settings → Issue tracking) are never absent days. An
iteration without a start date cannot be reduced.

With lanes per person, an absence is a bar on the lane of its assignee, at its
dates within the iteration columns; an absence over two iterations has a bar in
each. Absences are never cards and never count as load. An iteration without a
start date shows no bars.

With "Edit program board" and Redmine's permission to add issues in the absence
project, "Add absence" on a lane creates an absence for that person and a date
range, named "Absence: <name>", as the acting user. Clicking a bar changes the
dates of that absence, for whoever may edit that issue in Redmine; the dialog
also links to the issue. Absences are deleted in Redmine itself.

## Size and speed

The board is measured at the customer's size before each release with the load
test described in CONTRIBUTING.md ("Load test", PB-1003): about 760 cards in 5
iterations and the worst case of 2,250 cards in 6 iterations, 25 people in 4
teams, 10 of them moving cards and 25 viewing at the same time for 10 minutes.
The limits are those agreed on 20.11.2026, at the 75th percentile like Google's
Core Web Vitals: the board opens within 2.5 s (760 cards) or 4 s (2,250), a drop
reacts within 200 ms, a move is saved and a refresh with changes arrives within
1 s, with live updates another board shows a change within 2 s, under 1 % of
requests fail.

With polling, measured on 22.11.2026 on pi-test (4 vCPU, 8 GB, Redmine's Docker
image with one Puma process and YJIT off, PostgreSQL 17) with the board updated
by changes (PB-909), 75th percentile, 95th in brackets:

| Board | Open (server) | Open (browser) | Drop | Save a move | Refresh with changes | Failed |
|---|---|---|---|---|---|---|
| 760 cards | 0.39 s (0.59) | 0.32 s (0.41) | 16 ms | 0.17 s (0.35) | 0.40 s (0.57) | 0 % |
| 2,250 cards | 0.80 s (1.5) | 0.52 s (0.57) | 16 ms | 0.17 s (0.49) | 0.57 s (1.2) | 0 % |

With live updates, measured on 26.11.2026 on the same server with one Puma
worker per core (`WEB_CONCURRENCY=auto`, 4 workers) and YJIT
(`RUBY_YJIT_ENABLE=1`), every viewer's board refreshing after each change,
5 minutes per board:

| Board | Open (server) | Open (browser) | Drop | Save a move | Refresh with changes | Shown on another board | Failed |
|---|---|---|---|---|---|---|---|
| 760 cards | 0.47 s (1.4) | 0.77 s (1.7) | 16 ms | 0.18 s (0.37) | 0.47 s (0.64) | 1.2 s (2.1) | 0 % |
| 2,250 cards | 0.54 s (1.2) | 0.49 s (0.67) | 16 ms | 0.15 s (0.48) | 0.72 s (1.0) | 1.2 s (1.4) | 0 % |

Both boards meet every limit. With live updates about 25 boards refresh at
once after every move; in a single Redmine process without YJIT they queued
(760 cards: a move shown on another board after 2.6 s, a refresh with changes
1.4 s; 2,250 cards: 4.1 s and 2.2 s), so use the two server settings under
"Many open boards" with live updates. The live update numbers of 22.11.2026
measured only the websocket message, as the load test's boards did not yet
refresh after it. Before PB-909 a refresh with changes at 2,250 cards took
1.0 s, because every change rebuilt the board's data once (PB-908, 1.4 s move
and 2.5 s refresh before PB-907's fixes).

## Permissions

| Permission | Allows |
|------------|--------|
| View program board | open the board, the capacity table and the spillover review (read-only) |
| Edit program board | create, move and edit tasks, carry over spillovers, manage dependencies, add features, add absences, propose and apply fixes and a plan in the plan check (members only) |
| Manage capacity | enter each person's capacity per iteration (members only) |

Changing an issue on the board also needs Redmine's own permission in that
issue's project, e.g. "Add issues", "Edit issues" or "Manage issue relations",
including tracker restrictions and fields the workflow makes read-only. Without "Edit program board" the board is
read-only.

## Use of AI tools

This plugin is developed with the help of AI coding assistants. The repository
contains shared instructions and settings for them (`AGENTS.md`, `CLAUDE.md`
and `.claude/`; see CONTRIBUTING.md, "AI-assisted development").

Every change goes through the same process, however it was written: the
automated tests and linters, a review by another developer and the Definition
of Done. The person who submits a change is responsible for it.

## Uninstall

    bundle exec rake redmine:plugins:migrate NAME=redmine_pi_board VERSION=0 RAILS_ENV=production
    rm -rf plugins/redmine_pi_board

Restart Redmine.

Installing or removing the plugin never changes or deletes an issue: the board
works on ordinary Redmine issues, and the plugin's migrations touch only its own
tables.

## Trademarks

SAFe and Scaled Agile Framework are registered trademarks of Scaled Agile,
Inc. This plugin is an independent project. It is not affiliated with,
sponsored by or endorsed by Scaled Agile, Inc. or the Redmine project.

## License

Copyright (C) 2026 Diego Varela and Michael Laue

This program is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License as published by the Free Software
Foundation; either version 2 of the License, or (at your option) any later
version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
PARTICULAR PURPOSE. See the GNU General Public License for more details.

The full text is in [LICENSE](LICENSE). It is the license of Redmine itself.
