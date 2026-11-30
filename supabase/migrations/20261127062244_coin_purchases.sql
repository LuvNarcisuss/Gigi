create table gigi.coin_packs (
  product_id text primary key check (product_id ~ '^[a-z]{16}$'),
  coins integer not null check (coins > 0),
  usd numeric(6,2) not null check (usd > 0)
);
insert into gigi.coin_packs(product_id, coins, usd) values
  ('pkoxfkpwpdwmewto', 400, 0.99),
  ('marjiruftnyebzep', 800, 1.99),
  ('jvbdhwgpvkpslqeu', 2450, 4.99),
  ('mosozmifsfygwmsj', 5150, 9.99),
  ('tdrdhpxvysujqahm', 10800, 19.99),
  ('ngqiuzxzktxintcb', 16900, 29.99),
  ('nwxmhzftqwfvadcl', 29400, 49.99),
  ('eyzalagecinciupn', 42900, 69.99),
  ('wezgplojdsddmttc', 63700, 99.99);

create table gigi.coin_purchases (
  environment text not null check (environment in ('Production','Sandbox')),
  transaction_id text not null check (transaction_id ~ '^[0-9]{1,32}$'),
  member uuid not null references gigi.wallets(member) on delete cascade,
  product_id text not null references gigi.coin_packs,
  coins integer not null check (coins > 0),
  credited_at timestamptz not null default now(),
  primary key (environment, transaction_id)
);
create index coin_purchases_member on gigi.coin_purchases(member, credited_at desc);
alter table gigi.coin_packs enable row level security;
alter table gigi.coin_purchases enable row level security;
revoke all on gigi.coin_packs, gigi.coin_purchases from public, anon, authenticated;

-- Only the verifier calls this function. A null transaction is a read-only checkout preflight.
create function public.gigi_coin_order(member_id uuid, pack_id text, store_environment text, apple_transaction text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare pack_coins integer; previous gigi.coin_purchases%rowtype; acknowledged boolean;
begin
  select p.coins into strict pack_coins from gigi.coin_packs p where p.product_id = pack_id;
  perform 1 from gigi.dancers d join auth.users u on u.id = d.account_id
    join gigi.wallets w on w.member = d.id
    where d.id = member_id and not d.deleting and d.consent_at is not null
      and store_environment = coalesce(u.raw_app_meta_data->>'gigi_store_environment', 'Production')
      and store_environment in ('Production','Sandbox')
    for update of w;
  if not found then raise exception 'Wallet unavailable.'; end if;
  if exists (select 1 from gigi.coin_purchases p where p.member = member_id and p.environment <> store_environment)
    then raise exception 'Wallet environment mismatch.'; end if;
  if apple_transaction is not null then
    insert into gigi.coin_purchases(environment, transaction_id, member, product_id, coins)
      values(store_environment, apple_transaction, member_id, pack_id, pack_coins)
      on conflict(environment, transaction_id) do nothing;
    acknowledged := found;
    if acknowledged then
      update gigi.wallets set balance = balance + pack_coins where member = member_id;
    else
      select * into strict previous from gigi.coin_purchases
        where environment = store_environment and transaction_id = apple_transaction;
      if previous.member <> member_id or previous.product_id <> pack_id then raise exception 'Purchase conflict.'; end if;
      pack_coins := previous.coins;
    end if;
  end if;
  return jsonb_build_object('member', member_id, 'productID', pack_id, 'coins', pack_coins,
    'environment', store_environment, 'transactionID', apple_transaction, 'newCredit', acknowledged);
end $$;
revoke all on function public.gigi_coin_order(uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.gigi_coin_order(uuid,text,text,text) to service_role;

create function gigi.wallet_activity() returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'operation',operation,'coins',coins,'date',date)
    order by date desc, id), '[]'::jsonb)
  from (
    select * from (
      select 'purchase/' || p.environment || '/' || p.transaction_id as id, 'purchase' as operation,
        p.coins, p.credited_at as date from gigi.coin_purchases p where p.member = (select auth.uid())
      union all
      select l.operation || '/' || l.reference, l.operation, l.delta, l.created_at
        from gigi.ledger l where l.member = (select auth.uid())
    ) activity where (select gigi.member_active()) order by date desc, id limit 50
  ) recent
$$;
revoke all on function gigi.wallet_activity() from public, anon, authenticated;
grant execute on function gigi.wallet_activity() to authenticated;
create function public.gigi_wallet_activity() returns jsonb language sql stable security invoker set search_path = '' as $$
  select gigi.wallet_activity()
$$;
revoke all on function public.gigi_wallet_activity() from public, anon, authenticated;
grant execute on function public.gigi_wallet_activity() to authenticated;
