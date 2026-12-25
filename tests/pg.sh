#!/bin/bash
# Boş bir Postgres açar ve şemayı yükler (yalnızca yerel test).
set -e
cd "$(dirname "$0")/.."
BIN=$(ls -d /usr/lib/postgresql/*/bin | tail -1); D=/tmp/semtdas-pg
[ -f $D/postmaster.pid ] && su postgres -c "$BIN/pg_ctl -D $D stop -m immediate" >/dev/null 2>&1 || true
rm -rf $D; mkdir -p $D; chown postgres $D
su postgres -c "$BIN/initdb -D $D -A trust -E UTF8 --locale=C.UTF-8 >/dev/null && $BIN/pg_ctl -D $D -o '-p 55432 -k /tmp -c listen_addresses=127.0.0.1' -l $D/log -w start >/dev/null"
export PGHOST=/tmp PGPORT=55432 PGUSER=postgres PGOPTIONS='-c client_min_messages=warning'
createdb semtdas
scripts/kurulum-dosyasi.sh
for f in tests/supabase-stub.sql supabase/kurulum.sql; do psql -q -v ON_ERROR_STOP=1 -d semtdas -f $f; done
echo "veritabanı hazır"
