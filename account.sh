#!/usr/bin/env bash
# Manages the domains, accounts and aliases of the mail server.
#
#   ./account.sh domain add|remove <domain>
#   ./account.sh user add|password|remove <user@domain>
#   ./account.sh alias add|remove <source@domain> <destination>
#   ./account.sh list
set -euo pipefail

cd "$(dirname "$0")"

sql() {
    docker compose exec -T -u postgres postgres psql -q -v ON_ERROR_STOP=1 -d mail "$@" -f -
}

address() {
    if [[ ! "$1" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]]; then
        echo "Invalid address: $1" >&2
        exit 1
    fi
}

password_hash() {
    local PASSWORD CONFIRMATION
    IFS= read -r -s -p "Password: " PASSWORD; echo >&2
    IFS= read -r -s -p "Password (again): " CONFIRMATION; echo >&2
    if [ "${PASSWORD}" != "${CONFIRMATION}" ] || [ -z "${PASSWORD}" ]; then
        echo "The passwords are empty or do not match" >&2
        exit 1
    fi
    # Through stdin, so the password never appears in a process list.
    printf '%s\n%s\n' "${PASSWORD}" "${PASSWORD}" | docker compose exec -T dovecot doveadm pw -s ARGON2ID
}

case "${1:-} ${2:-}" in
    "domain add")
        sql -v domain="${3:?domain}" <<< "INSERT INTO domains (domain) VALUES (lower(:'domain'));"
        ;;
    "domain remove")
        sql -v domain="${3:?domain}" <<< "DELETE FROM domains WHERE domain = lower(:'domain');"
        ;;
    "user add")
        address "${3:?address}"
        HASH=$(password_hash | tr -d '\r')
        sql -v user="${3%@*}" -v domain="${3#*@}" -v hash="${HASH}" <<< "INSERT INTO accounts (username, domain, password) VALUES (lower(:'user'), lower(:'domain'), :'hash');"
        ;;
    "user password")
        address "${3:?address}"
        HASH=$(password_hash | tr -d '\r')
        sql -v user="${3%@*}" -v domain="${3#*@}" -v hash="${HASH}" <<< "UPDATE accounts SET password = :'hash' WHERE username = lower(:'user') AND domain = lower(:'domain');"
        ;;
    "user remove")
        address "${3:?address}"
        sql -v user="${3%@*}" -v domain="${3#*@}" <<< "DELETE FROM accounts WHERE username = lower(:'user') AND domain = lower(:'domain');"
        echo "The mailbox in data/vmail/${3#*@}/${3%@*} is kept; remove it yourself when it is no longer needed." >&2
        ;;
    "alias add")
        address "${3:?source}"
        sql -v source="${3}" -v destination="${4:?destination}" <<< "INSERT INTO aliases (source, destination) VALUES (lower(:'source'), lower(:'destination'));"
        ;;
    "alias remove")
        sql -v source="${3:?source}" -v destination="${4:?destination}" <<< "DELETE FROM aliases WHERE source = lower(:'source') AND destination = lower(:'destination');"
        ;;
    "list "*)
        sql <<< "SELECT domain, active FROM domains ORDER BY domain;
SELECT username || '@' || domain AS account, active FROM accounts ORDER BY domain, username;
SELECT source, destination, active FROM aliases ORDER BY source, destination;"
        ;;
    *)
        sed -n '2,8p' "$0" >&2
        exit 2
        ;;
esac
