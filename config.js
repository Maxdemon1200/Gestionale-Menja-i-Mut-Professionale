// Configurazione pubblica Supabase.
// Inserisci SOLO Project URL e anon/public key. MAI la service_role key nel frontend.
// Lasciando vuoto, l'app parte in modalità DEMO locale (dati solo nel browser).
window.MENJA_CONFIG = {
  SUPABASE_URL: "",
  SUPABASE_ANON_KEY: "",
  // Chiave pubblica VAPID opzionale per Web Push reale (richiede anche backend/Edge Function).
  VAPID_PUBLIC_KEY: ""
};
