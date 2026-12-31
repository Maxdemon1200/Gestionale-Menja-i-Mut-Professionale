-- Menja i Mut: selezione ingredienti per produzione (Usa / Non usato + extra).
-- Idempotente. Eseguire una volta in Supabase SQL Editor.
begin;

alter table public.productions
  add column if not exists selected_ingredients jsonb;

comment on column public.productions.selected_ingredients is
  'Ingredienti selezionati (Usa) per questa produzione: array di {ingredient_id,name,unit,quantity_per_base,extra}. Gli ingredienti non presenti sono ignorati in calcolo, scarico e tracciabilita. Null = produzione precedente alla funzione.';

commit;
