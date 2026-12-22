\set ON_ERROR_STOP on
insert into auth.users select ('00000000-0000-0000-0000-00000000000'||n)::uuid from generate_series(1,4) n;
insert into profiles select id, 'user '||right(id::text,1) from auth.users;
insert into stores(id,owner_id,name) values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','A'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000002','B');
insert into products values ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','cake',100,10,true);
insert into pickup_slots(id,store_id,starts_at,ends_at,capacity) values
 ('30000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001',now()+interval '1 day',now()+interval '25 hours',5),
 ('30000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001',now()+interval '2 days',now()+interval '49 hours',1);

create function public.expect(q text, err text) returns void language plpgsql as $$
begin execute q; raise exception 'no error from: %', q;
exception when others then if sqlerrm <> err then raise; end if; end $$;

set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000003';
select place_order('30000000-0000-0000-0000-000000000001','[{"product_id":"20000000-0000-0000-0000-000000000001","quantity":2}]') as oid \gset
select issue_pickup_token(:'oid') as tok \gset
select expect(format('select confirm_pickup(%L)', :'tok'), 'invalid_token');  -- buyer cannot confirm
set test.uid = '00000000-0000-0000-0000-000000000002';
select expect(format('select preview_pickup(%L)', :'tok'), 'invalid_token');  -- other store
select expect(format('select confirm_pickup(%L)', :'tok'), 'invalid_token');
set test.uid = '00000000-0000-0000-0000-000000000004';
do $$ begin assert (select count(*) from orders) = 0, 'RLS leak'; end $$;
set test.uid = '00000000-0000-0000-0000-000000000001';
select expect(format('select confirm_pickup(%L)', :'tok'), 'not_ready');
select advance_order(:'oid','prepare'); select advance_order(:'oid','ready');
select expect(format('select confirm_pickup(%L)', :'tok'), 'not_paid');
select advance_order(:'oid','paid');
select preview_pickup(:'tok') is not null;
select confirm_pickup(:'tok');
select expect(format('select confirm_pickup(%L)', :'tok'), 'already_used');
do $$ begin
  assert (select status from orders limit 1) = 'completed';
  assert (select stock from products limit 1) = 8;
end $$;
\echo FLOW TESTS PASSED
