-- Gestionale Menja i Mut — ordine minimo privati: 2 basi (aziende: 50, invariato)
-- Idempotente. Controllo anti-bypass sul TOTALE dell'ordine (somma delle righe),
-- differito a fine transazione: un ordine multi-prodotto 1+1 in una sola
-- transazione è valido, un totale finale sotto il minimo viene rifiutato e
-- l'intera transazione (anche create_order_atomic) va in rollback.
-- Gli ordini annullati e gli ordini ancora senza righe non vengono bloccati
-- (l'app crea ordine e riga in due richieste separate nel percorso fallback:
-- è l'inserimento della riga sotto minimo a essere rifiutato).
begin;

create or replace function public.validate_order_minimum_total()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  oid uuid;
  ctype text;
  ostatus text;
  total_qty int;
  minimum_qty int;
begin
  if tg_table_name = 'orders' then
    oid := new.id;
  elsif tg_op = 'DELETE' then
    oid := old.order_id;
  else
    oid := new.order_id;
  end if;

  select c.type, o.status into ctype, ostatus
    from public.orders o
    join public.customers c on c.id = o.customer_id
   where o.id = oid;
  if ctype is null then
    -- Ordine eliminato (cascade) o cliente inesistente: niente da validare.
    return coalesce(new, old);
  end if;
  if ostatus = 'annullato' then
    return coalesce(new, old);
  end if;

  select coalesce(sum(quantity), 0) into total_qty
    from public.order_items
   where order_id = oid;

  minimum_qty := case when ctype = 'azienda' then 50 else 2 end;
  if total_qty > 0 and total_qty < minimum_qty then
    if ctype = 'azienda' then
      raise exception 'Ordine minimo aziende: 50 basi';
    else
      raise exception 'Ordine minimo privati: 2 basi. Non è possibile ordinare 1 sola base.';
    end if;
  end if;
  return coalesce(new, old);
end $$;
revoke all on function public.validate_order_minimum_total() from public, anon, authenticated;

drop trigger if exists trg_validate_order_minimum_items on public.order_items;
create constraint trigger trg_validate_order_minimum_items
  after insert or update or delete on public.order_items
  deferrable initially deferred
  for each row execute function public.validate_order_minimum_total();

drop trigger if exists trg_validate_order_minimum_order_insert on public.orders;
create constraint trigger trg_validate_order_minimum_order_insert
  after insert on public.orders
  deferrable initially deferred
  for each row execute function public.validate_order_minimum_total();

-- Cambio cliente o riattivazione di un ordine annullato: rivalida il totale.
-- I normali cambi di stato di ordini storici non vengono bloccati.
drop trigger if exists trg_validate_order_minimum_order_update on public.orders;
create constraint trigger trg_validate_order_minimum_order_update
  after update on public.orders
  deferrable initially deferred
  for each row
  when (old.customer_id is distinct from new.customer_id
        or (old.status = 'annullato' and new.status <> 'annullato'))
  execute function public.validate_order_minimum_total();

commit;
