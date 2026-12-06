# DKIM key rotation

The `dkim` service (`dkim/dkim.py`) owns the DKIM keys in `data/rspamd/dkim` and
`selectors.map`. rspamd signs with the selector of each domain in the map; it reloads
the map when it is replaced (rename), and the key path contains the selector, so no
restart is needed.

## Cycle (per domain of `DKIM_DOMAINS`)

1. No signing key, or the signing key is `DKIM_ROTATE_INTERVAL` (90 days) old: a new key
   `DOMAIN.YYYYMMDD.key` is generated and `YYYYMMDD._domainkey.DOMAIN` TXT is created.
2. The new key is `DKIM_PUBLISH_DELAY` (1 day) old and its record is published: it
   becomes the signing key in `selectors.map`.
3. `DKIM_RETIRE_DELAY` (7 days) after the switch: the older keys and their records are
   removed. The switch time is the later of creation + `DKIM_PUBLISH_DELAY` and the last
   change of `selectors.map` (a change for another domain only delays the removal).

The age of a key is the modification time of its file. The state is only the files and
DNS; restarting the service at any point continues the cycle. The record of the signing
key is checked every hour and corrected if it differs.

## Why

- **Sign only with a published key.** The map is switched only after the record was
  created and the key is a day old. If creating the record failed for most of that day,
  signing can start soon after the record appears; that is harmless because nobody
  queries a selector before mail is signed with it.
- **Keep the old record for a week** after the switch: messages signed with the old key
  can still be queued or verified late (forwarding, retries).
- **90 days**: M3AAWG recommends rotating at least every six months; quarterly keeps the
  exposure of a leaked key short without many DNS changes.
- **2048-bit RSA** (`DKIM_KEY_BITS`): the size every verifier supports (RFC 8301 requires
  verifiers to accept 1024 to 4096) that fits in a TXT record without problems.
- **The service is based on the rspamd image** so the key files get the same `_rspamd`
  owner (uid 100) as rspamd uses.
- Considered: `dkim.sh` generating keys by hand (the previous design). Rejected because the
  DNS update and the removal of old keys were manual.

## Cloudflare

The token (`CLOUDFLARE_API_TOKEN`) needs Zone:Read and Zone:DNS:Edit for the zones of
`DKIM_DOMAINS`. TXT content is sent as quoted strings of at most 255 octets.

`dkim/cloudflare.py` is a copy of the proxy's `ech/cloudflare.py`; keep them identical.
