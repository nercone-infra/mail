#!/bin/sh
set -eu

: "${RSPAMD_PASSWORD:?RSPAMD_PASSWORD is required}"
: "${REDIS_PASSWORD:?REDIS_PASSWORD is required}"

rm -rf /etc/rspamd/local.d /etc/rspamd/override.d
cp -a /etc/rspamd.d/local.d    /etc/rspamd/local.d
cp -a /etc/rspamd.d/override.d /etc/rspamd/override.d

RSPAMD_PASSWORD_HASH="$(rspamadm pw -p "${RSPAMD_PASSWORD}")"
export RSPAMD_PASSWORD_HASH
envsubst '${RSPAMD_PASSWORD_HASH}' < /etc/rspamd.d/local.d/worker-controller.inc > /etc/rspamd/local.d/worker-controller.inc
envsubst '${REDIS_PASSWORD}' < /etc/rspamd.d/local.d/redis.conf > /etc/rspamd/local.d/redis.conf
chmod 640 /etc/rspamd/local.d/worker-controller.inc /etc/rspamd/local.d/redis.conf
chgrp _rspamd /etc/rspamd/local.d/worker-controller.inc /etc/rspamd/local.d/redis.conf

mkdir -p /var/lib/rspamd/dkim /run/rspamd
# Sockets left by a previous run are recreated by rspamd.
find /var/lib/rspamd /run/rspamd -type s -delete 2> /dev/null || true
[ -f /var/lib/rspamd/dkim/selectors.map ] || touch /var/lib/rspamd/dkim/selectors.map
chown -R _rspamd:_rspamd /var/lib/rspamd /run/rspamd
# The Dovecot container (user vmail, gid 5000) uses the controller socket.
chgrp vmail /run/rspamd
chmod 750 /run/rspamd

rspamadm configtest > /dev/null

exec rspamd -f -u _rspamd -g _rspamd
