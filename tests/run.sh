#!/bin/bash
# Usage: PGHOST/PGUSER set to a disposable local PostgreSQL 16. Run from project root.
set -e
dropdb --if-exists mp_test; createdb mp_test
export PGDATABASE=mp_test
for f in tests/00_supabase_stub.sql supabase/migrations/001_core_pickup.sql tests/01_flow.sql supabase/migrations/002_profile_on_signup.sql supabase/migrations/003_reviews_favorites_chat.sql tests/02_social.sql supabase/migrations/004_notify_recommend.sql tests/03_notify.sql; do
  psql -q -v ON_ERROR_STOP=1 -f $f >/dev/null
done
echo "flow tests passed"
# Race: two buyers, one remaining place
book() { psql -qAt -c "set test.uid='00000000-0000-0000-0000-00000000000$1'" -c "begin" \
  -c "select place_order('30000000-0000-0000-0000-000000000002','[{\"product_id\":\"20000000-0000-0000-0000-000000000001\",\"quantity\":1}]')" \
  -c "select pg_sleep(1)" -c "commit" >/dev/null 2>&1 || true; }
book 3 & book 4 & wait
n=$(psql -qAt -c "select count(*) from pickup_reservations where slot_id='30000000-0000-0000-0000-000000000002'")
[ "$n" = 1 ] && echo "race test passed" || { echo "race test FAILED: $n"; exit 1; }
