#!/usr/bin/env bash
# Applies configuration changes (the entrypoints render the configuration on start).
set -euo pipefail

cd "$(dirname "$0")"

docker compose restart postfix dovecot rspamd
