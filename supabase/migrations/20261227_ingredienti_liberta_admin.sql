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
