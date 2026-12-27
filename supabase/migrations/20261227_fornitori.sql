-- Gestionale Menja i Mut — area Fornitori completa
-- Idempotente: può essere rieseguita. Non cancella dati esistenti.
-- Crea i fornitori dai nomi già presenti negli ingredienti e li collega.
begin;

create table if not exists public.suppliers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  contact_name text,
  phone text,
  whatsapp text,
  email text,
  website text,
  address text,
  city text,
  postal_code text,
  province text,
  vat_number text,
  fiscal_code text,
  sdi_code text,
  pec text,
  iban text,
  payment_notes text,
  delivery_times text,
  minimum_order numeric(12,2),
  notes text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint suppliers_name_not_blank check (length(trim(name)) > 0),
  constraint suppliers_minimum_order_nonnegative
    check (minimum_order is null or minimum_order >= 0)
);

-- Colonne aggiuntive se la tabella esisteva già in una forma parziale.
alter table public.suppliers
  add column if not exists contact_name text,
  add column if not exists phone text,
  add column if not exists whatsapp text,
  add column if not exists email text,
  add column if not exists website text,
  add column if not exists address text,
  add column if not exists city text,
  add column if not exists postal_code text,
  add column if not exists province text,
  add column if not exists vat_number text,
  add column if not exists fiscal_code text,
  add column if not exists sdi_code text,
  add column if not exists pec text,
  add column if not exists iban text,
  add column if not exists payment_notes text,
  add column if not exists delivery_times text,
  add column if not exists minimum_order numeric(12,2),
  add column if not exists notes text,
  add column if not exists active boolean not null default true,
  add column if not exists created_at timestamptz not null default now(),
  add column if not exists updated_at timestamptz not null default now();

alter table public.ingredients
  add column if not exists supplier_id uuid references public.suppliers(id) on delete set null;

create index if not exists idx_suppliers_name on public.suppliers(lower(trim(name)));
create index if not exists idx_suppliers_active_name on public.suppliers(active, lower(trim(name)));
create index if not exists idx_ingredients_supplier_id on public.ingredients(supplier_id);

-- Nome fornitore univoco senza distinzione maiuscole/spazi, solo se i dati
-- esistenti non contengono già duplicati da verificare manualmente.
do $$
begin
  if not exists (
    select 1 from public.suppliers
    group by lower(trim(name)) having count(*) > 1
  ) then
    create unique index if not exists uq_suppliers_name_normalized
      on public.suppliers(lower(trim(name)));
  else
    raise notice 'Fornitori con nome duplicato: indice unico non creato, verificare manualmente.';
  end if;
end $$;

alter table public.suppliers enable row level security;
drop policy if exists suppliers_admin on public.suppliers;
create policy suppliers_admin on public.suppliers
  for all using (public.is_admin()) with check (public.is_admin());
-- Nessuna policy cliente: dati fornitori, IBAN e contatti sono solo admin.

create or replace function public.set_suppliers_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.name := trim(new.name);
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists trg_suppliers_updated_at on public.suppliers;
create trigger trg_suppliers_updated_at
before insert or update on public.suppliers
for each row execute function public.set_suppliers_updated_at();

-- Se il fornitore viene rinominato, il nome leggibile sugli ingredienti
-- collegati resta allineato. Il collegamento supplier_id non cambia.
create or replace function public.sync_ingredient_supplier_name()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.name is distinct from old.name then
    update public.ingredients
    set supplier = new.name
    where supplier_id = new.id;
  end if;
  return new;
end $$;

drop trigger if exists trg_sync_ingredient_supplier_name on public.suppliers;
create trigger trg_sync_ingredient_supplier_name
after update of name on public.suppliers
for each row execute function public.sync_ingredient_supplier_name();

revoke all on function public.set_suppliers_updated_at() from public, anon, authenticated;
revoke all on function public.sync_ingredient_supplier_name() from public, anon, authenticated;

-- Popola l'anagrafica dai nomi fornitore già scritti negli ingredienti.
insert into public.suppliers(name)
select distinct trim(i.supplier)
from public.ingredients i
where nullif(trim(coalesce(i.supplier, '')), '') is not null
  and not exists (
    select 1 from public.suppliers s
    where lower(trim(s.name)) = lower(trim(i.supplier))
  );

-- Collega gli ingredienti esistenti senza perdere il nome già salvato.
update public.ingredients i
set supplier_id = s.id,
    supplier = s.name
from public.suppliers s
where i.supplier_id is null
  and nullif(trim(coalesce(i.supplier, '')), '') is not null
  and lower(trim(s.name)) = lower(trim(i.supplier));

commit;
