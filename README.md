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
  are locked iterations: no cards can be moved into them. If several versions
  have the same iteration name, the project's own version is used, otherwise the
  oldest one.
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
  PI a feature is planned for, e.g. `2026-PI4`. The optional *remaining estimate
  field* (numeric issue custom field) holds a task's remaining work. Without it,
  the spillover functions show a notice. All efforts are in hours: a task's
  estimate is its Redmine *Estimated time*. The PI field must be enabled for all
  feature trackers, the remaining estimate field for all task trackers, and both
  for all projects of the board; the board lists any gap as a configuration
  problem.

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
