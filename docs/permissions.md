# Permissions and history

## Permissions of the plugin {#sec-plugin-permissions}

The module **Program board** of a project brings three permissions, set per
role under Administration → Roles and permissions:

| Permission | Allows |
|:---|:---|
| View program board | open the board, the capacity table, the spillover review and the PI summary (read-only) |
| Edit program board | create, move and edit tasks, carry over spillovers, manage dependencies, add, create and remove features of a PI, add absences, propose and apply fixes and a plan in the plan check (members only) |
| Manage capacity | enter each person's capacity per iteration and import capacities (members only) |

/// caption | <
    attrs: {id: tbl-permissions}
Permissions of the program board
///

![Role settings fieldset Program board with the checked permissions View program board, Edit program board and Manage capacity.](img/role-permissions.png)
/// caption
    attrs: {id: fig-role-permissions}
The permissions of the module Program board on a role.
///

Changing an issue on the board also needs Redmine's own permission in that
issue's project, for example "Add issues", "Edit issues" or "Manage issue
relations", including tracker restrictions and fields the workflow makes
read-only. Without "Edit program board" the board is read-only: no drag and
drop, no **+**, and the Task tab shows the fields read-only. An action you
may not take has no control on the board, and every endpoint checks the
permission again.

The board shows nothing that Redmine hides from you: no issue you may not see,
and no value of a custom field, on issues, versions or people, that you may not
see ([Custom fields](administration.md#sec-settings-fields)).

## Everything is Redmine {#sec-history}

- Every change on the board (moving, creating or editing a task, a
  dependency, a feature's PI, an absence, a carry-over) is an ordinary
  Redmine change by the acting user, with history and Redmine's email
  notifications. Look at an issue's history in Redmine to see who changed
  what.
- Redmine's validations and workflow apply; the board shows Redmine's
  messages when a change is refused.
- Two people changing the same issue cannot overwrite each other
  ([Overwrite protection](board.md#sec-conflict)).
- The plugin never deletes an issue and offers no way to.
- Feature colors, loads, warnings and forecasts are computed and not
  stored.
