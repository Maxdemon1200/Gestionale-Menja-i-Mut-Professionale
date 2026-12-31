-- Gestionale Menja i Mut — paginazione ordini/chat/notifiche/storico
-- Idempotente. Indici cursore (created_at,id) e aggregati server coerenti
-- con RLS/ruolo: admin tutto, cliente solo la propria scheda.
begin;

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
