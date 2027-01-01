-- Menja i Mut - prezzo Menja Club: 10,00 euro.
-- Idempotente. Aggiorna solo l'impostazione corrente e i default futuri.
-- Non modifica membership esistenti, snapshot prezzo, pagamenti o incassi gia registrati.

alter table public.fidelity_settings
  alter column menja_club_price set default 10.00;

alter table public.menja_club_memberships
  alter column price_snapshot set default 10.00;

update public.fidelity_settings
set menja_club_price = 10.00
where id = 1
  and menja_club_price is distinct from 10.00;
