-- Gestionale Menja i Mut — spunta Pagato ordine collegata a fattura/pagamenti
-- Idempotente: può essere rieseguita. Non cancella pagamenti o fatture:
-- l'annullo marca i pagamenti come voided e conserva lo storico.
begin;

alter table public.invoices
  add column if not exists created_from_order_paid boolean not null default false;

alter table public.payments
  add column if not exists order_id uuid references public.orders(id) on delete set null,
  add column if not exists source text not null default 'manual',
  add column if not exists voided_at timestamptz,
  add column if not exists void_reason text,
  add column if not exists created_by uuid references public.profiles(id) on delete set null;

-- Collega allo storico ordine i pagamenti già registrati su fatture ordine.
update public.payments p
set order_id = i.order_id
from public.invoices i
where p.invoice_id = i.id
  and p.order_id is null
  and i.order_id is not null;

create index if not exists idx_payments_order_active
  on public.payments(order_id, paid_at desc)
  where voided_at is null;
create index if not exists idx_payments_invoice_active
  on public.payments(invoice_id, paid_at desc)
  where voided_at is null;
create index if not exists idx_invoices_order_status
  on public.invoices(order_id, status);

-- Una sola fattura per ordine se i dati esistenti sono puliti. Se esistono
-- duplicati storici, la RPC li gestisce comunque senza bloccare la migrazione.
do $$ begin
  if not exists (
    select 1 from public.invoices
    where order_id is not null
    group by order_id having count(*) > 1
  ) then
    create unique index if not exists uq_invoices_order
      on public.invoices(order_id) where order_id is not null;
  else
    raise notice 'Fatture duplicate per ordine: indice unico non creato, la RPC Pagato gestisce i duplicati.';
  end if;
end $$;

-- Pagamento manuale: conserva order_id/source e non paga fatture annullate.
create or replace function public.register_invoice_payment(
  p_invoice_id uuid,
  p_customer_id uuid,
  p_amount numeric,
  p_method text,
  p_paid_at date,
  p_notes text
)
returns public.payments
language plpgsql
security definer
set search_path = public
as $$
declare
  inv public.invoices;
  result public.payments;
  new_paid numeric;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Importo non valido'; end if;
  if p_invoice_id is not null then
    select * into inv from public.invoices where id = p_invoice_id for update;
    if inv.id is null then raise exception 'Fattura inesistente'; end if;
    if inv.status = 'annullata' then raise exception 'Fattura annullata: pagamento non consentito'; end if;
    if p_customer_id is not null and inv.customer_id is distinct from p_customer_id then
      raise exception 'Il cliente non corrisponde alla fattura';
    end if;
    p_customer_id := inv.customer_id;
    if p_amount > inv.amount - inv.paid_amount then
      raise exception 'Pagamento superiore al residuo';
    end if;
  end if;
  insert into public.payments(
    invoice_id, customer_id, order_id, amount, method, paid_at, notes, source, created_by
  ) values (
    p_invoice_id, p_customer_id, inv.order_id, p_amount,
    nullif(trim(coalesce(p_method,'')),''), coalesce(p_paid_at,current_date),
    nullif(trim(coalesce(p_notes,'')),''), 'manual', auth.uid()
  ) returning * into result;
  if p_invoice_id is not null then
    new_paid := inv.paid_amount + p_amount;
    update public.invoices
    set paid_amount = new_paid,
        status = case when new_paid >= amount then 'pagata' else 'parzialmente_pagata' end
    where id = p_invoice_id;
  end if;
  return result;
end $$;
revoke all on function public.register_invoice_payment(uuid,uuid,numeric,text,date,text) from public, anon;
grant execute on function public.register_invoice_payment(uuid,uuid,numeric,text,date,text) to authenticated;

create or replace function public.set_order_paid(
  p_order_id uuid,
  p_paid boolean,
  p_method text default 'Contanti',
  p_paid_at date default current_date,
  p_note text default null,
  p_force_void_all boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  ord public.orders;
  inv public.invoices;
  invoice_count int := 0;
  active_invoice_count int := 0;
  total_due numeric := 0;
  total_paid numeric := 0;
  residual numeric := 0;
  amount_to_pay numeric := 0;
  changed boolean := false;
  voided_count int := 0;
  checkbox_payment_count int := 0;
  result_status text;
begin
  if not public.is_admin() then
    raise exception 'Solo amministratore può modificare lo stato Pagato';
  end if;
  if p_paid is null then raise exception 'Stato Pagato mancante'; end if;

  select * into ord from public.orders where id = p_order_id for update;
  if ord.id is null then raise exception 'Ordine inesistente'; end if;
  if ord.status = 'annullato' and p_paid then
    raise exception 'Un ordine annullato non può essere segnato pagato';
  end if;

  -- Blocca fatture collegate per evitare doppi pagamenti concorrenti.
  perform 1 from public.invoices where order_id = ord.id for update;
  select count(*) into invoice_count from public.invoices where order_id = ord.id;
  select count(*) into active_invoice_count
  from public.invoices where order_id = ord.id and status <> 'annullata';

  if p_paid then
    if active_invoice_count = 0 then
      -- Riattiva l'ultima fattura annullata se esiste, altrimenti creane una.
      select * into inv
      from public.invoices
      where order_id = ord.id
      order by created_at desc
      limit 1
      for update;
      if inv.id is not null then
        update public.invoices
        set customer_id = ord.customer_id,
            amount = greatest(amount, ord.total),
            paid_amount = 0,
            status = 'da_pagare',
            issue_date = coalesce(issue_date, coalesce(p_paid_at,current_date)),
            due_date = coalesce(due_date, coalesce(p_paid_at,current_date)),
            notes = coalesce(nullif(trim(coalesce(notes,'')),''),
                             'Fattura ordine riattivata dalla spunta Pagato')
        where id = inv.id
        returning * into inv;
      else
        insert into public.invoices(
          customer_id, order_id, number, issue_date, due_date, amount,
          paid_amount, status, notes, created_from_order_paid
        ) values (
          ord.customer_id, ord.id, '', coalesce(p_paid_at,current_date),
          coalesce(p_paid_at,current_date), ord.total, 0, 'da_pagare',
          'Creata automaticamente dalla spunta Pagato ordine', true
        ) returning * into inv;
      end if;
      active_invoice_count := 1;
      changed := true;
    end if;

    select coalesce(sum(amount),0), coalesce(sum(paid_amount),0)
    into total_due, total_paid
    from public.invoices
    where order_id = ord.id and status <> 'annullata';

    -- Se la fattura è inferiore al totale ordine, allineala prima del saldo.
    if total_due < ord.total then
      select * into inv
      from public.invoices
      where order_id = ord.id and status <> 'annullata'
      order by created_at asc
      limit 1
      for update;
      update public.invoices
      set amount = amount + (ord.total - total_due)
      where id = inv.id;
      total_due := ord.total;
      changed := true;
    end if;

    residual := greatest(0, round(total_due - total_paid, 2));

    -- Salda il residuo su ogni fattura attiva, senza duplicare pagamenti già
    -- presenti: un secondo click con residuo zero è un no-op.
    for inv in
      select * from public.invoices
      where order_id = ord.id and status <> 'annullata'
      order by created_at asc
      for update
    loop
      amount_to_pay := greatest(0, round(inv.amount - inv.paid_amount, 2));
      if amount_to_pay > 0 then
        insert into public.payments(
          invoice_id, customer_id, order_id, amount, method, paid_at, notes,
          source, created_by
        ) values (
          inv.id, ord.customer_id, ord.id, amount_to_pay,
          coalesce(nullif(trim(coalesce(p_method,'')),''),'Contanti'),
          coalesce(p_paid_at,current_date),
          coalesce(nullif(trim(coalesce(p_note,'')),''),
                   'Saldo ordine · spunta Pagato'),
          'order_paid_checkbox', auth.uid()
        );
        update public.invoices
        set paid_amount = amount, status = 'pagata'
        where id = inv.id;
        changed := true;
      elsif inv.status <> 'pagata' then
        update public.invoices set status = 'pagata' where id = inv.id;
        changed := true;
      end if;
    end loop;
    result_status := 'paid';
  else
    select count(*) into checkbox_payment_count
    from public.payments p
    join public.invoices i on i.id = p.invoice_id
    where i.order_id = ord.id
      and p.voided_at is null
      and p.source = 'order_paid_checkbox';

    select coalesce(sum(amount),0), coalesce(sum(paid_amount),0)
    into total_due, total_paid
    from public.invoices
    where order_id = ord.id and status <> 'annullata';
    residual := greatest(0, round(total_due - total_paid, 2));

    -- Togliendo la spunta:
    -- - se il saldo era stato creato dalla spunta, annulla solo quel saldo e
    --   ripristina eventuale pagamento parziale precedente;
    -- - se era pagato manualmente, o l'admin forza l'annullo da parziale,
    --   annulla tutti i pagamenti attivi collegati.
    -- I pagamenti restano nello storico con voided_at/void_reason.
    if checkbox_payment_count > 0 and not coalesce(p_force_void_all,false) then
      update public.payments p
      set voided_at = now(),
          void_reason = coalesce(nullif(trim(coalesce(p_note,'')),''),
                                 'Spunta Pagato rimossa')
      from public.invoices i
      where p.invoice_id = i.id
        and i.order_id = ord.id
        and p.voided_at is null
        and p.source = 'order_paid_checkbox';
      get diagnostics voided_count = row_count;
    elsif total_paid > 0 then
      update public.payments p
      set voided_at = now(),
          void_reason = coalesce(nullif(trim(coalesce(p_note,'')),''),
                                 'Pagamento ordine annullato dall’amministratore')
      from public.invoices i
      where p.invoice_id = i.id
        and i.order_id = ord.id
        and p.voided_at is null;
      get diagnostics voided_count = row_count;
    end if;
    changed := voided_count > 0;

    -- Ricalcola ogni fattura dai pagamenti attivi. La fattura creata dalla
    -- spunta e rimasta senza pagamenti viene annullata, non cancellata.
    for inv in
      select * from public.invoices
      where order_id = ord.id and status <> 'annullata'
      order by created_at asc
      for update
    loop
      select coalesce(sum(amount),0) into total_paid
      from public.payments
      where invoice_id = inv.id and voided_at is null;
      total_paid := round(total_paid,2);
      update public.invoices
      set paid_amount = total_paid,
          status = case
            when created_from_order_paid and total_paid <= 0 then 'annullata'
            when total_paid >= amount then 'pagata'
            when total_paid > 0 then 'parzialmente_pagata'
            else 'da_pagare'
          end
      where id = inv.id;
    end loop;

    select coalesce(sum(amount),0), coalesce(sum(paid_amount),0)
    into total_due, total_paid
    from public.invoices
    where order_id = ord.id and status <> 'annullata';
    if active_invoice_count = 0 or total_due <= 0 then
      total_due := ord.total;
      total_paid := 0;
    end if;
    residual := greatest(0, round(total_due - total_paid, 2));
    result_status := case
      when total_paid > 0 and residual > 0 then 'partial'
      when residual <= 0 and total_due > 0 then 'paid'
      else 'unpaid'
    end;
  end if;

  if p_paid then
    select coalesce(sum(amount),0), coalesce(sum(paid_amount),0)
    into total_due, total_paid
    from public.invoices
    where order_id = ord.id and status <> 'annullata';
    residual := greatest(0, round(total_due - total_paid, 2));
  end if;

  if changed then
    insert into public.notifications(
      recipient_role, recipient_customer_id, title, body, link_section
    ) values (
      'cliente', ord.customer_id,
      case when result_status = 'paid' then 'Ordine pagato'
           when result_status = 'partial' then 'Pagamento ordine aggiornato'
           else 'Ordine da pagare' end,
      case when result_status = 'paid'
             then 'Il tuo ordine risulta pagato. Grazie!'
           when result_status = 'partial'
             then 'Il tuo ordine risulta pagato in parte: restano ' ||
                  replace(to_char(residual,'FM999999990.00'),'.',',') || ' €.'
           else 'Il tuo ordine risulta da pagare: ' ||
                  replace(to_char(residual,'FM999999990.00'),'.',',') || ' €.'
      end,
      'orders'
    );
  end if;

  return jsonb_build_object(
    'order_id', ord.id,
    'payment_status', result_status,
    'paid', result_status = 'paid',
    'total_due', round(total_due,2),
    'paid_amount', round(total_paid,2),
    'residual', residual,
    'changed', changed,
    'voided_payments', voided_count
  );
end $$;

revoke all on function public.set_order_paid(uuid,boolean,text,date,text,boolean) from public, anon;
grant execute on function public.set_order_paid(uuid,boolean,text,date,text,boolean) to authenticated;

-- RLS esistente: admin gestisce fatture/pagamenti, cliente legge solo i propri.
alter table public.invoices enable row level security;
alter table public.payments enable row level security;
drop policy if exists invoices_admin on public.invoices;
create policy invoices_admin on public.invoices
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists invoices_own_read on public.invoices;
create policy invoices_own_read on public.invoices
  for select using (customer_id = public.my_customer_id());
drop policy if exists payments_admin on public.payments;
create policy payments_admin on public.payments
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists payments_own_read on public.payments;
create policy payments_own_read on public.payments
  for select using (customer_id = public.my_customer_id());

commit;
