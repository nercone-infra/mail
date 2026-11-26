# The controller only listens on a unix socket in a volume shared with the
# Dovecot container (spam and ham training); there is no TCP port. rspamd
# trusts unix socket clients, so only the group vmail (gid 5000, the mail
# user of Dovecot) may connect. The web interface is disabled by serving an
# empty directory.
bind_socket = "/run/rspamd/controller.sock mode=0660 owner=_rspamd group=vmail";

static_dir = "/usr/share/rspamd/no-web-interface";

password        = "${RSPAMD_PASSWORD_HASH}";
enable_password = "${RSPAMD_PASSWORD_HASH}";
