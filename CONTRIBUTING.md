# Contributing

Thank you for helping with the Redmine PI Board plugin. This guide is for
everyone who wants to change it. To install the plugin in a Redmine, see
[README.md](README.md).

- A bug or an idea: open an issue in the project's issue tracker. For a bug,
  say what you did, what happened and which versions you use.
- A security problem: do not open an issue; [SECURITY.md](SECURITY.md) says how
  to report it in private.
- A change: read on. For anything larger than a fix, open an issue first, so
  nobody builds something that does not fit.

Everyone who takes part follows the [code of conduct](CODE_OF_CONDUCT.md).

Your contribution is licensed like the project, under the GNU General Public
License, version 2 or later ([LICENSE](LICENSE)). You keep your copyright; by
submitting a change you confirm that you may contribute it under this license.
There is no contributor license agreement and no required sign-off on commits
(`Signed-off-by:`): the license covers everything a project like this needs,
and either would only put people off.

## How the setup works

| What | Where | Pinned by |
|------|-------|-----------|
| Redmine 7.0.4 | a checkout of Redmine, running natively | Redmine's git tag |
| Ruby 4.0.10 | natively (Debian/Ubuntu, Ubuntu in WSL2, macOS) | `mise.toml` of this repo |
| This plugin | `redmine/plugins/redmine_pi_board` | this repo |
| PostgreSQL 17 | Docker, or a PostgreSQL of your own | `compose.yaml` of this repo |

    redmine/                        Redmine 7.0.4 checkout: read, never change or commit
      plugins/redmine_pi_board/     this repo: all work happens here

Only change files in this repo. Anything changed elsewhere in `redmine/` never
reaches a user of the plugin.

## First-time setup

You need git, a Ruby that Redmine 7.0 supports with what it takes to build
gems (Debian/Ubuntu: `build-essential libpq-dev libyaml-dev`;
[mise](https://mise.jdx.dev) installs the Ruby), and Docker for the database.

    git clone --branch 7.0.4 --depth 1 https://github.com/redmine/redmine.git
    git clone https://github.com/Redmine-PI-Board/redmine-pi-board redmine/plugins/redmine_pi_board
    cd redmine
    mise use ruby@4.0.10
    docker compose -f plugins/redmine_pi_board/compose.yaml up -d db

Create `config/database.yml` before `bundle install` (Redmine picks the
database gem from it):

    default: &default
      adapter: postgresql
      host: 127.0.0.1
      username: redmine
      password: redmine
      encoding: utf8
    development:
      <<: *default
      database: redmine_dev
    test:
      <<: *default
      database: redmine_test

Then:

    bundle install
    bin/rails db:create db:migrate redmine:plugins:migrate
    bin/rails redmine:load_default_data REDMINE_LANG=en
    bin/rails db:test:prepare
    bin/rails server

Open http://localhost:3000 (admin / admin), enable the "Program board" module in a
project. Port 3000 taken? `mise set PORT=3001` in `redmine/` (local only). A
PostgreSQL of your own works as well: put its address and user into
`config/database.yml`.

Only want to look at the board? `docker compose up -d` in the plugin folder
starts a complete Redmine with the plugin, and `demo/gipfeli_go.rb` fills it
with a board to try; see README.md, "Try it". The demo data also loads into an
empty natively running Redmine (`bin/rails runner
plugins/redmine_pi_board/demo/gipfeli_go.rb` before `redmine:load_default_data`).

## Where code goes

| Path | Contents |
|------|----------|
| `init.rb` | plugin registration, project module, permissions, menu, settings |
| `config/routes.rb` | URLs: resourceful for the board's resources, written out for the spillover, summary, capacity and absence pages |
| `config/locales/en.yml` | every user-visible text; no hard-coded strings. `de.yml` is its German translation ("Translations" below) |
| `app/controllers`, `app/views` | pages and endpoints: one controller per resource of the board (the board page, cards, their place and dependencies, tasks, PI-Features, their PI, breakdowns and their tasks, proposals and the moves applied from them, capacities, absences, spillovers, summary) on `PiBoardBaseController`; a new action needs its permission in `init.rb`. The administrators' calendar (`PiBoardIterationsController`) is on `ApplicationController` |
| `app/services/pi_board_data.rb` | the board as data for the browser, with its texts (`PiBoardTexts`) and its paths (`PiBoardUrls`); none of them needs a view or a request |
| `app/services/pi_board_state.rb` | the board's state: kept, brought up to date by the changed issues (`PiBoardSnapshot`) or read again; `PiBoardStateKey` says what a state depends on |
| `app/helpers` | what the templates of the pages and dialogs need: labels and the choices of their forms |
| `app/models` | our own tables (capacities, the change log of the boards, the plugin's own calendar `PiBoardIteration`) |
| `app/services` | logic such as loads and plan checks |
| `app/channels` | the Action Cable connection and channel for live updates |
| `lib` | the callbacks on issues and relations that tell the boards about a change (`pi_board_change_hooks.rb`, installed by `init.rb`), the load test's rake tasks |
| `assets/javascripts` | the board's scripts, see "JavaScript" below |
| `assets/stylesheets` | the board's stylesheet |
| `db/migrate` | migrations |
| `test/unit` | tests of the services and models |
| `test/functional` | tests of the pages and endpoints without a browser: `*_controller_test.rb` tests one controller, `board_*_test.rb` one feature of the board through its page and the controllers that take part (`test/support/pi_board_request_support.rb`) |
| `test/integration` | tests of whole requests, such as the menu and the compression |
| `test/system` | tests in a real browser (Chrome): `board_*_system_test.rb` tests one feature of the board, named like its tests in `test/functional` where there are any; what they share is in `test/support/pi_board_system_case.rb` |
| `test/system/scenarios` | scenario tests: `*_scenario_test.rb` walks through one situation of PI Planning or an iteration in the browser as its users would, from the board to the issue in Redmine; what they share is in `test/support/pi_board_scenario_steps.rb` |
| `test/acceptance` | the acceptance criteria of every story with the tests that prove them, one file per epic (its README.md) |
| `test/support` | what several tests share: boards, request and browser helpers |
| `test/ci` | the pipeline's helpers: coverage (`simplecov.rb`), Code Quality reports, the other plugins |
| `test/load` | the load test ("Load test" below) |
| `demo` | demo data for a board to try (README.md, "Try it") |
| `docs`, `zensical.toml` | the user guide, published with GitLab Pages ("User guide" below); screenshots in `docs/img` |
| `architecture` | a model of the plugin in LikeC4, its class level generated from the code, published next to the guide (its README.md) |

The user guide's page [For developers](docs/developers.md) describes the
architecture: the main services, how a change flows through them and how the
board is kept up to date. [Design decisions](docs/decisions.md) gives the
reasons; read it before a larger change.

Rules:

- File name = class name (`app/models/pi_board_capacity.rb` → `PiBoardCapacity`).
- Prefix our classes and tables with `PiBoard`: we share one namespace with Redmine
  and every other plugin.
- Check permissions with `User.current.allowed_to?(...)` and Redmine's own
  permissions; never bypass them.
- Change issues only through Redmine (`issue.save` as the acting user), so history,
  validations and notifications apply. No raw SQL on issues.
- Comments say why, in words, without the number of an issue or story: a number
  means nothing to a reader without access to its tracker. The changelog hides
  story numbers in commit scopes for the same reason (`cliff.toml`). Released
  migrations keep the numbers they have, because a released migration is never
  edited: installations have run it already.
- A comment that starts with `ponytail:` marks a deliberate simplification: it
  names the limit the code has and how to lift it once that limit matters.
- Four interfaces hold the plugin together: board context, card payload, write
  path and save responses (`docs/developers.md`, "The four interfaces"). A
  change to one of them needs a maintainer's agreement first: open an issue
  before you start.

### JavaScript

The grid of the board is drawn in the browser: the server sends the
board as data (`PiBoardData`, in the page and as the answer to a refresh),
`pi_board_render.js` turns data into elements and `pi_board_grid.js` draws the
grid and, after a change, updates only the cards, cells and loads that changed.

- The server decides everything: which cards the user may see, what they say
  and what the user may do. An action the user may not take has no URL in the
  data, so no control is drawn; every endpoint checks the permission again.
- Text from users goes into the page as text (`textContent`, the `el()` helper of
  `pi_board_render.js`), never as HTML, so it cannot become markup or script.
- The classes and data attributes of the grid are the contract with the
  stylesheet and the other scripts; change them in all places at once.
- After every drawing `#pi-board` fires `pi-board:rendered` with the data in
  `event.detail.data`. Scripts that depend on the grid listen for it: replace
  your own part at once; read what other listeners replace in a
  `queueMicrotask`, which runs after the whole event; measure or count the grid
  in `requestAnimationFrame`, after the search has marked the cards. The lines
  (`pi_board_lines.js`) watch `#pi-board` with a `MutationObserver` instead,
  because a drop moves cards without a drawing, and the sizes of its cells with a
  `ResizeObserver`, because the browser lays out cells out of view later.
- Shared helpers instead of copies: every change goes through
  `PiBoard.save(key, work)`, which sends the changes of one thing (`key`, such as
  `task-12`) one after the other, shows whether everything is saved and refreshes
  the board afterwards; `PiBoard.refresh()` brings the board up to date;
  `PiBoard.http` sends requests, says why one failed and writes message boxes
  (`boardMessage` for the one under the toolbar): hand it the error itself, not its
  text; `PiBoard.layout.store` keeps a user's choice per project;
  `PiBoard.lines.redraw()` draws the dependency lines again after cards
  moved without a change of the grid; `PiBoard.render.el` builds elements.
- Redmine 7 has no import maps for plugins yet, so the scripts are plain scripts,
  each in its own function scope with `'use strict'`; they share only the
  `window.PiBoard` object and are included in order in `show.html.erb`.
- Behaviour in the browser is tested in `test/system`; what the data contains in
  `test/functional`.
- A refresh may answer with only the parts that changed, which
  `pi_board_grid.js` merges into what it shows. Whatever the data gets, an update
  by changes must give the same as a full build:
  `test/functional/board_state_equivalence_test.rb` checks this with
  random changes (`PI_BOARD_EQUIVALENCE_SEEDS=1..50` for a longer search).

## Daily work

Run commands in `redmine/` unless stated otherwise.

| Task | Command |
|------|---------|
| Start Redmine | `bin/rails server` |
| Console | `bin/rails console` |
| Debugger | write `debugger` in the code; the server terminal stops there |
| New migration | `bin/rails generate redmine_plugin_migration redmine_pi_board create_pi_board_xyz`, then `bin/rails redmine:plugins:migrate` |
| All plugin tests | `bin/rails test plugins/redmine_pi_board/test` |
| Faster, on several processes (CI uses one per core, up to 8) | `PARALLEL_WORKERS=4 bin/rails test plugins/redmine_pi_board/test/{unit,functional,integration}` (one extra test database per process) |
| One test file | `bin/rails test plugins/redmine_pi_board/test/functional/<file>_test.rb` |
| Browser tests only | `bin/rails test plugins/redmine_pi_board/test/system` (needs Chrome; `GOOGLE_CHROME_OPTS_ARGS=headless=new` runs it without a window) |
| Reset the database | in the plugin folder: `docker compose down -v && docker compose up -d db`, then repeat the `db:` and `load_default_data` steps |
| Check the Ruby style | `bundle exec rubocop -c plugins/redmine_pi_board/.rubocop.yml plugins/redmine_pi_board` (`-a` corrects what is safe) |
| Check the scripts | in the plugin folder: `npm ci` once, then `npm run lint` |
| Check the layer rules | `ruby plugins/redmine_pi_board/architecture/tools/class_refs.rb --check` |
| Check that the architecture model matches the code | `ruby plugins/redmine_pi_board/architecture/tools/class_refs.rb --verify-generated`; if not, run it without the option and commit the result (`architecture/README.md`) |
| Check for security issues | `gem install brakeman`, then `brakeman --add-engines-path plugins/redmine_pi_board --only-files plugins/redmine_pi_board/` (warnings about Redmine's own Ruby or Gemfile.lock are not the plugin's) |
| Measure test coverage | see the comment in `test/ci/simplecov.rb` |

Ruby follows Redmine's own RuboCop rules (`.rubocop.yml` inherits them; Redmine
leaves plugins out, hence the `-c`), the scripts ESLint's recommended rules
(`eslint.config.mjs`). On top of Redmine's rules the plugin limits the size and
complexity of methods and classes (the `Metrics` cops in `.rubocop.yml`):
Redmine switches these limits off, and code that grows unnoticed is what makes a
plugin hard to take over for the next maintainer. When a method grows past a
limit, split it by what it does, with names that say so; do not switch the cop
off for it. CI runs both, the architecture checks and Brakeman, so check before pushing. Node.js (26,
as in CI) is only needed for linting; installing the plugin never needs it.

Changes under `app/` and `config/locales/` reload on the next request. Changes to
`init.rb`, `config/routes.rb` or a new folder directly under `app/` need a server
restart.

## Supported versions

The plugin supports the current stable series of Redmine with the Rubies that
series runs on (README.md, "Requirements"). The pipeline keeps this promise in
three steps:

- every push runs the tests in the released Redmine image with PostgreSQL
  (jobs `test`, `system`, `other-plugins`), and checks that the plugin
  uninstalls and installs again;
- `main`, release tags and a nightly schedule run the job `compatibility`:
  Ruby 3.3, 3.4 and 4.0, each with the tip of Redmine's stable branch;
- `compatibility-preview` adds Redmine's trunk, which becomes the next
  release, and MySQL 8.4. It only informs: a failure there is a task, not a
  broken pipeline. MySQL is tested but not promised: a promise means a failure
  there blocks a release, and the maintainers run PostgreSQL only. It becomes
  supported once people run the plugin on MySQL and tell us (README.md,
  "Requirements").

The nightly run needs a pipeline schedule on `main` (Build → Pipeline
schedules); it runs these jobs, GitLab's scanners and Renovate ("Dependencies" below),
nothing else. When Redmine releases a new
series, add its stable branch to `compatibility`, fix what fails, and raise
`requires_redmine` in `init.rb` only if the plugin can no longer work on the
older series; the README's table and the changelog say which series a release
supports.

## Dependencies

The plugin has no dependencies of its own: it runs on what Redmine brings.
What is pinned are the tools around it: the npm packages of the linters
(`package.json`) and of the architecture model (`architecture/package.json`), the images of the pipeline (`.gitlab-ci.yml`) and of
`compose.yaml`, and the tools in `mise.toml`.
[Renovate](https://docs.renovatebot.com/) keeps them current (`renovate.json`):
in the nightly pipeline it opens one merge request for all minor and patch
updates of the tools and one for each major update, and lists what it found in
the issue "Dependency Dashboard". Renovate, because GitLab's free tier has no
bot that opens such merge requests, and Renovate works the same on GitLab and
GitHub: here as a job of the pipeline, on GitHub as a free app. Minor and patch
updates share one merge request, so a night's updates cost one review and one
pipeline; a major update may need changes and a look at its changelog, so it
comes alone. An npm package must be three days old first,
so a compromised release has time to be noticed. The job uses Renovate's full
image, which brings npm along, so it updates `package-lock.json` together with
`package.json` without a GitHub token.

Redmine, Ruby and PostgreSQL get a merge request of their own, and only for
patch versions: which series the plugin supports is a decision ("Supported
versions" above). In that merge request, raise the version wherever the
documentation names it too (README.md, this file, `AGENTS.md`, `docs/`).

Renovate does not see six versions, so raise them by hand: Zensical, Brakeman
and simplecov-cobertura, which are written into commands of `.gitlab-ci.yml`,
the image of the SonarQube scanner, whose tag it cannot read, and the versions
of Additionals and Additional Tags in `test/ci/other_plugins.sh` (with their
SHA-256). It raises
git-cliff only with the optional GitHub token ("The maintainers' servers").

## Load test

Before a release, the board is measured at the size it was designed for: about
760 cards in 5 iterations and the worst case of 2,250 cards in 6 iterations,
4 teams of 10, 5, 3 and 4 people plus 3 people without a team. One command, from
the plugin folder, with
[k6](https://grafana.com/docs/k6/latest/set-up/install-k6/) installed:

    BASE_URL=https://redmine.example.org LOAD_PASSWORD=... test/load/run.sh

It runs two tests against that Redmine, each once with polling and once with
live updates, about an hour in all:

- `test/load/board.js`, 10 minutes for each size: 10 people edit now and then
  and 25 view.
- `test/load/planning.js`, 5 minutes at 760 cards: 25 people plan together.
  Three at a time break down the same PI-Feature, add tasks, give each a person
  and, less than a second later, an iteration, and move cards. Everyone makes a
  change every ten seconds, and without live updates a board checks every two. At the
  end every person's choices must be in the breakdowns and on the board.
  `test/load/run.sh planning` runs only this one; `PEOPLE`, `PACE` and `REFRESH`
  change it.

`test/load/client.js` is the board as both tests use it: a change to what the
board and the server exchange is made there, too.

The boards must be seeded first: `rake redmine:pi_board:load_test:seed PASSWORD=...` in that
Redmine creates the projects `pi-board-load-760` and `pi-board-load-2250`, the
users `pi-load-01` to `pi-load-25` with that password, a role, four team
values and the start dates of the PIs `2027-PI1` and `2027-PI2` in the plugin
settings, and touches nothing else; `rake redmine:pi_board:load_test:remove`
takes it all away again. Seed on the day you measure: `2027-PI2`, the PI of the
760 or 2,250 cards, then starts in about four weeks and `2027-PI1` is running, as
when people plan. With the plugin's own calendar, enter the two PIs there with
such dates first. If the Redmine runs in Docker on a host you reach by SSH, set
`SSH_HOST` and `CONTAINER` and the script seeds it and switches live updates
itself. `test/load/run.sh 760` runs `board.js` for one size only, `SEED=0` skips the
seeding, `BASIC_AUTH=user:password` passes a reverse proxy's login. Settings
you use every time can go into `test/load/.env`, which is not committed.

k6 checks these limits, at the 75th percentile like Google's
Core Web Vitals: the board opens within 2.5 s (760 cards) or 4 s (2,250), measured
in a real browser (LCP) and on the server; the page shows a dropped card and a
new task within 200 ms; every change is saved within 1 s; a refresh with changes
takes at most 1 s; with live updates another board shows a change within 2 s;
fewer than 1 % of requests fail; no change is refused as a conflict and none is
lost, as nobody in the tests changes what someone else does. The summary lists what
missed its limit; the full results go to `test/load/results/`. Record the
numbers in the user guide, `docs/administration.md`, "Size and speed".

## Translations

Every text is in `config/locales/en.yml`. A translation is a file next to it,
named after the language as Redmine names it (`de.yml`, `fr.yml`), with the
same keys below its language code. To add one, copy `en.yml`, change the first
line and translate the texts; use the words Redmine's own translation uses
(`config/locales/<language>.yml` in Redmine), keep the placeholders
(`%{name}`) and do not translate the column names of the capacity sheet
("Redmine User", "Capa IT 1"). `test/unit/pi_board_locales_test.rb` fails
while a translation lacks a text or has other placeholders than `en.yml`, so
a new text needs a line in every translation; if you do not speak the
language, add the English text and say so in the merge request.

## User guide

The user guide in `docs/` is plain Markdown, built with
[Zensical](https://zensical.org). GitLab Pages publishes it from `main` and
from every release tag (job `pages` in `.gitlab-ci.yml`). To preview it while
you edit it (Python 3.11 or newer), in the plugin folder:

    pip install zensical==0.1.3
    zensical serve      # http://localhost:8000, reloads on every save

`zensical build --strict` builds it into `public/` and fails on a broken link
or a missing image, as the pipeline does. Zensical is still in beta, so its
version is pinned here and in `.gitlab-ci.yml`; to upgrade, change both and run
the strict build. `docs/decisions.md` says why the guide uses Zensical.

## Commits

[Conventional Commits](https://www.conventionalcommits.org/), always, and no
attribution lines (no `Co-Authored-By`, no "Generated with").

    <type>(<scope>): <summary in lower case>

- Types: `feat`, `fix`, `test`, `docs`, `refactor`, `perf`, `ci`, `chore`.
- Scope: optional; the area of the change or the ID of its issue or story,
  e.g. `feat(capacity): import the capacities from a spreadsheet`.
- One logical step per commit; each commit leaves the tests green.
- `feat` and `fix` appear in the changelog as features and bug fixes, so write the
  summary for a reader of the changelog.
- The pipeline of a branch fails (job `commit-messages`) if one of its commits
  does not have this form: git-cliff would leave it out of the changelog.

## Branches and merge requests

1. Start from an up-to-date `main` (of your fork, if you have no write access):
   `git switch main && git pull`
2. `git switch -c move-card-to-iteration` (a short name; with the ID of the
   issue or story if there is one)
3. Commit in small steps; run all plugin tests before pushing.
4. Push the branch and open a merge request into `main`, title in the form of
   a commit summary, description: what changed and how to test it.
5. The pipeline must be green: the plugin tests, the same tests next to the plugins Additionals
   and Additional Tags (job `other-plugins`, `test/ci/other_plugins.sh`), the linters,
   the architecture checks, Brakeman and the commit messages. The merge request also shows what it changes in the test
   coverage and in the findings of RuboCop, ESLint and Brakeman (Code Quality). GitLab's SAST and
   Secret Detection jobs only report, under the pipeline's artifacts; look at them when they find something.
   A push that only changes the user guide or other Markdown files skips the tests and checks
   (`.code-changed` in `.gitlab-ci.yml` lists what counts as code).
   Once the merge request is open, its pushes run merge request pipelines instead of branch pipelines.
   The jobs `compatibility` and `compatibility-preview` ("Supported versions" above) run on `main`;
   start them by hand in a merge request that may behave differently on another Ruby, Redmine or database.
6. A maintainer reviews; a change is merged only after review.

## Definition of Done

- The change does what its issue asks for and is covered by tests. Every line of
  `init.rb`, `app/` and `lib/` is covered; keep it so. The pipeline sets no
  minimum, because a number invites tests that run lines without checking
  anything: the merge request shows the lines a change leaves uncovered, and the
  review decides. A line no test can run in the plain suite is marked
  `# :nocov:` with the reason and tested where it can run, as in
  `app/services/pi_board_tags.rb`.
- All user-visible texts in `config/locales/en.yml`.
- `README.md` and the user guide in `docs/` updated if installation, settings or
  behaviour changed;
  `CONTRIBUTING.md` updated if the way we work changed.
- Reviewed and merged.

## Releases

Versions follow [SemVer](https://semver.org/): `feat` raises the minor
version, `fix` the patch version, a breaking change (`!` after the type) the
major version. Tags are `vX.Y.Z` and must match `version` in `init.rb`. The
maintainers agree on a release and make it:

    git switch main && git pull
    git cliff --bumped-version                 # next version, e.g. v2.1.0
    # set version '2.1.0' in init.rb
    git cliff --bump -o CHANGELOG.md
    git add init.rb CHANGELOG.md
    git commit -m "chore(release): prepare for v2.1.0"   # exact wording: skipped in the changelog
    git tag -a v2.1.0 -m "v2.1.0"
    git push && git push origin v2.1.0

The pipeline of the tag creates the GitLab release (Deploy → Releases, job
`release`) with the version's section of `CHANGELOG.md` as notes. It fails if
`CHANGELOG.md` does not start with the tagged version, so never tag without the
release commit.

## The maintainers' servers

The pipeline of the main repository does four things more, on servers the
maintainers run or with a token of theirs. Each job runs only where its CI/CD variables are set
(Settings → CI/CD → Variables), so a fork's pipeline works without them:

| Job | What it does | Variables |
|-----|--------------|-----------|
| `deploy-test` | puts every merge to `main` and every release tag on a test Redmine; on other branches it is a manual job, to try a branch before the review (the next merge to `main` replaces it there again) | `DEPLOY_HOST_TEST`, `DEPLOY_KEY_TEST`, `DEPLOY_KNOWN_HOSTS` |
| `deploy-demo` | puts every release tag on a demo Redmine | `DEPLOY_HOST_DEMO`, `DEPLOY_KEY_DEMO`, `DEPLOY_KNOWN_HOSTS` |
| `sonar` | sends `main` and every merge request to SonarQube, which comments its findings on the merge request; like SAST, it only informs | `SONAR_HOST_URL`, `SONAR_TOKEN` |
| `renovate` | in the nightly pipeline, opens the merge requests that raise pinned versions ("Dependencies") | `RENOVATE_TOKEN`: an access token with the scope `api` and at least the Developer role, protected and masked. Optional: `RENOVATE_GITHUB_COM_TOKEN`, a GitHub token without any permission, for versions and release notes Renovate reads from GitHub |

The hosts are plain host names, the keys SSH keys that may only upload the
plugin to a `deploy` user there. To use servers of your own, set the variables
in your fork.

## AI-assisted development

AI coding assistants are welcome, under one rule: the person who submits a
change is its author. Read, understand and test what an assistant wrote before
you submit it, and say in the merge request when an assistant wrote much of
it. A change goes through the same tests, review and Definition of Done,
however it was written.

Assistants follow `AGENTS.md`, which most of them read on their own;
Claude Code reads it through `CLAUDE.md`. `AGENTS.md` holds only what an agent
needs on top of this file and the code, because every line costs each session
time and attention: keep it short, and when a rule here changes, check whether
`AGENTS.md` repeats it.

For Claude Code, `.claude/settings.json` adds:

- a hook (`.claude/hooks/lint.rb`) that runs `rubocop -a` or `eslint --fix` on
  each file Claude changes and shows Claude the offenses left;
- permissions: the test and lint commands run without asking; pushing,
  dropping or resetting the database and `docker compose down` ask first;
  force pushes, anything with `RAILS_ENV=production`, reading `.env` files and
  keys, and editing `CHANGELOG.md` are blocked;
- no attribution lines in commits or merge requests.

Personal settings go into `.claude/settings.local.json`, personal instructions
into `CLAUDE.local.md`; neither is committed.

The project uses no MCP servers. Assistants use the same command-line tools as
people: `git`, [`glab`](https://gitlab.com/gitlab-org/cli) for merge requests,
pipelines and job logs on GitLab, and the commands under "Daily work".

## Help

Stuck? Open an issue with the full error output, not just the last line.
