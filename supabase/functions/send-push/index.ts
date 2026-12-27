// Gestionale Menja i Mut — invio Web Push tramite Supabase Edge Function.
// Deploy con Verify JWT disattivato: l'autenticazione è verificata qui dentro
// (segreto webhook per il trigger DB, JWT utente per la push di prova).
import webpush from "npm:web-push@3.6.5";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ??
  Deno.env.get("SUPABASE_SECRET_KEY") ??
  Deno.env.get("SUPABASE_SERVICE_KEY") ?? "";
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? SERVICE_KEY;
const VAPID_PUBLIC_KEY = Deno.env.get("VAPID_PUBLIC_KEY") ?? "";
const VAPID_PRIVATE_KEY = Deno.env.get("VAPID_PRIVATE_KEY") ?? "";
const VAPID_SUBJECT = Deno.env.get("VAPID_SUBJECT") ?? "";
const PUSH_WEBHOOK_SECRET = Deno.env.get("PUSH_WEBHOOK_SECRET") ?? "";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info, x-push-webhook-secret",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function safeEqual(a: string, b: string): boolean {
  const left = new TextEncoder().encode(a);
  const right = new TextEncoder().encode(b);
  if (left.length !== right.length || left.length === 0) return false;
  let diff = 0;
  for (let i = 0; i < left.length; i++) diff |= left[i] ^ right[i];
  return diff === 0;
}

async function db(path: string, init: RequestInit = {}): Promise<any> {
  const response = await fetch(`${SUPABASE_URL}/rest/v1/${path}`, {
    ...init,
    headers: {
      apikey: SERVICE_KEY,
      Authorization: `Bearer ${SERVICE_KEY}`,
      "Content-Type": "application/json",
      Prefer: "return=representation",
      ...(init.headers ?? {}),
    },
  });
  const text = await response.text();
  const data = text ? JSON.parse(text) : null;
  if (!response.ok) throw new Error(`Database ${response.status}: ${data?.message ?? text}`);
  return data;
}

async function authenticatedUserId(req: Request): Promise<string | null> {
  const authorization = req.headers.get("authorization") ?? "";
  if (!authorization.toLowerCase().startsWith("bearer ")) return null;
  const response = await fetch(`${SUPABASE_URL}/auth/v1/user`, {
    headers: { apikey: ANON_KEY, Authorization: authorization },
  });
  if (!response.ok) return null;
  const user = await response.json().catch(() => null);
  return typeof user?.id === "string" ? user.id : null;
}

function safeSection(value: unknown): string {
  return typeof value === "string" && /^[a-z-]+$/.test(value) ? value : "dashboard";
}

async function sendToSubscriptions(subscriptions: any[], payload: Record<string, unknown>) {
  let sent = 0;
  let failed = 0;
  let expired = 0;

  await Promise.all(subscriptions.map(async (row) => {
    try {
      await webpush.sendNotification(row.subscription, JSON.stringify(payload), {
        TTL: 60 * 60 * 24,
        urgency: "high",
        topic: safeSection(payload.section).replace(/-/g, "").slice(0, 32),
      });
      sent++;
      await db(`push_subscriptions?id=eq.${encodeURIComponent(row.id)}`, {
        method: "PATCH",
        body: JSON.stringify({ last_success_at: new Date().toISOString(), updated_at: new Date().toISOString() }),
      }).catch(() => null);
    } catch (error: any) {
      const status = Number(error?.statusCode ?? error?.status ?? 0);
      if (status === 404 || status === 410) {
        expired++;
        await db(`push_subscriptions?id=eq.${encodeURIComponent(row.id)}`, { method: "DELETE" }).catch(() => null);
      } else {
        failed++;
        console.error("Invio push fallito", status || "errore", String(error?.body ?? error?.message ?? error).slice(0, 300));
      }
    }
  }));

  return { sent, failed, expired, subscriptions: subscriptions.length };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Metodo non consentito" }, 405);
  if (!SUPABASE_URL || !SERVICE_KEY || !VAPID_PUBLIC_KEY || !VAPID_PRIVATE_KEY || !VAPID_SUBJECT || !PUSH_WEBHOOK_SECRET) {
    return json({ error: "Secrets push non configurati" }, 500);
  }

  let body: any = {};
  try { body = await req.json(); } catch { return json({ error: "JSON non valido" }, 400); }

  try {
    webpush.setVapidDetails(VAPID_SUBJECT, VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY);

    // Push di prova: solo ai dispositivi dell'utente autenticato.
    if (body?.test === true) {
      const userId = await authenticatedUserId(req);
      if (!userId) return json({ error: "Accesso richiesto" }, 401);
      const subscriptions = await db(
        `push_subscriptions?profile_id=eq.${encodeURIComponent(userId)}&select=id,subscription`,
      );
      const result = await sendToSubscriptions(subscriptions, {
        title: "Menja i Mut",
        body: "Notifiche push attive: questa è una prova.",
        section: "dashboard",
        tag: "menja-push-test",
        timestamp: Date.now(),
      });
      return json({ ok: true, test: true, ...result });
    }

    // Evento reale: solo il trigger database con segreto condiviso.
    if (!safeEqual(req.headers.get("x-push-webhook-secret") ?? "", PUSH_WEBHOOK_SECRET)) {
      return json({ error: "Non autorizzato" }, 401);
    }

    const notificationId = body?.notification_id ?? body?.record?.id;
    if (typeof notificationId !== "string" || !/^[0-9a-f-]{36}$/i.test(notificationId)) {
      return json({ error: "notification_id non valido" }, 400);
    }

    const notifications = await db(
      `notifications?id=eq.${encodeURIComponent(notificationId)}&select=id,recipient_role,recipient_customer_id,title,body,link_section,created_at&limit=1`,
    );
    const notification = notifications?.[0];
    if (!notification) return json({ ok: true, sent: 0, reason: "notifica non trovata" });

    let profiles: any[] = [];
    if (notification.recipient_role === "admin") {
      profiles = await db("profiles?role=eq.admin&approved=eq.true&select=id");
    } else if (notification.recipient_role === "cliente" && notification.recipient_customer_id) {
      profiles = await db(
        `profiles?customer_id=eq.${encodeURIComponent(notification.recipient_customer_id)}&approved=eq.true&select=id`,
      );
    }
    const profileIds = profiles.map((p) => p.id).filter(Boolean);
    if (!profileIds.length) return json({ ok: true, sent: 0, reason: "nessun destinatario" });

    const subscriptions = await db(
      `push_subscriptions?profile_id=in.(${profileIds.map(encodeURIComponent).join(",")})&select=id,subscription`,
    );
    if (!subscriptions.length) return json({ ok: true, sent: 0, reason: "nessun dispositivo registrato" });

    const section = safeSection(notification.link_section);
    const result = await sendToSubscriptions(subscriptions, {
      title: String(notification.title || "Menja i Mut").slice(0, 80),
      body: String(notification.body || "Hai un nuovo aggiornamento").slice(0, 240),
      section,
      url: `./index.html#${section}`,
      tag: `menja-${notification.id}`,
      timestamp: Date.parse(notification.created_at) || Date.now(),
    });
    return json({ ok: true, notification_id: notification.id, ...result });
  } catch (error) {
    console.error(error);
    return json({ error: "Invio push non riuscito" }, 500);
  }
});
