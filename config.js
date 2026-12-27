// Configurazione pubblica Supabase.
// Inserisci SOLO Project URL e anon/public key. MAI la service_role key nel frontend.
// Lasciando vuoto, l'app parte in modalità DEMO locale (dati solo nel browser).
window.MENJA_CONFIG = {
  SUPABASE_URL: "https://rvxgobzazbqdqogosvge.supabase.co",
  SUPABASE_ANON_KEY: "sb_publishable_fCnMJGsWzq36cRgAlNfm8g_64b_tUs1",
  // Chiave pubblica VAPID per Web Push reale. La privata sta solo nei secrets Supabase.
  VAPID_PUBLIC_KEY: "BI9Mj0rT4d-FqndI9Y60ZPwszJczI7mfjOBqHDsAbRU6nt4fo3PMG5DOmW7T2Aqzf-DWKJRto1OboNCGGz7xL9A"
};
