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
  unit_cost numeric not null default 0, min_stock numeric not null default 0, notes text,
  active boolean not null default true, created_at timestamptz not null default now()
);
create table if not exists public.ingredient_lots (
  id uuid primary key default gen_random_uuid(),
  ingredient_id uuid not null references public.ingredients(id),
  supplier_lot_code text not null, expiry_date date,
  quantity_initial numeric not null, quantity_available numeric not null,
  received_date date not null default current_date, unit_cost numeric, notes text,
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


-- Fidelity privati (stesso contenuto idempotente della migrazione dedicata)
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

-- Migrazione 20261227_ingredienti_modificabili: ingredienti/lotti modificabili con tracciabilità
-- Gestionale Menja i Mut — ingredienti e lotti fornitore modificabili
-- Idempotente, non cancella dati. Da eseguire una volta su Supabase già attivo.
begin;

alter table public.ingredients add column if not exists notes text;
alter table public.ingredients add column if not exists updated_at timestamptz not null default now();
alter table public.ingredient_lots add column if not exists unit_cost numeric;
alter table public.ingredient_lots add column if not exists updated_at timestamptz not null default now();

do $$ begin
  if not exists(select 1 from pg_constraint where conname='ingredients_costs_nonnegative') then
    alter table public.ingredients add constraint ingredients_costs_nonnegative
      check(unit_cost>=0 and min_stock>=0);
  end if;
  if not exists(select 1 from pg_constraint where conname='ingredient_lots_unit_cost_nonnegative') then
    alter table public.ingredient_lots add constraint ingredient_lots_unit_cost_nonnegative
      check(unit_cost is null or unit_cost>=0);
  end if;
end $$;

-- RLS: ingredienti, lotti, consumi e movimenti restano solo admin.
alter table public.ingredients enable row level security;
alter table public.ingredient_lots enable row level security;
alter table public.production_ingredient_usages enable row level security;
alter table public.stock_movements enable row level security;
drop policy if exists ingredients_admin on public.ingredients;
create policy ingredients_admin on public.ingredients
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists ingredient_lots_admin on public.ingredient_lots;
create policy ingredient_lots_admin on public.ingredient_lots
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists usages_admin on public.production_ingredient_usages;
create policy usages_admin on public.production_ingredient_usages
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists stock_admin on public.stock_movements;
create policy stock_admin on public.stock_movements
  for all using (public.is_admin()) with check (public.is_admin());

create or replace function public.guard_ingredient_traceability()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if tg_op='UPDATE' then
    new.updated_at=now();
    if new.unit is distinct from old.unit and exists(
      select 1 from public.ingredient_lots l
      join public.production_ingredient_usages u on u.ingredient_lot_id=l.id
      where l.ingredient_id=old.id
    ) then
      raise exception 'Unità non modificabile: ingrediente già usato in produzione';
    end if;
    return new;
  elsif tg_op='DELETE' then
    if exists(
      select 1 from public.ingredient_lots l
      join public.production_ingredient_usages u on u.ingredient_lot_id=l.id
      where l.ingredient_id=old.id
    ) then
      raise exception 'Eliminazione bloccata: ingrediente già usato in produzione';
    end if;
    return old;
  end if;
  return null;
end $$;

drop trigger if exists trg_guard_ingredient_traceability on public.ingredients;
create trigger trg_guard_ingredient_traceability
before update or delete on public.ingredients
for each row execute function public.guard_ingredient_traceability();

create or replace function public.guard_ingredient_lot_traceability()
returns trigger language plpgsql security definer set search_path=public as $$
declare used_qty numeric;
begin
  if tg_op='UPDATE' then
    new.updated_at=now();
    select coalesce(sum(quantity_used),0) into used_qty
      from public.production_ingredient_usages where ingredient_lot_id=old.id;
    if used_qty>0 and new.ingredient_id is distinct from old.ingredient_id then
      raise exception 'Ingrediente non modificabile: lotto già usato in produzione';
    end if;
    if new.quantity_initial<0 or new.quantity_available<0 then
      raise exception 'Le quantità non possono essere negative';
    end if;
    if new.quantity_available>new.quantity_initial then
      raise exception 'Quantità disponibile superiore alla quantità caricata';
    end if;
    if new.quantity_initial<used_qty+new.quantity_available then
      raise exception 'Quantità caricata inferiore a quantità già usata più disponibile';
    end if;
    return new;
  elsif tg_op='DELETE' then
    if exists(select 1 from public.production_ingredient_usages where ingredient_lot_id=old.id) then
      raise exception 'Eliminazione bloccata: lotto già usato in produzione';
    end if;
    return old;
  end if;
  return null;
end $$;

drop trigger if exists trg_guard_ingredient_lot_traceability on public.ingredient_lots;
create trigger trg_guard_ingredient_lot_traceability
before update or delete on public.ingredient_lots
for each row execute function public.guard_ingredient_lot_traceability();

create or replace function public.update_ingredient_admin(
  p_id uuid,p_name text,p_supplier text,p_unit text,p_unit_cost numeric,p_min_stock numeric,p_notes text
) returns public.ingredients
language plpgsql security definer set search_path=public as $$
declare result public.ingredients;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if nullif(trim(coalesce(p_name,'')),'') is null then raise exception 'Nome ingrediente obbligatorio'; end if;
  if coalesce(p_unit_cost,0)<0 or coalesce(p_min_stock,0)<0 then raise exception 'Costo e soglia non possono essere negativi'; end if;
  update public.ingredients set
    name=trim(p_name),supplier=nullif(trim(coalesce(p_supplier,'')),''),
    unit=p_unit,unit_cost=coalesce(p_unit_cost,0),min_stock=coalesce(p_min_stock,0),
    notes=nullif(trim(coalesce(p_notes,'')),'')
  where id=p_id returning * into result;
  if result.id is null then raise exception 'Ingrediente inesistente'; end if;
  return result;
end $$;

create or replace function public.delete_ingredient_admin(p_id uuid)
returns void language plpgsql security definer set search_path=public as $$
declare ing public.ingredients; total_qty numeric;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into ing from public.ingredients where id=p_id for update;
  if ing.id is null then return; end if;
  if exists(
    select 1 from public.ingredient_lots l
    join public.production_ingredient_usages u on u.ingredient_lot_id=l.id
    where l.ingredient_id=p_id
  ) then raise exception 'Eliminazione bloccata: ingrediente già usato in produzione'; end if;
  select coalesce(sum(quantity_available),0) into total_qty
    from public.ingredient_lots where ingredient_id=p_id;
  if total_qty<>0 then
    insert into public.stock_movements(item_type,item_id,description,quantity,notes)
    values('ingrediente',p_id,'Eliminazione ingrediente '||ing.name,-total_qty,
           'Lotti non usati eliminati dall’amministratore');
  end if;
  delete from public.ingredient_lots where ingredient_id=p_id;
  delete from public.ingredients where id=p_id;
end $$;

create or replace function public.update_ingredient_lot_admin(
  p_id uuid,p_ingredient_id uuid,p_supplier_lot_code text,
  p_quantity_initial numeric,p_quantity_available numeric,
  p_received_date date,p_expiry_date date,p_unit_cost numeric,p_notes text,p_reason text
) returns public.ingredient_lots
language plpgsql security definer set search_path=public as $$
declare old_lot public.ingredient_lots; result public.ingredient_lots; delta numeric;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if nullif(trim(coalesce(p_supplier_lot_code,'')),'') is null then raise exception 'Codice lotto obbligatorio'; end if;
  select * into old_lot from public.ingredient_lots where id=p_id for update;
  if old_lot.id is null then raise exception 'Lotto inesistente'; end if;
  delta=coalesce(p_quantity_available,0)-old_lot.quantity_available;
  if abs(delta)>0.000001 and nullif(trim(coalesce(p_reason,'')),'') is null then
    raise exception 'Indica il motivo della rettifica quantità';
  end if;
  update public.ingredient_lots set
    ingredient_id=p_ingredient_id,
    supplier_lot_code=trim(p_supplier_lot_code),
    quantity_initial=p_quantity_initial,
    quantity_available=p_quantity_available,
    received_date=coalesce(p_received_date,current_date),
    expiry_date=p_expiry_date,
    unit_cost=p_unit_cost,
    notes=nullif(trim(coalesce(p_notes,'')),'')
  where id=p_id returning * into result;
  if abs(delta)>0.000001 then
    insert into public.stock_movements(item_type,item_id,description,quantity,notes)
    values('ingrediente',result.ingredient_id,'Rettifica lotto '||result.supplier_lot_code,delta,trim(p_reason));
  end if;
  return result;
end $$;

create or replace function public.delete_ingredient_lot_admin(p_id uuid)
returns void language plpgsql security definer set search_path=public as $$
declare lot public.ingredient_lots;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into lot from public.ingredient_lots where id=p_id for update;
  if lot.id is null then return; end if;
  if exists(select 1 from public.production_ingredient_usages where ingredient_lot_id=p_id) then
    raise exception 'Eliminazione bloccata: lotto già usato in produzione';
  end if;
  if lot.quantity_available<>0 then
    insert into public.stock_movements(item_type,item_id,description,quantity,notes)
    values('ingrediente',lot.ingredient_id,'Eliminazione lotto '||lot.supplier_lot_code,
           -lot.quantity_available,'Lotto non usato eliminato dall’amministratore');
  end if;
  delete from public.ingredient_lots where id=p_id;
end $$;

revoke all on function public.update_ingredient_admin(uuid,text,text,text,numeric,numeric,text) from public;
revoke all on function public.delete_ingredient_admin(uuid) from public;
revoke all on function public.update_ingredient_lot_admin(uuid,uuid,text,numeric,numeric,date,date,numeric,text,text) from public;
revoke all on function public.delete_ingredient_lot_admin(uuid) from public;
grant execute on function public.update_ingredient_admin(uuid,text,text,text,numeric,numeric,text) to authenticated;
grant execute on function public.delete_ingredient_admin(uuid) to authenticated;
grant execute on function public.update_ingredient_lot_admin(uuid,uuid,text,numeric,numeric,date,date,numeric,text,text) to authenticated;
grant execute on function public.delete_ingredient_lot_admin(uuid) to authenticated;


create or replace function public.create_ingredient_arrival_admin(
  p_name text,p_supplier text,p_unit text,p_unit_cost numeric,p_min_stock numeric,p_notes text,
  p_supplier_lot_code text,p_quantity numeric,p_received_date date,p_expiry_date date,
  p_lot_unit_cost numeric,p_lot_notes text
) returns public.ingredient_lots
language plpgsql security definer set search_path=public as $$
declare ing public.ingredients; lot public.ingredient_lots;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if nullif(trim(coalesce(p_name,'')),'') is null then raise exception 'Nome ingrediente obbligatorio'; end if;
  if nullif(trim(coalesce(p_supplier_lot_code,'')),'') is null then raise exception 'Codice lotto obbligatorio'; end if;
  if coalesce(p_quantity,0)<=0 then raise exception 'Quantità arrivata non valida'; end if;
  if coalesce(p_unit_cost,0)<0 or coalesce(p_min_stock,0)<0 or coalesce(p_lot_unit_cost,0)<0 then
    raise exception 'Costi e soglia non possono essere negativi';
  end if;
  insert into public.ingredients(name,supplier,unit,unit_cost,min_stock,notes,active)
  values(trim(p_name),nullif(trim(coalesce(p_supplier,'')),''),p_unit,coalesce(p_unit_cost,0),
         coalesce(p_min_stock,0),nullif(trim(coalesce(p_notes,'')),''),true)
  returning * into ing;
  insert into public.ingredient_lots(
    ingredient_id,supplier_lot_code,quantity_initial,quantity_available,
    received_date,expiry_date,unit_cost,notes
  ) values(
    ing.id,trim(p_supplier_lot_code),p_quantity,p_quantity,
    coalesce(p_received_date,current_date),p_expiry_date,p_lot_unit_cost,
    nullif(trim(coalesce(p_lot_notes,'')),'')
  ) returning * into lot;
  insert into public.stock_movements(item_type,item_id,description,quantity,notes)
  values('ingrediente',ing.id,'Carico lotto '||lot.supplier_lot_code,p_quantity,lot.notes);
  return lot;
end $$;

revoke all on function public.create_ingredient_arrival_admin(text,text,text,numeric,numeric,text,text,numeric,date,date,numeric,text) from public;
grant execute on function public.create_ingredient_arrival_admin(text,text,text,numeric,numeric,text,text,numeric,date,date,numeric,text) to authenticated;

commit;


-- Libertà completa admin ingredienti/lotti (vedi migrazione dedicata)
-- Gestionale Menja i Mut — libertà completa admin su ingredienti e lotti fornitore
-- Idempotente. L'admin può modificare/eliminare anche elementi usati in produzione.
-- Lo storico resta leggibile tramite snapshot nei consumi; i collegamenti eliminati diventano NULL.
begin;

alter table public.ingredients add column if not exists notes text;
alter table public.ingredients add column if not exists updated_at timestamptz not null default now();
alter table public.ingredient_lots add column if not exists unit_cost numeric;
alter table public.ingredient_lots add column if not exists updated_at timestamptz not null default now();

alter table public.production_ingredient_usages add column if not exists ingredient_id_snapshot uuid;
alter table public.production_ingredient_usages add column if not exists ingredient_name_snapshot text;
alter table public.production_ingredient_usages add column if not exists supplier_snapshot text;
alter table public.production_ingredient_usages add column if not exists unit_snapshot text;
alter table public.production_ingredient_usages add column if not exists supplier_lot_code_snapshot text;
alter table public.production_ingredient_usages add column if not exists lot_received_date_snapshot date;
alter table public.production_ingredient_usages add column if not exists lot_expiry_date_snapshot date;
alter table public.production_ingredient_usages add column if not exists lot_unit_cost_snapshot numeric;
alter table public.production_ingredient_usages add column if not exists source_deleted_at timestamptz;

update public.production_ingredient_usages u set
  ingredient_id_snapshot=coalesce(u.ingredient_id_snapshot,i.id),
  ingredient_name_snapshot=coalesce(u.ingredient_name_snapshot,i.name),
  supplier_snapshot=coalesce(u.supplier_snapshot,i.supplier),
  unit_snapshot=coalesce(u.unit_snapshot,i.unit),
  supplier_lot_code_snapshot=coalesce(u.supplier_lot_code_snapshot,l.supplier_lot_code),
  lot_received_date_snapshot=coalesce(u.lot_received_date_snapshot,l.received_date),
  lot_expiry_date_snapshot=coalesce(u.lot_expiry_date_snapshot,l.expiry_date),
  lot_unit_cost_snapshot=coalesce(u.lot_unit_cost_snapshot,l.unit_cost,i.unit_cost)
from public.ingredient_lots l
join public.ingredients i on i.id=l.ingredient_id
where u.ingredient_lot_id=l.id;

-- Consenti scollegamento storico e quantità indipendenti (solo non negative).
alter table public.production_ingredient_usages alter column ingredient_lot_id drop not null;
do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
    where conrelid='public.production_ingredient_usages'::regclass and contype='f'
      and pg_get_constraintdef(oid) ilike '%ingredient_lot_id%references%ingredient_lots%'
  loop
    execute format('alter table public.production_ingredient_usages drop constraint %I',c.conname);
  end loop;
  if not exists(select 1 from pg_constraint where conname='production_ingredient_usages_lot_fk') then
    alter table public.production_ingredient_usages
      add constraint production_ingredient_usages_lot_fk
      foreign key(ingredient_lot_id) references public.ingredient_lots(id) on delete set null;
  end if;
end $$;

alter table public.ingredient_lots drop constraint if exists ingredient_lots_quantities_nonnegative;
do $$ begin
  if not exists(select 1 from pg_constraint where conname='ingredient_lots_quantities_nonnegative_v2') then
    alter table public.ingredient_lots add constraint ingredient_lots_quantities_nonnegative_v2
      check(quantity_initial>=0 and quantity_available>=0);
  end if;
end $$;

-- RLS solo admin.
alter table public.ingredients enable row level security;
alter table public.ingredient_lots enable row level security;
alter table public.production_ingredient_usages enable row level security;
alter table public.stock_movements enable row level security;
drop policy if exists ingredients_admin on public.ingredients;
create policy ingredients_admin on public.ingredients for all using(public.is_admin()) with check(public.is_admin());
drop policy if exists ingredient_lots_admin on public.ingredient_lots;
create policy ingredient_lots_admin on public.ingredient_lots for all using(public.is_admin()) with check(public.is_admin());
drop policy if exists usages_admin on public.production_ingredient_usages;
create policy usages_admin on public.production_ingredient_usages for all using(public.is_admin()) with check(public.is_admin());
drop policy if exists stock_admin on public.stock_movements;
create policy stock_admin on public.stock_movements for all using(public.is_admin()) with check(public.is_admin());

-- Trigger senza blocchi: solo timestamp e snapshot storico.
create or replace function public.touch_ingredient_admin()
returns trigger language plpgsql security definer set search_path=public as $$
begin new.updated_at=now(); return new; end $$;
drop trigger if exists trg_guard_ingredient_traceability on public.ingredients;
drop trigger if exists trg_touch_ingredient_admin on public.ingredients;
create trigger trg_touch_ingredient_admin before update on public.ingredients
for each row execute function public.touch_ingredient_admin();

create or replace function public.touch_ingredient_lot_admin()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  new.updated_at=now();
  if new.quantity_initial<0 or new.quantity_available<0 then
    raise exception 'Le quantità non possono essere negative';
  end if;
  return new;
end $$;
drop trigger if exists trg_guard_ingredient_lot_traceability on public.ingredient_lots;
drop trigger if exists trg_touch_ingredient_lot_admin on public.ingredient_lots;
create trigger trg_touch_ingredient_lot_admin before update on public.ingredient_lots
for each row execute function public.touch_ingredient_lot_admin();

create or replace function public.snapshot_ingredient_usage()
returns trigger language plpgsql security definer set search_path=public as $$
declare lot public.ingredient_lots; ing public.ingredients;
begin
  if new.ingredient_lot_id is not null then
    select * into lot from public.ingredient_lots where id=new.ingredient_lot_id;
    if lot.id is not null then
      select * into ing from public.ingredients where id=lot.ingredient_id;
      new.ingredient_id_snapshot=coalesce(new.ingredient_id_snapshot,ing.id);
      new.ingredient_name_snapshot=coalesce(new.ingredient_name_snapshot,ing.name);
      new.supplier_snapshot=coalesce(new.supplier_snapshot,ing.supplier);
      new.unit_snapshot=coalesce(new.unit_snapshot,ing.unit);
      new.supplier_lot_code_snapshot=coalesce(new.supplier_lot_code_snapshot,lot.supplier_lot_code);
      new.lot_received_date_snapshot=coalesce(new.lot_received_date_snapshot,lot.received_date);
      new.lot_expiry_date_snapshot=coalesce(new.lot_expiry_date_snapshot,lot.expiry_date);
      new.lot_unit_cost_snapshot=coalesce(new.lot_unit_cost_snapshot,lot.unit_cost,ing.unit_cost);
    end if;
  end if;
  return new;
end $$;
drop trigger if exists trg_snapshot_ingredient_usage on public.production_ingredient_usages;
create trigger trg_snapshot_ingredient_usage before insert or update of ingredient_lot_id
on public.production_ingredient_usages for each row execute function public.snapshot_ingredient_usage();

create or replace function public.snapshot_and_detach_ingredient_lot(p_lot_id uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
  update public.production_ingredient_usages u set
    ingredient_id_snapshot=coalesce(u.ingredient_id_snapshot,i.id),
    ingredient_name_snapshot=coalesce(u.ingredient_name_snapshot,i.name),
    supplier_snapshot=coalesce(u.supplier_snapshot,i.supplier),
    unit_snapshot=coalesce(u.unit_snapshot,i.unit),
    supplier_lot_code_snapshot=coalesce(u.supplier_lot_code_snapshot,l.supplier_lot_code),
    lot_received_date_snapshot=coalesce(u.lot_received_date_snapshot,l.received_date),
    lot_expiry_date_snapshot=coalesce(u.lot_expiry_date_snapshot,l.expiry_date),
    lot_unit_cost_snapshot=coalesce(u.lot_unit_cost_snapshot,l.unit_cost,i.unit_cost),
    source_deleted_at=coalesce(u.source_deleted_at,now()),
    ingredient_lot_id=null
  from public.ingredient_lots l join public.ingredients i on i.id=l.ingredient_id
  where u.ingredient_lot_id=l.id and l.id=p_lot_id;
end $$;

-- RPC update: tutti i campi, anche se usati; motivo quantità facoltativo.
create or replace function public.update_ingredient_admin(
  p_id uuid,p_name text,p_supplier text,p_unit text,p_unit_cost numeric,p_min_stock numeric,p_notes text
) returns public.ingredients language plpgsql security definer set search_path=public as $$
declare result public.ingredients;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if nullif(trim(coalesce(p_name,'')),'') is null then raise exception 'Nome ingrediente obbligatorio'; end if;
  if coalesce(p_unit_cost,0)<0 or coalesce(p_min_stock,0)<0 then raise exception 'Costo e soglia non possono essere negativi'; end if;
  update public.ingredients set name=trim(p_name),supplier=nullif(trim(coalesce(p_supplier,'')),''),
    unit=p_unit,unit_cost=coalesce(p_unit_cost,0),min_stock=coalesce(p_min_stock,0),
    notes=nullif(trim(coalesce(p_notes,'')),'') where id=p_id returning * into result;
  if result.id is null then raise exception 'Ingrediente inesistente'; end if;
  return result;
end $$;

create or replace function public.update_ingredient_lot_admin(
  p_id uuid,p_ingredient_id uuid,p_supplier_lot_code text,p_quantity_initial numeric,
  p_quantity_available numeric,p_received_date date,p_expiry_date date,p_unit_cost numeric,
  p_notes text,p_reason text
) returns public.ingredient_lots language plpgsql security definer set search_path=public as $$
declare old_lot public.ingredient_lots; result public.ingredient_lots; delta numeric;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if nullif(trim(coalesce(p_supplier_lot_code,'')),'') is null then raise exception 'Codice lotto obbligatorio'; end if;
  if coalesce(p_quantity_initial,0)<0 or coalesce(p_quantity_available,0)<0 then raise exception 'Le quantità non possono essere negative'; end if;
  if coalesce(p_unit_cost,0)<0 then raise exception 'Il costo non può essere negativo'; end if;
  select * into old_lot from public.ingredient_lots where id=p_id for update;
  if old_lot.id is null then raise exception 'Lotto inesistente'; end if;
  delta=coalesce(p_quantity_available,0)-old_lot.quantity_available;
  update public.ingredient_lots set ingredient_id=p_ingredient_id,
    supplier_lot_code=trim(p_supplier_lot_code),quantity_initial=coalesce(p_quantity_initial,0),
    quantity_available=coalesce(p_quantity_available,0),received_date=coalesce(p_received_date,current_date),
    expiry_date=p_expiry_date,unit_cost=p_unit_cost,notes=nullif(trim(coalesce(p_notes,'')),'')
  where id=p_id returning * into result;
  if abs(delta)>0.000001 then
    insert into public.stock_movements(item_type,item_id,description,quantity,notes)
    values('ingrediente',result.ingredient_id,'Rettifica lotto '||result.supplier_lot_code,delta,
      coalesce(nullif(trim(coalesce(p_reason,'')),''),'Modifica amministratore'));
  end if;
  return result;
end $$;

-- RPC force delete: sempre consentita all'admin, con snapshot e movimento.
create or replace function public.delete_ingredient_lot_admin(p_id uuid)
returns void language plpgsql security definer set search_path=public as $$
declare lot public.ingredient_lots; ing public.ingredients; used_qty numeric; prod_count int;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into lot from public.ingredient_lots where id=p_id for update;
  if lot.id is null then return; end if;
  select * into ing from public.ingredients where id=lot.ingredient_id;
  select coalesce(sum(quantity_used),0),count(distinct production_id) into used_qty,prod_count
    from public.production_ingredient_usages where ingredient_lot_id=p_id;
  perform public.snapshot_and_detach_ingredient_lot(p_id);
  if lot.quantity_available<>0 then
    insert into public.stock_movements(item_type,item_id,description,quantity,notes)
    values('ingrediente',lot.ingredient_id,'Eliminazione lotto '||lot.supplier_lot_code,
      -lot.quantity_available,'Eliminato dall’amministratore. Ingrediente: '||coalesce(ing.name,'')||
      '; usato in produzione: '||used_qty||' '||coalesce(ing.unit,'')||' in '||prod_count||' produzioni. Snapshot storico conservato.');
  end if;
  delete from public.ingredient_lots where id=p_id;
end $$;

create or replace function public.delete_ingredient_admin(p_id uuid)
returns void language plpgsql security definer set search_path=public as $$
declare ing public.ingredients; total_qty numeric; lot_count int; used_qty numeric; prod_count int; lot_id uuid;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into ing from public.ingredients where id=p_id for update;
  if ing.id is null then return; end if;
  select coalesce(sum(quantity_available),0),count(*) into total_qty,lot_count
    from public.ingredient_lots where ingredient_id=p_id;
  select coalesce(sum(u.quantity_used),0),count(distinct u.production_id) into used_qty,prod_count
    from public.production_ingredient_usages u join public.ingredient_lots l on l.id=u.ingredient_lot_id
    where l.ingredient_id=p_id;
  for lot_id in select id from public.ingredient_lots where ingredient_id=p_id loop
    perform public.snapshot_and_detach_ingredient_lot(lot_id);
  end loop;
  if total_qty<>0 then
    insert into public.stock_movements(item_type,item_id,description,quantity,notes)
    values('ingrediente',p_id,'Eliminazione ingrediente '||ing.name,-total_qty,
      'Eliminato dall’amministratore con '||lot_count||' lotti. Usato in produzione: '||used_qty||' '||ing.unit||
      ' in '||prod_count||' produzioni. Snapshot storico conservato.');
  end if;
  delete from public.ingredient_lots where ingredient_id=p_id;
  delete from public.ingredients where id=p_id;
end $$;

-- Consumo con snapshot immediato.
create or replace function public.consume_ingredient_lot(p_production_id uuid,p_ingredient_lot_id uuid,p_quantity numeric)
returns public.production_ingredient_usages language plpgsql security definer set search_path=public as $$
declare lot public.ingredient_lots; ing public.ingredients; result public.production_ingredient_usages;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into lot from public.ingredient_lots where id=p_ingredient_lot_id for update;
  if lot.id is null or p_quantity<=0 or lot.quantity_available<p_quantity then raise exception 'Giacenza ingrediente insufficiente'; end if;
  select * into ing from public.ingredients where id=lot.ingredient_id;
  insert into public.production_ingredient_usages(
    production_id,ingredient_lot_id,quantity_used,ingredient_id_snapshot,ingredient_name_snapshot,
    supplier_snapshot,unit_snapshot,supplier_lot_code_snapshot,lot_received_date_snapshot,
    lot_expiry_date_snapshot,lot_unit_cost_snapshot)
  values(p_production_id,p_ingredient_lot_id,p_quantity,ing.id,ing.name,ing.supplier,ing.unit,
    lot.supplier_lot_code,lot.received_date,lot.expiry_date,coalesce(lot.unit_cost,ing.unit_cost))
  returning * into result;
  update public.ingredient_lots set quantity_available=quantity_available-p_quantity where id=p_ingredient_lot_id;
  return result;
end $$;

revoke all on function public.snapshot_and_detach_ingredient_lot(uuid) from public;
revoke all on function public.update_ingredient_admin(uuid,text,text,text,numeric,numeric,text) from public;
revoke all on function public.delete_ingredient_admin(uuid) from public;
revoke all on function public.update_ingredient_lot_admin(uuid,uuid,text,numeric,numeric,date,date,numeric,text,text) from public;
revoke all on function public.delete_ingredient_lot_admin(uuid) from public;
revoke all on function public.consume_ingredient_lot(uuid,uuid,numeric) from public;
grant execute on function public.update_ingredient_admin(uuid,text,text,text,numeric,numeric,text) to authenticated;
grant execute on function public.delete_ingredient_admin(uuid) to authenticated;
grant execute on function public.update_ingredient_lot_admin(uuid,uuid,text,numeric,numeric,date,date,numeric,text,text) to authenticated;
grant execute on function public.delete_ingredient_lot_admin(uuid) to authenticated;
grant execute on function public.consume_ingredient_lot(uuid,uuid,numeric) to authenticated;

commit;


-- Libertà completa admin in Produzione (stesso contenuto idempotente della migrazione dedicata)
-- Gestionale Menja i Mut — libertà completa admin in Produzione
-- Idempotente. L'admin può modificare/eliminare sempre una produzione, anche completata
-- o collegata a lotti, ordini, consegne e consumi ingredienti.
-- Le allocazioni non consegnate vengono liberate; quelle consegnate restano come
-- snapshot storico scollegato. Gli ingredienti consumati vengono ripristinati.
begin;

alter table public.productions add column if not exists updated_at timestamptz not null default now();

alter table public.lot_allocations add column if not exists lot_code_snapshot text;
alter table public.lot_allocations add column if not exists product_id_snapshot uuid;
alter table public.lot_allocations add column if not exists product_name_snapshot text;
alter table public.lot_allocations add column if not exists production_id_snapshot uuid;
alter table public.lot_allocations add column if not exists production_date_snapshot date;
alter table public.lot_allocations add column if not exists expiry_date_snapshot date;
alter table public.lot_allocations add column if not exists source_deleted_at timestamptz;

alter table public.chat_messages add column if not exists lot_code_snapshot text;

alter table public.production_ingredient_usages add column if not exists production_id_snapshot uuid;
alter table public.production_ingredient_usages add column if not exists production_date_snapshot date;
alter table public.production_ingredient_usages add column if not exists production_product_name_snapshot text;
alter table public.production_ingredient_usages add column if not exists production_status_snapshot text;
alter table public.production_ingredient_usages add column if not exists production_deleted_at timestamptz;

-- Snapshot immediato delle allocazioni esistenti.
update public.lot_allocations a set
  lot_code_snapshot=coalesce(a.lot_code_snapshot,l.code),
  product_id_snapshot=coalesce(a.product_id_snapshot,l.product_id),
  product_name_snapshot=coalesce(a.product_name_snapshot,p.name),
  production_id_snapshot=coalesce(a.production_id_snapshot,l.production_id),
  production_date_snapshot=coalesce(a.production_date_snapshot,l.production_date),
  expiry_date_snapshot=coalesce(a.expiry_date_snapshot,l.expiry_date)
from public.lots l
left join public.products p on p.id=l.product_id
where a.lot_id=l.id;

update public.chat_messages m set lot_code_snapshot=coalesce(m.lot_code_snapshot,l.code)
from public.lots l where m.lot_id=l.id;

update public.production_ingredient_usages u set
  production_id_snapshot=coalesce(u.production_id_snapshot,pr.id),
  production_date_snapshot=coalesce(u.production_date_snapshot,pr.production_date),
  production_product_name_snapshot=coalesce(u.production_product_name_snapshot,p.name),
  production_status_snapshot=coalesce(u.production_status_snapshot,pr.status)
from public.productions pr
left join public.products p on p.id=pr.product_id
where u.production_id=pr.id;

-- Rendi scollegabili i riferimenti storici.
alter table public.lot_allocations alter column lot_id drop not null;
alter table public.production_ingredient_usages alter column production_id drop not null;

do $$
declare c record;
begin
  for c in
    select conname,conrelid::regclass::text as tbl
    from pg_constraint
    where contype='f' and (
      (conrelid='public.lot_allocations'::regclass and pg_get_constraintdef(oid) ilike '%lot_id%references%lots%') or
      (conrelid='public.lots'::regclass and pg_get_constraintdef(oid) ilike '%production_id%references%productions%') or
      (conrelid='public.production_ingredient_usages'::regclass and pg_get_constraintdef(oid) ilike '%production_id%references%productions%') or
      (conrelid='public.chat_messages'::regclass and pg_get_constraintdef(oid) ilike '%lot_id%references%lots%')
    )
  loop
    execute format('alter table %s drop constraint %I',c.tbl,c.conname);
  end loop;

  if not exists(select 1 from pg_constraint where conname='lot_allocations_lot_fk') then
    alter table public.lot_allocations add constraint lot_allocations_lot_fk
      foreign key(lot_id) references public.lots(id) on delete set null;
  end if;
  if not exists(select 1 from pg_constraint where conname='lots_production_fk') then
    alter table public.lots add constraint lots_production_fk
      foreign key(production_id) references public.productions(id) on delete set null;
  end if;
  if not exists(select 1 from pg_constraint where conname='production_ingredient_usages_production_fk') then
    alter table public.production_ingredient_usages add constraint production_ingredient_usages_production_fk
      foreign key(production_id) references public.productions(id) on delete set null;
  end if;
  if not exists(select 1 from pg_constraint where conname='chat_messages_lot_fk') then
    alter table public.chat_messages add constraint chat_messages_lot_fk
      foreign key(lot_id) references public.lots(id) on delete set null;
  end if;
end $$;

-- Quantità produzione sempre coerenti e non negative.
do $$ begin
  if not exists(select 1 from pg_constraint where conname='productions_quantities_nonnegative') then
    alter table public.productions add constraint productions_quantities_nonnegative
      check(planned_quantity>=0 and produced_quantity>=0 and waste_quantity>=0);
  end if;
end $$;

-- RLS: produzione/lotti/consumi/movimenti solo admin; il cliente legge solo
-- le proprie allocazioni (incluso snapshot storico dopo eliminazione produzione).
alter table public.productions enable row level security;
alter table public.lots enable row level security;
alter table public.lot_allocations enable row level security;
alter table public.production_ingredient_usages enable row level security;
alter table public.stock_movements enable row level security;
alter table public.chat_messages enable row level security;

drop policy if exists productions_admin on public.productions;
create policy productions_admin on public.productions for all
  using(public.is_admin()) with check(public.is_admin());
drop policy if exists lots_admin on public.lots;
create policy lots_admin on public.lots for all
  using(public.is_admin()) with check(public.is_admin());
drop policy if exists lots_client_allocated_read on public.lots;
create policy lots_client_allocated_read on public.lots for select using(exists(
  select 1 from public.lot_allocations a join public.orders o on o.id=a.order_id
  where a.lot_id=lots.id and o.customer_id=public.my_customer_id()));
drop policy if exists allocations_admin on public.lot_allocations;
create policy allocations_admin on public.lot_allocations for all
  using(public.is_admin()) with check(public.is_admin());
drop policy if exists allocations_own_read on public.lot_allocations;
create policy allocations_own_read on public.lot_allocations for select using(exists(
  select 1 from public.orders o where o.id=order_id and o.customer_id=public.my_customer_id()));
drop policy if exists usages_admin on public.production_ingredient_usages;
create policy usages_admin on public.production_ingredient_usages for all
  using(public.is_admin()) with check(public.is_admin());
drop policy if exists stock_admin on public.stock_movements;
create policy stock_admin on public.stock_movements for all
  using(public.is_admin()) with check(public.is_admin());

-- Codice lotto univoco anche dopo eliminazioni/codici già occupati.
create or replace function public.create_lot_for_production()
returns trigger language plpgsql security definer set search_path=public as $$
declare shelf int := 40; seq int := 1; new_code text;
begin
  select coalesce(shelf_life_days,40) into shelf from public.products where id=new.product_id;
  loop
    new_code := 'L-'||to_char(new.production_date,'YYYYMMDD')||'-'||lpad(seq::text,3,'0');
    exit when not exists(select 1 from public.lots where code=new_code);
    seq := seq + 1;
  end loop;
  insert into public.lots(code,product_id,production_id,production_date,expiry_date,quantity_initial,quantity_available,status)
  values(new_code,new.product_id,new.id,new.production_date,new.production_date+shelf,
         new.planned_quantity,0,'da_produrre');
  return new;
end $$;
drop trigger if exists trg_production_lot on public.productions;
create trigger trg_production_lot after insert on public.productions
for each row execute function public.create_lot_for_production();

-- Completamento/ricompletamento senza azzerare le allocazioni già riservate.
create or replace function public.complete_production_lot()
returns trigger language plpgsql security definer set search_path=public as $$
declare allocated int;
begin
  new.updated_at := now();
  if new.status='completata' and old.status is distinct from 'completata' then
    select coalesce(sum(a.quantity),0) into allocated
    from public.lot_allocations a join public.lots l on l.id=a.lot_id
    where l.production_id=new.id;
    update public.lots set quantity_initial=new.produced_quantity,
      quantity_available=greatest(new.produced_quantity-allocated,0),
      status=case when greatest(new.produced_quantity-allocated,0)>0 then 'in_magazzino' else 'esaurito' end
    where production_id=new.id;
  end if;
  return new;
end $$;
drop trigger if exists trg_complete_production on public.productions;
create trigger trg_complete_production before update on public.productions
for each row execute function public.complete_production_lot();

-- Allocazione con snapshot immediato; rimozione sicura anche di snapshot scollegati.
create or replace function public.allocate_lot(p_order_id uuid,p_lot_id uuid,p_quantity int)
returns public.lot_allocations language plpgsql security definer set search_path=public as $$
declare lot public.lots; prod_name text; result public.lot_allocations;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_quantity<=0 then raise exception 'Quantità non valida'; end if;
  select * into lot from public.lots where id=p_lot_id for update;
  if lot.id is null or lot.quantity_available<p_quantity then raise exception 'Giacenza lotto insufficiente'; end if;
  select name into prod_name from public.products where id=lot.product_id;
  insert into public.lot_allocations(
    order_id,lot_id,quantity,lot_code_snapshot,product_id_snapshot,product_name_snapshot,
    production_id_snapshot,production_date_snapshot,expiry_date_snapshot)
  values(p_order_id,p_lot_id,p_quantity,lot.code,lot.product_id,prod_name,
         lot.production_id,lot.production_date,lot.expiry_date)
  on conflict(order_id,lot_id) do update set
    quantity=public.lot_allocations.quantity+excluded.quantity,
    lot_code_snapshot=excluded.lot_code_snapshot,
    product_id_snapshot=excluded.product_id_snapshot,
    product_name_snapshot=excluded.product_name_snapshot,
    production_id_snapshot=excluded.production_id_snapshot,
    production_date_snapshot=excluded.production_date_snapshot,
    expiry_date_snapshot=excluded.expiry_date_snapshot,
    source_deleted_at=null
  returning * into result;
  update public.lots set quantity_available=quantity_available-p_quantity,
    status=case when quantity_available-p_quantity=0 then 'esaurito' else status end
  where id=p_lot_id;
  return result;
end $$;

create or replace function public.remove_lot_allocation(p_allocation_id uuid)
returns void language plpgsql security definer set search_path=public as $$
declare a public.lot_allocations;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into a from public.lot_allocations where id=p_allocation_id for update;
  if a.id is null then return; end if;
  if a.lot_id is not null then
    update public.lots set quantity_available=least(quantity_initial,quantity_available+a.quantity),
      status='in_magazzino' where id=a.lot_id;
  end if;
  delete from public.lot_allocations where id=a.id;
end $$;

-- Modifica sempre consentita all'admin, con sincronizzazione coerente del lotto.
create or replace function public.update_production_admin(
  p_id uuid,p_product_id uuid,p_planned_quantity int,p_produced_quantity int,
  p_waste_quantity int,p_production_date date,p_responsible text,p_status text,p_notes text
) returns public.productions language plpgsql security definer set search_path=public as $$
declare
  old_prod public.productions; result public.productions; lot public.lots;
  shelf int := 40; allocated int := 0; new_initial int; new_available int;
  seq int := 1; new_code text; delta int;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_status not in ('pianificata','in_corso','completata','annullata') then
    raise exception 'Stato produzione non valido';
  end if;
  if coalesce(p_planned_quantity,0)<0 or coalesce(p_produced_quantity,0)<0 or coalesce(p_waste_quantity,0)<0 then
    raise exception 'Le quantità non possono essere negative';
  end if;
  if p_production_date is null then raise exception 'Data produzione obbligatoria'; end if;
  if p_product_id is not null and not exists(select 1 from public.products where id=p_product_id) then
    raise exception 'Prodotto inesistente';
  end if;

  select * into old_prod from public.productions where id=p_id for update;
  if old_prod.id is null then raise exception 'Produzione inesistente'; end if;

  -- Evita che il trigger di completamento lavori su valori intermedi:
  -- aggiorniamo prima i campi, poi sincronizziamo esplicitamente il lotto.
  update public.productions set
    product_id=p_product_id,
    planned_quantity=coalesce(p_planned_quantity,0),
    produced_quantity=coalesce(p_produced_quantity,0),
    waste_quantity=coalesce(p_waste_quantity,0),
    production_date=p_production_date,
    responsible=nullif(trim(coalesce(p_responsible,'')),''),
    status=p_status,
    notes=nullif(trim(coalesce(p_notes,'')),''),
    updated_at=now()
  where id=p_id returning * into result;

  select coalesce(shelf_life_days,40) into shelf from public.products where id=p_product_id;
  select * into lot from public.lots where production_id=p_id order by created_at limit 1 for update;

  if lot.id is null then
    loop
      new_code := 'L-'||to_char(p_production_date,'YYYYMMDD')||'-'||lpad(seq::text,3,'0');
      exit when not exists(select 1 from public.lots where code=new_code);
      seq := seq + 1;
    end loop;
    insert into public.lots(code,product_id,production_id,production_date,expiry_date,quantity_initial,quantity_available,status)
    values(new_code,p_product_id,p_id,p_production_date,p_production_date+shelf,0,0,'da_produrre')
    returning * into lot;
  end if;

  select coalesce(sum(quantity),0) into allocated
  from public.lot_allocations where lot_id=lot.id;

  if p_status='completata' then
    new_initial := coalesce(p_produced_quantity,0);
    new_available := greatest(new_initial-allocated,0);
  else
    -- Le allocazioni restano riservate/storiche, ma nulla è disponibile finché
    -- la produzione non torna completata.
    new_initial := greatest(coalesce(p_planned_quantity,0),allocated);
    new_available := 0;
  end if;

  update public.lots set
    product_id=p_product_id,
    production_date=p_production_date,
    expiry_date=p_production_date+shelf,
    quantity_initial=new_initial,
    quantity_available=new_available,
    status=case
      when p_status<>'completata' then 'da_produrre'
      when new_available>0 then 'in_magazzino'
      else 'esaurito'
    end
  where id=lot.id;

  -- Aggiorna snapshot allocazioni collegate ai dati corretti.
  update public.lot_allocations a set
    lot_code_snapshot=lot.code,
    product_id_snapshot=p_product_id,
    product_name_snapshot=(select name from public.products where id=p_product_id),
    production_id_snapshot=p_id,
    production_date_snapshot=p_production_date,
    expiry_date_snapshot=p_production_date+shelf
  where a.lot_id=lot.id;

  delta := coalesce(p_produced_quantity,0)-coalesce(old_prod.produced_quantity,0);
  if delta<>0 then
    insert into public.stock_movements(item_type,item_id,description,quantity,notes)
    values('base',lot.id,'Rettifica produzione lotto '||lot.code,delta,
      'Modifica amministratore: prodotte da '||old_prod.produced_quantity||' a '||coalesce(p_produced_quantity,0)||
      '; allocate '||allocated||'; disponibili '||new_available||'.');
  end if;

  return result;
end $$;

-- Eliminazione sempre consentita all'admin, atomica e coerente.
create or replace function public.delete_production_admin(p_id uuid)
returns jsonb language plpgsql security definer set search_path=public as $$
declare
  prod public.productions; prod_name text; lot record; usage record;
  lot_codes text := ''; available_total int := 0; allocated_total int := 0;
  delivered_total int := 0; freed_allocations int := 0; kept_allocations int := 0;
  restored_usages int := 0; detached_usages int := 0;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into prod from public.productions where id=p_id for update;
  if prod.id is null then return jsonb_build_object('deleted',false); end if;
  select name into prod_name from public.products where id=prod.product_id;

  select coalesce(string_agg(code,', ' order by code),''),
         coalesce(sum(quantity_available),0)
    into lot_codes,available_total
  from public.lots where production_id=p_id;

  select coalesce(sum(a.quantity),0),
         coalesce(sum(a.quantity) filter (where
           a.delivered=true or o.status in ('consegnato','ritirato') or
           exists(select 1 from public.deliveries d where d.order_id=o.id and d.status in ('consegnata','ritirata'))
         ),0)
    into allocated_total,delivered_total
  from public.lot_allocations a
  join public.lots l on l.id=a.lot_id
  join public.orders o on o.id=a.order_id
  where l.production_id=p_id;

  -- Snapshot completo prima di scollegare/eliminare.
  update public.lot_allocations a set
    lot_code_snapshot=coalesce(a.lot_code_snapshot,l.code),
    product_id_snapshot=coalesce(a.product_id_snapshot,l.product_id),
    product_name_snapshot=coalesce(a.product_name_snapshot,p.name,prod_name),
    production_id_snapshot=coalesce(a.production_id_snapshot,p_id),
    production_date_snapshot=coalesce(a.production_date_snapshot,l.production_date,prod.production_date),
    expiry_date_snapshot=coalesce(a.expiry_date_snapshot,l.expiry_date),
    source_deleted_at=now()
  from public.lots l
  left join public.products p on p.id=l.product_id
  where a.lot_id=l.id and l.production_id=p_id;

  update public.chat_messages m set
    lot_code_snapshot=coalesce(m.lot_code_snapshot,l.code), lot_id=null
  from public.lots l
  where m.lot_id=l.id and l.production_id=p_id;

  -- Conserva solo allocazioni già consegnate/ritirate come storico documenti.
  update public.lot_allocations a set lot_id=null, delivered=true
  from public.lots l, public.orders o
  where a.lot_id=l.id and l.production_id=p_id and a.order_id=o.id
    and (a.delivered=true or o.status in ('consegnato','ritirato') or
         exists(select 1 from public.deliveries d where d.order_id=o.id and d.status in ('consegnata','ritirata')));
  get diagnostics kept_allocations = row_count;

  -- Libera le allocazioni non consegnate: gli ordini andranno riassegnati.
  delete from public.lot_allocations a
  using public.lots l
  where a.lot_id=l.id and l.production_id=p_id;
  get diagnostics freed_allocations = row_count;

  -- Ripristina ingredienti consumati e conserva snapshot storico dei consumi.
  for usage in
    select u.*, il.ingredient_id, il.supplier_lot_code, i.name as ingredient_name, i.unit as ingredient_unit
    from public.production_ingredient_usages u
    left join public.ingredient_lots il on il.id=u.ingredient_lot_id
    left join public.ingredients i on i.id=il.ingredient_id
    where u.production_id=p_id
  loop
    if usage.ingredient_lot_id is not null then
      update public.ingredient_lots
      set quantity_available=quantity_available+usage.quantity_used
      where id=usage.ingredient_lot_id;
      if found then
        restored_usages := restored_usages + 1;
        insert into public.stock_movements(item_type,item_id,description,quantity,notes)
        values('ingrediente',coalesce(usage.ingredient_id,usage.ingredient_id_snapshot),
          'Ripristino ingrediente da eliminazione produzione '||coalesce(lot_codes,''),
          usage.quantity_used,
          'Produzione eliminata dall’amministratore. Ingrediente: '||
          coalesce(usage.ingredient_name,usage.ingredient_name_snapshot,'')||
          '; lotto fornitore: '||coalesce(usage.supplier_lot_code,usage.supplier_lot_code_snapshot,'')||'.');
      end if;
    end if;
    detached_usages := detached_usages + 1;
  end loop;

  update public.production_ingredient_usages set
    production_id_snapshot=coalesce(production_id_snapshot,p_id),
    production_date_snapshot=coalesce(production_date_snapshot,prod.production_date),
    production_product_name_snapshot=coalesce(production_product_name_snapshot,prod_name),
    production_status_snapshot=coalesce(production_status_snapshot,prod.status),
    production_deleted_at=now(),
    source_deleted_at=coalesce(source_deleted_at,now()),
    production_id=null
  where production_id=p_id;

  -- Movimento di magazzino basi per giacenza rimossa.
  for lot in select * from public.lots where production_id=p_id for update loop
    if lot.quantity_available<>0 then
      insert into public.stock_movements(item_type,item_id,description,quantity,notes)
      values('base',lot.id,'Eliminazione produzione lotto '||lot.code,-lot.quantity_available,
        'Produzione eliminata dall’amministratore. Prodotto: '||coalesce(prod_name,'')||
        '; data '||prod.production_date||'; stato '||prod.status||
        '; pianificate '||prod.planned_quantity||'; prodotte '||prod.produced_quantity||
        '; scarti '||prod.waste_quantity||'; allocate '||allocated_total||
        '; consegnate snapshot '||delivered_total||'.');
    end if;
  end loop;

  delete from public.lots where production_id=p_id;
  delete from public.productions where id=p_id;

  return jsonb_build_object(
    'deleted',true,
    'lot_codes',lot_codes,
    'available_removed',available_total,
    'allocated_total',allocated_total,
    'delivered_snapshot_quantity',delivered_total,
    'freed_allocations',freed_allocations,
    'kept_delivered_allocations',kept_allocations,
    'restored_ingredient_usages',restored_usages,
    'detached_ingredient_usages',detached_usages
  );
end $$;

revoke all on function public.allocate_lot(uuid,uuid,int) from public;
revoke all on function public.remove_lot_allocation(uuid) from public;
revoke all on function public.update_production_admin(uuid,uuid,int,int,int,date,text,text,text) from public;
revoke all on function public.delete_production_admin(uuid) from public;
grant execute on function public.allocate_lot(uuid,uuid,int) to authenticated;
grant execute on function public.remove_lot_allocation(uuid) to authenticated;
grant execute on function public.update_production_admin(uuid,uuid,int,int,int,date,text,text,text) to authenticated;
grant execute on function public.delete_production_admin(uuid) to authenticated;

commit;

-- Prezzi/sconti personalizzati per cliente e prodotto (migrazione 20261227)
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

-- ============================================================
-- Audit e migliorie operative 2026-12-27
-- (contenuto equivalente alla migrazione 20261227_audit_migliorie.sql)
-- ============================================================
-- Gestionale Menja i Mut — audit e migliorie operative
-- Idempotente: può essere rieseguito. Non cancella dati esistenti.
-- Eseguire in Supabase Dashboard > SQL Editor dopo le migrazioni precedenti.
begin;

-- Dati dichiarati in registrazione e copiati nella scheda cliente all'approvazione.
alter table public.profiles add column if not exists phone text;
alter table public.profiles add column if not exists delivery_address text;
alter table public.profiles add column if not exists vat_number text;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles(id,email,full_name,phone,delivery_address,vat_number,role,customer_type,approved)
  values(
    new.id,new.email,coalesce(new.raw_user_meta_data->>'full_name',''),
    nullif(new.raw_user_meta_data->>'phone',''),
    nullif(new.raw_user_meta_data->>'delivery_address',''),
    nullif(new.raw_user_meta_data->>'vat_number',''),
    'cliente',nullif(new.raw_user_meta_data->>'customer_type',''),false
  )
  on conflict(id) do update set
    email=excluded.email,
    full_name=coalesce(nullif(public.profiles.full_name,''),excluded.full_name),
    phone=coalesce(public.profiles.phone,excluded.phone),
    delivery_address=coalesce(public.profiles.delivery_address,excluded.delivery_address),
    vat_number=coalesce(public.profiles.vat_number,excluded.vat_number);
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

-- Approvazione con prezzo: copia anche indirizzo e P. IVA/CF dichiarati.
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
    insert into public.customers(name,type,email,phone,delivery_address,vat_number,active)
    values(
      coalesce(nullif(profile_row.full_name,''),profile_row.email),customer_type,profile_row.email,
      coalesce(profile_row.phone,''),coalesce(profile_row.delivery_address,''),
      coalesce(profile_row.vat_number,''),true
    )
    returning * into customer_row;
  else
    update public.customers
    set name = coalesce(nullif(profile_row.full_name,''),name),
        type = customer_type,
        phone = coalesce(nullif(profile_row.phone,''),phone),
        delivery_address = coalesce(nullif(profile_row.delivery_address,''),delivery_address),
        vat_number = coalesce(nullif(profile_row.vat_number,''),vat_number),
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

-- Ordine atomico: ordine + riga + consegna/ritiro + notifica admin in una transazione.
-- Il prezzo viene imposto dai trigger esistenti (listino o prezzo personalizzato).
create or replace function public.create_order_atomic(
  p_customer_id uuid,
  p_product_id uuid,
  p_quantity int,
  p_requested_date date,
  p_time_slot text default null,
  p_fulfillment text default null,
  p_address text default null,
  p_notes text default null
)
returns public.orders
language plpgsql
security definer
set search_path = public
as $$
declare
  customer_row public.customers;
  product_row public.products;
  order_row public.orders;
  final_fulfillment text;
begin
  if auth.uid() is null or not public.is_approved() then
    raise exception 'Account non approvato';
  end if;
  select * into customer_row from public.customers where id=p_customer_id and active=true;
  if customer_row.id is null then raise exception 'Cliente inesistente o disattivato'; end if;
  if not public.is_admin() and customer_row.id <> public.my_customer_id() then
    raise exception 'Puoi ordinare solo per la tua area cliente';
  end if;
  select * into product_row from public.products where id=p_product_id and active=true;
  if product_row.id is null then raise exception 'Prodotto non disponibile'; end if;
  if p_quantity is null or p_quantity < 1 then raise exception 'Quantità non valida'; end if;
  if customer_row.type='azienda' and p_quantity < 50 then
    raise exception 'Ordine minimo aziende: 50 basi';
  end if;
  if p_requested_date is null or p_requested_date < current_date then
    raise exception 'La data richiesta non può essere passata';
  end if;

  final_fulfillment := coalesce(nullif(p_fulfillment,''),
    case when customer_row.type='azienda' then 'consegna' else 'ritiro' end);
  if final_fulfillment not in ('consegna','ritiro') then
    raise exception 'Modalità non valida';
  end if;
  if not public.is_admin() and customer_row.type='privato' and final_fulfillment <> 'ritiro' then
    raise exception 'I privati possono solo ritirare';
  end if;
  if customer_row.type='azienda' and final_fulfillment='consegna'
     and coalesce(nullif(trim(coalesce(p_address,'')),''),nullif(trim(coalesce(customer_row.delivery_address,'')),''),nullif(trim(coalesce(customer_row.address,'')),'') ) is null then
    raise exception 'Inserisci indirizzo di consegna';
  end if;

  insert into public.orders(
    customer_id,status,fulfillment,requested_date,time_slot,address,notes,created_by
  ) values (
    customer_row.id,'nuovo',final_fulfillment,p_requested_date,
    nullif(trim(coalesce(p_time_slot,'')),''),
    coalesce(nullif(trim(coalesce(p_address,'')),''),customer_row.delivery_address,customer_row.address,''),
    nullif(trim(coalesce(p_notes,'')),''),auth.uid()
  ) returning * into order_row;

  insert into public.order_items(order_id,product_id,product_name,quantity,unit_price,vat_rate)
  values(order_row.id,product_row.id,product_row.name,p_quantity,0,0);

  -- Il trigger create_delivery_for_order crea già consegna/ritiro.
  -- Qui la sincronizziamo senza duplicarla.
  update public.deliveries
  set scheduled_date=p_requested_date,
      time_slot=nullif(trim(coalesce(p_time_slot,'')),''),
      address=order_row.address
  where order_id=order_row.id;
  if not found then
    insert into public.deliveries(order_id,customer_id,scheduled_date,time_slot,address,status)
    values(order_row.id,customer_row.id,p_requested_date,order_row.time_slot,order_row.address,'da_preparare');
  end if;

  if not public.is_admin() then
    insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
    values('admin',customer_row.id,'Nuovo ordine',
      customer_row.name || ': ' || p_quantity || ' basi','orders');
  end if;

  select * into order_row from public.orders where id=order_row.id;
  return order_row;
end $$;
revoke all on function public.create_order_atomic(uuid,uuid,int,date,text,text,text,text) from public;
grant execute on function public.create_order_atomic(uuid,uuid,int,date,text,text,text,text) to authenticated;

-- Notifica chat atomica e senza duplicati per lo stesso messaggio.
alter table public.notifications add column if not exists source_message_id uuid
  references public.chat_messages(id) on delete cascade;
create unique index if not exists idx_notifications_source_message
  on public.notifications(source_message_id) where source_message_id is not null;

create or replace function public.notify_chat_message()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  insert into public.notifications(
    recipient_role,recipient_customer_id,title,body,link_section,source_message_id
  ) values (
    case when new.sender_role='admin' then 'cliente' else 'admin' end,
    new.customer_id,
    case when new.sender_role='admin' then 'Nuovo messaggio' else 'Nuovo messaggio cliente' end,
    left(new.body,500),'chat',new.id
  )
  on conflict(source_message_id) where source_message_id is not null do nothing;
  return new;
end $$;
drop trigger if exists trg_notify_chat_message on public.chat_messages;
create trigger trg_notify_chat_message after insert on public.chat_messages
for each row execute function public.notify_chat_message();

-- Notifica al cliente quando l'admin cambia stato ordine.
create or replace function public.notify_order_status_change()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if old.status is distinct from new.status then
    insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
    values('cliente',new.customer_id,'Ordine aggiornato',
      'Il tuo ordine è ora: ' || replace(new.status,'_',' ') || '.','orders');
  end if;
  return new;
end $$;
drop trigger if exists trg_notify_order_status_change on public.orders;
create trigger trg_notify_order_status_change after update of status on public.orders
for each row execute function public.notify_order_status_change();

-- Codice lotto produzione senza race tra inserimenti contemporanei.
create or replace function public.create_lot_for_production()
returns trigger language plpgsql security definer set search_path = public as $$
declare shelf int := 40; seq int;
begin
  perform pg_advisory_xact_lock(hashtext('menja-lot-' || new.production_date::text));
  select coalesce(shelf_life_days,40) into shelf from public.products where id=new.product_id;
  select count(*)+1 into seq from public.lots where production_date=new.production_date;
  while exists(
    select 1 from public.lots
    where code='L-'||to_char(new.production_date,'YYYYMMDD')||'-'||lpad(seq::text,3,'0')
  ) loop
    seq := seq + 1;
  end loop;
  insert into public.lots(code,product_id,production_id,production_date,expiry_date,quantity_initial,quantity_available,status)
  values('L-'||to_char(new.production_date,'YYYYMMDD')||'-'||lpad(seq::text,3,'0'),
         new.product_id,new.id,new.production_date,new.production_date+shelf,
         new.planned_quantity,0,'da_produrre');
  return new;
end $$;

-- Indici per liste recenti, dashboard e relazioni frequenti.
create index if not exists idx_orders_created_at on public.orders(created_at desc);
create index if not exists idx_order_items_order on public.order_items(order_id);
create index if not exists idx_deliveries_order on public.deliveries(order_id);
create index if not exists idx_invoices_order on public.invoices(order_id);
create index if not exists idx_payments_customer_paid on public.payments(customer_id,paid_at desc);
create index if not exists idx_productions_date on public.productions(production_date desc);
create index if not exists idx_lots_production on public.lots(production_id);
create index if not exists idx_allocations_order on public.lot_allocations(order_id);
create index if not exists idx_allocations_lot on public.lot_allocations(lot_id);
create index if not exists idx_usages_production on public.production_ingredient_usages(production_id);
create index if not exists idx_stock_movements_movement_date on public.stock_movements(movement_date desc);
create index if not exists idx_haccp_days_day on public.haccp_days(day desc);
create index if not exists idx_haccp_checks_day on public.haccp_checks(day_id);
create index if not exists idx_notifications_created on public.notifications(created_at desc);

-- Una sola consegna/ritiro per ordine, solo se i dati esistenti lo consentono.
do $$
begin
  if not exists(
    select 1 from public.deliveries group by order_id having count(*) > 1
  ) then
    create unique index if not exists idx_deliveries_one_per_order
      on public.deliveries(order_id);
  else
    raise notice 'Indice unico consegne non creato: esistono ordini con più consegne da verificare.';
  end if;

  if not exists(
    select 1 from public.haccp_days group by day having count(*) > 1
  ) then
    create unique index if not exists idx_haccp_days_one_per_day
      on public.haccp_days(day);
  else
    raise notice 'Indice unico HACCP giorno non creato: esistono giornate duplicate da verificare.';
  end if;

  if not exists(
    select 1 from public.haccp_checks group by day_id,item_id having count(*) > 1
  ) then
    create unique index if not exists idx_haccp_checks_one_per_item
      on public.haccp_checks(day_id,item_id);
  else
    raise notice 'Indice unico HACCP controlli non creato: esistono controlli duplicati da verificare.';
  end if;
end $$;

commit;

-- ===== Audit sicurezza 2026-12-27: hardening RLS/RPC (idempotente) =====
-- 1) Funzioni interne: revoca EXECUTE anche ad anon/authenticated (il revoke da public non basta in Supabase).
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname in ('fidelity_add_points','fidelity_consume_points','fidelity_ensure_account',
      'award_fidelity_for_order','expire_fidelity_points_internal','snapshot_and_detach_ingredient_lot',
      'customer_effective_unit_price','handle_new_user','guard_chat_client_update','guard_notification_client_update',
      'validate_order_business_rules','validate_order_item_price','notify_chat_message','notify_order_status_change',
      'create_lot_for_production','create_delivery_for_order','complete_production_lot')
  loop execute format('revoke all on function %s from public, anon, authenticated', f.sig); end loop;
  -- RPC applicative: mai anonimi (restano ad authenticated, con controllo is_admin()/proprietà interno).
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname not in ('fidelity_add_points','fidelity_consume_points','fidelity_ensure_account',
      'award_fidelity_for_order','expire_fidelity_points_internal','snapshot_and_detach_ingredient_lot','customer_effective_unit_price')
  loop execute format('revoke all on function %s from public, anon', f.sig); end loop;
end $$;

-- 2) Ordini cliente solo tramite create_order_atomic (niente insert diretto bypass).
drop policy if exists orders_own_insert on public.orders;
drop policy if exists order_items_own_insert on public.order_items;

-- 3) Notifiche: il cliente vede/marca solo le proprie (recipient_role='cliente'); niente insert cliente (solo trigger/RPC).
drop policy if exists notifications_client_to_admin on public.notifications;
drop policy if exists notifications_own_read on public.notifications;
create policy notifications_own_read on public.notifications for select
  using (recipient_role='cliente' and recipient_customer_id=public.my_customer_id());
drop policy if exists notifications_own_update on public.notifications;
create policy notifications_own_update on public.notifications for update
  using (recipient_role='cliente' and recipient_customer_id=public.my_customer_id())
  with check (recipient_role='cliente' and recipient_customer_id=public.my_customer_id());

-- 4) Annullamento cliente nuovo->annullato consentito dal trigger regole; cliente disattivato bloccato.
create or replace function public.validate_order_business_rules()
returns trigger language plpgsql security definer set search_path=public as $$
declare ctype text; cactive boolean;
begin
  select type, active into ctype, cactive from public.customers where id=new.customer_id;
  if ctype is null then raise exception 'Cliente inesistente'; end if;
  if not public.is_admin() then
    if not coalesce(cactive,true) then raise exception 'Account cliente disattivato'; end if;
    if ctype='privato' and new.fulfillment<>'ritiro' then raise exception 'I privati possono solo ritirare'; end if;
    if tg_op='INSERT' and new.status<>'nuovo' then raise exception 'Un nuovo ordine cliente deve partire come nuovo'; end if;
    if tg_op='UPDATE' and not (old.status='nuovo' and new.status='annullato') then
      raise exception 'Puoi annullare solo un ordine ancora nuovo';
    end if;
  end if;
  new.updated_at=now();
  return new;
end $$;
drop trigger if exists trg_validate_order_rules on public.orders;
create trigger trg_validate_order_rules before insert or update on public.orders
for each row execute function public.validate_order_business_rules();

-- All'annullamento: libera allocazioni (ripristina giacenza) e chiude la consegna/ritiro.
create or replace function public.release_order_on_cancel()
returns trigger language plpgsql security definer set search_path=public as $$
declare a record;
begin
  if old.status<>'annullato' and new.status='annullato' then
    for a in select * from public.lot_allocations where order_id=new.id and lot_id is not null loop
      update public.lots set quantity_available=least(quantity_initial,quantity_available+a.quantity),
        status=case when status='esaurito' then 'in_magazzino' else status end where id=a.lot_id;
    end loop;
    delete from public.lot_allocations where order_id=new.id;
    update public.deliveries set status='fallita' where order_id=new.id and status in ('da_preparare','in_consegna');
  end if;
  return new;
end $$;
drop trigger if exists trg_release_order_on_cancel on public.orders;
create trigger trg_release_order_on_cancel after update of status on public.orders
for each row execute function public.release_order_on_cancel();
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='release_order_on_cancel'
  loop execute format('revoke all on function %s from public, anon, authenticated', f.sig); end loop;
end $$;

-- 5) Allocazioni lotti coerenti: lotto in magazzino, non scaduto, stesso prodotto, non oltre ordinato, ordine attivo.
create or replace function public.allocate_lot(p_order_id uuid,p_lot_id uuid,p_quantity int)
returns public.lot_allocations language plpgsql security definer set search_path=public as $$
declare lot public.lots; prod_name text; result public.lot_allocations;
  ord_status text; ordered_qty int; allocated_qty int;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_quantity<=0 then raise exception 'Quantità non valida'; end if;
  select status into ord_status from public.orders where id=p_order_id;
  if ord_status is null then raise exception 'Ordine inesistente'; end if;
  if ord_status in ('annullato','consegnato','ritirato') then raise exception 'Ordine chiuso: allocazione non consentita'; end if;
  select * into lot from public.lots where id=p_lot_id for update;
  if lot.id is null then raise exception 'Lotto inesistente'; end if;
  if lot.status<>'in_magazzino' then raise exception 'Lotto non disponibile (stato: %)', lot.status; end if;
  if lot.expiry_date is not null and lot.expiry_date<current_date then raise exception 'Lotto scaduto'; end if;
  if lot.quantity_available<p_quantity then raise exception 'Giacenza lotto insufficiente'; end if;
  select coalesce(sum(quantity),0) into ordered_qty from public.order_items
    where order_id=p_order_id and product_id=lot.product_id;
  if ordered_qty=0 then raise exception 'Il lotto è di un prodotto diverso da quello ordinato'; end if;
  select coalesce(sum(quantity),0) into allocated_qty from public.lot_allocations where order_id=p_order_id;
  if allocated_qty+p_quantity> (select coalesce(sum(quantity),0) from public.order_items where order_id=p_order_id) then
    raise exception 'Allocazione oltre la quantità ordinata';
  end if;
  select name into prod_name from public.products where id=lot.product_id;
  insert into public.lot_allocations(
    order_id,lot_id,quantity,lot_code_snapshot,product_id_snapshot,product_name_snapshot,
    production_id_snapshot,production_date_snapshot,expiry_date_snapshot)
  values(p_order_id,p_lot_id,p_quantity,lot.code,lot.product_id,prod_name,
         lot.production_id,lot.production_date,lot.expiry_date)
  on conflict(order_id,lot_id) do update set
    quantity=public.lot_allocations.quantity+excluded.quantity,
    lot_code_snapshot=excluded.lot_code_snapshot,
    product_id_snapshot=excluded.product_id_snapshot,
    product_name_snapshot=excluded.product_name_snapshot,
    production_id_snapshot=excluded.production_id_snapshot,
    production_date_snapshot=excluded.production_date_snapshot,
    expiry_date_snapshot=excluded.expiry_date_snapshot,
    source_deleted_at=null
  returning * into result;
  update public.lots set quantity_available=quantity_available-p_quantity,
    status=case when quantity_available-p_quantity=0 then 'esaurito' else status end
  where id=p_lot_id;
  return result;
end $$;
revoke all on function public.allocate_lot(uuid,uuid,int) from public, anon;
grant execute on function public.allocate_lot(uuid,uuid,int) to authenticated;

create or replace function public.remove_lot_allocation(p_allocation_id uuid)
returns void language plpgsql security definer set search_path=public as $$
declare a public.lot_allocations; ord_status text;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into a from public.lot_allocations where id=p_allocation_id for update;
  if a.id is null then return; end if;
  select status into ord_status from public.orders where id=a.order_id;
  if ord_status in ('consegnato','ritirato') then
    raise exception 'Allocazione già consegnata/ritirata: rimozione non consentita';
  end if;
  if a.lot_id is not null then
    update public.lots set quantity_available=least(quantity_initial,quantity_available+a.quantity),
      status=case when status='esaurito' then 'in_magazzino' else status end where id=a.lot_id;
  end if;
  delete from public.lot_allocations where id=a.id;
end $$;
revoke all on function public.remove_lot_allocation(uuid) from public, anon;
grant execute on function public.remove_lot_allocation(uuid) to authenticated;

-- 6) Pagamenti coerenti con la fattura; fattura annullata non pagabile.
create or replace function public.register_invoice_payment(p_invoice_id uuid,p_customer_id uuid,p_amount numeric,p_method text,p_paid_at date,p_notes text)
returns public.payments language plpgsql security definer set search_path=public as $$
declare inv public.invoices; result public.payments; new_paid numeric;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_amount<=0 then raise exception 'Importo non valido'; end if;
  if p_invoice_id is not null then
    select * into inv from public.invoices where id=p_invoice_id for update;
    if inv.id is null then raise exception 'Fattura inesistente'; end if;
    if inv.status='annullata' then raise exception 'Fattura annullata: pagamento non consentito'; end if;
    if p_customer_id is not null and inv.customer_id is distinct from p_customer_id then
      raise exception 'Il cliente non corrisponde alla fattura';
    end if;
    p_customer_id := inv.customer_id;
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
revoke all on function public.register_invoice_payment(uuid,uuid,numeric,text,date,text) from public, anon;
grant execute on function public.register_invoice_payment(uuid,uuid,numeric,text,date,text) to authenticated;

-- Unicità fattura per ordine (solo se dati puliti, altrimenti notice senza bloccare).
do $$ begin
  if not exists(select 1 from public.invoices where order_id is not null group by order_id having count(*)>1) then
    create unique index if not exists uq_invoices_order on public.invoices(order_id) where order_id is not null;
  else raise notice 'Fatture duplicate per ordine: indice unico non creato, pulizia manuale necessaria'; end if;
end $$;

-- 7) Chat: guard whitelist (cliente modifica solo read_at) + lunghezza corpo.
create or replace function public.guard_chat_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() and (
    new.body is distinct from old.body or new.customer_id is distinct from old.customer_id or
    new.sender_role is distinct from old.sender_role or new.sender_profile_id is distinct from old.sender_profile_id or
    new.order_id is distinct from old.order_id or new.lot_id is distinct from old.lot_id or
    new.created_at is distinct from old.created_at) then
    raise exception 'Modifica messaggio non consentita';
  end if;
  return new;
end $$;
create or replace function public.guard_notification_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() and (
    new.title is distinct from old.title or new.body is distinct from old.body or
    new.recipient_customer_id is distinct from old.recipient_customer_id or
    new.recipient_role is distinct from old.recipient_role or
    new.link_section is distinct from old.link_section or new.created_at is distinct from old.created_at) then
    raise exception 'Modifica notifica non consentita';
  end if;
  return new;
end $$;
do $$ begin
  if not exists(select 1 from pg_constraint where conname='chat_messages_body_len') then
    alter table public.chat_messages add constraint chat_messages_body_len
      check (char_length(body) between 1 and 2000) not valid;
  end if;
end $$;


-- ===== Web Push reali 2026-12-27 =====
-- Gestionale Menja i Mut — Web Push reali ad app chiusa
-- Idempotente. Non contiene chiavi private o segreti.
-- Prima/dopo questa migrazione: deployare Edge Function send-push e inserire
-- nei secrets Supabase VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT,
-- PUSH_WEBHOOK_SECRET. In Vault servono push_function_url e push_webhook_secret.
begin;

create extension if not exists pg_net with schema extensions;

create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  endpoint text unique not null,
  subscription jsonb not null,
  created_at timestamptz not null default now()
);
alter table public.push_subscriptions
  add column if not exists customer_id uuid references public.customers(id) on delete set null,
  add column if not exists user_agent text,
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists last_success_at timestamptz;

create index if not exists idx_push_subscriptions_profile
  on public.push_subscriptions(profile_id);
create index if not exists idx_push_subscriptions_customer
  on public.push_subscriptions(customer_id);

alter table public.push_subscriptions enable row level security;
drop policy if exists push_own on public.push_subscriptions;
create policy push_own on public.push_subscriptions for all
  using (profile_id = auth.uid())
  with check (profile_id = auth.uid());

-- Collega in modo sicuro la subscription del dispositivo all'account corrente.
-- Serve anche quando sullo stesso telefono si cambia account: l'endpoint viene
-- riassegnato solo all'utente autenticato che dimostra di possederlo dal browser.
create or replace function public.claim_push_subscription(
  p_endpoint text,
  p_subscription jsonb,
  p_user_agent text default null
)
returns public.push_subscriptions
language plpgsql
security definer
set search_path = public
as $$
declare
  profile_row public.profiles;
  result public.push_subscriptions;
begin
  if auth.uid() is null then raise exception 'Accesso richiesto'; end if;
  if p_endpoint is null or p_endpoint !~ '^https://' or length(p_endpoint) > 2000 then
    raise exception 'Endpoint push non valido';
  end if;
  if p_subscription is null
     or p_subscription->>'endpoint' is distinct from p_endpoint
     or coalesce(p_subscription->'keys'->>'p256dh','') = ''
     or coalesce(p_subscription->'keys'->>'auth','') = '' then
    raise exception 'Subscription push non valida';
  end if;

  select * into profile_row from public.profiles where id = auth.uid();
  if profile_row.id is null then raise exception 'Profilo inesistente'; end if;

  insert into public.push_subscriptions(
    profile_id, customer_id, endpoint, subscription, user_agent, updated_at
  ) values (
    profile_row.id, profile_row.customer_id, p_endpoint, p_subscription,
    left(p_user_agent, 300), now()
  )
  on conflict(endpoint) do update set
    profile_id = excluded.profile_id,
    customer_id = excluded.customer_id,
    subscription = excluded.subscription,
    user_agent = excluded.user_agent,
    updated_at = now()
  returning * into result;

  return result;
end $$;
revoke all on function public.claim_push_subscription(text,jsonb,text) from public, anon;
grant execute on function public.claim_push_subscription(text,jsonb,text) to authenticated;

-- Nuova registrazione: avvisa l'admin in-app e, tramite trigger sotto, via push.
create or replace function public.notify_admin_new_registration()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.role = 'cliente' and coalesce(new.approved,false) = false then
    insert into public.notifications(recipient_role, recipient_customer_id, title, body, link_section)
    values(
      'admin', null, 'Nuova registrazione da approvare',
      coalesce(nullif(new.full_name,''), new.email) || ' si è registrato.',
      'approvals'
    );
  end if;
  return new;
end $$;
drop trigger if exists trg_notify_admin_new_registration on public.profiles;
create trigger trg_notify_admin_new_registration
after insert on public.profiles
for each row execute function public.notify_admin_new_registration();
revoke all on function public.notify_admin_new_registration() from public, anon, authenticated;

-- Ogni notifica in-app (nuovo ordine, chat, approvazione account, cambio stato,
-- nuova registrazione) chiama l'Edge Function. URL e segreto stanno in Vault,
-- mai nel repository. Se Vault non è ancora configurato, la notifica in-app
-- viene comunque salvata e la push semplicemente non parte.
create or replace function public.dispatch_push_notification()
returns trigger
language plpgsql
security definer
set search_path = public, extensions, vault, net
as $$
declare
  function_url text;
  webhook_secret text;
begin
  begin
    select decrypted_secret into function_url
    from vault.decrypted_secrets where name = 'push_function_url';
    select decrypted_secret into webhook_secret
    from vault.decrypted_secrets where name = 'push_webhook_secret';

    if function_url is null or webhook_secret is null then
      return new;
    end if;

    perform net.http_post(
      url := function_url,
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-push-webhook-secret', webhook_secret
      ),
      body := jsonb_build_object('notification_id', new.id),
      timeout_milliseconds := 5000
    );
  exception when others then
    -- La push non deve mai bloccare ordini, chat o approvazioni.
    return new;
  end;
  return new;
end $$;
drop trigger if exists trg_dispatch_push_notification on public.notifications;
create trigger trg_dispatch_push_notification
after insert on public.notifications
for each row execute function public.dispatch_push_notification();
revoke all on function public.dispatch_push_notification() from public, anon, authenticated;

commit;

-- Gestionale Menja i Mut — area Fornitori completa
-- Idempotente: può essere rieseguita. Non cancella dati esistenti.
-- Crea i fornitori dai nomi già presenti negli ingredienti e li collega.
begin;

create table if not exists public.suppliers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  contact_name text,
  phone text,
  whatsapp text,
  email text,
  website text,
  address text,
  city text,
  postal_code text,
  province text,
  vat_number text,
  fiscal_code text,
  sdi_code text,
  pec text,
  iban text,
  payment_notes text,
  delivery_times text,
  minimum_order numeric(12,2),
  notes text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint suppliers_name_not_blank check (length(trim(name)) > 0),
  constraint suppliers_minimum_order_nonnegative
    check (minimum_order is null or minimum_order >= 0)
);

-- Colonne aggiuntive se la tabella esisteva già in una forma parziale.
alter table public.suppliers
  add column if not exists contact_name text,
  add column if not exists phone text,
  add column if not exists whatsapp text,
  add column if not exists email text,
  add column if not exists website text,
  add column if not exists address text,
  add column if not exists city text,
  add column if not exists postal_code text,
  add column if not exists province text,
  add column if not exists vat_number text,
  add column if not exists fiscal_code text,
  add column if not exists sdi_code text,
  add column if not exists pec text,
  add column if not exists iban text,
  add column if not exists payment_notes text,
  add column if not exists delivery_times text,
  add column if not exists minimum_order numeric(12,2),
  add column if not exists notes text,
  add column if not exists active boolean not null default true,
  add column if not exists created_at timestamptz not null default now(),
  add column if not exists updated_at timestamptz not null default now();

alter table public.ingredients
  add column if not exists supplier_id uuid references public.suppliers(id) on delete set null;

create index if not exists idx_suppliers_name on public.suppliers(lower(trim(name)));
create index if not exists idx_suppliers_active_name on public.suppliers(active, lower(trim(name)));
create index if not exists idx_ingredients_supplier_id on public.ingredients(supplier_id);

-- Nome fornitore univoco senza distinzione maiuscole/spazi, solo se i dati
-- esistenti non contengono già duplicati da verificare manualmente.
do $$
begin
  if not exists (
    select 1 from public.suppliers
    group by lower(trim(name)) having count(*) > 1
  ) then
    create unique index if not exists uq_suppliers_name_normalized
      on public.suppliers(lower(trim(name)));
  else
    raise notice 'Fornitori con nome duplicato: indice unico non creato, verificare manualmente.';
  end if;
end $$;

alter table public.suppliers enable row level security;
drop policy if exists suppliers_admin on public.suppliers;
create policy suppliers_admin on public.suppliers
  for all using (public.is_admin()) with check (public.is_admin());
-- Nessuna policy cliente: dati fornitori, IBAN e contatti sono solo admin.

create or replace function public.set_suppliers_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.name := trim(new.name);
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists trg_suppliers_updated_at on public.suppliers;
create trigger trg_suppliers_updated_at
before insert or update on public.suppliers
for each row execute function public.set_suppliers_updated_at();

-- Se il fornitore viene rinominato, il nome leggibile sugli ingredienti
-- collegati resta allineato. Il collegamento supplier_id non cambia.
create or replace function public.sync_ingredient_supplier_name()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.name is distinct from old.name then
    update public.ingredients
    set supplier = new.name
    where supplier_id = new.id;
  end if;
  return new;
end $$;

drop trigger if exists trg_sync_ingredient_supplier_name on public.suppliers;
create trigger trg_sync_ingredient_supplier_name
after update of name on public.suppliers
for each row execute function public.sync_ingredient_supplier_name();

revoke all on function public.set_suppliers_updated_at() from public, anon, authenticated;
revoke all on function public.sync_ingredient_supplier_name() from public, anon, authenticated;

-- Popola l'anagrafica dai nomi fornitore già scritti negli ingredienti.
insert into public.suppliers(name)
select distinct trim(i.supplier)
from public.ingredients i
where nullif(trim(coalesce(i.supplier, '')), '') is not null
  and not exists (
    select 1 from public.suppliers s
    where lower(trim(s.name)) = lower(trim(i.supplier))
  );

-- Collega gli ingredienti esistenti senza perdere il nome già salvato.
update public.ingredients i
set supplier_id = s.id,
    supplier = s.name
from public.suppliers s
where i.supplier_id is null
  and nullif(trim(coalesce(i.supplier, '')), '') is not null
  and lower(trim(s.name)) = lower(trim(i.supplier));

commit;
