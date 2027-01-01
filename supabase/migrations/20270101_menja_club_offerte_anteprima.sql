-- Menja i Mut — dicitura Menja Club: "Offerte in anteprima".
-- Aggiorna solo il testo delle future notifiche di attivazione generate dal database.
-- Non modifica notifiche, membership o altri dati esistenti. Idempotente.

do $$
declare
  v_def text;
begin
  select pg_get_functiondef(p.oid)
    into v_def
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = 'menja_club_activate_internal'
  limit 1;

  if v_def is not null and position('accesso anticipato a offerte e assaggi' in v_def) > 0 then
    execute replace(v_def, 'accesso anticipato a offerte e assaggi', 'offerte in anteprima');
  end if;
end $$;
