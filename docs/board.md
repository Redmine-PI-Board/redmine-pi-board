# The board in detail

## Views: People and Teams {#sec-views}

When the administrator has set "Team of a person" ([Teams](administration.md#sec-settings-teams)), the
switch **Lanes: People | Teams** above the board chooses the view. People is
the default; the choice is part of the address.

**People view** (see [figure](index.md#fig-board-people)). Under the header line of each team,
which shows the team's load per iteration, there is a lane for each member
of the team and, while the team has cards without assignee, an
"Unassigned" lane. A card is in the lane of its assignee. An assignee who
is no member of a team, such as a group or someone who left, gets a lane
too, so no card disappears. A person without a team has a lane only while
cards of the PI are assigned to them, so stakeholders, coaches and viewers
do not fill the board with empty lanes. "No team" appears only while it has
a lane. In this view no card names its person, because the lane does.

**Teams view**. Each team is one row; tasks without a team
are in a "No team" row. Rows are sorted by name. A card shows the initials
of its assignee, with the full name as tooltip ("U" for unassigned).

![Program board in the Teams view with rows Team Brezel and Team Zopf, cards with initials such as JW and ES, and the plan check tab open on the right.](img/teams-view.png)
/// caption
    attrs: {id: fig-teams-view}
The Teams view, filtered to Team Brezel and Team Zopf. Cards show their assignee's initials at the right of the second line.
///

## The toolbar {#sec-toolbar}

All controls of the board are above it.

![Toolbar with the PI selector, Refresh, the last update time, the lane switch People and Teams, the filter menus Teams, People and Status, the checkboxes Show everyone and Hide closed tasks, the search field with previous and next buttons, Only me, the Level selector, the menus Lines and Rows, the findings button, Focus, Panel and More.](img/toolbar.png)
/// caption
    attrs: {id: fig-toolbar}
The toolbar of the board.
///

| Control | What it does |
|:---|:---|
| **PI** | Chooses the PI. The list holds every PI found in the iteration names, with its dates. |
| **Refresh**, *Last updated* | Loads the current state without reloading the page, and shows when the board last checked ([Live updates and refresh](#sec-refresh)). |
| **Lanes: People \| Teams** | Switches the view ([Views: People and Teams](#sec-views)). |
| **Teams**, **People** | Filter menus for the lanes; **People** in the People view ([Filters](#sec-filters)). |
| **Show everyone** | People view: also shows the lanes of people without a team who have no work in the PI. |
| **Status**, **Hide closed tasks** | Card filters ([Filters](#sec-filters)). |
| **Search by number or subject**, ‹ › | Find as you type ([Search](#sec-search)). |
| **Only me** | People view: shows only your own lane; offered to everyone who has a lane. |
| **Level** | Cards, Compact or Overview ([Levels: Cards, Compact, Overview](#sec-levels)). |
| **Lines** | Dependency lines and their legend ([Dependency lines](dependencies.md#sec-lines)). |
| **Rows** | Cards per cell, **Collapse all**, **Expand all** ([Cells and "+ n more"](#sec-cells), [Rows: names in view, collapse](#sec-rows)). |
| *n findings* | Number of plan check findings; opens the Plan check tab ([Plan check](plan-check.md)). |
| **Focus** | Focus mode ([Focus mode](#sec-focus)). |
| **Panel** | Opens and closes the side panel ([The side panel](#sec-side)). |
| **More** | Links to **Capacity**, **Spillovers** and **PI summary**. |

/// caption | <
    attrs: {id: tbl-toolbar}
Controls of the toolbar
///

Menus open on click, Enter or Space and close on Escape, a click outside or
**Apply**. Every control can be reached with Tab and shows a focus outline.
A refused move, carry-over or "Remove from PI" shows its message directly
under the toolbar, with a close button (×).

![Open menu More with the links Capacity, Spillovers and PI summary.](img/more-menu.png)
/// caption
    attrs: {id: fig-more-menu}
The menu **More** with the links to the other pages of the board.
///

The board remembers per project, in your browser, the level, the cards per
cell, collapsed rows and iterations, focus mode, the dependency lines and the
side panel with its tab. These choices are yours alone; other users keep
their own. Filters and the search are part of the address instead, so
they can be shared as a link.

## Cards {#sec-cards}

A card is drawn in two lines:

- **first line**: the issue number (a link to the issue), symbols, and the
  subject, which wraps onto a second line and is cut after two lines; the
  full subject is in the tooltip;
- **second line**: the estimate in days, the forecast dates, the dependency
  button, the status exactly as Redmine names it, the priority if it is not
  the default priority, and in the Teams view the assignee's initials.

The estimate reads "remaining / estimate d" for an unfinished task with a
remaining estimate, for example "0.75 / 1 d", otherwise only the estimate,
or "no estimate". Forecast dates are short ("23.11 – 26.11"); the tooltip has
the full dates. The dependency button appears only when the task has
dependencies: "←1" means one predecessor, "→2" two successors, "←1 →2" both.

![Five task cards in one cell; #1032 shows the priority High, #1023 has a red warning symbol and a dependency button showing arrow right 1, #1029 has an overlap arrow.](img/cell-cards.png)
/// caption
    attrs: {id: fig-cell-cards}
A cell of Jonas Widmer in 2026-PI5-I2: a card with priority "High", cards with warnings, a card that may overlap (↦) and cards with dependency buttons.
///

The **left edge** of every card is 4 px in the color of its PI-Feature, in
every state. The colors come from a fixed palette and are derived from the
feature's issue number, so they are the same for every user and stored
nowhere; the feature list in the side panel is the legend. The other
markers are listed in the [table](#tbl-markers) and shown in the [figure](#fig-card-states) below.

| Marker | Meaning |
|:---|:---|
| red ⚠, light red card | A warning: a dependency in the wrong order, a forecast start before a predecessor is done, or a forecast end after the iteration. The tooltip of the symbol names each problem. |
| ⇄ in dark orange, light orange card | A dependency within the same iteration that deserves a look ([Three warning levels](dependencies.md#sec-dep-levels)). |
| ↦ | The task may run on into the next iteration (overlap field). |
| ◇ and a dotted left edge | The task has no PI-Feature as its parent. |
| ✓, grey card | The task is closed. |
| dashed border, "Expected spillover from …" | An open task of the previous PI ([Expected spillovers before PI Planning](spillovers.md#sec-expected)). |
| priority label, for example "High" | The task's priority, if it is not the default priority. |
| ↷ *iteration* button | Carry over: the task is unfinished and its iteration has ended ([Carry over](spillovers.md#sec-carryover)). |
| tags | The issue's tags, if the plugin Additional Tags is installed; a few on the card, the rest in a tooltip. |

/// caption | <
    attrs: {id: tbl-markers}
Markers on a card
///

<div class="grid" markdown>

<div markdown>

![Card #1050 with a red warning symbol on a light red background.](img/card-warning.png)
/// caption
    attrs: {id: fig-card-warning}
Warning
///

</div>
<div markdown>

![Card #4353 with an orange double-arrow symbol on a light orange background.](img/card-caution.png)
/// caption
    attrs: {id: fig-card-caution}
Same-iteration dependency
///

</div>
<div markdown>

![Card #1029 with a blue arrow to a bar symbol after the issue number.](img/card-overlap.png)
/// caption
    attrs: {id: fig-card-overlap}
May overlap
///

</div>
<div markdown>

![Card #4261 with a diamond symbol, a dotted left edge and the text no estimate.](img/card-nofeature.png)
/// caption
    attrs: {id: fig-card-nofeature}
No PI-Feature
///

</div>
<div markdown>

![Grey card #4213 with a check mark and the status DONE.](img/card-closed.png)
/// caption
    attrs: {id: fig-card-closed}
Closed
///

</div>
<div markdown>

![Card #1049 with a yellow button reading 2026-PI5-I2 with a curved arrow.](img/card-carry.png)
/// caption
    attrs: {id: fig-card-carry}
Carry-over button
///

</div>
<div markdown>

![Card #1029 API: create and cancel pre-orders with the tags api, payment and security under its subject.](img/card-tags.png)
/// caption
    attrs: {id: fig-card-tags}
Tags
///

</div>

</div>
/// caption
    attrs: {id: fig-card-states}
States of a card.
///

With the plugin Additional Tags installed and its issue tags switched on, a card shows the tags of its
issue under the subject (see [figure](#fig-card-tags)): the first three, and "+n" for the rest, which a tooltip lists on
hover or keyboard focus. Only users who may view issue tags see them, and the board never changes them.

Hovering a card shows a tooltip with its number, subject, status, assignee
and estimate. The symbols on a card (⚠, ⇄, ↦, ◇, ✓) and its forecast explain
themselves in the same tooltip, on hover or when reached with the Tab key;
pointing at a symbol shows its text, not the card's. Clicking a card selects it: it gets a frame and the Task tab
of the side panel opens ([Task](#sec-task-tab)). Dragging a card does not open the
Task tab. The board offers no way to delete an issue; a task that is no
longer needed is closed with a suitable status.

## Cells and "+ n more" {#sec-cells}

A cell never scrolls. It shows its first cards and a link "+ n more" for the
rest. **Rows → Cards per cell** offers 3, 5, 10 or all; 5 is
the start. "+ n more", or **Show all** under the row's name, opens all cards
of that row; the link then reads **Show fewer**. If cards beyond the cap
match a search or carry warnings, the link says so, for example
"+ 7 more · 7 warnings".

![Cell with the header 20.5 d, 12 cards, 7 warnings, five cards and the link plus 7 more, 7 warnings.](img/cell-more.png)
/// caption
    attrs: {id: fig-cell-more}
A full cell of the 760-card load board: five cards, then "+ 7 more · 7 warnings".
///

The first line of a cell shows the load ("20.5 d"; with a capacity
"5 / 8 d"), the number of cards and the number of warnings. A load over the
capacity is red. If a person has work but no capacity is set, the load is orange
and reads "5 / ? d" ([Load](capacity.md#sec-load)). Cells with tasks without
estimate add "n unestimated".
The **+** button in the corner of a cell (tooltip "Add task") creates a task
in that cell ([Create a task in a cell](planning.md#sec-create)). It is absent in a locked iteration and without
the edit permission. A locked iteration shows a lock symbol in its header and
accepts no cards.

## Rows: names in view, collapse {#sec-rows}

A large board scrolls inside the window: the iteration headers stay on top
and the row names on the left. In the People view the team's line stays
under the iteration header and the person's name under that line.

Under each row's name the board shows its number of cards, in the People
view also the number of people of a team ("4 people · 17 cards"). The arrow
in front of a name collapses the row to its first line; in the People view
the arrow of a team hides all its lanes and keeps its line with the loads.
**Rows → Collapse all** collapses all teams (People view) or all rows (Teams
view); **Expand all** opens them again. Collapsed rows are kept per project.

## Collapse an iteration {#sec-collapse-iteration}

The arrow ◂ at the right of an iteration header collapses that iteration to
a narrow strip that shows only the arrow and the iteration's name, read from
top to bottom. Its cells show nothing and take no cards. The other iterations
share the freed width; where a cell is wide enough, its cards sit side by
side, two or more per line. The arrow ▸ on the strip opens the iteration
again.

Collapsed iterations are kept per project in your browser, so the board looks
the same on your next visit; other users are not affected. The search and
**Show on the board** in the plan check open a collapsed iteration when the
card they go to is in it.

## Levels: Cards, Compact, Overview {#sec-levels}

**Level** changes the density of the board without a reload:

- **Cards**: two-line cards as described above.
- **Compact**: one line per card with number, subject, symbols, the
  dependency button and in the Teams view the initials.
- **Overview**: every card is an 8 × 8 px square in its feature's color. A square with a warning has a red frame, a closed
  card is faded, a task without a PI-Feature is white with a dotted frame.
  Each cell shows its load, a bar of the load against the capacity, its
  number of cards and its warnings. The cap on cards per cell does not
  apply.

In the overview, hovering a square shows the card's tooltip, a click on a
square does what a click on a card does, and squares can be dragged to
another cell like cards. Selecting a PI-Feature or searching fades the other
squares and frames the matching ones.

![The board in the Compact level with one-line cards in the lanes of Elena Steiner and Jonas Widmer.](img/level-compact.png)
/// caption
    attrs: {id: fig-level-compact}
The Compact level: one line per card.
///

![Overview level with ten lanes of team Load A, each cell with load, card count, warnings and many small colored squares.](img/overview-2250-people.png)
/// caption
    attrs: {id: fig-overview-2250}
The Overview level of the 2,250-card load board in the People view: the whole PI on about one screen.
///

![Overview level of the 2,250-card board with rows Load A to Load D, Team Brezel, Team Zopf and No team; dense grids of colored squares per cell.](img/overview-2250-teams.png)
/// caption
    attrs: {id: fig-overview-2250-teams}
The Overview level in the Teams view: one row per team.
///

## Focus mode {#sec-focus}

**Focus** hides Redmine's top menu, header and project menu, so the board
starts near the top of the window. The button shows as pressed
while focus mode is on, and the choice survives a reload. Click **Focus**
again to leave it.

![The program board filling the window from the toolbar down, without Redmine's header and project menu.](img/focus-mode.png)
/// caption
    attrs: {id: fig-focus}
Focus mode: Redmine's header and menus are hidden.
///

## The side panel {#sec-side}

Beside the board there is one panel, 352 px wide and as tall as the board,
with the tabs **PI-Features**, **Unplanned**, **Plan check** and **Task**,
the first three each with its number. It starts open in windows of 1700 px and wider and
closed below. **Panel** in the toolbar and × in the panel open and close it;
whether it is open and which of the first three tabs is shown survive a
reload and a refresh.

### PI-Features {#sec-features-tab}

The tab lists the PI-Features of the selected PI in rank order.
Each line shows a color swatch, the issue number (a link), the subject, the
number of its tasks and the sum of their estimates ("10 tasks · 17.75 d").
Only tasks the board shows count: those in the PI's iterations and the open
ones without an iteration. A feature of another PI, or without a PI, that
has tasks on this board is marked with its PI ("2027-PI2"), or "no PI".
**Filter features** narrows the list by words of the number, the subject or
the PI mark. With "Edit program board",
the menu **⋯** of a feature holds **Remove from PI** ([Add and remove the features of a PI](planning.md#sec-pi-scope)).

![Side panel tab PI-Features with 15 features, each with a colored square, number, subject, task count and days, and a menu button with three dots.](img/side-features.png)
/// caption
    attrs: {id: fig-side-features}
The PI-Features tab.
///

Clicking a feature selects it: its cards keep their colors and get a frame,
all other cards are dimmed. The dimmed cards stay
readable and can still be opened and moved. Under the selected feature
appears **Break down** ([Break a feature down](planning.md#sec-breakdown)). Clicking the feature again, or
pressing Escape, ends the highlight.

![The board with cards of feature 1018 framed in green and all other cards greyed; in the panel feature 1018 is framed and shows a Break down button.](img/feature-selected.png)
/// caption
    attrs: {id: fig-feature-selected}
PI-Feature #1018 is selected: its cards stand out, all others are dimmed.
///

#### Sort, group and filter the features {#sec-features-sort}

Above the list, the features can be sorted by **Rank** (the default),
**Project** or **Priority**, grouped with **Group by project**, and narrowed
by words, by project ("All projects"), by priority ("All priorities"; "No
priority" for features without one) and by **Planned**:

- **All tasks in an iteration**: every task of the feature is planned;
- **Some tasks unplanned**: at least one task has no iteration yet;
- **Not broken down**: the feature has no tasks;
- **Planned or not**: no restriction.

The priority is Redmine's issue priority, or the value of a custom field if
the administrator has chosen one as *Feature priority field*
([Custom fields](administration.md#sec-settings-fields)): for a list field the first
value is the highest priority, for an integer field the smallest number.
Features without a value come last. The choices are kept per project in your browser.

![PI-Features tab with Filter features, Sort by set to Priority, the checkbox Group by project, the selectors All projects, All priorities and Planned or not, and the list of features.](img/features-sort.png)
/// caption
    attrs: {id: fig-features-sort}
The PI-Features tab sorted by Priority, with the controls to group and filter.
///

### Unplanned: the PI backlog {#sec-unplanned-tab}

The tab **Unplanned** is the PI backlog. It lists the
PI-Features of the PI in rank order, each with its Redmine priority and,
for features of other PIs, its PI. Under each feature are its open tasks
without an iteration, in rank order, of all teams. Tasks whose feature is
not listed are in a last group, "Tasks without a PI-Feature". Features
without unplanned tasks are listed only when **Show features with nothing
unplanned** is ticked.

![Side panel tab Unplanned with 21 tasks, the checkbox Show features with nothing unplanned, the buttons Add feature and New feature, and feature groups with Break down buttons and priority labels.](img/side-unplanned.png)
/// caption
    attrs: {id: fig-side-unplanned}
The Unplanned tab with the buttons Add feature and New feature, and features with their unplanned tasks.
///

Planning from the backlog:

- Drag a task from the tab onto a cell: it gets the cell's iteration and
  team (and in the People view the lane's assignee).
- Drag a card from the board onto the tab: it loses its iteration and keeps
  its assignee and team.
- With a rank field and "Edit program board", drag a feature's head to
  reorder the features; only the moved feature is saved.
- **Add feature** and **New feature** add features to the PI; the menu ⋯
  of a feature in the PI-Features tab removes one ([Add and remove the features of a PI](planning.md#sec-pi-scope)); **Break down** opens a feature's
  breakdown ([Break a feature down](planning.md#sec-breakdown)).

### Plan check {#sec-plancheck-tab}

The tab lists the planning problems of the PI; see [Plan check](plan-check.md).

### Task {#sec-task-tab}

A click on a card, or Enter on the card that has the keyboard focus, frames
it and opens the tab **Task** with the card's form:

- **Subject**, **PI-Feature**, **Estimate (days)** and **Remaining estimate
  (days)**, in days, not hours: with *Hours per day* 8, enter 1 for 8 hours
  of work ([how to type days](planning.md#sec-typing-days)); **Assignee**, **Iteration** (or "Unplanned"), **Team**, **Status**
  and **Description**; the remaining estimate is read only when it is
  Redmine's estimated remaining time, which follows the % done, and a hint
  under it says to change it in Redmine;
- **Open in Redmine**, a link to the issue in a new tab;
- the task's dependencies, with the controls described in [Create and remove dependencies](dependencies.md#sec-dep-create).

![Side panel tab Task for #1049 with the fields Subject, PI-Feature, Estimate, Remaining estimate, Assignee, Iteration, Team, Status, Description, the buttons Save and Close, and the dependencies below.](img/side-task.png)
/// caption
    attrs: {id: fig-side-task}
The Task tab of task #1049.
///

The fields can be changed as far as your Redmine permissions and workflow
allow, and **Status** offers only the transitions the workflow allows.
Without "Edit program board" the fields are read-only. **Save** changes the
issue in one step, keeps the form open and confirms with "Successful
update."; if no field differs from what the form showed, it saves nothing
and says "Nothing was changed.". Escape or **Close** clears the selection.
The panel ends inside the window, also in a small one: its fields scroll,
and **Save** and **Close** stay in view below them.

## Search {#sec-search}

Type into **Search by number or subject**:

- the board marks the matching cards while you type and shows "1 of 7";
- a term of digits only (with or without #) matches that issue number
  exactly; any other term matches part of the subject, regardless of case;
- Enter or › goes to the next match, Shift+Enter or ‹ to the previous one,
  wrapping at the ends. The current match is brought into view; a capped
  cell or a collapsed row opens if needed;
- unplanned cards are searched too, and "+ n more" names the matches it
  holds;
- Escape clears the field, the marks and the count.

The address carries the term as `q`, so a link opens with the same marks.
A search hides no card.

![Search field containing API with the count 1 of 7; matching cards are highlighted in yellow with a frame.](img/search.png)
/// caption
    attrs: {id: fig-search}
Searching for "API": seven matches, the matching cards are highlighted.
///

## Filters {#sec-filters}

**Lane filter.** The menus **Teams** and, in the People view, **People**
(with "Unassigned" as a choice) choose which lanes the board shows; nothing
ticked shows everything. **All** and **None** tick or
clear every box, **Apply** applies. A menu's button shows "2 of 6" while
boxes are ticked. **Only me** shows your own lane alone. **Show everyone**
also shows the lanes of people without a team and without work in the PI.
**Show all lanes** removes the lane filter. Column headers and the PI
backlog are always shown.

**Card filters.** **Status** shows only cards with the ticked statuses;
**Hide closed tasks** hides closed tasks. Card filters only hide cards: the
loads, the capacities and the plan check still count them. Active card
filters are listed under the toolbar, and **Reset card filters** removes
them in one step.

All filters are part of the address (`teams[]`, `people[]`, `everyone`,
`statuses[]`, `hide_closed`, `q`). They survive a reload, a refresh, the
choice of another PI and the switch between People and Teams, and they can
be shared as a link. A team that does not exist is ignored.

![Open filter menu People with the buttons All and None, checkboxes for Unassigned and eight people, and an Apply button.](img/filter-menu.png)
/// caption
    attrs: {id: fig-filter-menu}
The People filter menu.
///

## Milestones {#sec-milestones}

Milestones, such as releases, are read from Redmine's versions. When the
administrator has set *Release type field* and *Release types*
([Milestones](administration.md#sec-settings-milestones)), every version the board's project can use (its
own, its subprojects' and those shared with it) with one of these values and
a due date is shown in a row **Milestones** above the teams, as ⚑ and its
name in the iteration whose dates contain its date. A date between two
iterations, such as a weekend, counts for the one that ended last. The tooltip
shows "<name>, due <date>", and the milestone links to its version. The row is
display only. Without the setting no milestones are shown. The same
milestones appear on the PI summary, there also with planned or achieved
([PI summary](summary.md)).

![Top of the board: the iteration headers 2026-PI5-I1 to I5 and below them the row Milestones with Gipfeli Go 1.4.1 in I1, 1.5.0 in I3, 1.5.1 in I4 and 2.0.0 in I5.](img/milestones.png)
/// caption
    attrs: {id: fig-milestones}
The row Milestones above the teams, with four releases of 2026-PI5.
///

## Live updates and refresh {#sec-refresh}

An open board shows what others change within about a second, without reloading
the page: moves, and changes made in Redmine itself, such as a developer's status
update. It shows the time of the last update after **Last updated:**, and it never
refreshes while a card is being dragged or a change is being saved. **Refresh**
checks at once. After each of your own changes the board refreshes itself.

The server sends the changes over a websocket (setting *Live updates over
websockets*, [Board](administration.md#sec-settings-board)). A capacity or an iteration
that someone changes shows within about half a minute. If the connection fails or the
administrator has switched live updates off, the board checks for changes itself:
every 2 seconds, or at the interval the administrator has set.

After an update of the plugin an open board loads itself again, with the same PI and
filters, as soon as no dialog is open and nothing in the form of a card waits to be saved.

A yellow notice above the board says when the board is not up to date any more:

- **You are no longer signed in.** Click **Sign in again** in the notice. Redmine's
  login opens in a new tab and leads to the same board. When you come back to the
  first tab, it goes on by itself, and what you typed is still there.
- **Redmine does not answer.** The board asks every 5 seconds and goes on by itself.
- **The board is not updated any more**, because you may no longer see it or it is
  gone. Reload the page to see why.

A refresh redraws only what changed: scroll positions, the open side panel
tab, the focus, an open list and text you are typing stay as they are, on the
board and in an open breakdown.

## Is it saved? {#sec-saved}

Every change is saved at once, and you need not wait for it: make the next one
right away, also to the same task. The toolbar and an open breakdown say how far
the changes are:

- **Saving…**: at least one change is on its way to Redmine;
- **All changes saved**: everything you changed is in Redmine;
- **Last change not saved**: a change was refused, and a message says why. It
  stays until you close it or make the change again. The board shows again what
  is in Redmine.

If Redmine does not answer, nobody knows whether the change was saved, and the
message says so. Look at the board before you make the change again, above all
before you create a task a second time: it shows what is saved as soon as Redmine
answers.

If you close the page while a change is still being saved, the browser asks
first.

## Overwrite protection {#sec-conflict}

Several people can change the plan at the same time, even the same task: when
you choose its iteration while someone else gives it a person, both are saved.
Your change is refused only if someone else changed the same thing since your
board showed it. The board then shows what is in Redmine now, and the message
says who changed what. Nothing is overwritten; make your change again if it is
still right.

The order of the cards in a cell is no such case: the last drop counts.
