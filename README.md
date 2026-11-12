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
  notice instead of the grid. Issues of an *absence tracker* are absences (see
  Absences); as a tracker has one role only, an absence is never a card.
- **Absences:** the *absence project* is the project in which the board creates
  new absences. An absence tracker must be enabled in it; if several are, new
  absences get the first one.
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
  unit as the estimated time. The optional *overlap field* (boolean issue custom
  field) marks a task that may run on from its iteration into the next: its
  card shows a marker, and it still counts in the load of the iteration it is
  planned in. Without the field no task may overlap. The optional *rank field*
  (float issue custom field) holds a card's rank within its cell, lower ranks
  first; without it the work is ordered by priority and then by issue number.
  The PI field must be enabled for all
  feature trackers, the remaining estimate, overlap and rank fields for all
  task trackers, and all of them for all projects of the board; the board lists any gap as a configuration
  problem.

## The board

The board shows one PI at a time; the selector lists every PI found in the
version names and starts with the PI that contains today, otherwise the next
one. The columns are the PI's iterations, each with its dates, and an
"Unplanned" column. The rows are the teams. The cards are the tasks: those
whose target version is one of the PI's iterations (open or closed), and the
open tasks without a target version, which appear under "Unplanned". Every cell
of an iteration shows its load against the capacity, e.g. "6 / 8 d", or only
the load if no capacity is set. The load is the sum of its tasks: an unfinished
task with a remaining estimate counts with that, every other task with its
estimate. A team's capacity is the sum of its people (see Capacity). A cell
whose load exceeds the capacity is highlighted. Loads follow every change of a
task or a capacity. The board reads everything from Redmine each time it is
opened and keeps no copy of it.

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

## Dependencies

A dependency between two tasks is a Redmine relation of the configured type:
"precedes / follows" (default) or "blocks / blocked by". The board flags a
dependency that the plan violates: the dependent task is planned in the same
iteration as its predecessor, or in an earlier one. Both cards get a warning
symbol whose tooltip names the other task and its iteration. Tasks without an
iteration are not flagged, and neither are other relations; in particular a
follow-up task linked as a duplicate of its original never causes a warning.
The flags follow every change of a task or relation, on the board or in
Redmine.

## Forecast

For every person and iteration, the board forecasts when each task is worked
on. The tasks assigned to the person are scheduled one after another from the
iteration's start date, in rank order (see the rank field). A task takes the
days that count as its load: the remaining estimate if it is unfinished and
has one, otherwise the estimate. Per working day the person gets done their
capacity for the iteration divided by its working days, or one day if no
capacity is set. Redmine's non-working days and the person's absences are
skipped. Each card shows its forecast start and end date.

Two findings are flagged on the cards:

- the task is forecast to end after its iteration. A task that may overlap
  (see the overlap field) may end in the next iteration and is flagged only if
  it ends after that one;
- the task is forecast to start before a task it depends on is forecast to be
  done, also across people and teams. This checks dependencies by day, where
  the dependency flags above check them by iteration.

A task has no forecast without an estimate, without an assignee who is on the
board, or while its iteration has no start date. The forecast is only computed
and shown, after every change on the board or in Redmine: it never changes an
issue's start or due date.

## Capacity

"Capacity" on the board opens the capacity table of the selected PI: one row per
person, grouped by team, and one column per iteration. A capacity is the number
of days the person can work in the whole iteration, before absences. Empty
means "not set"; 0 means the person cannot work at all. A team's capacity in an
iteration is the sum of its people. Everyone who may view the board can read
the table, "Manage capacity" allows editing it. Capacities are the only data
the plugin stores itself (table `pi_board_capacities`); they are removed with
their user or version.

## Absences

An absence is an ordinary Redmine issue of an absence tracker, in any project:
its assignee is away from the start date to the due date, both included. So
absences keep Redmine's history and permissions, and the plugin stores nothing
about them. Only absences the viewer may see in Redmine are shown and counted;
a private absence stays private. An absence without a start or due date counts
nowhere; the capacity table lists such absences.

An absence reduces the person's capacity in every iteration it overlaps, in
proportion to the working days it removes: 3 absent days in an iteration of 10
working days leave 70 % of the capacity. Redmine's non-working days
(Administration → Settings → Issue tracking) are never absent days. An
iteration without a start date cannot be reduced.

With "Edit program board" and Redmine's permission to add issues in the absence
project, the board creates an absence for a person and a date range, named
"Absence: <name>", as the acting user. The dates of an absence can be changed
by whoever may edit that issue in Redmine. Absences are deleted in Redmine
itself.

## Permissions

| Permission | Allows |
|------------|--------|
| View program board | open the board and the capacity table (read-only) |
| Edit program board | create, move and edit tasks, manage dependencies, add features, add absences (members only) |
| Manage capacity | enter each person's capacity per iteration (members only) |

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
