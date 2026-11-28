# Contributing

Developer guide for the Redmine PI Board plugin. For installing the plugin in a
Redmine, see [README.md](README.md).

## How the setup works

| What | Where | Pinned by |
|------|-------|-----------|
| PostgreSQL | Docker, `infrastructure` repo | image tag in `compose.yaml` |
| Ruby 4.0.10, Redmine 7.0.2 | natively on the laptop (Debian/Ubuntu, or Ubuntu in WSL2) | `mise.toml` of this repo, Redmine git tag |
| This plugin | `redmine/plugins/redmine_pi_board` | this repo |
| Production | Docker on the server, image `redmine:7.0.2` | `compose.server.yaml` |

    redmine-safe-plugin/
      infrastructure/                 Docker infrastructure (repo)
      redmine/                        Redmine 7.0.2 checkout: read, never change or commit
        plugins/redmine_pi_board/     this repo: all our work happens here

Only change files in this repo. Anything changed elsewhere in `redmine/` never
reaches the customer.

## First-time setup

Prerequisites: Docker, the system packages and mise as described in the
infrastructure README, and an SSH key in GitLab.

    git clone git@gitlab.fhnw.ch:ip5-ai-enhanced-development-process/infrastructure.git
    cd infrastructure && cp .env.example .env && docker compose up -d && cd ..
    git clone --branch 7.0.2 --depth 1 https://github.com/redmine/redmine.git
    git clone git@gitlab.fhnw.ch:ip5-ai-enhanced-development-process/redmine-pi-board.git redmine/plugins/redmine_pi_board
    cd redmine
    mise use ruby@4.0.10
    cp ../infrastructure/dev/database.yml config/database.yml   # before bundle install
    bundle install
    bin/rails db:create db:migrate redmine:plugins:migrate
    bin/rails redmine:load_default_data REDMINE_LANG=en
    bin/rails db:test:prepare
    bin/rails server

Open http://localhost:3000 (admin / admin), enable the "Program board" module in a
project. Port 3000 taken? `mise set PORT=3001` in `redmine/` (local only).

## Where code goes

| Path | Contents |
|------|----------|
| `init.rb` | plugin registration, project module, permissions, menu, settings |
| `config/routes.rb` | URLs |
| `config/locales/en.yml` | every user-visible text; no hard-coded strings |
| `app/controllers`, `app/views` | pages and endpoints: one controller per resource of the board (cards, their place and dependencies, tasks, PI-Features, their PI, breakdown and tasks) on `PiBoardBaseController`, with resourceful routes in `config/routes.rb`; a new action needs its permission in `init.rb` |
| `app/helpers/pi_board_data_helper.rb` | the board as data for the browser (PB-908) |
| `app/services/pi_board_state.rb` | the board's state, updated by changes (PB-909); each build of the data gets a fresh view context with its board view's assigns |
| `app/models` | our own tables (capacities, the change log of the boards) |
| `app/services` | logic such as loads and plan checks |
| `app/jobs` | background jobs (pre-rendering the board after a change) |
| `assets/javascripts` | the board's scripts, see "JavaScript" below |
| `db/migrate` | migrations |
| `test/unit`, `test/functional`, `test/integration` | tests without a browser |
| `test/system` | tests in a real browser (Chrome) |
| `docs`, `zensical.toml` | the user guide, published with GitLab Pages ("User guide" below); screenshots in `docs/img` |

Rules:

- File name = class name (`app/models/pi_board_capacity.rb` → `PiBoardCapacity`).
- Prefix our classes and tables with `PiBoard`: we share one namespace with Redmine
  and every other plugin.
- Check permissions with `User.current.allowed_to?(...)` and Redmine's own
  permissions; never bypass them.
- Change issues only through Redmine (`issue.save` as the acting user), so history,
  validations and notifications apply. No raw SQL on issues.
- The four interfaces between the two work areas (board context, card payload,
  write path, save responses) change only after both developers agree.

### JavaScript

The grid of the board is drawn in the browser (PB-908): the server sends the
board as data (`PiBoardDataHelper`, in the page and as the answer to a refresh),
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
  `event.detail.data`. Scripts that depend on the grid listen for it.
- Redmine 7 has no import maps for plugins yet, so the scripts are plain scripts,
  each in its own function scope with `'use strict'`; they share only the
  `window.PiBoard` object and are included in order in `show.html.erb`.
- Behaviour in the browser is tested in `test/system`; what the data contains in
  `test/functional`.
- A refresh may answer with only the parts that changed (PB-909), which
  `pi_board_grid.js` merges into what it shows. Whatever the data gets, an update
  by changes must give the same as a full build:
  `test/functional/program_boards_state_equivalence_test.rb` checks this with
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
| Faster, on 4 processes (as CI does) | `PARALLEL_WORKERS=4 bin/rails test plugins/redmine_pi_board/test/{unit,functional,integration}` (one extra test database per process) |
| One test file | `bin/rails test plugins/redmine_pi_board/test/functional/<file>_test.rb` |
| Browser tests only | `bin/rails test plugins/redmine_pi_board/test/system` (needs Chrome; `GOOGLE_CHROME_OPTS_ARGS=headless=new` runs it without a window) |
| Reset the database | in `infrastructure/`: `docker compose down -v && docker compose up -d`, then repeat the `db:` and `load_default_data` steps |
| Check the Ruby style | `bundle exec rubocop -c plugins/redmine_pi_board/.rubocop.yml plugins/redmine_pi_board` (`-a` corrects what is safe) |
| Check the scripts | in the plugin folder: `npm ci` once, then `npm run lint` |
| Check for security issues | `gem install brakeman`, then `brakeman --add-engines-path plugins/redmine_pi_board --only-files plugins/redmine_pi_board/` (warnings about Redmine's own Ruby or Gemfile.lock are not the plugin's) |
| Measure test coverage | see the comment in `test/ci/simplecov.rb` |

Ruby follows Redmine's own RuboCop rules (`.rubocop.yml` inherits them; Redmine
leaves plugins out, hence the `-c`), the scripts ESLint's recommended rules
(`eslint.config.mjs`). CI runs both, and Brakeman, so check before pushing. Node.js (24 LTS, as in CI) is only
needed for linting; installing the plugin never needs it.

Changes under `app/` and `config/locales/` reload on the next request. Changes to
`init.rb`, `config/routes.rb` or a new folder directly under `app/` need a server
restart.

## Load test

Before a release, the board is measured at the customer's size (PB-1003): about
760 cards in 5 iterations and the worst case of 2,250 cards in 6 iterations,
4 teams of 10, 5, 3 and 4 people plus 3 people without a team, with 10 people
editing and 25 viewing at the same time. One command, from the plugin folder,
with [k6](https://grafana.com/docs/k6/latest/set-up/install-k6/) installed:

    LOAD_PASSWORD=... BASIC_AUTH=user:password test/load/run.sh

It seeds the two boards on pi-test (`rake redmine:pi_board:load_test:seed` in
the Redmine container, over SSH), then runs `test/load/board.js` for each size,
once with polling and once with live updates (PB-907), 10 minutes each. The
seed creates its own projects `pi-board-load-760` and `pi-board-load-2250`, the
users `pi-load-01` to `pi-load-25` with `LOAD_PASSWORD`, a role and four team
values, and touches nothing else; `rake redmine:pi_board:load_test:remove` takes
it all away again. `test/load/run.sh 760` runs one size, `SEED=0` skips the
seeding. Another Redmine: set `BASE_URL`, and `SSH_HOST` and `CONTAINER` for its
Docker host, or `SSH_HOST=` to seed it by hand.

k6 checks the limits agreed on 20.11.2026, at the 75th percentile like Google's
Core Web Vitals: the board opens within 2.5 s (760 cards) or 4 s (2,250), measured
in a real browser (LCP) and on the server; a drop reacts within 200 ms (INP) and
a move is saved within 1 s; a refresh with changes takes at most 1 s; with live
updates another board shows a change within 2 s (every viewer's board refreshes
after each live message, as the board does); fewer than 1 % of requests
fail (conflicts between two editors are counted apart). The summary lists what
missed its limit; the full results go to `test/load/results/`. Record the
numbers in the user guide, `docs/administration.md`, "Size and speed".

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
the strict build. `docs/developers.md` says why the guide uses Zensical.

## Commits

[Conventional Commits](https://www.conventionalcommits.org/), always, and no
attribution lines (no `Co-Authored-By`, no "Generated with").

    <type>(<scope>): <summary in lower case>

- Types: `feat`, `fix`, `test`, `docs`, `refactor`, `perf`, `ci`, `chore`.
- Scope: the story ID when there is one, e.g. `feat(pb-302): move card to another iteration`.
- One logical step per commit; each commit leaves the tests green.
- `feat` and `fix` appear in the changelog as features and bug fixes, so write the
  summary for a reader of the changelog.
- The pipeline of a branch fails (job `commit-messages`) if one of its commits
  does not have this form: git-cliff would leave it out of the changelog.

## Branches and merge requests

1. `git switch main && git pull`
2. `git switch -c pb-302-move-card` (story ID + short name)
3. Commit in small steps; run all plugin tests before pushing.
4. `git push -u origin pb-302-move-card`, open a merge request into `main`,
   title `feat(pb-302): ...`, description: what changed and how to test it.
5. The pipeline must be green: the plugin tests, the same tests with the customer's plugins Additionals
   and Additional Tags installed (job `customer-plugins`, `test/ci/customer_plugins.sh`), the linters,
   Brakeman and the commit messages. The merge request also shows what it changes in the test
   coverage and in the findings of RuboCop, ESLint and Brakeman (Code Quality). GitLab's SAST and
   Secret Detection jobs only report, under the pipeline's artifacts; look at them when they find something.
   A push that only changes the user guide or other Markdown files skips the tests and checks
   (`.code-changed` in `.gitlab-ci.yml` lists what counts as code).
   Once the merge request is open, its pushes run merge request pipelines instead of branch pipelines.
   Job `sonar` sends each of them to [SonarQube](https://sonar.dvpdev.me), which comments its
   findings on the merge request; like SAST, it only informs.
6. The other developer reviews; merge only after review. To try the branch on
   https://pi-test.dvpdev.me first, run the manual `deploy-test` job of its
   pipeline; the next merge to `main` replaces it there again.
7. Set the Jira story to Done once merged and the Definition of Done is met.

## Definition of Done

- Acceptance criteria met and covered by tests. "Nice to have" items are not part of it.
- All user-visible texts in `config/locales/en.yml`.
- `README.md` and the user guide in `docs/` updated if installation, settings or
  behaviour changed;
  `CONTRIBUTING.md` updated if the way we work changed.
- Reviewed and merged.

## Releases

Versions follow [SemVer](https://semver.org/); while we are below 1.0, `feat`
raises the minor version and `fix` the patch version. Tags are `vX.Y.Z` and must
match `version` in `init.rb`. Every merge to `main` is deployed to
https://pi-test.dvpdev.me, every tag to https://pi-demo.dvpdev.me and pi-test (see
`.gitlab-ci.yml`). Releases are agreed between both developers.

    git switch main && git pull
    git cliff --bumped-version                 # next version, e.g. v0.2.0
    # set version '0.2.0' in init.rb
    git cliff --bump -o CHANGELOG.md
    git add init.rb CHANGELOG.md
    git commit -m "chore(release): prepare for v0.2.0"   # exact wording: skipped in the changelog
    git tag -a v0.2.0 -m "v0.2.0"
    git push && git push origin v0.2.0

The pipeline of the tag creates the GitLab release (Deploy → Releases, job
`release`) with the version's section of `CHANGELOG.md` as notes. It fails if
`CHANGELOG.md` does not start with the tagged version, so never tag without the
release commit.

## AI-assisted development

AI coding assistants follow `AGENTS.md`, which most of them read on their own;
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
pipelines and job logs on GitLab, Atlassian's `twg` for the Jira stories, and
the commands under "Daily work". Their changes go through the same tests,
review and Definition of Done as any other.

## Help

Stuck? Send the full error output (not just the last line) to the other developer.
