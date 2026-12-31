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
