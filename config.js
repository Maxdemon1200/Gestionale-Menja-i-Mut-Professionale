// Configurazione pubblica Supabase.
// Inserisci SOLO Project URL e anon/public key. MAI la service_role key nel frontend.
// Lasciando vuoto, l'app parte in modalità DEMO locale (dati solo nel browser).
window.MENJA_CONFIG = {
  SUPABASE_URL: "https://rvxgobzazbqdqogosvge.supabase.co",
  SUPABASE_ANON_KEY: "sb_publishable_fCnMJGsWzq36cRgAlNfm8g_64b_tUs1",
  // Chiave pubblica VAPID opzionale per Web Push reale (richiede anche backend/Edge Function).
  VAPID_PUBLIC_KEY: ""
};
