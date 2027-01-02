-- Menja i Mut — profilo cliente modificabile dal cliente.
-- Il cliente aggiorna solo i propri dati consentiti tramite RPC.
-- Email, data di nascita, tipo cliente, approvazione, collegamento scheda
-- e prezzi personalizzati non sono parametri e non vengono mai aggiornati.
-- Idempotente; da eseguire una volta su database esistente.

begin;

alter table public.profiles add column if not exists phone text;
alter table public.profiles add column if not exists delivery_address text;
alter table public.profiles add column if not exists vat_number text;
alter table public.profiles add column if not exists contact_email text;
alter table public.profiles add column if not exists birth_date date;
alter table public.customers add column if not exists birth_date date;

create or replace function public.update_my_customer_profile(
  p_name text,
  p_contact_name text,
  p_phone text,
  p_address text,
  p_delivery_address text,
  p_vat_number text,
  p_fiscal_code text,
  p_sdi_code text,
  p_pec text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_profile public.profiles;
  v_customer public.customers;
  v_name text := nullif(regexp_replace(trim(coalesce(p_name,'')), '\s+', ' ', 'g'), '');
  v_contact_name text := nullif(regexp_replace(trim(coalesce(p_contact_name,'')), '\s+', ' ', 'g'), '');
  v_phone text := nullif(regexp_replace(trim(coalesce(p_phone,'')), '\s+', ' ', 'g'), '');
  v_address text := nullif(regexp_replace(trim(coalesce(p_address,'')), '\s+', ' ', 'g'), '');
  v_delivery_address text := nullif(regexp_replace(trim(coalesce(p_delivery_address,'')), '\s+', ' ', 'g'), '');
  v_vat_number text := nullif(upper(regexp_replace(trim(coalesce(p_vat_number,'')), '\s+', '', 'g')), '');
  v_fiscal_code text := nullif(upper(regexp_replace(trim(coalesce(p_fiscal_code,'')), '\s+', '', 'g')), '');
  v_sdi_code text := nullif(upper(regexp_replace(trim(coalesce(p_sdi_code,'')), '\s+', '', 'g')), '');
  v_pec text := nullif(lower(trim(coalesce(p_pec,''))), '');
  v_phone_digits text;
  v_changed text[] := array[]::text[];
begin
  if auth.uid() is null then
    raise exception 'Accesso richiesto per modificare il profilo.';
  end if;

  select * into v_profile
  from public.profiles
  where id = auth.uid()
  for update;

  if v_profile.id is null
     or v_profile.role <> 'cliente'
     or coalesce(v_profile.approved,false) is not true
     or v_profile.customer_id is null then
    raise exception 'Profilo cliente non approvato o scheda cliente non collegata.';
  end if;

  select * into v_customer
  from public.customers
  where id = v_profile.customer_id
  for update;

  if v_customer.id is null or coalesce(v_customer.active,true) is not true then
    raise exception 'Scheda cliente non attiva: contatta Menja i Mut.';
  end if;

  if v_profile.customer_type is distinct from v_customer.type then
    raise exception 'Tipo cliente da verificare: contatta Menja i Mut.';
  end if;

  if v_name is null or char_length(v_name) < 2 or char_length(v_name) > 160 then
    raise exception 'Inserisci nome e cognome oppure ragione sociale (massimo 160 caratteri).';
  end if;
  if v_contact_name is not null and char_length(v_contact_name) > 120 then
    raise exception 'Referente troppo lungo (massimo 120 caratteri).';
  end if;
  if v_address is not null and char_length(v_address) > 220 then
    raise exception 'Indirizzo troppo lungo (massimo 220 caratteri).';
  end if;
  if v_delivery_address is not null and char_length(v_delivery_address) > 220 then
    raise exception 'Indirizzo di consegna troppo lungo (massimo 220 caratteri).';
  end if;

  v_phone_digits := regexp_replace(coalesce(v_phone,''), '\D', '', 'g');
  if v_phone is null
     or v_phone !~ '^\+?[0-9][0-9 .()/-]*$'
     or (
       (left(v_phone,1) = '+' and not (char_length(v_phone_digits) between 8 and 15 and left(v_phone_digits,1) <> '0'))
       or (left(v_phone_digits,4) = '0039' and not (char_length(substr(v_phone_digits,5)) between 9 and 11))
       or (left(v_phone,1) <> '+' and left(v_phone_digits,4) <> '0039'
           and not (left(v_phone_digits,1) in ('0','3') and char_length(v_phone_digits) between 9 and 11))
     ) then
    raise exception 'Inserisci un numero di telefono valido. Esempio: 333 1234567 oppure +39 333 1234567.';
  end if;

  if v_customer.type = 'privato' then
    -- Campi aziendali ignorati per i privati, anche se inviati via API.
    v_contact_name := v_name;
    v_delivery_address := v_address;
    -- Campi aziendali eventualmente presenti in scheda restano intatti.
    v_vat_number := v_customer.vat_number;
    v_sdi_code := v_customer.sdi_code;
    v_pec := v_customer.pec;
  else
    v_delivery_address := coalesce(v_delivery_address, v_address);
  end if;

  if v_vat_number is not null and v_vat_number !~ '^[A-Z0-9]{5,32}$' then
    raise exception 'Controlla la partita IVA: usa solo lettere e numeri, senza spazi.';
  end if;
  if v_fiscal_code is not null and v_fiscal_code !~ '^[A-Z0-9]{5,32}$' then
    raise exception 'Controlla il codice fiscale: usa solo lettere e numeri, senza spazi.';
  end if;
  if v_sdi_code is not null and v_sdi_code !~ '^[A-Z0-9]{6,7}$' then
    raise exception 'Il codice SDI deve avere 6 o 7 caratteri, solo lettere e numeri.';
  end if;
  if v_pec is not null and (char_length(v_pec) > 180 or v_pec !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$') then
    raise exception 'Inserisci un indirizzo PEC valido oppure lascia il campo vuoto.';
  end if;

  if v_customer.name is distinct from v_name or v_profile.full_name is distinct from v_name then v_changed := array_append(v_changed, case when v_customer.type='azienda' then 'ragione sociale' else 'nome e cognome' end); end if;
  if v_customer.type = 'azienda' and v_customer.contact_name is distinct from v_contact_name then v_changed := array_append(v_changed, 'referente'); end if;
  if v_customer.phone is distinct from v_phone or v_profile.phone is distinct from v_phone then v_changed := array_append(v_changed, 'telefono'); end if;
  if v_customer.address is distinct from v_address then v_changed := array_append(v_changed, case when v_customer.type='azienda' then 'indirizzo sede' else 'indirizzo' end); end if;
  if v_customer.type = 'azienda' and (v_customer.delivery_address is distinct from v_delivery_address or v_profile.delivery_address is distinct from v_delivery_address) then v_changed := array_append(v_changed, 'indirizzo di consegna'); end if;
  if v_customer.type = 'azienda' and (v_customer.vat_number is distinct from v_vat_number or v_profile.vat_number is distinct from v_vat_number) then v_changed := array_append(v_changed, 'partita IVA'); end if;
  if v_customer.fiscal_code is distinct from v_fiscal_code then v_changed := array_append(v_changed, 'codice fiscale'); end if;
  if v_customer.type = 'azienda' and v_customer.sdi_code is distinct from v_sdi_code then v_changed := array_append(v_changed, 'codice SDI'); end if;
  if v_customer.type = 'azienda' and v_customer.pec is distinct from v_pec then v_changed := array_append(v_changed, 'PEC'); end if;

  if cardinality(v_changed) = 0 then
    return jsonb_build_object('changed', false, 'customer_id', v_customer.id, 'changed_fields', '[]'::jsonb);
  end if;

  -- Solo colonne consentite: email, birth_date, type e active restano intatti.
  update public.customers
  set name = v_name,
      contact_name = v_contact_name,
      phone = v_phone,
      address = v_address,
      delivery_address = v_delivery_address,
      vat_number = v_vat_number,
      fiscal_code = v_fiscal_code,
      sdi_code = v_sdi_code,
      pec = v_pec
  where id = v_customer.id;

  -- Sincronizza solo i dati legacy consentiti del profilo.
  -- email, contact_email, birth_date, role, customer_type, approved e
  -- customer_id restano intatti.
  update public.profiles
  set full_name = v_name,
      phone = v_phone,
      delivery_address = v_delivery_address,
      vat_number = v_vat_number
  where id = v_profile.id;

  insert into public.notifications(recipient_role, recipient_customer_id, title, body, link_section)
  values (
    'admin',
    v_customer.id,
    'Profilo cliente aggiornato',
    v_name || ' ha aggiornato dal proprio profilo: ' || array_to_string(v_changed, ', ') || '.',
    'customers'
  );

  return jsonb_build_object(
    'changed', true,
    'customer_id', v_customer.id,
    'changed_fields', to_jsonb(v_changed)
  );
end $$;

revoke all on function public.update_my_customer_profile(text,text,text,text,text,text,text,text,text) from public, anon;
grant execute on function public.update_my_customer_profile(text,text,text,text,text,text,text,text,text) to authenticated;

-- RLS resta la barriera per gli update diretti: il cliente ha solo lettura
-- della propria scheda/profilo; l'admin conserva accesso completo.
alter table public.profiles enable row level security;
alter table public.customers enable row level security;
drop policy if exists profiles_self_read on public.profiles;
create policy profiles_self_read on public.profiles
  for select to authenticated
  using (id = auth.uid() or public.is_admin());
drop policy if exists profiles_admin_all on public.profiles;
create policy profiles_admin_all on public.profiles
  for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
drop policy if exists customers_admin_all on public.customers;
create policy customers_admin_all on public.customers
  for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
drop policy if exists customers_own_read on public.customers;
create policy customers_own_read on public.customers
  for select to authenticated
  using (id = public.my_customer_id());

commit;
