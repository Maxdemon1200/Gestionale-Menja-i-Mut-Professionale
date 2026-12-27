-- Gestionale Menja i Mut — promemoria admin il giorno prima degli ordini
-- Idempotente, gratuito: pg_cron controlla ogni 15 minuti; la notifica inserita
-- in public.notifications attiva il trigger Web Push già esistente.
-- Nessun segreto in questo file: riusa Vault/Edge Function send-push esistenti.
begin;

create extension if not exists pg_cron;

create table if not exists public.order_reminder_settings (
  id int primary key check (id = 1),
  enabled boolean not null default true,
  reminder_time time not null default time '18:00',
  timezone text not null default 'Europe/Rome' check (timezone = 'Europe/Rome'),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id) on delete set null
);
insert into public.order_reminder_settings(id,enabled,reminder_time,timezone)
values(1,true,time '18:00','Europe/Rome')
on conflict(id) do nothing;

alter table public.order_reminder_settings enable row level security;
drop policy if exists order_reminder_settings_admin on public.order_reminder_settings;
create policy order_reminder_settings_admin on public.order_reminder_settings
  for all using (public.is_admin()) with check (public.is_admin());

alter table public.notifications
  add column if not exists reminder_key text,
  add column if not exists reminder_order_id uuid references public.orders(id) on delete cascade,
  add column if not exists reminder_for_date date;
create unique index if not exists uq_notifications_reminder_key
  on public.notifications(reminder_key) where reminder_key is not null;
create index if not exists idx_notifications_reminder_order
  on public.notifications(reminder_order_id, reminder_for_date);

create or replace function public.create_tomorrow_order_reminders(p_now timestamptz default now())
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  settings public.order_reminder_settings;
  local_now timestamp;
  target_date date;
  inserted_count int := 0;
begin
  select * into settings from public.order_reminder_settings where id = 1;
  if settings.id is null or not settings.enabled then return 0; end if;

  -- Conversione esplicita Europe/Rome: gestisce automaticamente CET/CEST e DST.
  local_now := p_now at time zone settings.timezone;
  if local_now::time < settings.reminder_time then return 0; end if;
  target_date := local_now::date + 1;

  with due as (
    select
      o.id, o.customer_id, o.fulfillment, o.requested_date, o.status, o.total,
      c.name as customer_name,
      coalesce(sum(oi.quantity),0)::int as bases
    from public.orders o
    join public.customers c on c.id = o.customer_id
    left join public.order_items oi on oi.order_id = o.id
    where o.requested_date = target_date
      and o.status not in ('annullato','consegnato','ritirato')
    group by o.id, o.customer_id, o.fulfillment, o.requested_date, o.status, o.total, c.name
  ), ins as (
    insert into public.notifications(
      recipient_role, recipient_customer_id, title, body, link_section,
      reminder_key, reminder_order_id, reminder_for_date
    )
    select
      'admin', null,
      'Domani: ' || (case when due.fulfillment = 'consegna' then 'consegna' else 'ritiro' end) || ' ' || due.customer_name,
      due.bases || ' basi · ' || (case when due.fulfillment = 'consegna' then 'consegna' else 'ritiro' end) ||
        ' domani ' || to_char(due.requested_date,'DD/MM/YYYY') ||
        ' · totale ' || replace(to_char(due.total,'FM999999990.00'),'.',',') || ' € · stato ' || replace(due.status,'_',' '),
      'orders',
      'order-reminder:' || due.id::text || ':' || due.requested_date::text,
      due.id, due.requested_date
    from due
    on conflict(reminder_key) where reminder_key is not null do nothing
    returning id
  )
  select count(*) into inserted_count from ins;
  return inserted_count;
end $$;
revoke all on function public.create_tomorrow_order_reminders(timestamptz) from public, anon, authenticated;

-- Se l'ordine viene spostato/annullato/completato, rimuovi promemoria non più
-- validi e, se la nuova data è domani e l'orario è già passato, creane uno nuovo.
create or replace function public.refresh_order_reminder_after_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'DELETE' then
    delete from public.notifications where reminder_order_id = old.id;
    return old;
  end if;
  if new.requested_date is distinct from old.requested_date
     or new.status is distinct from old.status
     or new.fulfillment is distinct from old.fulfillment then
    delete from public.notifications
     where reminder_order_id = new.id
       and (new.status in ('annullato','consegnato','ritirato')
            or reminder_for_date is distinct from new.requested_date);
    perform public.create_tomorrow_order_reminders(now());
  end if;
  return new;
end $$;
drop trigger if exists trg_refresh_order_reminder on public.orders;
create trigger trg_refresh_order_reminder
after update of requested_date,status,fulfillment or delete on public.orders
for each row execute function public.refresh_order_reminder_after_change();
revoke all on function public.refresh_order_reminder_after_change() from public, anon, authenticated;

-- Anche un ordine creato dopo l'orario per domani deve generare subito avviso.
create or replace function public.create_order_reminder_after_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.create_tomorrow_order_reminders(now());
  return new;
end $$;
drop trigger if exists trg_create_order_reminder_insert on public.orders;
create trigger trg_create_order_reminder_insert
after insert on public.orders
for each row execute function public.create_order_reminder_after_insert();
revoke all on function public.create_order_reminder_after_insert() from public, anon, authenticated;

-- Cron gratuito Supabase: ogni 15 minuti UTC; la funzione decide in Europe/Rome.
-- Ricrea il job in modo idempotente senza duplicarlo.
do $$
declare existing_job_id bigint;
begin
  select jobid into existing_job_id from cron.job
   where jobname = 'menja-order-reminders-tomorrow' limit 1;
  if existing_job_id is not null then
    perform cron.unschedule(existing_job_id);
  end if;
  perform cron.schedule(
    'menja-order-reminders-tomorrow',
    '*/15 * * * *',
    'select public.create_tomorrow_order_reminders(now());'
  );
exception when others then
  raise notice 'pg_cron non configurato automaticamente (%). Abilita pg_cron in Supabase e riesegui la migrazione.', sqlerrm;
end $$;

-- Controllo immediato: se ora è già oltre l'orario impostato, crea gli avvisi di domani.
select public.create_tomorrow_order_reminders(now());

commit;
