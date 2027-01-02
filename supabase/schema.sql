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
  notes text, selected_ingredients jsonb, created_at timestamptz not null default now()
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
  v_customer_type text;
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
  v_customer_type := coalesce(profile_row.customer_type, 'privato');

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
    values(coalesce(nullif(profile_row.full_name,''),profile_row.email),v_customer_type,profile_row.email,coalesce(profile_row.phone,''),true)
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
  v_customer_type text;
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
  v_customer_type := coalesce(profile_row.customer_type, 'privato');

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
  effective_time_slot text;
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
  if customer_row.type='privato' and p_quantity < 2 then
    raise exception 'Ordine minimo privati: 2 basi. Non è possibile ordinare 1 sola base.';
  end if;
  if p_requested_date is null or p_requested_date < current_date then
    raise exception 'La data richiesta non può essere passata';
  end if;

  effective_time_slot := case when public.is_admin() then nullif(trim(coalesce(p_time_slot,'')),'') else null end;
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
    effective_time_slot,
    coalesce(nullif(trim(coalesce(p_address,'')),''),customer_row.delivery_address,customer_row.address,''),
    nullif(trim(coalesce(p_notes,'')),''),auth.uid()
  ) returning * into order_row;

  insert into public.order_items(order_id,product_id,product_name,quantity,unit_price,vat_rate)
  values(order_row.id,product_row.id,product_row.name,p_quantity,0,0);

  -- Il trigger create_delivery_for_order crea già consegna/ritiro.
  -- Qui la sincronizziamo senza duplicarla.
  update public.deliveries
  set scheduled_date=p_requested_date,
      time_slot=effective_time_slot,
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

-- Migrazione 20261227_menja_club: Menja Club solo privati
-- Gestionale Menja i Mut — Menja Club esclusivamente per clienti privati
-- Idempotente: può essere rieseguita. Non cancella dati esistenti.
-- Eseguire in Supabase Dashboard > SQL Editor dopo le migrazioni Fidelity/audit/push.
-- Regola fondamentale: aziende mai ammesse (UI, RLS, RPC e trigger database).
begin;

alter table public.customers add column if not exists birth_date date;
do $$ begin
  if not exists(select 1 from pg_constraint where conname='customers_birth_date_valid') then
    alter table public.customers add constraint customers_birth_date_valid
      check (birth_date is null or (birth_date >= date '1900-01-01' and birth_date <= current_date));
  end if;
end $$;

alter table public.fidelity_settings
  add column if not exists menja_club_enabled boolean not null default true,
  add column if not exists menja_club_price numeric(10,2) not null default 10.00,
  add column if not exists menja_club_double_points_days int not null default 30,
  add column if not exists menja_club_points_multiplier numeric(6,2) not null default 2.00,
  add column if not exists menja_club_membership_days int not null default 365,
  add column if not exists menja_club_welcome_voucher_days int not null default 90,
  add column if not exists menja_club_birthday_voucher_days int not null default 30;

update public.fidelity_settings set
  menja_club_enabled = coalesce(menja_club_enabled,true),
  menja_club_price = coalesce(menja_club_price,10.00),
  menja_club_double_points_days = coalesce(menja_club_double_points_days,30),
  menja_club_points_multiplier = coalesce(menja_club_points_multiplier,2.00),
  menja_club_membership_days = coalesce(menja_club_membership_days,365),
  menja_club_welcome_voucher_days = coalesce(menja_club_welcome_voucher_days,90),
  menja_club_birthday_voucher_days = coalesce(menja_club_birthday_voucher_days,30)
where id = 1;

do $$ begin
  if not exists(select 1 from pg_constraint where conname='fidelity_settings_menja_club_valid') then
    alter table public.fidelity_settings add constraint fidelity_settings_menja_club_valid check (
      menja_club_price >= 0
      and menja_club_double_points_days > 0
      and menja_club_points_multiplier >= 1
      and menja_club_membership_days > 0
      and menja_club_welcome_voucher_days > 0
      and menja_club_birthday_voucher_days > 0
    );
  end if;
end $$;

create table if not exists public.menja_club_memberships (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id) on delete cascade,
  status text not null default 'requested'
    check (status in ('requested','active','expired','rejected','cancelled')),
  requested_at timestamptz not null default now(),
  activated_at timestamptz,
  expires_at timestamptz,
  double_points_until timestamptz,
  price_snapshot numeric(10,2) not null default 10.00 check (price_snapshot >= 0),
  price_paid numeric(10,2) check (price_paid is null or price_paid >= 0),
  payment_method text,
  invoice_id uuid references public.invoices(id) on delete set null,
  payment_id uuid references public.payments(id) on delete set null,
  double_points_days_snapshot int not null default 30 check (double_points_days_snapshot > 0),
  points_multiplier_snapshot numeric(6,2) not null default 2.00 check (points_multiplier_snapshot >= 1),
  membership_days_snapshot int not null default 365 check (membership_days_snapshot > 0),
  welcome_voucher_days_snapshot int not null default 90 check (welcome_voucher_days_snapshot > 0),
  birthday_voucher_days_snapshot int not null default 30 check (birthday_voucher_days_snapshot > 0),
  preview_access boolean not null default false,
  request_note text,
  admin_note text,
  activated_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.menja_club_vouchers (
  id uuid primary key default gen_random_uuid(),
  membership_id uuid not null references public.menja_club_memberships(id) on delete cascade,
  customer_id uuid not null references public.customers(id) on delete cascade,
  type text not null check (type in ('welcome','birthday')),
  title text not null default '1 base pizza precotta gratis',
  code text unique not null,
  status text not null default 'available'
    check (status in ('scheduled','available','used','expired','cancelled')),
  valid_from date not null default current_date,
  expires_at date not null,
  used_at timestamptz,
  used_by uuid references public.profiles(id) on delete set null,
  use_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(membership_id,type),
  check (expires_at >= valid_from)
);

create index if not exists idx_menja_club_memberships_customer_created
  on public.menja_club_memberships(customer_id,created_at desc);
create index if not exists idx_menja_club_memberships_status_requested
  on public.menja_club_memberships(status,requested_at desc);
create unique index if not exists uq_menja_club_one_open_per_customer
  on public.menja_club_memberships(customer_id)
  where status in ('requested','active');
create index if not exists idx_menja_club_vouchers_customer_status
  on public.menja_club_vouchers(customer_id,status,expires_at);
create index if not exists idx_menja_club_vouchers_membership
  on public.menja_club_vouchers(membership_id,type);

-- Collegamento opzionale chat -> richiesta Club, per notifica/push dedicata senza duplicati.
alter table public.chat_messages
  add column if not exists menja_club_membership_id uuid
  references public.menja_club_memberships(id) on delete set null;
alter table public.notifications
  add column if not exists source_message_id uuid
  references public.chat_messages(id) on delete cascade;
create unique index if not exists idx_notifications_source_message
  on public.notifications(source_message_id) where source_message_id is not null;

create or replace function public.guard_menja_club_private_only()
returns trigger
language plpgsql security definer set search_path = public as $$
declare ctype text; cactive boolean;
begin
  select type, active into ctype, cactive
  from public.customers where id = new.customer_id;
  if ctype is distinct from 'privato' then
    -- Consente solo la chiusura storica se un cliente viene riclassificato azienda.
    if tg_table_name = 'menja_club_memberships' and new.status in ('cancelled','expired') then
      new.preview_access := false;
      new.updated_at := now();
      return new;
    end if;
    if tg_table_name = 'menja_club_vouchers' and new.status in ('cancelled','expired') then
      new.updated_at := now();
      return new;
    end if;
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  if tg_op = 'INSERT' and coalesce(cactive,true) = false then
    raise exception 'Menja Club non disponibile per cliente privato disattivato';
  end if;
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists trg_guard_menja_club_membership_private on public.menja_club_memberships;
create trigger trg_guard_menja_club_membership_private
before insert or update on public.menja_club_memberships
for each row execute function public.guard_menja_club_private_only();

drop trigger if exists trg_guard_menja_club_voucher_private on public.menja_club_vouchers;
create trigger trg_guard_menja_club_voucher_private
before insert or update on public.menja_club_vouchers
for each row execute function public.guard_menja_club_private_only();

-- Se un privato diventa azienda, Club e buoni aperti vengono chiusi automaticamente.
create or replace function public.close_menja_club_if_customer_becomes_business()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.type = 'azienda' and old.type is distinct from new.type then
    update public.menja_club_vouchers
       set status = 'cancelled', updated_at = now()
     where customer_id = new.id and status in ('scheduled','available');
    update public.menja_club_memberships
       set status = 'cancelled', preview_access = false, updated_at = now(),
           admin_note = coalesce(admin_note || ' · ','') || 'Chiuso: cliente riclassificato azienda'
     where customer_id = new.id and status in ('requested','active');
    update public.customers set birth_date = null where id = new.id;
  end if;
  return new;
end $$;

drop trigger if exists trg_close_menja_club_business on public.customers;
create trigger trg_close_menja_club_business
after update of type on public.customers
for each row execute function public.close_menja_club_if_customer_becomes_business();

create or replace function public.menja_club_birthday_in_year(p_birth_date date, p_year int)
returns date
language plpgsql immutable set search_path = public as $$
declare result date;
begin
  if p_birth_date is null then return null; end if;
  begin
    result := make_date(p_year, extract(month from p_birth_date)::int, extract(day from p_birth_date)::int);
  exception when datetime_field_overflow then
    -- 29 febbraio: negli anni non bisestili il buono parte il 28 febbraio.
    result := make_date(p_year,2,28);
  end;
  return result;
end $$;

create or replace function public.menja_club_refresh_status(p_customer_id uuid default null)
returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.menja_club_memberships
     set status = 'expired', preview_access = false, updated_at = now()
   where status = 'active'
     and expires_at is not null and expires_at <= now()
     and (p_customer_id is null or customer_id = p_customer_id);

  update public.menja_club_vouchers v
     set status = 'expired', updated_at = now()
   where v.status in ('scheduled','available')
     and (v.expires_at < current_date
          or exists(select 1 from public.menja_club_memberships m
                    where m.id = v.membership_id and m.status <> 'active'))
     and (p_customer_id is null or v.customer_id = p_customer_id);

  update public.menja_club_vouchers v
     set status = 'available', updated_at = now()
   where v.status = 'scheduled'
     and v.valid_from <= current_date and v.expires_at >= current_date
     and exists(select 1 from public.menja_club_memberships m
                where m.id = v.membership_id and m.status = 'active')
     and (p_customer_id is null or v.customer_id = p_customer_id);
end $$;

create or replace function public.menja_club_new_voucher_code()
returns text
language sql volatile set search_path = public as $$
  select 'MC-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))
$$;

create or replace function public.menja_club_ensure_birthday_voucher(p_membership_id uuid)
returns public.menja_club_vouchers
language plpgsql security definer set search_path = public as $$
declare
  membership public.menja_club_memberships;
  customer public.customers;
  voucher public.menja_club_vouchers;
  activation_date date;
  candidate date;
  valid_from date;
  valid_until date;
begin
  select * into membership from public.menja_club_memberships where id = p_membership_id for update;
  if membership.id is null or membership.status <> 'active' then return null; end if;
  select * into customer from public.customers where id = membership.customer_id;
  if customer.type is distinct from 'privato' then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  if customer.birth_date is null then return null; end if;

  select * into voucher from public.menja_club_vouchers
   where membership_id = membership.id and type = 'birthday';
  if voucher.id is not null then return voucher; end if;

  activation_date := coalesce(membership.activated_at::date,current_date);
  candidate := public.menja_club_birthday_in_year(customer.birth_date,extract(year from activation_date)::int);
  if candidate + membership.birthday_voucher_days_snapshot < activation_date then
    candidate := public.menja_club_birthday_in_year(customer.birth_date,extract(year from activation_date)::int + 1);
  end if;
  valid_from := greatest(candidate,activation_date);
  valid_until := candidate + membership.birthday_voucher_days_snapshot;
  if membership.expires_at is not null then
    valid_until := least(valid_until,membership.expires_at::date);
  end if;
  if valid_until < valid_from then return null; end if;

  insert into public.menja_club_vouchers(
    membership_id,customer_id,type,title,code,status,valid_from,expires_at
  ) values (
    membership.id,membership.customer_id,'birthday','Buono compleanno · 1 base gratis',
    public.menja_club_new_voucher_code(),
    case when valid_from <= current_date then 'available' else 'scheduled' end,
    valid_from,valid_until
  )
  on conflict(membership_id,type) do nothing
  returning * into voucher;

  if voucher.id is null then
    select * into voucher from public.menja_club_vouchers
     where membership_id = membership.id and type = 'birthday';
  end if;
  return voucher;
end $$;

create or replace function public.request_menja_club(
  p_birth_date date default null,
  p_note text default null
)
returns public.menja_club_memberships
language plpgsql security definer set search_path = public as $$
declare
  settings public.fidelity_settings;
  customer public.customers;
  membership public.menja_club_memberships;
  chat_body text;
begin
  if not public.is_private_customer() then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  select * into customer from public.customers
   where id = public.my_customer_id() and type = 'privato' and active = true
   for update;
  if customer.id is null then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  if p_birth_date is not null and (p_birth_date < date '1900-01-01' or p_birth_date > current_date) then
    raise exception 'Data di nascita non valida';
  end if;
  select * into settings from public.fidelity_settings where id = 1;
  if settings.id is null or not settings.enabled or not settings.menja_club_enabled then
    raise exception 'Menja Club temporaneamente non disponibile';
  end if;

  perform public.menja_club_refresh_status(customer.id);
  if p_birth_date is not null then
    update public.customers set birth_date = p_birth_date where id = customer.id returning * into customer;
  end if;

  select * into membership from public.menja_club_memberships
   where customer_id = customer.id and status in ('requested','active')
   order by created_at desc limit 1 for update;
  if membership.id is not null then
    if membership.status = 'active' then
      perform public.menja_club_ensure_birthday_voucher(membership.id);
    end if;
    return membership;
  end if;

  insert into public.menja_club_memberships(
    customer_id,status,price_snapshot,double_points_days_snapshot,
    points_multiplier_snapshot,membership_days_snapshot,
    welcome_voucher_days_snapshot,birthday_voucher_days_snapshot,request_note
  ) values (
    customer.id,'requested',settings.menja_club_price,
    settings.menja_club_double_points_days,settings.menja_club_points_multiplier,
    settings.menja_club_membership_days,settings.menja_club_welcome_voucher_days,
    settings.menja_club_birthday_voucher_days,
    nullif(trim(coalesce(p_note,'')),'')
  ) returning * into membership;

  chat_body := 'Ciao! Vorrei attivare il Menja Club a ' ||
    replace(to_char(membership.price_snapshot,'FM999999990.00'),'.',',') ||
    ' €. Pagherò al ritiro. Grazie!';
  if nullif(trim(coalesce(p_note,'')),'') is not null then
    chat_body := chat_body || ' Nota: ' || trim(p_note);
  end if;

  insert into public.chat_messages(
    customer_id,sender_profile_id,sender_role,body,menja_club_membership_id
  ) values (customer.id,auth.uid(),'cliente',chat_body,membership.id);

  return membership;
end $$;

create or replace function public.set_menja_club_birth_date(
  p_customer_id uuid,
  p_birth_date date
)
returns public.customers
language plpgsql security definer set search_path = public as $$
declare customer public.customers; membership public.menja_club_memberships;
begin
  if p_birth_date is null or p_birth_date < date '1900-01-01' or p_birth_date > current_date then
    raise exception 'Data di nascita non valida';
  end if;
  if not public.is_admin() then
    if p_customer_id <> public.my_customer_id() or not public.is_private_customer() then
      raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
    end if;
  end if;
  select * into customer from public.customers where id = p_customer_id for update;
  if customer.id is null or customer.type is distinct from 'privato' then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  update public.customers set birth_date = p_birth_date
   where id = customer.id returning * into customer;
  perform public.menja_club_refresh_status(customer.id);
  select * into membership from public.menja_club_memberships
   where customer_id = customer.id and status = 'active'
   order by activated_at desc limit 1;
  if membership.id is not null then
    -- Se la data viene corretta, ricalcola il buono compleanno non ancora usato.
    delete from public.menja_club_vouchers
     where membership_id = membership.id and type = 'birthday'
       and status in ('scheduled','available','expired');
    perform public.menja_club_ensure_birthday_voucher(membership.id);
  end if;
  return customer;
end $$;

create or replace function public.menja_club_activate_internal(
  p_membership_id uuid,
  p_amount numeric default null,
  p_payment_method text default 'Contanti al ritiro',
  p_paid_at date default current_date,
  p_birth_date date default null,
  p_note text default null
)
returns public.menja_club_memberships
language plpgsql security definer set search_path = public as $$
declare
  membership public.menja_club_memberships;
  customer public.customers;
  invoice_row public.invoices;
  payment_row public.payments;
  amount numeric(10,2);
  welcome_until date;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into membership from public.menja_club_memberships
   where id = p_membership_id for update;
  if membership.id is null then raise exception 'Richiesta Menja Club inesistente'; end if;
  select * into customer from public.customers where id = membership.customer_id for update;
  if customer.id is null or customer.type is distinct from 'privato' or coalesce(customer.active,true) = false then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;

  perform public.menja_club_refresh_status(customer.id);
  select * into membership from public.menja_club_memberships where id = membership.id for update;
  if membership.status = 'active' then
    perform public.menja_club_ensure_birthday_voucher(membership.id);
    return membership;
  end if;
  if membership.status <> 'requested' then
    raise exception 'Questa richiesta Menja Club non è attivabile';
  end if;
  if p_birth_date is not null then
    if p_birth_date < date '1900-01-01' or p_birth_date > current_date then
      raise exception 'Data di nascita non valida';
    end if;
    update public.customers set birth_date = p_birth_date
     where id = customer.id returning * into customer;
  end if;

  amount := coalesce(p_amount,membership.price_snapshot);
  if amount < 0 then raise exception 'Importo Menja Club non valido'; end if;
  if amount > 0 then
    insert into public.invoices(
      customer_id,number,issue_date,due_date,amount,paid_amount,status,notes
    ) values (
      customer.id,'',coalesce(p_paid_at,current_date),coalesce(p_paid_at,current_date),
      amount,amount,'pagata','Menja Club · attivazione privata'
    ) returning * into invoice_row;
    insert into public.payments(invoice_id,customer_id,amount,method,paid_at,notes)
    values (
      invoice_row.id,customer.id,amount,
      coalesce(nullif(trim(coalesce(p_payment_method,'')),''),'Contanti al ritiro'),
      coalesce(p_paid_at,current_date),'Incasso Menja Club al ritiro'
    ) returning * into payment_row;
  end if;

  update public.menja_club_memberships set
    status = 'active',
    activated_at = now(),
    expires_at = now() + make_interval(days => membership_days_snapshot),
    double_points_until = now() + make_interval(days => double_points_days_snapshot),
    price_paid = amount,
    payment_method = coalesce(nullif(trim(coalesce(p_payment_method,'')),''),'Contanti al ritiro'),
    invoice_id = invoice_row.id,
    payment_id = payment_row.id,
    preview_access = true,
    admin_note = coalesce(nullif(trim(coalesce(p_note,'')),''),admin_note),
    activated_by = auth.uid(),
    updated_at = now()
  where id = membership.id
  returning * into membership;

  perform public.fidelity_ensure_account(customer.id);
  welcome_until := least(
    current_date + membership.welcome_voucher_days_snapshot,
    membership.expires_at::date
  );
  insert into public.menja_club_vouchers(
    membership_id,customer_id,type,title,code,status,valid_from,expires_at
  ) values (
    membership.id,customer.id,'welcome','Buono benvenuto · 1 base gratis',
    public.menja_club_new_voucher_code(),'available',current_date,welcome_until
  ) on conflict(membership_id,type) do nothing;

  perform public.menja_club_ensure_birthday_voucher(membership.id);

  insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
  values (
    'cliente',customer.id,'Menja Club attivo',
    'Benvenuto nel Menja Club: hai 1 base gratis, punti doppi per ' ||
      membership.double_points_days_snapshot ||
      ' giorni e offerte in anteprima.',
    'fidelity'
  );
  return membership;
end $$;

create or replace function public.admin_activate_menja_club(
  p_membership_id uuid,
  p_amount numeric default null,
  p_payment_method text default 'Contanti al ritiro',
  p_paid_at date default current_date,
  p_birth_date date default null,
  p_note text default null
)
returns public.menja_club_memberships
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  return public.menja_club_activate_internal(
    p_membership_id,p_amount,p_payment_method,p_paid_at,p_birth_date,p_note
  );
end $$;

create or replace function public.admin_activate_menja_club_for_customer(
  p_customer_id uuid,
  p_amount numeric default null,
  p_payment_method text default 'Contanti al ritiro',
  p_paid_at date default current_date,
  p_birth_date date default null,
  p_note text default null
)
returns public.menja_club_memberships
language plpgsql security definer set search_path = public as $$
declare
  settings public.fidelity_settings;
  customer public.customers;
  membership public.menja_club_memberships;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into customer from public.customers where id = p_customer_id for update;
  if customer.id is null or customer.type is distinct from 'privato' or coalesce(customer.active,true) = false then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  select * into settings from public.fidelity_settings where id = 1;
  if settings.id is null or not settings.enabled or not settings.menja_club_enabled then
    raise exception 'Menja Club temporaneamente non disponibile';
  end if;
  perform public.menja_club_refresh_status(customer.id);
  select * into membership from public.menja_club_memberships
   where customer_id = customer.id and status in ('requested','active')
   order by created_at desc limit 1 for update;
  if membership.id is null then
    insert into public.menja_club_memberships(
      customer_id,status,price_snapshot,double_points_days_snapshot,
      points_multiplier_snapshot,membership_days_snapshot,
      welcome_voucher_days_snapshot,birthday_voucher_days_snapshot,request_note
    ) values (
      customer.id,'requested',settings.menja_club_price,
      settings.menja_club_double_points_days,settings.menja_club_points_multiplier,
      settings.menja_club_membership_days,settings.menja_club_welcome_voucher_days,
      settings.menja_club_birthday_voucher_days,'Attivazione inserita dall’amministratore'
    ) returning * into membership;
  end if;
  return public.menja_club_activate_internal(
    membership.id,p_amount,p_payment_method,p_paid_at,p_birth_date,p_note
  );
end $$;

create or replace function public.admin_reject_menja_club(
  p_membership_id uuid,
  p_note text default null
)
returns public.menja_club_memberships
language plpgsql security definer set search_path = public as $$
declare membership public.menja_club_memberships;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into membership from public.menja_club_memberships
   where id = p_membership_id for update;
  if membership.id is null then raise exception 'Richiesta Menja Club inesistente'; end if;
  if membership.status = 'requested' then
    update public.menja_club_memberships set
      status = 'rejected', preview_access = false,
      admin_note = coalesce(nullif(trim(coalesce(p_note,'')),''),admin_note),
      updated_at = now()
    where id = membership.id returning * into membership;
    insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
    values ('cliente',membership.customer_id,'Richiesta Menja Club',
      'La tua richiesta Menja Club non è stata attivata. Scrivici in chat per informazioni.','chat');
  end if;
  return membership;
end $$;

create or replace function public.cancel_own_menja_club_request(p_membership_id uuid)
returns public.menja_club_memberships
language plpgsql security definer set search_path = public as $$
declare membership public.menja_club_memberships;
begin
  if not public.is_private_customer() then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  select * into membership from public.menja_club_memberships
   where id = p_membership_id and customer_id = public.my_customer_id()
   for update;
  if membership.id is null then raise exception 'Richiesta Menja Club inesistente'; end if;
  if membership.status = 'requested' then
    update public.menja_club_memberships
       set status = 'cancelled', preview_access = false, updated_at = now()
     where id = membership.id returning * into membership;
  end if;
  return membership;
end $$;

create or replace function public.admin_use_menja_club_voucher(
  p_voucher_id uuid,
  p_note text default null
)
returns public.menja_club_vouchers
language plpgsql security definer set search_path = public as $$
declare
  voucher public.menja_club_vouchers;
  membership public.menja_club_memberships;
  customer public.customers;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into voucher from public.menja_club_vouchers where id = p_voucher_id for update;
  if voucher.id is null then raise exception 'Buono Menja Club inesistente'; end if;
  perform public.menja_club_refresh_status(voucher.customer_id);
  select * into voucher from public.menja_club_vouchers where id = p_voucher_id for update;
  select * into membership from public.menja_club_memberships where id = voucher.membership_id;
  select * into customer from public.customers where id = voucher.customer_id;
  if customer.type is distinct from 'privato' then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  if voucher.status = 'used' then raise exception 'Buono Menja Club già utilizzato'; end if;
  if membership.status <> 'active' or voucher.status <> 'available'
     or current_date < voucher.valid_from or current_date > voucher.expires_at then
    raise exception 'Buono Menja Club non utilizzabile ora';
  end if;
  update public.menja_club_vouchers set
    status = 'used', used_at = now(), used_by = auth.uid(),
    use_note = nullif(trim(coalesce(p_note,'')),''),
    updated_at = now()
  where id = voucher.id and status = 'available'
  returning * into voucher;
  if voucher.id is null then raise exception 'Buono Menja Club già utilizzato'; end if;
  insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
  values ('cliente',voucher.customer_id,'Buono Menja Club utilizzato',
    'Hai utilizzato: ' || voucher.title || '.','fidelity');
  return voucher;
end $$;

create or replace function public.refresh_menja_club_status(p_customer_id uuid default null)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if public.is_admin() then
    perform public.menja_club_refresh_status(p_customer_id);
  elsif public.is_private_customer()
        and (p_customer_id is null or p_customer_id = public.my_customer_id()) then
    perform public.menja_club_refresh_status(public.my_customer_id());
  else
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
end $$;

-- Notifica chat dedicata per la richiesta Club: una sola notifica/push, link a Fidelity.
create or replace function public.notify_chat_message()
returns trigger language plpgsql security definer set search_path = public as $$
declare is_club_request boolean := new.menja_club_membership_id is not null and new.sender_role = 'cliente';
begin
  insert into public.notifications(
    recipient_role,recipient_customer_id,title,body,link_section,source_message_id
  ) values (
    case when new.sender_role='admin' then 'cliente' else 'admin' end,
    new.customer_id,
    case when is_club_request then 'Richiesta Menja Club'
         when new.sender_role='admin' then 'Nuovo messaggio'
         else 'Nuovo messaggio cliente' end,
    left(new.body,500),
    case when is_club_request then 'fidelity' else 'chat' end,
    new.id
  )
  on conflict(source_message_id) where source_message_id is not null do nothing;
  return new;
end $$;
drop trigger if exists trg_notify_chat_message on public.chat_messages;
create trigger trg_notify_chat_message after insert on public.chat_messages
for each row execute function public.notify_chat_message();

-- Punti doppi server-side al ritiro, con la stessa chiave di idempotenza esistente.
create or replace function public.award_fidelity_for_order(p_order_id uuid)
returns public.fidelity_transactions
language plpgsql security definer set search_path = public as $$
declare
  ord public.orders;
  ctype text;
  settings public.fidelity_settings;
  membership public.menja_club_memberships;
  bases int;
  base_earned numeric;
  multiplier numeric := 1;
  earned int;
  tx public.fidelity_transactions;
  reason_text text;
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
  perform public.menja_club_refresh_status(ord.customer_id);
  select * into membership from public.menja_club_memberships
   where customer_id = ord.customer_id
     and status = 'active'
     and activated_at <= now()
     and expires_at > now()
     and double_points_until >= now()
   order by activated_at desc limit 1;
  if membership.id is not null then
    multiplier := membership.points_multiplier_snapshot;
  end if;

  select coalesce(sum(quantity),0) into bases from public.order_items where order_id = ord.id;
  base_earned := bases * settings.points_per_base + coalesce(ord.total,0) * settings.points_per_euro;
  earned := floor(base_earned * multiplier)::int;
  if earned <= 0 then return null; end if;
  reason_text := 'Punti ordine ritirato: ' || bases || ' basi' ||
    case when multiplier > 1 then ' · Menja Club punti x' ||
      trim(to_char(multiplier,'FM999999990.00')) else '' end;

  tx := public.fidelity_add_points(
    ord.customer_id,earned,'earn',reason_text,ord.id,
    'order:' || ord.id::text || ':earn',ord.created_by
  );

  if tx.id is not null then
    insert into public.notifications(recipient_role, recipient_customer_id, title, body, link_section)
    values ('cliente', ord.customer_id, 'Punti Fidelity accreditati',
            'Hai guadagnato ' || earned || ' punti con il tuo ordine ritirato' ||
            case when multiplier > 1 then ' (Menja Club: punti doppi).' else '.' end,
            'fidelity');
  end if;
  return tx;
end $$;

alter table public.menja_club_memberships enable row level security;
alter table public.menja_club_vouchers enable row level security;

drop policy if exists menja_club_memberships_admin_all on public.menja_club_memberships;
create policy menja_club_memberships_admin_all on public.menja_club_memberships
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists menja_club_memberships_private_own_read on public.menja_club_memberships;
create policy menja_club_memberships_private_own_read on public.menja_club_memberships
  for select using (customer_id = public.my_customer_id() and public.is_private_customer());

drop policy if exists menja_club_vouchers_admin_all on public.menja_club_vouchers;
create policy menja_club_vouchers_admin_all on public.menja_club_vouchers
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists menja_club_vouchers_private_own_read on public.menja_club_vouchers;
create policy menja_club_vouchers_private_own_read on public.menja_club_vouchers
  for select using (customer_id = public.my_customer_id() and public.is_private_customer());

-- Funzioni interne mai chiamabili direttamente da anon/authenticated.
revoke all on function public.guard_menja_club_private_only() from public, anon, authenticated;
revoke all on function public.close_menja_club_if_customer_becomes_business() from public, anon, authenticated;
revoke all on function public.menja_club_birthday_in_year(date,int) from public, anon, authenticated;
revoke all on function public.menja_club_refresh_status(uuid) from public, anon, authenticated;
revoke all on function public.menja_club_new_voucher_code() from public, anon, authenticated;
revoke all on function public.menja_club_ensure_birthday_voucher(uuid) from public, anon, authenticated;
revoke all on function public.menja_club_activate_internal(uuid,numeric,text,date,date,text) from public, anon, authenticated;
revoke all on function public.notify_chat_message() from public, anon, authenticated;
revoke all on function public.award_fidelity_for_order(uuid) from public, anon, authenticated;

-- RPC applicative: solo utenti autenticati, con controlli privati/admin interni.
revoke all on function public.request_menja_club(date,text) from public, anon;
revoke all on function public.set_menja_club_birth_date(uuid,date) from public, anon;
revoke all on function public.admin_activate_menja_club(uuid,numeric,text,date,date,text) from public, anon;
revoke all on function public.admin_activate_menja_club_for_customer(uuid,numeric,text,date,date,text) from public, anon;
revoke all on function public.admin_reject_menja_club(uuid,text) from public, anon;
revoke all on function public.cancel_own_menja_club_request(uuid) from public, anon;
revoke all on function public.admin_use_menja_club_voucher(uuid,text) from public, anon;
revoke all on function public.refresh_menja_club_status(uuid) from public, anon;

grant execute on function public.request_menja_club(date,text) to authenticated;
grant execute on function public.set_menja_club_birth_date(uuid,date) to authenticated;
grant execute on function public.admin_activate_menja_club(uuid,numeric,text,date,date,text) to authenticated;
grant execute on function public.admin_activate_menja_club_for_customer(uuid,numeric,text,date,date,text) to authenticated;
grant execute on function public.admin_reject_menja_club(uuid,text) to authenticated;
grant execute on function public.cancel_own_menja_club_request(uuid) to authenticated;
grant execute on function public.admin_use_menja_club_voucher(uuid,text) to authenticated;
grant execute on function public.refresh_menja_club_status(uuid) to authenticated;

do $$ begin
  begin alter publication supabase_realtime add table public.menja_club_memberships; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.menja_club_vouchers; exception when duplicate_object then null; end;
end $$;

commit;
-- Gestionale Menja i Mut — prezzo standard Classica sempre 3,50 privati / 3,00 + IVA aziende
-- Idempotente: può essere rieseguita. Non cancella dati.
-- Corregge eventuali price_private/price_business alterati sul prodotto Classica.
-- I prezzi personalizzati per singolo cliente restano in customer_product_prices
-- e continuano a prevalere sul listino per quel cliente.
begin;

create or replace function public.enforce_classic_standard_price()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if upper(coalesce(new.sku,'')) = 'BASE-30-CLASSICA'
     or (lower(coalesce(new.name,'')) like '%classica%'
         and lower(coalesce(new.name,'')) not like '%special%') then
    new.price_business := 3.00;
    new.price_private := 3.50;
  end if;
  return new;
end $$;

drop trigger if exists trg_enforce_classic_standard_price on public.products;
create trigger trg_enforce_classic_standard_price
before insert or update on public.products
for each row execute function public.enforce_classic_standard_price();

update public.products
set price_business = 3.00,
    price_private = 3.50
where upper(coalesce(sku,'')) = 'BASE-30-CLASSICA'
   or (lower(coalesce(name,'')) like '%classica%'
       and lower(coalesce(name,'')) not like '%special%');

revoke all on function public.enforce_classic_standard_price() from public, anon, authenticated;

commit;


-- Spunta Pagato ordine (versione 20261227-ordine-pagato1)

alter table public.invoices
  add column if not exists created_from_order_paid boolean not null default false;

alter table public.payments
  add column if not exists order_id uuid references public.orders(id) on delete set null,
  add column if not exists source text not null default 'manual',
  add column if not exists voided_at timestamptz,
  add column if not exists void_reason text,
  add column if not exists created_by uuid references public.profiles(id) on delete set null;

-- Collega allo storico ordine i pagamenti già registrati su fatture ordine.
update public.payments p
set order_id = i.order_id
from public.invoices i
where p.invoice_id = i.id
  and p.order_id is null
  and i.order_id is not null;

create index if not exists idx_payments_order_active
  on public.payments(order_id, paid_at desc)
  where voided_at is null;
create index if not exists idx_payments_invoice_active
  on public.payments(invoice_id, paid_at desc)
  where voided_at is null;
create index if not exists idx_invoices_order_status
  on public.invoices(order_id, status);

-- Una sola fattura per ordine se i dati esistenti sono puliti. Se esistono
-- duplicati storici, la RPC li gestisce comunque senza bloccare la migrazione.
do $$ begin
  if not exists (
    select 1 from public.invoices
    where order_id is not null
    group by order_id having count(*) > 1
  ) then
    create unique index if not exists uq_invoices_order
      on public.invoices(order_id) where order_id is not null;
  else
    raise notice 'Fatture duplicate per ordine: indice unico non creato, la RPC Pagato gestisce i duplicati.';
  end if;
end $$;

-- Pagamento manuale: conserva order_id/source e non paga fatture annullate.
create or replace function public.register_invoice_payment(
  p_invoice_id uuid,
  p_customer_id uuid,
  p_amount numeric,
  p_method text,
  p_paid_at date,
  p_notes text
)
returns public.payments
language plpgsql
security definer
set search_path = public
as $$
declare
  inv public.invoices;
  result public.payments;
  new_paid numeric;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Importo non valido'; end if;
  if p_invoice_id is not null then
    select * into inv from public.invoices where id = p_invoice_id for update;
    if inv.id is null then raise exception 'Fattura inesistente'; end if;
    if inv.status = 'annullata' then raise exception 'Fattura annullata: pagamento non consentito'; end if;
    if p_customer_id is not null and inv.customer_id is distinct from p_customer_id then
      raise exception 'Il cliente non corrisponde alla fattura';
    end if;
    p_customer_id := inv.customer_id;
    if p_amount > inv.amount - inv.paid_amount then
      raise exception 'Pagamento superiore al residuo';
    end if;
  end if;
  insert into public.payments(
    invoice_id, customer_id, order_id, amount, method, paid_at, notes, source, created_by
  ) values (
    p_invoice_id, p_customer_id, inv.order_id, p_amount,
    nullif(trim(coalesce(p_method,'')),''), coalesce(p_paid_at,current_date),
    nullif(trim(coalesce(p_notes,'')),''), 'manual', auth.uid()
  ) returning * into result;
  if p_invoice_id is not null then
    new_paid := inv.paid_amount + p_amount;
    update public.invoices
    set paid_amount = new_paid,
        status = case when new_paid >= amount then 'pagata' else 'parzialmente_pagata' end
    where id = p_invoice_id;
  end if;
  return result;
end $$;
revoke all on function public.register_invoice_payment(uuid,uuid,numeric,text,date,text) from public, anon;
grant execute on function public.register_invoice_payment(uuid,uuid,numeric,text,date,text) to authenticated;

create or replace function public.set_order_paid(
  p_order_id uuid,
  p_paid boolean,
  p_method text default 'Contanti',
  p_paid_at date default current_date,
  p_note text default null,
  p_force_void_all boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  ord public.orders;
  inv public.invoices;
  invoice_count int := 0;
  active_invoice_count int := 0;
  total_due numeric := 0;
  total_paid numeric := 0;
  residual numeric := 0;
  amount_to_pay numeric := 0;
  changed boolean := false;
  voided_count int := 0;
  checkbox_payment_count int := 0;
  result_status text;
begin
  if not public.is_admin() then
    raise exception 'Solo amministratore può modificare lo stato Pagato';
  end if;
  if p_paid is null then raise exception 'Stato Pagato mancante'; end if;

  select * into ord from public.orders where id = p_order_id for update;
  if ord.id is null then raise exception 'Ordine inesistente'; end if;
  if ord.status = 'annullato' and p_paid then
    raise exception 'Un ordine annullato non può essere segnato pagato';
  end if;

  -- Blocca fatture collegate per evitare doppi pagamenti concorrenti.
  perform 1 from public.invoices where order_id = ord.id for update;
  select count(*) into invoice_count from public.invoices where order_id = ord.id;
  select count(*) into active_invoice_count
  from public.invoices where order_id = ord.id and status <> 'annullata';

  if p_paid then
    if active_invoice_count = 0 then
      -- Riattiva l'ultima fattura annullata se esiste, altrimenti creane una.
      select * into inv
      from public.invoices
      where order_id = ord.id
      order by created_at desc
      limit 1
      for update;
      if inv.id is not null then
        update public.invoices
        set customer_id = ord.customer_id,
            amount = greatest(amount, ord.total),
            paid_amount = 0,
            status = 'da_pagare',
            issue_date = coalesce(issue_date, coalesce(p_paid_at,current_date)),
            due_date = coalesce(due_date, coalesce(p_paid_at,current_date)),
            notes = coalesce(nullif(trim(coalesce(notes,'')),''),
                             'Fattura ordine riattivata dalla spunta Pagato')
        where id = inv.id
        returning * into inv;
      else
        insert into public.invoices(
          customer_id, order_id, number, issue_date, due_date, amount,
          paid_amount, status, notes, created_from_order_paid
        ) values (
          ord.customer_id, ord.id, '', coalesce(p_paid_at,current_date),
          coalesce(p_paid_at,current_date), ord.total, 0, 'da_pagare',
          'Creata automaticamente dalla spunta Pagato ordine', true
        ) returning * into inv;
      end if;
      active_invoice_count := 1;
      changed := true;
    end if;

    select coalesce(sum(amount),0), coalesce(sum(paid_amount),0)
    into total_due, total_paid
    from public.invoices
    where order_id = ord.id and status <> 'annullata';

    -- Se la fattura è inferiore al totale ordine, allineala prima del saldo.
    if total_due < ord.total then
      select * into inv
      from public.invoices
      where order_id = ord.id and status <> 'annullata'
      order by created_at asc
      limit 1
      for update;
      update public.invoices
      set amount = amount + (ord.total - total_due)
      where id = inv.id;
      total_due := ord.total;
      changed := true;
    end if;

    residual := greatest(0, round(total_due - total_paid, 2));

    -- Salda il residuo su ogni fattura attiva, senza duplicare pagamenti già
    -- presenti: un secondo click con residuo zero è un no-op.
    for inv in
      select * from public.invoices
      where order_id = ord.id and status <> 'annullata'
      order by created_at asc
      for update
    loop
      amount_to_pay := greatest(0, round(inv.amount - inv.paid_amount, 2));
      if amount_to_pay > 0 then
        insert into public.payments(
          invoice_id, customer_id, order_id, amount, method, paid_at, notes,
          source, created_by
        ) values (
          inv.id, ord.customer_id, ord.id, amount_to_pay,
          coalesce(nullif(trim(coalesce(p_method,'')),''),'Contanti'),
          coalesce(p_paid_at,current_date),
          coalesce(nullif(trim(coalesce(p_note,'')),''),
                   'Saldo ordine · spunta Pagato'),
          'order_paid_checkbox', auth.uid()
        );
        update public.invoices
        set paid_amount = amount, status = 'pagata'
        where id = inv.id;
        changed := true;
      elsif inv.status <> 'pagata' then
        update public.invoices set status = 'pagata' where id = inv.id;
        changed := true;
      end if;
    end loop;
    result_status := 'paid';
  else
    select count(*) into checkbox_payment_count
    from public.payments p
    join public.invoices i on i.id = p.invoice_id
    where i.order_id = ord.id
      and p.voided_at is null
      and p.source = 'order_paid_checkbox';

    select coalesce(sum(amount),0), coalesce(sum(paid_amount),0)
    into total_due, total_paid
    from public.invoices
    where order_id = ord.id and status <> 'annullata';
    residual := greatest(0, round(total_due - total_paid, 2));

    -- Togliendo la spunta:
    -- - se il saldo era stato creato dalla spunta, annulla solo quel saldo e
    --   ripristina eventuale pagamento parziale precedente;
    -- - se era pagato manualmente, o l'admin forza l'annullo da parziale,
    --   annulla tutti i pagamenti attivi collegati.
    -- I pagamenti restano nello storico con voided_at/void_reason.
    if checkbox_payment_count > 0 and not coalesce(p_force_void_all,false) then
      update public.payments p
      set voided_at = now(),
          void_reason = coalesce(nullif(trim(coalesce(p_note,'')),''),
                                 'Spunta Pagato rimossa')
      from public.invoices i
      where p.invoice_id = i.id
        and i.order_id = ord.id
        and p.voided_at is null
        and p.source = 'order_paid_checkbox';
      get diagnostics voided_count = row_count;
    elsif total_paid > 0 then
      update public.payments p
      set voided_at = now(),
          void_reason = coalesce(nullif(trim(coalesce(p_note,'')),''),
                                 'Pagamento ordine annullato dall’amministratore')
      from public.invoices i
      where p.invoice_id = i.id
        and i.order_id = ord.id
        and p.voided_at is null;
      get diagnostics voided_count = row_count;
    end if;
    changed := voided_count > 0;

    -- Ricalcola ogni fattura dai pagamenti attivi. La fattura creata dalla
    -- spunta e rimasta senza pagamenti viene annullata, non cancellata.
    for inv in
      select * from public.invoices
      where order_id = ord.id and status <> 'annullata'
      order by created_at asc
      for update
    loop
      select coalesce(sum(amount),0) into total_paid
      from public.payments
      where invoice_id = inv.id and voided_at is null;
      total_paid := round(total_paid,2);
      update public.invoices
      set paid_amount = total_paid,
          status = case
            when created_from_order_paid and total_paid <= 0 then 'annullata'
            when total_paid >= amount then 'pagata'
            when total_paid > 0 then 'parzialmente_pagata'
            else 'da_pagare'
          end
      where id = inv.id;
    end loop;

    select coalesce(sum(amount),0), coalesce(sum(paid_amount),0)
    into total_due, total_paid
    from public.invoices
    where order_id = ord.id and status <> 'annullata';
    if active_invoice_count = 0 or total_due <= 0 then
      total_due := ord.total;
      total_paid := 0;
    end if;
    residual := greatest(0, round(total_due - total_paid, 2));
    result_status := case
      when total_paid > 0 and residual > 0 then 'partial'
      when residual <= 0 and total_due > 0 then 'paid'
      else 'unpaid'
    end;
  end if;

  if p_paid then
    select coalesce(sum(amount),0), coalesce(sum(paid_amount),0)
    into total_due, total_paid
    from public.invoices
    where order_id = ord.id and status <> 'annullata';
    residual := greatest(0, round(total_due - total_paid, 2));
  end if;

  if changed then
    insert into public.notifications(
      recipient_role, recipient_customer_id, title, body, link_section
    ) values (
      'cliente', ord.customer_id,
      case when result_status = 'paid' then 'Ordine pagato'
           when result_status = 'partial' then 'Pagamento ordine aggiornato'
           else 'Ordine da pagare' end,
      case when result_status = 'paid'
             then 'Il tuo ordine risulta pagato. Grazie!'
           when result_status = 'partial'
             then 'Il tuo ordine risulta pagato in parte: restano ' ||
                  replace(to_char(residual,'FM999999990.00'),'.',',') || ' €.'
           else 'Il tuo ordine risulta da pagare: ' ||
                  replace(to_char(residual,'FM999999990.00'),'.',',') || ' €.'
      end,
      'orders'
    );
  end if;

  return jsonb_build_object(
    'order_id', ord.id,
    'payment_status', result_status,
    'paid', result_status = 'paid',
    'total_due', round(total_due,2),
    'paid_amount', round(total_paid,2),
    'residual', residual,
    'changed', changed,
    'voided_payments', voided_count
  );
end $$;

revoke all on function public.set_order_paid(uuid,boolean,text,date,text,boolean) from public, anon;
grant execute on function public.set_order_paid(uuid,boolean,text,date,text,boolean) to authenticated;

-- RLS esistente: admin gestisce fatture/pagamenti, cliente legge solo i propri.
alter table public.invoices enable row level security;
alter table public.payments enable row level security;
drop policy if exists invoices_admin on public.invoices;
create policy invoices_admin on public.invoices
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists invoices_own_read on public.invoices;
create policy invoices_own_read on public.invoices
  for select using (customer_id = public.my_customer_id());
drop policy if exists payments_admin on public.payments;
create policy payments_admin on public.payments
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists payments_own_read on public.payments;
create policy payments_own_read on public.payments
  for select using (customer_id = public.my_customer_id());

-- Gestionale Menja i Mut — promemoria admin il giorno prima degli ordini
-- Idempotente, gratuito: pg_cron controlla ogni 15 minuti; la notifica inserita
-- in public.notifications attiva il trigger Web Push già esistente.
-- Nessun segreto in questo file: riusa Vault/Edge Function send-push esistenti.
begin;

create extension if not exists pg_cron;

create table if not exists public.order_reminder_settings (
  id int primary key check (id = 1),
  enabled boolean not null default true,
  reminder_time time not null default time '18:00',
  timezone text not null default 'Europe/Rome' check (timezone = 'Europe/Rome'),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id) on delete set null
);
insert into public.order_reminder_settings(id,enabled,reminder_time,timezone)
values(1,true,time '18:00','Europe/Rome')
on conflict(id) do nothing;

alter table public.order_reminder_settings enable row level security;
drop policy if exists order_reminder_settings_admin on public.order_reminder_settings;
create policy order_reminder_settings_admin on public.order_reminder_settings
  for all using (public.is_admin()) with check (public.is_admin());

alter table public.notifications
  add column if not exists reminder_key text,
  add column if not exists reminder_order_id uuid references public.orders(id) on delete cascade,
  add column if not exists reminder_for_date date;
create unique index if not exists uq_notifications_reminder_key
  on public.notifications(reminder_key) where reminder_key is not null;
create index if not exists idx_notifications_reminder_order
  on public.notifications(reminder_order_id, reminder_for_date);

create or replace function public.create_tomorrow_order_reminders(p_now timestamptz default now())
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  settings public.order_reminder_settings;
  local_now timestamp;
  target_date date;
  inserted_count int := 0;
begin
  select * into settings from public.order_reminder_settings where id = 1;
  if settings.id is null or not settings.enabled then return 0; end if;

  -- Conversione esplicita Europe/Rome: gestisce automaticamente CET/CEST e DST.
  local_now := p_now at time zone settings.timezone;
  if local_now::time < settings.reminder_time then return 0; end if;
  target_date := local_now::date + 1;

  with due as (
    select
      o.id, o.customer_id, o.fulfillment, o.requested_date, o.status, o.total,
      c.name as customer_name,
      coalesce(sum(oi.quantity),0)::int as bases
    from public.orders o
    join public.customers c on c.id = o.customer_id
    left join public.order_items oi on oi.order_id = o.id
    where o.requested_date = target_date
      and o.status not in ('annullato','consegnato','ritirato')
    group by o.id, o.customer_id, o.fulfillment, o.requested_date, o.status, o.total, c.name
  ), ins as (
    insert into public.notifications(
      recipient_role, recipient_customer_id, title, body, link_section,
      reminder_key, reminder_order_id, reminder_for_date
    )
    select
      'admin', null,
      'Domani: ' || (case when due.fulfillment = 'consegna' then 'consegna' else 'ritiro' end) || ' ' || due.customer_name,
      due.bases || ' basi · ' || (case when due.fulfillment = 'consegna' then 'consegna' else 'ritiro' end) ||
        ' domani ' || to_char(due.requested_date,'DD/MM/YYYY') ||
        ' · totale ' || replace(to_char(due.total,'FM999999990.00'),'.',',') || ' € · stato ' || replace(due.status,'_',' '),
      'orders',
      'order-reminder:' || due.id::text || ':' || due.requested_date::text,
      due.id, due.requested_date
    from due
    on conflict(reminder_key) where reminder_key is not null do nothing
    returning id
  )
  select count(*) into inserted_count from ins;
  return inserted_count;
end $$;
revoke all on function public.create_tomorrow_order_reminders(timestamptz) from public, anon, authenticated;

-- Se l'ordine viene spostato/annullato/completato, rimuovi promemoria non più
-- validi e, se la nuova data è domani e l'orario è già passato, creane uno nuovo.
create or replace function public.refresh_order_reminder_after_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'DELETE' then
    delete from public.notifications where reminder_order_id = old.id;
    return old;
  end if;
  if new.requested_date is distinct from old.requested_date
     or new.status is distinct from old.status
     or new.fulfillment is distinct from old.fulfillment then
    delete from public.notifications
     where reminder_order_id = new.id
       and (new.status in ('annullato','consegnato','ritirato')
            or reminder_for_date is distinct from new.requested_date);
    perform public.create_tomorrow_order_reminders(now());
  end if;
  return new;
end $$;
drop trigger if exists trg_refresh_order_reminder on public.orders;
create trigger trg_refresh_order_reminder
after update of requested_date,status,fulfillment or delete on public.orders
for each row execute function public.refresh_order_reminder_after_change();
revoke all on function public.refresh_order_reminder_after_change() from public, anon, authenticated;

-- Anche un ordine creato dopo l'orario per domani deve generare subito avviso.
create or replace function public.create_order_reminder_after_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.create_tomorrow_order_reminders(now());
  return new;
end $$;
drop trigger if exists trg_create_order_reminder_insert on public.orders;
create trigger trg_create_order_reminder_insert
after insert on public.orders
for each row execute function public.create_order_reminder_after_insert();
revoke all on function public.create_order_reminder_after_insert() from public, anon, authenticated;

-- Cron gratuito Supabase: ogni 15 minuti UTC; la funzione decide in Europe/Rome.
-- Ricrea il job in modo idempotente senza duplicarlo.
do $$
declare existing_job_id bigint;
begin
  select jobid into existing_job_id from cron.job
   where jobname = 'menja-order-reminders-tomorrow' limit 1;
  if existing_job_id is not null then
    perform cron.unschedule(existing_job_id);
  end if;
  perform cron.schedule(
    'menja-order-reminders-tomorrow',
    '*/15 * * * *',
    'select public.create_tomorrow_order_reminders(now());'
  );
exception when others then
  raise notice 'pg_cron non configurato automaticamente (%). Abilita pg_cron in Supabase e riesegui la migrazione.', sqlerrm;
end $$;

-- Controllo immediato: se ora è già oltre l'orario impostato, crea gli avvisi di domani.
select public.create_tomorrow_order_reminders(now());

commit;

-- Collegamento registrazione a cliente esistente (nome+telefono)
-- Collegamento registrazione -> cliente già in archivio.
-- Automatico solo con nome+cognome (o nome azienda) E telefono coincidenti.
-- Idempotente: rieseguibile senza duplicare clienti/account.
create extension if not exists unaccent;

create or replace function public.normalize_customer_name(value text)
returns text language sql stable as $$
  select nullif(trim(regexp_replace(
    regexp_replace(lower(public.unaccent(coalesce(value,''))), '[^a-z0-9]+', ' ', 'g'),
    '\m(srl|spa|snc|sas|scarl|ditta|impresa)\M', ' ', 'g'
  )), '')
$$;

create or replace function public.normalize_customer_phone(value text)
returns text language plpgsql immutable as $$
declare digits text := regexp_replace(coalesce(value,''), '[^0-9]', '', 'g');
begin
  if digits like '0039%' then digits := substr(digits,5);
  elsif digits like '39%' and length(digits) > 10 then digits := substr(digits,3);
  end if;
  return nullif(digits,'');
end $$;

-- Un cliente può avere un solo account cliente approvato (se i dati attuali lo consentono).
do $$
begin
  if not exists (
    select 1 from public.profiles
    where approved and role='cliente' and customer_id is not null
    group by customer_id having count(*) > 1
  ) then
    create unique index if not exists profiles_one_approved_customer_idx
      on public.profiles(customer_id)
      where approved and role='cliente' and customer_id is not null;
  end if;
end $$;

drop function if exists public.approve_profile_with_price(uuid,uuid,numeric,numeric,text);

create or replace function public.approve_profile_with_price(
  p_profile_id uuid,
  p_product_id uuid default null,
  p_custom_unit_price numeric default null,
  p_discount_percent numeric default null,
  p_price_note text default null,
  p_link_mode text default 'auto',
  p_existing_customer_id uuid default null
)
returns public.profiles
language plpgsql security definer set search_path = public
as $$
declare
  profile_row public.profiles;
  customer_row public.customers;
  product_row public.products;
  v_customer_type text;
  exact_count int := 0;
  possible_count int := 0;
  already_approved boolean := false;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_link_mode not in ('auto','existing','new') then raise exception 'Modalità collegamento non valida'; end if;
  if p_custom_unit_price is not null and p_custom_unit_price < 0 then raise exception 'Prezzo personalizzato non valido'; end if;
  if p_discount_percent is not null and (p_discount_percent < 0 or p_discount_percent > 100) then
    raise exception 'Sconto non valido: deve essere tra 0 e 100%%';
  end if;

  select * into profile_row from public.profiles where id=p_profile_id for update;
  if profile_row.id is null then raise exception 'Registrazione inesistente'; end if;
  if profile_row.role='admin' then raise exception 'Account amministratore non approvabile come cliente'; end if;
  already_approved := profile_row.approved;
  v_customer_type := coalesce(profile_row.customer_type,'privato');

  if p_product_id is not null then
    select * into product_row from public.products where id=p_product_id;
    if product_row.id is null then raise exception 'Prodotto inesistente'; end if;
  elsif p_custom_unit_price is not null or p_discount_percent is not null then
    raise exception 'Seleziona il prodotto per il prezzo personalizzato';
  end if;

  -- Account già collegato: riusa quel cliente, mai crearne un altro.
  if profile_row.customer_id is not null then
    select * into customer_row from public.customers where id=profile_row.customer_id for update;
  end if;

  if customer_row.id is null and p_link_mode='existing' then
    if p_existing_customer_id is null then raise exception 'Seleziona il cliente esistente da collegare'; end if;
    select * into customer_row from public.customers where id=p_existing_customer_id for update;
    if customer_row.id is null then raise exception 'Cliente esistente inesistente'; end if;
    -- Il collegamento manuale è consentito solo per un possibile duplicato reale.
    if not (
      public.normalize_customer_name(customer_row.name)=public.normalize_customer_name(profile_row.full_name)
      or public.normalize_customer_name(customer_row.contact_name)=public.normalize_customer_name(profile_row.full_name)
      or (public.normalize_customer_phone(customer_row.phone) is not null
          and public.normalize_customer_phone(customer_row.phone)=public.normalize_customer_phone(profile_row.phone))
      or lower(coalesce(customer_row.email,''))=lower(profile_row.email)
    ) then raise exception 'Il cliente selezionato non coincide per nome, telefono o email'; end if;
  end if;

  if customer_row.id is null and p_link_mode='auto' then
    select count(*) into exact_count from public.customers c
    where c.type=v_customer_type
      and public.normalize_customer_phone(c.phone) is not null
      and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(profile_row.phone)
      and (public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
        or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name));

    if exact_count=1 then
      select c.* into customer_row from public.customers c
      where c.type=v_customer_type
        and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(profile_row.phone)
        and (public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
          or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name))
      for update;
    else
      select count(*) into possible_count from public.customers c
      where public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
         or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name)
         or (public.normalize_customer_phone(c.phone) is not null
             and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(profile_row.phone))
         or lower(coalesce(c.email,''))=lower(profile_row.email);
      if possible_count>0 then
        raise exception 'POSSIBLE_DUPLICATE: scegli se collegare a un cliente esistente o crearne uno nuovo';
      end if;
    end if;
  end if;

  if customer_row.id is not null and exists (
    select 1 from public.profiles p
    where p.customer_id=customer_row.id and p.id<>p_profile_id
      and p.approved and p.role='cliente'
  ) then raise exception 'Cliente già collegato a un altro account approvato'; end if;

  if customer_row.id is null then
    insert into public.customers(name,type,email,phone,delivery_address,address,vat_number,active)
    values(coalesce(nullif(profile_row.full_name,''),profile_row.email),v_customer_type,profile_row.email,
      coalesce(profile_row.phone,''),coalesce(profile_row.delivery_address,''),
      coalesce(profile_row.delivery_address,''),coalesce(profile_row.vat_number,''),true)
    returning * into customer_row;
  else
    -- Integra solo campi vuoti: nome, tipo, storico, prezzi, Fidelity, Club e chat restano quelli esistenti.
    update public.customers set
      email=coalesce(nullif(trim(coalesce(email,'')),''),profile_row.email),
      phone=coalesce(nullif(trim(coalesce(phone,'')),''),nullif(profile_row.phone,'')),
      delivery_address=coalesce(nullif(trim(coalesce(delivery_address,'')),''),nullif(profile_row.delivery_address,'')),
      address=coalesce(nullif(trim(coalesce(address,'')),''),nullif(profile_row.delivery_address,'')),
      vat_number=coalesce(nullif(trim(coalesce(vat_number,'')),''),nullif(profile_row.vat_number,'')),
      contact_name=case when type='azienda'
        then coalesce(nullif(trim(coalesce(contact_name,'')),''),nullif(profile_row.full_name,''))
        else contact_name end,
      active=true
    where id=customer_row.id returning * into customer_row;
    v_customer_type := customer_row.type;
  end if;

  if p_product_id is not null then
    if p_custom_unit_price is null and p_discount_percent is null then
      delete from public.customer_product_prices where customer_id=customer_row.id and product_id=p_product_id;
    else
      insert into public.customer_product_prices(customer_id,product_id,custom_unit_price,discount_percent,note,created_by,updated_at)
      values(customer_row.id,p_product_id,p_custom_unit_price,p_discount_percent,
        nullif(trim(coalesce(p_price_note,'')),''),auth.uid(),now())
      on conflict(customer_id,product_id) do update set
        custom_unit_price=excluded.custom_unit_price,discount_percent=excluded.discount_percent,
        note=excluded.note,created_by=excluded.created_by,updated_at=now();
    end if;
  end if;

  update public.profiles set approved=true,customer_id=customer_row.id,role='cliente',customer_type=v_customer_type
  where id=p_profile_id returning * into profile_row;

  if v_customer_type='privato' then
    insert into public.fidelity_accounts(customer_id) values(customer_row.id)
    on conflict(customer_id) do nothing;
  end if;

  if not already_approved then
    insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
    values('cliente',customer_row.id,'Account approvato','Ora puoi ordinare e chattare con Menja i Mut.','dashboard');
  end if;
  return profile_row;
end $$;

revoke all on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) from public;
revoke all on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) from anon;
grant execute on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) to authenticated;
revoke all on function public.normalize_customer_name(text) from public;
revoke all on function public.normalize_customer_phone(text) from public;

-- Nuove registrazioni: email e telefono obbligatori per tutti (privati e aziende).
-- Gli account già esistenti senza telefono non vengono bloccati.
create or replace function public.is_valid_customer_phone(value text)
returns boolean language plpgsql immutable as $$
declare
  raw text := trim(coalesce(value,''));
  digits text := regexp_replace(raw, '[^0-9]', '', 'g');
begin
  if raw='' or raw !~ '^\+?[0-9][0-9 .()/-]*$' then return false; end if;
  if raw like '+%' then return length(digits) between 8 and 15 and digits !~ '^0'; end if;
  if digits like '0039%' then return length(substr(digits,5)) between 9 and 11; end if;
  return digits ~ '^[03]' and length(digits) between 9 and 11;
end $$;

create or replace function public.require_registration_contacts()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if new.role='cliente' then
    if nullif(trim(coalesce(new.email,'')),'') is null
       or trim(new.email) !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
      raise exception 'Email obbligatoria e valida per la registrazione';
    end if;
    if not public.is_valid_customer_phone(new.phone) then
      raise exception 'Numero di telefono obbligatorio e valido per la registrazione';
    end if;
    new.email := lower(trim(new.email));
    new.phone := trim(new.phone);
  end if;
  return new;
end $$;

drop trigger if exists profiles_require_registration_contacts on public.profiles;
create trigger profiles_require_registration_contacts
before insert on public.profiles
for each row execute function public.require_registration_contacts();

revoke all on function public.is_valid_customer_phone(text) from public;
revoke all on function public.require_registration_contacts() from public;


-- Data di nascita obbligatoria in registrazione solo per privati (Fidelity/Menja Club).
alter table public.profiles add column if not exists birth_date date;
alter table public.customers add column if not exists birth_date date;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles(id,email,full_name,phone,delivery_address,vat_number,birth_date,role,customer_type,approved)
  values(new.id,new.email,coalesce(new.raw_user_meta_data->>'full_name',''),
    nullif(new.raw_user_meta_data->>'phone',''),nullif(new.raw_user_meta_data->>'delivery_address',''),
    nullif(new.raw_user_meta_data->>'vat_number',''),
    case when new.raw_user_meta_data->>'customer_type'='privato'
      then nullif(new.raw_user_meta_data->>'birth_date','')::date else null end,
    'cliente',nullif(new.raw_user_meta_data->>'customer_type',''),false)
  on conflict(id) do update set email=excluded.email,
    full_name=coalesce(nullif(public.profiles.full_name,''),excluded.full_name),
    phone=coalesce(public.profiles.phone,excluded.phone),
    delivery_address=coalesce(public.profiles.delivery_address,excluded.delivery_address),
    vat_number=coalesce(public.profiles.vat_number,excluded.vat_number),
    birth_date=coalesce(public.profiles.birth_date,excluded.birth_date);
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

create or replace function public.require_registration_contacts()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if new.role='cliente' then
    if nullif(trim(coalesce(new.email,'')),'') is null
       or trim(new.email) !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
      raise exception 'Email obbligatoria e valida per la registrazione';
    end if;
    if not public.is_valid_customer_phone(new.phone) then
      raise exception 'Numero di telefono obbligatorio e valido per la registrazione';
    end if;
    if new.customer_type='privato' then
      if new.birth_date is null or new.birth_date > current_date - interval '14 years'
         or new.birth_date < current_date - interval '110 years' then
        raise exception 'Data di nascita obbligatoria e valida per i clienti privati';
      end if;
    else
      new.birth_date := null;
    end if;
    new.email := lower(trim(new.email));
    new.phone := trim(new.phone);
  end if;
  return new;
end $$;
drop trigger if exists profiles_require_registration_contacts on public.profiles;
create trigger profiles_require_registration_contacts
before insert on public.profiles
for each row execute function public.require_registration_contacts();

create or replace function public.approve_profile_with_price(
  p_profile_id uuid,
  p_product_id uuid default null,
  p_custom_unit_price numeric default null,
  p_discount_percent numeric default null,
  p_price_note text default null,
  p_link_mode text default 'auto',
  p_existing_customer_id uuid default null
)
returns public.profiles
language plpgsql security definer set search_path = public
as $$
declare
  profile_row public.profiles;
  customer_row public.customers;
  product_row public.products;
  v_customer_type text;
  exact_count int := 0;
  possible_count int := 0;
  already_approved boolean := false;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_link_mode not in ('auto','existing','new') then raise exception 'Modalità collegamento non valida'; end if;
  if p_custom_unit_price is not null and p_custom_unit_price < 0 then raise exception 'Prezzo personalizzato non valido'; end if;
  if p_discount_percent is not null and (p_discount_percent < 0 or p_discount_percent > 100) then
    raise exception 'Sconto non valido: deve essere tra 0 e 100%%';
  end if;

  select * into profile_row from public.profiles where id=p_profile_id for update;
  if profile_row.id is null then raise exception 'Registrazione inesistente'; end if;
  if profile_row.role='admin' then raise exception 'Account amministratore non approvabile come cliente'; end if;
  already_approved := profile_row.approved;
  v_customer_type := coalesce(profile_row.customer_type,'privato');

  if p_product_id is not null then
    select * into product_row from public.products where id=p_product_id;
    if product_row.id is null then raise exception 'Prodotto inesistente'; end if;
  elsif p_custom_unit_price is not null or p_discount_percent is not null then
    raise exception 'Seleziona il prodotto per il prezzo personalizzato';
  end if;

  -- Account già collegato: riusa quel cliente, mai crearne un altro.
  if profile_row.customer_id is not null then
    select * into customer_row from public.customers where id=profile_row.customer_id for update;
  end if;

  if customer_row.id is null and p_link_mode='existing' then
    if p_existing_customer_id is null then raise exception 'Seleziona il cliente esistente da collegare'; end if;
    select * into customer_row from public.customers where id=p_existing_customer_id for update;
    if customer_row.id is null then raise exception 'Cliente esistente inesistente'; end if;
    -- Il collegamento manuale è consentito solo per un possibile duplicato reale.
    if not (
      public.normalize_customer_name(customer_row.name)=public.normalize_customer_name(profile_row.full_name)
      or public.normalize_customer_name(customer_row.contact_name)=public.normalize_customer_name(profile_row.full_name)
      or (public.normalize_customer_phone(customer_row.phone) is not null
          and public.normalize_customer_phone(customer_row.phone)=public.normalize_customer_phone(profile_row.phone))
      or lower(coalesce(customer_row.email,''))=lower(profile_row.email)
    ) then raise exception 'Il cliente selezionato non coincide per nome, telefono o email'; end if;
  end if;

  if customer_row.id is null and p_link_mode='auto' then
    select count(*) into exact_count from public.customers c
    where c.type=v_customer_type
      and public.normalize_customer_phone(c.phone) is not null
      and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(profile_row.phone)
      and (public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
        or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name));

    if exact_count=1 then
      select c.* into customer_row from public.customers c
      where c.type=v_customer_type
        and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(profile_row.phone)
        and (public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
          or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name))
      for update;
    else
      select count(*) into possible_count from public.customers c
      where public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
         or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name)
         or (public.normalize_customer_phone(c.phone) is not null
             and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(profile_row.phone))
         or lower(coalesce(c.email,''))=lower(profile_row.email);
      if possible_count>0 then
        raise exception 'POSSIBLE_DUPLICATE: scegli se collegare a un cliente esistente o crearne uno nuovo';
      end if;
    end if;
  end if;

  if customer_row.id is not null and exists (
    select 1 from public.profiles p
    where p.customer_id=customer_row.id and p.id<>p_profile_id
      and p.approved and p.role='cliente'
  ) then raise exception 'Cliente già collegato a un altro account approvato'; end if;

  if customer_row.id is null then
    insert into public.customers(name,type,email,phone,delivery_address,address,vat_number,birth_date,active)
    values(coalesce(nullif(profile_row.full_name,''),profile_row.email),v_customer_type,profile_row.email,
      coalesce(profile_row.phone,''),coalesce(profile_row.delivery_address,''),
      coalesce(profile_row.delivery_address,''),coalesce(profile_row.vat_number,''),case when v_customer_type='privato' then profile_row.birth_date else null end,true)
    returning * into customer_row;
  else
    -- Integra solo campi vuoti: nome, tipo, storico, prezzi, Fidelity, Club e chat restano quelli esistenti.
    update public.customers set
      email=coalesce(nullif(trim(coalesce(email,'')),''),profile_row.email),
      phone=coalesce(nullif(trim(coalesce(phone,'')),''),nullif(profile_row.phone,'')),
      delivery_address=coalesce(nullif(trim(coalesce(delivery_address,'')),''),nullif(profile_row.delivery_address,'')),
      address=coalesce(nullif(trim(coalesce(address,'')),''),nullif(profile_row.delivery_address,'')),
      vat_number=coalesce(nullif(trim(coalesce(vat_number,'')),''),nullif(profile_row.vat_number,'')),
      contact_name=case when type='azienda'
        then coalesce(nullif(trim(coalesce(contact_name,'')),''),nullif(profile_row.full_name,''))
        else contact_name end,
      birth_date=case when type='privato' then coalesce(birth_date,profile_row.birth_date) else null end,
      active=true
    where id=customer_row.id returning * into customer_row;
    v_customer_type := customer_row.type;
  end if;

  if p_product_id is not null then
    if p_custom_unit_price is null and p_discount_percent is null then
      delete from public.customer_product_prices where customer_id=customer_row.id and product_id=p_product_id;
    else
      insert into public.customer_product_prices(customer_id,product_id,custom_unit_price,discount_percent,note,created_by,updated_at)
      values(customer_row.id,p_product_id,p_custom_unit_price,p_discount_percent,
        nullif(trim(coalesce(p_price_note,'')),''),auth.uid(),now())
      on conflict(customer_id,product_id) do update set
        custom_unit_price=excluded.custom_unit_price,discount_percent=excluded.discount_percent,
        note=excluded.note,created_by=excluded.created_by,updated_at=now();
    end if;
  end if;

  update public.profiles set approved=true,customer_id=customer_row.id,role='cliente',customer_type=v_customer_type
  where id=p_profile_id returning * into profile_row;

  if v_customer_type='privato' then
    insert into public.fidelity_accounts(customer_id) values(customer_row.id)
    on conflict(customer_id) do nothing;
  end if;

  if v_customer_type='privato' and profile_row.birth_date is not null
     and customer_row.birth_date is not null and customer_row.birth_date<>profile_row.birth_date
     and not already_approved then
    insert into public.notifications(recipient_role,title,body,link_section)
    values('admin','Conflitto data di nascita',
      'La data dichiarata in registrazione differisce da quella già in archivio per '||customer_row.name||'. È stata mantenuta quella esistente.','customers');
  end if;
  if not already_approved then
    insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
    values('cliente',customer_row.id,'Account approvato','Ora puoi ordinare e chattare con Menja i Mut.','dashboard');
  end if;
  return profile_row;
end $$;

revoke all on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) from public;
revoke all on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) from anon;
grant execute on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) to authenticated;


-- Migrazione 20261230_punti_cliente_scheda: aggiornamento punti dalla scheda cliente
-- Gestionale Menja i Mut — aggiornamento punti dalla scheda cliente (30/12/2026)
-- RPC atomica admin: aggiungi / togli / imposta saldo, motivo obbligatorio,
-- chiave anti-doppio (idempotency_key univoca sui movimenti Fidelity).
-- Solo clienti privati: le aziende vengono rifiutate lato server.
-- Idempotente: può essere rieseguita. Non cancella dati.
-- Eseguire in Supabase Dashboard > SQL Editor (dopo la migrazione Fidelity privati).
begin;

create or replace function public.admin_update_fidelity_points(
  p_customer_id uuid,
  p_mode text,
  p_points int,
  p_reason text,
  p_idempotency_key text
)
returns public.fidelity_transactions
language plpgsql security definer set search_path = public as $$
declare
  tx public.fidelity_transactions;
  account public.fidelity_accounts;
  delta int;
  new_balance int;
  ctype text;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_mode not in ('add','subtract','set') then raise exception 'Operazione punti non valida'; end if;
  if p_points is null or p_points < 0 or p_points > 100000 then raise exception 'Quantità punti non valida'; end if;
  if p_mode <> 'set' and p_points = 0 then raise exception 'Quantità punti non valida'; end if;
  if nullif(trim(coalesce(p_reason,'')),'') is null then raise exception 'Motivo obbligatorio'; end if;
  if nullif(trim(coalesce(p_idempotency_key,'')),'') is null then raise exception 'Chiave anti-doppio mancante'; end if;

  select type into ctype from public.customers where id = p_customer_id;
  if ctype is distinct from 'privato' then
    raise exception 'Fidelity disponibile solo per clienti privati';
  end if;

  -- Anti-doppio: stessa chiave già registrata = restituisci il movimento esistente.
  select * into tx from public.fidelity_transactions where idempotency_key = p_idempotency_key;
  if tx.id is not null then
    if tx.customer_id <> p_customer_id then raise exception 'Chiave anti-doppio già usata per un altro cliente'; end if;
    return tx;
  end if;

  perform public.expire_fidelity_points_internal(p_customer_id);
  account := public.fidelity_ensure_account(p_customer_id); -- blocca la riga account

  -- Ricontrollo dopo il blocco (doppio invio concorrente).
  select * into tx from public.fidelity_transactions where idempotency_key = p_idempotency_key;
  if tx.id is not null then return tx; end if;

  delta := case p_mode
    when 'add' then p_points
    when 'subtract' then -p_points
    else p_points - account.points_balance
  end;
  if delta = 0 then raise exception 'Il saldo è già % punti', account.points_balance; end if;
  if account.points_balance + delta < 0 then raise exception 'Punti insufficienti'; end if;

  if delta > 0 then
    tx := public.fidelity_add_points(
      p_customer_id, delta, 'manual_add', trim(p_reason), null,
      p_idempotency_key, auth.uid()
    );
  else
    new_balance := public.fidelity_consume_points(p_customer_id, abs(delta));
    insert into public.fidelity_transactions(
      customer_id, type, points, balance_after, reason, idempotency_key, created_by
    ) values (
      p_customer_id, 'manual_subtract', delta, new_balance, trim(p_reason),
      p_idempotency_key, auth.uid()
    )
    on conflict (idempotency_key) do nothing
    returning * into tx;
    if tx.id is null then
      select * into tx from public.fidelity_transactions where idempotency_key = p_idempotency_key;
      return tx;
    end if;
  end if;

  insert into public.notifications(recipient_role, recipient_customer_id, title, body, link_section)
  values ('cliente', p_customer_id, 'Punti Fidelity aggiornati',
          'Il tuo saldo Fidelity è ora di ' || tx.balance_after || ' punti. ' || trim(p_reason),
          'fidelity');
  return tx;
end $$;

revoke all on function public.admin_update_fidelity_points(uuid,text,int,text,text) from public;
revoke all on function public.admin_update_fidelity_points(uuid,text,int,text,text) from anon;
grant execute on function public.admin_update_fidelity_points(uuid,text,int,text,text) to authenticated;

commit;

-- ===== Notifiche compleanno solo Menja Club attivi 2026-12-30 =====
-- Gestionale Menja i Mut — notifiche compleanno solo Menja Club attivi
-- Idempotente e gratuito: pg_cron controlla ogni 15 minuti; dalle 08:00
-- Europe/Rome crea una sola notifica admin per cliente/anno nel giorno del
-- compleanno. La notifica attiva il trigger Web Push già esistente e, ad app
-- aperta, l'allarme admin con 2 sirene. Clienti senza Menja Club attivo,
-- aziende e clienti senza data di nascita sono esclusi.
-- Nessun segreto in questo file: riusa Vault/Edge Function send-push esistenti.
begin;

create extension if not exists pg_cron;

alter table public.notifications
  add column if not exists birthday_key text,
  add column if not exists birthday_customer_id uuid references public.customers(id) on delete cascade,
  add column if not exists birthday_for_date date,
  add column if not exists birthday_year int;
create unique index if not exists uq_notifications_birthday_key
  on public.notifications(birthday_key) where birthday_key is not null;
create index if not exists idx_notifications_birthday_customer
  on public.notifications(birthday_customer_id, birthday_year);

-- 29 febbraio: negli anni non bisestili compleanno e buono cadono il 28 febbraio,
-- coerente con menja_club_birthday_in_year già usato per il buono.
create or replace function public.customer_birthday_in_year(p_birth_date date, p_year int)
returns date
language plpgsql immutable set search_path = public as $$
declare result date;
begin
  if p_birth_date is null then return null; end if;
  begin
    result := make_date(p_year, extract(month from p_birth_date)::int, extract(day from p_birth_date)::int);
  exception when datetime_field_overflow then
    result := make_date(p_year, 2, 28);
  end;
  return result;
end $$;
revoke all on function public.customer_birthday_in_year(date,int) from public, anon, authenticated;

-- Anteprima/creazione per una data. p_dry_run=true non scrive nulla (nemmeno
-- il buono). In creazione, per i soli Menja Club attivi, assicura il buono
-- compleanno con la funzione esistente, senza duplicarlo.
create or replace function public.customer_birthday_notifications_for_date(
  p_date date,
  p_dry_run boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  row_customer record;
  membership public.menja_club_memberships;
  voucher public.menja_club_vouchers;
  age_years int;
  voucher_text text;
  voucher_state text;
  inserted_id uuid;
  created_count int := 0;
  items jsonb := '[]'::jsonb;
begin
  if p_date is null then raise exception 'Data compleanno mancante'; end if;

  for row_customer in
    select c.*
      from public.customers c
     where c.type = 'privato'
       and coalesce(c.active, true)
       and c.birth_date is not null
       and public.customer_birthday_in_year(c.birth_date, extract(year from p_date)::int) = p_date
       and exists (
         select 1 from public.menja_club_memberships m
          where m.customer_id = c.id
            and m.status = 'active'
            and (m.expires_at is null or m.expires_at::date >= p_date)
       )
     order by c.name
  loop
    select * into membership
      from public.menja_club_memberships m
     where m.customer_id = row_customer.id
       and m.status = 'active'
       and (m.expires_at is null or m.expires_at::date >= p_date)
     order by m.activated_at desc nulls last, m.created_at desc
     limit 1;

    -- Solo Menja Club attivi: se nel frattempo non è più attivo, nessuna notifica.
    if membership.id is null then
      continue;
    end if;

    if not p_dry_run then
      voucher := public.menja_club_ensure_birthday_voucher(membership.id);
    else
      select * into voucher
        from public.menja_club_vouchers v
       where v.membership_id = membership.id and v.type = 'birthday';
    end if;

    if voucher.id is null then
      voucher_state := case when p_dry_run then 'da_creare' else 'da_verificare' end;
      voucher_text := case when p_dry_run
        then 'Menja Club attivo · buono compleanno verrà creato/verificato'
        else 'Menja Club attivo · buono compleanno da verificare' end;
    elsif voucher.status = 'used' then
      voucher_state := 'usato';
      voucher_text := 'Menja Club attivo · buono compleanno già usato';
    elsif voucher.status = 'cancelled' or voucher.expires_at < p_date then
      voucher_state := 'scaduto';
      voucher_text := 'Menja Club attivo · buono compleanno scaduto il ' || to_char(voucher.expires_at,'DD/MM/YYYY');
    elsif voucher.valid_from > p_date then
      voucher_state := 'in_arrivo';
      voucher_text := 'Menja Club attivo · buono compleanno dal ' || to_char(voucher.valid_from,'DD/MM/YYYY') ||
                      ' al ' || to_char(voucher.expires_at,'DD/MM/YYYY');
    else
      voucher_state := 'disponibile';
      voucher_text := 'Menja Club attivo · buono compleanno disponibile: 1 base gratis fino al ' ||
                      to_char(voucher.expires_at,'DD/MM/YYYY');
    end if;

    age_years := extract(year from p_date)::int - extract(year from row_customer.birth_date)::int;
    if age_years < 0 or age_years > 120 then age_years := null; end if;

    inserted_id := null;
    if not p_dry_run then
      insert into public.notifications(
        recipient_role, recipient_customer_id, title, body, link_section,
        birthday_key, birthday_customer_id, birthday_for_date, birthday_year
      ) values (
        'admin', row_customer.id,
        '🎂 Compleanno oggi: ' || row_customer.name,
        row_customer.name ||
          case when age_years is not null then ' compie ' || age_years || ' anni' else ' festeggia il compleanno' end ||
          ' · ' || voucher_text || '. Apri la scheda cliente, la chat o invia gli auguri.',
        'customers',
        'birthday:' || row_customer.id::text || ':' || extract(year from p_date)::int::text,
        row_customer.id, p_date, extract(year from p_date)::int
      )
      on conflict(birthday_key) where birthday_key is not null do nothing
      returning id into inserted_id;
      if inserted_id is not null then created_count := created_count + 1; end if;
    end if;

    items := items || jsonb_build_array(jsonb_build_object(
      'customer_id', row_customer.id,
      'customer_name', row_customer.name,
      'birth_date', row_customer.birth_date,
      'birthday_date', p_date,
      'age', age_years,
      'menja_club_status', 'active',
      'voucher_state', voucher_state,
      'voucher_text', voucher_text,
      'notification_created', inserted_id is not null,
      'notification_id', inserted_id
    ));
  end loop;

  return jsonb_build_object(
    'date', p_date,
    'dry_run', p_dry_run,
    'eligible_customers', jsonb_array_length(items),
    'notifications_created', created_count,
    'items', items
  );
end $$;
revoke all on function public.customer_birthday_notifications_for_date(date,boolean)
  from public, anon, authenticated;

-- Controllo giornaliero: chiamato da pg_cron ogni 15 minuti, agisce solo
-- dalle 08:00 Europe/Rome del giorno del compleanno. Anti-duplicato per anno.
create or replace function public.create_customer_birthday_notifications(p_now timestamptz default now())
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  local_now timestamp;
  result jsonb;
begin
  local_now := p_now at time zone 'Europe/Rome';
  if local_now::time < time '08:00' then return 0; end if;
  result := public.customer_birthday_notifications_for_date(local_now::date, false);
  return coalesce((result->>'notifications_created')::int, 0);
end $$;
revoke all on function public.create_customer_birthday_notifications(timestamptz)
  from public, anon, authenticated;

-- Test sicuro per Massimo/admin: anteprima senza scrivere (predefinita) oppure
-- creazione controllata per una data. Solo amministratore; anti-duplicato attivo.
create or replace function public.admin_test_customer_birthday_notifications(
  p_date date default null,
  p_dry_run boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare target_date date;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  target_date := coalesce(p_date, (now() at time zone 'Europe/Rome')::date);
  return public.customer_birthday_notifications_for_date(target_date, coalesce(p_dry_run, true));
end $$;
revoke all on function public.admin_test_customer_birthday_notifications(date,boolean)
  from public, anon;
grant execute on function public.admin_test_customer_birthday_notifications(date,boolean)
  to authenticated;

-- Cron gratuito Supabase: ogni 15 minuti UTC; la funzione decide in Europe/Rome
-- e crea l'avviso dalle 08:00 del compleanno, una sola volta per cliente/anno.
do $$
declare existing_job_id bigint;
begin
  select jobid into existing_job_id from cron.job
   where jobname = 'menja-customer-birthdays' limit 1;
  if existing_job_id is not null then
    perform cron.unschedule(existing_job_id);
  end if;
  perform cron.schedule(
    'menja-customer-birthdays',
    '*/15 * * * *',
    'select public.create_customer_birthday_notifications(now());'
  );
exception when others then
  raise notice 'pg_cron non configurato automaticamente (%). Abilita pg_cron in Supabase e riesegui la migrazione.', sqlerrm;
end $$;

-- Controllo immediato: se oggi è già oltre le 08:00 Europe/Rome, crea gli
-- avvisi di oggi per i soli Menja Club attivi con compleanno oggi.
select public.create_customer_birthday_notifications(now());

commit;

-- Gestionale Menja i Mut — ordine minimo privati: 2 basi (aziende: 50, invariato)
-- Idempotente. Controllo anti-bypass sul TOTALE dell'ordine (somma delle righe),
-- differito a fine transazione: un ordine multi-prodotto 1+1 in una sola
-- transazione è valido, un totale finale sotto il minimo viene rifiutato e
-- l'intera transazione (anche create_order_atomic) va in rollback.
-- Gli ordini annullati e gli ordini ancora senza righe non vengono bloccati
-- (l'app crea ordine e riga in due richieste separate nel percorso fallback:
-- è l'inserimento della riga sotto minimo a essere rifiutato).
begin;

create or replace function public.validate_order_minimum_total()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  oid uuid;
  ctype text;
  ostatus text;
  total_qty int;
  minimum_qty int;
begin
  if tg_table_name = 'orders' then
    oid := new.id;
  elsif tg_op = 'DELETE' then
    oid := old.order_id;
  else
    oid := new.order_id;
  end if;

  select c.type, o.status into ctype, ostatus
    from public.orders o
    join public.customers c on c.id = o.customer_id
   where o.id = oid;
  if ctype is null then
    -- Ordine eliminato (cascade) o cliente inesistente: niente da validare.
    return coalesce(new, old);
  end if;
  if ostatus = 'annullato' then
    return coalesce(new, old);
  end if;

  select coalesce(sum(quantity), 0) into total_qty
    from public.order_items
   where order_id = oid;

  minimum_qty := case when ctype = 'azienda' then 50 else 2 end;
  if total_qty > 0 and total_qty < minimum_qty then
    if ctype = 'azienda' then
      raise exception 'Ordine minimo aziende: 50 basi';
    else
      raise exception 'Ordine minimo privati: 2 basi. Non è possibile ordinare 1 sola base.';
    end if;
  end if;
  return coalesce(new, old);
end $$;
revoke all on function public.validate_order_minimum_total() from public, anon, authenticated;

drop trigger if exists trg_validate_order_minimum_items on public.order_items;
create constraint trigger trg_validate_order_minimum_items
  after insert or update or delete on public.order_items
  deferrable initially deferred
  for each row execute function public.validate_order_minimum_total();

drop trigger if exists trg_validate_order_minimum_order_insert on public.orders;
create constraint trigger trg_validate_order_minimum_order_insert
  after insert on public.orders
  deferrable initially deferred
  for each row execute function public.validate_order_minimum_total();

-- Cambio cliente o riattivazione di un ordine annullato: rivalida il totale.
-- I normali cambi di stato di ordini storici non vengono bloccati.
drop trigger if exists trg_validate_order_minimum_order_update on public.orders;
create constraint trigger trg_validate_order_minimum_order_update
  after update on public.orders
  deferrable initially deferred
  for each row
  when (old.customer_id is distinct from new.customer_id
        or (old.status = 'annullato' and new.status <> 'annullato'))
  execute function public.validate_order_minimum_total();

commit;

-- Completamento obbligatorio dati clienti già registrati (2026-12-30).
-- Gestionale Menja i Mut — completamento obbligatorio dati clienti già registrati.
-- Al prossimo accesso: email + telefono per tutti, data di nascita solo privati.
-- Le aziende non inseriscono la data di nascita. L'admin non viene mai bloccato.
-- Idempotente: rieseguibile senza duplicare clienti/account.
begin;

create extension if not exists unaccent;

alter table public.profiles add column if not exists phone text;
alter table public.profiles add column if not exists delivery_address text;
alter table public.profiles add column if not exists vat_number text;
alter table public.profiles add column if not exists birth_date date;
alter table public.profiles add column if not exists contact_email text;
alter table public.customers add column if not exists birth_date date;

create or replace function public.normalize_customer_name(value text)
returns text language sql stable as $$
  select nullif(trim(regexp_replace(
    regexp_replace(lower(public.unaccent(coalesce(value,''))), '[^a-z0-9]+', ' ', 'g'),
    '\m(srl|spa|snc|sas|scarl|ditta|impresa)\M', ' ', 'g'
  )), '')
$$;

create or replace function public.normalize_customer_phone(value text)
returns text language plpgsql immutable as $$
declare digits text := regexp_replace(coalesce(value,''), '[^0-9]', '', 'g');
begin
  if digits like '0039%' then digits := substr(digits,5);
  elsif digits like '39%' and length(digits) > 10 then digits := substr(digits,3);
  end if;
  return nullif(digits,'');
end $$;

create or replace function public.is_valid_customer_email(value text)
returns boolean language sql immutable as $$
  select coalesce(trim(value),'') ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
$$;

create or replace function public.is_valid_customer_phone(value text)
returns boolean language plpgsql immutable as $$
declare
  raw text := trim(coalesce(value,''));
  digits text := regexp_replace(raw, '[^0-9]', '', 'g');
begin
  if raw !~ '^\+?[0-9][0-9 .()/-]*$' then return false; end if;
  if left(raw,1)='+' then
    return length(digits) between 8 and 15 and left(digits,1)<>'0';
  end if;
  if digits like '0039%' then
    return length(substr(digits,5)) between 9 and 11;
  end if;
  return left(digits,1) in ('0','3') and length(digits) between 9 and 11;
end $$;

create or replace function public.is_valid_customer_birth_date(value date)
returns boolean language sql stable as $$
  select value is not null
     and value <= (current_date - interval '14 years')::date
     and value >= (current_date - interval '110 years')::date
$$;

-- Salva in modo atomico profilo + scheda cliente collegata.
-- Se l'email inserita è diversa da quella di accesso diventa email di contatto
-- (profiles.contact_email + customers.email): profiles.email/login NON cambia
-- e l'admin riceve una notifica. Nessun nuovo cliente se esiste già il collegamento.
create or replace function public.complete_my_customer_data(
  p_email text,
  p_phone text,
  p_birth_date date default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  profile_row public.profiles;
  customer_row public.customers;
  account_email text;
  clean_email text := lower(trim(coalesce(p_email,'')));
  clean_phone text := trim(coalesce(p_phone,''));
  v_customer_type text;
  email_differs boolean := false;
  duplicate_warning boolean := false;
  candidate_count int := 0;
  possible_count int := 0;
  old_contact_email text;
  created_customer boolean := false;
  linked_customer boolean := false;
begin
  if auth.uid() is null then raise exception 'Accesso richiesto'; end if;

  select * into profile_row from public.profiles where id=auth.uid() for update;
  if profile_row.id is null then raise exception 'Profilo inesistente'; end if;
  if profile_row.role='admin' then
    return jsonb_build_object('complete',true,'admin',true,'email_differs',false);
  end if;

  select lower(email) into account_email from auth.users where id=auth.uid();
  account_email := coalesce(account_email, lower(profile_row.email));
  old_contact_email := lower(coalesce(profile_row.contact_email,''));

  if not public.is_valid_customer_email(clean_email) then
    raise exception 'Inserisci un indirizzo email valido: è obbligatorio.';
  end if;
  if not public.is_valid_customer_phone(clean_phone) then
    raise exception 'Inserisci un numero di telefono valido: è obbligatorio.';
  end if;

  if profile_row.customer_id is not null then
    select * into customer_row from public.customers where id=profile_row.customer_id for update;
  end if;
  v_customer_type := coalesce(customer_row.type, profile_row.customer_type, 'privato');
  if v_customer_type not in ('privato','azienda') then v_customer_type := 'privato'; end if;

  if v_customer_type='privato' then
    if not public.is_valid_customer_birth_date(p_birth_date) then
      raise exception 'Inserisci la data di nascita: è obbligatoria per i privati.';
    end if;
  else
    p_birth_date := null;
  end if;

  -- Account approvato ma senza scheda: collega una scheda esistente univoca
  -- (nome+telefono oppure email coincidente), altrimenti creala una sola volta.
  -- Se esiste un possibile doppione ambiguo non crea nulla e chiede l'admin.
  if profile_row.approved and customer_row.id is null then
    select count(*) into candidate_count
    from public.customers c
    where c.type=v_customer_type
      and not exists (
        select 1 from public.profiles p
        where p.customer_id=c.id and p.id<>profile_row.id
          and p.approved and p.role='cliente'
      )
      and (
        (public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(clean_phone)
          and (public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
            or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name)))
        or lower(coalesce(c.email,'')) in (clean_email, account_email)
      );

    if candidate_count=1 then
      select c.* into customer_row
      from public.customers c
      where c.type=v_customer_type
        and not exists (
          select 1 from public.profiles p
          where p.customer_id=c.id and p.id<>profile_row.id
            and p.approved and p.role='cliente'
        )
        and (
          (public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(clean_phone)
            and (public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
              or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name)))
          or lower(coalesce(c.email,'')) in (clean_email, account_email)
        )
      for update;
      linked_customer := true;
    elsif candidate_count>1 then
      raise exception 'Esistono più schede cliente coincidenti: contatta Menja i Mut per il collegamento, così non creiamo doppioni.';
    else
      select count(*) into possible_count
      from public.customers c
      where public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
         or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name)
         or (public.normalize_customer_phone(c.phone) is not null
             and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(clean_phone))
         or lower(coalesce(c.email,'')) in (clean_email, account_email);
      if possible_count>0 then
        raise exception 'Possibile scheda cliente già presente: contatta Menja i Mut per il collegamento, così non creiamo doppioni.';
      end if;

      insert into public.customers(
        name,type,email,phone,delivery_address,address,vat_number,birth_date,active
      ) values (
        coalesce(nullif(profile_row.full_name,''),clean_email),v_customer_type,clean_email,clean_phone,
        coalesce(profile_row.delivery_address,''),coalesce(profile_row.delivery_address,''),
        coalesce(profile_row.vat_number,''),p_birth_date,true
      ) returning * into customer_row;
      created_customer := true;
    end if;
  end if;

  if customer_row.id is not null and exists (
    select 1 from public.profiles p
    where p.customer_id=customer_row.id and p.id<>profile_row.id
      and p.approved and p.role='cliente'
  ) then
    raise exception 'Cliente già collegato a un altro account approvato: contatta Menja i Mut.';
  end if;

  email_differs := clean_email is distinct from account_email;

  if customer_row.id is not null then
    select exists (
      select 1 from public.customers c
      where c.id<>customer_row.id
        and (lower(coalesce(c.email,''))=clean_email
          or (public.normalize_customer_phone(c.phone) is not null
              and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(clean_phone)))
    ) into duplicate_warning;
  end if;

  update public.profiles as profile_to_update
     set phone=clean_phone,
         contact_email=clean_email,
         birth_date=p_birth_date,
         customer_type=v_customer_type,
         customer_id=coalesce(customer_row.id, profile_to_update.customer_id)
   where profile_to_update.id=profile_row.id;

  if customer_row.id is not null then
    update public.customers
       set email=clean_email,
           phone=clean_phone,
           birth_date=p_birth_date
     where id=customer_row.id
     returning * into customer_row;

    if v_customer_type='privato' and to_regclass('public.fidelity_accounts') is not null then
      insert into public.fidelity_accounts(customer_id,points_balance,lifetime_earned,lifetime_redeemed)
      values(customer_row.id,0,0,0)
      on conflict (customer_id) do nothing;
    end if;
  end if;

  -- Segnala all'admin solo quando cambia qualcosa: email contatto diversa
  -- dal login oppure recapiti coincidenti con un'altra scheda (possibile doppione).
  if (email_differs and old_contact_email is distinct from clean_email) or duplicate_warning then
    insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
    values(
      'admin',customer_row.id,
      case when duplicate_warning then 'Dati cliente da verificare' else 'Email contatto diversa dal login' end,
      coalesce(nullif(profile_row.full_name,''),account_email)
        || ' ha completato i dati. Email di accesso: ' || account_email
        || ' · email di contatto: ' || clean_email
        || ' · telefono: ' || clean_phone
        || case when duplicate_warning
             then '. Email o telefono coincidono anche con un''altra scheda: controlla che non sia un doppione.'
             else '. Il login resta con l''email di accesso.' end,
      'customers'
    );
  end if;

  return jsonb_build_object(
    'complete',true,
    'customer_id',customer_row.id,
    'customer_type',v_customer_type,
    'email',clean_email,
    'account_email',account_email,
    'email_differs',email_differs,
    'duplicate_warning',duplicate_warning,
    'created_customer',created_customer,
    'linked_customer',linked_customer
  );
end $$;
revoke all on function public.complete_my_customer_data(text,text,date) from public, anon;
grant execute on function public.complete_my_customer_data(text,text,date) to authenticated;

-- Anti-bypass ordini: un cliente con dati incompleti non può ordinare nemmeno
-- saltando la schermata. Gli ordini creati dall'admin non vengono bloccati.
create or replace function public.guard_customer_order_data_complete()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  creator public.profiles;
  customer_row public.customers;
begin
  if new.created_by is null then return new; end if;
  select * into creator from public.profiles where id=new.created_by;
  if creator.id is null or creator.role='admin' then return new; end if;
  select * into customer_row from public.customers where id=new.customer_id;
  if customer_row.id is null then return new; end if;
  if not public.is_valid_customer_email(customer_row.email)
     or not public.is_valid_customer_phone(customer_row.phone)
     or not public.is_valid_customer_phone(creator.phone)
     or (customer_row.type='privato' and (
          not public.is_valid_customer_birth_date(customer_row.birth_date)
          or not public.is_valid_customer_birth_date(creator.birth_date))) then
    raise exception 'Completa prima email, telefono% : apri l''app e inserisci i dati obbligatori.',
      case when customer_row.type='privato' then ' e data di nascita' else '' end;
  end if;
  return new;
end $$;
revoke all on function public.guard_customer_order_data_complete() from public, anon, authenticated;

drop trigger if exists trg_guard_customer_order_data_complete on public.orders;
create trigger trg_guard_customer_order_data_complete
  before insert on public.orders
  for each row execute function public.guard_customer_order_data_complete();

commit;

-- Gestionale Menja i Mut — monitoraggio memoria database Supabase
-- Idempotente e gratuito. Riferimento piano Free: 500 MB (524288000 byte).
-- La percentuale è una stima rispetto a quel riferimento: il limite reale
-- dipende dal piano Supabase attivo. pg_database_size include tabelle,
-- indici e schemi di sistema/auth; non misura Storage file, banda o backup.
-- Controllo giornaliero pg_cron alle 08:00 Europe/Rome. Avvisi admin a
-- 70%, 85% e 95%, anti-duplicato per soglia/mese. La notifica inserita
-- attiva il trigger Web Push esistente e, ad app aperta, l'allarme 2 sirene.

create extension if not exists pg_cron;

alter table public.notifications
  add column if not exists storage_key text,
  add column if not exists storage_threshold int,
  add column if not exists storage_percent numeric,
  add column if not exists storage_for_month date;
create unique index if not exists uq_notifications_storage_key
  on public.notifications(storage_key) where storage_key is not null;
create index if not exists idx_notifications_storage_month
  on public.notifications(storage_for_month, storage_threshold);

-- Stato memoria senza controllo utente: usato dal cron e dalla RPC admin.
-- Non esporre direttamente: revoke sotto.
create or replace function public.database_storage_status_internal(
  p_limit_bytes bigint default 524288000
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_limit bigint := greatest(coalesce(p_limit_bytes, 524288000), 1);
  v_database_bytes bigint;
  v_public_bytes bigint;
  v_percent numeric;
  v_threshold int;
  v_tables jsonb;
begin
  v_database_bytes := pg_database_size(current_database());

  select coalesce(sum(pg_total_relation_size(c.oid)), 0)::bigint
    into v_public_bytes
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public'
     and c.relkind in ('r','p','m');

  select coalesce(jsonb_agg(row_to_json(t)::jsonb order by t.total_bytes desc), '[]'::jsonb)
    into v_tables
    from (
      select c.relname as table_name,
             pg_total_relation_size(c.oid)::bigint as total_bytes,
             pg_relation_size(c.oid)::bigint as table_bytes,
             pg_indexes_size(c.oid)::bigint as index_bytes,
             greatest(coalesce(c.reltuples, 0), 0)::bigint as estimated_rows
        from pg_class c
        join pg_namespace n on n.oid = c.relnamespace
       where n.nspname = 'public'
         and c.relkind in ('r','p','m')
       order by pg_total_relation_size(c.oid) desc
       limit 12
    ) t;

  v_percent := round((v_database_bytes::numeric * 100) / v_limit, 2);
  v_threshold := case
    when v_percent >= 95 then 95
    when v_percent >= 85 then 85
    when v_percent >= 70 then 70
    else 0
  end;

  return jsonb_build_object(
    'database_bytes', v_database_bytes,
    'public_schema_bytes', v_public_bytes,
    'limit_bytes', v_limit,
    'limit_mb', round(v_limit::numeric / 1048576, 0),
    'used_mb', round(v_database_bytes::numeric / 1048576, 2),
    'public_schema_mb', round(v_public_bytes::numeric / 1048576, 2),
    'remaining_mb', round(greatest(v_limit - v_database_bytes, 0)::numeric / 1048576, 2),
    'percent', v_percent,
    'threshold', v_threshold,
    'thresholds', jsonb_build_array(70, 85, 95),
    'tables', v_tables,
    'checked_at', now(),
    'estimate_note', 'Stima rispetto al riferimento Free di 500 MB: il limite reale dipende dal piano Supabase attivo. Include tabelle, indici e schemi di sistema/auth; non include file Storage, banda o backup.'
  );
end $$;
revoke all on function public.database_storage_status_internal(bigint)
  from public, anon, authenticated;

-- RPC sicura per l'app: solo amministratore.
create or replace function public.admin_database_storage_status(
  p_limit_bytes bigint default 524288000
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
begin
  if not public.is_admin() then
    raise exception 'Solo amministratore';
  end if;
  return public.database_storage_status_internal(p_limit_bytes);
end $$;
revoke all on function public.admin_database_storage_status(bigint)
  from public, anon;
grant execute on function public.admin_database_storage_status(bigint)
  to authenticated;

-- Crea gli avvisi soglia per un mese. Se in un giorno si saltano più soglie,
-- quelle inferiori vengono registrate già lette e solo la più alta resta
-- non letta: una sola push/allarme, nessun avviso arretrato il giorno dopo.
create or replace function public.check_database_storage_alerts(
  p_now timestamptz default now(),
  p_dry_run boolean default false,
  p_limit_bytes bigint default 524288000
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_status jsonb;
  v_percent numeric;
  v_threshold int;
  v_month date;
  v_item int;
  v_title text;
  v_body text;
  v_advice text;
  v_inserted_id uuid;
  v_created int := 0;
  v_items jsonb := '[]'::jsonb;
begin
  v_status := public.database_storage_status_internal(p_limit_bytes);
  v_percent := coalesce((v_status->>'percent')::numeric, 0);
  v_threshold := coalesce((v_status->>'threshold')::int, 0);
  v_month := date_trunc('month', (p_now at time zone 'Europe/Rome'))::date;

  if v_threshold = 0 then
    return jsonb_build_object(
      'dry_run', coalesce(p_dry_run, false),
      'month', v_month,
      'status', v_status,
      'notifications_created', 0,
      'items', '[]'::jsonb
    );
  end if;

  foreach v_item in array array[70, 85, 95]
  loop
    if v_item <= v_threshold then
      v_advice := case v_item
        when 70 then 'Controlla le tabelle più grandi e prepara archiviazione/paginazione di notifiche, chat e storico vecchi.'
        when 85 then 'Esporta un backup, archivia o pulisci lo storico non necessario e valuta paginazione; il piano a pagamento solo se serve davvero.'
        else 'Intervieni subito: backup completo, archiviazione/pulizia dello storico e valutazione del piano Supabase prima del blocco.'
      end;
      v_title := '⚠ Memoria database al ' || trim(to_char(v_percent, 'FM999990.0')) || '%';
      v_body := 'Database Supabase a circa ' || (v_status->>'used_mb') || ' MB su ' ||
                (v_status->>'limit_mb') || ' MB di riferimento Free (soglia ' || v_item ||
                '% superata). ' || v_advice ||
                ' Percentuale stimata: il limite reale dipende dal piano attivo.';

      v_inserted_id := null;
      if not coalesce(p_dry_run, false) then
        insert into public.notifications(
          recipient_role, recipient_customer_id, title, body, link_section,
          storage_key, storage_threshold, storage_percent, storage_for_month, read_at
        ) values (
          'admin', null, v_title, v_body, 'backup',
          'storage:' || to_char(v_month, 'YYYY-MM') || ':' || v_item::text,
          v_item, v_percent, v_month,
          case when v_item < v_threshold then now() else null end
        )
        on conflict(storage_key) where storage_key is not null do nothing
        returning id into v_inserted_id;
        if v_inserted_id is not null and v_item = v_threshold then
          v_created := v_created + 1;
        end if;
      end if;

      v_items := v_items || jsonb_build_array(jsonb_build_object(
        'threshold', v_item,
        'key', 'storage:' || to_char(v_month, 'YYYY-MM') || ':' || v_item::text,
        'notification_created', v_inserted_id is not null,
        'notification_id', v_inserted_id,
        'unread', v_item = v_threshold
      ));
    end if;
  end loop;

  return jsonb_build_object(
    'dry_run', coalesce(p_dry_run, false),
    'month', v_month,
    'status', v_status,
    'notifications_created', v_created,
    'items', v_items
  );
end $$;
revoke all on function public.check_database_storage_alerts(timestamptz,boolean,bigint)
  from public, anon, authenticated;

-- Wrapper giornaliero: pg_cron chiama ogni ora, agisce solo alle 08:00
-- Europe/Rome (ora solare/legale gestita da Postgres).
create or replace function public.run_daily_database_storage_check(
  p_now timestamptz default now()
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_local timestamp := p_now at time zone 'Europe/Rome';
begin
  if extract(hour from v_local)::int <> 8 then
    return jsonb_build_object('skipped', true, 'reason', 'Controllo giornaliero alle 08:00 Europe/Rome');
  end if;
  return public.check_database_storage_alerts(p_now, false, 524288000);
end $$;
revoke all on function public.run_daily_database_storage_check(timestamptz)
  from public, anon, authenticated;

-- Test sicuro solo admin: anteprima senza scrivere nulla.
create or replace function public.admin_test_database_storage_alerts(
  p_dry_run boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
begin
  if not public.is_admin() then
    raise exception 'Solo amministratore';
  end if;
  return public.check_database_storage_alerts(now(), coalesce(p_dry_run, true), 524288000);
end $$;
revoke all on function public.admin_test_database_storage_alerts(boolean)
  from public, anon;
grant execute on function public.admin_test_database_storage_alerts(boolean)
  to authenticated;

do $$
declare existing_job_id bigint;
begin
  select jobid into existing_job_id from cron.job
   where jobname = 'menja-database-storage-daily' limit 1;
  if existing_job_id is not null then
    perform cron.unschedule(existing_job_id);
  end if;
  perform cron.schedule(
    'menja-database-storage-daily',
    '0 * * * *',
    'select public.run_daily_database_storage_check(now());'
  );
exception when others then
  raise notice 'pg_cron non configurato automaticamente (%). Abilita pg_cron in Supabase e riesegui la migrazione.', sqlerrm;
end $$;

-- Controllo immediato all'attivazione: se una soglia è già superata,
-- Massimo riceve subito l'avviso del mese, senza duplicati.
select public.check_database_storage_alerts(now(), false, 524288000);

-- ===== Audit anomalie 2026-12-30 =====
-- Gestionale Menja i Mut — audit anomalie 2026-12-30
-- Idempotente, gratuito, non cancella dati reali.
-- Corregge: ambiguità customer_type in approvazione, endpoint push arbitrari,
-- guard chat/notifiche su nuove colonne, riferimenti chat coerenti,
-- annullamento ordine cliente limitato al solo stato, scadenza punti e
-- refresh Menja Club giornalieri, timezone database Europe/Rome.
begin;

create or replace function public.approve_profile_with_price(
  p_profile_id uuid,
  p_product_id uuid default null,
  p_custom_unit_price numeric default null,
  p_discount_percent numeric default null,
  p_price_note text default null,
  p_link_mode text default 'auto',
  p_existing_customer_id uuid default null
)
returns public.profiles
language plpgsql security definer set search_path = public
as $$
declare
  profile_row public.profiles;
  customer_row public.customers;
  product_row public.products;
  v_customer_type text;
  exact_count int := 0;
  possible_count int := 0;
  already_approved boolean := false;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_link_mode not in ('auto','existing','new') then raise exception 'Modalità collegamento non valida'; end if;
  if p_custom_unit_price is not null and p_custom_unit_price < 0 then raise exception 'Prezzo personalizzato non valido'; end if;
  if p_discount_percent is not null and (p_discount_percent < 0 or p_discount_percent > 100) then
    raise exception 'Sconto non valido: deve essere tra 0 e 100%%';
  end if;

  select * into profile_row from public.profiles where id=p_profile_id for update;
  if profile_row.id is null then raise exception 'Registrazione inesistente'; end if;
  if profile_row.role='admin' then raise exception 'Account amministratore non approvabile come cliente'; end if;
  already_approved := profile_row.approved;
  v_customer_type := coalesce(profile_row.customer_type,'privato');

  if p_product_id is not null then
    select * into product_row from public.products where id=p_product_id;
    if product_row.id is null then raise exception 'Prodotto inesistente'; end if;
  elsif p_custom_unit_price is not null or p_discount_percent is not null then
    raise exception 'Seleziona il prodotto per il prezzo personalizzato';
  end if;

  -- Account già collegato: riusa quel cliente, mai crearne un altro.
  if profile_row.customer_id is not null then
    select * into customer_row from public.customers where id=profile_row.customer_id for update;
  end if;

  if customer_row.id is null and p_link_mode='existing' then
    if p_existing_customer_id is null then raise exception 'Seleziona il cliente esistente da collegare'; end if;
    select * into customer_row from public.customers where id=p_existing_customer_id for update;
    if customer_row.id is null then raise exception 'Cliente esistente inesistente'; end if;
    -- Il collegamento manuale è consentito solo per un possibile duplicato reale.
    if not (
      public.normalize_customer_name(customer_row.name)=public.normalize_customer_name(profile_row.full_name)
      or public.normalize_customer_name(customer_row.contact_name)=public.normalize_customer_name(profile_row.full_name)
      or (public.normalize_customer_phone(customer_row.phone) is not null
          and public.normalize_customer_phone(customer_row.phone)=public.normalize_customer_phone(profile_row.phone))
      or lower(coalesce(customer_row.email,''))=lower(profile_row.email)
    ) then raise exception 'Il cliente selezionato non coincide per nome, telefono o email'; end if;
  end if;

  if customer_row.id is null and p_link_mode='auto' then
    select count(*) into exact_count from public.customers c
    where c.type=v_customer_type
      and public.normalize_customer_phone(c.phone) is not null
      and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(profile_row.phone)
      and (public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
        or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name));

    if exact_count=1 then
      select c.* into customer_row from public.customers c
      where c.type=v_customer_type
        and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(profile_row.phone)
        and (public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
          or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name))
      for update;
    else
      select count(*) into possible_count from public.customers c
      where public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
         or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name)
         or (public.normalize_customer_phone(c.phone) is not null
             and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(profile_row.phone))
         or lower(coalesce(c.email,''))=lower(profile_row.email);
      if possible_count>0 then
        raise exception 'POSSIBLE_DUPLICATE: scegli se collegare a un cliente esistente o crearne uno nuovo';
      end if;
    end if;
  end if;

  if customer_row.id is not null and exists (
    select 1 from public.profiles p
    where p.customer_id=customer_row.id and p.id<>p_profile_id
      and p.approved and p.role='cliente'
  ) then raise exception 'Cliente già collegato a un altro account approvato'; end if;

  if customer_row.id is null then
    insert into public.customers(name,type,email,phone,delivery_address,address,vat_number,birth_date,active)
    values(coalesce(nullif(profile_row.full_name,''),profile_row.email),v_customer_type,profile_row.email,
      coalesce(profile_row.phone,''),coalesce(profile_row.delivery_address,''),
      coalesce(profile_row.delivery_address,''),coalesce(profile_row.vat_number,''),case when v_customer_type='privato' then profile_row.birth_date else null end,true)
    returning * into customer_row;
  else
    -- Integra solo campi vuoti: nome, tipo, storico, prezzi, Fidelity, Club e chat restano quelli esistenti.
    update public.customers set
      email=coalesce(nullif(trim(coalesce(email,'')),''),profile_row.email),
      phone=coalesce(nullif(trim(coalesce(phone,'')),''),nullif(profile_row.phone,'')),
      delivery_address=coalesce(nullif(trim(coalesce(delivery_address,'')),''),nullif(profile_row.delivery_address,'')),
      address=coalesce(nullif(trim(coalesce(address,'')),''),nullif(profile_row.delivery_address,'')),
      vat_number=coalesce(nullif(trim(coalesce(vat_number,'')),''),nullif(profile_row.vat_number,'')),
      contact_name=case when type='azienda'
        then coalesce(nullif(trim(coalesce(contact_name,'')),''),nullif(profile_row.full_name,''))
        else contact_name end,
      birth_date=case when type='privato' then coalesce(birth_date,profile_row.birth_date) else null end,
      active=true
    where id=customer_row.id returning * into customer_row;
    v_customer_type := customer_row.type;
  end if;

  if p_product_id is not null then
    if p_custom_unit_price is null and p_discount_percent is null then
      delete from public.customer_product_prices where customer_id=customer_row.id and product_id=p_product_id;
    else
      insert into public.customer_product_prices(customer_id,product_id,custom_unit_price,discount_percent,note,created_by,updated_at)
      values(customer_row.id,p_product_id,p_custom_unit_price,p_discount_percent,
        nullif(trim(coalesce(p_price_note,'')),''),auth.uid(),now())
      on conflict(customer_id,product_id) do update set
        custom_unit_price=excluded.custom_unit_price,discount_percent=excluded.discount_percent,
        note=excluded.note,created_by=excluded.created_by,updated_at=now();
    end if;
  end if;

  update public.profiles set approved=true,customer_id=customer_row.id,role='cliente',customer_type=v_customer_type
  where id=p_profile_id returning * into profile_row;

  if v_customer_type='privato' then
    insert into public.fidelity_accounts(customer_id) values(customer_row.id)
    on conflict(customer_id) do nothing;
  end if;

  if v_customer_type='privato' and profile_row.birth_date is not null
     and customer_row.birth_date is not null and customer_row.birth_date<>profile_row.birth_date
     and not already_approved then
    insert into public.notifications(recipient_role,title,body,link_section)
    values('admin','Conflitto data di nascita',
      'La data dichiarata in registrazione differisce da quella già in archivio per '||customer_row.name||'. È stata mantenuta quella esistente.','customers');
  end if;
  if not already_approved then
    insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
    values('cliente',customer_row.id,'Account approvato','Ora puoi ordinare e chattare con Menja i Mut.','dashboard');
  end if;
  return profile_row;
end $$;

revoke all on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) from public, anon;
grant execute on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) to authenticated;

-- Push: solo provider noti. Impedisce a un account autenticato di far chiamare
-- alla Edge Function un URL https arbitrario tramite subscription finte.
create or replace function public.is_allowed_push_endpoint(p_endpoint text)
returns boolean
language sql immutable set search_path = public as $$
  select p_endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[^/]+\.notify\.windows\.com|[^/]+\.push\.apple\.com)(/.*)?$'
$$;
revoke all on function public.is_allowed_push_endpoint(text) from public, anon, authenticated;

create or replace function public.claim_push_subscription(
  p_endpoint text,
  p_subscription jsonb,
  p_user_agent text default null
)
returns public.push_subscriptions
language plpgsql security definer set search_path = public
as $$
declare
  profile_row public.profiles;
  result public.push_subscriptions;
begin
  if auth.uid() is null then raise exception 'Accesso richiesto'; end if;
  if p_endpoint is null or length(p_endpoint) > 2000
     or not public.is_allowed_push_endpoint(p_endpoint) then
    raise exception 'Endpoint push non valido';
  end if;
  if p_subscription is null
     or p_subscription->>'endpoint' is distinct from p_endpoint
     or coalesce(p_subscription->'keys'->>'p256dh','') = ''
     or coalesce(p_subscription->'keys'->>'auth','') = ''
     or length(p_subscription::text) > 8000 then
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

-- L'app usa la RPC per registrare e DELETE per scollegare: niente INSERT/UPDATE diretti.
drop policy if exists push_own on public.push_subscriptions;
drop policy if exists push_own_read on public.push_subscriptions;
create policy push_own_read on public.push_subscriptions for select
  using (profile_id = auth.uid());
drop policy if exists push_own_delete on public.push_subscriptions;
create policy push_own_delete on public.push_subscriptions for delete
  using (profile_id = auth.uid());

-- Chat cliente: riferimenti solo a propri ordini/lotti allocati, niente Club altrui.
create or replace function public.guard_chat_client_insert()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    if new.order_id is not null and not exists (
      select 1 from public.orders o where o.id=new.order_id and o.customer_id=new.customer_id
    ) then raise exception 'Ordine chat non valido'; end if;
    if new.lot_id is not null and not exists (
      select 1 from public.lot_allocations a
      join public.orders o on o.id=a.order_id
      where a.lot_id=new.lot_id and o.customer_id=new.customer_id
    ) then raise exception 'Lotto chat non valido'; end if;
    if new.menja_club_membership_id is not null and not exists (
      select 1 from public.menja_club_memberships m
      where m.id=new.menja_club_membership_id and m.customer_id=new.customer_id
    ) then raise exception 'Richiesta Menja Club non valida'; end if;
  end if;
  return new;
end $$;
revoke all on function public.guard_chat_client_insert() from public, anon, authenticated;
drop trigger if exists trg_guard_chat_client_insert on public.chat_messages;
create trigger trg_guard_chat_client_insert before insert on public.chat_messages
for each row execute function public.guard_chat_client_insert();

-- Cliente aggiorna solo read_at (chat/notifiche), incluse colonne aggiunte dopo.
create or replace function public.guard_chat_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() and (
    new.id is distinct from old.id or new.body is distinct from old.body or
    new.customer_id is distinct from old.customer_id or
    new.sender_role is distinct from old.sender_role or
    new.sender_profile_id is distinct from old.sender_profile_id or
    new.order_id is distinct from old.order_id or new.lot_id is distinct from old.lot_id or
    new.menja_club_membership_id is distinct from old.menja_club_membership_id or
    new.created_at is distinct from old.created_at) then
    raise exception 'Modifica messaggio non consentita';
  end if;
  return new;
end $$;
revoke all on function public.guard_chat_client_update() from public, anon, authenticated;

create or replace function public.guard_notification_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() and (
    new.id is distinct from old.id or new.title is distinct from old.title or
    new.body is distinct from old.body or
    new.recipient_customer_id is distinct from old.recipient_customer_id or
    new.recipient_role is distinct from old.recipient_role or
    new.link_section is distinct from old.link_section or
    new.source_message_id is distinct from old.source_message_id or
    new.reminder_key is distinct from old.reminder_key or
    new.reminder_order_id is distinct from old.reminder_order_id or
    new.reminder_for_date is distinct from old.reminder_for_date or
    new.birthday_key is distinct from old.birthday_key or
    new.birthday_customer_id is distinct from old.birthday_customer_id or
    new.birthday_for_date is distinct from old.birthday_for_date or
    new.birthday_year is distinct from old.birthday_year or
    new.storage_key is distinct from old.storage_key or
    new.storage_threshold is distinct from old.storage_threshold or
    new.storage_percent is distinct from old.storage_percent or
    new.storage_for_month is distinct from old.storage_for_month or
    new.created_at is distinct from old.created_at) then
    raise exception 'Modifica notifica non consentita';
  end if;
  return new;
end $$;
revoke all on function public.guard_notification_client_update() from public, anon, authenticated;

-- Annullamento cliente: può cambiare solo stato (+ updated_at automatico),
-- non totale/data/cliente/creatore nello stesso UPDATE.
create or replace function public.guard_order_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() and tg_op='UPDATE' and (
    new.id is distinct from old.id or new.customer_id is distinct from old.customer_id or
    new.fulfillment is distinct from old.fulfillment or
    new.requested_date is distinct from old.requested_date or
    new.time_slot is distinct from old.time_slot or new.address is distinct from old.address or
    new.notes is distinct from old.notes or new.subtotal is distinct from old.subtotal or
    new.vat_total is distinct from old.vat_total or new.total is distinct from old.total or
    new.created_by is distinct from old.created_by or new.created_at is distinct from old.created_at) then
    raise exception 'Modifica ordine non consentita';
  end if;
  return new;
end $$;
revoke all on function public.guard_order_client_update() from public, anon, authenticated;
drop trigger if exists trg_guard_order_client_update on public.orders;
create trigger trg_guard_order_client_update before update on public.orders
for each row execute function public.guard_order_client_update();

-- Scadenza punti + refresh Club ogni giorno, senza dipendere dall'apertura app.
create extension if not exists pg_cron;
create or replace function public.run_daily_fidelity_club_maintenance()
returns jsonb language plpgsql security definer set search_path = public as $$
declare expired int := 0;
begin
  expired := public.expire_fidelity_points_internal(null);
  perform public.menja_club_refresh_status(null);
  return jsonb_build_object('expired_points', expired, 'ran_at', now());
end $$;
revoke all on function public.run_daily_fidelity_club_maintenance() from public, anon, authenticated;

do $$
declare existing_job_id bigint;
begin
  select jobid into existing_job_id from cron.job
   where jobname='menja-fidelity-club-daily' limit 1;
  if existing_job_id is not null then perform cron.unschedule(existing_job_id); end if;
  perform cron.schedule('menja-fidelity-club-daily','15 2 * * *',
    'select public.run_daily_fidelity_club_maintenance();');
exception when others then
  raise notice 'pg_cron Fidelity/Club non configurato automaticamente (%).', sqlerrm;
end $$;

-- current_date coerente con Alghero (ordini, lotti, buoni intorno a mezzanotte).
do $$
begin
  execute 'alter database postgres set timezone to ''Europe/Rome''';
exception when others then
  raise notice 'Timezone database non impostata automaticamente (%). Impostare Europe/Rome in Supabase.', sqlerrm;
end $$;


-- Correzioni critiche emerse dall'audit SQL/RLS (stessa migrazione):
-- 1) profilo approvato senza scheda non può ordinare per altri (NULL <> id);
-- 2) ricalcolo totali ordine cliente non bloccato dai guard;
-- 3) allocazioni limitate alla quantità del singolo prodotto;
-- 4) scheda cliente non modificabile da account non approvato e data di
--    nascita già registrata non spostabile dal cliente (buono compleanno).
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
language plpgsql security definer set search_path = public
as $$
declare
  customer_row public.customers;
  product_row public.products;
  order_row public.orders;
  final_fulfillment text;
  effective_time_slot text;
begin
  if auth.uid() is null or not public.is_approved() then
    raise exception 'Account non approvato';
  end if;
  if not public.is_admin() and public.my_customer_id() is null then
    raise exception 'Account non collegato a una scheda cliente: contatta Menja i Mut';
  end if;
  select * into customer_row from public.customers where id=p_customer_id and active=true;
  if customer_row.id is null then raise exception 'Cliente inesistente o disattivato'; end if;
  if not public.is_admin() and customer_row.id is distinct from public.my_customer_id() then
    raise exception 'Puoi ordinare solo per la tua area cliente';
  end if;
  select * into product_row from public.products where id=p_product_id and active=true;
  if product_row.id is null then raise exception 'Prodotto non disponibile'; end if;
  if p_quantity is null or p_quantity < 1 then raise exception 'Quantità non valida'; end if;
  if customer_row.type='azienda' and p_quantity < 50 then
    raise exception 'Ordine minimo aziende: 50 basi';
  end if;
  if customer_row.type='privato' and p_quantity < 2 then
    raise exception 'Ordine minimo privati: 2 basi. Non è possibile ordinare 1 sola base.';
  end if;
  if p_requested_date is null or p_requested_date < current_date then
    raise exception 'La data richiesta non può essere passata';
  end if;
  effective_time_slot := case when public.is_admin() then nullif(trim(coalesce(p_time_slot,'')),'') else null end;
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
    effective_time_slot,
    coalesce(nullif(trim(coalesce(p_address,'')),''),customer_row.delivery_address,customer_row.address,''),
    nullif(trim(coalesce(p_notes,'')),''),auth.uid()
  ) returning * into order_row;
  insert into public.order_items(order_id,product_id,product_name,quantity,unit_price,vat_rate)
  values(order_row.id,product_row.id,product_row.name,p_quantity,0,0);
  update public.deliveries
  set scheduled_date=p_requested_date, time_slot=effective_time_slot, address=order_row.address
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
revoke all on function public.create_order_atomic(uuid,uuid,int,date,text,text,text,text) from public, anon;
grant execute on function public.create_order_atomic(uuid,uuid,int,date,text,text,text,text) to authenticated;

-- Guard ordine cliente con whitelist esplicita:
-- consentiti solo (a) ricalcolo interno subtotal/vat_total/total a stato
-- invariato e (b) annullamento nuovo->annullato senza altri cambi.
-- La RLS orders_own_cancel impedisce comunque UPDATE diretti dei totali.
create or replace function public.validate_order_business_rules()
returns trigger language plpgsql security definer set search_path=public as $$
declare ctype text; cactive boolean; totals_only boolean; cancel_only boolean;
begin
  select type, active into ctype, cactive from public.customers where id=new.customer_id;
  if ctype is null then raise exception 'Cliente inesistente'; end if;
  if not public.is_admin() then
    if not coalesce(cactive,true) then raise exception 'Account cliente disattivato'; end if;
    if ctype='privato' and new.fulfillment<>'ritiro' then raise exception 'I privati possono solo ritirare'; end if;
    if tg_op='INSERT' and new.status<>'nuovo' then raise exception 'Un nuovo ordine cliente deve partire come nuovo'; end if;
    if tg_op='UPDATE' then
      totals_only := new.status is not distinct from old.status
        and new.id is not distinct from old.id
        and new.customer_id is not distinct from old.customer_id
        and new.fulfillment is not distinct from old.fulfillment
        and new.requested_date is not distinct from old.requested_date
        and new.time_slot is not distinct from old.time_slot
        and new.address is not distinct from old.address
        and new.notes is not distinct from old.notes
        and new.created_by is not distinct from old.created_by
        and new.created_at is not distinct from old.created_at;
      cancel_only := old.status='nuovo' and new.status='annullato'
        and new.id is not distinct from old.id
        and new.customer_id is not distinct from old.customer_id
        and new.fulfillment is not distinct from old.fulfillment
        and new.requested_date is not distinct from old.requested_date
        and new.time_slot is not distinct from old.time_slot
        and new.address is not distinct from old.address
        and new.notes is not distinct from old.notes
        and new.subtotal is not distinct from old.subtotal
        and new.vat_total is not distinct from old.vat_total
        and new.total is not distinct from old.total
        and new.created_by is not distinct from old.created_by
        and new.created_at is not distinct from old.created_at;
      if not (totals_only or cancel_only) then
        raise exception 'Puoi annullare solo un ordine ancora nuovo, senza modificare altri dati';
      end if;
    end if;
  end if;
  new.updated_at=now();
  return new;
end $$;
revoke all on function public.validate_order_business_rules() from public, anon, authenticated;
drop trigger if exists trg_validate_order_rules on public.orders;
create trigger trg_validate_order_rules before insert or update on public.orders
for each row execute function public.validate_order_business_rules();

-- Stessa whitelist per il guard aggiuntivo: il ricalcolo totali passa,
-- l'annullamento con cambio totale/data/cliente resta bloccato.
create or replace function public.guard_order_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
declare totals_only boolean; cancel_only boolean;
begin
  if not public.is_admin() and tg_op='UPDATE' then
    totals_only := new.status is not distinct from old.status
      and new.id is not distinct from old.id
      and new.customer_id is not distinct from old.customer_id
      and new.fulfillment is not distinct from old.fulfillment
      and new.requested_date is not distinct from old.requested_date
      and new.time_slot is not distinct from old.time_slot
      and new.address is not distinct from old.address
      and new.notes is not distinct from old.notes
      and new.created_by is not distinct from old.created_by
      and new.created_at is not distinct from old.created_at;
    cancel_only := old.status='nuovo' and new.status='annullato'
      and new.id is not distinct from old.id
      and new.customer_id is not distinct from old.customer_id
      and new.fulfillment is not distinct from old.fulfillment
      and new.requested_date is not distinct from old.requested_date
      and new.time_slot is not distinct from old.time_slot
      and new.address is not distinct from old.address
      and new.notes is not distinct from old.notes
      and new.subtotal is not distinct from old.subtotal
      and new.vat_total is not distinct from old.vat_total
      and new.total is not distinct from old.total
      and new.created_by is not distinct from old.created_by
      and new.created_at is not distinct from old.created_at;
    if not (totals_only or cancel_only) then
      raise exception 'Modifica ordine non consentita';
    end if;
  end if;
  return new;
end $$;
revoke all on function public.guard_order_client_update() from public, anon, authenticated;
drop trigger if exists trg_guard_order_client_update on public.orders;
create trigger trg_guard_order_client_update before update on public.orders
for each row execute function public.guard_order_client_update();

-- Allocazione: tetto per singolo prodotto, non sul totale ordine.
create or replace function public.allocate_lot(p_order_id uuid,p_lot_id uuid,p_quantity int)
returns public.lot_allocations language plpgsql security definer set search_path=public as $$
declare lot public.lots; prod_name text; result public.lot_allocations;
  ord_status text; ordered_qty int; allocated_qty int;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_quantity is null or p_quantity<=0 then raise exception 'Quantità non valida'; end if;
  select status into ord_status from public.orders where id=p_order_id for update;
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
  select coalesce(sum(a.quantity),0) into allocated_qty
    from public.lot_allocations a
    left join public.lots l on l.id=a.lot_id
   where a.order_id=p_order_id
     and coalesce(a.product_id_snapshot,l.product_id)=lot.product_id;
  if allocated_qty+p_quantity>ordered_qty then
    raise exception 'Allocazione oltre la quantità ordinata di questo prodotto';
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

-- Scheda cliente: un account non admin può aggiornare solo email/telefono
-- della propria scheda approvata; data di nascita già presente non si sposta
-- dal lato cliente (correzione solo admin, per buono compleanno/Club).
create or replace function public.guard_customer_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    if not exists (
      select 1 from public.profiles p
      where p.id=auth.uid() and p.role='cliente' and p.approved
        and p.customer_id=old.id
    ) then
      raise exception 'Scheda cliente modificabile solo dopo approvazione e collegamento';
    end if;
    if old.birth_date is not null and new.birth_date is distinct from old.birth_date then
      raise exception 'Data di nascita già registrata: per correggerla contatta Menja i Mut';
    end if;
    if new.id is distinct from old.id or new.name is distinct from old.name
       or new.type is distinct from old.type or new.active is distinct from old.active
       or new.vat_number is distinct from old.vat_number
       or new.fiscal_code is distinct from old.fiscal_code
       or new.sdi_code is distinct from old.sdi_code
       or new.pec is distinct from old.pec
       or new.notes is distinct from old.notes
       or new.payment_terms is distinct from old.payment_terms
       or new.created_at is distinct from old.created_at then
      raise exception 'Modifica scheda cliente non consentita';
    end if;
  end if;
  return new;
end $$;
revoke all on function public.guard_customer_client_update() from public, anon, authenticated;
drop trigger if exists trg_guard_customer_client_update on public.customers;
create trigger trg_guard_customer_client_update before update on public.customers
for each row execute function public.guard_customer_client_update();

-- Paginazione storico 31/12/2026

create index if not exists idx_orders_created_id on public.orders(created_at desc,id desc);
create index if not exists idx_orders_customer_created_id on public.orders(customer_id,created_at desc,id desc);
create index if not exists idx_orders_status_created_id on public.orders(status,created_at desc,id desc);
create index if not exists idx_orders_requested_created on public.orders(requested_date desc,created_at desc);
create index if not exists idx_order_items_order on public.order_items(order_id);
create index if not exists idx_lot_allocations_order_created on public.lot_allocations(order_id,created_at desc);
create index if not exists idx_invoices_order_created on public.invoices(order_id,created_at desc);
create index if not exists idx_payments_invoice_paid on public.payments(invoice_id,paid_at desc);
create index if not exists idx_deliveries_order_created on public.deliveries(order_id,created_at desc);
create index if not exists idx_chat_customer_created_id on public.chat_messages(customer_id,created_at desc,id desc);
create index if not exists idx_chat_unread_customer on public.chat_messages(customer_id,sender_role) where read_at is null;
create index if not exists idx_notifications_recipient_created_id
  on public.notifications(recipient_role,recipient_customer_id,created_at desc,id desc);
create index if not exists idx_notifications_unread_recipient
  on public.notifications(recipient_role,recipient_customer_id) where read_at is null;
create index if not exists idx_haccp_days_day_id on public.haccp_days(day desc,id desc);
create index if not exists idx_haccp_checks_day_item on public.haccp_checks(day_id,item_id);
create index if not exists idx_fidelity_tx_customer_created_id
  on public.fidelity_transactions(customer_id,created_at desc,id desc);
create index if not exists idx_fidelity_lots_customer_remaining_expiry
  on public.fidelity_point_lots(customer_id,expires_at) where points_remaining>0;
create index if not exists idx_productions_date_created on public.productions(production_date desc,created_at desc);
create index if not exists idx_lots_status_expiry on public.lots(status,expiry_date,created_at desc);
create index if not exists idx_ingredient_lots_ingredient_expiry on public.ingredient_lots(ingredient_id,expiry_date);
create index if not exists idx_stock_movements_date_id on public.stock_movements(movement_date desc,id desc);
create index if not exists idx_customers_name_lower on public.customers(lower(name));

create or replace function public.pagination_dashboard_aggregates()
returns jsonb
language plpgsql stable security definer set search_path=public
as $$
declare
  v_admin boolean := public.is_admin();
  v_customer uuid := public.my_customer_id();
  v_today date := (now() at time zone 'Europe/Rome')::date;
  result jsonb;
begin
  if not public.is_approved() then raise exception 'Account non approvato'; end if;
  if not v_admin and v_customer is null then raise exception 'Scheda cliente non collegata'; end if;
  with scoped_orders as (
    select * from public.orders o where v_admin or o.customer_id=v_customer
  ), valid_orders as (
    select * from scoped_orders where status<>'annullato'
  ), payment_rows as (
    select o.id,o.total,
      coalesce((select sum(p.amount) from public.payments p
        join public.invoices i on i.id=p.invoice_id
        where i.order_id=o.id and i.status<>'annullata' and p.voided_at is null),0) as paid
    from valid_orders o
  )
  select jsonb_build_object(
    'orders_total',(select count(*) from scoped_orders),
    'orders_valid',(select count(*) from valid_orders),
    'orders_open',(select count(*) from scoped_orders where status in ('nuovo','confermato','in_produzione','pronto')),
    'orders_new',(select count(*) from scoped_orders where status='nuovo'),
    'orders_today',(select count(*) from scoped_orders where requested_date=v_today and status<>'annullato'),
    'orders_tomorrow',(select count(*) from scoped_orders where requested_date=v_today+1 and status not in ('annullato','consegnato','ritirato')),
    'revenue_valid',(select coalesce(sum(total),0) from valid_orders),
    'revenue_net_valid',(select coalesce(sum(subtotal),0) from valid_orders),
    'bases_sold',(select coalesce(sum(i.quantity),0) from public.order_items i join valid_orders o on o.id=i.order_id),
    'bases_stock',case when v_admin then (select coalesce(sum(quantity_available),0) from public.lots where status='in_magazzino' and expiry_date>=v_today) else 0 end,
    'low_ingredients',case when v_admin then (
      select count(*) from public.ingredients ing where ing.active is distinct from false
      and coalesce((select sum(l.quantity_available) from public.ingredient_lots l where l.ingredient_id=ing.id),0)<=coalesce(ing.min_stock,0)
    ) else 0 end,
    'customers_total',case when v_admin then (select count(*) from public.customers) else 1 end,
    'collected',(select coalesce(sum(least(paid,total)),0) from payment_rows),
    'unpaid_residual',(select coalesce(sum(greatest(total-paid,0)),0) from payment_rows),
    'unpaid_open_count',(select count(*) from payment_rows where total-paid>0.005),
    'unread_chat',(
      select count(*) from public.chat_messages m
      where m.read_at is null
        and ((v_admin and m.sender_role='cliente') or (not v_admin and m.customer_id=v_customer and m.sender_role='admin'))
    ),
    'unread_notifications',(
      select count(*) from public.notifications n
      where n.read_at is null
        and ((v_admin and n.recipient_role='admin')
          or (not v_admin and n.recipient_role='cliente' and n.recipient_customer_id=v_customer))
    ),
    'avg_price_business',(
      select coalesce(sum(i.quantity*i.unit_price)/nullif(sum(i.quantity),0),3)
      from public.order_items i join valid_orders o on o.id=i.order_id
      join public.customers c on c.id=o.customer_id where c.type='azienda'
    ),
    'avg_price_private',(
      select coalesce(sum(i.quantity*i.unit_price)/nullif(sum(i.quantity),0),3.5)
      from public.order_items i join valid_orders o on o.id=i.order_id
      join public.customers c on c.id=o.customer_id where c.type='privato'
    )
  ) into result;
  return result;
end $$;
revoke all on function public.pagination_dashboard_aggregates() from public,anon;
grant execute on function public.pagination_dashboard_aggregates() to authenticated;

create or replace function public.pagination_customer_aggregates(p_customer_id uuid default null)
returns table(
  customer_id uuid,orders_total bigint,orders_valid bigint,orders_cancelled bigint,
  bases_ordered bigint,spent numeric,last_order_at timestamptz,last_order_status text,
  last_order_total numeric,payment_total numeric,payment_paid numeric,
  payment_residual numeric,payment_open_count bigint
)
language plpgsql stable security definer set search_path=public
as $$
declare v_admin boolean:=public.is_admin(); v_customer uuid:=public.my_customer_id();
begin
  if not public.is_approved() then raise exception 'Account non approvato'; end if;
  if not v_admin and (v_customer is null or (p_customer_id is not null and p_customer_id<>v_customer)) then
    raise exception 'Dati cliente non consentiti';
  end if;
  return query
  with scoped_customers as (
    select c.id from public.customers c
    where (v_admin or c.id=v_customer)
      and (p_customer_id is null or c.id=p_customer_id)
  ), order_payments as (
    select o.*,
      coalesce((select sum(p.amount) from public.payments p
        join public.invoices i on i.id=p.invoice_id
        where i.order_id=o.id and i.status<>'annullata' and p.voided_at is null),0) as paid_amount
    from public.orders o join scoped_customers sc on sc.id=o.customer_id
  )
  select sc.id,
    count(op.id),count(op.id) filter(where op.status<>'annullato'),
    count(op.id) filter(where op.status='annullato'),
    coalesce((select sum(i.quantity) from public.order_items i
      join order_payments vo on vo.id=i.order_id where vo.customer_id=sc.id and vo.status<>'annullato'),0)::bigint,
    coalesce(sum(op.total) filter(where op.status<>'annullato'),0),
    max(op.created_at),
    (select lo.status from order_payments lo where lo.customer_id=sc.id order by lo.created_at desc,lo.id desc limit 1),
    (select lo.total from order_payments lo where lo.customer_id=sc.id order by lo.created_at desc,lo.id desc limit 1),
    coalesce(sum(op.total) filter(where op.status<>'annullato'),0),
    coalesce(sum(least(op.paid_amount,op.total)) filter(where op.status<>'annullato'),0),
    coalesce(sum(greatest(op.total-op.paid_amount,0)) filter(where op.status<>'annullato'),0),
    count(op.id) filter(where op.status<>'annullato' and op.total-op.paid_amount>0.005)
  from scoped_customers sc left join order_payments op on op.customer_id=sc.id
  group by sc.id;
end $$;
revoke all on function public.pagination_customer_aggregates(uuid) from public,anon;
grant execute on function public.pagination_customer_aggregates(uuid) to authenticated;

create or replace function public.pagination_chat_summaries()
returns table(customer_id uuid,unread_count bigint,last_body text,last_created_at timestamptz,last_sender_role text)
language plpgsql stable security definer set search_path=public
as $$
declare v_admin boolean:=public.is_admin(); v_customer uuid:=public.my_customer_id();
begin
  if not public.is_approved() then raise exception 'Account non approvato'; end if;
  if not v_admin and v_customer is null then raise exception 'Scheda cliente non collegata'; end if;
  return query
  select c.id,
    count(m.id) filter(where m.read_at is null and ((v_admin and m.sender_role='cliente') or (not v_admin and m.sender_role='admin'))),
    last_msg.body,last_msg.created_at,last_msg.sender_role
  from public.customers c
  left join public.chat_messages m on m.customer_id=c.id
  left join lateral (
    select lm.body,lm.created_at,lm.sender_role from public.chat_messages lm
    where lm.customer_id=c.id order by lm.created_at desc,lm.id desc limit 1
  ) last_msg on true
  where v_admin or c.id=v_customer
  group by c.id,last_msg.body,last_msg.created_at,last_msg.sender_role;
end $$;
revoke all on function public.pagination_chat_summaries() from public,anon;
grant execute on function public.pagination_chat_summaries() to authenticated;


commit;


-- Produzione: kg usati e kg persi/buttati per lotto (migrazione 20261231_produzione_perdite_lotti.sql)
-- Gestionale Menja i Mut — Produzione: kg usati e kg persi/buttati per lotto materia prima
-- Idempotente: può essere rieseguita. Non cancella dati e non modifica giacenze esistenti.
-- Eseguire una volta in Supabase Dashboard > SQL Editor prima/durante la pubblicazione frontend 20261231-produzione3.
begin;

alter table public.production_ingredient_usages
  add column if not exists quantity_lost numeric not null default 0;
alter table public.production_ingredient_usages
  add column if not exists loss_reason text;

-- Prima quantity_used doveva essere > 0: ora è valido anche solo persi > 0 (es. caduti a terra).
do $$
declare c record;
begin
  for c in
    select conname
    from pg_constraint
    where conrelid='public.production_ingredient_usages'::regclass
      and contype='c'
      and pg_get_constraintdef(oid) ilike '%quantity_used%0%'
      and pg_get_constraintdef(oid) not ilike '%quantity_lost%'
  loop
    execute format('alter table public.production_ingredient_usages drop constraint %I', c.conname);
  end loop;
  if not exists (
    select 1 from pg_constraint
    where conrelid='public.production_ingredient_usages'::regclass
      and conname='production_ingredient_usages_used_lost_check'
  ) then
    alter table public.production_ingredient_usages
      add constraint production_ingredient_usages_used_lost_check
      check (quantity_used >= 0 and quantity_lost >= 0 and quantity_used + quantity_lost > 0);
  end if;
end $$;

-- Scarico atomico: usati in produzione + persi/buttati, snapshot tracciabilità e movimento magazzino.
create or replace function public.consume_ingredient_lot_v2(
  p_production_id uuid,
  p_ingredient_lot_id uuid,
  p_quantity_used numeric,
  p_quantity_lost numeric default 0,
  p_loss_reason text default null
)
returns public.production_ingredient_usages
language plpgsql security definer set search_path=public as $$
declare
  lot public.ingredient_lots;
  ing public.ingredients;
  result public.production_ingredient_usages;
  v_used numeric := coalesce(p_quantity_used,0);
  v_lost numeric := coalesce(p_quantity_lost,0);
  v_total numeric;
  v_reason text := nullif(btrim(coalesce(p_loss_reason,'')),'');
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if v_used < 0 or v_lost < 0 or v_used + v_lost <= 0 then
    raise exception 'Inserisci kg usati e/o kg persi maggiori di zero';
  end if;
  v_total := v_used + v_lost;

  select * into lot from public.ingredient_lots where id=p_ingredient_lot_id for update;
  if lot.id is null then raise exception 'Lotto ingrediente non trovato'; end if;
  if lot.quantity_available < v_total then
    raise exception 'Usati + persi superano la giacenza del lotto';
  end if;
  if v_used > 0 and lot.expiry_date is not null and lot.expiry_date < current_date then
    raise exception 'Lotto scaduto: registrabile solo come perso/buttato';
  end if;

  select * into ing from public.ingredients where id=lot.ingredient_id;

  insert into public.production_ingredient_usages(
    production_id,ingredient_lot_id,quantity_used,quantity_lost,loss_reason,
    ingredient_id_snapshot,ingredient_name_snapshot,supplier_snapshot,unit_snapshot,
    supplier_lot_code_snapshot,lot_received_date_snapshot,lot_expiry_date_snapshot,lot_unit_cost_snapshot)
  values(
    p_production_id,p_ingredient_lot_id,v_used,v_lost,case when v_lost>0 then left(v_reason,200) else null end,
    ing.id,ing.name,ing.supplier,ing.unit,
    lot.supplier_lot_code,lot.received_date,lot.expiry_date,coalesce(lot.unit_cost,ing.unit_cost))
  returning * into result;

  update public.ingredient_lots
  set quantity_available=quantity_available-v_total
  where id=p_ingredient_lot_id;

  insert into public.stock_movements(item_type,item_id,description,quantity,notes)
  values(
    'ingrediente',ing.id,
    'Scarico produzione '||coalesce(ing.name,'ingrediente')||' · lotto '||lot.supplier_lot_code,
    -v_total,
    'Usati in produzione '||v_used||' '||coalesce(ing.unit,'')||
    '; persi/buttati '||v_lost||' '||coalesce(ing.unit,'')||
    case when v_lost>0 and v_reason is not null then '; motivo: '||left(v_reason,200) else '' end||'.'
  );

  return result;
end $$;

revoke all on function public.consume_ingredient_lot_v2(uuid,uuid,numeric,numeric,text) from public;
grant execute on function public.consume_ingredient_lot_v2(uuid,uuid,numeric,numeric,text) to authenticated;

commit;
-- Gestionale Menja i Mut — Fabbisogno automatico MRP + ordini fornitori
-- Idempotente. Eseguire una volta in Supabase SQL Editor prima/durante la pubblicazione.
-- Tutte le nuove tabelle sono riservate all'amministratore tramite RLS.
begin;

create extension if not exists pgcrypto;

-- Parametri riordino ingrediente: scorta minima esistente + confezione e lead time.
alter table public.ingredients
  add column if not exists reorder_pack_size numeric not null default 0,
  add column if not exists lead_time_days int not null default 0;
do $$
begin
  if not exists (select 1 from pg_constraint where conrelid='public.ingredients'::regclass and conname='ingredients_reorder_nonnegative') then
    alter table public.ingredients add constraint ingredients_reorder_nonnegative
      check (reorder_pack_size >= 0 and lead_time_days >= 0 and lead_time_days <= 365);
  end if;
end $$;

create table if not exists public.mrp_settings (
  id int primary key check (id = 1),
  horizon_days int not null default 14 check (horizon_days between 1 and 90),
  safety_bases int not null default 0 check (safety_bases >= 0),
  batch_multiple int not null default 1 check (batch_multiple >= 1),
  include_new_orders boolean not null default true,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id) on delete set null
);
insert into public.mrp_settings(id) values (1) on conflict (id) do nothing;

-- Ricetta sincronizzata: quantità ingrediente per una base, per prodotto.
create table if not exists public.product_recipe_items (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  ingredient_id uuid not null references public.ingredients(id) on delete cascade,
  quantity_per_base numeric not null check (quantity_per_base >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(product_id, ingredient_id)
);
create index if not exists idx_product_recipe_items_product on public.product_recipe_items(product_id);
create index if not exists idx_product_recipe_items_ingredient on public.product_recipe_items(ingredient_id);

create table if not exists public.supplier_orders (
  id uuid primary key default gen_random_uuid(),
  code text unique not null,
  supplier_id uuid references public.suppliers(id) on delete set null,
  supplier_name_snapshot text not null default 'Fornitore da assegnare',
  status text not null default 'bozza'
    check (status in ('bozza','inviato','confermato','parzialmente_arrivato','arrivato','annullato')),
  order_date date not null default current_date,
  expected_date date,
  sent_at timestamptz,
  confirmed_at timestamptz,
  received_at timestamptz,
  cancelled_at timestamptz,
  notes text,
  source text not null default 'manuale' check (source in ('manuale','mrp')),
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists idx_supplier_orders_status_date on public.supplier_orders(status, order_date desc);
create index if not exists idx_supplier_orders_supplier on public.supplier_orders(supplier_id, created_at desc);

create table if not exists public.supplier_order_items (
  id uuid primary key default gen_random_uuid(),
  supplier_order_id uuid not null references public.supplier_orders(id) on delete cascade,
  ingredient_id uuid references public.ingredients(id) on delete set null,
  ingredient_name_snapshot text not null,
  unit text not null default '',
  quantity_ordered numeric not null check (quantity_ordered > 0),
  quantity_received numeric not null default 0 check (quantity_received >= 0),
  unit_price_expected numeric check (unit_price_expected is null or unit_price_expected >= 0),
  unit_price_received numeric check (unit_price_received is null or unit_price_received >= 0),
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists idx_supplier_order_items_order on public.supplier_order_items(supplier_order_id);
create index if not exists idx_supplier_order_items_ingredient on public.supplier_order_items(ingredient_id);

create table if not exists public.supplier_order_receipts (
  id uuid primary key default gen_random_uuid(),
  supplier_order_id uuid not null references public.supplier_orders(id) on delete cascade,
  supplier_order_item_id uuid references public.supplier_order_items(id) on delete set null,
  ingredient_id uuid references public.ingredients(id) on delete set null,
  ingredient_name_snapshot text not null,
  unit text not null default '',
  ingredient_lot_id uuid references public.ingredient_lots(id) on delete set null,
  quantity_received numeric not null check (quantity_received > 0),
  unit_price numeric check (unit_price is null or unit_price >= 0),
  supplier_lot_code text,
  expiry_date date,
  received_date date not null default current_date,
  notes text,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists idx_supplier_order_receipts_order on public.supplier_order_receipts(supplier_order_id, received_date desc);
create index if not exists idx_supplier_order_receipts_ingredient on public.supplier_order_receipts(ingredient_id, received_date desc);
create index if not exists idx_supplier_order_receipts_item on public.supplier_order_receipts(supplier_order_item_id);

alter table public.mrp_settings enable row level security;
alter table public.product_recipe_items enable row level security;
alter table public.supplier_orders enable row level security;
alter table public.supplier_order_items enable row level security;
alter table public.supplier_order_receipts enable row level security;

drop policy if exists mrp_settings_admin on public.mrp_settings;
create policy mrp_settings_admin on public.mrp_settings
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists product_recipe_items_admin on public.product_recipe_items;
create policy product_recipe_items_admin on public.product_recipe_items
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists supplier_orders_admin on public.supplier_orders;
create policy supplier_orders_admin on public.supplier_orders
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists supplier_order_items_admin on public.supplier_order_items;
create policy supplier_order_items_admin on public.supplier_order_items
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists supplier_order_receipts_admin on public.supplier_order_receipts;
create policy supplier_order_receipts_admin on public.supplier_order_receipts
  for all using (public.is_admin()) with check (public.is_admin());

-- Salvataggio atomico ordine + righe. Le righe già arrivate non possono sparire.
create or replace function public.save_supplier_order_admin(
  p_id uuid,
  p_code text,
  p_supplier_id uuid,
  p_supplier_name text,
  p_status text,
  p_order_date date,
  p_expected_date date,
  p_notes text,
  p_source text,
  p_items jsonb
)
returns public.supplier_orders
language plpgsql security definer set search_path=public as $$
declare
  result public.supplier_orders;
  item jsonb;
  item_id uuid;
  ing public.ingredients;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_status not in ('bozza','inviato','confermato','parzialmente_arrivato','arrivato','annullato') then
    raise exception 'Stato ordine fornitore non valido';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Aggiungi almeno una riga ordine fornitore';
  end if;

  if p_id is null then
    insert into public.supplier_orders(code,supplier_id,supplier_name_snapshot,status,order_date,expected_date,notes,source,created_by)
    values (p_code,p_supplier_id,coalesce(nullif(btrim(p_supplier_name),''),'Fornitore da assegnare'),p_status,coalesce(p_order_date,current_date),p_expected_date,p_notes,coalesce(nullif(p_source,''),'manuale'),auth.uid())
    returning * into result;
  else
    update public.supplier_orders
       set supplier_id=p_supplier_id,
           supplier_name_snapshot=coalesce(nullif(btrim(p_supplier_name),''),'Fornitore da assegnare'),
           status=p_status,
           order_date=coalesce(p_order_date,order_date),
           expected_date=p_expected_date,
           notes=p_notes,
           source=coalesce(nullif(p_source,''),source),
           updated_at=now()
     where id=p_id
     returning * into result;
    if result.id is null then raise exception 'Ordine fornitore non trovato'; end if;
  end if;

  -- Blocca rimozione di righe con arrivi già registrati.
  if exists (
    select 1
      from public.supplier_order_items old
      join public.supplier_order_receipts r on r.supplier_order_item_id=old.id
     where old.supplier_order_id=result.id
       and not exists (
         select 1 from jsonb_array_elements(p_items) x
          where nullif(x->>'id','') is not null and (x->>'id')::uuid=old.id
       )
  ) then
    raise exception 'Non puoi rimuovere una riga già arrivata';
  end if;

  delete from public.supplier_order_items old
   where old.supplier_order_id=result.id
     and not exists (
       select 1 from jsonb_array_elements(p_items) x
        where nullif(x->>'id','') is not null and (x->>'id')::uuid=old.id
     );

  for item in select * from jsonb_array_elements(p_items) loop
    select * into ing from public.ingredients where id=(item->>'ingredient_id')::uuid;
    if ing.id is null then raise exception 'Ingrediente ordine fornitore non trovato'; end if;
    if coalesce((item->>'quantity_ordered')::numeric,0) <= 0 then
      raise exception 'Quantità ordinata non valida per %', ing.name;
    end if;
    if nullif(item->>'id','') is not null and exists (
      select 1 from public.supplier_order_items old
       where old.id=(item->>'id')::uuid and old.supplier_order_id=result.id
         and (item->>'quantity_ordered')::numeric < old.quantity_received
    ) then
      raise exception 'Quantità ordinata inferiore a quella già arrivata per %', ing.name;
    end if;
    item_id := nullif(item->>'id','')::uuid;
    if item_id is not null and exists (
      select 1 from public.supplier_order_items where id=item_id and supplier_order_id=result.id
    ) then
      update public.supplier_order_items
         set ingredient_id=ing.id,
             ingredient_name_snapshot=ing.name,
             unit=coalesce(ing.unit,''),
             quantity_ordered=(item->>'quantity_ordered')::numeric,
             unit_price_expected=nullif(item->>'unit_price_expected','')::numeric,
             notes=nullif(item->>'notes',''),
             updated_at=now()
       where id=item_id;
    else
      insert into public.supplier_order_items(
        supplier_order_id,ingredient_id,ingredient_name_snapshot,unit,
        quantity_ordered,quantity_received,unit_price_expected,notes)
      values (
        result.id,ing.id,ing.name,coalesce(ing.unit,''),
        (item->>'quantity_ordered')::numeric,0,
        nullif(item->>'unit_price_expected','')::numeric,
        nullif(item->>'notes',''));
    end if;
  end loop;

  -- Se esistono arrivi, lo stato coerente prevale su bozza/inviato/confermato.
  if exists (select 1 from public.supplier_order_receipts where supplier_order_id=result.id) then
    update public.supplier_orders
       set status=case when exists (
             select 1 from public.supplier_order_items
              where supplier_order_id=result.id and quantity_received < quantity_ordered
           ) then 'parzialmente_arrivato' else 'arrivato' end,
           received_at=case when exists (
             select 1 from public.supplier_order_items
              where supplier_order_id=result.id and quantity_received < quantity_ordered
           ) then received_at else coalesce(received_at,now()) end,
           updated_at=now()
     where id=result.id
     returning * into result;
  end if;
  return result;
end $$;

-- Ricezione atomica: crea lotto ingrediente, movimento, ricevuta e aggiorna ordine.
create or replace function public.receive_supplier_order_item_admin(
  p_supplier_order_item_id uuid,
  p_quantity numeric,
  p_unit_price numeric,
  p_supplier_lot_code text,
  p_received_date date,
  p_expiry_date date,
  p_notes text
)
returns public.supplier_order_receipts
language plpgsql security definer set search_path=public as $$
declare
  item public.supplier_order_items;
  ord public.supplier_orders;
  ing public.ingredients;
  lot public.ingredient_lots;
  result public.supplier_order_receipts;
  complete boolean;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if coalesce(p_quantity,0) <= 0 then raise exception 'Inserisci la quantità arrivata'; end if;
  if nullif(btrim(coalesce(p_supplier_lot_code,'')),'') is null then
    raise exception 'Inserisci il codice lotto';
  end if;
  if p_unit_price is not null and p_unit_price < 0 then raise exception 'Prezzo arrivato non valido'; end if;

  select * into item from public.supplier_order_items where id=p_supplier_order_item_id for update;
  if item.id is null then raise exception 'Riga ordine fornitore non trovata'; end if;
  select * into ord from public.supplier_orders where id=item.supplier_order_id for update;
  if ord.id is null then raise exception 'Ordine fornitore non trovato'; end if;
  if ord.status in ('bozza','annullato','arrivato') then
    raise exception 'Segna prima l’ordine come inviato/confermato per registrare l’arrivo';
  end if;
  select * into ing from public.ingredients where id=item.ingredient_id;
  if ing.id is null then raise exception 'Ingrediente collegato non trovato'; end if;

  insert into public.ingredient_lots(
    ingredient_id,supplier_lot_code,expiry_date,quantity_initial,quantity_available,
    received_date,unit_cost,notes)
  values (
    ing.id,btrim(p_supplier_lot_code),p_expiry_date,p_quantity,p_quantity,
    coalesce(p_received_date,current_date),p_unit_price,p_notes)
  returning * into lot;

  insert into public.stock_movements(item_type,item_id,description,quantity,notes)
  values (
    'ingrediente',ing.id,
    'Carico lotto '||lot.supplier_lot_code||' · ordine fornitore '||ord.code,
    p_quantity,
    coalesce(p_notes,'Arrivo collegato a ordine fornitore '||ord.code));

  insert into public.supplier_order_receipts(
    supplier_order_id,supplier_order_item_id,ingredient_id,ingredient_name_snapshot,unit,
    ingredient_lot_id,quantity_received,unit_price,supplier_lot_code,expiry_date,received_date,notes,created_by)
  values (
    ord.id,item.id,ing.id,ing.name,coalesce(ing.unit,''),lot.id,p_quantity,p_unit_price,
    lot.supplier_lot_code,p_expiry_date,coalesce(p_received_date,current_date),p_notes,auth.uid())
  returning * into result;

  update public.supplier_order_items
     set quantity_received=quantity_received+p_quantity,
         unit_price_received=p_unit_price,
         updated_at=now()
   where id=item.id;

  -- Mantieni allineati fornitore/costo scheda con l'ultimo arrivo reale.
  update public.ingredients
     set supplier_id=coalesce(ord.supplier_id,supplier_id),
         supplier=case when ord.supplier_id is not null then ord.supplier_name_snapshot else supplier end,
         unit_cost=coalesce(p_unit_price,unit_cost)
   where id=ing.id;

  select not exists (
    select 1 from public.supplier_order_items
     where supplier_order_id=ord.id and quantity_received < quantity_ordered
  ) into complete;

  update public.supplier_orders
     set status=case when complete then 'arrivato' else 'parzialmente_arrivato' end,
         received_at=case when complete then now() else received_at end,
         updated_at=now()
   where id=ord.id;

  return result;
end $$;

revoke all on function public.save_supplier_order_admin(uuid,text,uuid,text,text,date,date,text,text,jsonb) from public, anon;
grant execute on function public.save_supplier_order_admin(uuid,text,uuid,text,text,date,date,text,text,jsonb) to authenticated;
revoke all on function public.receive_supplier_order_item_admin(uuid,numeric,numeric,text,date,date,text) from public, anon;
grant execute on function public.receive_supplier_order_item_admin(uuid,numeric,numeric,text,date,date,text) to authenticated;

commit;


-- Produzione: ingredienti selezionati Usa/Non usato + extra (20261231-produzione4)
alter table public.productions
  add column if not exists selected_ingredients jsonb;
comment on column public.productions.selected_ingredients is
  'Ingredienti selezionati (Usa) per questa produzione: array di {ingredient_id,name,unit,quantity_per_base,extra}. Gli ingredienti non presenti sono ignorati in calcolo, scarico e tracciabilita. Null = produzione precedente alla funzione.';


-- Produzione: calcolatore impasto + blend farine (20261231-produzione5)
alter table public.productions
  add column if not exists dough_calculation jsonb;
comment on column public.productions.dough_calculation is
  'Parametri e risultati calcolatore impasto della produzione: {enabled,params,outputs,blend,roles,roleSelected}. Blend = percentuali farine selezionate (totale 100).';
create table if not exists public.product_dough_settings (
  product_id uuid primary key references public.products(id) on delete cascade,
  settings jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id) on delete set null
);
alter table public.product_dough_settings enable row level security;
drop policy if exists product_dough_settings_admin on public.product_dough_settings;
create policy product_dough_settings_admin on public.product_dough_settings
  for all using (public.is_admin()) with check (public.is_admin());

-- Ordini annullati nascosti (migration 20261231_ordini_annullati_nascosti)
-- Gestionale Menja i Mut — ordini annullati nascosti dalle schermate operative
-- Idempotente. Il record ordine resta nel database per coerenza
-- magazzino/pagamenti/tracciabilità; lotti liberati dal trigger esistente.
begin;

alter table public.notifications
  add column if not exists source_order_id uuid references public.orders(id) on delete cascade;
create index if not exists idx_notifications_source_order
  on public.notifications(source_order_id) where source_order_id is not null;

alter table public.deliveries
  add column if not exists hidden_at timestamptz;
create index if not exists idx_deliveries_visible_date
  on public.deliveries(scheduled_date,status) where hidden_at is null;

update public.notifications
set source_order_id=reminder_order_id
where source_order_id is null and reminder_order_id is not null;

update public.deliveries d
set hidden_at=coalesce(d.hidden_at,now()),
    status=case when d.status in ('da_preparare','in_consegna') then 'fallita' else d.status end
from public.orders o
where o.id=d.order_id and o.status='annullato';

-- Notifiche operative già collegate a ordini annullati: spariscono.
delete from public.notifications n
using public.orders o
where o.status='annullato'
  and (n.source_order_id=o.id or n.reminder_order_id=o.id);

-- Vecchie notifiche generiche di annullamento (senza collegamento ordine).
delete from public.notifications
where link_section='orders'
  and (body ilike '%ordine%annullat%' or body ilike '%annullat%ordine%');

-- Vecchie notifiche "Nuovo ordine" senza collegamento: rimuovi solo quelle
-- attribuibili con sicurezza a un ordine annullato (stesso cliente, stessa
-- quantità nel testo, finestra temporale stretta, nessun ordine valido gemello).
delete from public.notifications n
where n.title='Nuovo ordine'
  and n.source_order_id is null
  and exists (
    select 1
    from public.orders o
    join public.order_items oi on oi.order_id=o.id
    where o.status='annullato'
      and o.customer_id=n.recipient_customer_id
      and n.body like '%: ' || oi.quantity::text || ' basi'
      and n.created_at between o.created_at-interval '5 minutes'
                           and o.created_at+interval '1 day'
      and not exists (
        select 1
        from public.orders v
        join public.order_items vi on vi.order_id=v.id
        where v.status<>'annullato'
          and v.customer_id=o.customer_id
          and vi.quantity=oi.quantity
          and n.created_at between v.created_at-interval '5 minutes'
                               and v.created_at+interval '1 day'
      )
  );

-- Il cliente può aggiornare solo read_at: proteggi anche il nuovo collegamento.
create or replace function public.guard_notification_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() and (
    new.id is distinct from old.id or new.title is distinct from old.title or
    new.body is distinct from old.body or
    new.recipient_customer_id is distinct from old.recipient_customer_id or
    new.recipient_role is distinct from old.recipient_role or
    new.link_section is distinct from old.link_section or
    new.source_message_id is distinct from old.source_message_id or
    new.source_order_id is distinct from old.source_order_id or
    new.reminder_key is distinct from old.reminder_key or
    new.reminder_order_id is distinct from old.reminder_order_id or
    new.reminder_for_date is distinct from old.reminder_for_date or
    new.birthday_key is distinct from old.birthday_key or
    new.birthday_customer_id is distinct from old.birthday_customer_id or
    new.birthday_for_date is distinct from old.birthday_for_date or
    new.birthday_year is distinct from old.birthday_year or
    new.storage_key is distinct from old.storage_key or
    new.storage_threshold is distinct from old.storage_threshold or
    new.storage_percent is distinct from old.storage_percent or
    new.storage_for_month is distinct from old.storage_for_month or
    new.created_at is distinct from old.created_at) then
    raise exception 'Modifica notifica non consentita';
  end if;
  return new;
end $$;
revoke all on function public.guard_notification_client_update() from public, anon, authenticated;

-- Nuovo ordine: collega la notifica all'ordine, così all'annullamento sparisce.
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
language plpgsql security definer set search_path = public
as $$
declare
  customer_row public.customers;
  product_row public.products;
  order_row public.orders;
  final_fulfillment text;
  effective_time_slot text;
begin
  if auth.uid() is null or not public.is_approved() then
    raise exception 'Account non approvato';
  end if;
  if not public.is_admin() and public.my_customer_id() is null then
    raise exception 'Account non collegato a una scheda cliente: contatta Menja i Mut';
  end if;
  select * into customer_row from public.customers where id=p_customer_id and active=true;
  if customer_row.id is null then raise exception 'Cliente inesistente o disattivato'; end if;
  if not public.is_admin() and customer_row.id is distinct from public.my_customer_id() then
    raise exception 'Puoi ordinare solo per la tua area cliente';
  end if;
  select * into product_row from public.products where id=p_product_id and active=true;
  if product_row.id is null then raise exception 'Prodotto non disponibile'; end if;
  if p_quantity is null or p_quantity < 1 then raise exception 'Quantità non valida'; end if;
  if customer_row.type='azienda' and p_quantity < 50 then
    raise exception 'Ordine minimo aziende: 50 basi';
  end if;
  if customer_row.type='privato' and p_quantity < 2 then
    raise exception 'Ordine minimo privati: 2 basi. Non è possibile ordinare 1 sola base.';
  end if;
  if p_requested_date is null or p_requested_date < current_date then
    raise exception 'La data richiesta non può essere passata';
  end if;
  effective_time_slot := case when public.is_admin() then nullif(trim(coalesce(p_time_slot,'')),'') else null end;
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
    effective_time_slot,
    coalesce(nullif(trim(coalesce(p_address,'')),''),customer_row.delivery_address,customer_row.address,''),
    nullif(trim(coalesce(p_notes,'')),''),auth.uid()
  ) returning * into order_row;
  insert into public.order_items(order_id,product_id,product_name,quantity,unit_price,vat_rate)
  values(order_row.id,product_row.id,product_row.name,p_quantity,0,0);
  update public.deliveries
  set scheduled_date=p_requested_date, time_slot=effective_time_slot, address=order_row.address
  where order_id=order_row.id;
  if not found then
    insert into public.deliveries(order_id,customer_id,scheduled_date,time_slot,address,status)
    values(order_row.id,customer_row.id,p_requested_date,order_row.time_slot,order_row.address,'da_preparare');
  end if;
  if not public.is_admin() then
    insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section,source_order_id)
    values('admin',customer_row.id,'Nuovo ordine',
      customer_row.name || ': ' || p_quantity || ' basi','orders',order_row.id);
  end if;
  select * into order_row from public.orders where id=order_row.id;
  return order_row;
end $$;
revoke all on function public.create_order_atomic(uuid,uuid,int,date,text,text,text,text) from public, anon;
grant execute on function public.create_order_atomic(uuid,uuid,int,date,text,text,text,text) to authenticated;

-- Cambio stato: notifica collegata; annullamento = nessuna nuova notifica
-- operativa e rimozione di quelle collegate/promemoria.
create or replace function public.notify_order_status_change()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if old.status is distinct from new.status then
    if new.status='annullato' then
      delete from public.notifications
      where source_order_id=new.id or reminder_order_id=new.id;
    else
      insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section,source_order_id)
      values('cliente',new.customer_id,'Ordine aggiornato',
        'Il tuo ordine è ora: ' || replace(new.status,'_',' ') || '.','orders',new.id);
    end if;
  end if;
  return new;
end $$;
drop trigger if exists trg_notify_order_status_change on public.orders;
create trigger trg_notify_order_status_change after update of status on public.orders
for each row execute function public.notify_order_status_change();
revoke all on function public.notify_order_status_change() from public, anon, authenticated;

-- Consegna/ritiro dell'ordine annullato: nascosta, record tecnico conservato.
-- I lotti restano liberati dal trigger release_order_on_cancel esistente.
create or replace function public.hide_cancelled_order_operations()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if old.status<>'annullato' and new.status='annullato' then
    delete from public.notifications
    where source_order_id=new.id or reminder_order_id=new.id;
    update public.deliveries
    set hidden_at=coalesce(hidden_at,now()),
        status=case when status in ('da_preparare','in_consegna') then 'fallita' else status end
    where order_id=new.id;
  end if;
  return new;
end $$;
drop trigger if exists trg_hide_cancelled_order_operations on public.orders;
create trigger trg_hide_cancelled_order_operations after update of status on public.orders
for each row execute function public.hide_cancelled_order_operations();
revoke all on function public.hide_cancelled_order_operations() from public, anon, authenticated;

-- Aggregati: totali e ultimo ordine solo ordini presenti (non annullati);
-- notifiche non lette escludono quelle collegate ad annullati.
create or replace function public.pagination_dashboard_aggregates()
returns jsonb
language plpgsql stable security definer set search_path=public
as $$
declare
  v_admin boolean := public.is_admin();
  v_customer uuid := public.my_customer_id();
  v_today date := (now() at time zone 'Europe/Rome')::date;
  result jsonb;
begin
  if not public.is_approved() then raise exception 'Account non approvato'; end if;
  if not v_admin and v_customer is null then raise exception 'Scheda cliente non collegata'; end if;
  with scoped_orders as (
    select * from public.orders o
    where o.status<>'annullato' and (v_admin or o.customer_id=v_customer)
  ), valid_orders as (
    select * from scoped_orders
  ), payment_rows as (
    select o.id,o.total,
      coalesce((select sum(p.amount) from public.payments p
        join public.invoices i on i.id=p.invoice_id
        where i.order_id=o.id and i.status<>'annullata' and p.voided_at is null),0) as paid
    from valid_orders o
  )
  select jsonb_build_object(
    'orders_total',(select count(*) from valid_orders),
    'orders_valid',(select count(*) from valid_orders),
    'orders_open',(select count(*) from scoped_orders where status in ('nuovo','confermato','in_produzione','pronto')),
    'orders_new',(select count(*) from scoped_orders where status='nuovo'),
    'orders_today',(select count(*) from scoped_orders where requested_date=v_today),
    'orders_tomorrow',(select count(*) from scoped_orders where requested_date=v_today+1 and status not in ('consegnato','ritirato')),
    'revenue_valid',(select coalesce(sum(total),0) from valid_orders),
    'revenue_net_valid',(select coalesce(sum(subtotal),0) from valid_orders),
    'bases_sold',(select coalesce(sum(i.quantity),0) from public.order_items i join valid_orders o on o.id=i.order_id),
    'bases_stock',case when v_admin then (select coalesce(sum(quantity_available),0) from public.lots where status='in_magazzino' and expiry_date>=v_today) else 0 end,
    'low_ingredients',case when v_admin then (
      select count(*) from public.ingredients ing where ing.active is distinct from false
      and coalesce((select sum(l.quantity_available) from public.ingredient_lots l where l.ingredient_id=ing.id),0)<=coalesce(ing.min_stock,0)
    ) else 0 end,
    'customers_total',case when v_admin then (select count(*) from public.customers) else 1 end,
    'collected',(select coalesce(sum(least(paid,total)),0) from payment_rows),
    'unpaid_residual',(select coalesce(sum(greatest(total-paid,0)),0) from payment_rows),
    'unpaid_open_count',(select count(*) from payment_rows where total-paid>0.005),
    'unread_chat',(
      select count(*) from public.chat_messages m
      where m.read_at is null
        and ((v_admin and m.sender_role='cliente') or (not v_admin and m.customer_id=v_customer and m.sender_role='admin'))
    ),
    'unread_notifications',(
      select count(*) from public.notifications n
      where n.read_at is null
        and ((v_admin and n.recipient_role='admin')
          or (not v_admin and n.recipient_role='cliente' and n.recipient_customer_id=v_customer))
        and not exists (
          select 1 from public.orders o
          where o.status='annullato'
            and (o.id=n.source_order_id or o.id=n.reminder_order_id)
        )
        and coalesce(n.body,'') not ilike '%ordine%annullat%'
        and coalesce(n.body,'') not ilike '%annullat%ordine%'
    ),
    'avg_price_business',(
      select coalesce(sum(i.quantity*i.unit_price)/nullif(sum(i.quantity),0),3)
      from public.order_items i join valid_orders o on o.id=i.order_id
      join public.customers c on c.id=o.customer_id where c.type='azienda'
    ),
    'avg_price_private',(
      select coalesce(sum(i.quantity*i.unit_price)/nullif(sum(i.quantity),0),3.5)
      from public.order_items i join valid_orders o on o.id=i.order_id
      join public.customers c on c.id=o.customer_id where c.type='privato'
    )
  ) into result;
  return result;
end $$;
revoke all on function public.pagination_dashboard_aggregates() from public,anon;
grant execute on function public.pagination_dashboard_aggregates() to authenticated;

create or replace function public.pagination_customer_aggregates(p_customer_id uuid default null)
returns table(
  customer_id uuid,orders_total bigint,orders_valid bigint,orders_cancelled bigint,
  bases_ordered bigint,spent numeric,last_order_at timestamptz,last_order_status text,
  last_order_total numeric,payment_total numeric,payment_paid numeric,
  payment_residual numeric,payment_open_count bigint
)
language plpgsql stable security definer set search_path=public
as $$
declare v_admin boolean:=public.is_admin(); v_customer uuid:=public.my_customer_id();
begin
  if not public.is_approved() then raise exception 'Account non approvato'; end if;
  if not v_admin and (v_customer is null or (p_customer_id is not null and p_customer_id<>v_customer)) then
    raise exception 'Dati cliente non consentiti';
  end if;
  return query
  with scoped_customers as (
    select c.id from public.customers c
    where (v_admin or c.id=v_customer)
      and (p_customer_id is null or c.id=p_customer_id)
  ), order_payments as (
    select o.*,
      coalesce((select sum(p.amount) from public.payments p
        join public.invoices i on i.id=p.invoice_id
        where i.order_id=o.id and i.status<>'annullata' and p.voided_at is null),0) as paid_amount
    from public.orders o join scoped_customers sc on sc.id=o.customer_id
    where o.status<>'annullato'
  )
  select sc.id,
    count(op.id),count(op.id),0::bigint,
    coalesce((select sum(i.quantity) from public.order_items i
      join order_payments vo on vo.id=i.order_id where vo.customer_id=sc.id),0)::bigint,
    coalesce(sum(op.total),0),
    max(op.created_at),
    (select lo.status from order_payments lo where lo.customer_id=sc.id order by lo.created_at desc,lo.id desc limit 1),
    (select lo.total from order_payments lo where lo.customer_id=sc.id order by lo.created_at desc,lo.id desc limit 1),
    coalesce(sum(op.total),0),
    coalesce(sum(least(op.paid_amount,op.total)),0),
    coalesce(sum(greatest(op.total-op.paid_amount,0)),0),
    count(op.id) filter(where op.total-op.paid_amount>0.005)
  from scoped_customers sc left join order_payments op on op.customer_id=sc.id
  group by sc.id;
end $$;
revoke all on function public.pagination_customer_aggregates(uuid) from public,anon;
grant execute on function public.pagination_customer_aggregates(uuid) to authenticated;

commit;

-- Migliorie operative 31/12/2026 (stessa logica della migrazione dedicata)
-- Gestionale Menja i Mut — migliorie operative 31/12/2026
-- QR lotti, blocco/richiamo, inventario guidato, scadenzario incassi,
-- ordini ricorrenti aziende, etichette complete e backup verificabile.
-- Idempotente. Nessun dato esistente viene cancellato.
begin;

-- Etichette prodotto: campi da validare con HACCP/consulente prima dell'uso.
alter table public.products
  add column if not exists ingredients_label text,
  add column if not exists nutrition_label text,
  add column if not exists storage_label text,
  add column if not exists producer_label text,
  add column if not exists label_net_weight_g numeric,
  add column if not exists label_notes text;

-- Blocco/richiamo lotti basi e materie prime.
alter table public.lots
  add column if not exists blocked_at timestamptz,
  add column if not exists block_reason text,
  add column if not exists recall_status text not null default 'none',
  add column if not exists recall_notes text,
  add column if not exists recalled_at timestamptz;
alter table public.ingredient_lots
  add column if not exists blocked_at timestamptz,
  add column if not exists block_reason text,
  add column if not exists recall_status text not null default 'none',
  add column if not exists recall_notes text,
  add column if not exists recalled_at timestamptz;

do $$ begin
  alter table public.lots add constraint lots_recall_status_check
    check (recall_status in ('none','blocked','recall','closed'));
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.ingredient_lots add constraint ingredient_lots_recall_status_check
    check (recall_status in ('none','blocked','recall','closed'));
exception when duplicate_object then null; end $$;

create table if not exists public.lot_recall_events (
  id uuid primary key default gen_random_uuid(),
  lot_type text not null check (lot_type in ('base','ingredient')),
  lot_id uuid not null,
  lot_code_snapshot text,
  action text not null check (action in ('blocked','recall','unblocked','closed','note')),
  reason text,
  affected_customers jsonb not null default '[]'::jsonb,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists idx_lot_recall_events_lot
  on public.lot_recall_events(lot_type,lot_id,created_at desc);

-- Inventario fisico guidato.
create table if not exists public.inventory_sessions (
  id uuid primary key default gen_random_uuid(),
  title text not null default 'Inventario',
  status text not null default 'open' check (status in ('open','closed','cancelled')),
  notes text,
  started_by uuid references public.profiles(id) on delete set null,
  started_at timestamptz not null default now(),
  closed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.inventory_items (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.inventory_sessions(id) on delete cascade,
  item_type text not null check (item_type in ('base_lot','ingredient_lot')),
  lot_id uuid not null,
  code_snapshot text,
  name_snapshot text,
  unit text not null default 'pz',
  expected_quantity numeric not null default 0,
  counted_quantity numeric,
  difference numeric generated always as (coalesce(counted_quantity,expected_quantity)-expected_quantity) stored,
  reason text,
  applied_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(session_id,item_type,lot_id)
);
create index if not exists idx_inventory_items_session
  on public.inventory_items(session_id,item_type);

-- Storico solleciti incasso inviati in chat.
create table if not exists public.payment_reminders (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id) on delete cascade,
  invoice_id uuid references public.invoices(id) on delete set null,
  order_id uuid references public.orders(id) on delete set null,
  amount_due numeric not null default 0,
  due_date date,
  channel text not null default 'chat' check (channel in ('chat','manual','whatsapp','email')),
  message text,
  sent_by uuid references public.profiles(id) on delete set null,
  sent_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
create index if not exists idx_payment_reminders_customer
  on public.payment_reminders(customer_id,sent_at desc);

-- Ordini ricorrenti: solo aziende, sempre con conferma admin prima di creare l'ordine.
create table if not exists public.recurring_orders (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id) on delete cascade,
  title text not null default 'Ordine ricorrente',
  frequency text not null default 'weekly' check (frequency in ('weekly','biweekly','monthly')),
  weekday int check (weekday between 1 and 7),
  day_of_month int check (day_of_month between 1 and 28),
  next_date date not null,
  fulfillment text not null default 'consegna' check (fulfillment in ('consegna','ritiro')),
  address text,
  notes text,
  active boolean not null default true,
  last_generated_date date,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.recurring_order_items (
  id uuid primary key default gen_random_uuid(),
  recurring_order_id uuid not null references public.recurring_orders(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  product_name_snapshot text,
  quantity int not null check (quantity > 0),
  created_at timestamptz not null default now()
);
create table if not exists public.recurring_order_occurrences (
  id uuid primary key default gen_random_uuid(),
  recurring_order_id uuid not null references public.recurring_orders(id) on delete cascade,
  scheduled_date date not null,
  status text not null default 'pending' check (status in ('pending','confirmed','skipped')),
  order_id uuid references public.orders(id) on delete set null,
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz,
  created_at timestamptz not null default now(),
  unique(recurring_order_id,scheduled_date)
);
create index if not exists idx_recurring_orders_next
  on public.recurring_orders(active,next_date);
create index if not exists idx_recurring_occurrences_status
  on public.recurring_order_occurrences(status,scheduled_date);

-- Registro backup verificati/ripristini guidati (solo metadati, mai contenuto).
create table if not exists public.backup_runs (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('export','verify','restore_plan')),
  file_name text,
  sha256 text,
  total_rows bigint not null default 0,
  table_counts jsonb not null default '{}'::jsonb,
  complete boolean not null default false,
  omitted_tables jsonb not null default '[]'::jsonb,
  notes text,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);

alter table public.lot_recall_events enable row level security;
alter table public.inventory_sessions enable row level security;
alter table public.inventory_items enable row level security;
alter table public.payment_reminders enable row level security;
alter table public.recurring_orders enable row level security;
alter table public.recurring_order_items enable row level security;
alter table public.recurring_order_occurrences enable row level security;
alter table public.backup_runs enable row level security;

do $$
declare t text;
begin
  foreach t in array array['lot_recall_events','inventory_sessions','inventory_items','payment_reminders','recurring_orders','recurring_order_items','recurring_order_occurrences','backup_runs'] loop
    execute format('drop policy if exists %I on public.%I', t||'_admin', t);
    execute format('create policy %I on public.%I for all to authenticated using (public.is_admin()) with check (public.is_admin())', t||'_admin', t);
  end loop;
end $$;

-- Blocca/sblocca/richiamo in modo atomico e lascia storico.
create or replace function public.set_lot_block_admin(
  p_lot_type text,p_lot_id uuid,p_action text,p_reason text default null
) returns jsonb
language plpgsql security definer set search_path=public
as $$
declare v_code text; v_customers jsonb := '[]'::jsonb; v_status text;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_lot_type not in ('base','ingredient') then raise exception 'Tipo lotto non valido'; end if;
  if p_action not in ('blocked','recall','unblocked','closed') then raise exception 'Azione non valida'; end if;

  if p_lot_type='base' then
    select code into v_code from public.lots where id=p_lot_id for update;
    if v_code is null then raise exception 'Lotto basi non trovato'; end if;
    select coalesce(jsonb_agg(distinct jsonb_build_object(
      'customer_id',o.customer_id,'customer_name',c.name,'order_id',o.id,
      'requested_date',o.requested_date,'status',o.status,'quantity',a.quantity,'delivered',a.delivered
    )),'[]'::jsonb) into v_customers
    from public.lot_allocations a
    join public.orders o on o.id=a.order_id and o.status<>'annullato'
    join public.customers c on c.id=o.customer_id
    where a.lot_id=p_lot_id;
    v_status := case when p_action='unblocked' then 'none' else p_action end;
    update public.lots set
      recall_status=v_status,
      blocked_at=case when p_action in ('blocked','recall') then coalesce(blocked_at,now()) when p_action='unblocked' then null else blocked_at end,
      recalled_at=case when p_action='recall' then coalesce(recalled_at,now()) else recalled_at end,
      block_reason=case when p_action='unblocked' then null else coalesce(nullif(trim(p_reason),''),block_reason) end,
      recall_notes=case when p_action='recall' then coalesce(nullif(trim(p_reason),''),recall_notes) else recall_notes end,
      status=case
        when p_action in ('blocked','recall') then 'bloccato'
        when p_action='unblocked' and status='bloccato' then case when quantity_available>0 then 'in_magazzino' else 'esaurito' end
        else status end
    where id=p_lot_id;
  else
    select supplier_lot_code into v_code from public.ingredient_lots where id=p_lot_id for update;
    if v_code is null then raise exception 'Lotto materia prima non trovato'; end if;
    select coalesce(jsonb_agg(distinct jsonb_build_object(
      'customer_id',o.customer_id,'customer_name',c.name,'order_id',o.id,
      'requested_date',o.requested_date,'status',o.status,'quantity',a.quantity,'delivered',a.delivered,
      'base_lot_code',bl.code
    )),'[]'::jsonb) into v_customers
    from public.production_ingredient_usages u
    join public.lots bl on bl.production_id=u.production_id
    join public.lot_allocations a on a.lot_id=bl.id
    join public.orders o on o.id=a.order_id and o.status<>'annullato'
    join public.customers c on c.id=o.customer_id
    where u.ingredient_lot_id=p_lot_id;
    v_status := case when p_action='unblocked' then 'none' else p_action end;
    update public.ingredient_lots set
      recall_status=v_status,
      blocked_at=case when p_action in ('blocked','recall') then coalesce(blocked_at,now()) when p_action='unblocked' then null else blocked_at end,
      recalled_at=case when p_action='recall' then coalesce(recalled_at,now()) else recalled_at end,
      block_reason=case when p_action='unblocked' then null else coalesce(nullif(trim(p_reason),''),block_reason) end,
      recall_notes=case when p_action='recall' then coalesce(nullif(trim(p_reason),''),recall_notes) else recall_notes end
    where id=p_lot_id;
  end if;

  insert into public.lot_recall_events(lot_type,lot_id,lot_code_snapshot,action,reason,affected_customers,created_by)
  values(p_lot_type,p_lot_id,v_code,p_action,nullif(trim(p_reason),''),v_customers,auth.uid());
  return jsonb_build_object('lot_type',p_lot_type,'lot_id',p_lot_id,'code',v_code,'action',p_action,'affected_customers',v_customers);
end $$;
revoke all on function public.set_lot_block_admin(text,uuid,text,text) from public,anon;
grant execute on function public.set_lot_block_admin(text,uuid,text,text) to authenticated;

-- Applica rettifiche inventario: solo righe conteggiate, motivo obbligatorio se differenza.
create or replace function public.apply_inventory_session_admin(p_session_id uuid)
returns jsonb
language plpgsql security definer set search_path=public
as $$
declare r record; v_applied int:=0; v_current numeric; v_diff numeric;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  perform 1 from public.inventory_sessions where id=p_session_id and status='open' for update;
  if not found then raise exception 'Inventario non aperto o non trovato'; end if;

  for r in select * from public.inventory_items
           where session_id=p_session_id and counted_quantity is not null and applied_at is null
           order by item_type,code_snapshot
  loop
    if r.item_type='base_lot' then
      select quantity_available into v_current from public.lots where id=r.lot_id for update;
      if v_current is null then raise exception 'Lotto basi % non trovato',r.code_snapshot; end if;
      if r.counted_quantity<>round(r.counted_quantity) or r.counted_quantity<0 then raise exception 'Conteggio basi non valido per %',r.code_snapshot; end if;
      v_diff:=r.counted_quantity-v_current;
      if v_diff<>0 and coalesce(trim(r.reason),'')='' then raise exception 'Motivo obbligatorio per rettifica lotto %',r.code_snapshot; end if;
      update public.lots set
        quantity_available=r.counted_quantity::int,
        quantity_initial=greatest(quantity_initial,r.counted_quantity::int),
        status=case when recall_status in ('blocked','recall') then 'bloccato'
                    when r.counted_quantity>0 then 'in_magazzino' else 'esaurito' end
      where id=r.lot_id;
      if v_diff<>0 then
        insert into public.stock_movements(item_type,item_id,description,quantity,notes)
        values('base_lot',r.lot_id,'Rettifica inventario lotto '||coalesce(r.code_snapshot,''),v_diff,r.reason);
      end if;
    else
      select quantity_available into v_current from public.ingredient_lots where id=r.lot_id for update;
      if v_current is null then raise exception 'Lotto materia prima % non trovato',r.code_snapshot; end if;
      if r.counted_quantity<0 then raise exception 'Conteggio non valido per %',r.code_snapshot; end if;
      v_diff:=r.counted_quantity-v_current;
      if v_diff<>0 and coalesce(trim(r.reason),'')='' then raise exception 'Motivo obbligatorio per rettifica lotto %',r.code_snapshot; end if;
      update public.ingredient_lots set
        quantity_available=r.counted_quantity,
        quantity_initial=greatest(quantity_initial,r.counted_quantity)
      where id=r.lot_id;
      if v_diff<>0 then
        insert into public.stock_movements(item_type,item_id,description,quantity,notes)
        values('ingredient_lot',r.lot_id,'Rettifica inventario '||coalesce(r.name_snapshot,'materia prima')||' lotto '||coalesce(r.code_snapshot,''),v_diff,r.reason);
      end if;
    end if;
    update public.inventory_items set expected_quantity=v_current,applied_at=now(),updated_at=now() where id=r.id;
    v_applied:=v_applied+1;
  end loop;

  update public.inventory_sessions set status='closed',closed_at=now(),updated_at=now() where id=p_session_id;
  return jsonb_build_object('session_id',p_session_id,'applied',v_applied);
end $$;
revoke all on function public.apply_inventory_session_admin(uuid) from public,anon;
grant execute on function public.apply_inventory_session_admin(uuid) to authenticated;

commit;

-- Guardie server: un lotto bloccato/richiamato non può essere assegnato né consumato.
begin;
create or replace function public.guard_blocked_base_lot_allocation()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if exists(select 1 from public.lots where id=new.lot_id and (status='bloccato' or recall_status in ('blocked','recall'))) then
    raise exception 'Lotto basi bloccato o in richiamo: assegnazione non consentita';
  end if;
  return new;
end $$;
drop trigger if exists trg_guard_blocked_base_lot_allocation on public.lot_allocations;
create trigger trg_guard_blocked_base_lot_allocation
before insert or update of lot_id,quantity on public.lot_allocations
for each row execute function public.guard_blocked_base_lot_allocation();

create or replace function public.guard_blocked_ingredient_lot_usage()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if new.ingredient_lot_id is not null and exists(
    select 1 from public.ingredient_lots
    where id=new.ingredient_lot_id and recall_status in ('blocked','recall')
  ) then
    raise exception 'Lotto materia prima bloccato o in richiamo: uso non consentito';
  end if;
  return new;
end $$;
drop trigger if exists trg_guard_blocked_ingredient_lot_usage on public.production_ingredient_usages;
create trigger trg_guard_blocked_ingredient_lot_usage
before insert or update of ingredient_lot_id,quantity_used on public.production_ingredient_usages
for each row execute function public.guard_blocked_ingredient_lot_usage();
commit;

-- Menja Club: menu condimenti riservato ai soci attivi (migrazione 20270101)
-- Menja i Mut — Menu condimenti riservato ai soci Menja Club attivi.
-- Idempotente. Foto caricate in bucket Storage privato (free tier), URL firmati lato app.

create or replace function public.is_active_menja_club_member()
returns boolean
language sql stable security definer set search_path = public as $$
  select exists(
    select 1
    from public.profiles p
    join public.customers c on c.id = p.customer_id
    join public.menja_club_memberships m on m.customer_id = c.id
    where p.id = auth.uid()
      and p.role = 'cliente'
      and p.approved = true
      and p.customer_type = 'privato'
      and c.type = 'privato'
      and c.active = true
      and m.status = 'active'
      and (m.expires_at is null or m.expires_at > now())
  )
$$;

create table if not exists public.menja_club_toppings (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 1 and 120),
  description text check (description is null or char_length(description) <= 600),
  ingredients text,
  preparation text,
  prep_minutes int check (prep_minutes is null or prep_minutes between 1 and 240),
  difficulty text not null default 'Facile' check (difficulty in ('Facile','Media','Difficile')),
  category text not null default 'Classiche'
    check (category in ('Classiche','Sarde','Vegetariane','Piccanti','Premium','Dolci','Altre')),
  image_url text check (image_url is null or image_url ~* '^https?://'),
  image_path text,
  active boolean not null default true,
  sort_order int not null default 0,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_menja_club_toppings_active_order
  on public.menja_club_toppings(active, sort_order, name);

create or replace function public.touch_menja_club_topping()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.updated_at := now();
  if tg_op = 'INSERT' and new.created_by is null then
    new.created_by := auth.uid();
  end if;
  return new;
end $$;

drop trigger if exists trg_touch_menja_club_topping on public.menja_club_toppings;
create trigger trg_touch_menja_club_topping
before insert or update on public.menja_club_toppings
for each row execute function public.touch_menja_club_topping();

alter table public.menja_club_toppings enable row level security;

drop policy if exists menja_club_toppings_admin_all on public.menja_club_toppings;
create policy menja_club_toppings_admin_all on public.menja_club_toppings
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists menja_club_toppings_active_member_read on public.menja_club_toppings;
create policy menja_club_toppings_active_member_read on public.menja_club_toppings
  for select using (active = true and public.is_active_menja_club_member());

revoke all on table public.menja_club_toppings from public, anon;
grant select, insert, update, delete on table public.menja_club_toppings to authenticated;

revoke all on function public.is_active_menja_club_member() from public, anon;
grant execute on function public.is_active_menja_club_member() to authenticated;
revoke all on function public.touch_menja_club_topping() from public, anon, authenticated;

-- Bucket privato per le foto: niente URL pubblici permanenti.
-- L'app genera URL firmati temporanei; le policy sotto decidono chi può leggerli.
do $$
begin
  if exists(select 1 from information_schema.schemata where schema_name='storage')
     and exists(select 1 from information_schema.tables where table_schema='storage' and table_name='buckets') then
    insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
    values('menja-club-toppings','menja-club-toppings',false,5242880,array['image/jpeg','image/png','image/webp'])
    on conflict(id) do update set public=false,file_size_limit=5242880,
      allowed_mime_types=array['image/jpeg','image/png','image/webp'];
  end if;

  if exists(select 1 from information_schema.tables where table_schema='storage' and table_name='objects') then
    execute 'drop policy if exists menja_club_topping_images_admin_all on storage.objects';
    execute 'create policy menja_club_topping_images_admin_all on storage.objects for all to authenticated using (bucket_id=''menja-club-toppings'' and public.is_admin()) with check (bucket_id=''menja-club-toppings'' and public.is_admin())';
    execute 'drop policy if exists menja_club_topping_images_member_read on storage.objects';
    execute 'create policy menja_club_topping_images_member_read on storage.objects for select to authenticated using (bucket_id=''menja-club-toppings'' and public.is_active_menja_club_member() and exists(select 1 from public.menja_club_toppings t where t.active=true and t.image_path=storage.objects.name))';
  end if;
end $$;

do $$ begin
  begin alter publication supabase_realtime add table public.menja_club_toppings;
  exception when duplicate_object then null; end;
end $$;


-- 20270101_menja_club_prezzo_10: prezzo Menja Club 10,00 euro.
-- Aggiorna solo impostazione corrente e default futuri.
-- Non modifica membership esistenti, snapshot prezzo o pagamenti/incassi gia registrati.
alter table public.fidelity_settings
  alter column menja_club_price set default 10.00;
alter table public.menja_club_memberships
  alter column price_snapshot set default 10.00;
-- Nessun UPDATE forzato dell'impostazione in schema.sql: su un database
-- esistente usare la migrazione prezzo_10; rieseguire lo schema non deve
-- sovrascrivere un prezzo Club diverso scelto successivamente dall'admin.


-- HACCP / Controllo ASL (migrazione 20270101_haccp_controllo_asl)
-- Menja i Mut — HACCP / Controllo ASL
-- Fascicolo aziendale e archivio documenti esterni, solo amministratore.
-- Idempotente. Non cancella e non modifica dati operativi esistenti.
-- I file stanno in bucket Storage privato; l'app usa URL firmati temporanei.

create table if not exists public.haccp_company_profile (
  id int primary key check (id = 1),
  legal_name text,
  trade_name text not null default 'Menja i Mut — Pizza Lab',
  address text,
  city text,
  postal_code text,
  province text,
  vat_number text,
  fiscal_code text,
  phone text,
  email text,
  pec text,
  responsible_name text,
  responsible_role text,
  activity_description text,
  registration_type text,
  registration_number text,
  registration_date date,
  notes text,
  updated_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

insert into public.haccp_company_profile(id, trade_name, city, province, activity_description)
values (1, 'Menja i Mut — Pizza Lab', 'Alghero', 'SS', 'Produzione e vendita di basi pizza precotte')
on conflict (id) do nothing;

create table if not exists public.haccp_documents (
  id uuid primary key default gen_random_uuid(),
  category text not null check (category in (
    'manuale_autocontrollo','scia_registrazione','planimetria','formazione',
    'schede_tecniche','conformita_imballaggi','schede_sicurezza','tarature',
    'manutenzione','analisi','controllo_infestanti','rifiuti','contratti_fornitori',
    'etichette_approvate','procedure_richiamo','verbali_asl','altro'
  )),
  title text not null check (char_length(trim(title)) between 1 and 180),
  description text,
  issuer text,
  document_date date,
  expiry_date date,
  file_path text,
  file_name text,
  mime_type text,
  file_size bigint check (file_size is null or file_size >= 0),
  external_url text check (external_url is null or external_url ~* '^https?://'),
  notes text,
  active boolean not null default true,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (expiry_date is null or document_date is null or expiry_date >= document_date)
);

create index if not exists idx_haccp_documents_category_expiry
  on public.haccp_documents(active, category, expiry_date, document_date desc);
create index if not exists idx_haccp_documents_created
  on public.haccp_documents(created_at desc);

create or replace function public.touch_haccp_asl_record()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.updated_at := now();
  if tg_table_name = 'haccp_documents' and tg_op = 'INSERT' and new.created_by is null then
    new.created_by := auth.uid();
  end if;
  if tg_table_name = 'haccp_company_profile' then
    new.updated_by := auth.uid();
  end if;
  return new;
end $$;

drop trigger if exists trg_touch_haccp_company_profile on public.haccp_company_profile;
create trigger trg_touch_haccp_company_profile
before insert or update on public.haccp_company_profile
for each row execute function public.touch_haccp_asl_record();

drop trigger if exists trg_touch_haccp_documents on public.haccp_documents;
create trigger trg_touch_haccp_documents
before insert or update on public.haccp_documents
for each row execute function public.touch_haccp_asl_record();

alter table public.haccp_company_profile enable row level security;
alter table public.haccp_documents enable row level security;

drop policy if exists haccp_company_profile_admin_all on public.haccp_company_profile;
create policy haccp_company_profile_admin_all on public.haccp_company_profile
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists haccp_documents_admin_all on public.haccp_documents;
create policy haccp_documents_admin_all on public.haccp_documents
  for all using (public.is_admin()) with check (public.is_admin());

revoke all on table public.haccp_company_profile from public, anon;
revoke all on table public.haccp_documents from public, anon;
grant select, insert, update, delete on table public.haccp_company_profile to authenticated;
grant select, insert, update, delete on table public.haccp_documents to authenticated;
revoke all on function public.touch_haccp_asl_record() from public, anon, authenticated;

-- Bucket privato documenti ASL: PDF e immagini, massimo 20 MB per file.
do $$
begin
  if exists(select 1 from information_schema.schemata where schema_name='storage')
     and exists(select 1 from information_schema.tables where table_schema='storage' and table_name='buckets') then
    insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
    values('haccp-documents','haccp-documents',false,20971520,
      array['application/pdf','image/jpeg','image/png','image/webp'])
    on conflict(id) do update set public=false,file_size_limit=20971520,
      allowed_mime_types=array['application/pdf','image/jpeg','image/png','image/webp'];
  end if;

  if exists(select 1 from information_schema.tables where table_schema='storage' and table_name='objects') then
    execute 'drop policy if exists haccp_documents_storage_admin_all on storage.objects';
    execute 'create policy haccp_documents_storage_admin_all on storage.objects for all to authenticated using (bucket_id=''haccp-documents'' and public.is_admin()) with check (bucket_id=''haccp-documents'' and public.is_admin())';
  end if;
end $$;

do $$ begin
  begin alter publication supabase_realtime add table public.haccp_company_profile;
  exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.haccp_documents;
  exception when duplicate_object then null; end;
end $$;

-- La correzione one-off dell'abbonamento attivo da 5,00 € a 10,00 € resta
-- solo nella migrazione 20270101_menja_club_attivo_prezzo_10.sql, già
-- applicata al database reale. Non è incorporata in schema.sql: rieseguire
-- lo schema non deve riscrivere membership/pagamenti/fatture, e in una
-- installazione fresca i default Club sono già 10,00 €.

-- Audit anomalie 01/01/2027 (stessa logica della migrazione dedicata)
-- Menja i Mut — audit anomalie 01/01/2027.
-- Correzioni sicure e idempotenti: nessuna modifica a prezzi, membership,
-- pagamenti o dati operativi. Da eseguire una volta dopo le migrazioni
-- Menja Club condimenti/HACCP Controllo ASL già pubblicate.
begin;

-- 1) Ripara l'eventuale refuso v_v_customer_type presente solo in una
--    versione incorporata in schema.sql. Se la funzione live è già corretta,
--    questo blocco non la riscrive.
do $$
declare
  v_def text;
begin
  select pg_get_functiondef(p.oid)
    into v_def
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = 'complete_my_customer_data'
    and pg_get_function_identity_arguments(p.oid) = 'p_email text, p_phone text, p_birth_date date'
  limit 1;

  if v_def is null then
    raise exception 'Funzione complete_my_customer_data(text,text,date) non trovata: applicare prima le migrazioni precedenti';
  end if;

  if position('v_v_customer_type' in v_def) > 0 then
    execute replace(v_def, 'v_v_customer_type', 'v_customer_type');
  end if;
end $$;

-- 2) Verifica/rende esplicita la dicitura "offerte in anteprima" nella
--    notifica di attivazione Club. A differenza della migrazione precedente,
--    non è un no-op silenzioso se funzione o testo atteso mancano.
do $$
declare
  v_def text;
begin
  select pg_get_functiondef(p.oid)
    into v_def
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = 'menja_club_activate_internal'
    and pg_get_function_identity_arguments(p.oid) =
      'p_membership_id uuid, p_amount numeric, p_payment_method text, p_paid_at date, p_birth_date date, p_note text'
  limit 1;

  if v_def is null then
    raise exception 'Funzione menja_club_activate_internal non trovata: applicare prima la migrazione Menja Club';
  end if;

  if position('accesso anticipato a offerte e assaggi' in v_def) > 0 then
    v_def := replace(v_def, 'accesso anticipato a offerte e assaggi', 'offerte in anteprima');
    execute v_def;
  end if;

  select pg_get_functiondef(p.oid)
    into v_def
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = 'menja_club_activate_internal'
    and pg_get_function_identity_arguments(p.oid) =
      'p_membership_id uuid, p_amount numeric, p_payment_method text, p_paid_at date, p_birth_date date, p_note text'
  limit 1;

  if position('offerte in anteprima' in coalesce(v_def,'')) = 0 then
    raise exception 'Dicitura offerte in anteprima non presente nella funzione di attivazione Menja Club';
  end if;
end $$;

-- 3) Grant espliciti: RLS resta la protezione per riga, ma anon/public non
--    devono dipendere dai default privileges del progetto.
do $$
declare
  r record;
begin
  for r in
    select tablename
    from pg_tables
    where schemaname = 'public'
  loop
    execute format('revoke all on table public.%I from public, anon', r.tablename);
    execute format('grant select, insert, update, delete on table public.%I to authenticated', r.tablename);
  end loop;
end $$;

-- Funzioni interne recenti: niente esecuzione anonima.
do $$
begin
  if to_regprocedure('public.consume_ingredient_lot_v2(uuid,uuid,numeric,numeric,text)') is not null then
    revoke all on function public.consume_ingredient_lot_v2(uuid,uuid,numeric,numeric,text) from public, anon;
    grant execute on function public.consume_ingredient_lot_v2(uuid,uuid,numeric,numeric,text) to authenticated;
  end if;
  if to_regprocedure('public.guard_blocked_base_lot_allocation()') is not null then
    revoke all on function public.guard_blocked_base_lot_allocation() from public, anon, authenticated;
  end if;
  if to_regprocedure('public.guard_blocked_ingredient_lot_usage()') is not null then
    revoke all on function public.guard_blocked_ingredient_lot_usage() from public, anon, authenticated;
  end if;
end $$;

-- 4) Policy recenti esplicitamente solo per utenti autenticati.
do $$
begin
  if to_regclass('public.menja_club_toppings') is not null then
    drop policy if exists menja_club_toppings_admin_all on public.menja_club_toppings;
    create policy menja_club_toppings_admin_all on public.menja_club_toppings
      for all to authenticated
      using (public.is_admin()) with check (public.is_admin());

    drop policy if exists menja_club_toppings_active_member_read on public.menja_club_toppings;
    create policy menja_club_toppings_active_member_read on public.menja_club_toppings
      for select to authenticated
      using (active = true and public.is_active_menja_club_member());
  end if;

  if to_regclass('public.haccp_company_profile') is not null then
    drop policy if exists haccp_company_profile_admin_all on public.haccp_company_profile;
    create policy haccp_company_profile_admin_all on public.haccp_company_profile
      for all to authenticated
      using (public.is_admin()) with check (public.is_admin());
  end if;

  if to_regclass('public.haccp_documents') is not null then
    drop policy if exists haccp_documents_admin_all on public.haccp_documents;
    create policy haccp_documents_admin_all on public.haccp_documents
      for all to authenticated
      using (public.is_admin()) with check (public.is_admin());
  end if;
end $$;

-- 5) Nuovi URL esterni solo HTTPS. NOT VALID evita di bloccare la migrazione
--    per eventuali vecchi link HTTP già presenti; insert/update futuri sono
--    comunque controllati dal vincolo.
do $$
begin
  if to_regclass('public.menja_club_toppings') is not null
     and not exists (
       select 1 from pg_constraint
       where conname = 'menja_club_toppings_image_url_https'
         and conrelid = 'public.menja_club_toppings'::regclass
     ) then
    alter table public.menja_club_toppings
      add constraint menja_club_toppings_image_url_https
      check (image_url is null or image_url ~* '^https://') not valid;
  end if;

  if to_regclass('public.haccp_documents') is not null
     and not exists (
       select 1 from pg_constraint
       where conname = 'haccp_documents_external_url_https'
         and conrelid = 'public.haccp_documents'::regclass
     ) then
    alter table public.haccp_documents
      add constraint haccp_documents_external_url_https
      check (external_url is null or external_url ~* '^https://') not valid;
  end if;
end $$;

commit;


-- ===== Profilo cliente modificabile (20270102-profilo-cliente1) =====
-- Menja i Mut — profilo cliente modificabile dal cliente.
-- Il cliente aggiorna solo i propri dati consentiti tramite RPC.
-- Email, data di nascita, tipo cliente, approvazione, collegamento scheda
-- e prezzi personalizzati non sono parametri e non vengono mai aggiornati.
-- Idempotente; da eseguire una volta su database esistente.

begin;

alter table public.profiles add column if not exists phone text;
alter table public.profiles add column if not exists delivery_address text;
alter table public.profiles add column if not exists vat_number text;
alter table public.profiles add column if not exists contact_email text;
alter table public.profiles add column if not exists birth_date date;
alter table public.customers add column if not exists birth_date date;

create or replace function public.update_my_customer_profile(
  p_name text,
  p_contact_name text,
  p_phone text,
  p_address text,
  p_delivery_address text,
  p_vat_number text,
  p_fiscal_code text,
  p_sdi_code text,
  p_pec text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_profile public.profiles;
  v_customer public.customers;
  v_name text := nullif(regexp_replace(trim(coalesce(p_name,'')), '\s+', ' ', 'g'), '');
  v_contact_name text := nullif(regexp_replace(trim(coalesce(p_contact_name,'')), '\s+', ' ', 'g'), '');
  v_phone text := nullif(regexp_replace(trim(coalesce(p_phone,'')), '\s+', ' ', 'g'), '');
  v_address text := nullif(regexp_replace(trim(coalesce(p_address,'')), '\s+', ' ', 'g'), '');
  v_delivery_address text := nullif(regexp_replace(trim(coalesce(p_delivery_address,'')), '\s+', ' ', 'g'), '');
  v_vat_number text := nullif(upper(regexp_replace(trim(coalesce(p_vat_number,'')), '\s+', '', 'g')), '');
  v_fiscal_code text := nullif(upper(regexp_replace(trim(coalesce(p_fiscal_code,'')), '\s+', '', 'g')), '');
  v_sdi_code text := nullif(upper(regexp_replace(trim(coalesce(p_sdi_code,'')), '\s+', '', 'g')), '');
  v_pec text := nullif(lower(trim(coalesce(p_pec,''))), '');
  v_phone_digits text;
  v_changed text[] := array[]::text[];
begin
  if auth.uid() is null then
    raise exception 'Accesso richiesto per modificare il profilo.';
  end if;

  select * into v_profile
  from public.profiles
  where id = auth.uid()
  for update;

  if v_profile.id is null
     or v_profile.role <> 'cliente'
     or coalesce(v_profile.approved,false) is not true
     or v_profile.customer_id is null then
    raise exception 'Profilo cliente non approvato o scheda cliente non collegata.';
  end if;

  select * into v_customer
  from public.customers
  where id = v_profile.customer_id
  for update;

  if v_customer.id is null or coalesce(v_customer.active,true) is not true then
    raise exception 'Scheda cliente non attiva: contatta Menja i Mut.';
  end if;

  if v_profile.customer_type is distinct from v_customer.type then
    raise exception 'Tipo cliente da verificare: contatta Menja i Mut.';
  end if;

  if v_name is null or char_length(v_name) < 2 or char_length(v_name) > 160 then
    raise exception 'Inserisci nome e cognome oppure ragione sociale (massimo 160 caratteri).';
  end if;
  if v_contact_name is not null and char_length(v_contact_name) > 120 then
    raise exception 'Referente troppo lungo (massimo 120 caratteri).';
  end if;
  if v_address is not null and char_length(v_address) > 220 then
    raise exception 'Indirizzo troppo lungo (massimo 220 caratteri).';
  end if;
  if v_delivery_address is not null and char_length(v_delivery_address) > 220 then
    raise exception 'Indirizzo di consegna troppo lungo (massimo 220 caratteri).';
  end if;

  v_phone_digits := regexp_replace(coalesce(v_phone,''), '\D', '', 'g');
  if v_phone is null
     or v_phone !~ '^\+?[0-9][0-9 .()/-]*$'
     or (
       (left(v_phone,1) = '+' and not (char_length(v_phone_digits) between 8 and 15 and left(v_phone_digits,1) <> '0'))
       or (left(v_phone_digits,4) = '0039' and not (char_length(substr(v_phone_digits,5)) between 9 and 11))
       or (left(v_phone,1) <> '+' and left(v_phone_digits,4) <> '0039'
           and not (left(v_phone_digits,1) in ('0','3') and char_length(v_phone_digits) between 9 and 11))
     ) then
    raise exception 'Inserisci un numero di telefono valido. Esempio: 333 1234567 oppure +39 333 1234567.';
  end if;

  if v_customer.type = 'privato' then
    -- Campi aziendali ignorati per i privati, anche se inviati via API.
    v_contact_name := v_name;
    v_delivery_address := v_address;
    -- Campi aziendali eventualmente presenti in scheda restano intatti.
    v_vat_number := v_customer.vat_number;
    v_sdi_code := v_customer.sdi_code;
    v_pec := v_customer.pec;
  else
    v_delivery_address := coalesce(v_delivery_address, v_address);
  end if;

  if v_vat_number is not null and v_vat_number !~ '^[A-Z0-9]{5,32}$' then
    raise exception 'Controlla la partita IVA: usa solo lettere e numeri, senza spazi.';
  end if;
  if v_fiscal_code is not null and v_fiscal_code !~ '^[A-Z0-9]{5,32}$' then
    raise exception 'Controlla il codice fiscale: usa solo lettere e numeri, senza spazi.';
  end if;
  if v_sdi_code is not null and v_sdi_code !~ '^[A-Z0-9]{6,7}$' then
    raise exception 'Il codice SDI deve avere 6 o 7 caratteri, solo lettere e numeri.';
  end if;
  if v_pec is not null and (char_length(v_pec) > 180 or v_pec !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$') then
    raise exception 'Inserisci un indirizzo PEC valido oppure lascia il campo vuoto.';
  end if;

  if v_customer.name is distinct from v_name or v_profile.full_name is distinct from v_name then v_changed := array_append(v_changed, case when v_customer.type='azienda' then 'ragione sociale' else 'nome e cognome' end); end if;
  if v_customer.type = 'azienda' and v_customer.contact_name is distinct from v_contact_name then v_changed := array_append(v_changed, 'referente'); end if;
  if v_customer.phone is distinct from v_phone or v_profile.phone is distinct from v_phone then v_changed := array_append(v_changed, 'telefono'); end if;
  if v_customer.address is distinct from v_address then v_changed := array_append(v_changed, case when v_customer.type='azienda' then 'indirizzo sede' else 'indirizzo' end); end if;
  if v_customer.type = 'azienda' and (v_customer.delivery_address is distinct from v_delivery_address or v_profile.delivery_address is distinct from v_delivery_address) then v_changed := array_append(v_changed, 'indirizzo di consegna'); end if;
  if v_customer.type = 'azienda' and (v_customer.vat_number is distinct from v_vat_number or v_profile.vat_number is distinct from v_vat_number) then v_changed := array_append(v_changed, 'partita IVA'); end if;
  if v_customer.fiscal_code is distinct from v_fiscal_code then v_changed := array_append(v_changed, 'codice fiscale'); end if;
  if v_customer.type = 'azienda' and v_customer.sdi_code is distinct from v_sdi_code then v_changed := array_append(v_changed, 'codice SDI'); end if;
  if v_customer.type = 'azienda' and v_customer.pec is distinct from v_pec then v_changed := array_append(v_changed, 'PEC'); end if;

  if cardinality(v_changed) = 0 then
    return jsonb_build_object('changed', false, 'customer_id', v_customer.id, 'changed_fields', '[]'::jsonb);
  end if;

  -- Solo colonne consentite: email, birth_date, type e active restano intatti.
  update public.customers
  set name = v_name,
      contact_name = v_contact_name,
      phone = v_phone,
      address = v_address,
      delivery_address = v_delivery_address,
      vat_number = v_vat_number,
      fiscal_code = v_fiscal_code,
      sdi_code = v_sdi_code,
      pec = v_pec
  where id = v_customer.id;

  -- Sincronizza solo i dati legacy consentiti del profilo.
  -- email, contact_email, birth_date, role, customer_type, approved e
  -- customer_id restano intatti.
  update public.profiles
  set full_name = v_name,
      phone = v_phone,
      delivery_address = v_delivery_address,
      vat_number = v_vat_number
  where id = v_profile.id;

  insert into public.notifications(recipient_role, recipient_customer_id, title, body, link_section)
  values (
    'admin',
    v_customer.id,
    'Profilo cliente aggiornato',
    v_name || ' ha aggiornato dal proprio profilo: ' || array_to_string(v_changed, ', ') || '.',
    'customers'
  );

  return jsonb_build_object(
    'changed', true,
    'customer_id', v_customer.id,
    'changed_fields', to_jsonb(v_changed)
  );
end $$;

revoke all on function public.update_my_customer_profile(text,text,text,text,text,text,text,text,text) from public, anon;
grant execute on function public.update_my_customer_profile(text,text,text,text,text,text,text,text,text) to authenticated;

-- RLS resta la barriera per gli update diretti: il cliente ha solo lettura
-- della propria scheda/profilo; l'admin conserva accesso completo.
alter table public.profiles enable row level security;
alter table public.customers enable row level security;
drop policy if exists profiles_self_read on public.profiles;
create policy profiles_self_read on public.profiles
  for select to authenticated
  using (id = auth.uid() or public.is_admin());
drop policy if exists profiles_admin_all on public.profiles;
create policy profiles_admin_all on public.profiles
  for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
drop policy if exists customers_admin_all on public.customers;
create policy customers_admin_all on public.customers
  for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
drop policy if exists customers_own_read on public.customers;
create policy customers_own_read on public.customers
  for select to authenticated
  using (id = public.my_customer_id());

commit;
