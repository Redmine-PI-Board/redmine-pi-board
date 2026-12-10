# Architecture model

A model of the PI Board plugin in [LikeC4](https://likec4.dev), written as
text in `model/`. It shows the plugin on three levels, for planners and for
developers:

- `index`: the plugin inside Redmine. It keeps no copy of issue data and calls
  no external service.
- `plugin`: the parts of the plugin and the main flow between them, top to
  bottom. `plugin_all` shows every dependency, `redmine_models` which of
  Redmine's models each part names.
- The classes: one view per service layer (`layer_context` to `layer_live`),
  the controllers (`controllers` and its five detail views), the browser
  scripts (`scripts` and its four detail views) and `change_propagation`.
  Every Ruby class is an element, described by its own comment.
- Stories, step by step: `drag_planner` (a drag in seven steps, in plain
  words), `drag_technical` (the same drag in 30 steps, with classes and
  methods) and `two_processes` (how two Redmine processes keep every board
  right). `narration.md` says what to tell planners and developers at each
  step.

The pipeline publishes the model as a website next to the user guide, under
`architecture/`, and the guide's page "For developers" shows three of its
views.

## View it

Node.js 26, in this folder:

    npm ci          # LikeC4, pinned in package-lock.json
    npm run dev     # http://localhost:5173, reloads on every save

`npm run validate` checks the syntax and the references of the model.

## After a change to the code

The class level is generated from the code, so a new class, a removed class or
a new reference between classes needs it generated again. From the repository
root:

    ruby architecture/tools/class_refs.rb

and commit the two changed `model/generated-*.c4` files with the code. A new
class in `app/services` must first get a layer in `SERVICE_LAYERS` at the top
of the script, the way docs/developers.md ("Main services") groups it; until
then the script stops and names the class. The hand-written views pick up new
classes on their own where they show a whole layer. Only Ruby's standard
library is needed, no bundle.

## The checks

Two checks, run by the pipeline (job `architecture`) on every change to code
or to this folder. From the repository root:

| Check | Command | Fails when |
|---|---|---|
| Layer rules | `ruby architecture/tools/class_refs.rb --check` | the code breaks one of the rules below; prints one line per violation |
| Generated files up to date | `ruby architecture/tools/class_refs.rb --verify-generated` | `model/generated-*.c4` differ from what the code gives; run the generator and commit |

`npm run check` runs both. `--check --verbose` also lists the write calls that
rule a does not judge.

The layer rules:

- **a.** Issues and relations are saved only in the write path
  (`WRITE_PATH`: `PiBoardIssueUpdater`, `PiBoardTaskCreator`,
  `PiBoardFeatureCreator`, `PiBoardFollowUp`, `PiBoardDependencyUpdater`,
  `PiBoardIssueBuilder`).
- **b.** Only `PiBoardSettings` reads `Setting.plugin_redmine_pi_board`, in
  Ruby and in the views.
- **c.** No controller names another controller (its superclass excepted),
  and no service names a controller.

## Generated and hand-written

| File | Kind |
|---|---|
| `model/generated-components.c4` | generated: one element per Ruby class of `app/` and `lib/`, with its comment |
| `model/generated-relations.c4` | generated: which class names which, and which of Redmine's models, each citing file and line |
| `model/spec.c4`, `model.c4`, `scripts.c4`, `views.c4`, `dynamic.c4`, `likec4.config.json` | hand-written |
| `narration.md` | hand-written |
| `dist/` | built by `npm run build`, not committed |

Never edit the generated files: change the code or `tools/class_refs.rb`, then
generate again.

## The published viewer

`npm run build` builds the website into `dist/` and then runs
`tools/csp.mjs`, which puts a Content-Security-Policy first into the `<head>`
of every page:

    default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; font-src data:; base-uri 'none'; form-action 'none'

The browser then loads nothing from another origin. The LikeC4 bundle names a
web font and scripts on a CDN, which the viewer does not need: the font is
inlined in its stylesheet. The job `architecture-viewer` builds the site with
the pinned LikeC4 and fails if a page lacks the policy
(`node tools/csp.mjs --check dist`); the job `pages` copies it into the
published site. The site uses hash routes (`index.html#/view/plugin/`) and
relative paths, so it works below any sub-path. To look at the build, serve
`dist/` over HTTP, for example with `python3 -m http.server -d dist`.

The policy was tested with LikeC4 1.61.1 in headless Chrome, served below a
sub-path: the views `index`, `plugin` (with an element's details), `layer_write`,
`drag_planner` stepped through, `drag_technical` as a sequence, `two_processes`
in both forms, the search, the share dialog and the PNG export all draw, with
no request to another origin and no error. The one report is a blocked `eval`:
the bundle's schema library tests whether eval is allowed and works without
it. Test again after an upgrade of LikeC4, before allowing anything more.

What the policy cannot stop: "Export to Draw.io" opens app.diagrams.net in a
new tab with the view in the address. That is a click by the user, not a
request of the page. The share dialog offers a web component that this build
leaves out (`--no-build-webcomponent`).

## Images in the guide

The images `docs/img/architecture-*.png` are pictures of LikeC4's own export
page. `likec4 export png` would make them, but it needs a browser that
Playwright downloads; `tools/screenshots.mjs` drives the installed Chrome
instead. In this folder, after `npm run build`:

    node tools/screenshots.mjs ../docs/img index plugin drag_planner
    pngquant --force --strip --quality 60-85 --ext .png ../docs/img/architecture-*.png

The script fails if a page asks for anything from another origin. `CHROME`
names another Chrome or Chromium. Make new images when a view in the guide
changes visibly.

## Limits

- Rule a is a naming heuristic. Ruby has no static types, so a receiver counts
  as an issue when its name says so (`issue`, `relation`, `task`, `card`,
  `feature` and similar). A save on a variable called `x` would pass.
- Not checked: calls through `send` or metaprogramming, raw SQL, JavaScript,
  and whether a write-path class itself saves through Redmine. Review and the
  plugin's tests cover those.
- A relation is a constant named in a class's file, found with Ruby's own
  lexer (Ripper), so comments and strings never count. The rake tasks in
  `lib/tasks` are not classes and are not modelled; `ProgramBoardsHelper` is
  listed under the controllers.
- The arrows from scripts to controllers and the push arrows are hand-written
  and will drift if a script gets a new URL. So do the steps of the stories,
  which name methods in their notes.
- The class views `plugin_all`, `redmine_models` and `layer_*` have many
  boxes and arrows by design and need zooming. `drag_technical` reads best as
  a sequence or step by step ("Start").
- Level 2 shows parts of one Rails application, not separately deployed
  containers in the strict C4 sense.
