-- Gestionale Menja i Mut — notifiche compleanno solo Menja Club attivi
-- Idempotente e gratuito: pg_cron controlla ogni 15 minuti; dalle 08:00
-- Europe/Rome crea una sola notifica admin per cliente/anno nel giorno del
-- compleanno. La notifica attiva il trigger Web Push già esistente e, ad app
-- aperta, l'allarme admin con 2 sirene. Clienti senza Menja Club attivo,
-- aziende e clienti senza data di nascita sono esclusi.
-- Nessun segreto in questo file: riusa Vault/Edge Function send-push esistenti.
begin;

create extension if not exists pg_cron;

alter table public.notifications
  add column if not exists birthday_key text,
  add column if not exists birthday_customer_id uuid references public.customers(id) on delete cascade,
  add column if not exists birthday_for_date date,
  add column if not exists birthday_year int;
create unique index if not exists uq_notifications_birthday_key
  on public.notifications(birthday_key) where birthday_key is not null;
create index if not exists idx_notifications_birthday_customer
  on public.notifications(birthday_customer_id, birthday_year);

-- 29 febbraio: negli anni non bisestili compleanno e buono cadono il 28 febbraio,
-- coerente con menja_club_birthday_in_year già usato per il buono.
create or replace function public.customer_birthday_in_year(p_birth_date date, p_year int)
returns date
language plpgsql immutable set search_path = public as $$
declare result date;
begin
  if p_birth_date is null then return null; end if;
  begin
    result := make_date(p_year, extract(month from p_birth_date)::int, extract(day from p_birth_date)::int);
  exception when datetime_field_overflow then
    result := make_date(p_year, 2, 28);
  end;
  return result;
end $$;
revoke all on function public.customer_birthday_in_year(date,int) from public, anon, authenticated;

-- Anteprima/creazione per una data. p_dry_run=true non scrive nulla (nemmeno
-- il buono). In creazione, per i soli Menja Club attivi, assicura il buono
-- compleanno con la funzione esistente, senza duplicarlo.
create or replace function public.customer_birthday_notifications_for_date(
  p_date date,
  p_dry_run boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  row_customer record;
  membership public.menja_club_memberships;
  voucher public.menja_club_vouchers;
  age_years int;
  voucher_text text;
  voucher_state text;
  inserted_id uuid;
  created_count int := 0;
  items jsonb := '[]'::jsonb;
begin
  if p_date is null then raise exception 'Data compleanno mancante'; end if;

  for row_customer in
    select c.*
      from public.customers c
     where c.type = 'privato'
       and coalesce(c.active, true)
       and c.birth_date is not null
       and public.customer_birthday_in_year(c.birth_date, extract(year from p_date)::int) = p_date
       and exists (
         select 1 from public.menja_club_memberships m
          where m.customer_id = c.id
            and m.status = 'active'
            and (m.expires_at is null or m.expires_at::date >= p_date)
       )
     order by c.name
  loop
    select * into membership
      from public.menja_club_memberships m
     where m.customer_id = row_customer.id
       and m.status = 'active'
       and (m.expires_at is null or m.expires_at::date >= p_date)
     order by m.activated_at desc nulls last, m.created_at desc
     limit 1;

    -- Solo Menja Club attivi: se nel frattempo non è più attivo, nessuna notifica.
    if membership.id is null then
      continue;
    end if;

    if not p_dry_run then
      voucher := public.menja_club_ensure_birthday_voucher(membership.id);
    else
      select * into voucher
        from public.menja_club_vouchers v
       where v.membership_id = membership.id and v.type = 'birthday';
    end if;

    if voucher.id is null then
      voucher_state := case when p_dry_run then 'da_creare' else 'da_verificare' end;
      voucher_text := case when p_dry_run
        then 'Menja Club attivo · buono compleanno verrà creato/verificato'
        else 'Menja Club attivo · buono compleanno da verificare' end;
    elsif voucher.status = 'used' then
      voucher_state := 'usato';
      voucher_text := 'Menja Club attivo · buono compleanno già usato';
    elsif voucher.status = 'cancelled' or voucher.expires_at < p_date then
      voucher_state := 'scaduto';
      voucher_text := 'Menja Club attivo · buono compleanno scaduto il ' || to_char(voucher.expires_at,'DD/MM/YYYY');
    elsif voucher.valid_from > p_date then
      voucher_state := 'in_arrivo';
      voucher_text := 'Menja Club attivo · buono compleanno dal ' || to_char(voucher.valid_from,'DD/MM/YYYY') ||
                      ' al ' || to_char(voucher.expires_at,'DD/MM/YYYY');
    else
      voucher_state := 'disponibile';
      voucher_text := 'Menja Club attivo · buono compleanno disponibile: 1 base gratis fino al ' ||
                      to_char(voucher.expires_at,'DD/MM/YYYY');
    end if;

    age_years := extract(year from p_date)::int - extract(year from row_customer.birth_date)::int;
    if age_years < 0 or age_years > 120 then age_years := null; end if;

    inserted_id := null;
    if not p_dry_run then
      insert into public.notifications(
        recipient_role, recipient_customer_id, title, body, link_section,
        birthday_key, birthday_customer_id, birthday_for_date, birthday_year
      ) values (
        'admin', row_customer.id,
        '🎂 Compleanno oggi: ' || row_customer.name,
        row_customer.name ||
          case when age_years is not null then ' compie ' || age_years || ' anni' else ' festeggia il compleanno' end ||
          ' · ' || voucher_text || '. Apri la scheda cliente, la chat o invia gli auguri.',
        'customers',
        'birthday:' || row_customer.id::text || ':' || extract(year from p_date)::int::text,
        row_customer.id, p_date, extract(year from p_date)::int
      )
      on conflict(birthday_key) where birthday_key is not null do nothing
      returning id into inserted_id;
      if inserted_id is not null then created_count := created_count + 1; end if;
    end if;

    items := items || jsonb_build_array(jsonb_build_object(
      'customer_id', row_customer.id,
      'customer_name', row_customer.name,
      'birth_date', row_customer.birth_date,
      'birthday_date', p_date,
      'age', age_years,
      'menja_club_status', 'active',
      'voucher_state', voucher_state,
      'voucher_text', voucher_text,
      'notification_created', inserted_id is not null,
      'notification_id', inserted_id
    ));
  end loop;

  return jsonb_build_object(
    'date', p_date,
    'dry_run', p_dry_run,
    'eligible_customers', jsonb_array_length(items),
    'notifications_created', created_count,
    'items', items
  );
end $$;
revoke all on function public.customer_birthday_notifications_for_date(date,boolean)
  from public, anon, authenticated;

-- Controllo giornaliero: chiamato da pg_cron ogni 15 minuti, agisce solo
-- dalle 08:00 Europe/Rome del giorno del compleanno. Anti-duplicato per anno.
create or replace function public.create_customer_birthday_notifications(p_now timestamptz default now())
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  local_now timestamp;
  result jsonb;
begin
  local_now := p_now at time zone 'Europe/Rome';
  if local_now::time < time '08:00' then return 0; end if;
  result := public.customer_birthday_notifications_for_date(local_now::date, false);
  return coalesce((result->>'notifications_created')::int, 0);
end $$;
revoke all on function public.create_customer_birthday_notifications(timestamptz)
  from public, anon, authenticated;

-- Test sicuro per Massimo/admin: anteprima senza scrivere (predefinita) oppure
-- creazione controllata per una data. Solo amministratore; anti-duplicato attivo.
create or replace function public.admin_test_customer_birthday_notifications(
  p_date date default null,
  p_dry_run boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare target_date date;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  target_date := coalesce(p_date, (now() at time zone 'Europe/Rome')::date);
  return public.customer_birthday_notifications_for_date(target_date, coalesce(p_dry_run, true));
end $$;
revoke all on function public.admin_test_customer_birthday_notifications(date,boolean)
  from public, anon;
grant execute on function public.admin_test_customer_birthday_notifications(date,boolean)
  to authenticated;

-- Cron gratuito Supabase: ogni 15 minuti UTC; la funzione decide in Europe/Rome
-- e crea l'avviso dalle 08:00 del compleanno, una sola volta per cliente/anno.
do $$
declare existing_job_id bigint;
begin
  select jobid into existing_job_id from cron.job
   where jobname = 'menja-customer-birthdays' limit 1;
  if existing_job_id is not null then
    perform cron.unschedule(existing_job_id);
  end if;
  perform cron.schedule(
    'menja-customer-birthdays',
    '*/15 * * * *',
    'select public.create_customer_birthday_notifications(now());'
  );
exception when others then
  raise notice 'pg_cron non configurato automaticamente (%). Abilita pg_cron in Supabase e riesegui la migrazione.', sqlerrm;
end $$;

-- Controllo immediato: se oggi è già oltre le 08:00 Europe/Rome, crea gli
-- avvisi di oggi per i soli Menja Club attivi con compleanno oggi.
select public.create_customer_birthday_notifications(now());

commit;
