-- Gestionale Menja i Mut — prezzo standard Classica sempre 3,50 privati / 3,00 + IVA aziende
-- Idempotente: può essere rieseguita. Non cancella dati.
-- Corregge eventuali price_private/price_business alterati sul prodotto Classica.
-- I prezzi personalizzati per singolo cliente restano in customer_product_prices
-- e continuano a prevalere sul listino per quel cliente.
begin;

create or replace function public.enforce_classic_standard_price()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if upper(coalesce(new.sku,'')) = 'BASE-30-CLASSICA'
     or (lower(coalesce(new.name,'')) like '%classica%'
         and lower(coalesce(new.name,'')) not like '%special%') then
    new.price_business := 3.00;
    new.price_private := 3.50;
  end if;
  return new;
end $$;

drop trigger if exists trg_enforce_classic_standard_price on public.products;
create trigger trg_enforce_classic_standard_price
before insert or update on public.products
for each row execute function public.enforce_classic_standard_price();

update public.products
set price_business = 3.00,
    price_private = 3.50
where upper(coalesce(sku,'')) = 'BASE-30-CLASSICA'
   or (lower(coalesce(name,'')) like '%classica%'
       and lower(coalesce(name,'')) not like '%special%');

revoke all on function public.enforce_classic_standard_price() from public, anon, authenticated;

commit;
