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
