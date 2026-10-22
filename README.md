# Redmine PI Board

SAFe program board for Redmine 7 (PI Planning and Iteration Planning).

## Install

    cd /path/to/redmine/plugins
    git clone <repository URL> redmine_pi_board   # folder name must be redmine_pi_board
    cd ..
    bundle exec rake redmine:plugins:migrate RAILS_ENV=production

Restart Redmine, then enable the "Program board" module in a project and
grant the permissions under Administration → Roles and permissions.

## Uninstall

    bundle exec rake redmine:plugins:migrate NAME=redmine_pi_board VERSION=0 RAILS_ENV=production
    rm -rf plugins/redmine_pi_board

Restart Redmine.
