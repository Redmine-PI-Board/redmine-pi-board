# Design decisions

The decisions that shape the plugin, each with its reason and what follows
from it. Read them before a larger change: most of the code is the way it is
because of one of them. A change that reverses a decision is welcome, but it
starts with an issue, and it updates this page.

## Redmine holds the only plan {#dec-one-plan}

**Decision.** The cards are ordinary Redmine issues, read from Redmine every
time. The plugin stores no copy of issue data. Its own data is the plugin
settings, each person's capacity per iteration, and a short-lived log of
which issues changed.

**Why.** A second copy would have to be synchronized, and people keep
working in Redmine's own pages. With one plan, the board and Redmine cannot
disagree.

**What follows.** Installing or removing the plugin never changes an issue.
Everything the board shows must be derivable from Redmine's data and the
settings: a feature's colour comes from its issue number, an iteration from a
version. What Redmine has no place for (capacities) gets a table of its own;
anything else is a custom field the administrator configures.

## Every change goes through Redmine, as the acting user {#dec-write-path}

**Decision.** The board changes an issue only through one write path
(`PiBoardIssueUpdater`, `PiBoardTaskCreator`, `PiBoardDependencyUpdater`):
`init_journal`, `safe_attributes=` and `issue.save` as the user who acts.
There is no SQL on Redmine's tables and no second write path.

**Why.** History, validations, the workflow, permissions and notifications
then apply exactly as in Redmine's own issue form, and other plugins'
callbacks run.

**What follows.** Redmine silently skips attributes a user may not set, so
the write path checks each attribute first and refuses the whole change
instead of saving half of it. Every change carries the `lock_version` the
board loaded, so two people cannot overwrite each other. A move saves one
issue; ranks are spaced apart so that reordering rarely touches a second one.

## The board never allows more than Redmine {#dec-permissions}

**Decision.** The plugin's permissions (view, edit, manage capacity) come on
top of Redmine's. Every change also needs Redmine's own permission in the
issue's project, and every read uses Redmine's visibility
(`PiBoardPermissions`, `PiBoardScope`).

**Why.** An administrator must be able to reason about access in one place.

**What follows.** The server decides what a user may do and sends a URL only
for actions the user may take; the browser draws no control without one, and
every endpoint checks again. Data kept between requests is kept per set of
permissions and never shared across them.

## One facade hides how Redmine is mapped {#dec-context}

**Decision.** `PiBoardContext` answers what a board consists of: PIs,
iterations, teams, a card's PI, iteration, team, estimate and rank. Only it
and the classes behind it (`PiBoardCalendar`, `PiBoardTeams`,
`PiBoardSettings`) know whether a team is a field value or a subproject, and
whether an iteration is a target version or a set of custom fields.

**Why.** Redmine installations differ in exactly these points. With the
mapping in one place, a new way to map something touches one class.

**What follows.** No other code reads a plugin setting or a custom field of
the mapping directly. Reading goes through `..._of(issue)`, writing through
`..._attributes(...)`, which returns the attributes for the write path.

## Iterations are versions, a PI is a name {#dec-iterations}

**Decision.** An iteration is a Redmine version whose name matches a pattern
with the groups `pi` and `iteration` (default `2026-PI4-I2`). A PI is the set
of iterations with the same `pi`; there is no PI record. An iteration ends on
the version's due date and starts on a date field, or the day after the
previous one ends.

**Why.** Teams already plan with versions, Redmine reports by version, and a
locked or closed version already refuses new issues.

**What follows.** The board needs no data of its own for the calendar.
Iterations may differ in length, and a locked version is a locked iteration.

## Days on the board, Redmine's unit in Redmine {#dec-days}

**Decision.** The board shows and takes efforts in days. Redmine keeps the
estimated time in hours; the setting *Hours per day* converts, and only
`PiBoardContext` does the conversion.

**Why.** The teams plan a PI in days, but the estimate must stay Redmine's
own field so that every other Redmine page keeps working.

## The server sends data, the browser draws {#dec-data}

**Decision.** The grid is not rendered as HTML on the server. The server
sends the board as data, with every text translated and formatted and every
decision made, and the scripts draw it and update single cards, cells and
loads after a change.

**Why.** At 2,250 cards, rendering the grid as HTML and replacing it after
every change took too long. Data is smaller, and redrawing only what changed
keeps scroll position and focus.

**What follows.** The browser needs no locale, no permission logic and no
calculation. The data is a contract between server and scripts, and the
classes and data attributes of the drawn grid are a contract between the
scripts and the stylesheet. User text goes into the page as text, never as
HTML.

## The board's state is updated by changes, and rebuilt when unsure {#dec-state}

**Decision.** Each Redmine process keeps the last state of each board view
in memory. Callbacks on issues and relations log which issue changed; a
refresh applies the logged changes to the state and sends only the parts
that differ. Whenever the log cannot explain what changed, the board is
built again in full, and at least every five minutes.

**Why.** Building 2,250 cards for every refresh of every open board cost
seconds. Most changes touch a handful of cards.

**What follows.** An update by changes must give exactly what a full build
gives; a test compares the two with random changes, and it must pass for
every change to the data. The state is per process and lost on restart, by
design: the change log brings any state up to date, so processes share
nothing.

## Polling always, websockets as an option {#dec-live}

**Decision.** An open board polls for changes. Live updates over websockets
can be switched on in addition; their messages only say "something changed",
and the board then refreshes through the same request as when polling.

**Why.** Not every proxy and application server passes websockets, and a
message that carried data would need its own permission checks.

**What follows.** The plugin runs its own Action Cable server, so it needs
no gem, no Redis and no configuration of Redmine. A lost connection costs
nothing, because polling goes on.

## Plain scripts, no build step {#dec-scripts}

**Decision.** The scripts are plain browser JavaScript, each in its own
function scope, sharing one object (`window.PiBoard`) and included in a
fixed order. There is no bundler, no framework and no import map entry.

**Why.** Installing a Redmine plugin must stay "clone and migrate". Redmine
gives plugins no official way to register ES modules yet.

**What follows.** Node.js is needed for linting only. When Redmine supports
plugin modules, the scripts can become modules without changing what they do.

## A prefix, not a namespace {#dec-prefix}

**Decision.** Every class and table of the plugin is prefixed with
`PiBoard`; classes are not nested in a module.

**Why.** A plugin shares one namespace with Redmine and all other plugins,
and prefixes in `app/` are what the widely used plugins do, so the code
reads the way Redmine developers expect.

## One configuration per Redmine {#dec-settings}

**Decision.** The settings are Redmine's plugin settings, global for the
whole Redmine, read through one typed class (`PiBoardSettings`).

**Why.** One Agile Release Train per Redmine is the case the plugin was
built for, and Redmine has no API for a plugin's tab in the project
settings.

**What follows.** Two trains with different trackers or fields cannot share
one Redmine yet. The classes of a board ask `PiBoardSettings.for(project)`,
which answers the plugin's settings today, and nothing else reads the stored
settings, so settings per project can be added behind it.

## Capacity is net, absences are issues {#dec-capacity}

**Decision.** A capacity is the net number of days a person can work in an
iteration, entered by hand or imported. Short-term absences are ordinary
issues of an absence tracker and reduce the capacity in proportion.

**Why.** The teams already compute net capacity in their own sheet; the
plugin should not repeat that calculation and get a different result.
Absences as issues get Redmine's permissions and history for free.

## No dependencies of its own {#dec-dependencies}

**Decision.** The plugin adds no gem and no service and makes no network
request. Spreadsheets are read with the libraries Redmine ships.

**Why.** It runs on premises, next to other plugins. Every dependency is a
possible conflict and a reason an upgrade of Redmine breaks.

## The guide is built with Zensical {#dec-guide}

**Decision.** This guide is plain Markdown in the repository's `docs/`
folder, built with [Zensical](https://zensical.org) and published by the
pipeline.

**Why.** The pages are ordinary Markdown files that also read well in the
repository, so fixing a sentence needs no knowledge of a framework.
Everything is configured in one file, and search, light and dark mode and
copy buttons are built in. Zensical is MIT-licensed and the successor of
Material for MkDocs, which reaches end of life on 5 May 2027.

**Also considered.** Jekyll with Just the Docs (no release since January
2025, and nothing confirmed it works on Ruby 4.0), Quarto, the guide's first
format (a heavy toolchain with its own Markdown dialect), Hugo (it would tie
the guide to a third-party theme) and Docusaurus (it would add a React and
Node stack).

**What follows.** Zensical is still in beta, so its version is pinned in the
pipeline and in `CONTRIBUTING.md`.
