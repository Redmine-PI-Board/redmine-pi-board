# Plan check

The plan check shows whether the plan is complete and consistent, so that it
is final at the end of PI Planning and Iteration Planning. The button
"*n* findings" in the toolbar shows the count and opens the tab **Plan
check** of the side panel.

![Plan check tab with selectors All teams and Whole PI, folded checks with counts, and the unfolded check Dependencies in the wrong order showing three findings for Mia Schneider in 2026-PI5-I2, each with a Show on the board button.](img/side-plan-check.png)
/// caption
    attrs: {id: fig-plan-check}
The Plan check tab with the check "Dependencies in the wrong order" unfolded; findings are grouped by person and iteration.
///

The checks, as they are named in the tab:

| Check | Finds |
|:---|:---|
| PI-Features without tasks | open PI-Features of the PI without any task, done or not, so no feature is forgotten; **Break down** opens its breakdown |
| Tasks without estimate | open tasks without estimate |
| Tasks without assignee | open tasks without assignee |
| Tasks without PI-Feature | open tasks without a PI-Feature as parent |
| Tasks without iteration | open tasks in **Unplanned** (the PI backlog) |
| Dependencies in the wrong order | red dependencies, including a forecast start before the predecessor is done |
| Dependencies within one iteration | orange dependencies |
| Teams over capacity | team cells (Teams view) or team lines (People view) whose load exceeds the capacity |
| People over capacity | people whose load in an iteration exceeds their capacity after absences; with a capacity of 0 also tasks without an estimate |
| People with work but no capacity set | people with work in an iteration without a capacity, as soon as anybody has a capacity in the PI |
| Forecast | tasks forecast to end after their iteration |
| Absences without dates | absences without a start or due date |

/// caption | <
    attrs: {id: tbl-checks}
The checks of the plan check
///

Using the tab:

- Each check folds and unfolds with a click on its name; with more than 50
  findings all checks start folded. Findings are grouped by person and
  iteration.
- **All teams** and **Whole PI** narrow the findings to a team and an
  iteration.
- Each finding links to its issue. **Show on the board** scrolls to the
  card, the cell or the lane and highlights it; a collapsed row or a capped
  cell opens first. Nothing happens if the lane filter hides it.
- Done tasks are not checked for estimate, assignee, PI-Feature and
  iteration. The tab follows every change, on the board or
  in Redmine, with the board's refresh.

## Proposals: Propose fixes and Propose a plan {#sec-proposals}

With "Edit program board", the Plan check tab starts with two buttons that
propose moves: **Propose fixes** and **Propose a plan**. Both work the same
way, and nothing changes before you apply:

1. Click the button. A dialog opens with one row per task: the task
   (**Task**), its person (**Assignee**; a person the board picks reads
   "*name* (proposed)"), where it is and where it would go (**Move**), and
   the reason (**Why**), for example "After #1023 in 2026-PI5-I2, forecast to
   be done on 26.11.2026." or "The first open iteration with room.".
2. Every move is ticked. Untick the ones you do not want.
3. Click **Apply the ticked moves**. Each ticked move is saved on its own as
   an ordinary issue change by you through the board's write path, so
   Redmine's permissions, workflow, validations and history apply, and a task
   someone changed since the dialog opened is not overwritten. The column
   **Result** shows "Saved" or Redmine's message per row, the dialog reports
   "*n* of *m* moves saved.", and the board refreshes.

### Propose fixes {#sec-propose-fixes}

**Propose fixes** moves the dependent task of every red dependency
([Three warning levels](dependencies.md#sec-dep-levels)) to the first iteration of the PI after its predecessors
that

- is open (neither locked nor closed) and has not ended yet,
- starts after the predecessor's forecast end, where the forecast knows it,
- and in which the task's person still has room for the task's load: their
  capacity after absences, minus their cards there and the moves proposed
  before. An unassigned task only needs an open, later iteration.

Chains are fixed in one go: tasks are taken in dependency order, and a task
whose predecessor is moved up to or past its iteration moves too. If no
iteration of the PI fits, the row says "No iteration in this PI has room."
and offers no move. Without red dependencies the dialog says "There are no
red dependencies to fix.".

![Dialog Propose fixes with a table of tasks, each with a checkbox, the assignee, the move from one iteration to a later one, the reason, and the button Apply the ticked moves.](img/plan-check-propose-fixes.png)
/// caption
    attrs: {id: fig-propose-fixes}
Propose fixes: proposed moves of the dependent tasks of red dependencies, each ticked, with the reason.
///

### Propose a plan {#sec-propose-plan}

**Propose a plan** places every open task of the PI's PI-Features that has no
iteration yet:

- Tasks are taken by the rank of their feature in the PI backlog, then by
  their own rank.
- Each task goes to the first open iteration of the PI after all its
  predecessors (planned, or proposed earlier in the same plan) that has not
  ended yet and in which its person still has room; the capacity the tasks
  before it take counts.
- A task keeps its assignee. A task without an assignee gets the person of
  its team who has room the earliest, and of those the one with the most
  room left (this needs the setting "Team of a person"). A task without a
  team stays unassigned and only gets an iteration.
- A task without an estimate takes no room but still waits for its
  predecessors.
- A task that waits for a task without an iteration ("Waits for #*id*, which
  has no iteration."), or that fits no iteration, says so and offers no move.

If the features have no open tasks without an iteration, the dialog says "The
PI-Features of this PI have no open tasks without an iteration.".

![Dialog Propose a plan with a table of unplanned tasks, each with a checkbox, the assignee or a proposed person, the move from Unplanned to an iteration, the reason, and the button Apply the ticked moves.](img/propose-plan.png)
/// caption
    attrs: {id: fig-propose-plan}
Propose a plan: an iteration and, where missing, a proposed person for each unplanned task.
///

!!! warning "A simple rule"

    The proposals are a greedy heuristic: they take one task after the other and
    the first iteration that fits, and they know nothing about who is best at what
    or what else matters to the teams. A person without a capacity for an
    iteration counts as having room. Check the moves before you
    apply them.
