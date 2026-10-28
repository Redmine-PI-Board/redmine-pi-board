# Redmine PI Board

SAFe program board for Redmine 7 (PI Planning and Iteration Planning).

## Install

    cd /path/to/redmine/plugins
    git clone <repository URL> redmine_pi_board   # folder name must be redmine_pi_board
    cd ..
    bundle exec rake redmine:plugins:migrate RAILS_ENV=production

Restart Redmine, then enable the "Program board" module in a project and
grant the permissions under Administration → Roles and permissions.

Enable the module in the Agile Release Train's parent project: the board covers
the issues of that project and of all its subprojects, which need no module of
their own. Users see only the issues Redmine lets them see.

## Uninstall

    bundle exec rake redmine:plugins:migrate NAME=redmine_pi_board VERSION=0 RAILS_ENV=production
    rm -rf plugins/redmine_pi_board

Restart Redmine.

Installing or removing the plugin never changes or deletes an issue: the board
works on ordinary Redmine issues, and the plugin's migrations touch only its own
tables.
