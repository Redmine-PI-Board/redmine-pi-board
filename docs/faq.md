# Troubleshooting and FAQ

**The project menu has no "Program board".**
Enable the module **Program board** in the project (see [figure](administration.md#fig-modules)) and give
your role "View program board".

**The board says "The program board is not configured yet:".**
The listed settings are missing; at least one feature tracker and one task
tracker are needed ([Trackers](administration.md#sec-settings-trackers)).

**"No PIs found."**
With the calendar **Versions**, no version available to the project matches
the iteration name pattern. Check the version names (e.g. `2026-PI4-I2`),
that the versions are shared with the project, and the pattern. With the
calendar **In the plugin**, the PI Board calendar has no iterations yet
([PIs and iterations](administration.md#sec-settings-iterations)).

**The PI selector is empty at first: "No current or upcoming PI. Choose one."**
All PIs are in the past. Choose one in the selector.

**A card I expect is missing.**
Check the filters under the toolbar and **Reset card filters** or **Show all
lanes**; a full cell may hide it behind "+ n more"; you may lack Redmine's
permission to see the issue; or the task is in a closed or archived
subproject, or its tracker is no task tracker.

**I cannot drag cards.**
You lack "Edit program board".

**My move was refused.**
Read the message under the toolbar. Common reasons: the target iteration is
locked or closed (lock symbol in its header); Redmine's workflow makes
the target version, the team field or the assignee read-only for your role;
the person cannot be assigned to the task; the issue was changed by someone
else meanwhile (refresh and repeat); with subprojects as teams, the
iteration is not shared or the tracker is not enabled in the team's project.

**The board says that I am no longer signed in.**
Your login has ended, after the time the administrator has set or because you
signed out in another tab. Click **Sign in again**. What you typed stays in the
first tab ([Live updates and refresh](board.md#sec-refresh)).

**The board says that Redmine does not answer, but Redmine works.**
Reload the page. If a single sign-on stands in front of Redmine, its login may
have ended, and the board cannot see the difference.

**My dependency was refused.**
The message says why and what you can do ([Create and remove
dependencies](dependencies.md#sec-dep-create)).

**A load shows "5 d" or "4 / ? d" instead of "4 / 8 d".**
No capacity is set for the person or the team in that iteration
([Capacity](capacity.md#sec-capacity-table)). The question mark says that others in
the PI have one, so this one was probably forgotten.

**A card has no forecast dates.**
It has no estimate, no assignee on the board, or its iteration has no start
date ([Forecast](dependencies.md#sec-forecast)).

**The spillover review says no remaining estimate is configured.**
The administrator chooses Redmine's estimated remaining time or a custom field in *Remaining estimate field* ([Custom fields](administration.md#sec-settings-fields)).

**"Carry over" in follow-up mode is refused.**
The workflow does not let you set *Status of a task with a follow-up* from the
task's status, or the status is not set ([Carrying over spillovers](administration.md#sec-settings-carryover)).

**An absence does not reduce the capacity.**
It needs a start and a due date, its tracker must be an absence tracker, its
iteration needs a start date, and you must be allowed to see the issue.

**Others' changes take longer than a second or two.**
Look at the settings first: an installation from version 2.1.0 or older keeps
its own, with live updates off and a check every 30 seconds. If live updates are
on and do not arrive, the boards check at the refresh interval. Check the
application server and, if there is one, the reverse proxy (websocket upgrade,
`Host`, `X-Forwarded-Proto`)
([Live updates over websockets](administration.md#sec-websockets)). All
recommendations are in [Recommended settings](administration.md#sec-tuning).

**Two people moved the same card at once.**
The second move is refused, the board shows where the card is now, and the
message says who moved it; nothing is overwritten
([Overwrite protection](board.md#sec-conflict)).

**Can we break down the same PI-Feature together?**
Yes. Everyone opens its breakdown and adds and plans tasks at the same time; the
tasks of the others appear while you type
([Break a feature down](planning.md#sec-breakdown)).

**Can I undo a change?**
Every change is in the issue's history in Redmine; change the field back on
the board or in Redmine.

**Does the board delete issues?**
No. Close a task that is no longer needed with a suitable status.
