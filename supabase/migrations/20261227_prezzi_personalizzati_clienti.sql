-- Gestionale Menja i Mut — prezzi/sconti personalizzati per cliente e prodotto
-- Idempotente: può essere rieseguito. Non cancella dati e non modifica ordini esistenti.
-- Eseguire in Supabase Dashboard > SQL Editor dopo schema.sql.
begin;

create table if not exists public.customer_product_prices (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  custom_unit_price numeric(10,2),
  discount_percent numeric(5,2),
  note text,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(customer_id, product_id),
  constraint customer_product_prices_custom_nonnegative
    check (custom_unit_price is null or custom_unit_price >= 0),
  constraint customer_product_prices_discount_range
    check (discount_percent is null or (discount_percent >= 0 and discount_percent <= 100)),
  constraint customer_product_prices_has_value
    check (custom_unit_price is not null or discount_percent is not null)
);

create index if not exists idx_customer_product_prices_customer
  on public.customer_product_prices(customer_id);
create index if not exists idx_customer_product_prices_product
  on public.customer_product_prices(product_id);

alter table public.customer_product_prices enable row level security;
drop policy if exists customer_product_prices_admin_all on public.customer_product_prices;
create policy customer_product_prices_admin_all on public.customer_product_prices
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists customer_product_prices_own_read on public.customer_product_prices;
create policy customer_product_prices_own_read on public.customer_product_prices
  for select using (customer_id = public.my_customer_id());
-- Nessuna policy INSERT/UPDATE/DELETE per il cliente: non può auto-assegnarsi uno sconto.

-- Snapshot sulla riga ordine: conserva listino/sconto applicati al momento dell'ordine.
alter table public.order_items add column if not exists list_unit_price numeric(10,2);
alter table public.order_items add column if not exists discount_percent_snapshot numeric(5,2);
alter table public.order_items add column if not exists custom_price_applied boolean not null default false;
alter table public.order_items add column if not exists price_note_snapshot text;

-- Prezzo effettivo calcolato dal database, mai dal valore inviato dal browser.
create or replace function public.customer_effective_unit_price(p_customer_id uuid, p_product_id uuid)
returns numeric
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  ctype text;
  list_price numeric;
  custom_price numeric;
  discount_pct numeric;
begin
  select c.type into ctype from public.customers c where c.id = p_customer_id;
  select case when ctype = 'azienda' then p.price_business else p.price_private end
    into list_price
  from public.products p where p.id = p_product_id;
  if ctype is null or list_price is null then
    raise exception 'Cliente o prodotto inesistente';
  end if;

  select cpp.custom_unit_price, cpp.discount_percent
    into custom_price, discount_pct
  from public.customer_product_prices cpp
  where cpp.customer_id = p_customer_id and cpp.product_id = p_product_id;

  return round(coalesce(custom_price, list_price * (1 - coalesce(discount_pct,0) / 100), list_price), 2);
end $$;

-- Sostituisce la validazione prezzo esistente.
-- INSERT: impone prezzo personalizzato o listino standard.
-- UPDATE della stessa riga/prodotto: conserva lo snapshot storico, senza retroattività.
create or replace function public.validate_order_item_price()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  customer_row public.customers;
  product_row public.products;
  price_row public.customer_product_prices;
  list_price numeric;
  total_qty int;
begin
  if tg_op = 'UPDATE' and new.order_id = old.order_id and new.product_id = old.product_id then
    new.product_name := old.product_name;
    new.unit_price := old.unit_price;
    new.vat_rate := old.vat_rate;
    new.list_unit_price := old.list_unit_price;
    new.discount_percent_snapshot := old.discount_percent_snapshot;
    new.custom_price_applied := old.custom_price_applied;
    new.price_note_snapshot := old.price_note_snapshot;
  else
    select c.* into customer_row
    from public.orders o join public.customers c on c.id = o.customer_id
    where o.id = new.order_id;
    select * into product_row from public.products where id = new.product_id;
    if customer_row.id is null then raise exception 'Cliente inesistente'; end if;
    if product_row.id is null then raise exception 'Prodotto inesistente'; end if;
    if product_row.active = false and not public.is_admin() then
      raise exception 'Prodotto non disponibile';
    end if;

    list_price := case when customer_row.type = 'azienda'
      then product_row.price_business else product_row.price_private end;

    select * into price_row
    from public.customer_product_prices
    where customer_id = customer_row.id and product_id = product_row.id;

    new.product_name := product_row.name;
    new.list_unit_price := round(list_price, 2);
    new.unit_price := round(coalesce(
      price_row.custom_unit_price,
      list_price * (1 - coalesce(price_row.discount_percent,0) / 100),
      list_price
    ), 2);
    new.discount_percent_snapshot := case
      when price_row.id is null then null
      when price_row.discount_percent is not null then price_row.discount_percent
      when list_price > 0 then round((1 - new.unit_price / list_price) * 100, 2)
      else 0 end;
    new.custom_price_applied := price_row.id is not null;
    new.price_note_snapshot := price_row.note;
    new.vat_rate := case when customer_row.type = 'azienda' then product_row.vat_rate else 0 end;
  end if;

  select c.type into customer_row.type
  from public.orders o join public.customers c on c.id = o.customer_id
  where o.id = new.order_id;
  if customer_row.type = 'azienda' then
    select coalesce(sum(quantity),0) + new.quantity into total_qty
    from public.order_items where order_id = new.order_id and id <> new.id;
    if total_qty < 50 and not exists(
      select 1 from public.order_items where order_id = new.order_id and id <> new.id
    ) then
      raise exception 'Ordine minimo aziende: 50 basi';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists trg_validate_order_item_price on public.order_items;
create trigger trg_validate_order_item_price
before insert or update on public.order_items
for each row execute function public.validate_order_item_price();

-- Approvazione atomica con eventuale prezzo personalizzato.
-- Se prezzo e sconto sono entrambi null, rimuove l'eventuale prezzo speciale del prodotto.
create or replace function public.approve_profile_with_price(
  p_profile_id uuid,
  p_product_id uuid default null,
  p_custom_unit_price numeric default null,
  p_discount_percent numeric default null,
  p_price_note text default null
)
returns public.profiles
language plpgsql
security definer
set search_path = public
as $$
declare
  profile_row public.profiles;
  customer_row public.customers;
  product_row public.products;
  customer_type text;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_custom_unit_price is not null and p_custom_unit_price < 0 then
    raise exception 'Prezzo personalizzato non valido';
  end if;
  if p_discount_percent is not null and (p_discount_percent < 0 or p_discount_percent > 100) then
    raise exception 'Sconto non valido: deve essere tra 0 e 100%%';
  end if;

  select * into profile_row from public.profiles where id = p_profile_id for update;
  if profile_row.id is null then raise exception 'Registrazione inesistente'; end if;
  customer_type := coalesce(profile_row.customer_type, 'privato');

  if p_product_id is not null then
    select * into product_row from public.products where id = p_product_id;
    if product_row.id is null then raise exception 'Prodotto inesistente'; end if;
  elsif p_custom_unit_price is not null or p_discount_percent is not null then
    raise exception 'Seleziona il prodotto per il prezzo personalizzato';
  end if;

  select * into customer_row
  from public.customers
  where lower(coalesce(email,'')) = lower(profile_row.email)
  order by created_at
  limit 1
  for update;

  if customer_row.id is null then
    insert into public.customers(name,type,email,phone,active)
    values(coalesce(nullif(profile_row.full_name,''),profile_row.email),customer_type,profile_row.email,coalesce(profile_row.phone,''),true)
    returning * into customer_row;
  else
    update public.customers
    set name = coalesce(nullif(profile_row.full_name,''),name),
        type = customer_type,
        phone = coalesce(nullif(profile_row.phone,''),phone),
        active = true
    where id = customer_row.id
    returning * into customer_row;
  end if;

  if p_product_id is not null then
    if p_custom_unit_price is null and p_discount_percent is null then
      delete from public.customer_product_prices
      where customer_id = customer_row.id and product_id = p_product_id;
    else
      insert into public.customer_product_prices(
        customer_id,product_id,custom_unit_price,discount_percent,note,created_by,updated_at
      ) values (
        customer_row.id,p_product_id,p_custom_unit_price,p_discount_percent,
        nullif(trim(coalesce(p_price_note,'')),''),auth.uid(),now()
      )
      on conflict(customer_id,product_id) do update set
        custom_unit_price = excluded.custom_unit_price,
        discount_percent = excluded.discount_percent,
        note = excluded.note,
        created_by = excluded.created_by,
        updated_at = now();
    end if;
  end if;

  update public.profiles
  set approved = true, customer_id = customer_row.id, role = 'cliente'
  where id = p_profile_id
  returning * into profile_row;

  if customer_type = 'privato' then
    insert into public.fidelity_accounts(customer_id)
    values(customer_row.id)
    on conflict(customer_id) do nothing;
  end if;

  insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
  values('cliente',customer_row.id,'Account approvato','Ora puoi ordinare e chattare con Menja i Mut.','dashboard');

  return profile_row;
end $$;

revoke all on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text) from public;
grant execute on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text) to authenticated;
revoke all on function public.customer_effective_unit_price(uuid,uuid) from public;
-- Nessun grant diretto: la funzione è usata internamente dai trigger.

commit;
