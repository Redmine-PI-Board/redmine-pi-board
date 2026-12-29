# Introduction

This guide describes the Redmine plugin **Redmine PI Board** (folder
`redmine_pi_board`, listed as "PI Board" under Administration → Plugins). In
a project it is the "Program board". It is written
for three groups of readers:

- the people who plan with the board in PI Planning and Iteration Planning:
  Release Train Engineer, Product Manager, Product Owners, Scrum Masters and
  developers (from [Quick start](quick-start.md) to
  [Permissions and history](permissions.md));
- the Redmine administrators who install, configure and maintain it
  ([Administration](administration.md), [Troubleshooting and FAQ](faq.md));
- developers who want to change the plugin ([For developers](developers.md),
  [Design decisions](decisions.md)).

The screenshots show the demo project "Gipfeli Go" (two teams, "Team Zopf"
and "Team Brezel", PI 2026-PI5) and the two load-test boards with 760 and
2,250 cards on a test server.

## What the board is {#sec-what}

The program board is a program board as the Scaled Agile Framework (SAFe®)
describes it, inside Redmine 7. It shows one Program Increment (PI) at a time:

- the **columns** are the iterations of the PI, each with its dates;
- the **rows** are the teams, or one lane per person grouped by team;
- the **cards** are ordinary Redmine issues.

Every change made on the board is a normal Redmine change by the person who
makes it: it has its history, Redmine's validations and workflow apply, and
Redmine sends its usual email notifications. Opening the board changes
nothing. The plugin keeps no copy of issue data, so there is nothing to
synchronize: Redmine holds the only plan. The plugin stores only its own
data: its settings, the capacities of the people, and a short-lived log of
which issues changed (see [Drawing, state and refresh](developers.md#sec-dev-state)).
The [architecture viewer](architecture/index.html) shows how the board works
inside, step by step, from a dragged card to the saved Redmine issue.

The [figure below](#fig-board-people) shows the board of the demo project in the People view
with the side panel open.

![Program board with five iteration columns, Team Brezel with lanes for Elena Steiner and Jonas Widmer, task cards with colored left edges, and a side panel listing PI-Features with task counts and days.](img/board-people.png)
/// caption
    attrs: {id: fig-board-people}
The program board of Gipfeli Go for PI 2026-PI5 in the People view. Iterations are columns, each team has a line with its loads and a lane per person; the side panel on the right lists the PI-Features.
///

## The data model {#sec-datamodel}

The board works on what Redmine already has. The [table below](#tbl-datamodel) lists the
concepts and where they live in Redmine. The administrator maps them in the
plugin settings ([Plugin settings](administration.md#sec-settings)).

| Concept | In Redmine |
|:---|:---|
| Iteration | A version available to the board's project (its own or shared) whose name matches the iteration name pattern, for example `2026-PI4-I2`. It ends on the version's due date. It starts on the date of an optional start date field, otherwise on the day after the previous iteration ends; the first iteration of a PI starts on the PI's start date, entered in the settings. Iterations may differ in length. A locked or closed version is a locked iteration. Where versions are releases, the iterations come from the plugin's own calendar instead ([PI Board calendar](administration.md#sec-calendar)). |
| PI | The name prefix of the iterations, for example `2026-PI4`. A PI-Feature carries its PI in a custom field (the PI field, optionally with a separate PI year field). |
| PI-Feature | An issue of a feature tracker whose PI field names the PI. It is the parent of its tasks. |
| Task | An issue of a task tracker, for example Story, Spike or Bug, normally a subtask of a PI-Feature. Tasks are the cards. Its iteration is its target version, or (setting) its PI field plus an iteration field. |
| Team | A value of a list custom field on issues (recommended), or a direct subproject of the board's project. |
| Person | An active member of the board's project or its subprojects. With the setting "Team of a person", a list custom field on the user, every person belongs to at most one team. |
| Estimate | The task's Redmine *Estimated time*. The teams plan in days: the board shows days and converts Redmine's hours with *Hours per day* (default 8). |
| Remaining estimate | Redmine's *Estimated remaining time* (the estimated time less the % done), or a numeric custom field on tasks in the same unit as the estimated time. |
| Order | An optional float custom field "Rank" on tasks and features; lower ranks first. |
| Dependency | A Redmine relation of one configured type: "precedes / follows" (default) or "blocks / blocked by". |
| Absence | An issue of an absence tracker: its assignee is away from the start date to the due date. |
| Capacity | The net days a person can work in an iteration. Stored by the plugin. |
| Milestone | A version whose release type field holds a release type, at its due date. |

/// caption | <
    attrs: {id: tbl-datamodel}
Concepts of the board and where Redmine keeps them
///

!!! note "Days, not hours"

    All estimates, remaining estimates, loads and capacities on the board are in
    days, for example "0.75 / 1 d". The board converts with the setting *Hours
    per day*. If your teams type days into Redmine's estimated time, the
    administrator sets *Hours per day* to 1.

    The page and the form of an issue show and take these estimates in days as
    well, in every project with a board and its subprojects. Redmine keeps the
    hours: its lists, bulk edit, reports, exports, mails and API show and take
    hours, and the time people log stays in hours everywhere.

    *Hours per day* only converts units, the same for everyone: it says how
    many hours of estimated effort make one day. How much time a person
    actually has, after part-time work, vacation, public holidays and
    maintenance, is their capacity, in net days per iteration
    ([Capacity](capacity.md#sec-capacity-table)). The loads compare the
    estimates with it, and the forecast lets a person with 8 days in an
    iteration of 10 working days do 0.8 days of effort per working day
    ([Forecast](dependencies.md#sec-forecast)).

## Which issues the board shows {#sec-scope}

The board is enabled in one project, normally the parent project of the
Agile Release Train. It covers the issues of that project and of all its
active subprojects; closed and archived subprojects are left out, because
Redmine allows no changes in them. Everyone sees only the issues Redmine
lets them see.

For the selected PI, the cards are:

- the tasks whose iteration is one of the PI's iterations, open or closed;
- the open tasks without an iteration, in the PI backlog (tab "Unplanned").

The PI-Features of the PI are the issues of the feature trackers whose PI
field holds that PI. Features of other PIs, or without a PI, that have tasks
on this board, such as spillovers, are listed too and marked with their PI.

## License and trademarks {#sec-license}

Redmine PI Board is free software under the GNU General Public License,
version 2 or (at your option) any later version, the license of Redmine
itself. The repository's `LICENSE` file holds the full text.

SAFe and Scaled Agile Framework are registered trademarks of Scaled Agile,
Inc. This plugin is an independent project. It is not affiliated with,
sponsored by or endorsed by Scaled Agile, Inc. or the Redmine project.
