# Dependencies

A dependency between two tasks is a Redmine relation of the configured type:
"precedes / follows" (default) or "blocks / blocked by". Only relations of
this type are dependencies of the board; other types, such as "relates to"
or "duplicates", are neither shown nor changed by it. Dependencies created in
Redmine appear on the board too.

## Create and remove dependencies {#sec-dep-create}

Click the dependency button of a card ("←1", "→2"), or open the card's Task
tab. The dialog "Dependencies of #*id*" lists the **Predecessors** (the
tasks it depends on) and the **Successors** (the tasks that depend on it),
each linked to its issue. A card without dependencies
has no button; use its Task tab.

![Dialog Dependencies of 1023 with Predecessors None, Successors 1024 with a Delete button, and the field Search the tasks of this PI by number or subject.](img/dependencies-dialog.png)
/// caption
    attrs: {id: fig-dependencies}
The dependencies of #1023: no predecessor, one successor, and the search to add one.
///

With "Edit program board" and Redmine's permission "Manage issue relations":

1. Under **Add a dependency**, search the tasks of the PI over all teams by
   number or subject. The tasks that the PI backlog shows as expected spillovers
   are found too. Any other task, also one of an earlier PI or one that is done, is
   found by its number.
2. Choose the result as **Predecessor** or **Successor**.
3. To remove a dependency, click **Delete** next to it.

Each change is an ordinary Redmine relation, recorded in the history of both
issues. With "precedes / follows", Redmine may move the start date of the
successor, as in its own relation form; "blocks / blocked by" never changes dates.

If Redmine refuses a dependency, nothing is created, and the message says why:

| Why it is refused | What you can do |
|:---|:---|
| One task already waits for the other, directly or through other tasks. | Choose the other direction, or remove the dependency that is in the way. |
| One task is a subtask of the other. | Choose another task. |
| The two have another relation in Redmine, such as "relates to". | Remove that relation on the task's page in Redmine first. |
| They are in different projects, and Redmine does not allow that. | An administrator can allow it: Administration → Settings → Issue tracking → *Allow cross-project issue relations*. |
| Your role may not manage issue relations. | An administrator can give it the permission "Manage issue relations". |

/// caption | <
    attrs: {id: tbl-dep-refused}
Why a dependency is refused
///

## Three warning levels {#sec-dep-levels}

Each dependency has one of three levels. The cards, the dependency lines and
the plan check use the same levels.

| Level | Rule | Card | Line |
|:---|:---|:---|:---|
| **Red** | The dependent task is planned in an earlier iteration than its predecessor, or is forecast to start before its predecessor is done ([Forecast](#sec-forecast)). | Both cards: red ⚠, light red background; the tooltip names the other task and its iteration. | red, dashed |
| **Orange** | Both tasks are in the same iteration, the order is not violated, and it is not the blue case of one person below: the tasks belong to different people, one is unassigned, or the forecast cannot tell (no estimate, a task ending after the iteration). | Both cards: ⇄ in dark orange, light orange background. | orange, dotted |
| **Blue** | The predecessor is planned in an earlier iteration (also of an earlier PI) and nothing is violated; or both tasks are in the same iteration, assigned to the same person, and the forecast has the person work them in order and within the iteration. | nothing | blue, solid |

/// caption | <
    attrs: {id: tbl-levels}
Levels of a dependency
///

Tasks without an iteration have no level, and neither do other relations; a
follow-up task linked to its original as a duplicate ([Carry over](spillovers.md#sec-carryover)) never
causes a warning. The levels follow every change of a task or relation, on
the board or in Redmine. Because the lines differ in style as well as color,
the levels can be told apart without color. Each line color has a contrast of
at least 3:1 against a white card.

## Dependency lines {#sec-lines}

**Lines → Show dependency lines** chooses **Off**, **Selected card or cell**
or **All**. The menu also holds the legend.

![Open menu Lines with the selector Show dependency lines and a legend: the arrow points from the dependent task at the task it waits for; blue fine, orange take a look, red wrong.](img/lines-menu.png)
/// caption
    attrs: {id: fig-lines-menu}
The Lines menu with its legend.
///

- A line runs from the dependent task to its predecessor, with the arrowhead
  at the predecessor ("the arrow points at the task it waits for").
- Its color and style follow its level (see [table](#tbl-levels)).
- With **All**, every dependency between two cards of the board is drawn.
- Clicking a card (or pressing Enter on it) shows only that card's lines,
  drawn thicker, and marks the cards it is connected to; clicking it again, clicking next to the cards or
  pressing Escape ends it. With **Selected card or cell**, lines appear only
  for the selected card.
- The lines follow the cards when they are moved, scrolled or refreshed. A
  line to a card hidden behind "+ n more" ends at the cell's edge; in the
  overview, lines connect the cells.

![Board section of Team Zopf with red dashed curved arrows between cards in iterations I2, I3 and I4.](img/dependency-lines.png)
/// caption
    attrs: {id: fig-lines-all}
All dependency lines of Team Zopf: mostly red dashed lines of dependencies in the wrong order.
///

![Card 4195 framed in orange with two red dashed arrows pointing at it from other cards; the Task tab of 4195 open on the right.](img/dependency-lines-selected.png)
/// caption
    attrs: {id: fig-lines-selected}
Only the lines of the selected card #4195, which has two successors.
///

## Forecast {#sec-forecast}

For every person and iteration, the board forecasts when each task is worked
on:

1. The tasks assigned to the person in the iteration are scheduled one after
   another from the iteration's start date, in rank order.
2. A task takes the days that count as its load: the remaining estimate if it
   is unfinished and has one, otherwise the estimate.
3. Per working day the person gets done their capacity for the iteration
   divided by its working days, or one day if no capacity is set.
4. Redmine's non-working days, public holidays (if switched on) and the
   person's absences are skipped.

Each card shows its forecast start and end date. Two findings are flagged:

- the task is forecast to **end after its iteration**. A task that may
  overlap (overlap field) may end in the next iteration and is flagged only
  if it ends after that one;
- the task is forecast to **start before a task it depends on is done**,
  also across people and teams. This checks dependencies by day, where the
  levels check them by iteration; such a dependency is red.

A task has no forecast without an estimate, without an assignee who is on
the board, or while its iteration has no start date. The forecast is only
computed and shown; it never changes an issue's start or due date.
