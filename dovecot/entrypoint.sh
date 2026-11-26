#!/bin/sh
set -eu

(umask 027 && envsubst '${MAIL_DB_PASSWORD}' < /etc/dovecot.d/dovecot.conf > /etc/dovecot/dovecot.conf)
chgrp dovecot /etc/dovecot/dovecot.conf

(umask 077 && printf 'Password: %s\n' "${RSPAMD_PASSWORD:?RSPAMD_PASSWORD is required}" > /etc/dovecot/rspamd-password)
chown vmail:vmail /etc/dovecot/rspamd-password

rm -rf /etc/dovecot/sieve
cp -a /etc/dovecot-sieve /etc/dovecot/sieve
for SCRIPT in /etc/dovecot/sieve/*.sieve; do sievec "${SCRIPT}"; done
chown -R vmail:vmail /etc/dovecot/sieve

chown vmail:vmail /srv/vmail

exec dovecot -F
