#!/usr/bin/env bash
# DKIM keys of rspamd, managed by the dkim service (dkim/dkim.py), which
# rotates them and updates the DNS records by itself.
#
#   ./dkim.sh print   prints the DNS records of the keys
#   ./dkim.sh check   rotates, publishes or removes now if due (as the service does every hour)
#
# A new domain: add it to DKIM_DOMAINS in docker-compose.yml and run
# docker compose up -d dkim. It is signed DKIM_PUBLISH_DELAY later.
set -euo pipefail

cd "$(dirname "$0")"

case "${1:-print}" in
    print|check)
        docker compose exec -T dkim python3 /usr/local/lib/dkim/dkim.py "$1"
        ;;
    *)
        echo "Usage: $0 [print|check]" >&2
        exit 2
        ;;
esac
