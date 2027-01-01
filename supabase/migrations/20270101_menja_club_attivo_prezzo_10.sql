-- Menja i Mut — correzione abbonamento Menja Club attivo: da 5,00 € a 10,00 €.
-- Idempotente: aggiorna solo membership attive ancora registrate a 5,00 €
-- e la fattura/pagamento già collegati. Non crea nuovi pagamenti e non
-- modifica richieste, membership scadute/rifiutate/annullate o altri dati.

update public.fidelity_settings
set menja_club_price = 10.00
where id = 1
  and menja_club_price is distinct from 10.00;

with target as (
  select id, customer_id, invoice_id, payment_id
  from public.menja_club_memberships
  where status = 'active'
    and (expires_at is null or expires_at > now())
    and (price_snapshot = 5.00 or price_paid = 5.00)
), updated_payments as (
  update public.payments p
  set amount = 10.00
  from target t
  where p.id = t.payment_id
    and p.customer_id = t.customer_id
    and p.amount = 5.00
    and p.voided_at is null
  returning p.id
), updated_invoices as (
  update public.invoices i
  set amount = 10.00,
      paid_amount = 10.00,
      status = 'pagata'
  from target t
  where i.id = t.invoice_id
    and i.customer_id = t.customer_id
    and i.amount = 5.00
    and i.paid_amount = 5.00
    and i.status <> 'annullata'
  returning i.id
)
update public.menja_club_memberships m
set price_snapshot = 10.00,
    price_paid = 10.00,
    updated_at = now()
from target t
where m.id = t.id
  and (m.price_snapshot = 5.00 or m.price_paid = 5.00);
