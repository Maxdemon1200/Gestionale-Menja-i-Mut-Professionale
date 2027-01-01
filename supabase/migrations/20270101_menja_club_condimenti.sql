-- Menja i Mut — Menu condimenti riservato ai soci Menja Club attivi.
-- Idempotente. Foto caricate in bucket Storage privato (free tier), URL firmati lato app.

create or replace function public.is_active_menja_club_member()
returns boolean
language sql stable security definer set search_path = public as $$
  select exists(
    select 1
    from public.profiles p
    join public.customers c on c.id = p.customer_id
    join public.menja_club_memberships m on m.customer_id = c.id
    where p.id = auth.uid()
      and p.role = 'cliente'
      and p.approved = true
      and p.customer_type = 'privato'
      and c.type = 'privato'
      and c.active = true
      and m.status = 'active'
      and (m.expires_at is null or m.expires_at > now())
  )
$$;

create table if not exists public.menja_club_toppings (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 1 and 120),
  description text check (description is null or char_length(description) <= 600),
  ingredients text,
  preparation text,
  prep_minutes int check (prep_minutes is null or prep_minutes between 1 and 240),
  difficulty text not null default 'Facile' check (difficulty in ('Facile','Media','Difficile')),
  category text not null default 'Classiche'
    check (category in ('Classiche','Sarde','Vegetariane','Piccanti','Premium','Dolci','Altre')),
  image_url text check (image_url is null or image_url ~* '^https?://'),
  image_path text,
  active boolean not null default true,
  sort_order int not null default 0,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_menja_club_toppings_active_order
  on public.menja_club_toppings(active, sort_order, name);

create or replace function public.touch_menja_club_topping()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.updated_at := now();
  if tg_op = 'INSERT' and new.created_by is null then
    new.created_by := auth.uid();
  end if;
  return new;
end $$;

drop trigger if exists trg_touch_menja_club_topping on public.menja_club_toppings;
create trigger trg_touch_menja_club_topping
before insert or update on public.menja_club_toppings
for each row execute function public.touch_menja_club_topping();

alter table public.menja_club_toppings enable row level security;

drop policy if exists menja_club_toppings_admin_all on public.menja_club_toppings;
create policy menja_club_toppings_admin_all on public.menja_club_toppings
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists menja_club_toppings_active_member_read on public.menja_club_toppings;
create policy menja_club_toppings_active_member_read on public.menja_club_toppings
  for select using (active = true and public.is_active_menja_club_member());

revoke all on table public.menja_club_toppings from public, anon;
grant select, insert, update, delete on table public.menja_club_toppings to authenticated;

revoke all on function public.is_active_menja_club_member() from public, anon;
grant execute on function public.is_active_menja_club_member() to authenticated;
revoke all on function public.touch_menja_club_topping() from public, anon, authenticated;

-- Bucket privato per le foto: niente URL pubblici permanenti.
-- L'app genera URL firmati temporanei; le policy sotto decidono chi può leggerli.
do $$
begin
  if exists(select 1 from information_schema.schemata where schema_name='storage')
     and exists(select 1 from information_schema.tables where table_schema='storage' and table_name='buckets') then
    insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
    values('menja-club-toppings','menja-club-toppings',false,5242880,array['image/jpeg','image/png','image/webp'])
    on conflict(id) do update set public=false,file_size_limit=5242880,
      allowed_mime_types=array['image/jpeg','image/png','image/webp'];
  end if;

  if exists(select 1 from information_schema.tables where table_schema='storage' and table_name='objects') then
    execute 'drop policy if exists menja_club_topping_images_admin_all on storage.objects';
    execute 'create policy menja_club_topping_images_admin_all on storage.objects for all to authenticated using (bucket_id=''menja-club-toppings'' and public.is_admin()) with check (bucket_id=''menja-club-toppings'' and public.is_admin())';
    execute 'drop policy if exists menja_club_topping_images_member_read on storage.objects';
    execute 'create policy menja_club_topping_images_member_read on storage.objects for select to authenticated using (bucket_id=''menja-club-toppings'' and public.is_active_menja_club_member() and exists(select 1 from public.menja_club_toppings t where t.active=true and t.image_path=storage.objects.name))';
  end if;
end $$;

do $$ begin
  begin alter publication supabase_realtime add table public.menja_club_toppings;
  exception when duplicate_object then null; end;
end $$;
