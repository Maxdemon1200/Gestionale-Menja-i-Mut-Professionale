-- Collegamento registrazione -> cliente già in archivio.
-- Automatico solo con nome+cognome (o nome azienda) E telefono coincidenti.
-- Idempotente: rieseguibile senza duplicare clienti/account.
create extension if not exists unaccent;

create or replace function public.normalize_customer_name(value text)
returns text language sql stable as $$
  select nullif(trim(regexp_replace(
    regexp_replace(lower(public.unaccent(coalesce(value,''))), '[^a-z0-9]+', ' ', 'g'),
    '\m(srl|spa|snc|sas|scarl|ditta|impresa)\M', ' ', 'g'
  )), '')
$$;

create or replace function public.normalize_customer_phone(value text)
returns text language plpgsql immutable as $$
declare digits text := regexp_replace(coalesce(value,''), '[^0-9]', '', 'g');
begin
  if digits like '0039%' then digits := substr(digits,5);
  elsif digits like '39%' and length(digits) > 10 then digits := substr(digits,3);
  end if;
  return nullif(digits,'');
end $$;

-- Un cliente può avere un solo account cliente approvato (se i dati attuali lo consentono).
do $$
begin
  if not exists (
    select 1 from public.profiles
    where approved and role='cliente' and customer_id is not null
    group by customer_id having count(*) > 1
  ) then
    create unique index if not exists profiles_one_approved_customer_idx
      on public.profiles(customer_id)
      where approved and role='cliente' and customer_id is not null;
  end if;
end $$;

drop function if exists public.approve_profile_with_price(uuid,uuid,numeric,numeric,text);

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
    insert into public.customers(name,type,email,phone,delivery_address,address,vat_number,active)
    values(coalesce(nullif(profile_row.full_name,''),profile_row.email),v_customer_type,profile_row.email,
      coalesce(profile_row.phone,''),coalesce(profile_row.delivery_address,''),
      coalesce(profile_row.delivery_address,''),coalesce(profile_row.vat_number,''),true)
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

  if not already_approved then
    insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
    values('cliente',customer_row.id,'Account approvato','Ora puoi ordinare e chattare con Menja i Mut.','dashboard');
  end if;
  return profile_row;
end $$;

revoke all on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) from public;
revoke all on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) from anon;
grant execute on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) to authenticated;
revoke all on function public.normalize_customer_name(text) from public;
revoke all on function public.normalize_customer_phone(text) from public;

-- Nuove registrazioni: email e telefono obbligatori per tutti (privati e aziende).
-- Gli account già esistenti senza telefono non vengono bloccati.
create or replace function public.is_valid_customer_phone(value text)
returns boolean language plpgsql immutable as $$
declare
  raw text := trim(coalesce(value,''));
  digits text := regexp_replace(raw, '[^0-9]', '', 'g');
begin
  if raw='' or raw !~ '^\+?[0-9][0-9 .()/-]*$' then return false; end if;
  if raw like '+%' then return length(digits) between 8 and 15 and digits !~ '^0'; end if;
  if digits like '0039%' then return length(substr(digits,5)) between 9 and 11; end if;
  return digits ~ '^[03]' and length(digits) between 9 and 11;
end $$;

create or replace function public.require_registration_contacts()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if new.role='cliente' then
    if nullif(trim(coalesce(new.email,'')),'') is null
       or trim(new.email) !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
      raise exception 'Email obbligatoria e valida per la registrazione';
    end if;
    if not public.is_valid_customer_phone(new.phone) then
      raise exception 'Numero di telefono obbligatorio e valido per la registrazione';
    end if;
    new.email := lower(trim(new.email));
    new.phone := trim(new.phone);
  end if;
  return new;
end $$;

drop trigger if exists profiles_require_registration_contacts on public.profiles;
create trigger profiles_require_registration_contacts
before insert on public.profiles
for each row execute function public.require_registration_contacts();

revoke all on function public.is_valid_customer_phone(text) from public;
revoke all on function public.require_registration_contacts() from public;


-- Data di nascita obbligatoria in registrazione solo per privati (Fidelity/Menja Club).
alter table public.profiles add column if not exists birth_date date;
alter table public.customers add column if not exists birth_date date;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles(id,email,full_name,phone,delivery_address,vat_number,birth_date,role,customer_type,approved)
  values(new.id,new.email,coalesce(new.raw_user_meta_data->>'full_name',''),
    nullif(new.raw_user_meta_data->>'phone',''),nullif(new.raw_user_meta_data->>'delivery_address',''),
    nullif(new.raw_user_meta_data->>'vat_number',''),
    case when new.raw_user_meta_data->>'customer_type'='privato'
      then nullif(new.raw_user_meta_data->>'birth_date','')::date else null end,
    'cliente',nullif(new.raw_user_meta_data->>'customer_type',''),false)
  on conflict(id) do update set email=excluded.email,
    full_name=coalesce(nullif(public.profiles.full_name,''),excluded.full_name),
    phone=coalesce(public.profiles.phone,excluded.phone),
    delivery_address=coalesce(public.profiles.delivery_address,excluded.delivery_address),
    vat_number=coalesce(public.profiles.vat_number,excluded.vat_number),
    birth_date=coalesce(public.profiles.birth_date,excluded.birth_date);
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

create or replace function public.require_registration_contacts()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if new.role='cliente' then
    if nullif(trim(coalesce(new.email,'')),'') is null
       or trim(new.email) !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
      raise exception 'Email obbligatoria e valida per la registrazione';
    end if;
    if not public.is_valid_customer_phone(new.phone) then
      raise exception 'Numero di telefono obbligatorio e valido per la registrazione';
    end if;
    if new.customer_type='privato' then
      if new.birth_date is null or new.birth_date > current_date - interval '14 years'
         or new.birth_date < current_date - interval '110 years' then
        raise exception 'Data di nascita obbligatoria e valida per i clienti privati';
      end if;
    else
      new.birth_date := null;
    end if;
    new.email := lower(trim(new.email));
    new.phone := trim(new.phone);
  end if;
  return new;
end $$;
drop trigger if exists profiles_require_registration_contacts on public.profiles;
create trigger profiles_require_registration_contacts
before insert on public.profiles
for each row execute function public.require_registration_contacts();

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

revoke all on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) from public;
revoke all on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) from anon;
grant execute on function public.approve_profile_with_price(uuid,uuid,numeric,numeric,text,text,uuid) to authenticated;
