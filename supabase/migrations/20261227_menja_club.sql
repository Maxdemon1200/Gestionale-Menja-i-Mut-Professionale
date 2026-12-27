-- Gestionale Menja i Mut — Menja Club esclusivamente per clienti privati
-- Idempotente: può essere rieseguita. Non cancella dati esistenti.
-- Eseguire in Supabase Dashboard > SQL Editor dopo le migrazioni Fidelity/audit/push.
-- Regola fondamentale: aziende mai ammesse (UI, RLS, RPC e trigger database).
begin;

alter table public.customers add column if not exists birth_date date;
do $$ begin
  if not exists(select 1 from pg_constraint where conname='customers_birth_date_valid') then
    alter table public.customers add constraint customers_birth_date_valid
      check (birth_date is null or (birth_date >= date '1900-01-01' and birth_date <= current_date));
  end if;
end $$;

alter table public.fidelity_settings
  add column if not exists menja_club_enabled boolean not null default true,
  add column if not exists menja_club_price numeric(10,2) not null default 5.00,
  add column if not exists menja_club_double_points_days int not null default 30,
  add column if not exists menja_club_points_multiplier numeric(6,2) not null default 2.00,
  add column if not exists menja_club_membership_days int not null default 365,
  add column if not exists menja_club_welcome_voucher_days int not null default 90,
  add column if not exists menja_club_birthday_voucher_days int not null default 30;

update public.fidelity_settings set
  menja_club_enabled = coalesce(menja_club_enabled,true),
  menja_club_price = coalesce(menja_club_price,5.00),
  menja_club_double_points_days = coalesce(menja_club_double_points_days,30),
  menja_club_points_multiplier = coalesce(menja_club_points_multiplier,2.00),
  menja_club_membership_days = coalesce(menja_club_membership_days,365),
  menja_club_welcome_voucher_days = coalesce(menja_club_welcome_voucher_days,90),
  menja_club_birthday_voucher_days = coalesce(menja_club_birthday_voucher_days,30)
where id = 1;

do $$ begin
  if not exists(select 1 from pg_constraint where conname='fidelity_settings_menja_club_valid') then
    alter table public.fidelity_settings add constraint fidelity_settings_menja_club_valid check (
      menja_club_price >= 0
      and menja_club_double_points_days > 0
      and menja_club_points_multiplier >= 1
      and menja_club_membership_days > 0
      and menja_club_welcome_voucher_days > 0
      and menja_club_birthday_voucher_days > 0
    );
  end if;
end $$;

create table if not exists public.menja_club_memberships (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id) on delete cascade,
  status text not null default 'requested'
    check (status in ('requested','active','expired','rejected','cancelled')),
  requested_at timestamptz not null default now(),
  activated_at timestamptz,
  expires_at timestamptz,
  double_points_until timestamptz,
  price_snapshot numeric(10,2) not null default 5.00 check (price_snapshot >= 0),
  price_paid numeric(10,2) check (price_paid is null or price_paid >= 0),
  payment_method text,
  invoice_id uuid references public.invoices(id) on delete set null,
  payment_id uuid references public.payments(id) on delete set null,
  double_points_days_snapshot int not null default 30 check (double_points_days_snapshot > 0),
  points_multiplier_snapshot numeric(6,2) not null default 2.00 check (points_multiplier_snapshot >= 1),
  membership_days_snapshot int not null default 365 check (membership_days_snapshot > 0),
  welcome_voucher_days_snapshot int not null default 90 check (welcome_voucher_days_snapshot > 0),
  birthday_voucher_days_snapshot int not null default 30 check (birthday_voucher_days_snapshot > 0),
  preview_access boolean not null default false,
  request_note text,
  admin_note text,
  activated_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.menja_club_vouchers (
  id uuid primary key default gen_random_uuid(),
  membership_id uuid not null references public.menja_club_memberships(id) on delete cascade,
  customer_id uuid not null references public.customers(id) on delete cascade,
  type text not null check (type in ('welcome','birthday')),
  title text not null default '1 base pizza precotta gratis',
  code text unique not null,
  status text not null default 'available'
    check (status in ('scheduled','available','used','expired','cancelled')),
  valid_from date not null default current_date,
  expires_at date not null,
  used_at timestamptz,
  used_by uuid references public.profiles(id) on delete set null,
  use_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(membership_id,type),
  check (expires_at >= valid_from)
);

create index if not exists idx_menja_club_memberships_customer_created
  on public.menja_club_memberships(customer_id,created_at desc);
create index if not exists idx_menja_club_memberships_status_requested
  on public.menja_club_memberships(status,requested_at desc);
create unique index if not exists uq_menja_club_one_open_per_customer
  on public.menja_club_memberships(customer_id)
  where status in ('requested','active');
create index if not exists idx_menja_club_vouchers_customer_status
  on public.menja_club_vouchers(customer_id,status,expires_at);
create index if not exists idx_menja_club_vouchers_membership
  on public.menja_club_vouchers(membership_id,type);

-- Collegamento opzionale chat -> richiesta Club, per notifica/push dedicata senza duplicati.
alter table public.chat_messages
  add column if not exists menja_club_membership_id uuid
  references public.menja_club_memberships(id) on delete set null;
alter table public.notifications
  add column if not exists source_message_id uuid
  references public.chat_messages(id) on delete cascade;
create unique index if not exists idx_notifications_source_message
  on public.notifications(source_message_id) where source_message_id is not null;

create or replace function public.guard_menja_club_private_only()
returns trigger
language plpgsql security definer set search_path = public as $$
declare ctype text; cactive boolean;
begin
  select type, active into ctype, cactive
  from public.customers where id = new.customer_id;
  if ctype is distinct from 'privato' then
    -- Consente solo la chiusura storica se un cliente viene riclassificato azienda.
    if tg_table_name = 'menja_club_memberships' and new.status in ('cancelled','expired') then
      new.preview_access := false;
      new.updated_at := now();
      return new;
    end if;
    if tg_table_name = 'menja_club_vouchers' and new.status in ('cancelled','expired') then
      new.updated_at := now();
      return new;
    end if;
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  if tg_op = 'INSERT' and coalesce(cactive,true) = false then
    raise exception 'Menja Club non disponibile per cliente privato disattivato';
  end if;
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists trg_guard_menja_club_membership_private on public.menja_club_memberships;
create trigger trg_guard_menja_club_membership_private
before insert or update on public.menja_club_memberships
for each row execute function public.guard_menja_club_private_only();

drop trigger if exists trg_guard_menja_club_voucher_private on public.menja_club_vouchers;
create trigger trg_guard_menja_club_voucher_private
before insert or update on public.menja_club_vouchers
for each row execute function public.guard_menja_club_private_only();

-- Se un privato diventa azienda, Club e buoni aperti vengono chiusi automaticamente.
create or replace function public.close_menja_club_if_customer_becomes_business()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.type = 'azienda' and old.type is distinct from new.type then
    update public.menja_club_vouchers
       set status = 'cancelled', updated_at = now()
     where customer_id = new.id and status in ('scheduled','available');
    update public.menja_club_memberships
       set status = 'cancelled', preview_access = false, updated_at = now(),
           admin_note = coalesce(admin_note || ' · ','') || 'Chiuso: cliente riclassificato azienda'
     where customer_id = new.id and status in ('requested','active');
    update public.customers set birth_date = null where id = new.id;
  end if;
  return new;
end $$;

drop trigger if exists trg_close_menja_club_business on public.customers;
create trigger trg_close_menja_club_business
after update of type on public.customers
for each row execute function public.close_menja_club_if_customer_becomes_business();

create or replace function public.menja_club_birthday_in_year(p_birth_date date, p_year int)
returns date
language plpgsql immutable set search_path = public as $$
declare result date;
begin
  if p_birth_date is null then return null; end if;
  begin
    result := make_date(p_year, extract(month from p_birth_date)::int, extract(day from p_birth_date)::int);
  exception when datetime_field_overflow then
    -- 29 febbraio: negli anni non bisestili il buono parte il 28 febbraio.
    result := make_date(p_year,2,28);
  end;
  return result;
end $$;

create or replace function public.menja_club_refresh_status(p_customer_id uuid default null)
returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.menja_club_memberships
     set status = 'expired', preview_access = false, updated_at = now()
   where status = 'active'
     and expires_at is not null and expires_at <= now()
     and (p_customer_id is null or customer_id = p_customer_id);

  update public.menja_club_vouchers v
     set status = 'expired', updated_at = now()
   where v.status in ('scheduled','available')
     and (v.expires_at < current_date
          or exists(select 1 from public.menja_club_memberships m
                    where m.id = v.membership_id and m.status <> 'active'))
     and (p_customer_id is null or v.customer_id = p_customer_id);

  update public.menja_club_vouchers v
     set status = 'available', updated_at = now()
   where v.status = 'scheduled'
     and v.valid_from <= current_date and v.expires_at >= current_date
     and exists(select 1 from public.menja_club_memberships m
                where m.id = v.membership_id and m.status = 'active')
     and (p_customer_id is null or v.customer_id = p_customer_id);
end $$;

create or replace function public.menja_club_new_voucher_code()
returns text
language sql volatile set search_path = public as $$
  select 'MC-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))
$$;

create or replace function public.menja_club_ensure_birthday_voucher(p_membership_id uuid)
returns public.menja_club_vouchers
language plpgsql security definer set search_path = public as $$
declare
  membership public.menja_club_memberships;
  customer public.customers;
  voucher public.menja_club_vouchers;
  activation_date date;
  candidate date;
  valid_from date;
  valid_until date;
begin
  select * into membership from public.menja_club_memberships where id = p_membership_id for update;
  if membership.id is null or membership.status <> 'active' then return null; end if;
  select * into customer from public.customers where id = membership.customer_id;
  if customer.type is distinct from 'privato' then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  if customer.birth_date is null then return null; end if;

  select * into voucher from public.menja_club_vouchers
   where membership_id = membership.id and type = 'birthday';
  if voucher.id is not null then return voucher; end if;

  activation_date := coalesce(membership.activated_at::date,current_date);
  candidate := public.menja_club_birthday_in_year(customer.birth_date,extract(year from activation_date)::int);
  if candidate + membership.birthday_voucher_days_snapshot < activation_date then
    candidate := public.menja_club_birthday_in_year(customer.birth_date,extract(year from activation_date)::int + 1);
  end if;
  valid_from := greatest(candidate,activation_date);
  valid_until := candidate + membership.birthday_voucher_days_snapshot;
  if membership.expires_at is not null then
    valid_until := least(valid_until,membership.expires_at::date);
  end if;
  if valid_until < valid_from then return null; end if;

  insert into public.menja_club_vouchers(
    membership_id,customer_id,type,title,code,status,valid_from,expires_at
  ) values (
    membership.id,membership.customer_id,'birthday','Buono compleanno · 1 base gratis',
    public.menja_club_new_voucher_code(),
    case when valid_from <= current_date then 'available' else 'scheduled' end,
    valid_from,valid_until
  )
  on conflict(membership_id,type) do nothing
  returning * into voucher;

  if voucher.id is null then
    select * into voucher from public.menja_club_vouchers
     where membership_id = membership.id and type = 'birthday';
  end if;
  return voucher;
end $$;

create or replace function public.request_menja_club(
  p_birth_date date default null,
  p_note text default null
)
returns public.menja_club_memberships
language plpgsql security definer set search_path = public as $$
declare
  settings public.fidelity_settings;
  customer public.customers;
  membership public.menja_club_memberships;
  chat_body text;
begin
  if not public.is_private_customer() then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  select * into customer from public.customers
   where id = public.my_customer_id() and type = 'privato' and active = true
   for update;
  if customer.id is null then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  if p_birth_date is not null and (p_birth_date < date '1900-01-01' or p_birth_date > current_date) then
    raise exception 'Data di nascita non valida';
  end if;
  select * into settings from public.fidelity_settings where id = 1;
  if settings.id is null or not settings.enabled or not settings.menja_club_enabled then
    raise exception 'Menja Club temporaneamente non disponibile';
  end if;

  perform public.menja_club_refresh_status(customer.id);
  if p_birth_date is not null then
    update public.customers set birth_date = p_birth_date where id = customer.id returning * into customer;
  end if;

  select * into membership from public.menja_club_memberships
   where customer_id = customer.id and status in ('requested','active')
   order by created_at desc limit 1 for update;
  if membership.id is not null then
    if membership.status = 'active' then
      perform public.menja_club_ensure_birthday_voucher(membership.id);
    end if;
    return membership;
  end if;

  insert into public.menja_club_memberships(
    customer_id,status,price_snapshot,double_points_days_snapshot,
    points_multiplier_snapshot,membership_days_snapshot,
    welcome_voucher_days_snapshot,birthday_voucher_days_snapshot,request_note
  ) values (
    customer.id,'requested',settings.menja_club_price,
    settings.menja_club_double_points_days,settings.menja_club_points_multiplier,
    settings.menja_club_membership_days,settings.menja_club_welcome_voucher_days,
    settings.menja_club_birthday_voucher_days,
    nullif(trim(coalesce(p_note,'')),'')
  ) returning * into membership;

  chat_body := 'Ciao! Vorrei attivare il Menja Club a ' ||
    replace(to_char(membership.price_snapshot,'FM999999990.00'),'.',',') ||
    ' €. Pagherò al ritiro. Grazie!';
  if nullif(trim(coalesce(p_note,'')),'') is not null then
    chat_body := chat_body || ' Nota: ' || trim(p_note);
  end if;

  insert into public.chat_messages(
    customer_id,sender_profile_id,sender_role,body,menja_club_membership_id
  ) values (customer.id,auth.uid(),'cliente',chat_body,membership.id);

  return membership;
end $$;

create or replace function public.set_menja_club_birth_date(
  p_customer_id uuid,
  p_birth_date date
)
returns public.customers
language plpgsql security definer set search_path = public as $$
declare customer public.customers; membership public.menja_club_memberships;
begin
  if p_birth_date is null or p_birth_date < date '1900-01-01' or p_birth_date > current_date then
    raise exception 'Data di nascita non valida';
  end if;
  if not public.is_admin() then
    if p_customer_id <> public.my_customer_id() or not public.is_private_customer() then
      raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
    end if;
  end if;
  select * into customer from public.customers where id = p_customer_id for update;
  if customer.id is null or customer.type is distinct from 'privato' then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  update public.customers set birth_date = p_birth_date
   where id = customer.id returning * into customer;
  perform public.menja_club_refresh_status(customer.id);
  select * into membership from public.menja_club_memberships
   where customer_id = customer.id and status = 'active'
   order by activated_at desc limit 1;
  if membership.id is not null then
    -- Se la data viene corretta, ricalcola il buono compleanno non ancora usato.
    delete from public.menja_club_vouchers
     where membership_id = membership.id and type = 'birthday'
       and status in ('scheduled','available','expired');
    perform public.menja_club_ensure_birthday_voucher(membership.id);
  end if;
  return customer;
end $$;

create or replace function public.menja_club_activate_internal(
  p_membership_id uuid,
  p_amount numeric default null,
  p_payment_method text default 'Contanti al ritiro',
  p_paid_at date default current_date,
  p_birth_date date default null,
  p_note text default null
)
returns public.menja_club_memberships
language plpgsql security definer set search_path = public as $$
declare
  membership public.menja_club_memberships;
  customer public.customers;
  invoice_row public.invoices;
  payment_row public.payments;
  amount numeric(10,2);
  welcome_until date;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into membership from public.menja_club_memberships
   where id = p_membership_id for update;
  if membership.id is null then raise exception 'Richiesta Menja Club inesistente'; end if;
  select * into customer from public.customers where id = membership.customer_id for update;
  if customer.id is null or customer.type is distinct from 'privato' or coalesce(customer.active,true) = false then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;

  perform public.menja_club_refresh_status(customer.id);
  select * into membership from public.menja_club_memberships where id = membership.id for update;
  if membership.status = 'active' then
    perform public.menja_club_ensure_birthday_voucher(membership.id);
    return membership;
  end if;
  if membership.status <> 'requested' then
    raise exception 'Questa richiesta Menja Club non è attivabile';
  end if;
  if p_birth_date is not null then
    if p_birth_date < date '1900-01-01' or p_birth_date > current_date then
      raise exception 'Data di nascita non valida';
    end if;
    update public.customers set birth_date = p_birth_date
     where id = customer.id returning * into customer;
  end if;

  amount := coalesce(p_amount,membership.price_snapshot);
  if amount < 0 then raise exception 'Importo Menja Club non valido'; end if;
  if amount > 0 then
    insert into public.invoices(
      customer_id,number,issue_date,due_date,amount,paid_amount,status,notes
    ) values (
      customer.id,'',coalesce(p_paid_at,current_date),coalesce(p_paid_at,current_date),
      amount,amount,'pagata','Menja Club · attivazione privata'
    ) returning * into invoice_row;
    insert into public.payments(invoice_id,customer_id,amount,method,paid_at,notes)
    values (
      invoice_row.id,customer.id,amount,
      coalesce(nullif(trim(coalesce(p_payment_method,'')),''),'Contanti al ritiro'),
      coalesce(p_paid_at,current_date),'Incasso Menja Club al ritiro'
    ) returning * into payment_row;
  end if;

  update public.menja_club_memberships set
    status = 'active',
    activated_at = now(),
    expires_at = now() + make_interval(days => membership_days_snapshot),
    double_points_until = now() + make_interval(days => double_points_days_snapshot),
    price_paid = amount,
    payment_method = coalesce(nullif(trim(coalesce(p_payment_method,'')),''),'Contanti al ritiro'),
    invoice_id = invoice_row.id,
    payment_id = payment_row.id,
    preview_access = true,
    admin_note = coalesce(nullif(trim(coalesce(p_note,'')),''),admin_note),
    activated_by = auth.uid(),
    updated_at = now()
  where id = membership.id
  returning * into membership;

  perform public.fidelity_ensure_account(customer.id);
  welcome_until := least(
    current_date + membership.welcome_voucher_days_snapshot,
    membership.expires_at::date
  );
  insert into public.menja_club_vouchers(
    membership_id,customer_id,type,title,code,status,valid_from,expires_at
  ) values (
    membership.id,customer.id,'welcome','Buono benvenuto · 1 base gratis',
    public.menja_club_new_voucher_code(),'available',current_date,welcome_until
  ) on conflict(membership_id,type) do nothing;

  perform public.menja_club_ensure_birthday_voucher(membership.id);

  insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
  values (
    'cliente',customer.id,'Menja Club attivo',
    'Benvenuto nel Menja Club: hai 1 base gratis, punti doppi per ' ||
      membership.double_points_days_snapshot ||
      ' giorni e accesso anticipato a offerte e assaggi.',
    'fidelity'
  );
  return membership;
end $$;

create or replace function public.admin_activate_menja_club(
  p_membership_id uuid,
  p_amount numeric default null,
  p_payment_method text default 'Contanti al ritiro',
  p_paid_at date default current_date,
  p_birth_date date default null,
  p_note text default null
)
returns public.menja_club_memberships
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  return public.menja_club_activate_internal(
    p_membership_id,p_amount,p_payment_method,p_paid_at,p_birth_date,p_note
  );
end $$;

create or replace function public.admin_activate_menja_club_for_customer(
  p_customer_id uuid,
  p_amount numeric default null,
  p_payment_method text default 'Contanti al ritiro',
  p_paid_at date default current_date,
  p_birth_date date default null,
  p_note text default null
)
returns public.menja_club_memberships
language plpgsql security definer set search_path = public as $$
declare
  settings public.fidelity_settings;
  customer public.customers;
  membership public.menja_club_memberships;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into customer from public.customers where id = p_customer_id for update;
  if customer.id is null or customer.type is distinct from 'privato' or coalesce(customer.active,true) = false then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  select * into settings from public.fidelity_settings where id = 1;
  if settings.id is null or not settings.enabled or not settings.menja_club_enabled then
    raise exception 'Menja Club temporaneamente non disponibile';
  end if;
  perform public.menja_club_refresh_status(customer.id);
  select * into membership from public.menja_club_memberships
   where customer_id = customer.id and status in ('requested','active')
   order by created_at desc limit 1 for update;
  if membership.id is null then
    insert into public.menja_club_memberships(
      customer_id,status,price_snapshot,double_points_days_snapshot,
      points_multiplier_snapshot,membership_days_snapshot,
      welcome_voucher_days_snapshot,birthday_voucher_days_snapshot,request_note
    ) values (
      customer.id,'requested',settings.menja_club_price,
      settings.menja_club_double_points_days,settings.menja_club_points_multiplier,
      settings.menja_club_membership_days,settings.menja_club_welcome_voucher_days,
      settings.menja_club_birthday_voucher_days,'Attivazione inserita dall’amministratore'
    ) returning * into membership;
  end if;
  return public.menja_club_activate_internal(
    membership.id,p_amount,p_payment_method,p_paid_at,p_birth_date,p_note
  );
end $$;

create or replace function public.admin_reject_menja_club(
  p_membership_id uuid,
  p_note text default null
)
returns public.menja_club_memberships
language plpgsql security definer set search_path = public as $$
declare membership public.menja_club_memberships;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into membership from public.menja_club_memberships
   where id = p_membership_id for update;
  if membership.id is null then raise exception 'Richiesta Menja Club inesistente'; end if;
  if membership.status = 'requested' then
    update public.menja_club_memberships set
      status = 'rejected', preview_access = false,
      admin_note = coalesce(nullif(trim(coalesce(p_note,'')),''),admin_note),
      updated_at = now()
    where id = membership.id returning * into membership;
    insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
    values ('cliente',membership.customer_id,'Richiesta Menja Club',
      'La tua richiesta Menja Club non è stata attivata. Scrivici in chat per informazioni.','chat');
  end if;
  return membership;
end $$;

create or replace function public.cancel_own_menja_club_request(p_membership_id uuid)
returns public.menja_club_memberships
language plpgsql security definer set search_path = public as $$
declare membership public.menja_club_memberships;
begin
  if not public.is_private_customer() then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  select * into membership from public.menja_club_memberships
   where id = p_membership_id and customer_id = public.my_customer_id()
   for update;
  if membership.id is null then raise exception 'Richiesta Menja Club inesistente'; end if;
  if membership.status = 'requested' then
    update public.menja_club_memberships
       set status = 'cancelled', preview_access = false, updated_at = now()
     where id = membership.id returning * into membership;
  end if;
  return membership;
end $$;

create or replace function public.admin_use_menja_club_voucher(
  p_voucher_id uuid,
  p_note text default null
)
returns public.menja_club_vouchers
language plpgsql security definer set search_path = public as $$
declare
  voucher public.menja_club_vouchers;
  membership public.menja_club_memberships;
  customer public.customers;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  select * into voucher from public.menja_club_vouchers where id = p_voucher_id for update;
  if voucher.id is null then raise exception 'Buono Menja Club inesistente'; end if;
  perform public.menja_club_refresh_status(voucher.customer_id);
  select * into voucher from public.menja_club_vouchers where id = p_voucher_id for update;
  select * into membership from public.menja_club_memberships where id = voucher.membership_id;
  select * into customer from public.customers where id = voucher.customer_id;
  if customer.type is distinct from 'privato' then
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
  if voucher.status = 'used' then raise exception 'Buono Menja Club già utilizzato'; end if;
  if membership.status <> 'active' or voucher.status <> 'available'
     or current_date < voucher.valid_from or current_date > voucher.expires_at then
    raise exception 'Buono Menja Club non utilizzabile ora';
  end if;
  update public.menja_club_vouchers set
    status = 'used', used_at = now(), used_by = auth.uid(),
    use_note = nullif(trim(coalesce(p_note,'')),''),
    updated_at = now()
  where id = voucher.id and status = 'available'
  returning * into voucher;
  if voucher.id is null then raise exception 'Buono Menja Club già utilizzato'; end if;
  insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
  values ('cliente',voucher.customer_id,'Buono Menja Club utilizzato',
    'Hai utilizzato: ' || voucher.title || '.','fidelity');
  return voucher;
end $$;

create or replace function public.refresh_menja_club_status(p_customer_id uuid default null)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if public.is_admin() then
    perform public.menja_club_refresh_status(p_customer_id);
  elsif public.is_private_customer()
        and (p_customer_id is null or p_customer_id = public.my_customer_id()) then
    perform public.menja_club_refresh_status(public.my_customer_id());
  else
    raise exception 'Menja Club disponibile esclusivamente per clienti privati, mai per aziende';
  end if;
end $$;

-- Notifica chat dedicata per la richiesta Club: una sola notifica/push, link a Fidelity.
create or replace function public.notify_chat_message()
returns trigger language plpgsql security definer set search_path = public as $$
declare is_club_request boolean := new.menja_club_membership_id is not null and new.sender_role = 'cliente';
begin
  insert into public.notifications(
    recipient_role,recipient_customer_id,title,body,link_section,source_message_id
  ) values (
    case when new.sender_role='admin' then 'cliente' else 'admin' end,
    new.customer_id,
    case when is_club_request then 'Richiesta Menja Club'
         when new.sender_role='admin' then 'Nuovo messaggio'
         else 'Nuovo messaggio cliente' end,
    left(new.body,500),
    case when is_club_request then 'fidelity' else 'chat' end,
    new.id
  )
  on conflict(source_message_id) where source_message_id is not null do nothing;
  return new;
end $$;
drop trigger if exists trg_notify_chat_message on public.chat_messages;
create trigger trg_notify_chat_message after insert on public.chat_messages
for each row execute function public.notify_chat_message();

-- Punti doppi server-side al ritiro, con la stessa chiave di idempotenza esistente.
create or replace function public.award_fidelity_for_order(p_order_id uuid)
returns public.fidelity_transactions
language plpgsql security definer set search_path = public as $$
declare
  ord public.orders;
  ctype text;
  settings public.fidelity_settings;
  membership public.menja_club_memberships;
  bases int;
  base_earned numeric;
  multiplier numeric := 1;
  earned int;
  tx public.fidelity_transactions;
  reason_text text;
begin
  select * into ord from public.orders where id = p_order_id for update;
  if ord.id is null then return null; end if;
  select type into ctype from public.customers where id = ord.customer_id;
  if ctype is distinct from 'privato' or ord.status <> 'ritirato' then return null; end if;

  select * into settings from public.fidelity_settings where id = 1;
  if settings.id is null or not settings.enabled then return null; end if;

  select * into tx from public.fidelity_transactions
   where idempotency_key = 'order:' || ord.id::text || ':earn';
  if tx.id is not null then return tx; end if;

  perform public.expire_fidelity_points_internal(ord.customer_id);
  perform public.menja_club_refresh_status(ord.customer_id);
  select * into membership from public.menja_club_memberships
   where customer_id = ord.customer_id
     and status = 'active'
     and activated_at <= now()
     and expires_at > now()
     and double_points_until >= now()
   order by activated_at desc limit 1;
  if membership.id is not null then
    multiplier := membership.points_multiplier_snapshot;
  end if;

  select coalesce(sum(quantity),0) into bases from public.order_items where order_id = ord.id;
  base_earned := bases * settings.points_per_base + coalesce(ord.total,0) * settings.points_per_euro;
  earned := floor(base_earned * multiplier)::int;
  if earned <= 0 then return null; end if;
  reason_text := 'Punti ordine ritirato: ' || bases || ' basi' ||
    case when multiplier > 1 then ' · Menja Club punti x' ||
      trim(to_char(multiplier,'FM999999990.00')) else '' end;

  tx := public.fidelity_add_points(
    ord.customer_id,earned,'earn',reason_text,ord.id,
    'order:' || ord.id::text || ':earn',ord.created_by
  );

  if tx.id is not null then
    insert into public.notifications(recipient_role, recipient_customer_id, title, body, link_section)
    values ('cliente', ord.customer_id, 'Punti Fidelity accreditati',
            'Hai guadagnato ' || earned || ' punti con il tuo ordine ritirato' ||
            case when multiplier > 1 then ' (Menja Club: punti doppi).' else '.' end,
            'fidelity');
  end if;
  return tx;
end $$;

alter table public.menja_club_memberships enable row level security;
alter table public.menja_club_vouchers enable row level security;

drop policy if exists menja_club_memberships_admin_all on public.menja_club_memberships;
create policy menja_club_memberships_admin_all on public.menja_club_memberships
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists menja_club_memberships_private_own_read on public.menja_club_memberships;
create policy menja_club_memberships_private_own_read on public.menja_club_memberships
  for select using (customer_id = public.my_customer_id() and public.is_private_customer());

drop policy if exists menja_club_vouchers_admin_all on public.menja_club_vouchers;
create policy menja_club_vouchers_admin_all on public.menja_club_vouchers
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists menja_club_vouchers_private_own_read on public.menja_club_vouchers;
create policy menja_club_vouchers_private_own_read on public.menja_club_vouchers
  for select using (customer_id = public.my_customer_id() and public.is_private_customer());

-- Funzioni interne mai chiamabili direttamente da anon/authenticated.
revoke all on function public.guard_menja_club_private_only() from public, anon, authenticated;
revoke all on function public.close_menja_club_if_customer_becomes_business() from public, anon, authenticated;
revoke all on function public.menja_club_birthday_in_year(date,int) from public, anon, authenticated;
revoke all on function public.menja_club_refresh_status(uuid) from public, anon, authenticated;
revoke all on function public.menja_club_new_voucher_code() from public, anon, authenticated;
revoke all on function public.menja_club_ensure_birthday_voucher(uuid) from public, anon, authenticated;
revoke all on function public.menja_club_activate_internal(uuid,numeric,text,date,date,text) from public, anon, authenticated;
revoke all on function public.notify_chat_message() from public, anon, authenticated;
revoke all on function public.award_fidelity_for_order(uuid) from public, anon, authenticated;

-- RPC applicative: solo utenti autenticati, con controlli privati/admin interni.
revoke all on function public.request_menja_club(date,text) from public, anon;
revoke all on function public.set_menja_club_birth_date(uuid,date) from public, anon;
revoke all on function public.admin_activate_menja_club(uuid,numeric,text,date,date,text) from public, anon;
revoke all on function public.admin_activate_menja_club_for_customer(uuid,numeric,text,date,date,text) from public, anon;
revoke all on function public.admin_reject_menja_club(uuid,text) from public, anon;
revoke all on function public.cancel_own_menja_club_request(uuid) from public, anon;
revoke all on function public.admin_use_menja_club_voucher(uuid,text) from public, anon;
revoke all on function public.refresh_menja_club_status(uuid) from public, anon;

grant execute on function public.request_menja_club(date,text) to authenticated;
grant execute on function public.set_menja_club_birth_date(uuid,date) to authenticated;
grant execute on function public.admin_activate_menja_club(uuid,numeric,text,date,date,text) to authenticated;
grant execute on function public.admin_activate_menja_club_for_customer(uuid,numeric,text,date,date,text) to authenticated;
grant execute on function public.admin_reject_menja_club(uuid,text) to authenticated;
grant execute on function public.cancel_own_menja_club_request(uuid) to authenticated;
grant execute on function public.admin_use_menja_club_voucher(uuid,text) to authenticated;
grant execute on function public.refresh_menja_club_status(uuid) to authenticated;

do $$ begin
  begin alter publication supabase_realtime add table public.menja_club_memberships; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.menja_club_vouchers; exception when duplicate_object then null; end;
end $$;

commit;
