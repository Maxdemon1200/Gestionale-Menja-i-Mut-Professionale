-- Menja i Mut: calcolatore impasto in Produzione + blend farine in percentuale.
-- Pasta di riporto non usata (sempre 0); i grassi del calcolo sono olio.
-- Idempotente. Eseguire una volta in Supabase SQL Editor.
begin;

alter table public.productions
  add column if not exists dough_calculation jsonb;

comment on column public.productions.dough_calculation is
  'Parametri e risultati calcolatore impasto della produzione: {enabled,params,outputs,blend,roles,roleSelected}. Blend = percentuali farine selezionate (totale 100).';

create table if not exists public.product_dough_settings (
  product_id uuid primary key references public.products(id) on delete cascade,
  settings jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id) on delete set null
);

alter table public.product_dough_settings enable row level security;

drop policy if exists product_dough_settings_admin on public.product_dough_settings;
create policy product_dough_settings_admin on public.product_dough_settings
  for all using (public.is_admin()) with check (public.is_admin());

commit;
