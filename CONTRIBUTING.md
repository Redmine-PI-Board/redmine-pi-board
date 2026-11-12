# Contributing

Developer guide for the Redmine PI Board plugin. For installing the plugin in a
Redmine, see [README.md](README.md).

## How the setup works

| What | Where | Pinned by |
|------|-------|-----------|
| PostgreSQL | Docker, `infrastructure` repo | image tag in `compose.yaml` |
| Ruby 4.0.7, Redmine 7.0.2 | natively on the laptop (Debian/Ubuntu, or Ubuntu in WSL2) | mise, Redmine git tag |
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
    mise use ruby@4.0.7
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
| `app/controllers`, `app/views` | pages and endpoints |
| `app/models` | our own tables |
| `app/services` | logic such as loads and plan checks |
| `db/migrate` | migrations |
| `test/unit`, `test/functional`, `test/integration` | tests |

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

## Daily work

Run commands in `redmine/` unless stated otherwise.

| Task | Command |
|------|---------|
| Start Redmine | `bin/rails server` |
| Console | `bin/rails console` |
| Debugger | write `debugger` in the code; the server terminal stops there |
| New migration | `bin/rails generate redmine_plugin_migration redmine_pi_board create_pi_board_xyz`, then `bin/rails redmine:plugins:migrate` |
| All plugin tests | `bin/rails test plugins/redmine_pi_board/test` |
| One test file | `bin/rails test plugins/redmine_pi_board/test/functional/<file>_test.rb` |
| Reset the database | in `infrastructure/`: `docker compose down -v && docker compose up -d`, then repeat the `db:` and `load_default_data` steps |

Changes under `app/` and `config/locales/` reload on the next request. Changes to
`init.rb`, `config/routes.rb` or a new folder directly under `app/` need a server
restart.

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
5. The pipeline must be green: the plugin tests and the commit messages.
6. The other developer reviews; merge only after review. To try the branch on
   https://pi-test.dvpdev.me first, run the manual `deploy-test` job of its
   pipeline; the next merge to `main` replaces it there again.
7. Set the Jira story to Done once merged and the Definition of Done is met.

## Definition of Done

- Acceptance criteria met and covered by tests. "Nice to have" items are not part of it.
- All user-visible texts in `config/locales/en.yml`.
- `README.md` updated if installation, settings or behaviour changed;
  `CONTRIBUTING.md` updated if the way we work changed.
- Reviewed and merged.

## Releases

Versions follow [SemVer](https://semver.org/); while we are below 1.0, `feat`
raises the minor version and `fix` the patch version. Tags are `vX.Y.Z` and must
match `version` in `init.rb`. Every merge to `main` is deployed to
https://pi-test.dvpdev.me, every tag to https://pi-demo.dvpdev.me (see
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

## Help

Stuck? Send the full error output (not just the last line) to the other developer.
