#!/usr/bin/env bash
# The load test of a release in one command (see CONTRIBUTING.md, "Load test").
# Seeds the two boards on the server, then runs k6 with polling and with live updates:
# test/load/board.js for each size, and test/load/planning.js on the board of 760 cards.
# Results go to test/load/results/.
#
#   BASE_URL=https://redmine.example.org LOAD_PASSWORD=... test/load/run.sh [760|2250|planning|all]
#
# Environment (test/load/.env, which is not committed, may set any of it for good):
#   BASE_URL       the Redmine to test (required)
#   SSH_HOST       user@host where that Redmine runs in Docker, for seeding and the live
#                  updates setting; empty (default): seed and set it by hand
#   CONTAINER      the Redmine container there (required with SSH_HOST)
#   LOAD_PASSWORD  password for the seeded users pi-load-01..25 (required)
#   BASIC_AUTH     "user:password" if a reverse proxy asks for basic auth
#   SEED=0         skip seeding (the boards are there already)
#   DURATION       of each run of board.js (default 10m), MINUTES of planning.js (default 5)
set -euo pipefail
cd "$(dirname "$0")/../.."
which=${1:-all}
# shellcheck source=/dev/null
[ -f test/load/.env ] && . test/load/.env
: "${BASE_URL:?Set BASE_URL to the Redmine to test}"
: "${LOAD_PASSWORD:?Set LOAD_PASSWORD for the seeded users}"
SSH_HOST=${SSH_HOST:-}
[ -z "$SSH_HOST" ] || : "${CONTAINER:?Set CONTAINER to the Redmine container on $SSH_HOST}"
export BASE_URL LOAD_PASSWORD BASIC_AUTH="${BASIC_AUTH:-}" DURATION="${DURATION:-10m}" MINUTES="${MINUTES:-5}"
command -v k6 > /dev/null || { echo "k6 is not installed: https://grafana.com/docs/k6/latest/set-up/install-k6/"; exit 1; }

# Runs Redmine's rails runner or rake in the container; the password goes over stdin.
remote() {
  ssh "$SSH_HOST" "read -r password; sudo docker exec -e PASSWORD=\"\$password\" $CONTAINER $*" <<< "$LOAD_PASSWORD"
}
live_updates() {  # live_updates 0|1
  [ -n "$SSH_HOST" ] || { echo "Set live updates to $1 by hand, then press Enter."; read -r _; return; }
  remote bin/rails runner -e production \
    "\"Setting.plugin_redmine_pi_board = Setting.plugin_redmine_pi_board.merge('live_updates' => '$1')\""
}

case $which in
  760|planning) sizes=(760) ;; 2250) sizes=(2250) ;; all) sizes=(760 2250) ;;
  *) echo "usage: $0 [760|2250|planning|all]"; exit 1 ;;
esac

if [ "${SEED:-1}" != 0 ] && [ -n "$SSH_HOST" ]; then
  for size in "${sizes[@]}"; do
    echo "== seeding the board of $size cards on $SSH_HOST"
    remote bin/rake redmine:pi_board:load_test:seed SIZE="$size" RAILS_ENV=production
  done
fi

mkdir -p test/load/results
trap 'live_updates 1' EXIT # as in a new installation
status=0
run() {  # run board|planning 760|2250: with polling, then with live updates
  for live in 0 1; do
    echo "== $1, $2 cards, live updates $live"
    live_updates "$live"
    SIZE=$2 PROJECT=pi-board-load-$2 LIVE=$live k6 run --quiet "test/load/$1.js" || status=1
  done
}
[ "$which" = planning ] || for size in "${sizes[@]}"; do run board "$size"; done
[[ $which != planning && $which != all ]] || run planning 760
exit $status
