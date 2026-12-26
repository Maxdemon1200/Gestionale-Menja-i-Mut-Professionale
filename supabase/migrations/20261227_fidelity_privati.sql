-- Gestionale Menja i Mut — Fidelity esclusivamente per clienti privati
-- Idempotente: può essere rieseguito. Non cancella dati.
-- Eseguire in Supabase Dashboard > SQL Editor dopo schema.sql.
begin;

create table if not exists public.fidelity_settings (
  id int primary key check (id = 1),
  enabled boolean not null default true,
  points_per_base numeric(10,2) not null default 1 check (points_per_base >= 0),
  points_per_euro numeric(10,2) not null default 0 check (points_per_euro >= 0),
  reward_threshold int not null default 20 check (reward_threshold > 0),
  reward_description text not null default '1 base pizza precotta gratis',
  points_expiry_days int check (points_expiry_days is null or points_expiry_days > 0),
  accrual_event text not null default 'ritirato' check (accrual_event = 'ritirato'),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id)
);

insert into public.fidelity_settings(id, enabled, points_per_base, points_per_euro, reward_threshold, reward_description, points_expiry_days)
values (1, true, 1, 0, 20, '1 base pizza precotta gratis', 365)
on conflict (id) do nothing;

create table if not exists public.fidelity_accounts (
  customer_id uuid primary key references public.customers(id) on delete cascade,
  points_balance int not null default 0 check (points_balance >= 0),
  lifetime_earned int not null default 0 check (lifetime_earned >= 0),
  lifetime_redeemed int not null default 0 check (lifetime_redeemed >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.fidelity_transactions (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id) on delete cascade,
  order_id uuid references public.orders(id) on delete set null,
  type text not null check (type in ('earn','manual_add','manual_subtract','redeem','expire')),
  points int not null check (points <> 0),
  balance_after int not null check (balance_after >= 0),
  reason text,
  reward_description text,
  expires_at timestamptz,
  idempotency_key text unique,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.fidelity_point_lots (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id) on delete cascade,
  source_transaction_id uuid not null unique references public.fidelity_transactions(id) on delete cascade,
  order_id uuid references public.orders(id) on delete set null,
  points_initial int not null check (points_initial > 0),
  points_remaining int not null check (points_remaining >= 0 and points_remaining <= points_initial),
  expires_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists idx_fidelity_transactions_customer_created
  on public.fidelity_transactions(customer_id, created_at desc);
create index if not exists idx_fidelity_transactions_order
  on public.fidelity_transactions(order_id) where order_id is not null;
create index if not exists idx_fidelity_lots_customer_expiry
  on public.fidelity_point_lots(customer_id, expires_at, created_at)
  where points_remaining > 0;

-- Account iniziali solo per privati già presenti. Le aziende non ricevono account.
insert into public.fidelity_accounts(customer_id)
select id from public.customers where type = 'privato'
on conflict (customer_id) do nothing;

create or replace function public.is_private_customer()
returns boolean language sql stable security definer set search_path = public as $$
  select exists(
    select 1
    from public.profiles p
    join public.customers c on c.id = p.customer_id
    where p.id = auth.uid()
      and p.role = 'cliente'
      and p.approved = true
      and p.customer_type = 'privato'
      and c.type = 'privato'
      and c.active = true
  )
$$;

create or replace function public.fidelity_ensure_account(p_customer_id uuid)
returns public.fidelity_accounts
language plpgsql security definer set search_path = public as $$
declare result public.fidelity_accounts; ctype text;
begin
  select type into ctype from public.customers where id = p_customer_id;
  if ctype is distinct from 'privato' then
    raise exception 'Fidelity disponibile solo per clienti privati';
  end if;
  insert into public.fidelity_accounts(customer_id) values(p_customer_id)
  on conflict(customer_id) do nothing;
  select * into result from public.fidelity_accounts where customer_id = p_customer_id for update;
  return result;
end $$;

-- Consuma punti FIFO (prima quelli in scadenza) e restituisce il nuovo saldo.
create or replace function public.fidelity_consume_points(p_customer_id uuid, p_points int)
returns int
language plpgsql security definer set search_path = public as $$
declare account public.fidelity_accounts; remaining int := p_points; lot record; take_points int;
begin
  if p_points <= 0 then raise exception 'Quantità punti non valida'; end if;
  account := public.fidelity_ensure_account(p_customer_id);
  if account.points_balance < p_points then raise exception 'Punti insufficienti'; end if;

  for lot in
    select * from public.fidelity_point_lots
    where customer_id = p_customer_id and points_remaining > 0
    order by expires_at nulls last, created_at, id
    for update
  loop
    exit when remaining = 0;
    take_points := least(remaining, lot.points_remaining);
    update public.fidelity_point_lots
       set points_remaining = points_remaining - take_points
     where id = lot.id;
    remaining := remaining - take_points;
  end loop;

  if remaining <> 0 then
    raise exception 'Saldo punti incoerente: contattare amministratore';
  end if;

  update public.fidelity_accounts
     set points_balance = points_balance - p_points, updated_at = now()
   where customer_id = p_customer_id
   returning * into account;
  return account.points_balance;
end $$;

create or replace function public.fidelity_add_points(
  p_customer_id uuid,
  p_points int,
  p_type text,
  p_reason text,
  p_order_id uuid default null,
  p_idempotency_key text default null,
  p_created_by uuid default null
)
returns public.fidelity_transactions
language plpgsql security definer set search_path = public as $$
declare
  settings public.fidelity_settings;
  account public.fidelity_accounts;
  tx public.fidelity_transactions;
  expiry timestamptz;
begin
  if p_points <= 0 then raise exception 'Quantità punti non valida'; end if;
  if p_type not in ('earn','manual_add') then raise exception 'Tipo movimento non valido'; end if;
  select * into settings from public.fidelity_settings where id = 1;
  account := public.fidelity_ensure_account(p_customer_id);
  expiry := case when settings.points_expiry_days is null then null
                 else now() + make_interval(days => settings.points_expiry_days) end;

  insert into public.fidelity_transactions(
    customer_id, order_id, type, points, balance_after, reason, expires_at, idempotency_key, created_by
  ) values (
    p_customer_id, p_order_id, p_type, p_points, account.points_balance + p_points,
    nullif(trim(coalesce(p_reason,'')), ''), expiry, p_idempotency_key, p_created_by
  )
  on conflict (idempotency_key) do nothing
  returning * into tx;

  if tx.id is null then
    select * into tx from public.fidelity_transactions where idempotency_key = p_idempotency_key;
    return tx;
  end if;

  insert into public.fidelity_point_lots(
    customer_id, source_transaction_id, order_id, points_initial, points_remaining, expires_at
  ) values (p_customer_id, tx.id, p_order_id, p_points, p_points, expiry);

  update public.fidelity_accounts
     set points_balance = points_balance + p_points,
         lifetime_earned = lifetime_earned + p_points,
         updated_at = now()
   where customer_id = p_customer_id;

  return tx;
end $$;

create or replace function public.expire_fidelity_points_internal(p_customer_id uuid default null)
returns int
language plpgsql security definer set search_path = public as $$
declare lot record; account public.fidelity_accounts; expired_total int := 0; new_balance int;
begin

  for lot in
    select l.*
    from public.fidelity_point_lots l
    join public.customers c on c.id = l.customer_id and c.type = 'privato'
    where l.points_remaining > 0
      and l.expires_at is not null
      and l.expires_at <= now()
      and (p_customer_id is null or l.customer_id = p_customer_id)
    order by l.customer_id, l.expires_at, l.created_at
    for update of l
  loop
    account := public.fidelity_ensure_account(lot.customer_id);
    if account.points_balance < lot.points_remaining then
      raise exception 'Saldo punti incoerente durante scadenza';
    end if;
    update public.fidelity_point_lots set points_remaining = 0 where id = lot.id;
    update public.fidelity_accounts
       set points_balance = points_balance - lot.points_remaining, updated_at = now()
     where customer_id = lot.customer_id
     returning points_balance into new_balance;
    insert into public.fidelity_transactions(
      customer_id, order_id, type, points, balance_after, reason, idempotency_key
    ) values (
      lot.customer_id, lot.order_id, 'expire', -lot.points_remaining, new_balance,
      'Punti scaduti', 'expire:' || lot.id::text
    ) on conflict (idempotency_key) do nothing;
    expired_total := expired_total + lot.points_remaining;
  end loop;
  return expired_total;
end $$;

create or replace function public.expire_fidelity_points(p_customer_id uuid default null)
returns int
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    if p_customer_id is null or p_customer_id <> public.my_customer_id() or not public.is_private_customer() then
      raise exception 'Operazione non consentita';
    end if;
  end if;
  return public.expire_fidelity_points_internal(p_customer_id);
end $$;

create or replace function public.award_fidelity_for_order(p_order_id uuid)
returns public.fidelity_transactions
language plpgsql security definer set search_path = public as $$
declare
  ord public.orders;
  ctype text;
  settings public.fidelity_settings;
  bases int;
  earned int;
  tx public.fidelity_transactions;
begin
  select * into ord from public.orders where id = p_order_id for update;
  if ord.id is null then return null; end if;
  select type into ctype from public.customers where id = ord.customer_id;
  if ctype is distinct from 'privato' or ord.status <> 'ritirato' then return null; end if;

  select * into settings from public.fidelity_settings where id = 1;
  if settings.id is null or not settings.enabled then return null; end if;

  select * into tx from public.fidelity_transactions
   where idempotency_key = 'order:' || ord.id::text || ':earn';
  if tx.id is not null then return tx; end if;
  perform public.expire_fidelity_points_internal(ord.customer_id);
  select coalesce(sum(quantity),0) into bases from public.order_items where order_id = ord.id;
  earned := floor(bases * settings.points_per_base + coalesce(ord.total,0) * settings.points_per_euro)::int;
  if earned <= 0 then return null; end if;

  tx := public.fidelity_add_points(
    ord.customer_id,
    earned,
    'earn',
    'Punti ordine ritirato: ' || bases || ' basi',
    ord.id,
    'order:' || ord.id::text || ':earn',
    ord.created_by
  );

  if tx.id is not null then
    insert into public.notifications(recipient_role, recipient_customer_id, title, body, link_section)
    values ('cliente', ord.customer_id, 'Punti Fidelity accreditati',
            'Hai guadagnato ' || earned || ' punti con il tuo ordine ritirato.', 'fidelity');
  end if;
  return tx;
end $$;

create or replace function public.trg_award_fidelity_on_pickup()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'ritirato' and (tg_op = 'INSERT' or old.status is distinct from new.status) then
    perform public.award_fidelity_for_order(new.id);
  end if;
  return new;
end $$;

drop trigger if exists trg_fidelity_order_pickup on public.orders;
create trigger trg_fidelity_order_pickup
after insert or update of status on public.orders
for each row execute function public.trg_award_fidelity_on_pickup();

-- Copre anche ordini creati già come ritirati prima dell'inserimento delle righe.
create or replace function public.trg_award_fidelity_on_order_item()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public.award_fidelity_for_order(coalesce(new.order_id, old.order_id));
  return coalesce(new, old);
end $$;
drop trigger if exists trg_fidelity_order_item_pickup on public.order_items;
create trigger trg_fidelity_order_item_pickup
after insert or update or delete on public.order_items
for each row execute function public.trg_award_fidelity_on_order_item();

create or replace function public.admin_adjust_fidelity_points(
  p_customer_id uuid,
  p_points int,
  p_reason text
)
returns public.fidelity_transactions
language plpgsql security definer set search_path = public as $$
declare tx public.fidelity_transactions; new_balance int;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_points = 0 or abs(p_points) > 100000 then raise exception 'Quantità punti non valida'; end if;
  if nullif(trim(coalesce(p_reason,'')),'') is null then raise exception 'Motivazione obbligatoria'; end if;
  perform public.expire_fidelity_points_internal(p_customer_id);

  if p_points > 0 then
    return public.fidelity_add_points(
      p_customer_id, p_points, 'manual_add', trim(p_reason), null,
      'manual:' || gen_random_uuid()::text, auth.uid()
    );
  end if;

  new_balance := public.fidelity_consume_points(p_customer_id, abs(p_points));
  insert into public.fidelity_transactions(
    customer_id, type, points, balance_after, reason, idempotency_key, created_by
  ) values (
    p_customer_id, 'manual_subtract', p_points, new_balance, trim(p_reason),
    'manual:' || gen_random_uuid()::text, auth.uid()
  ) returning * into tx;
  return tx;
end $$;

create or replace function public.admin_redeem_fidelity_reward(
  p_customer_id uuid,
  p_reason text default null
)
returns public.fidelity_transactions
language plpgsql security definer set search_path = public as $$
declare settings public.fidelity_settings; tx public.fidelity_transactions; new_balance int;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into settings from public.fidelity_settings where id = 1;
  if settings.id is null or not settings.enabled then raise exception 'Fidelity non attiva'; end if;
  perform public.expire_fidelity_points_internal(p_customer_id);
  new_balance := public.fidelity_consume_points(p_customer_id, settings.reward_threshold);
  insert into public.fidelity_transactions(
    customer_id, type, points, balance_after, reason, reward_description, idempotency_key, created_by
  ) values (
    p_customer_id, 'redeem', -settings.reward_threshold, new_balance,
    coalesce(nullif(trim(coalesce(p_reason,'')),''), 'Premio riscattato'),
    settings.reward_description, 'redeem:' || gen_random_uuid()::text, auth.uid()
  ) returning * into tx;
  update public.fidelity_accounts
     set lifetime_redeemed = lifetime_redeemed + settings.reward_threshold, updated_at = now()
   where customer_id = p_customer_id;
  insert into public.notifications(recipient_role, recipient_customer_id, title, body, link_section)
  values ('cliente', p_customer_id, 'Premio Fidelity riscattato',
          'Hai riscattato: ' || settings.reward_description || '.', 'fidelity');
  return tx;
end $$;

alter table public.fidelity_settings enable row level security;
alter table public.fidelity_accounts enable row level security;
alter table public.fidelity_transactions enable row level security;
alter table public.fidelity_point_lots enable row level security;

drop policy if exists fidelity_settings_admin_all on public.fidelity_settings;
create policy fidelity_settings_admin_all on public.fidelity_settings
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists fidelity_settings_private_read on public.fidelity_settings;
create policy fidelity_settings_private_read on public.fidelity_settings
  for select using (public.is_private_customer());

drop policy if exists fidelity_accounts_admin_all on public.fidelity_accounts;
create policy fidelity_accounts_admin_all on public.fidelity_accounts
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists fidelity_accounts_private_own_read on public.fidelity_accounts;
create policy fidelity_accounts_private_own_read on public.fidelity_accounts
  for select using (customer_id = public.my_customer_id() and public.is_private_customer());

drop policy if exists fidelity_transactions_admin_all on public.fidelity_transactions;
create policy fidelity_transactions_admin_all on public.fidelity_transactions
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists fidelity_transactions_private_own_read on public.fidelity_transactions;
create policy fidelity_transactions_private_own_read on public.fidelity_transactions
  for select using (customer_id = public.my_customer_id() and public.is_private_customer());

drop policy if exists fidelity_lots_admin_all on public.fidelity_point_lots;
create policy fidelity_lots_admin_all on public.fidelity_point_lots
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists fidelity_lots_private_own_read on public.fidelity_point_lots;
create policy fidelity_lots_private_own_read on public.fidelity_point_lots
  for select using (customer_id = public.my_customer_id() and public.is_private_customer());

revoke all on function public.fidelity_ensure_account(uuid) from public;
revoke all on function public.fidelity_consume_points(uuid,int) from public;
revoke all on function public.fidelity_add_points(uuid,int,text,text,uuid,text,uuid) from public;
revoke all on function public.award_fidelity_for_order(uuid) from public;
revoke all on function public.expire_fidelity_points_internal(uuid) from public;
revoke all on function public.expire_fidelity_points(uuid) from public;
revoke all on function public.admin_adjust_fidelity_points(uuid,int,text) from public;
revoke all on function public.admin_redeem_fidelity_reward(uuid,text) from public;

grant execute on function public.expire_fidelity_points(uuid) to authenticated;
grant execute on function public.admin_adjust_fidelity_points(uuid,int,text) to authenticated;
grant execute on function public.admin_redeem_fidelity_reward(uuid,text) to authenticated;

do $$ begin
  begin alter publication supabase_realtime add table public.fidelity_transactions; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.fidelity_accounts; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.fidelity_settings; exception when duplicate_object then null; end;
end $$;

commit;
