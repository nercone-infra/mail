# PostgreSQL major upgrades

The official image keeps each major version's cluster in its own directory
(`PGDATA=/var/lib/postgresql/<major>/docker`, i.e. `data/postgres/<major>`). A new major
version therefore starts with an empty cluster next to the old one, which is never
touched and serves as the rollback.

The database is small (domains, accounts, aliases), so it is moved by dump and restore
instead of `pg_upgrade` (which needs both versions' binaries in one container):

```bash
# 1. With the old version running: dump the data (the tables come from schema/mail.sql)
docker compose exec -T -u postgres postgres pg_dump -d mail --data-only --disable-triggers > data/mail-data.sql
chmod 600 data/mail-data.sql

# 2. Change the image of postgres and schema in docker-compose.yml, then
docker compose up -d postgres schema   # initdb.d creates the role and database, schema the tables

# 3. Restore and restart the users of the database
docker compose exec -T -u postgres postgres psql -v ON_ERROR_STOP=1 -d mail < data/mail-data.sql
docker compose restart postfix dovecot
```

Rollback: put the old image back and `docker compose up -d postgres` (its directory is
unchanged; changes made after the dump are lost). Remove `data/postgres/<old major>` and
the dump once the new version works.

18 → 19 was done this way on 2026-12-06.
