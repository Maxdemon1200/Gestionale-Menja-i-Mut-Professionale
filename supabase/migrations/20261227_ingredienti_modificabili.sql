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
