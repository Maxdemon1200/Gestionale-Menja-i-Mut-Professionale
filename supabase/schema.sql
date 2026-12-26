-- Gestionale Menja i Mut — schema Supabase gratuito
-- Eseguire in Supabase Dashboard > SQL Editor.
-- Sicurezza: RLS attiva su tutte le tabelle. Il cliente vede solo customer_id = proprio.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  full_name text,
  role text not null default 'cliente' check (role in ('admin','cliente')),
  customer_type text check (customer_type in ('azienda','privato')),
  approved boolean not null default false,
  customer_id uuid,
  created_at timestamptz not null default now()
);
create table if not exists public.customers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  type text not null check (type in ('azienda','privato')),
  contact_name text, phone text, email text,
  address text, delivery_address text,
  vat_number text, fiscal_code text, sdi_code text, pec text,
  payment_terms text, delivery_days text, notes text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.profiles drop constraint if exists profiles_customer_id_fkey;
alter table public.profiles add constraint profiles_customer_id_fkey
  foreign key (customer_id) references public.customers(id) on delete set null;

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  sku text unique, name text not null, format text, weight_g numeric,
  price_business numeric not null default 3.00,
  price_private numeric not null default 3.50,
  vat_rate numeric not null default 10,
  shelf_life_days int not null default 40,
  allergens text, active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id),
  status text not null default 'nuovo' check (status in ('nuovo','confermato','in_produzione','pronto','consegnato','ritirato','annullato')),
  fulfillment text not null check (fulfillment in ('consegna','ritiro')),
  requested_date date, time_slot text, address text, notes text,
  subtotal numeric not null default 0, vat_total numeric not null default 0, total numeric not null default 0,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id),
  product_name text not null, quantity int not null check (quantity > 0),
  unit_price numeric not null, vat_rate numeric not null default 10,
  line_total numeric generated always as (quantity * unit_price) stored
);
create table if not exists public.productions (
  id uuid primary key default gen_random_uuid(),
  product_id uuid references public.products(id),
  planned_quantity int not null, produced_quantity int not null default 0, waste_quantity int not null default 0,
  production_date date not null default current_date,
  responsible text, status text not null default 'pianificata' check (status in ('pianificata','in_corso','completata','annullata')),
  notes text, created_at timestamptz not null default now()
);
create table if not exists public.lots (
  id uuid primary key default gen_random_uuid(),
  code text unique not null,
  product_id uuid references public.products(id),
  production_id uuid references public.productions(id),
  production_date date not null default current_date,
  expiry_date date not null,
  quantity_initial int not null default 0,
  quantity_available int not null default 0,
  status text not null default 'da_produrre' check (status in ('da_produrre','in_magazzino','esaurito','bloccato','scaduto')),
  created_at timestamptz not null default now()
);
create table if not exists public.lot_allocations (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  lot_id uuid not null references public.lots(id),
  quantity int not null check (quantity > 0),
  delivered boolean not null default false,
  created_at timestamptz not null default now(),
  unique(order_id, lot_id)
);
create table if not exists public.ingredients (
  id uuid primary key default gen_random_uuid(),
  name text not null, supplier text, unit text not null default 'kg',
  unit_cost numeric not null default 0, min_stock numeric not null default 0,
  active boolean not null default true, created_at timestamptz not null default now()
);
create table if not exists public.ingredient_lots (
  id uuid primary key default gen_random_uuid(),
  ingredient_id uuid not null references public.ingredients(id),
  supplier_lot_code text not null, expiry_date date,
  quantity_initial numeric not null, quantity_available numeric not null,
  received_date date not null default current_date, notes text,
  created_at timestamptz not null default now()
);
create table if not exists public.production_ingredient_usages (
  id uuid primary key default gen_random_uuid(),
  production_id uuid not null references public.productions(id) on delete cascade,
  ingredient_lot_id uuid not null references public.ingredient_lots(id),
  quantity_used numeric not null check (quantity_used > 0),
  created_at timestamptz not null default now()
);
create table if not exists public.stock_movements (
  id uuid primary key default gen_random_uuid(),
  item_type text not null, item_id uuid, description text not null,
  quantity numeric not null, movement_date timestamptz not null default now(), notes text
);
create table if not exists public.deliveries (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  customer_id uuid not null references public.customers(id),
  scheduled_date date, time_slot text, address text, driver text,
  status text not null default 'da_preparare' check (status in ('da_preparare','in_consegna','consegnata','ritirata','fallita')),
  ddt_number text, notes text, completed_at timestamptz,
  created_at timestamptz not null default now()
);
create table if not exists public.invoices (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id),
  order_id uuid references public.orders(id),
  number text, issue_date date not null default current_date, due_date date,
  amount numeric not null, paid_amount numeric not null default 0,
  status text not null default 'da_pagare' check (status in ('da_pagare','parzialmente_pagata','pagata','scaduta','annullata')),
  notes text, created_at timestamptz not null default now()
);
create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid references public.invoices(id),
  customer_id uuid not null references public.customers(id),
  amount numeric not null, method text, paid_at date not null default current_date, notes text,
  created_at timestamptz not null default now()
);
create table if not exists public.haccp_items (
  id uuid primary key default gen_random_uuid(),
  equipment text not null, check_type text not null default 'pulizia',
  frequency text not null default 'giornaliera', responsible text, expected_value text,
  active boolean not null default true, sort_order int not null default 0
);
create table if not exists public.haccp_days (
  id uuid primary key default gen_random_uuid(),
  day date unique not null, closed boolean not null default false,
  closed_at timestamptz, notes text
);
create table if not exists public.haccp_checks (
  id uuid primary key default gen_random_uuid(),
  day_id uuid not null references public.haccp_days(id) on delete cascade,
  item_id uuid not null references public.haccp_items(id),
  done boolean, value text, checked_at timestamptz, notes text, corrective_action text,
  unique(day_id, item_id)
);
create table if not exists public.chat_messages (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id),
  sender_profile_id uuid references public.profiles(id),
  sender_role text not null check (sender_role in ('admin','cliente')),
  body text not null check (char_length(trim(body)) > 0),
  order_id uuid references public.orders(id), lot_id uuid references public.lots(id),
  read_at timestamptz, created_at timestamptz not null default now()
);
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_role text check (recipient_role in ('admin','cliente')),
  recipient_customer_id uuid references public.customers(id),
  title text not null, body text, link_section text,
  read_at timestamptz, created_at timestamptz not null default now()
);
create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  endpoint text unique not null, subscription jsonb not null,
  created_at timestamptz not null default now()
);

-- Profilo automatico alla registrazione: sempre cliente non approvato.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles(id,email,full_name,role,customer_type,approved)
  values(new.id,new.email,coalesce(new.raw_user_meta_data->>'full_name',''),'cliente',
         nullif(new.raw_user_meta_data->>'customer_type',''),false)
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.profiles where id=auth.uid() and role='admin' and approved=true)
$$;
create or replace function public.my_customer_id()
returns uuid language sql stable security definer set search_path = public as $$
  select customer_id from public.profiles where id=auth.uid() and approved=true
$$;
create or replace function public.is_approved()
returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.profiles where id=auth.uid() and approved=true)
$$;

-- Creazione automatica lotto alla produzione.
create or replace function public.create_lot_for_production()
returns trigger language plpgsql security definer set search_path = public as $$
declare shelf int := 40; seq int;
begin
  select coalesce(shelf_life_days,40) into shelf from public.products where id=new.product_id;
  select count(*)+1 into seq from public.lots where production_date=new.production_date;
  insert into public.lots(code,product_id,production_id,production_date,expiry_date,quantity_initial,quantity_available,status)
  values('L-'||to_char(new.production_date,'YYYYMMDD')||'-'||lpad(seq::text,3,'0'),
         new.product_id,new.id,new.production_date,new.production_date+shelf,
         new.planned_quantity,0,'da_produrre');
  return new;
end $$;
drop trigger if exists trg_production_lot on public.productions;
create trigger trg_production_lot after insert on public.productions
for each row execute function public.create_lot_for_production();

-- Al completamento produzione carica il lotto una sola volta in base a produced_quantity.
create or replace function public.complete_production_lot()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status='completata' and old.status is distinct from 'completata' then
    update public.lots set quantity_initial=new.produced_quantity,
      quantity_available=new.produced_quantity,status='in_magazzino'
    where production_id=new.id;
  end if;
  return new;
end $$;
drop trigger if exists trg_complete_production on public.productions;
create trigger trg_complete_production after update on public.productions
for each row execute function public.complete_production_lot();

-- I clienti possono marcare letto, ma non modificare contenuto chat/notifiche.
create or replace function public.guard_chat_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() and (new.body is distinct from old.body or new.customer_id is distinct from old.customer_id or new.sender_role is distinct from old.sender_role) then
    raise exception 'Modifica messaggio non consentita';
  end if;
  return new;
end $$;
drop trigger if exists trg_guard_chat_update on public.chat_messages;
create trigger trg_guard_chat_update before update on public.chat_messages
for each row execute function public.guard_chat_client_update();

create or replace function public.guard_notification_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() and (new.title is distinct from old.title or new.body is distinct from old.body or new.recipient_customer_id is distinct from old.recipient_customer_id) then
    raise exception 'Modifica notifica non consentita';
  end if;
  return new;
end $$;
drop trigger if exists trg_guard_notification_update on public.notifications;
create trigger trg_guard_notification_update before update on public.notifications
for each row execute function public.guard_notification_client_update();

-- RLS
alter table public.profiles enable row level security;
alter table public.customers enable row level security;
alter table public.products enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.productions enable row level security;
alter table public.lots enable row level security;
alter table public.lot_allocations enable row level security;
alter table public.ingredients enable row level security;
alter table public.ingredient_lots enable row level security;
alter table public.production_ingredient_usages enable row level security;
alter table public.stock_movements enable row level security;
alter table public.deliveries enable row level security;
alter table public.invoices enable row level security;
alter table public.payments enable row level security;
alter table public.haccp_items enable row level security;
alter table public.haccp_days enable row level security;
alter table public.haccp_checks enable row level security;
alter table public.chat_messages enable row level security;
alter table public.notifications enable row level security;
alter table public.push_subscriptions enable row level security;

-- Helper per ricreare policy in modo idempotente
do $$ declare p record; begin
  for p in select schemaname,tablename,policyname from pg_policies where schemaname='public' loop
    execute format('drop policy if exists %I on %I.%I',p.policyname,p.schemaname,p.tablename);
  end loop;
end $$;

create policy profiles_self_read on public.profiles for select using (id=auth.uid() or public.is_admin());
create policy profiles_admin_all on public.profiles for all using (public.is_admin()) with check (public.is_admin());

create policy customers_admin_all on public.customers for all using (public.is_admin()) with check (public.is_admin());
create policy customers_own_read on public.customers for select using (id=public.my_customer_id());

create policy products_approved_read on public.products for select using (public.is_approved());
create policy products_admin_all on public.products for all using (public.is_admin()) with check (public.is_admin());

create policy orders_admin_all on public.orders for all using (public.is_admin()) with check (public.is_admin());
create policy orders_own_read on public.orders for select using (customer_id=public.my_customer_id());
create policy orders_own_insert on public.orders for insert with check (customer_id=public.my_customer_id() and created_by=auth.uid());

create policy order_items_admin_all on public.order_items for all using (public.is_admin()) with check (public.is_admin());
create policy order_items_own_read on public.order_items for select using (exists(select 1 from public.orders o where o.id=order_id and o.customer_id=public.my_customer_id()));
create policy order_items_own_insert on public.order_items for insert with check (exists(select 1 from public.orders o where o.id=order_id and o.customer_id=public.my_customer_id() and o.created_by=auth.uid()));

-- Tabelle solo admin
create policy productions_admin on public.productions for all using (public.is_admin()) with check (public.is_admin());
create policy lots_admin on public.lots for all using (public.is_admin()) with check (public.is_admin());
create policy lots_client_allocated_read on public.lots for select using (exists(
  select 1 from public.lot_allocations a join public.orders o on o.id=a.order_id
  where a.lot_id=lots.id and o.customer_id=public.my_customer_id()));
create policy allocations_admin on public.lot_allocations for all using (public.is_admin()) with check (public.is_admin());
create policy allocations_own_read on public.lot_allocations for select using (exists(select 1 from public.orders o where o.id=order_id and o.customer_id=public.my_customer_id()));
create policy ingredients_admin on public.ingredients for all using (public.is_admin()) with check (public.is_admin());
create policy ingredient_lots_admin on public.ingredient_lots for all using (public.is_admin()) with check (public.is_admin());
create policy usages_admin on public.production_ingredient_usages for all using (public.is_admin()) with check (public.is_admin());
create policy stock_admin on public.stock_movements for all using (public.is_admin()) with check (public.is_admin());
create policy haccp_items_admin on public.haccp_items for all using (public.is_admin()) with check (public.is_admin());
create policy haccp_days_admin on public.haccp_days for all using (public.is_admin()) with check (public.is_admin());
create policy haccp_checks_admin on public.haccp_checks for all using (public.is_admin()) with check (public.is_admin());

create policy deliveries_admin on public.deliveries for all using (public.is_admin()) with check (public.is_admin());
create policy deliveries_own_read on public.deliveries for select using (customer_id=public.my_customer_id());
create policy invoices_admin on public.invoices for all using (public.is_admin()) with check (public.is_admin());
create policy invoices_own_read on public.invoices for select using (customer_id=public.my_customer_id());
create policy payments_admin on public.payments for all using (public.is_admin()) with check (public.is_admin());
create policy payments_own_read on public.payments for select using (customer_id=public.my_customer_id());

create policy chat_admin_all on public.chat_messages for all using (public.is_admin()) with check (public.is_admin());
create policy chat_own_read on public.chat_messages for select using (customer_id=public.my_customer_id());
create policy chat_own_insert on public.chat_messages for insert with check (
  customer_id=public.my_customer_id() and sender_role='cliente' and sender_profile_id=auth.uid());
create policy chat_own_mark_read on public.chat_messages for update
  using (customer_id=public.my_customer_id() and sender_role='admin')
  with check (customer_id=public.my_customer_id() and sender_role='admin');

create policy notifications_admin_all on public.notifications for all using (public.is_admin()) with check (public.is_admin());
create policy notifications_own_read on public.notifications for select using (recipient_customer_id=public.my_customer_id());
create policy notifications_client_to_admin on public.notifications for insert with check (
  recipient_role='admin' and recipient_customer_id=public.my_customer_id());
create policy notifications_own_update on public.notifications for update
  using (recipient_customer_id=public.my_customer_id())
  with check (recipient_customer_id=public.my_customer_id());

create policy push_own on public.push_subscriptions for all
  using (profile_id=auth.uid()) with check (profile_id=auth.uid());

-- Realtime chat/notifiche/ordini (ignorare errore se già aggiunte in alcuni progetti)
do $$ begin
  begin alter publication supabase_realtime add table public.chat_messages; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.notifications; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.orders; exception when duplicate_object then null; end;
end $$;

insert into public.products(sku,name,format,weight_g,price_business,price_private,vat_rate,shelf_life_days,allergens)
values('BASE-30-CLASSICA','Base pizza precotta classica','Ø 30 cm',280,3.00,3.50,10,40,'Glutine')
on conflict (sku) do nothing;

insert into public.haccp_items(equipment,check_type,frequency,expected_value,sort_order)
select * from (values
('Impastatrice','pulizia','giornaliera','Pulita e sanificata',1),
('Impallinatrice','pulizia','giornaliera','Pulita e sanificata',2),
('Banco di lavoro','pulizia','giornaliera','Pulito e sanificato',3),
('Ferma-lievita / frigo','temperatura','giornaliera','0–4 °C',4),
('Forno','pulizia','giornaliera','Pulito, nessun residuo',5),
('Sigillatrice','pulizia','giornaliera','Pulita e funzionante',6),
('Lavapentole','pulizia','giornaliera','Pulito e scarico libero',7),
('Area confezionamento','pulizia','giornaliera','Pulita e ordinata',8),
('Pavimenti','pulizia','giornaliera','Puliti',9),
('Servizi igienici','pulizia','giornaliera','Puliti e riforniti',10),
('Magazzino ingredienti','controllo','settimanale','Ordine, scadenze e integrità',11)
) v(equipment,check_type,frequency,expected_value,sort_order)
where not exists(select 1 from public.haccp_items);
-- Gestionale Menja i Mut — upgrade professionale 2026-12-27
-- Idempotente: può essere rieseguito. Non cancella dati.
-- Eseguire in Supabase Dashboard > SQL Editor dopo schema.sql.
begin;

alter table public.profiles add column if not exists phone text;
alter table public.products add column if not exists unit_cost numeric not null default 0;
alter table public.products add column if not exists packaging_cost numeric not null default 0;
alter table public.orders add column if not exists updated_at timestamptz not null default now();

-- Prezzi fissati dal titolare (non modifica altri prodotti futuri oltre alla base classica nota).
update public.products set price_business=3.00, price_private=3.50
where sku='BASE-30-CLASSICA';

create index if not exists idx_orders_customer_date on public.orders(customer_id, requested_date desc);
create index if not exists idx_orders_status_date on public.orders(status, requested_date);
create index if not exists idx_chat_customer_created on public.chat_messages(customer_id, created_at desc);
create index if not exists idx_notifications_recipient_unread on public.notifications(recipient_role, recipient_customer_id, read_at);
create index if not exists idx_lots_expiry_available on public.lots(expiry_date, quantity_available);
create index if not exists idx_deliveries_date_status on public.deliveries(scheduled_date, status);
create index if not exists idx_invoices_customer_due on public.invoices(customer_id, due_date);
create index if not exists idx_ingredient_lots_expiry on public.ingredient_lots(ingredient_id, expiry_date);

-- Vincoli prudenti aggiunti solo se assenti.
do $$ begin
  if not exists(select 1 from pg_constraint where conname='products_costs_nonnegative') then
    alter table public.products add constraint products_costs_nonnegative check(unit_cost>=0 and packaging_cost>=0 and price_business>=0 and price_private>=0);
  end if;
  if not exists(select 1 from pg_constraint where conname='lots_quantities_nonnegative') then
    alter table public.lots add constraint lots_quantities_nonnegative check(quantity_initial>=0 and quantity_available>=0 and quantity_available<=quantity_initial);
  end if;
  if not exists(select 1 from pg_constraint where conname='ingredient_lots_quantities_nonnegative') then
    alter table public.ingredient_lots add constraint ingredient_lots_quantities_nonnegative check(quantity_initial>=0 and quantity_available>=0 and quantity_available<=quantity_initial);
  end if;
  if not exists(select 1 from pg_constraint where conname='invoices_amounts_nonnegative') then
    alter table public.invoices add constraint invoices_amounts_nonnegative check(amount>=0 and paid_amount>=0);
  end if;
  if not exists(select 1 from pg_constraint where conname='payments_amount_positive') then
    alter table public.payments add constraint payments_amount_positive check(amount>0);
  end if;
end $$;

-- Registrazione: conserva anche telefono dichiarato.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  insert into public.profiles(id,email,full_name,phone,role,customer_type,approved)
  values(new.id,new.email,coalesce(new.raw_user_meta_data->>'full_name',''),
         nullif(new.raw_user_meta_data->>'phone',''),'cliente',
         nullif(new.raw_user_meta_data->>'customer_type',''),false)
  on conflict(id) do update set email=excluded.email,
    full_name=coalesce(nullif(public.profiles.full_name,''),excluded.full_name),
    phone=coalesce(public.profiles.phone,excluded.phone);
  return new;
end $$;

-- Ordine cliente: modalità coerente col tipo cliente.
create or replace function public.validate_order_business_rules()
returns trigger language plpgsql security definer set search_path=public as $$
declare ctype text;
begin
  select type into ctype from public.customers where id=new.customer_id;
  if ctype is null then raise exception 'Cliente inesistente'; end if;
  if not public.is_admin() then
    if ctype='privato' and new.fulfillment<>'ritiro' then raise exception 'I privati possono solo ritirare'; end if;
    if new.status<>'nuovo' then raise exception 'Un nuovo ordine cliente deve partire come nuovo'; end if;
  end if;
  new.updated_at=now();
  return new;
end $$;
drop trigger if exists trg_validate_order_rules on public.orders;
create trigger trg_validate_order_rules before insert or update on public.orders
for each row execute function public.validate_order_business_rules();

-- Prezzo riga imposto dal listino e minimo aziende verificato sulla quantità totale.
create or replace function public.validate_order_item_price()
returns trigger language plpgsql security definer set search_path=public as $$
declare ctype text; p record; total_qty int;
begin
  select c.type into ctype from public.orders o join public.customers c on c.id=o.customer_id where o.id=new.order_id;
  select * into p from public.products where id=new.product_id;
  if p.id is null then raise exception 'Prodotto inesistente'; end if;
  if p.active=false and not public.is_admin() then raise exception 'Prodotto non disponibile'; end if;
  new.product_name=p.name;
  new.unit_price=case when ctype='azienda' then p.price_business else p.price_private end;
  new.vat_rate=case when ctype='azienda' then p.vat_rate else 0 end;
  if ctype='azienda' then
    select coalesce(sum(quantity),0)+new.quantity into total_qty from public.order_items where order_id=new.order_id and id<>new.id;
    -- L'app crea una riga per ordine; il controllo finale è anche nel trigger totali.
    if total_qty<50 and not exists(select 1 from public.order_items where order_id=new.order_id and id<>new.id) then
      raise exception 'Ordine minimo aziende: 50 basi';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists trg_validate_order_item_price on public.order_items;
create trigger trg_validate_order_item_price before insert or update on public.order_items
for each row execute function public.validate_order_item_price();

create or replace function public.recalculate_order_totals()
returns trigger language plpgsql security definer set search_path=public as $$
declare oid uuid := coalesce(new.order_id,old.order_id); sub numeric; vat numeric;
begin
  select coalesce(sum(quantity*unit_price),0), coalesce(sum(quantity*unit_price*vat_rate/100),0)
    into sub,vat from public.order_items where order_id=oid;
  update public.orders set subtotal=round(sub,2), vat_total=round(vat,2), total=round(sub+vat,2), updated_at=now() where id=oid;
  return coalesce(new,old);
end $$;
drop trigger if exists trg_recalculate_order_totals on public.order_items;
create trigger trg_recalculate_order_totals after insert or update or delete on public.order_items
for each row execute function public.recalculate_order_totals();

-- Consegna/ritiro creato dal database: il cliente non deve avere policy INSERT su deliveries.
create or replace function public.create_delivery_for_order()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if not exists(select 1 from public.deliveries where order_id=new.id) then
    insert into public.deliveries(order_id,customer_id,scheduled_date,time_slot,address,status)
    values(new.id,new.customer_id,new.requested_date,new.time_slot,new.address,'da_preparare');
  end if;
  return new;
end $$;
drop trigger if exists trg_create_delivery_for_order on public.orders;
create trigger trg_create_delivery_for_order after insert on public.orders
for each row execute function public.create_delivery_for_order();

-- Cliente può annullare solo un proprio ordine ancora nuovo.
drop policy if exists orders_own_cancel on public.orders;
create policy orders_own_cancel on public.orders for update
  using(customer_id=public.my_customer_id() and status='nuovo')
  with check(customer_id=public.my_customer_id() and status='annullato');

-- HACCP: giornata chiusa non modificabile finché admin non la riapre.
create or replace function public.guard_closed_haccp_day()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if exists(select 1 from public.haccp_days where id=coalesce(new.day_id,old.day_id) and closed=true) then
    raise exception 'Giornata HACCP chiusa';
  end if;
  return coalesce(new,old);
end $$;
drop trigger if exists trg_guard_closed_haccp on public.haccp_checks;
create trigger trg_guard_closed_haccp before insert or update or delete on public.haccp_checks
for each row execute function public.guard_closed_haccp_day();

-- Operazioni atomiche admin: allocazione lotti, consumo ingredienti, pagamento fattura.
create or replace function public.allocate_lot(p_order_id uuid,p_lot_id uuid,p_quantity int)
returns public.lot_allocations language plpgsql security definer set search_path=public as $$
declare lot public.lots; result public.lot_allocations;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_quantity<=0 then raise exception 'Quantità non valida'; end if;
  select * into lot from public.lots where id=p_lot_id for update;
  if lot.id is null or lot.quantity_available<p_quantity then raise exception 'Giacenza lotto insufficiente'; end if;
  insert into public.lot_allocations(order_id,lot_id,quantity) values(p_order_id,p_lot_id,p_quantity)
  on conflict(order_id,lot_id) do update set quantity=public.lot_allocations.quantity+excluded.quantity
  returning * into result;
  update public.lots set quantity_available=quantity_available-p_quantity,
    status=case when quantity_available-p_quantity=0 then 'esaurito' else status end where id=p_lot_id;
  return result;
end $$;

create or replace function public.remove_lot_allocation(p_allocation_id uuid)
returns void language plpgsql security definer set search_path=public as $$
declare a public.lot_allocations;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into a from public.lot_allocations where id=p_allocation_id for update;
  if a.id is null then return; end if;
  update public.lots set quantity_available=quantity_available+a.quantity,status='in_magazzino' where id=a.lot_id;
  delete from public.lot_allocations where id=a.id;
end $$;

create or replace function public.consume_ingredient_lot(p_production_id uuid,p_ingredient_lot_id uuid,p_quantity numeric)
returns public.production_ingredient_usages language plpgsql security definer set search_path=public as $$
declare lot public.ingredient_lots; result public.production_ingredient_usages;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into lot from public.ingredient_lots where id=p_ingredient_lot_id for update;
  if lot.id is null or p_quantity<=0 or lot.quantity_available<p_quantity then raise exception 'Giacenza ingrediente insufficiente'; end if;
  insert into public.production_ingredient_usages(production_id,ingredient_lot_id,quantity_used)
  values(p_production_id,p_ingredient_lot_id,p_quantity) returning * into result;
  update public.ingredient_lots set quantity_available=quantity_available-p_quantity where id=p_ingredient_lot_id;
  return result;
end $$;

create or replace function public.register_invoice_payment(p_invoice_id uuid,p_customer_id uuid,p_amount numeric,p_method text,p_paid_at date,p_notes text)
returns public.payments language plpgsql security definer set search_path=public as $$
declare inv public.invoices; result public.payments; new_paid numeric;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_amount<=0 then raise exception 'Importo non valido'; end if;
  if p_invoice_id is not null then
    select * into inv from public.invoices where id=p_invoice_id for update;
    if inv.id is null then raise exception 'Fattura inesistente'; end if;
    if p_amount>inv.amount-inv.paid_amount then raise exception 'Pagamento superiore al residuo'; end if;
  end if;
  insert into public.payments(invoice_id,customer_id,amount,method,paid_at,notes)
  values(p_invoice_id,p_customer_id,p_amount,p_method,p_paid_at,p_notes) returning * into result;
  if p_invoice_id is not null then
    new_paid=inv.paid_amount+p_amount;
    update public.invoices set paid_amount=new_paid,
      status=case when new_paid>=amount then 'pagata' else 'parzialmente_pagata' end where id=p_invoice_id;
  end if;
  return result;
end $$;

revoke all on function public.allocate_lot(uuid,uuid,int) from public;
revoke all on function public.remove_lot_allocation(uuid) from public;
revoke all on function public.consume_ingredient_lot(uuid,uuid,numeric) from public;
revoke all on function public.register_invoice_payment(uuid,uuid,numeric,text,date,text) from public;
grant execute on function public.allocate_lot(uuid,uuid,int) to authenticated;
grant execute on function public.remove_lot_allocation(uuid) to authenticated;
grant execute on function public.consume_ingredient_lot(uuid,uuid,numeric) to authenticated;
grant execute on function public.register_invoice_payment(uuid,uuid,numeric,text,date,text) to authenticated;

commit;
