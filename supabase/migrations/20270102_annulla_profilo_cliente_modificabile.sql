-- Menja i Mut — annullamento profilo cliente modificabile.
-- Ripristina il profilo cliente in sola lettura: elimina la RPC di
-- aggiornamento e ribadisce le policy precedenti (con ruolo authenticated
-- esplicito). Non modifica né cancella dati clienti, profili o colonne.
-- Idempotente; da eseguire una volta su database esistente dopo
-- 20270102_profilo_cliente_modificabile.sql.

begin;

-- Nessun cliente deve più poter aggiornare il profilo tramite RPC.
do $$
begin
  if to_regprocedure('public.update_my_customer_profile(text,text,text,text,text,text,text,text,text)') is not null then
    revoke all on function public.update_my_customer_profile(text,text,text,text,text,text,text,text,text)
      from public, anon, authenticated;
  end if;
end $$;

drop function if exists public.update_my_customer_profile(text,text,text,text,text,text,text,text,text);

-- Policy precedenti: cliente in sola lettura su proprio profilo/scheda,
-- amministratore con accesso completo. Il ruolo authenticated è esplicito
-- per non allargare l'accesso rispetto alla versione annullata.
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
