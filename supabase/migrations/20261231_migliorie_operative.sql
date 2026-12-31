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
