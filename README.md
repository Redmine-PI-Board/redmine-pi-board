# Redmine PI Board

SAFe program board for Redmine 7 (PI Planning and Iteration Planning).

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

Administration → Plugins → SAFe Program Board → Configure.

The settings are global: every project with the program board module uses the
same configuration. This fits one Agile Release Train per Redmine; separate
configurations per project are not supported yet.

- **Trackers:** give each tracker at most one role. Issues of a *task tracker*
  are cards on the board, issues of a *feature tracker* are PI-Features and the
  parents of tasks. Until at least one of each is chosen, the board shows a
  notice instead of the grid.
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
- **Custom fields:** the *PI field* (text or list issue custom field) holds the
  PI a feature is planned for, e.g. `2026-PI4`. If the PI's year is kept in a
  field of its own, choose it as the *PI year field*: the PI field then holds
  only the number, and the PI is named `<year>-PI<number>`, as the default
  iteration name pattern expects. The optional *remaining estimate
  field* (numeric issue custom field) holds a task's remaining work. Without it,
  the spillover functions show a notice. All efforts are in hours: a task's
  estimate is its Redmine *Estimated time*. The PI field must be enabled for all
  feature trackers, the remaining estimate field for all task trackers, and both
  for all projects of the board; the board lists any gap as a configuration
  problem.  The optional *rank field* (float issue custom field) holds the order of the
  cards in a cell. It must be enabled for all task trackers and all projects of
  the board.
  problem.
  - **Board:** the *dependency relation type* decides how a dependency between two
  tasks is stored as a Redmine relation: "precedes / follows" (default) or
  "blocks / blocked by". Only relations of this type are dependencies of the
  board; other types, such as "relates to" or "duplicates", are neither shown
  nor changed by it. Between tasks of different projects, for example with
  subprojects as teams, Redmine must allow cross-project relations
  (Administration → Settings → Issue tracking).

## The board

The board shows one PI at a time; the selector lists every PI found in the
version names and starts with the PI that contains today, otherwise the next
one. The columns are the PI's iterations, each with its dates, and an
"Unplanned" column. The rows are the teams. The cards are the tasks: those
whose target version is one of the PI's iterations (open or closed), and the
open tasks without a target version, which appear under "Unplanned". Every cell
of an iteration shows its load, the sum of its tasks' estimates. The board reads
everything from Redmine each time it is opened and stores nothing of its own.

With "Edit program board", cards can be dragged to another cell. The move is
saved at once as a normal issue update by the acting user, so it appears in the
issue's history: the target version becomes the cell's iteration (none for
"Unplanned") and the team becomes the cell's row. If Redmine refuses the change,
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

With a rank field, the cards of a cell are in rank order and can be dragged to
another position, also into another cell, where they keep the position they
are dropped at. A reorder saves only the moved card, as a normal issue update
with its history; ranks are spaced apart (1000, 2000, …). Only if a cell has
no gap left, or cards without a rank, are its ranks renumbered, in one step.
Cards without a rank follow the ranked ones, by priority and issue number. A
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
In an issue's own page, the "Related issues" form suggests issues as soon as you
type one character, and finds issues whose number *contains* the typed digits
(typing 1 offers #1, #21, #130, …) or whose subject contains the text. The
plugin adds this to the form's field only; Redmine's other issue fields work as
before.

The checkbox "Show dependency lines" draws the dependencies between the cards as
arrows from the predecessor to the successor; the browser remembers whether it
is on. Clicking a card (or pressing Enter on it) shows only that card's lines
and marks the cards it is connected to; clicking it again, clicking next to the
cards or pressing Escape shows all lines again. The lines follow the cards when
they are moved, scrolled or refreshed, and a line to a card scrolled out of its
cell ends dashed at the cell's edge. Only dependencies of the configured
relation type between two cards of the board are drawn, so the other relation
types, such as "relates to" or "duplicates", never appear as lines.

The columns are the PI's iterations and the rows are the teams. Below them, the
PI backlog lists the PI-Features of the PI, as in the feature panel, in rank
order and each with its Redmine priority; features of other PIs that have tasks
here, such as spillovers, are in it too and marked with their PI. Under each
feature are its open tasks without an iteration, in rank order, of all teams;
tasks whose feature is not listed are in a last group. Tasks are planned by
dragging them onto a row and an iteration. Dropping a card on the backlog removes
its iteration and keeps its assignee and its team. With a rank field and the
permission "Edit program board", the features can be reordered by dragging their
heads; only the moved feature is saved, as an ordinary issue change with its
history, and the ranks of the features are renumbered only if no gap is left.

## Permissions

| Permission | Allows |
|------------|--------|
| View program board | open the board (read-only) |
| Edit program board | create, move and edit tasks, manage dependencies, add features (members only) |
| Manage capacity | maintain team capacity (members only) |

Changing an issue on the board also needs Redmine's own permission in that
issue's project, e.g. "Add issues", "Edit issues" or "Manage issue relations",
including tracker restrictions and fields the workflow makes read-only. Without "Edit program board" the board is
read-only.

## Uninstall

    bundle exec rake redmine:plugins:migrate NAME=redmine_pi_board VERSION=0 RAILS_ENV=production
    rm -rf plugins/redmine_pi_board

Restart Redmine.

Installing or removing the plugin never changes or deletes an issue: the board
works on ordinary Redmine issues, and the plugin's migrations touch only its own
tables.

## Lanes per person

When the setting "Team of a person" is configured, the board shows a lane per
person instead of one row per team; the switch "Lanes: People | Teams" above the
board chooses (People is the default, the choice is in the URL). Under the header
of each team there is a lane for each member of the team and, while the team has
cards without assignee, an "Unassigned" lane for them. A card is in the lane of its assignee; an
assignee who is no member of a team (a group, someone who left) gets a lane too,
so no card disappears. Dragging a card onto the lane of a person assigns it to
that person and puts it in that person's team and the iteration of the cell, in
one change with its history; the "Unassigned" lane removes the assignee. If
Redmine does not allow the person as assignee of the task, the move is refused and
nothing changes. With a rank field, the order of the cards is that of the lane.

## Filtering the lanes

The filter above the board chooses which teams and, in the people view, which
people the board shows ("Unassigned" is one of the choices); nothing selected
shows everything. "Only me" shows the own lane alone and is offered to everyone
who has a lane. Column headers and the PI backlog are always shown. The filter is
part of the address (`teams[]` and `people[]`), so it survives a reload, the
refresh of the board, the choice of another PI and the switch between People and
Teams, and it can be shared as a link. A team that does not exist is ignored.
"Show all lanes" removes the filter.
