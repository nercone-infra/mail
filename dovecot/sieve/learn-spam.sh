#!/bin/sh
# Trains rspamd through its controller socket (no TCP port, no web interface).
exec curl -fsS -o /dev/null --unix-socket /run/rspamd/controller.sock -H @/etc/dovecot/rspamd-password --data-binary @- http://localhost/learnspam
