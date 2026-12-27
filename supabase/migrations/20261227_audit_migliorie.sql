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

commit;
