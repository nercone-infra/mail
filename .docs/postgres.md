# PostgreSQL major upgrades

The official image keeps each major version's cluster in its own directory
(`PGDATA=/var/lib/postgresql/<major>/docker`, i.e. `data/postgres/<major>`). The image
refuses to start while the directory of another major version is in the mount ("there
appears to be PostgreSQL data in /var/lib/postgresql/18/docker"), so the old cluster is
moved out of `data/postgres` to `data/postgres-<old major>`; it is not changed and serves
as the rollback.

The database is small (domains, accounts, aliases), so it is moved by dump and restore
instead of `pg_upgrade` (which needs both versions' binaries in one container):

```bash
# 1. With the old version running: dump the data (the tables come from schema/mail.sql)
(umask 077 && docker compose exec -T -u postgres postgres pg_dump -d mail --data-only --disable-triggers > ~/mail-data.sql)

# 2. Move the old cluster out of the mount (data/ is owned by root)
docker compose stop postgres
docker run --rm -v "$PWD/data:/d" alpine mv /d/postgres/18 /d/postgres-18

# 3. Change the image of postgres and schema in docker-compose.yml, then
docker compose up -d postgres schema   # initdb.d creates the role and database, schema the tables

# 4. Restore and restart the users of the database
docker compose exec -T -u postgres postgres psql -v ON_ERROR_STOP=1 -d mail < ~/mail-data.sql
docker compose restart postfix dovecot
```

Between steps 2 and 4 the mail server has no database: postfix answers 451 (temporary)
and senders retry. Keep it short.

The dump is written outside `data/` (owned by root), where the user can write,
with `umask 077`, since it contains password hashes.

Rollback: stop postgres, move `data/postgres/<new major>` out and
`data/postgres-<old major>` back to `data/postgres/<old major>`, put the old image back and
`docker compose up -d postgres` (changes made after the dump are lost). Remove the old
cluster and the dump once the new version works.

18 → 19 was done this way on 2026-12-06.
