# Redmine PI Board

A program board for Redmine 7: PI Planning and Iteration Planning as the
Scaled Agile Framework (SAFe®) describes them, on ordinary Redmine issues.

![The program board of a demo project: five iteration columns, a lane per person grouped by team, task cards, and a side panel with the PI-Features.](docs/img/board-people.png)

- **One plan, in Redmine.** The columns are the iterations of a PI, the rows
  the teams or a lane per person, the cards ordinary issues. Every change on
  the board is a normal Redmine change by the person who makes it, with its
  history, validations, workflow and notifications. The plugin keeps no copy
  of issue data, so nothing is synchronized.
- **Capacity and load.** Each person's capacity per iteration, absences and
  public holidays, and the load of every cell against it.
- **Dependencies and forecast.** Dependencies as Redmine relations, graded in
  three levels on the cards and as lines, and a forecast of when each task is
  worked on.
- **Plan check.** The planning problems of a PI in one list, with proposals
  that fix wrong orders or place the unplanned tasks.
- **Spillovers and summary.** A review of the unfinished tasks of an
  iteration with one-click carry-over, and a summary of what is planned and
  completed in a PI.
- **Nothing else to run.** No additional gem, service or network access; all
  data stays in Redmine's database.
- **English and German.** Each user sees the board in the language of their
  Redmine account; more translations are welcome.

## Try it

With Docker, in a clone of this repository:

    docker compose up -d
    docker compose exec -u redmine redmine bin/rails runner plugins/redmine_pi_board/demo/gipfeli_go.rb

The first command starts Redmine with the plugin on http://localhost:3000 (its
first start takes about a minute), the second fills it with demo data: a
fictional bakery app that two teams plan, with a PI that has just ended and
one to plan. Log in as `rthalmann` with the password `demodemo` and open the
project "Gipfeli Go", "Program board". `docker compose down -v` removes it all
again. This setup is for your own computer only: its passwords are known.

## Documentation

The [user guide](https://redmine-pi-board-a63f2c.pages.fhnw.ch/) describes the
board for the people who plan with it, for administrators and for developers.
Its source is in [docs/](docs/index.md):

- [Quick start](docs/quick-start.md) and [the board in detail](docs/board.md)
- [Administration](docs/administration.md): installation, every setting,
  recommended settings, live updates, size and speed
- [For developers](docs/developers.md) and [design decisions](docs/decisions.md):
  the architecture and the reasons behind it
- [The architecture model](architecture/README.md): the plugin in LikeC4, with
  an [interactive viewer](https://redmine-pi-board-a63f2c.pages.fhnw.ch/architecture/)

## Requirements

| | Supported | Tested by the pipeline |
|---|---|---|
| Redmine | 7.0 | 7.0.4 on every change; the tip of the 7.0 branch on `main` and every night |
| Ruby | 3.3, 3.4, 4.0 | 4.0 on every change; 3.3 and 3.4 on `main` and every night |
| Database | PostgreSQL | PostgreSQL 17 |
| Browser | a current Firefox, Chrome, Edge or Safari, with JavaScript | Chrome |

MySQL 8.4 and Redmine's trunk are tested as well, but not promised yet: tell us
if you run the plugin on MySQL.

Optional: the plugin [Additional Tags](https://github.com/AlphaNodes/additional_tags)
for tags on the cards.

## Install

    cd /path/to/redmine/plugins
    git clone https://github.com/Redmine-PI-Board/redmine-pi-board redmine_pi_board
    cd ..
    bundle exec rake redmine:plugins:migrate RAILS_ENV=production

The folder must be named `redmine_pi_board`. Restart Redmine, then:

1. set the trackers and fields under Administration → Plugins → PI Board →
   Configure;
2. enable the module "Program board" in the parent project of the Agile
   Release Train (its active subprojects need no module of their own);
3. grant the permissions under Administration → Roles and permissions.

[Administration](docs/administration.md) explains each step and every setting.
The settings are global: every project with the module uses the same
configuration.

## Update

    cd /path/to/redmine/plugins/redmine_pi_board
    git pull
    cd ../..
    bundle exec rake redmine:plugins:migrate RAILS_ENV=production

Restart Redmine. [CHANGELOG.md](CHANGELOG.md) lists what each version changed.
Boards that are open load themselves again within seconds; only those opened
with version 2.1.0 or older have to be reloaded by hand.

## Uninstall

    bundle exec rake redmine:plugins:migrate NAME=redmine_pi_board VERSION=0 RAILS_ENV=production
    rm -rf plugins/redmine_pi_board

Restart Redmine. Installing or removing the plugin never changes or deletes an
issue: the board works on ordinary Redmine issues, and the plugin's migrations
touch only its own tables.

## Contributing and support

Bug reports, ideas and merge requests are welcome:
[CONTRIBUTING.md](CONTRIBUTING.md) describes the setup and the way of working,
[CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) what we expect of each other. Please
report security problems in private, as [SECURITY.md](SECURITY.md) says.

## Maintenance

The plugin started as a student project of Diego Varela and Michael Laue at the
FHNW University of Applied Sciences and Arts Northwestern Switzerland. Diego
Varela maintains it on a best-effort basis:

- It supports the current stable series of Redmine. When Redmine releases a new
  series, a release of the plugin follows for it; the older series is supported
  until then.
- Fixes, also for security problems, go into the latest release. Versions
  follow [SemVer](https://semver.org/), and [CHANGELOG.md](CHANGELOG.md) says
  what a release changes.
- Bug reports and merge requests are read; there is no promise of when. If you
  rely on the plugin and want to help maintain it, open an issue: more
  maintainers are welcome.

## Use of AI tools

This plugin is developed with the help of AI coding assistants. The repository
contains shared instructions and settings for them (`AGENTS.md`, `CLAUDE.md`
and `.claude/`; see CONTRIBUTING.md, "AI-assisted development").

Every change goes through the same process, however it was written: the
automated tests and linters, a review and the Definition of Done. The person
who submits a change is responsible for it.

## Trademarks

SAFe and Scaled Agile Framework are registered trademarks of Scaled Agile,
Inc. This plugin is an independent project. It is not affiliated with,
sponsored by or endorsed by Scaled Agile, Inc. or the Redmine project.

## License

Copyright (C) 2026 Diego Varela and Michael Laue

This program is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License as published by the Free Software
Foundation; either version 2 of the License, or (at your option) any later
version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
PARTICULAR PURPOSE. See the GNU General Public License for more details.

The full text is in [LICENSE](LICENSE). It is the license of Redmine itself.
