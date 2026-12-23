\set ON_ERROR_STOP on
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000003';
insert into store_reviews(order_id,store_id,rating) select id,store_id,5 from orders where status='completed';
do $$ begin
  insert into store_reviews(order_id,store_id,rating) select id,store_id,1 from orders where status='completed';
  raise exception 'duplicate allowed';
exception when unique_violation then null; end $$;
insert into conversations(store_id) values ('10000000-0000-0000-0000-000000000001');
insert into messages(conversation_id,body) select id,'hi' from conversations;
set test.uid = '00000000-0000-0000-0000-000000000004';
do $$ begin assert (select count(*) from messages) = 0, 'chat leak'; end $$;
select expect($q$insert into store_reviews(order_id,store_id,rating) values (gen_random_uuid(),'10000000-0000-0000-0000-000000000001',5)$q$,
  'new row violates row-level security policy for table "store_reviews"');
set test.uid = '00000000-0000-0000-0000-000000000001';
do $$ begin assert (select count(*) from messages) = 1; end $$;
