\set ON_ERROR_STOP on
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000003';
insert into favorite_products(product_id) values ('20000000-0000-0000-0000-000000000001');
set test.uid = '00000000-0000-0000-0000-000000000001';
update products set price = 80;
set test.uid = '00000000-0000-0000-0000-000000000003';
do $$ begin
  assert (select count(*) from notifications) = 1;
  assert (select count(*) from recommend()) = 1;
end $$;
set test.uid = '00000000-0000-0000-0000-000000000004';
do $$ begin assert (select count(*) from notifications) = 0, 'notification leak'; end $$;
