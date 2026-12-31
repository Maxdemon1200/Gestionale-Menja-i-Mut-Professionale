-- Gestionale Menja i Mut — audit anomalie 2026-12-30
-- Idempotente, gratuito, non cancella dati reali.
-- Corregge: ambiguità customer_type in approvazione, endpoint push arbitrari,
-- guard chat/notifiche su nuove colonne, riferimenti chat coerenti,
-- annullamento ordine cliente limitato al solo stato, scadenza punti e
-- refresh Menja Club giornalieri, timezone database Europe/Rome.
begin;

create or replace function public.approve_profile_with_price(
  p_profile_id uuid,
  p_product_id uuid default null,
  p_custom_unit_price numeric default null,
  p_discount_percent numeric default null,
  p_price_note text default null,
  p_link_mode text default 'auto',
  p_existing_customer_id uuid default null
)
returns public.profiles
language plpgsql security definer set search_path = public
as $$
declare
  profile_row public.profiles;
  customer_row public.customers;
  product_row public.products;
  v_customer_type text;
  exact_count int := 0;
  possible_count int := 0;
  already_approved boolean := false;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_link_mode not in ('auto','existing','new') then raise exception 'Modalità collegamento non valida'; end if;
  if p_custom_unit_price is not null and p_custom_unit_price < 0 then raise exception 'Prezzo personalizzato non valido'; end if;
  if p_discount_percent is not null and (p_discount_percent < 0 or p_discount_percent > 100) then
    raise exception 'Sconto non valido: deve essere tra 0 e 100%%';
  end if;

  select * into profile_row from public.profiles where id=p_profile_id for update;
  if profile_row.id is null then raise exception 'Registrazione inesistente'; end if;
  if profile_row.role='admin' then raise exception 'Account amministratore non approvabile come cliente'; end if;
  already_approved := profile_row.approved;
  v_customer_type := coalesce(profile_row.customer_type,'privato');

  if p_product_id is not null then
    select * into product_row from public.products where id=p_product_id;
    if product_row.id is null then raise exception 'Prodotto inesistente'; end if;
  elsif p_custom_unit_price is not null or p_discount_percent is not null then
    raise exception 'Seleziona il prodotto per il prezzo personalizzato';
  end if;

  -- Account già collegato: riusa quel cliente, mai crearne un altro.
  if profile_row.customer_id is not null then
    select * into customer_row from public.customers where id=profile_row.customer_id for update;
  end if;

  if customer_row.id is null and p_link_mode='existing' then
    if p_existing_customer_id is null then raise exception 'Seleziona il cliente esistente da collegare'; end if;
    select * into customer_row from public.customers where id=p_existing_customer_id for update;
    if customer_row.id is null then raise exception 'Cliente esistente inesistente'; end if;
    -- Il collegamento manuale è consentito solo per un possibile duplicato reale.
    if not (
      public.normalize_customer_name(customer_row.name)=public.normalize_customer_name(profile_row.full_name)
      or public.normalize_customer_name(customer_row.contact_name)=public.normalize_customer_name(profile_row.full_name)
      or (public.normalize_customer_phone(customer_row.phone) is not null
          and public.normalize_customer_phone(customer_row.phone)=public.normalize_customer_phone(profile_row.phone))
      or lower(coalesce(customer_row.email,''))=lower(profile_row.email)
    ) then raise exception 'Il cliente selezionato non coincide per nome, telefono o email'; end if;
  end if;

  if customer_row.id is null and p_link_mode='auto' then
    select count(*) into exact_count from public.customers c
    where c.type=v_customer_type
      and public.normalize_customer_phone(c.phone) is not null
      and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(profile_row.phone)
      and (public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
        or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name));

    if exact_count=1 then
      select c.* into customer_row from public.customers c
      where c.type=v_customer_type
        and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(profile_row.phone)
        and (public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
          or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name))
      for update;
    else
      select count(*) into possible_count from public.customers c
      where public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
         or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name)
         or (public.normalize_customer_phone(c.phone) is not null
             and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(profile_row.phone))
         or lower(coalesce(c.email,''))=lower(profile_row.email);
      if possible_count>0 then
        raise exception 'POSSIBLE_DUPLICATE: scegli se collegare a un cliente esistente o crearne uno nuovo';
      end if;
    end if;
  end if;

  if customer_row.id is not null and exists (
    select 1 from public.profiles p
    where p.customer_id=customer_row.id and p.id<>p_profile_id
      and p.approved and p.role='cliente'
  ) then raise exception 'Cliente già collegato a un altro account approvato'; end if;

  if customer_row.id is null then
    insert into public.customers(name,type,email,phone,delivery_address,address,vat_number,birth_date,active)
    values(coalesce(nullif(profile_row.full_name,''),profile_row.email),v_customer_type,profile_row.email,
      coalesce(profile_row.phone,''),coalesce(profile_row.delivery_address,''),
      coalesce(profile_row.delivery_address,''),coalesce(profile_row.vat_number,''),case when v_customer_type='privato' then profile_row.birth_date else null end,true)
    returning * into customer_row;
  else
    -- Integra solo campi vuoti: nome, tipo, storico, prezzi, Fidelity, Club e chat restano quelli esistenti.
    update public.customers set
      email=coalesce(nullif(trim(coalesce(email,'')),''),profile_row.email),
      phone=coalesce(nullif(trim(coalesce(phone,'')),''),nullif(profile_row.phone,'')),
      delivery_address=coalesce(nullif(trim(coalesce(delivery_address,'')),''),nullif(profile_row.delivery_address,'')),
      address=coalesce(nullif(trim(coalesce(address,'')),''),nullif(profile_row.delivery_address,'')),
      vat_number=coalesce(nullif(trim(coalesce(vat_number,'')),''),nullif(profile_row.vat_number,'')),
      contact_name=case when type='azienda'
        then coalesce(nullif(trim(coalesce(contact_name,'')),''),nullif(profile_row.full_name,''))
        else contact_name end,
      birth_date=case when type='privato' then coalesce(birth_date,profile_row.birth_date) else null end,
      active=true
    where id=customer_row.id returning * into customer_row;
    v_customer_type := customer_row.type;
  end if;

  if p_product_id is not null then
    if p_custom_unit_price is null and p_discount_percent is null then
      delete from public.customer_product_prices where customer_id=customer_row.id and product_id=p_product_id;
    else
      insert into public.customer_product_prices(customer_id,product_id,custom_unit_price,discount_percent,note,created_by,updated_at)
      values(customer_row.id,p_product_id,p_custom_unit_price,p_discount_percent,
        nullif(trim(coalesce(p_price_note,'')),''),auth.uid(),now())
      on conflict(customer_id,product_id) do update set
        custom_unit_price=excluded.custom_unit_price,discount_percent=excluded.discount_percent,
        note=excluded.note,created_by=excluded.created_by,updated_at=now();
    end if;
  end if;

  update public.profiles set approved=true,customer_id=customer_row.id,role='cliente',customer_type=v_customer_type
  where id=p_profile_id returning * into profile_row;

  if v_customer_type='privato' then
    insert into public.fidelity_accounts(customer_id) values(customer_row.id)
    on conflict(customer_id) do nothing;
  end if;

  if v_customer_type='privato' and profile_row.birth_date is not null
     and customer_row.birth_date is not null and customer_row.birth_date<>profile_row.birth_date
     and not already_approved then
    insert into public.notifications(recipient_role,title,body,link_section)
    values('admin','Conflitto data di nascita',
      'La data dichiarata in registrazione differisce da quella già in archivio per '||customer_row.name||'. È stata mantenuta quella esistente.','customers');
  end if;
  if not already_approved then
    insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
    values('cliente',customer_row.id,'Account approvato','Ora puoi ordinare e chattare con Menja i Mut.','dashboard');
  end if;
  return profile_row;
end $$;

revoke all on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) from public, anon;
grant execute on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) to authenticated;

-- Push: solo provider noti. Impedisce a un account autenticato di far chiamare
-- alla Edge Function un URL https arbitrario tramite subscription finte.
create or replace function public.is_allowed_push_endpoint(p_endpoint text)
returns boolean
language sql immutable set search_path = public as $$
  select p_endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[^/]+\.notify\.windows\.com|[^/]+\.push\.apple\.com)(/.*)?$'
$$;
revoke all on function public.is_allowed_push_endpoint(text) from public, anon, authenticated;

create or replace function public.claim_push_subscription(
  p_endpoint text,
  p_subscription jsonb,
  p_user_agent text default null
)
returns public.push_subscriptions
language plpgsql security definer set search_path = public
as $$
declare
  profile_row public.profiles;
  result public.push_subscriptions;
begin
  if auth.uid() is null then raise exception 'Accesso richiesto'; end if;
  if p_endpoint is null or length(p_endpoint) > 2000
     or not public.is_allowed_push_endpoint(p_endpoint) then
    raise exception 'Endpoint push non valido';
  end if;
  if p_subscription is null
     or p_subscription->>'endpoint' is distinct from p_endpoint
     or coalesce(p_subscription->'keys'->>'p256dh','') = ''
     or coalesce(p_subscription->'keys'->>'auth','') = ''
     or length(p_subscription::text) > 8000 then
    raise exception 'Subscription push non valida';
  end if;
  select * into profile_row from public.profiles where id = auth.uid();
  if profile_row.id is null then raise exception 'Profilo inesistente'; end if;
  insert into public.push_subscriptions(
    profile_id, customer_id, endpoint, subscription, user_agent, updated_at
  ) values (
    profile_row.id, profile_row.customer_id, p_endpoint, p_subscription,
    left(p_user_agent, 300), now()
  )
  on conflict(endpoint) do update set
    profile_id = excluded.profile_id,
    customer_id = excluded.customer_id,
    subscription = excluded.subscription,
    user_agent = excluded.user_agent,
    updated_at = now()
  returning * into result;
  return result;
end $$;
revoke all on function public.claim_push_subscription(text,jsonb,text) from public, anon;
grant execute on function public.claim_push_subscription(text,jsonb,text) to authenticated;

-- L'app usa la RPC per registrare e DELETE per scollegare: niente INSERT/UPDATE diretti.
drop policy if exists push_own on public.push_subscriptions;
drop policy if exists push_own_read on public.push_subscriptions;
create policy push_own_read on public.push_subscriptions for select
  using (profile_id = auth.uid());
drop policy if exists push_own_delete on public.push_subscriptions;
create policy push_own_delete on public.push_subscriptions for delete
  using (profile_id = auth.uid());

-- Chat cliente: riferimenti solo a propri ordini/lotti allocati, niente Club altrui.
create or replace function public.guard_chat_client_insert()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    if new.order_id is not null and not exists (
      select 1 from public.orders o where o.id=new.order_id and o.customer_id=new.customer_id
    ) then raise exception 'Ordine chat non valido'; end if;
    if new.lot_id is not null and not exists (
      select 1 from public.lot_allocations a
      join public.orders o on o.id=a.order_id
      where a.lot_id=new.lot_id and o.customer_id=new.customer_id
    ) then raise exception 'Lotto chat non valido'; end if;
    if new.menja_club_membership_id is not null and not exists (
      select 1 from public.menja_club_memberships m
      where m.id=new.menja_club_membership_id and m.customer_id=new.customer_id
    ) then raise exception 'Richiesta Menja Club non valida'; end if;
  end if;
  return new;
end $$;
revoke all on function public.guard_chat_client_insert() from public, anon, authenticated;
drop trigger if exists trg_guard_chat_client_insert on public.chat_messages;
create trigger trg_guard_chat_client_insert before insert on public.chat_messages
for each row execute function public.guard_chat_client_insert();

-- Cliente aggiorna solo read_at (chat/notifiche), incluse colonne aggiunte dopo.
create or replace function public.guard_chat_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() and (
    new.id is distinct from old.id or new.body is distinct from old.body or
    new.customer_id is distinct from old.customer_id or
    new.sender_role is distinct from old.sender_role or
    new.sender_profile_id is distinct from old.sender_profile_id or
    new.order_id is distinct from old.order_id or new.lot_id is distinct from old.lot_id or
    new.menja_club_membership_id is distinct from old.menja_club_membership_id or
    new.created_at is distinct from old.created_at) then
    raise exception 'Modifica messaggio non consentita';
  end if;
  return new;
end $$;
revoke all on function public.guard_chat_client_update() from public, anon, authenticated;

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

-- Annullamento cliente: può cambiare solo stato (+ updated_at automatico),
-- non totale/data/cliente/creatore nello stesso UPDATE.
create or replace function public.guard_order_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() and tg_op='UPDATE' and (
    new.id is distinct from old.id or new.customer_id is distinct from old.customer_id or
    new.fulfillment is distinct from old.fulfillment or
    new.requested_date is distinct from old.requested_date or
    new.time_slot is distinct from old.time_slot or new.address is distinct from old.address or
    new.notes is distinct from old.notes or new.subtotal is distinct from old.subtotal or
    new.vat_total is distinct from old.vat_total or new.total is distinct from old.total or
    new.created_by is distinct from old.created_by or new.created_at is distinct from old.created_at) then
    raise exception 'Modifica ordine non consentita';
  end if;
  return new;
end $$;
revoke all on function public.guard_order_client_update() from public, anon, authenticated;
drop trigger if exists trg_guard_order_client_update on public.orders;
create trigger trg_guard_order_client_update before update on public.orders
for each row execute function public.guard_order_client_update();

-- Scadenza punti + refresh Club ogni giorno, senza dipendere dall'apertura app.
create extension if not exists pg_cron;
create or replace function public.run_daily_fidelity_club_maintenance()
returns jsonb language plpgsql security definer set search_path = public as $$
declare expired int := 0;
begin
  expired := public.expire_fidelity_points_internal(null);
  perform public.menja_club_refresh_status(null);
  return jsonb_build_object('expired_points', expired, 'ran_at', now());
end $$;
revoke all on function public.run_daily_fidelity_club_maintenance() from public, anon, authenticated;

do $$
declare existing_job_id bigint;
begin
  select jobid into existing_job_id from cron.job
   where jobname='menja-fidelity-club-daily' limit 1;
  if existing_job_id is not null then perform cron.unschedule(existing_job_id); end if;
  perform cron.schedule('menja-fidelity-club-daily','15 2 * * *',
    'select public.run_daily_fidelity_club_maintenance();');
exception when others then
  raise notice 'pg_cron Fidelity/Club non configurato automaticamente (%).', sqlerrm;
end $$;

-- current_date coerente con Alghero (ordini, lotti, buoni intorno a mezzanotte).
do $$
begin
  execute 'alter database postgres set timezone to ''Europe/Rome''';
exception when others then
  raise notice 'Timezone database non impostata automaticamente (%). Impostare Europe/Rome in Supabase.', sqlerrm;
end $$;


-- Correzioni critiche emerse dall'audit SQL/RLS (stessa migrazione):
-- 1) profilo approvato senza scheda non può ordinare per altri (NULL <> id);
-- 2) ricalcolo totali ordine cliente non bloccato dai guard;
-- 3) allocazioni limitate alla quantità del singolo prodotto;
-- 4) scheda cliente non modificabile da account non approvato e data di
--    nascita già registrata non spostabile dal cliente (buono compleanno).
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
    insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
    values('admin',customer_row.id,'Nuovo ordine',
      customer_row.name || ': ' || p_quantity || ' basi','orders');
  end if;
  select * into order_row from public.orders where id=order_row.id;
  return order_row;
end $$;
revoke all on function public.create_order_atomic(uuid,uuid,int,date,text,text,text,text) from public, anon;
grant execute on function public.create_order_atomic(uuid,uuid,int,date,text,text,text,text) to authenticated;

-- Guard ordine cliente con whitelist esplicita:
-- consentiti solo (a) ricalcolo interno subtotal/vat_total/total a stato
-- invariato e (b) annullamento nuovo->annullato senza altri cambi.
-- La RLS orders_own_cancel impedisce comunque UPDATE diretti dei totali.
create or replace function public.validate_order_business_rules()
returns trigger language plpgsql security definer set search_path=public as $$
declare ctype text; cactive boolean; totals_only boolean; cancel_only boolean;
begin
  select type, active into ctype, cactive from public.customers where id=new.customer_id;
  if ctype is null then raise exception 'Cliente inesistente'; end if;
  if not public.is_admin() then
    if not coalesce(cactive,true) then raise exception 'Account cliente disattivato'; end if;
    if ctype='privato' and new.fulfillment<>'ritiro' then raise exception 'I privati possono solo ritirare'; end if;
    if tg_op='INSERT' and new.status<>'nuovo' then raise exception 'Un nuovo ordine cliente deve partire come nuovo'; end if;
    if tg_op='UPDATE' then
      totals_only := new.status is not distinct from old.status
        and new.id is not distinct from old.id
        and new.customer_id is not distinct from old.customer_id
        and new.fulfillment is not distinct from old.fulfillment
        and new.requested_date is not distinct from old.requested_date
        and new.time_slot is not distinct from old.time_slot
        and new.address is not distinct from old.address
        and new.notes is not distinct from old.notes
        and new.created_by is not distinct from old.created_by
        and new.created_at is not distinct from old.created_at;
      cancel_only := old.status='nuovo' and new.status='annullato'
        and new.id is not distinct from old.id
        and new.customer_id is not distinct from old.customer_id
        and new.fulfillment is not distinct from old.fulfillment
        and new.requested_date is not distinct from old.requested_date
        and new.time_slot is not distinct from old.time_slot
        and new.address is not distinct from old.address
        and new.notes is not distinct from old.notes
        and new.subtotal is not distinct from old.subtotal
        and new.vat_total is not distinct from old.vat_total
        and new.total is not distinct from old.total
        and new.created_by is not distinct from old.created_by
        and new.created_at is not distinct from old.created_at;
      if not (totals_only or cancel_only) then
        raise exception 'Puoi annullare solo un ordine ancora nuovo, senza modificare altri dati';
      end if;
    end if;
  end if;
  new.updated_at=now();
  return new;
end $$;
revoke all on function public.validate_order_business_rules() from public, anon, authenticated;
drop trigger if exists trg_validate_order_rules on public.orders;
create trigger trg_validate_order_rules before insert or update on public.orders
for each row execute function public.validate_order_business_rules();

-- Stessa whitelist per il guard aggiuntivo: il ricalcolo totali passa,
-- l'annullamento con cambio totale/data/cliente resta bloccato.
create or replace function public.guard_order_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
declare totals_only boolean; cancel_only boolean;
begin
  if not public.is_admin() and tg_op='UPDATE' then
    totals_only := new.status is not distinct from old.status
      and new.id is not distinct from old.id
      and new.customer_id is not distinct from old.customer_id
      and new.fulfillment is not distinct from old.fulfillment
      and new.requested_date is not distinct from old.requested_date
      and new.time_slot is not distinct from old.time_slot
      and new.address is not distinct from old.address
      and new.notes is not distinct from old.notes
      and new.created_by is not distinct from old.created_by
      and new.created_at is not distinct from old.created_at;
    cancel_only := old.status='nuovo' and new.status='annullato'
      and new.id is not distinct from old.id
      and new.customer_id is not distinct from old.customer_id
      and new.fulfillment is not distinct from old.fulfillment
      and new.requested_date is not distinct from old.requested_date
      and new.time_slot is not distinct from old.time_slot
      and new.address is not distinct from old.address
      and new.notes is not distinct from old.notes
      and new.subtotal is not distinct from old.subtotal
      and new.vat_total is not distinct from old.vat_total
      and new.total is not distinct from old.total
      and new.created_by is not distinct from old.created_by
      and new.created_at is not distinct from old.created_at;
    if not (totals_only or cancel_only) then
      raise exception 'Modifica ordine non consentita';
    end if;
  end if;
  return new;
end $$;
revoke all on function public.guard_order_client_update() from public, anon, authenticated;
drop trigger if exists trg_guard_order_client_update on public.orders;
create trigger trg_guard_order_client_update before update on public.orders
for each row execute function public.guard_order_client_update();

-- Allocazione: tetto per singolo prodotto, non sul totale ordine.
create or replace function public.allocate_lot(p_order_id uuid,p_lot_id uuid,p_quantity int)
returns public.lot_allocations language plpgsql security definer set search_path=public as $$
declare lot public.lots; prod_name text; result public.lot_allocations;
  ord_status text; ordered_qty int; allocated_qty int;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_quantity is null or p_quantity<=0 then raise exception 'Quantità non valida'; end if;
  select status into ord_status from public.orders where id=p_order_id for update;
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
  select coalesce(sum(a.quantity),0) into allocated_qty
    from public.lot_allocations a
    left join public.lots l on l.id=a.lot_id
   where a.order_id=p_order_id
     and coalesce(a.product_id_snapshot,l.product_id)=lot.product_id;
  if allocated_qty+p_quantity>ordered_qty then
    raise exception 'Allocazione oltre la quantità ordinata di questo prodotto';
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

-- Scheda cliente: un account non admin può aggiornare solo email/telefono
-- della propria scheda approvata; data di nascita già presente non si sposta
-- dal lato cliente (correzione solo admin, per buono compleanno/Club).
create or replace function public.guard_customer_client_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    if not exists (
      select 1 from public.profiles p
      where p.id=auth.uid() and p.role='cliente' and p.approved
        and p.customer_id=old.id
    ) then
      raise exception 'Scheda cliente modificabile solo dopo approvazione e collegamento';
    end if;
    if old.birth_date is not null and new.birth_date is distinct from old.birth_date then
      raise exception 'Data di nascita già registrata: per correggerla contatta Menja i Mut';
    end if;
    if new.id is distinct from old.id or new.name is distinct from old.name
       or new.type is distinct from old.type or new.active is distinct from old.active
       or new.vat_number is distinct from old.vat_number
       or new.fiscal_code is distinct from old.fiscal_code
       or new.sdi_code is distinct from old.sdi_code
       or new.pec is distinct from old.pec
       or new.notes is distinct from old.notes
       or new.payment_terms is distinct from old.payment_terms
       or new.created_at is distinct from old.created_at then
      raise exception 'Modifica scheda cliente non consentita';
    end if;
  end if;
  return new;
end $$;
revoke all on function public.guard_customer_client_update() from public, anon, authenticated;
drop trigger if exists trg_guard_customer_client_update on public.customers;
create trigger trg_guard_customer_client_update before update on public.customers
for each row execute function public.guard_customer_client_update();

commit;
