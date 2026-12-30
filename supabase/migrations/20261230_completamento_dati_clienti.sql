-- Gestionale Menja i Mut — completamento obbligatorio dati clienti già registrati.
-- Al prossimo accesso: email + telefono per tutti, data di nascita solo privati.
-- Le aziende non inseriscono la data di nascita. L'admin non viene mai bloccato.
-- Idempotente: rieseguibile senza duplicare clienti/account.
begin;

create extension if not exists unaccent;

alter table public.profiles add column if not exists phone text;
alter table public.profiles add column if not exists delivery_address text;
alter table public.profiles add column if not exists vat_number text;
alter table public.profiles add column if not exists birth_date date;
alter table public.profiles add column if not exists contact_email text;
alter table public.customers add column if not exists birth_date date;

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

create or replace function public.is_valid_customer_email(value text)
returns boolean language sql immutable as $$
  select coalesce(trim(value),'') ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
$$;

create or replace function public.is_valid_customer_phone(value text)
returns boolean language plpgsql immutable as $$
declare
  raw text := trim(coalesce(value,''));
  digits text := regexp_replace(raw, '[^0-9]', '', 'g');
begin
  if raw !~ '^\+?[0-9][0-9 .()/-]*$' then return false; end if;
  if left(raw,1)='+' then
    return length(digits) between 8 and 15 and left(digits,1)<>'0';
  end if;
  if digits like '0039%' then
    return length(substr(digits,5)) between 9 and 11;
  end if;
  return left(digits,1) in ('0','3') and length(digits) between 9 and 11;
end $$;

create or replace function public.is_valid_customer_birth_date(value date)
returns boolean language sql stable as $$
  select value is not null
     and value <= (current_date - interval '14 years')::date
     and value >= (current_date - interval '110 years')::date
$$;

-- Salva in modo atomico profilo + scheda cliente collegata.
-- Se l'email inserita è diversa da quella di accesso diventa email di contatto
-- (profiles.contact_email + customers.email): profiles.email/login NON cambia
-- e l'admin riceve una notifica. Nessun nuovo cliente se esiste già il collegamento.
create or replace function public.complete_my_customer_data(
  p_email text,
  p_phone text,
  p_birth_date date default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  profile_row public.profiles;
  customer_row public.customers;
  account_email text;
  clean_email text := lower(trim(coalesce(p_email,'')));
  clean_phone text := trim(coalesce(p_phone,''));
  v_customer_type text;
  email_differs boolean := false;
  duplicate_warning boolean := false;
  candidate_count int := 0;
  possible_count int := 0;
  old_contact_email text;
  created_customer boolean := false;
  linked_customer boolean := false;
begin
  if auth.uid() is null then raise exception 'Accesso richiesto'; end if;

  select * into profile_row from public.profiles where id=auth.uid() for update;
  if profile_row.id is null then raise exception 'Profilo inesistente'; end if;
  if profile_row.role='admin' then
    return jsonb_build_object('complete',true,'admin',true,'email_differs',false);
  end if;

  select lower(email) into account_email from auth.users where id=auth.uid();
  account_email := coalesce(account_email, lower(profile_row.email));
  old_contact_email := lower(coalesce(profile_row.contact_email,''));

  if not public.is_valid_customer_email(clean_email) then
    raise exception 'Inserisci un indirizzo email valido: è obbligatorio.';
  end if;
  if not public.is_valid_customer_phone(clean_phone) then
    raise exception 'Inserisci un numero di telefono valido: è obbligatorio.';
  end if;

  if profile_row.customer_id is not null then
    select * into customer_row from public.customers where id=profile_row.customer_id for update;
  end if;
  v_customer_type := coalesce(customer_row.type, profile_row.customer_type, 'privato');
  if v_customer_type not in ('privato','azienda') then v_customer_type := 'privato'; end if;

  if v_customer_type='privato' then
    if not public.is_valid_customer_birth_date(p_birth_date) then
      raise exception 'Inserisci la data di nascita: è obbligatoria per i privati.';
    end if;
  else
    p_birth_date := null;
  end if;

  -- Account approvato ma senza scheda: collega una scheda esistente univoca
  -- (nome+telefono oppure email coincidente), altrimenti creala una sola volta.
  -- Se esiste un possibile doppione ambiguo non crea nulla e chiede l'admin.
  if profile_row.approved and customer_row.id is null then
    select count(*) into candidate_count
    from public.customers c
    where c.type=v_customer_type
      and not exists (
        select 1 from public.profiles p
        where p.customer_id=c.id and p.id<>profile_row.id
          and p.approved and p.role='cliente'
      )
      and (
        (public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(clean_phone)
          and (public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
            or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name)))
        or lower(coalesce(c.email,'')) in (clean_email, account_email)
      );

    if candidate_count=1 then
      select c.* into customer_row
      from public.customers c
      where c.type=v_customer_type
        and not exists (
          select 1 from public.profiles p
          where p.customer_id=c.id and p.id<>profile_row.id
            and p.approved and p.role='cliente'
        )
        and (
          (public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(clean_phone)
            and (public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
              or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name)))
          or lower(coalesce(c.email,'')) in (clean_email, account_email)
        )
      for update;
      linked_customer := true;
    elsif candidate_count>1 then
      raise exception 'Esistono più schede cliente coincidenti: contatta Menja i Mut per il collegamento, così non creiamo doppioni.';
    else
      select count(*) into possible_count
      from public.customers c
      where public.normalize_customer_name(c.name)=public.normalize_customer_name(profile_row.full_name)
         or public.normalize_customer_name(c.contact_name)=public.normalize_customer_name(profile_row.full_name)
         or (public.normalize_customer_phone(c.phone) is not null
             and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(clean_phone))
         or lower(coalesce(c.email,'')) in (clean_email, account_email);
      if possible_count>0 then
        raise exception 'Possibile scheda cliente già presente: contatta Menja i Mut per il collegamento, così non creiamo doppioni.';
      end if;

      insert into public.customers(
        name,type,email,phone,delivery_address,address,vat_number,birth_date,active
      ) values (
        coalesce(nullif(profile_row.full_name,''),clean_email),v_customer_type,clean_email,clean_phone,
        coalesce(profile_row.delivery_address,''),coalesce(profile_row.delivery_address,''),
        coalesce(profile_row.vat_number,''),p_birth_date,true
      ) returning * into customer_row;
      created_customer := true;
    end if;
  end if;

  if customer_row.id is not null and exists (
    select 1 from public.profiles p
    where p.customer_id=customer_row.id and p.id<>profile_row.id
      and p.approved and p.role='cliente'
  ) then
    raise exception 'Cliente già collegato a un altro account approvato: contatta Menja i Mut.';
  end if;

  email_differs := clean_email is distinct from account_email;

  if customer_row.id is not null then
    select exists (
      select 1 from public.customers c
      where c.id<>customer_row.id
        and (lower(coalesce(c.email,''))=clean_email
          or (public.normalize_customer_phone(c.phone) is not null
              and public.normalize_customer_phone(c.phone)=public.normalize_customer_phone(clean_phone)))
    ) into duplicate_warning;
  end if;

  update public.profiles as profile_to_update
     set phone=clean_phone,
         contact_email=clean_email,
         birth_date=p_birth_date,
         customer_type=v_customer_type,
         customer_id=coalesce(customer_row.id, profile_to_update.customer_id)
   where profile_to_update.id=profile_row.id;

  if customer_row.id is not null then
    update public.customers
       set email=clean_email,
           phone=clean_phone,
           birth_date=p_birth_date
     where id=customer_row.id
     returning * into customer_row;

    if v_customer_type='privato' and to_regclass('public.fidelity_accounts') is not null then
      insert into public.fidelity_accounts(customer_id,points_balance,lifetime_earned,lifetime_redeemed)
      values(customer_row.id,0,0,0)
      on conflict (customer_id) do nothing;
    end if;
  end if;

  -- Segnala all'admin solo quando cambia qualcosa: email contatto diversa
  -- dal login oppure recapiti coincidenti con un'altra scheda (possibile doppione).
  if (email_differs and old_contact_email is distinct from clean_email) or duplicate_warning then
    insert into public.notifications(recipient_role,recipient_customer_id,title,body,link_section)
    values(
      'admin',customer_row.id,
      case when duplicate_warning then 'Dati cliente da verificare' else 'Email contatto diversa dal login' end,
      coalesce(nullif(profile_row.full_name,''),account_email)
        || ' ha completato i dati. Email di accesso: ' || account_email
        || ' · email di contatto: ' || clean_email
        || ' · telefono: ' || clean_phone
        || case when duplicate_warning
             then '. Email o telefono coincidono anche con un''altra scheda: controlla che non sia un doppione.'
             else '. Il login resta con l''email di accesso.' end,
      'customers'
    );
  end if;

  return jsonb_build_object(
    'complete',true,
    'customer_id',customer_row.id,
    'customer_type',v_customer_type,
    'email',clean_email,
    'account_email',account_email,
    'email_differs',email_differs,
    'duplicate_warning',duplicate_warning,
    'created_customer',created_customer,
    'linked_customer',linked_customer
  );
end $$;
revoke all on function public.complete_my_customer_data(text,text,date) from public, anon;
grant execute on function public.complete_my_customer_data(text,text,date) to authenticated;

-- Anti-bypass ordini: un cliente con dati incompleti non può ordinare nemmeno
-- saltando la schermata. Gli ordini creati dall'admin non vengono bloccati.
create or replace function public.guard_customer_order_data_complete()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  creator public.profiles;
  customer_row public.customers;
begin
  if new.created_by is null then return new; end if;
  select * into creator from public.profiles where id=new.created_by;
  if creator.id is null or creator.role='admin' then return new; end if;
  select * into customer_row from public.customers where id=new.customer_id;
  if customer_row.id is null then return new; end if;
  if not public.is_valid_customer_email(customer_row.email)
     or not public.is_valid_customer_phone(customer_row.phone)
     or not public.is_valid_customer_phone(creator.phone)
     or (customer_row.type='privato' and (
          not public.is_valid_customer_birth_date(customer_row.birth_date)
          or not public.is_valid_customer_birth_date(creator.birth_date))) then
    raise exception 'Completa prima email, telefono% : apri l''app e inserisci i dati obbligatori.',
      case when customer_row.type='privato' then ' e data di nascita' else '' end;
  end if;
  return new;
end $$;
revoke all on function public.guard_customer_order_data_complete() from public, anon, authenticated;

drop trigger if exists trg_guard_customer_order_data_complete on public.orders;
create trigger trg_guard_customer_order_data_complete
  before insert on public.orders
  for each row execute function public.guard_customer_order_data_complete();

commit;
