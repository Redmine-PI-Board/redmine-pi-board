# Spillovers and carry-over

A spillover is a task that is not finished at the end of its iteration. The
board helps in three places: the spillover review for Iteration Planning,
the carry-over button on the card, and the expected spillovers before PI
Planning.

## Spillover review {#sec-spillover-review}

**Spillovers**, in the project menu and in **More**, opens the spillover
review: the unfinished tasks of an iteration, by
team, each with its issue, subject, PI-Feature, assignee, status, estimate
and remaining estimate in days. It starts with the iteration that ended
last; choose another in **Iteration**. The tasks are those the board shows in
that iteration, so the review and the board always agree. Everyone who may
view the board can open it. Without a remaining estimate (setting *Remaining
estimate field*), the review says so and, for administrators, links to the
plugin settings.

![Spillover review page with the iteration selector 2026-PI5-I1, the link Hours spent from 09.11.2026 to 20.11.2026, and a table for Team Brezel with tasks, PI-Features, assignees, status, estimate, remaining estimate and Carry over buttons.](img/spillover-review.png)
/// caption
    attrs: {id: fig-spillover-review}
The spillover review of 2026-PI5-I1, with a "Carry over to 2026-PI5-I2" button per task.
///

The review links to Redmine's time report for the iteration twice:

- **Hours spent from** *start* **to** *end*: the hours logged between the
  iteration's start and end. They stay with the iteration where the work was
  done, also after a carry-over, but include work on other issues in that
  time;
- **Hours logged on the tasks of** *iteration* (with iterations as target
  versions): by version. Redmine reports a version's spent time from the
  issues assigned to it, so the hours of a carried-over task follow it into
  its new iteration.

## Carry over {#sec-carryover}

With "Edit program board", **Carry over to** *iteration* in the review, and
the button ↷ *iteration* on the card of an unfinished task of an iteration
that has ended (see [figure](board.md#fig-card-carry)), carry the task over to the next iteration
in one action. After the last iteration of a PI that is the first iteration
of the next PI. A locked next iteration takes no task: the review offers no
button for it, and the button on the card answers that the iteration is
locked. What happens depends on the setting *Carry-over mode*
([Carrying over spillovers](administration.md#sec-settings-carryover)):

**Move the task to the next iteration (default).** Only the iteration
changes, as an ordinary issue change by you through the board's write path:
issue number, assignee, team, PI-Feature, relations and history stay, and the
task counts in the load of its new cell with its remaining estimate. Time
entries are not touched; each keeps its date and its issue. Moving is the
default because commits and merge requests are linked to the issue number.

**Create a follow-up task in the next iteration and close the task.** The
button asks "Close #*id* in its iteration and create a follow-up task in
*iteration*?". On confirmation, the board in one step:

- creates a new task in the next iteration with the same subject plus
  "(continued)", the same PI-Feature, assignee and team, and the remaining
  estimate (or, without one, the estimate) as its estimate;
- closes the original task with the status set in *Status of a task with a
  follow-up*; it stays in its iteration with its spent time;
- links the two with Redmine's "duplicated / duplicate" relation, so the
  commits and merge requests of the original stay reachable. That relation
  is no dependency: it causes no line and no warning.

Everything or nothing is saved. Redmine's workflow must allow you to set the
closed status from the task's current status; otherwise the board says so
and changes nothing.

## Expected spillovers before PI Planning {#sec-expected}

Before a PI starts, the Unplanned tab of that PI also lists, under each
feature, the open tasks still planned in the iterations of the previous PI,
marked "Expected spillover from *iteration*". Their features
appear in the PI-Features tab too, so the teams plan them together with the
new work. Expected spillovers count in no load and no plan check of the new
PI. Dragging one onto a row or lane and an iteration carries it over, as an
ordinary change of its iteration; no new issue is created.

![Unplanned tab of 2027-PI1 with feature 1016 and tasks on dashed yellow cards labelled Expected spillover from 2026-PI5-I2 or I3.](img/expected-spillover.png)
/// caption
    attrs: {id: fig-expected}
The Unplanned tab of 2027-PI1 before it starts: open tasks of 2026-PI5 marked as expected spillovers.
///
