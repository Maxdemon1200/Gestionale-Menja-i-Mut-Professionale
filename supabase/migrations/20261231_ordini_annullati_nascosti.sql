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
