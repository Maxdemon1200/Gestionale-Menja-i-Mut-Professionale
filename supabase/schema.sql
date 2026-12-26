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
