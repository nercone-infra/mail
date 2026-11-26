#!/bin/sh
# Renders the Postfix configuration and runs Postfix in the foreground.
set -eu

GROUPS_STRICT="X25519MLKEM768 SecP384r1MLKEM1024 SecP256r1MLKEM768 MLKEM1024 MLKEM768 secp384r1 secp256r1"

cp /etc/postfix.d/main.cf       /etc/postfix/main.cf
cp /etc/postfix.d/master.cf     /etc/postfix/master.cf
cp /etc/postfix.d/header_checks /etc/postfix/header_checks
cp /etc/postfix.d/openssl.cnf   /etc/postfix/openssl.cnf

mkdir -p /etc/postfix/pgsql
for TEMPLATE in /etc/postfix.d/pgsql/*.cf; do
    RENDERED="/etc/postfix/pgsql/$(basename "${TEMPLATE}")"
    (umask 027 && envsubst '${MAIL_DB_PASSWORD}' < "${TEMPLATE}" > "${RENDERED}")
    chown root:postfix "${RENDERED}"
done

# TLS of outbound connections to other mail servers (see openssl.cnf).
case "${MAIL_OUTBOUND_TLS:-strict}" in
    strict)
        postconf -e "tls_config_name = postfix_strict" \
            "tls_eecdh_auto_curves = ${GROUPS_STRICT}" \
            "tls_high_cipherlist = ECDHE-ECDSA-AES256-GCM-SHA384"
        ;;
    compatible)
        postconf -e "tls_config_name = postfix_compatible" \
            "tls_eecdh_auto_curves = ${GROUPS_STRICT} X25519" \
            "tls_high_cipherlist = ECDHE+AESGCM:ECDHE+CHACHA20:DHE+AESGCM:DHE+CHACHA20:ECDHE+AES:DHE+AES"
        ;;
    *)
        echo "postfix: MAIL_OUTBOUND_TLS must be strict or compatible" >&2
        exit 1
        ;;
esac

# Deliver through mail-relay (conet/services: 127.0.0.1:10587 -> mail-relay:587).
if [ -n "${MAIL_RELAYHOST:-}" ]; then
    postconf -e "relayhost = ${MAIL_RELAYHOST}"
    echo "postfix: delivering through ${MAIL_RELAYHOST}" >&2
fi

postfix set-permissions > /dev/null 2>&1 || true
postfix check

exec postfix start-fg
