# Quick start for users

This page is enough to read the board and to move a card.

## Open the board {#sec-open}

1. Open the project of your Agile Release Train in Redmine.
2. Click **Program board** in the project menu.
3. The board opens with the PI that contains today, otherwise the next one.
   Choose another PI in the selector **PI** at the top left.

If the project menu has no **Program board**, the module is not enabled in
the project or your role lacks the permission "View program board" (see
[Permissions and history](permissions.md)).

## Read the board {#sec-read}

- Each **column** is an iteration with its name, dates and public holidays.
- In the **People** view each team has a line with the team's load per
  iteration, and below it one lane per person. In the **Teams** view each
  team is one row.
- Each **cell** starts with its load against the capacity, for example
  "5 / 8 d · 5 cards · ⚠ 3": 5 days of work planned, 8 days of capacity,
  5 cards, 3 of them with a warning. A load above the capacity is red.
- Each **card** is a task. Its left edge has the color of its PI-Feature.
  The first line shows the issue number and the subject, the second line
  the remaining estimate and estimate in days, the forecast dates, the
  dependency button (if there are dependencies) and the status.
- A red ⚠ and a light red card mean a problem with this task; hover the
  symbol to read it.

## Move a card {#sec-move-quick}

You need the permission "Edit program board".

1. Drag the card to another cell. The cell's column is the new iteration,
   its row the new team; in the People view, its lane is the new assignee.
2. Drop it. The change is saved at once as a normal issue update by you and
   appears in the issue's history. Loads, warnings and the plan check
   update.
3. If Redmine refuses the change, for example because a field is read-only
   for your role, the card returns to its place and a message under the
   toolbar names the reason.

!!! tip "Keyboard alternative"

    Every move can also be made without dragging: click the card (or press
    Enter on it) and change **Iteration**, **Team** or **Assignee** in the Task
    tab of the side panel ([Task](board.md#sec-task-tab)), then **Save**.
