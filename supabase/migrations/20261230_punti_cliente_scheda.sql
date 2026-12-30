-- Gestionale Menja i Mut — aggiornamento punti dalla scheda cliente (30/12/2026)
-- RPC atomica admin: aggiungi / togli / imposta saldo, motivo obbligatorio,
-- chiave anti-doppio (idempotency_key univoca sui movimenti Fidelity).
-- Solo clienti privati: le aziende vengono rifiutate lato server.
-- Idempotente: può essere rieseguita. Non cancella dati.
-- Eseguire in Supabase Dashboard > SQL Editor (dopo la migrazione Fidelity privati).
begin;

create or replace function public.admin_update_fidelity_points(
  p_customer_id uuid,
  p_mode text,
  p_points int,
  p_reason text,
  p_idempotency_key text
)
returns public.fidelity_transactions
language plpgsql security definer set search_path = public as $$
declare
  tx public.fidelity_transactions;
  account public.fidelity_accounts;
  delta int;
  new_balance int;
  ctype text;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_mode not in ('add','subtract','set') then raise exception 'Operazione punti non valida'; end if;
  if p_points is null or p_points < 0 or p_points > 100000 then raise exception 'Quantità punti non valida'; end if;
  if p_mode <> 'set' and p_points = 0 then raise exception 'Quantità punti non valida'; end if;
  if nullif(trim(coalesce(p_reason,'')),'') is null then raise exception 'Motivo obbligatorio'; end if;
  if nullif(trim(coalesce(p_idempotency_key,'')),'') is null then raise exception 'Chiave anti-doppio mancante'; end if;

  select type into ctype from public.customers where id = p_customer_id;
  if ctype is distinct from 'privato' then
    raise exception 'Fidelity disponibile solo per clienti privati';
  end if;

  -- Anti-doppio: stessa chiave già registrata = restituisci il movimento esistente.
  select * into tx from public.fidelity_transactions where idempotency_key = p_idempotency_key;
  if tx.id is not null then
    if tx.customer_id <> p_customer_id then raise exception 'Chiave anti-doppio già usata per un altro cliente'; end if;
    return tx;
  end if;

  perform public.expire_fidelity_points_internal(p_customer_id);
  account := public.fidelity_ensure_account(p_customer_id); -- blocca la riga account

  -- Ricontrollo dopo il blocco (doppio invio concorrente).
  select * into tx from public.fidelity_transactions where idempotency_key = p_idempotency_key;
  if tx.id is not null then return tx; end if;

  delta := case p_mode
    when 'add' then p_points
    when 'subtract' then -p_points
    else p_points - account.points_balance
  end;
  if delta = 0 then raise exception 'Il saldo è già % punti', account.points_balance; end if;
  if account.points_balance + delta < 0 then raise exception 'Punti insufficienti'; end if;

  if delta > 0 then
    tx := public.fidelity_add_points(
      p_customer_id, delta, 'manual_add', trim(p_reason), null,
      p_idempotency_key, auth.uid()
    );
  else
    new_balance := public.fidelity_consume_points(p_customer_id, abs(delta));
    insert into public.fidelity_transactions(
      customer_id, type, points, balance_after, reason, idempotency_key, created_by
    ) values (
      p_customer_id, 'manual_subtract', delta, new_balance, trim(p_reason),
      p_idempotency_key, auth.uid()
    )
    on conflict (idempotency_key) do nothing
    returning * into tx;
    if tx.id is null then
      select * into tx from public.fidelity_transactions where idempotency_key = p_idempotency_key;
      return tx;
    end if;
  end if;

  insert into public.notifications(recipient_role, recipient_customer_id, title, body, link_section)
  values ('cliente', p_customer_id, 'Punti Fidelity aggiornati',
          'Il tuo saldo Fidelity è ora di ' || tx.balance_after || ' punti. ' || trim(p_reason),
          'fidelity');
  return tx;
end $$;

revoke all on function public.admin_update_fidelity_points(uuid,text,int,text,text) from public;
revoke all on function public.admin_update_fidelity_points(uuid,text,int,text,text) from anon;
grant execute on function public.admin_update_fidelity_points(uuid,text,int,text,text) to authenticated;

commit;
