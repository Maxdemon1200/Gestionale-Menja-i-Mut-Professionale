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
