-- Gestionale Menja i Mut — monitoraggio memoria database Supabase
-- Idempotente e gratuito. Riferimento piano Free: 500 MB (524288000 byte).
-- La percentuale è una stima rispetto a quel riferimento: il limite reale
-- dipende dal piano Supabase attivo. pg_database_size include tabelle,
-- indici e schemi di sistema/auth; non misura Storage file, banda o backup.
-- Controllo giornaliero pg_cron alle 08:00 Europe/Rome. Avvisi admin a
-- 70%, 85% e 95%, anti-duplicato per soglia/mese. La notifica inserita
-- attiva il trigger Web Push esistente e, ad app aperta, l'allarme 2 sirene.
begin;

create extension if not exists pg_cron;

alter table public.notifications
  add column if not exists storage_key text,
  add column if not exists storage_threshold int,
  add column if not exists storage_percent numeric,
  add column if not exists storage_for_month date;
create unique index if not exists uq_notifications_storage_key
  on public.notifications(storage_key) where storage_key is not null;
create index if not exists idx_notifications_storage_month
  on public.notifications(storage_for_month, storage_threshold);

-- Stato memoria senza controllo utente: usato dal cron e dalla RPC admin.
-- Non esporre direttamente: revoke sotto.
create or replace function public.database_storage_status_internal(
  p_limit_bytes bigint default 524288000
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_limit bigint := greatest(coalesce(p_limit_bytes, 524288000), 1);
  v_database_bytes bigint;
  v_public_bytes bigint;
  v_percent numeric;
  v_threshold int;
  v_tables jsonb;
begin
  v_database_bytes := pg_database_size(current_database());

  select coalesce(sum(pg_total_relation_size(c.oid)), 0)::bigint
    into v_public_bytes
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public'
     and c.relkind in ('r','p','m');

  select coalesce(jsonb_agg(row_to_json(t)::jsonb order by t.total_bytes desc), '[]'::jsonb)
    into v_tables
    from (
      select c.relname as table_name,
             pg_total_relation_size(c.oid)::bigint as total_bytes,
             pg_relation_size(c.oid)::bigint as table_bytes,
             pg_indexes_size(c.oid)::bigint as index_bytes,
             greatest(coalesce(c.reltuples, 0), 0)::bigint as estimated_rows
        from pg_class c
        join pg_namespace n on n.oid = c.relnamespace
       where n.nspname = 'public'
         and c.relkind in ('r','p','m')
       order by pg_total_relation_size(c.oid) desc
       limit 12
    ) t;

  v_percent := round((v_database_bytes::numeric * 100) / v_limit, 2);
  v_threshold := case
    when v_percent >= 95 then 95
    when v_percent >= 85 then 85
    when v_percent >= 70 then 70
    else 0
  end;

  return jsonb_build_object(
    'database_bytes', v_database_bytes,
    'public_schema_bytes', v_public_bytes,
    'limit_bytes', v_limit,
    'limit_mb', round(v_limit::numeric / 1048576, 0),
    'used_mb', round(v_database_bytes::numeric / 1048576, 2),
    'public_schema_mb', round(v_public_bytes::numeric / 1048576, 2),
    'remaining_mb', round(greatest(v_limit - v_database_bytes, 0)::numeric / 1048576, 2),
    'percent', v_percent,
    'threshold', v_threshold,
    'thresholds', jsonb_build_array(70, 85, 95),
    'tables', v_tables,
    'checked_at', now(),
    'estimate_note', 'Stima rispetto al riferimento Free di 500 MB: il limite reale dipende dal piano Supabase attivo. Include tabelle, indici e schemi di sistema/auth; non include file Storage, banda o backup.'
  );
end $$;
revoke all on function public.database_storage_status_internal(bigint)
  from public, anon, authenticated;

-- RPC sicura per l'app: solo amministratore.
create or replace function public.admin_database_storage_status(
  p_limit_bytes bigint default 524288000
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
begin
  if not public.is_admin() then
    raise exception 'Solo amministratore';
  end if;
  return public.database_storage_status_internal(p_limit_bytes);
end $$;
revoke all on function public.admin_database_storage_status(bigint)
  from public, anon;
grant execute on function public.admin_database_storage_status(bigint)
  to authenticated;

-- Crea gli avvisi soglia per un mese. Se in un giorno si saltano più soglie,
-- quelle inferiori vengono registrate già lette e solo la più alta resta
-- non letta: una sola push/allarme, nessun avviso arretrato il giorno dopo.
create or replace function public.check_database_storage_alerts(
  p_now timestamptz default now(),
  p_dry_run boolean default false,
  p_limit_bytes bigint default 524288000
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_status jsonb;
  v_percent numeric;
  v_threshold int;
  v_month date;
  v_item int;
  v_title text;
  v_body text;
  v_advice text;
  v_inserted_id uuid;
  v_created int := 0;
  v_items jsonb := '[]'::jsonb;
begin
  v_status := public.database_storage_status_internal(p_limit_bytes);
  v_percent := coalesce((v_status->>'percent')::numeric, 0);
  v_threshold := coalesce((v_status->>'threshold')::int, 0);
  v_month := date_trunc('month', (p_now at time zone 'Europe/Rome'))::date;

  if v_threshold = 0 then
    return jsonb_build_object(
      'dry_run', coalesce(p_dry_run, false),
      'month', v_month,
      'status', v_status,
      'notifications_created', 0,
      'items', '[]'::jsonb
    );
  end if;

  foreach v_item in array array[70, 85, 95]
  loop
    if v_item <= v_threshold then
      v_advice := case v_item
        when 70 then 'Controlla le tabelle più grandi e prepara archiviazione/paginazione di notifiche, chat e storico vecchi.'
        when 85 then 'Esporta un backup, archivia o pulisci lo storico non necessario e valuta paginazione; il piano a pagamento solo se serve davvero.'
        else 'Intervieni subito: backup completo, archiviazione/pulizia dello storico e valutazione del piano Supabase prima del blocco.'
      end;
      v_title := '⚠ Memoria database al ' || trim(to_char(v_percent, 'FM999990.0')) || '%';
      v_body := 'Database Supabase a circa ' || (v_status->>'used_mb') || ' MB su ' ||
                (v_status->>'limit_mb') || ' MB di riferimento Free (soglia ' || v_item ||
                '% superata). ' || v_advice ||
                ' Percentuale stimata: il limite reale dipende dal piano attivo.';

      v_inserted_id := null;
      if not coalesce(p_dry_run, false) then
        insert into public.notifications(
          recipient_role, recipient_customer_id, title, body, link_section,
          storage_key, storage_threshold, storage_percent, storage_for_month, read_at
        ) values (
          'admin', null, v_title, v_body, 'backup',
          'storage:' || to_char(v_month, 'YYYY-MM') || ':' || v_item::text,
          v_item, v_percent, v_month,
          case when v_item < v_threshold then now() else null end
        )
        on conflict(storage_key) where storage_key is not null do nothing
        returning id into v_inserted_id;
        if v_inserted_id is not null and v_item = v_threshold then
          v_created := v_created + 1;
        end if;
      end if;

      v_items := v_items || jsonb_build_array(jsonb_build_object(
        'threshold', v_item,
        'key', 'storage:' || to_char(v_month, 'YYYY-MM') || ':' || v_item::text,
        'notification_created', v_inserted_id is not null,
        'notification_id', v_inserted_id,
        'unread', v_item = v_threshold
      ));
    end if;
  end loop;

  return jsonb_build_object(
    'dry_run', coalesce(p_dry_run, false),
    'month', v_month,
    'status', v_status,
    'notifications_created', v_created,
    'items', v_items
  );
end $$;
revoke all on function public.check_database_storage_alerts(timestamptz,boolean,bigint)
  from public, anon, authenticated;

-- Wrapper giornaliero: pg_cron chiama ogni ora, agisce solo alle 08:00
-- Europe/Rome (ora solare/legale gestita da Postgres).
create or replace function public.run_daily_database_storage_check(
  p_now timestamptz default now()
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_local timestamp := p_now at time zone 'Europe/Rome';
begin
  if extract(hour from v_local)::int <> 8 then
    return jsonb_build_object('skipped', true, 'reason', 'Controllo giornaliero alle 08:00 Europe/Rome');
  end if;
  return public.check_database_storage_alerts(p_now, false, 524288000);
end $$;
revoke all on function public.run_daily_database_storage_check(timestamptz)
  from public, anon, authenticated;

-- Test sicuro solo admin: anteprima senza scrivere nulla.
create or replace function public.admin_test_database_storage_alerts(
  p_dry_run boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
begin
  if not public.is_admin() then
    raise exception 'Solo amministratore';
  end if;
  return public.check_database_storage_alerts(now(), coalesce(p_dry_run, true), 524288000);
end $$;
revoke all on function public.admin_test_database_storage_alerts(boolean)
  from public, anon;
grant execute on function public.admin_test_database_storage_alerts(boolean)
  to authenticated;

do $$
declare existing_job_id bigint;
begin
  select jobid into existing_job_id from cron.job
   where jobname = 'menja-database-storage-daily' limit 1;
  if existing_job_id is not null then
    perform cron.unschedule(existing_job_id);
  end if;
  perform cron.schedule(
    'menja-database-storage-daily',
    '0 * * * *',
    'select public.run_daily_database_storage_check(now());'
  );
exception when others then
  raise notice 'pg_cron non configurato automaticamente (%). Abilita pg_cron in Supabase e riesegui la migrazione.', sqlerrm;
end $$;

-- Controllo immediato all'attivazione: se una soglia è già superata,
-- Massimo riceve subito l'avviso del mese, senza duplicati.
select public.check_database_storage_alerts(now(), false, 524288000);

commit;
