-- Menja i Mut — audit anomalie 01/01/2027.
-- Correzioni sicure e idempotenti: nessuna modifica a prezzi, membership,
-- pagamenti o dati operativi. Da eseguire una volta dopo le migrazioni
-- Menja Club condimenti/HACCP Controllo ASL già pubblicate.
begin;

-- 1) Ripara l'eventuale refuso v_v_customer_type presente solo in una
--    versione incorporata in schema.sql. Se la funzione live è già corretta,
--    questo blocco non la riscrive.
do $$
declare
  v_def text;
begin
  select pg_get_functiondef(p.oid)
    into v_def
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = 'complete_my_customer_data'
    and pg_get_function_identity_arguments(p.oid) = 'p_email text, p_phone text, p_birth_date date'
  limit 1;

  if v_def is null then
    raise exception 'Funzione complete_my_customer_data(text,text,date) non trovata: applicare prima le migrazioni precedenti';
  end if;

  if position('v_v_customer_type' in v_def) > 0 then
    execute replace(v_def, 'v_v_customer_type', 'v_customer_type');
  end if;
end $$;

-- 2) Verifica/rende esplicita la dicitura "offerte in anteprima" nella
--    notifica di attivazione Club. A differenza della migrazione precedente,
--    non è un no-op silenzioso se funzione o testo atteso mancano.
do $$
declare
  v_def text;
begin
  select pg_get_functiondef(p.oid)
    into v_def
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = 'menja_club_activate_internal'
    and pg_get_function_identity_arguments(p.oid) =
      'p_membership_id uuid, p_amount numeric, p_payment_method text, p_paid_at date, p_birth_date date, p_note text'
  limit 1;

  if v_def is null then
    raise exception 'Funzione menja_club_activate_internal non trovata: applicare prima la migrazione Menja Club';
  end if;

  if position('accesso anticipato a offerte e assaggi' in v_def) > 0 then
    v_def := replace(v_def, 'accesso anticipato a offerte e assaggi', 'offerte in anteprima');
    execute v_def;
  end if;

  select pg_get_functiondef(p.oid)
    into v_def
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = 'menja_club_activate_internal'
    and pg_get_function_identity_arguments(p.oid) =
      'p_membership_id uuid, p_amount numeric, p_payment_method text, p_paid_at date, p_birth_date date, p_note text'
  limit 1;

  if position('offerte in anteprima' in coalesce(v_def,'')) = 0 then
    raise exception 'Dicitura offerte in anteprima non presente nella funzione di attivazione Menja Club';
  end if;
end $$;

-- 3) Grant espliciti: RLS resta la protezione per riga, ma anon/public non
--    devono dipendere dai default privileges del progetto.
do $$
declare
  r record;
begin
  for r in
    select tablename
    from pg_tables
    where schemaname = 'public'
  loop
    execute format('revoke all on table public.%I from public, anon', r.tablename);
    execute format('grant select, insert, update, delete on table public.%I to authenticated', r.tablename);
  end loop;
end $$;

-- Funzioni interne recenti: niente esecuzione anonima.
do $$
begin
  if to_regprocedure('public.consume_ingredient_lot_v2(uuid,uuid,numeric,numeric,text)') is not null then
    revoke all on function public.consume_ingredient_lot_v2(uuid,uuid,numeric,numeric,text) from public, anon;
    grant execute on function public.consume_ingredient_lot_v2(uuid,uuid,numeric,numeric,text) to authenticated;
  end if;
  if to_regprocedure('public.guard_blocked_base_lot_allocation()') is not null then
    revoke all on function public.guard_blocked_base_lot_allocation() from public, anon, authenticated;
  end if;
  if to_regprocedure('public.guard_blocked_ingredient_lot_usage()') is not null then
    revoke all on function public.guard_blocked_ingredient_lot_usage() from public, anon, authenticated;
  end if;
end $$;

-- 4) Policy recenti esplicitamente solo per utenti autenticati.
do $$
begin
  if to_regclass('public.menja_club_toppings') is not null then
    drop policy if exists menja_club_toppings_admin_all on public.menja_club_toppings;
    create policy menja_club_toppings_admin_all on public.menja_club_toppings
      for all to authenticated
      using (public.is_admin()) with check (public.is_admin());

    drop policy if exists menja_club_toppings_active_member_read on public.menja_club_toppings;
    create policy menja_club_toppings_active_member_read on public.menja_club_toppings
      for select to authenticated
      using (active = true and public.is_active_menja_club_member());
  end if;

  if to_regclass('public.haccp_company_profile') is not null then
    drop policy if exists haccp_company_profile_admin_all on public.haccp_company_profile;
    create policy haccp_company_profile_admin_all on public.haccp_company_profile
      for all to authenticated
      using (public.is_admin()) with check (public.is_admin());
  end if;

  if to_regclass('public.haccp_documents') is not null then
    drop policy if exists haccp_documents_admin_all on public.haccp_documents;
    create policy haccp_documents_admin_all on public.haccp_documents
      for all to authenticated
      using (public.is_admin()) with check (public.is_admin());
  end if;
end $$;

-- 5) Nuovi URL esterni solo HTTPS. NOT VALID evita di bloccare la migrazione
--    per eventuali vecchi link HTTP già presenti; insert/update futuri sono
--    comunque controllati dal vincolo.
do $$
begin
  if to_regclass('public.menja_club_toppings') is not null
     and not exists (
       select 1 from pg_constraint
       where conname = 'menja_club_toppings_image_url_https'
         and conrelid = 'public.menja_club_toppings'::regclass
     ) then
    alter table public.menja_club_toppings
      add constraint menja_club_toppings_image_url_https
      check (image_url is null or image_url ~* '^https://') not valid;
  end if;

  if to_regclass('public.haccp_documents') is not null
     and not exists (
       select 1 from pg_constraint
       where conname = 'haccp_documents_external_url_https'
         and conrelid = 'public.haccp_documents'::regclass
     ) then
    alter table public.haccp_documents
      add constraint haccp_documents_external_url_https
      check (external_url is null or external_url ~* '^https://') not valid;
  end if;
end $$;

commit;
