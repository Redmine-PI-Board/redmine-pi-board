# AGENTS.md

Instructions for AI coding agents working on the Redmine PI Board plugin, a
program board for PI Planning in Redmine. People start with README.md and
CONTRIBUTING.md; this file adds only what an agent needs on top. CONTRIBUTING.md
is the reference for layout, workflow and the Definition of Done: read it
before your first change, and `docs/decisions.md` before a change to the design.

## Versions, and where to check them

Redmine 7.0.4 · Rails 8.1.4.1 · Ruby 4.0.10 (`mise.toml`) · PostgreSQL 17 ·
Minitest with Capybara/Selenium for system tests · plain browser JavaScript
(ES2022) · Node.js 26 for the linters only.

These versions are newer than most training data. Before you use or recommend
an API, an option or a tool, check it for the version above, in this order:

1. The code in use: Redmine's source in the Redmine root (`app/`, `lib/`,
   `test/test_helper.rb`), the installed gems (`bundle info <gem>` shows where,
   `Gemfile.lock`) and `node_modules/`.
2. Versioned official docs: https://guides.rubyonrails.org/v8.1/,
   https://api.rubyonrails.org/v8.1/, https://docs.ruby-lang.org/en/4.0/,
   https://www.redmine.org/projects/redmine/wiki/Changelog_7_0, the changelog
   of the gem or package.
3. Not these, they are outdated: the redmine.org wiki pages Plugin_Tutorial and
   Plugin_Internals (Redmine 4, `alias_method_chain`), blog posts written for
   Rails 7 or older.

If the source and a doc disagree, the source wins; say so in your summary.

## Commands

Run Ruby commands in the Redmine root (two levels above this file), JavaScript
commands in this folder. Run the checks for what you changed before you call
the work done, and show failing output in full.

| Task | Command |
|------|---------|
| All plugin tests | `bin/rails test plugins/redmine_pi_board/test` |
| Without the browser tests, faster | `PARALLEL_WORKERS=4 bin/rails test plugins/redmine_pi_board/test/{unit,functional,integration}` |
| One file, one line, one name | `bin/rails test plugins/redmine_pi_board/test/unit/<file>_test.rb:42`, `... -n /pattern/` |
| Browser tests (Chrome) | `GOOGLE_CHROME_OPTS_ARGS=headless=new bin/rails test plugins/redmine_pi_board/test/system` |
| Ruby style, with safe fixes | `bundle exec rubocop -a -c plugins/redmine_pi_board/.rubocop.yml plugins/redmine_pi_board` |
| JavaScript style (this folder) | `npm ci` once, then `npm run lint` (`-- --fix` corrects) |
| Layer rules, model up to date (this folder) | `ruby architecture/tools/class_refs.rb --check`, `ruby architecture/tools/class_refs.rb --verify-generated` (without options it regenerates) |
| Security scan (`gem install brakeman`) | `brakeman --add-engines-path plugins/redmine_pi_board --only-files plugins/redmine_pi_board/` |
| User guide (this folder) | `zensical build --strict` (`pip install zensical`, version as in `.gitlab-ci.yml`) |
| New migration | `bin/rails generate redmine_plugin_migration redmine_pi_board <name>`, then `bin/rails redmine:plugins:migrate` |

Redmine's own `.rubocop.yml` leaves `plugins/` out, so RuboCop needs the `-c`
above; without it RuboCop inspects 0 files and reports success. After changing `init.rb`,
`config/routes.rb` or adding a folder under `app/`, restart the server.

## Boundaries

Never:

- Change files outside this repository. The Redmine checkout around it is read
  only; a change there never reaches a user.
- Change issues, journals or relations past Redmine: no SQL, `update_column`,
  `update_all` or `save(validate: false)` on Redmine's tables. Use the plugin's
  write path (`PiBoardIssueUpdater`, `PiBoardTaskCreator`,
  `PiBoardFeatureCreator`, `PiBoardFollowUp`, `PiBoardDependencyUpdater`),
  which saves as the acting user, so history, validations, workflow and
  notifications apply.
- Skip a permission check. Every endpoint checks `User.current.allowed_to?` and
  Redmine's own issue permissions, even when the browser hides the control.
- Make the plugin call the network (no CDNs, external fonts, APIs or
  telemetry). Users run it on premises.
- Put user text into the page as HTML: in JavaScript use `textContent` or the
  `el()` helper of `pi_board_render.js`; in ERB rely on escaping, no `raw` or
  `html_safe` on user data.
- Edit `CHANGELOG.md` (git-cliff writes it) or a migration that is in a
  released tag; add a new migration instead.
- Read or commit secrets (`.env*`, keys, tokens), or add attribution lines
  (`Co-Authored-By`, "Generated with") to commits or merge requests.

Ask first:

- A new gem, npm package or other dependency, a new table or column, a new
  plugin setting, or a change to existing setting keys.
- A change to the data the browser gets (`PiBoardData`) or to routes:
  other scripts and the stylesheet depend on them.
- Deleting files, or changing CI, deployment or release files.
- Committing, pushing, opening a merge request, or anything that touches a
  server.

## How to work

Work like the senior engineer, architect and UX designer this project would
hire. In practice:

- Read before you write. Open the code and the tests around a change before
  you change it; never guess what code you have not opened does.
- Fix the cause, not the symptom, with the smallest change that does it. No
  refactors or reformatting outside the task.
- Prove it with a test that fails without your change: unit tests for services
  and models, functional tests for controllers and the board's data, system
  tests for behaviour in the browser. Follow the existing tests: Minitest,
  `assert_not` over `assert !`, Redmine's fixtures and helpers (`log_user`,
  `with_settings`, `Redmine::ControllerTest`).
- Fit the design that exists. Logic goes into `app/services`, controllers stay
  thin, one class per file named like the file, everything prefixed with
  `PiBoard`. Prefer Redmine's and Rails' own mechanisms (settings, permissions,
  safe attributes, i18n, view hooks, model callbacks) to new code.
- Keep the board fast at the size it is designed for: the load test covers boards of
  760 and 2,250 cards (docs/administration.md, "Size and speed"). Watch for N+1 queries and
  for work per card in Ruby or JavaScript.
- An update by changes must give the same result as a full build of the board;
  `test/functional/board_state_equivalence_test.rb` checks it.
- Design screens for the planners who use them. Match Redmine's look and
  patterns (its CSS classes, icons, forms, flash messages) instead of inventing
  new ones. Every visible text goes into `config/locales/en.yml`, written in
  the users' words, not the code's. Errors say what happened and what to do.
  Controls work with the keyboard and have labels, and colour never carries
  meaning alone.
- Keep it maintainable for the next contributor: plain code over clever code,
  comments only where the reason is not obvious, and update README.md, the
  user guide in `docs/` or CONTRIBUTING.md when behaviour, settings or the way
  of working change.
- When the task is unclear, or a good solution needs one of the "Ask first"
  steps, stop and ask instead of guessing.

## Redmine 7 details that are easy to get wrong

- `init.rb` runs on every code reload in development (Redmine calls it in
  `to_prepare`); keep it idempotent, as its guarded
  `Issue.include(...) unless Issue.include?(...)` does.
- Plugins cannot add to Redmine's import map yet, so the board's scripts are
  plain scripts, each in its own function scope with `'use strict'`, sharing
  only `window.PiBoard`, included in order in `show.html.erb`
  (CONTRIBUTING.md, "JavaScript").
- Assets are served by Propshaft: reference them with
  `javascript_include_tag 'x', plugin: 'redmine_pi_board'` (likewise for
  stylesheets and images).
- Uninstalling (`redmine:plugins:migrate NAME=redmine_pi_board VERSION=0`)
  must work and must never change an issue: migrations touch only the
  plugin's own tables and stay reversible.

## Commits

Conventional Commits, as CONTRIBUTING.md describes:
`<type>(<scope>): <summary in lower case>`, types feat, fix, test, docs,
refactor, perf, ci, chore. One logical step per commit, tests green on each.
CI rejects other messages.
