-- Menja i Mut — HACCP / Controllo ASL
-- Fascicolo aziendale e archivio documenti esterni, solo amministratore.
-- Idempotente. Non cancella e non modifica dati operativi esistenti.
-- I file stanno in bucket Storage privato; l'app usa URL firmati temporanei.

create table if not exists public.haccp_company_profile (
  id int primary key check (id = 1),
  legal_name text,
  trade_name text not null default 'Menja i Mut — Pizza Lab',
  address text,
  city text,
  postal_code text,
  province text,
  vat_number text,
  fiscal_code text,
  phone text,
  email text,
  pec text,
  responsible_name text,
  responsible_role text,
  activity_description text,
  registration_type text,
  registration_number text,
  registration_date date,
  notes text,
  updated_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

insert into public.haccp_company_profile(id, trade_name, city, province, activity_description)
values (1, 'Menja i Mut — Pizza Lab', 'Alghero', 'SS', 'Produzione e vendita di basi pizza precotte')
on conflict (id) do nothing;

create table if not exists public.haccp_documents (
  id uuid primary key default gen_random_uuid(),
  category text not null check (category in (
    'manuale_autocontrollo','scia_registrazione','planimetria','formazione',
    'schede_tecniche','conformita_imballaggi','schede_sicurezza','tarature',
    'manutenzione','analisi','controllo_infestanti','rifiuti','contratti_fornitori',
    'etichette_approvate','procedure_richiamo','verbali_asl','altro'
  )),
  title text not null check (char_length(trim(title)) between 1 and 180),
  description text,
  issuer text,
  document_date date,
  expiry_date date,
  file_path text,
  file_name text,
  mime_type text,
  file_size bigint check (file_size is null or file_size >= 0),
  external_url text check (external_url is null or external_url ~* '^https?://'),
  notes text,
  active boolean not null default true,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (expiry_date is null or document_date is null or expiry_date >= document_date)
);

create index if not exists idx_haccp_documents_category_expiry
  on public.haccp_documents(active, category, expiry_date, document_date desc);
create index if not exists idx_haccp_documents_created
  on public.haccp_documents(created_at desc);

create or replace function public.touch_haccp_asl_record()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.updated_at := now();
  if tg_table_name = 'haccp_documents' and tg_op = 'INSERT' and new.created_by is null then
    new.created_by := auth.uid();
  end if;
  if tg_table_name = 'haccp_company_profile' then
    new.updated_by := auth.uid();
  end if;
  return new;
end $$;

drop trigger if exists trg_touch_haccp_company_profile on public.haccp_company_profile;
create trigger trg_touch_haccp_company_profile
before insert or update on public.haccp_company_profile
for each row execute function public.touch_haccp_asl_record();

drop trigger if exists trg_touch_haccp_documents on public.haccp_documents;
create trigger trg_touch_haccp_documents
before insert or update on public.haccp_documents
for each row execute function public.touch_haccp_asl_record();

alter table public.haccp_company_profile enable row level security;
alter table public.haccp_documents enable row level security;

drop policy if exists haccp_company_profile_admin_all on public.haccp_company_profile;
create policy haccp_company_profile_admin_all on public.haccp_company_profile
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists haccp_documents_admin_all on public.haccp_documents;
create policy haccp_documents_admin_all on public.haccp_documents
  for all using (public.is_admin()) with check (public.is_admin());

revoke all on table public.haccp_company_profile from public, anon;
revoke all on table public.haccp_documents from public, anon;
grant select, insert, update, delete on table public.haccp_company_profile to authenticated;
grant select, insert, update, delete on table public.haccp_documents to authenticated;
revoke all on function public.touch_haccp_asl_record() from public, anon, authenticated;

-- Bucket privato documenti ASL: PDF e immagini, massimo 20 MB per file.
do $$
begin
  if exists(select 1 from information_schema.schemata where schema_name='storage')
     and exists(select 1 from information_schema.tables where table_schema='storage' and table_name='buckets') then
    insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
    values('haccp-documents','haccp-documents',false,20971520,
      array['application/pdf','image/jpeg','image/png','image/webp'])
    on conflict(id) do update set public=false,file_size_limit=20971520,
      allowed_mime_types=array['application/pdf','image/jpeg','image/png','image/webp'];
  end if;

  if exists(select 1 from information_schema.tables where table_schema='storage' and table_name='objects') then
    execute 'drop policy if exists haccp_documents_storage_admin_all on storage.objects';
    execute 'create policy haccp_documents_storage_admin_all on storage.objects for all to authenticated using (bucket_id=''haccp-documents'' and public.is_admin()) with check (bucket_id=''haccp-documents'' and public.is_admin())';
  end if;
end $$;

do $$ begin
  begin alter publication supabase_realtime add table public.haccp_company_profile;
  exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.haccp_documents;
  exception when duplicate_object then null; end;
end $$;
