# Design decisions

The decisions that shape the plugin, each with its reason and what follows
from it. Read them before a larger change: most of the code is the way it is
because of one of them. A change that reverses a decision is welcome, but it
starts with an issue, and it updates this page.

## Redmine holds the only plan {#dec-one-plan}

**Decision.** The cards are ordinary Redmine issues, read from Redmine every
time. The plugin stores no copy of issue data. Its own data is the plugin
settings, each person's capacity per iteration, an optional calendar of PIs
and iterations, and a short-lived log of which issues changed.

**Why.** A second copy would have to be synchronized, and people keep
working in Redmine's own pages. With one plan, the board and Redmine cannot
disagree.

**What follows.** Installing or removing the plugin never changes an issue.
Everything the board shows must be derivable from Redmine's data and the
settings: a feature's colour comes from its issue number, an iteration from a
version. What Redmine has no place for (capacities, and iteration dates where
versions are releases) gets a table of its own;
anything else is a custom field the administrator configures.

## Every change goes through Redmine, as the acting user {#dec-write-path}

**Decision.** The board changes an issue only through one write path
(`PiBoardIssueUpdater`, `PiBoardTaskCreator`, `PiBoardFeatureCreator`,
`PiBoardFollowUp`, `PiBoardDependencyUpdater`; new issues set up by
`PiBoardIssueBuilder`): `init_journal`, `safe_attributes=` and `issue.save` as the user who acts.
There is no SQL on Redmine's tables and no second write path.

**Why.** History, validations, the workflow, permissions and notifications
then apply exactly as in Redmine's own issue form, and other plugins'
callbacks run.

**What follows.** Redmine silently skips attributes a user may not set, so
the write path checks each attribute first and refuses the whole change
instead of saving half of it. A move saves one issue; ranks are spaced apart so
that reordering rarely touches a second one.

## A change is refused only when it would overwrite someone else's {#dec-conflicts}

**Decision.** Every change carries the version of the issue that the user saw:
Redmine's `lock_version` and the number of its last journal. If the issue has
changed since then, its journals decide: when someone else changed the same
field, the change is refused and the user is told who changed what; otherwise it
is saved on top of the other one. What the journals do not tell is refused.

**Why.** Redmine's `lock_version` alone refuses every change to an issue that
was saved since the page was loaded, whoever saved it and whatever it was. In an
issue form that is rare. On a board, where one person gives a task a person and
an iteration within a second and a whole team breaks a PI-Feature down
together, it refused people because of their own last change, and values were
lost.

**What follows.** The protection stays Redmine's: the journals say what changed,
and `lock_version` still guards the moment of saving. A change sends only what
the user changed, so two people can plan the same task when one sets the person
and the other the iteration. The order of the cards in a cell belongs to nobody:
the last drop counts.

**Also considered.** Sending the value the user saw along with each field: a
second description of the same thing, next to a history that Redmine already
keeps. Repeating a refused change in the browser: it would overwrite what the
user has not seen.

## The board never allows more than Redmine {#dec-permissions}

**Decision.** The plugin's permissions (view, edit, manage capacity) come on
top of Redmine's. Every change also needs Redmine's own permission in the
issue's project, and every read uses Redmine's visibility
(`PiBoardPermissions`, `PiBoardScope`, `PiBoardFieldValues` for custom fields
that not everybody sees).

**Why.** An administrator must be able to reason about access in one place.

**What follows.** The server decides what a user may do and sends a URL only
for actions the user may take; the browser draws no control without one, and
every endpoint checks again. Data kept between requests is shared only by
people who see exactly the same: the same rights, and the same private issues,
absences and dependency partners in other projects.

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
previous one ends; the first iteration of a PI starts on the PI's start date
in the settings.

**Why.** Teams already plan with versions, Redmine reports by version, and a
locked or closed version already refuses new issues.

**What follows.** The board needs no table of its own for the calendar.
Iterations may differ in length, and a locked version is a locked iteration.

**Later (December 2026).** Some installations use versions only for releases
and keep the PI, the PI year and the iteration in issue custom fields. For
them the plugin has a calendar of its own (`pi_board_iterations`), which
administrators maintain and a board reads when the setting *Calendar* says so.
It is a table rather than a list in the settings, so that an iteration has an
id like a version: the grid, the board's data and the capacities key by it
unchanged. Capacities belong to a version or to such an iteration. The
versions calendar stays the default.

## Days on the board, Redmine's unit in Redmine {#dec-days}

**Decision.** The board shows and takes efforts in days. Redmine keeps the
estimated time in hours; the setting *Hours per day* converts, and only
`PiBoardContext` does the conversion.

**Why.** The teams plan a PI in days, but the estimate must stay Redmine's
own field so that every other Redmine page keeps working.

**What follows.** Days have at most two decimals. The board refuses more when
they are typed, because it would show another number than the one entered. An
estimate entered in Redmine can have more (one hour is 0.125 days): it is shown
rounded, but a sum adds the exact days: eight tasks of one hour are one day,
although each shows 0.13. Such a sum can differ by some hundredths from the
numbers next to it; for estimates typed on the board it matches.

**What follows for Redmine's issue page and form.** They show and take days as
well, in the projects of a board (`PiBoardIssueEstimates`). The page gets them
through a helper module that `init.rb` adds to the two controllers of the page:
it overrides Redmine's own helpers there and leaves everything that is no estimate
to them. In the form, Redmine's hook adds fields for days, and a script puts them in
the place of Redmine's fields, which stay in the form, keep the hours and are what is
sent. So Redmine, its API and its mails know hours only, no view and no model
is changed, and a form that is only opened and saved changes no estimate. The
script is the only place besides `PiBoardContext` that converts days to hours,
and it rounds them the same way.

**Also considered.** Overriding Redmine's view of the form, which every upgrade and
other plugins change too; and converting on the server, where a request could not
say reliably which unit it means.

## The server sends data, the browser draws {#dec-data}

**Decision.** The grid is not rendered as HTML on the server. The server
sends the board as data, with every text translated and formatted and every
decision made, and the scripts draw it and update single cards, cells and
loads after a change.

**Why.** At 2,250 cards, rendering the grid as HTML and replacing it after
every change took too long. Data is smaller, and redrawing only what changed
keeps scroll position and focus.

**What follows.** The browser needs no locale, no permission logic and no
rule. The data is a contract between server and scripts, and the
classes and data attributes of the drawn grid are a contract between the
scripts and the stylesheet. User text goes into the page as text, never as
HTML.

**Later (December 2026).** The feature panel, the PI backlog, the plan check and
the breakdown of a PI-Feature are drawn from the data as well. As HTML they were
two thirds of every refresh, and a breakdown was a request for every person after
every change. Every rule stays on the server; the browser puts findings and tasks
in groups, sorts and counts them.

## The board is worked out anew from plain values in memory, and sent by its parts {#dec-state}

**Decision.** Each Redmine process keeps in memory what a board is worked out
from, as plain values, once for all people who see the same. After a change it
reads only the changed issues again and works everything out anew. The result consists of named parts with a stamp of
their content; a board sends the stamps of what it shows and gets the parts that
differ.

**Why.** Reading 760 cards from the database takes much longer than working
the board out from values in memory. So a change need not be merged into the old
result, which takes code that knows everything a change affects. Until version
2.1.0 there was such code; it had to read every lane, cell and dependency
partner of a changed card again, and built the whole board anew whenever it could
not be sure. A state belonged to one person as soon as the people had different
memberships or filters. A process also sent the whole board whenever it could not tell what
another process had sent before.

**What follows.** The services of the board work with an issue and with its card
(`PiBoardCard`) alike, and read nothing from the database while a board is worked
out. What makes two people see different things must be in the key of the state;
a test looks for people who see more than they may. The state is per process and
lost on restart, by design: processes share nothing and need no common clock. The
change log says which issues changed; Redmine changes some without telling, so
the snapshot is compared with Redmine every 15 seconds and read in full every
five minutes. Such a change, a new capacity or a renamed iteration therefore
shows on the other boards later than a change of a card: at the first check they
make by themselves after those 15 seconds.

## Websockets, and polling where they do not work {#dec-live}

**Decision.** A websocket brings the open boards what changed, unless live updates are
switched off. Each Redmine process works it out once for all its boards that show the same,
looks up before each message whether their users still have the rights they had, and
sends it only to those. Every other board is told "something changed" and refreshes
through the same request as when polling. A board without an open websocket polls.

**Why.** When 25 boards ask for the same change, the server answers 25 requests, and
nobody sees the change before their turn. Sent once, it is there in half the time and
the server has a third less to do. But not every proxy and application server passes
websockets, and a message must not show anybody what they may not see. So the rights
are read from Redmine's tables after the change was, for all receivers at once, and
whoever's rights follow from more than these tables asks as before.

**What follows.** The plugin runs its own Action Cable server, so it needs
no gem, no Redis and no configuration of Redmine. A message carries a checksum of the
whole board, so a board notices by itself when it missed one, whichever process
answered it before, and asks. A lost connection costs
nothing, because the board polls until it is back. What no message tells of, a
connected board learns by a check of its own, at most every 15 seconds.

**Also considered.** Messages without content for everybody: simpler, and enough up to
about fifteen people on a slow server. Sending the changes through the database, worked
out once for all processes: PostgreSQL's NOTIFY takes less than 8,000 bytes, and
some changes are larger.

## A board that loses its connection says so and stays as it is {#dec-connection}

**Decision.** When the login has ended or Redmine does not answer, the board says so,
keeps what is on the screen and goes on asking. It neither loads itself again because
of that nor repeats a change by itself.

**Why.** Somebody may have typed something that a new page would lose. A change without
an answer may have been saved, so repeating it could create a task twice.

**What follows.** Signing in again in any tab is enough: the next answer brings the new
token. Therefore an old token is refused without signing the user out, unlike in
Redmine, but only for the board's own scripts.

**Also considered.** A login form inside the board. It would have to know two-factor
login, single sign-on and changed passwords, which Redmine's login page does already.

## Plain scripts, no build step {#dec-scripts}

**Decision.** The scripts are plain browser JavaScript, each in its own
function scope, sharing one object (`window.PiBoard`) and included in a
fixed order. There is no bundler, no framework and no import map entry.

**Why.** Installing a Redmine plugin must stay "clone and migrate". Redmine
gives plugins no official way to register ES modules yet.

**What follows.** Node.js is needed for linting only. When Redmine supports
plugin modules, the scripts can become modules without changing what they do.
The moment to do it is Redmine's issue
[#44016](https://www.redmine.org/issues/44016), which lets plugins register
modules and Stimulus controllers.

**Also considered.** ES modules, Stimulus controllers or a bundler now.
Without an official way to load them from a plugin, they would depend on
Redmine's internals or add a build step that every installation needs.

## A prefix, not a namespace {#dec-prefix}

**Decision.** Every class and table of the plugin is prefixed with
`PiBoard`; classes are not nested in a module.

**Why.** A plugin shares one namespace with Redmine and all other plugins,
and prefixes in `app/` are what the widely used plugins do, so the code
reads the way Redmine developers expect.

**Also considered.** Moving every class into a `PiBoard::` module. It would
rename every file and break every open branch, and the code would be no
easier to read.

**What follows.** `app/services` is one flat folder. A folder below it would
be a namespace for Rails' loader, and a plugin cannot tell the loader
otherwise: Redmine runs a plugin's `init.rb` only after the loader is set
up (tried in December 2026, no class was found any more). The class names
group the services instead (`PiBoardState`, `PiBoardStateStore`, …), and
the developer guide lists them by layer
([Main services](developers.md#sec-dev-services)).

## One configuration per Redmine {#dec-settings}

**Decision.** The settings are Redmine's plugin settings, global for the
whole Redmine, read through one typed class (`PiBoardSettings`).

**Why.** One Agile Release Train per Redmine is the case the plugin was
built for, and Redmine has no API for a plugin's tab in the project
settings.

**What follows.** Two trains with different trackers or fields cannot share
one Redmine yet. The classes of a board ask `PiBoardSettings.for(project)`,
which answers the plugin's settings today, and nothing else reads the stored
settings, so settings per project can be added behind it. They are worth
adding once a second train needs them and Redmine gives plugins a tab in the
project settings (issue [#44660](https://www.redmine.org/issues/44660)).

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

**Also considered.** The helper gem redmine_plugin_kit, and Deface, which
patches Redmine's views at runtime. Both would make an upgrade of Redmine
depend on them as well, and the plugin needs neither: it patches no view.

## Issues are read through Redmine's scopes, not a query {#dec-query}

**Decision.** The board loads its issues with Redmine's visibility scopes
(`PiBoardScope`), not with a subclass of Redmine's `Query`, the class behind
the issue list and its filters.

**Why.** `Query` is internal: Redmine promises nothing about it, so a
subclass breaks when its internals change. The board's filters (team,
iteration, PI) are not the issue list's filters, so it would use little of
it.

## Public holidays are the plugin's own, until Redmine has them {#dec-holidays}

**Decision.** The plugin keeps its own list of public holidays in its
settings (off by default). The board shows them in the iteration columns, and
the forecast skips them like Redmine's non-working week days. They never
reduce a capacity, which is entered net already.

**Why.** Redmine 7.0 knows non-working week days, but no public holidays,
and a forecast that schedules work on a holiday ends too early.

**What follows.** Redmine plans public holidays as non-working days for 7.1
(issue [#1459](https://www.redmine.org/issues/1459)). When they arrive, the
board uses Redmine's, and the plugin's list becomes the fallback for older
Redmines.

## Free software under the GPL, like Redmine {#dec-license}

**Decision.** The plugin is licensed under the GNU General Public License,
version 2 or later (`LICENSE`), the same terms as Redmine.

**Why.** Redmine and many widely used plugins are GPL version 2 or later.
With the same license, code can move between Redmine, other plugins and this
one in both directions, and anyone may still take it under version 3.

**Also considered.** GPL version 3 or later: it grants patent rights, but
together with Redmine the whole would be version 3 only, and our code could
no longer go into projects under version 2 or later. MIT: the simplest, but
it allows closed copies, and a plugin that runs inside Redmine forms one
program with it, which the GPL covers anyway, so a permissive license gains
little. AGPL: hardly used among Redmine plugins, and it would deter companies
that run Redmine for others.

## The name is "PI Board" {#dec-name}

**Decision.** The plugin calls itself "PI Board". The menu entry and the
permissions keep "Program board", the general name of the board it shows.
The README and the user guide name Scaled Agile's trademarks and say that the
plugin is independent of Scaled Agile and of the Redmine project.

**Why.** Scaled Agile does not allow its trademarks, such as "SAFe", in the
name or title of other products; naming the method in running text is
allowed. "PI" and "program board" say what the plugin shows without using
a trademark.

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

## The architecture model is text, and its class level is generated {#dec-model}

**Decision.** The architecture is described as a LikeC4 model in the
repository's `architecture/` folder. Its people, parts and stories are written
by hand; its classes and the references between them are generated from the
code. The pipeline fails when the generated part no longer matches the code or
when the code breaks a layer rule, and it publishes the model as a website next
to this guide.

**Why.** A drawing that nobody updates is wrong after a few merges. Text is
reviewed in merge requests like code, and the generated part cannot fall
behind unnoticed. The layer rules (issues saved only in the write path,
settings read only by `PiBoardSettings`, no controller named by another) were
written down before; now a merge request that breaks one is stopped.

**Also considered.** Only diagrams drawn by hand, like the overview in
[For developers](developers.md#sec-dev-arch), which stays: nothing can check
them against the code.

**What follows.** A change that adds a class or a reference between classes
also commits the regenerated model (`architecture/README.md`). The website is
built with a pinned LikeC4 and published with a Content-Security-Policy that
lets it load nothing from another origin, like this guide.
