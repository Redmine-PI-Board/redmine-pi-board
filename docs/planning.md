# Planning on the board

Every change in this page needs the permission "Edit program board" and
Redmine's own permissions for the change ([Permissions and history](permissions.md)).

## Create a task in a cell {#sec-create}

1. Click **+** in the corner of a cell (tooltip "Add task"). The dialog
   **New task** opens.
2. **Team** and **Iteration** are prefilled from the cell, in the People
   view also **Assignee**; change them if needed.
3. Find the PI-Feature in **Search the features of this PI** and pick it
   from the list.
4. Choose the **Type** (a task tracker), enter the **Subject** and the
   **Estimate (days)**, and pick the **Assignee**.
5. Optionally enter a **Description** and **Predecessors (optional)**,
   searched among the tasks of the PI by number or subject; a task of another PI
   is found by its number.
6. Click **Create task**.

![Dialog New task with Team, Iteration, a feature search with a list of features, Type, Subject, Estimate in days, Assignee, Description, Predecessors and the buttons Create task and Close.](img/add-task-dialog.png)
/// caption
    attrs: {id: fig-add-task}
The dialog New task, opened from a cell of Elena Steiner in 2026-PI5-I4.
///

Subject, PI-Feature, estimate and assignee are required. The task is an
ordinary Redmine issue with the feature as parent, in the feature's project
(or, with subprojects as teams, in the project of its team); a predecessor
is a relation of the dependency type. Redmine's rules and messages apply,
and if one of them refuses the task, nothing is created.

## Type days {#sec-typing-days}

Estimates, remaining estimates and capacities are typed in days, with a point
or a comma and with or without the zero before it: "0.5", "0,5", ".5" and ",5"
are the same. Up to two decimals are kept and shown as typed. A number with
more, such as "0.333", is refused with a message.

## Edit a task {#sec-edit}

Click the card and change its fields in the Task tab ([Task](board.md#sec-task-tab)). The
panel changes the issue in one step, with the same overwrite protection as
a move.

## Move and reorder cards {#sec-move}

Drag a card to another cell:

- **Teams view**: the target version (or iteration field) becomes the cell's
  iteration and the team becomes the cell's row.
- **People view**: the card also gets the lane's person as assignee and
  that person's team, in one change. The "Unassigned" lane removes the
  assignee. If Redmine does not allow the person as assignee of the task,
  the move is refused and nothing changes.
- **Unplanned tab**: dropping a card there removes its iteration
  ([Unplanned: the PI backlog](board.md#sec-unplanned-tab)).

Locked and closed iterations accept no cards. With subprojects as teams, a
move to another team's row moves the issue to that subproject; the board
refuses the move if the iteration is not shared with that project, its
tracker is not enabled there, or cross-project subtasks are not allowed.
If the task's assignee cannot be assigned in the new team's project (for
example, they are not a member of it), the board asks who takes the task
over there: pick one of the people listed, or "Nobody" to leave it
unassigned, and choose **Move**. The move and the new assignee are saved
together as one change. **Cancel** (or Escape) puts the card back and
changes nothing. The Task tab of the side panel refuses a change of
the team for the same reason: choose another assignee or none in its form
and save again.

**Order.** With a rank field, the cards of a cell are in rank order, and a
card can be dropped at a position, also in another cell, where it keeps
that position. A reorder saves only the moved card, as a normal issue
update. Ranks are spaced apart (1000, 2000, …); only when a cell has no gap
left, or cards without a rank, are its ranks renumbered, in one step. Cards
without a rank follow the ranked ones, by priority and issue number. In the
People view the order is that of the lane, which is the order in which the
forecast schedules the person's work ([Forecast](dependencies.md#sec-forecast)). Without a rank field,
cards are ordered by priority and issue number and cannot be reordered.

## Add and remove the features of a PI {#sec-pi-scope}

In the Unplanned tab:

- **Add feature** searches the open features by number or subject that are
  not yet in the PI. **Add feature** next to a result
  sets its PI field to the selected PI.
- **New feature** creates a feature for the PI: **Project**, **Subject**,
  optional **Description** and **Estimate (days)**, then **Create**. The feature gets a feature tracker usable in the
  project and the selected PI.
- The menu **⋯** ("More actions") of a feature in the PI-Features tab has
  **Remove from PI**. It asks
  first and lists the tasks of the feature planned in the PI, which keep
  their iteration. No issue is deleted.

**Add feature** and **Remove from PI** are ordinary changes of the
feature's PI field; **New feature** creates an issue with it set.

![Dialog Add feature with a search field and six results, each with its project and PI and an Add feature button.](img/add-feature-dialog.png)
/// caption
    attrs: {id: fig-add-feature}
Add feature: searching the open features.
///

![Dialog New feature with Project, Subject, Description, Estimate in days and the buttons Create and Close.](img/new-feature-dialog.png)
/// caption
    attrs: {id: fig-new-feature}
New feature: create a feature for the selected PI.
///

![Feature #1016 in the PI-Features tab with its opened three-dot menu showing the button Remove from PI.](img/feature-menu.png)
/// caption
    attrs: {id: fig-feature-menu}
The feature menu with Remove from PI.
///

## Break a feature down {#sec-breakdown}

**Break down**, on a feature in the Unplanned tab, under the selected feature
in the PI-Features tab, or on a finding of the plan check, opens the
feature's breakdown:

- the feature, with its estimate (from the feature estimate field if one is
  configured, otherwise its estimated time);
- all its tasks with number, subject, estimate, assignee and iteration;
- the sum of the task estimates against the feature's estimate: "*n* d not
  yet broken down", "*n* d over the estimate" or "Fully broken down". For a
  feature without an estimate it shows only the sum and "The feature has no
  estimate.".

![Dialog Breakdown of 1016 with a table of eleven tasks, each with assignee and iteration selectors, the sum of the tasks 19.25 d, and the fields Type, Name, Estimate in days and the button Add.](img/breakdown.png)
/// caption
    attrs: {id: fig-breakdown}
The breakdown of #1016: tasks with person and iteration lists, the sum, and the input line for a new task.
///

**Add tasks with the keyboard.** The input line under the table has, in one
line and in this order, **Type** (a task tracker), **Name** and **Estimate
(days)**, and then, set apart, **Add**.

1. Choose the type (it is kept for the next task).
2. Type the name, press Tab, type the estimate in days.
3. Press Enter in any field, or click **Add**. The task is in the table at
   once and the focus returns to **Name**: type the next one without waiting.
   Until the task is saved its line says **Saving…**. If Redmine refuses it, the
   message says why, and the task is back in the fields; if you are already
   typing the next one, it stays in the table with the reason and
   **Edit again**.

The new task is an ordinary Redmine issue with the feature as parent, in the
feature's project, with the chosen task tracker, without iteration and
assignee. It appears in the table and under its feature in the Unplanned
tab. If the tracker requires more fields, the message names them and links
to Redmine's own "New issue" form (**Open the full form**), filled in with
what was typed.

**Assign from the breakdown.** Each open task has a list for its person and
one for its iteration. A change is saved at once, like a drop on a lane, so a
breakdown can be planned without leaving the dialog: choose the person and right
after it the iteration, both are saved. A person brings their team along. The
issue number of a task opens the issue in a new browser tab.

Several people can work in the same breakdown. It shows what the others change
as soon as the board does, without touching the list you are in or what you are
typing. Whether your own changes are saved stands at its foot
([Is it saved?](board.md#sec-saved)).

## Let the board propose a plan {#sec-planning-proposals}

**Propose a plan**, in the Plan check tab, suggests an iteration (and, where
missing, a person) for every unplanned task of the PI's features; **Propose
fixes** suggests moves for the red dependencies. Both only propose: nothing
changes before you apply the moves you ticked. See [Proposals: Propose fixes and Propose a plan](plan-check.md#sec-proposals).
