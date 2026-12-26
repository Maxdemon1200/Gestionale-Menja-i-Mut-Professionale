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
