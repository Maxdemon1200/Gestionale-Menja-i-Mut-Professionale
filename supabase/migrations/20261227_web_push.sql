-- Gestionale Menja i Mut — Web Push reali ad app chiusa
-- Idempotente. Non contiene chiavi private o segreti.
-- Prima/dopo questa migrazione: deployare Edge Function send-push e inserire
-- nei secrets Supabase VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT,
-- PUSH_WEBHOOK_SECRET. In Vault servono push_function_url e push_webhook_secret.
begin;

create extension if not exists pg_net with schema extensions;

create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  endpoint text unique not null,
  subscription jsonb not null,
  created_at timestamptz not null default now()
);
alter table public.push_subscriptions
  add column if not exists customer_id uuid references public.customers(id) on delete set null,
  add column if not exists user_agent text,
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists last_success_at timestamptz;

create index if not exists idx_push_subscriptions_profile
  on public.push_subscriptions(profile_id);
create index if not exists idx_push_subscriptions_customer
  on public.push_subscriptions(customer_id);

alter table public.push_subscriptions enable row level security;
drop policy if exists push_own on public.push_subscriptions;
create policy push_own on public.push_subscriptions for all
  using (profile_id = auth.uid())
  with check (profile_id = auth.uid());

-- Collega in modo sicuro la subscription del dispositivo all'account corrente.
-- Serve anche quando sullo stesso telefono si cambia account: l'endpoint viene
-- riassegnato solo all'utente autenticato che dimostra di possederlo dal browser.
create or replace function public.claim_push_subscription(
  p_endpoint text,
  p_subscription jsonb,
  p_user_agent text default null
)
returns public.push_subscriptions
language plpgsql
security definer
set search_path = public
as $$
declare
  profile_row public.profiles;
  result public.push_subscriptions;
begin
  if auth.uid() is null then raise exception 'Accesso richiesto'; end if;
  if p_endpoint is null or p_endpoint !~ '^https://' or length(p_endpoint) > 2000 then
    raise exception 'Endpoint push non valido';
  end if;
  if p_subscription is null
     or p_subscription->>'endpoint' is distinct from p_endpoint
     or coalesce(p_subscription->'keys'->>'p256dh','') = ''
     or coalesce(p_subscription->'keys'->>'auth','') = '' then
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

-- Nuova registrazione: avvisa l'admin in-app e, tramite trigger sotto, via push.
create or replace function public.notify_admin_new_registration()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.role = 'cliente' and coalesce(new.approved,false) = false then
    insert into public.notifications(recipient_role, recipient_customer_id, title, body, link_section)
    values(
      'admin', null, 'Nuova registrazione da approvare',
      coalesce(nullif(new.full_name,''), new.email) || ' si è registrato.',
      'approvals'
    );
  end if;
  return new;
end $$;
drop trigger if exists trg_notify_admin_new_registration on public.profiles;
create trigger trg_notify_admin_new_registration
after insert on public.profiles
for each row execute function public.notify_admin_new_registration();
revoke all on function public.notify_admin_new_registration() from public, anon, authenticated;

-- Ogni notifica in-app (nuovo ordine, chat, approvazione account, cambio stato,
-- nuova registrazione) chiama l'Edge Function. URL e segreto stanno in Vault,
-- mai nel repository. Se Vault non è ancora configurato, la notifica in-app
-- viene comunque salvata e la push semplicemente non parte.
create or replace function public.dispatch_push_notification()
returns trigger
language plpgsql
security definer
set search_path = public, extensions, vault, net
as $$
declare
  function_url text;
  webhook_secret text;
begin
  begin
    select decrypted_secret into function_url
    from vault.decrypted_secrets where name = 'push_function_url';
    select decrypted_secret into webhook_secret
    from vault.decrypted_secrets where name = 'push_webhook_secret';

    if function_url is null or webhook_secret is null then
      return new;
    end if;

    perform net.http_post(
      url := function_url,
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-push-webhook-secret', webhook_secret
      ),
      body := jsonb_build_object('notification_id', new.id),
      timeout_milliseconds := 5000
    );
  exception when others then
    -- La push non deve mai bloccare ordini, chat o approvazioni.
    return new;
  end;
  return new;
end $$;
drop trigger if exists trg_dispatch_push_notification on public.notifications;
create trigger trg_dispatch_push_notification
after insert on public.notifications
for each row execute function public.dispatch_push_notification();
revoke all on function public.dispatch_push_notification() from public, anon, authenticated;

commit;
