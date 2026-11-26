#!/usr/bin/env bash
# Generates a DKIM key for a domain, prints its DNS record and makes it the
# signing key (the previous key of the domain is removed).
#
#   ./dkim.sh [domain] [selector]
set -euo pipefail

DOMAIN="${1:-nercone.dev}"
SELECTOR="${2:-$(date +%Y%m%d)}"

cd "$(dirname "$0")"

if [[ ! "${DOMAIN}" =~ ^[a-z0-9.-]+$ ]] || [[ ! "${SELECTOR}" =~ ^[a-z0-9-]+$ ]]; then
    echo "Invalid domain or selector" >&2
    exit 1
fi

KEY="/var/lib/rspamd/dkim/${DOMAIN}.${SELECTOR}.key"
MAP="/var/lib/rspamd/dkim/selectors.map"

rspamd() {
    docker compose exec -T rspamd "$@"
}

echo "> Generate the key of ${SELECTOR}._domainkey.${DOMAIN}"
if rspamd test -f "${KEY}"; then
    echo "Exists: ${KEY}"
else
    rspamd rspamadm dkim_keygen -b 2048 -s "${SELECTOR}" -d "${DOMAIN}" -k "${KEY}" > /dev/null
    rspamd chown _rspamd:_rspamd "${KEY}"
    rspamd chmod 600 "${KEY}"
fi

echo
echo "> DNS record"
PUBLIC_KEY=$(rspamd sh -c "openssl pkey -in '${KEY}' -pubout -outform DER 2> /dev/null | base64 | tr -d '\n'")
if [ -z "${PUBLIC_KEY}" ]; then
    echo "The key is not readable: ${KEY}" >&2
    exit 1
fi
printf '%s TXT "v=DKIM1; k=rsa; p=%s"\n' "${SELECTOR}._domainkey.${DOMAIN}." "${PUBLIC_KEY}"

echo
echo "> Activate (publish the record first: mail signed with an unpublished key fails DKIM)"
read -r -p "Is the record published? [y/N] " ANSWER
if [ "${ANSWER}" != y ]; then
    echo "Not activated. Run this script again with the same selector after publishing."
    exit 0
fi
PREVIOUS=$(rspamd sh -c "awk -v d='${DOMAIN}' '\$1 == d { print \$2 }' '${MAP}'")
rspamd sh -c "touch '${MAP}' && awk -v d='${DOMAIN}' '\$1 != d' '${MAP}' > '${MAP}.tmp' && echo '${DOMAIN} ${SELECTOR}' >> '${MAP}.tmp' && mv '${MAP}.tmp' '${MAP}' && chown _rspamd:_rspamd '${MAP}'"
echo "Signing ${DOMAIN} with ${SELECTOR}"
if [ -n "${PREVIOUS}" ] && [ "${PREVIOUS}" != "${SELECTOR}" ]; then
    echo "Keep the DNS record of ${PREVIOUS} for a few days (messages in transit), then remove it and ${DOMAIN}.${PREVIOUS}.key."
fi

docker compose exec rspamd rspamadm configtest
docker compose restart rspamd
