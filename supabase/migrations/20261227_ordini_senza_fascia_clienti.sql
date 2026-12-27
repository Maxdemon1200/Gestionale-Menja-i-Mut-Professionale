-- Gestionale Menja i Mut — clienti senza fascia oraria; simulazione ordine libera
-- Idempotente. La fascia resta solo interna admin e non è mai richiesta.
begin;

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
  effective_time_slot text;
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

  -- Il trigger create_delivery_for_order crea già consegna/ritiro.
  -- Qui la sincronizziamo senza duplicarla.
  update public.deliveries
  set scheduled_date=p_requested_date,
      time_slot=effective_time_slot,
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
revoke all on function public.create_order_atomic(uuid,uuid,int,date,text,text,text,text) from public, anon;
grant execute on function public.create_order_atomic(uuid,uuid,int,date,text,text,text,text) to authenticated;

commit;
