# syntax=docker/dockerfile:1

# Debian trixie packages: Postfix 3.10, Dovecot 2.4, rspamd 3.12, OpenSSL 3.5.
# The mail server does not terminate TLS itself: the proxy does it for
# clients, and Conet (conet-agent) for the hop to this server.

FROM debian:trixie-slim AS postfix

ARG TRIXIE_PACKAGES_VERSION

RUN apt-get update && apt-get install -y --no-install-recommends postfix postfix-pgsql postfix-pcre gettext-base ca-certificates \
    && rm -rf /var/lib/apt/lists/*

COPY postfix/entrypoint.sh /usr/local/bin/entrypoint.sh

STOPSIGNAL SIGTERM

CMD ["/usr/local/bin/entrypoint.sh"]

FROM debian:trixie-slim AS dovecot

ARG TRIXIE_PACKAGES_VERSION

RUN apt-get update && apt-get install -y --no-install-recommends \
        dovecot-core dovecot-imapd dovecot-pop3d dovecot-lmtpd dovecot-sieve dovecot-pgsql \
        gettext-base curl ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd -g 5000 vmail && useradd -u 5000 -g vmail -s /usr/sbin/nologin -d /srv/vmail vmail \
    && mkdir -p /srv/vmail && chown vmail:vmail /srv/vmail

COPY dovecot/entrypoint.sh /usr/local/bin/entrypoint.sh

STOPSIGNAL SIGTERM

CMD ["/usr/local/bin/entrypoint.sh"]

FROM debian:trixie-slim AS rspamd

ARG TRIXIE_PACKAGES_VERSION

RUN apt-get update && apt-get install -y --no-install-recommends rspamd gettext-base ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /usr/share/rspamd/no-web-interface \
    && groupadd -g 5000 vmail

COPY rspamd/entrypoint.sh /usr/local/bin/entrypoint.sh

STOPSIGNAL SIGTERM

CMD ["/usr/local/bin/entrypoint.sh"]
