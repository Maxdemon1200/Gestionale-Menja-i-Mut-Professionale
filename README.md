# Gestionale Menja i Mut — versione web gratuita

Web app PWA statica per **Menja i Mut — Pizza Lab**, pensata per essere pubblicata gratis con:

- **Cloudflare Pages** (link clienti scelto) oppure GitHub Pages/Vercel Hobby per il frontend;
- **Supabase Free** per database PostgreSQL, autenticazione, Row Level Security (RLS) e realtime.

Obiettivo di sicurezza: **l’amministratore vede tutto; ogni cliente approvato vede solo ordini, consegne/ritiri, fatture, pagamenti e chat collegati al proprio `customer_id`.**

> `config.js` di questa copia contiene URL Supabase e chiavi **pubbliche** (anon/publishable e VAPID pubblica), non segreti. Non pubblicare mai la chiave Supabase `service_role`, password database, VAPID privata o `.push-secrets.local.json`.

## Cosa è implementato

- Login e registrazione clienti aziende/privati.
- Approvazione account da parte dell’admin.
- Ruoli `admin` e `cliente`, con RLS Supabase rigorosa.
- Dashboard admin e area cliente separata.
- Clienti, prodotti/listini:
  - aziende: **3,00 € + IVA**, minimo **50 basi**, consegna;
  - privati: **3,50 €**, minimo **2 basi**, ritiro.
- Ordini con righe, totali, IVA, stati e scelta manuale dei lotti.
- Produzione con **lotto generato automaticamente** da trigger SQL; admin può sempre modificare/eliminare produzioni con conferma forte, liberando allocazioni non consegnate, conservando snapshot delle consegnate e ripristinando ingredienti consumati.
- Ingredienti e lotti fornitore modificabili/eliminabili in sicurezza dall’admin, flusso unico “Ingrediente arrivato” per nuovo/esistente + lotto, consumi in produzione, rettifiche motivate e scarico giacenze.
- Magazzino basi/ingredienti, movimenti e soglie.
- Consegne/ritiri e DDT base.
- Fatture e pagamenti base con residuo.
- HACCP: attrezzature precaricate/modificabili, checklist giornaliera fatto/non fatto, salvataggio automatico, storico per giorno, export CSV e **Controllo ASL** con fascicolo/stampa A4 e archivio documenti esterni solo admin.
- Chat stile WhatsApp per ogni cliente, badge non letti, messaggi rapidi admin, realtime Supabase e notifiche in-app/browser ad app aperta.
- **Fidelity e Menja Club esclusivamente per clienti privati**: punti, premio, storico, richieste Club, buoni, badge socio nella lista Clienti e **menu di ispirazione ai condimenti** per soci attivi (ricette da copiare a casa, non acquistabili né ordinabili); le aziende non vedono la sezione, non accumulano punti e non possono entrare nel Menja Club.
- Controlli e QR lotti, blocco/richiamo, inventario guidato, scadenzario incassi, ordini ricorrenti aziende, etichette complete da validare e backup JSON verificabile con ripristino guidato non distruttivo.
- **Web Push reali ad app chiusa**: pulsante Attiva/Disattiva per admin e clienti, subscription per dispositivo collegata a profilo/cliente con RLS, Edge Function Supabase `send-push`, trigger `pg_net` sulle notifiche in-app, deep-link alla sezione e pulizia subscription scadute (404/410).
- Statistiche base e backup JSON scaricabile.
- Logo originale copiato senza modifiche in `assets/logo-originale.jpg` (il file sorgente aveva estensione `.png` ma contenuto JPEG; i byte sono identici).
- Logo premium **Menja Club** in `assets/menja-club-logo.webp`, usato solo nelle aree Fidelity/Menja Club, buoni e notifiche Club; il logo originale resta in header, login, dashboard generale e documenti.

## Struttura

```text
gestionale-menja-i-mut-web/
├── index.html
├── styles.css
├── app.js
├── config.js
├── manifest.webmanifest
├── sw.js
├── assets/
│   ├── logo-originale.jpg
│   ├── menja-club-logo.webp
│   └── icon-180.png / icon-192.png / icon-512.png / icon-maskable-512.png
└── supabase/
    ├── schema.sql
    ├── config.toml
    ├── functions/send-push/index.ts
    └── migrations/  (storico completo; vedi avviso ordine sotto)
```

## Modalità demo locale

Se `config.js` viene svuotato, l’app parte in **demo locale** (la copia attuale è invece configurata per Supabase):

- pulsanti “Demo amministratore”, “Demo azienda” e “Demo privato”;
- dati salvati solo nel `localStorage` del browser;
- utile per provare interfaccia e flussi;
- **non** è la modalità sicura multiutente.

Per clienti reali devi configurare Supabase.

## Passo 1 — Creare progetto Supabase gratuito

1. Vai su <https://supabase.com> e crea un account.
2. Crea un nuovo progetto gratuito.
3. Scegli una password database robusta e conservala fuori dal codice.
4. Attendi la creazione del progetto.

## Passo 2 — Eseguire lo schema SQL

1. In Supabase apri **SQL Editor**.
2. Per un **nuovo progetto vuoto**, copia tutto il contenuto di `supabase/schema.sql`.
3. Eseguilo una volta. **Non applicare poi l’intera cartella `migrations/`**: lo schema contiene già lo stato cumulativo. Le migrazioni servono per aggiornare un database esistente, nell’ordine cronologico documentato nelle sezioni finali, e non vanno rieseguite in ordine alfabetico né quelle vecchie dopo le nuove.
4. Controlla in **Table Editor** che esistano tabelle come `profiles`, `customers`, `orders`, `lots`, `chat_messages`, `haccp_items`.
5. Controlla in **Authentication → Policies** che RLS sia attiva.

Lo schema crea anche:

- prodotto base classica Ø 30 cm;
- attrezzature HACCP iniziali;
- trigger profilo alla registrazione;
- trigger lotto automatico alla produzione;
- realtime per chat, notifiche e ordini.

## Passo 3 — Configurare Auth

In Supabase:

1. **Authentication → Providers → Email**: abilita email/password.
2. Conferma email: per Menja i Mut è **disattivata** per scelta di Massimo; il cancello è l’approvazione admin. Non riattivarla senza avvisare i clienti, altrimenti account approvati possono restare bloccati.
3. **Authentication → URL Configuration**:
   - imposta **Site URL** con l’URL pubblico finale, es. `https://tuonome.github.io/gestionale-menja-i-mut/`;
   - aggiungi lo stesso URL in **Redirect URLs**.

## Passo 4 — Inserire chiavi pubbliche nel frontend

In Supabase vai in **Project Settings → API** e copia:

- **Project URL**
- **anon public key**

Poi modifica `config.js`:

```js
window.MENJA_CONFIG = {
  SUPABASE_URL: "https://TUO-PROGETTO.supabase.co",
  SUPABASE_ANON_KEY: "LA_TUA_ANON_PUBLIC_KEY",
  VAPID_PUBLIC_KEY: "CHIAVE_PUBBLICA_VAPID"
};
```

La `anon key` è pubblica per design: la sicurezza vera è data da Auth + RLS.  
Non inserire mai `service_role`, password database o chiavi private.

## Passo 5 — Creare il primo amministratore

1. Pubblica o avvia l’app.
2. Registrati dall’app con la tua email.
3. Conferma l’email se richiesto.
4. In Supabase apri **SQL Editor** ed esegui, sostituendo l’email:

```sql
update public.profiles
set role = 'admin', approved = true, customer_id = null
where email = 'tua-email@esempio.it';
```

5. Esci e rientra nell’app: vedrai l’area amministratore completa.

Da quel momento approvi i clienti dalla sezione **Approvazioni**.

## Passo 6A — Deploy gratuito su GitHub Pages

1. Crea un repository GitHub, es. `gestionale-menja-i-mut`.
2. Carica **il contenuto** di questa cartella nella root del repository.
3. In GitHub vai in **Settings → Pages**.
4. Source: **Deploy from a branch**.
5. Branch: `main`, cartella `/root`.
6. Salva e attendi l’URL pubblico.
7. Aggiorna Site URL e Redirect URLs in Supabase con quell’URL.

Nota: con repository pubblico, `config.js` con URL e anon key sarà visibile: è normale, ma RLS deve restare attiva e corretta.

## Passo 6B — Deploy gratuito su Vercel

1. Crea account Vercel.
2. Importa il repository GitHub oppure carica la cartella come progetto statico.
3. Framework preset: **Other**.
4. Build command: vuoto.
5. Output directory: root del progetto.
6. Deploy.
7. Aggiorna Site URL e Redirect URLs in Supabase con il dominio Vercel.

## Chat e notifiche

La chat funziona così:

- admin: sezione **Messaggi**, una conversazione per cliente;
- cliente: sezione **Chat con Menja i Mut**;
- badge non letti e aggiornamento realtime;
- se il browser concede il permesso, notifica browser ad app aperta/in background secondo supporto del dispositivo.

Le **Web Push ad app chiusa** sono implementate:

1. admin/cliente preme **Attiva notifiche push** e concede il permesso;
2. la subscription del dispositivo viene salvata in `push_subscriptions`, collegata a profilo/cliente e protetta da RLS;
3. ogni riga in `notifications` (nuovo ordine, chat, nuova registrazione, approvazione account, cambio stato ordine) attiva un trigger `pg_net`;
4. il trigger chiama l’Edge Function `send-push` con un segreto condiviso conservato in Supabase Vault;
5. la funzione invia solo ai dispositivi del destinatario e rimuove le subscription scadute con risposta 404/410;
6. toccando la notifica si apre la sezione collegata.

Su iPhone/iPad le push funzionano solo aprendo l’app installata dalla schermata Home (iOS/iPadOS 16.4+), non dalla scheda Safari. Su Android/Chrome funzionano da browser o app installata, dopo il permesso.

Attivazione server gratuita: vedi la sezione finale **Web Push reali — attivazione Supabase**.

## Limiti gratuiti da conoscere

I limiti cambiano nel tempo: verifica sempre le pagine ufficiali Supabase, GitHub e Vercel.

Indicativamente:

- Supabase Free ha limiti su database, storage, banda, utenti auth e può mettere in pausa progetti inattivi.
- GitHub Pages è adatto a siti statici, non a backend.
- Vercel Hobby è gratuito per progetti personali/piccoli, con limiti di banda e funzioni.
- Le email Auth gratuite possono avere limiti e mittente generico; per uso professionale valuta SMTP personalizzato.
- Backup automatici avanzati e supporto prioritario possono richiedere piani a pagamento.

Per partire con pochi clienti locali, il free tier è sufficiente. Se l’attività cresce, il primo upgrade sensato è Supabase Pro per affidabilità/backup.

## Sicurezza: regole non negoziabili

- RLS sempre attiva.
- Mai `service_role` nel browser.
- Approvare solo clienti conosciuti.
- Admin solo per Massimo/titolari.
- Password robuste e, se disponibile, MFA per account Supabase/GitHub/Vercel.
- Backup JSON periodici scaricati fuori dall’app.
- Testare con due clienti diversi che nessuno veda ordini/chat dell’altro.
- L’etichetta alimentare e l’HACCP vanno validati con consulente/tecnologo: l’app registra dati, non sostituisce la consulenza.

## Test locale

Dalla cartella del progetto:

```bash
python3 -m http.server 8000
```

Poi apri <http://localhost:8000>.

Senza configurazione Supabase vedrai la demo locale. Con `config.js` compilato userai Auth, database e RLS reali.


## Upgrade professionale 27/12/2026

Migliorie incluse nel frontend:

- dashboard “Da fare oggi” con approvazioni, ordini, scadenze lotti, incassi, HACCP e messaggi;
- ricerca/filtri clienti, ordini e chat; stati vuoti e messaggi d’errore più chiari;
- recupero password, telefono in registrazione e pulsante “Controlla approvazione”;
- polling/realtime non invasivi: non ricaricano la schermata mentre si scrive in chat o in un modulo;
- centro notifiche cliccabile con marcatura letta;
- documenti stampabili/salvabili in PDF dal browser: conferma ordine, DDT, etichetta lotto e scheda HACCP;
- tracciabilità lotto → ingredienti/lotti fornitore → clienti destinatari;
- costi per base e margini stimati aziende/privati nelle Statistiche;
- export CSV ordini/clienti/lotti oltre al backup JSON;
- PWA network-first: dopo un deploy GitHub Pages le nuove versioni non restano bloccate dalla vecchia cache;
- accessibilità mobile: focus visibile, modali con Esc, aree sicure e layout piccoli schermi.

### Migrazione da eseguire su Supabase già attivo

Se il progetto Supabase è già stato creato con il vecchio `schema.sql`, esegui **una volta** in **Supabase → SQL Editor** tutto il file:

```text
supabase/migrations/20261227_professional_upgrade.sql
```

È idempotente e non cancella dati. Aggiunge telefono profilo, costi prodotto, indici, vincoli, trigger di validazione prezzi/minimo aziende, creazione automatica consegna/ritiro, annullamento ordine cliente ancora nuovo, protezione HACCP chiuso e funzioni atomiche per allocazione lotti, consumo ingredienti e pagamenti.

Il frontend ha fallback compatibili per le funzioni atomiche e per i costi prodotto, quindi il deploy non rompe l’app prima della migrazione. La consegna automatica, la validazione server dei prezzi e le operazioni atomiche diventano attive dopo la migrazione.

Prezzi invariati: **aziende 3,00 € + IVA, minimo 50 basi, consegna; privati 3,50 €, ritiro**.


## Fidelity solo clienti privati

La Fidelity è riservata ai **clienti privati**. Le aziende:

- non vedono la voce Fidelity nel menu;
- non hanno un account punti;
- non accumulano punti sugli ordini;
- non possono leggere impostazioni, saldi o movimenti Fidelity tramite RLS.

Regole predefinite modificabili dall’admin in **Fidelity privati → Modifica regole**:

- 1 punto per ogni base ritirata;
- 0 punti per euro speso;
- premio a 20 punti: **1 base pizza precotta gratis**;
- scadenza punti dopo 365 giorni;
- accredito automatico una sola volta quando l’ordine privato passa a **ritirato**.

Il cliente privato vede punti attuali, punti mancanti, premio, prossima scadenza, ordini che hanno generato punti e storico completo. L’admin vede solo i privati, può modificare regole, aggiungere/sottrarre punti con motivazione obbligatoria, controllare le scadenze e riscattare il premio. I punti sono consumati FIFO, usando prima quelli in scadenza; chiave di idempotenza e trigger database impediscono il doppio accredito dello stesso ordine.

### Migrazione Fidelity da eseguire su Supabase già attivo

Esegui **una volta** in **Supabase → SQL Editor** tutto il file:

```text
supabase/migrations/20261227_fidelity_privati.sql
```

È idempotente e non cancella dati. Crea `fidelity_settings`, `fidelity_accounts`, `fidelity_transactions`, `fidelity_point_lots`, RLS privata/admin, trigger di accredito al ritiro e funzioni atomiche per rettifiche, riscatto e scadenza.

Prima della migrazione il frontend mostra comunque l’area Fidelity ai privati e la gestione all’admin, con avviso di attivazione e regole predefinite; salvataggi e movimenti reali restano bloccati finché la migrazione non viene eseguita. In demo locale sono disponibili **Demo azienda** e **Demo privato** per verificare che solo il privato veda la Fidelity.

### Menja Club solo privati (versione 20261227-menja-club1)

La Fidelity normale resta **gratis per tutti i clienti privati**. In più, solo i privati possono richiedere il **Menja Club**; le aziende non lo vedono e sono bloccate in interfaccia, RLS, RPC e trigger database. Se un cliente viene riclassificato da privato ad azienda, richiesta/iscrizione Club e buoni aperti vengono chiusi automaticamente.

Impostazioni predefinite, modificabili dall’admin in **Fidelity privati → Modifica regole / Impostazioni Club**:

- prezzo **10,00 €**, pagato al ritiro senza pagamenti online;
- **1 base gratis subito** con buono benvenuto;
- **punti doppi per 30 giorni**, accreditati automaticamente dal database al ritiro e una sola volta per ordine;
- **1 base gratis al compleanno**, con data di nascita facoltativa: l’attivazione non viene bloccata se manca e il buono viene preparato quando la data viene inserita;
- **diritto al menu di ispirazione ai condimenti riservato** con ricette, ingredienti, dosi e preparazione da ispirarsi o copiare a casa, incluso solo con Menja Club attivo; **i condimenti non sono acquistabili né ordinabili, non hanno prezzo e non entrano in carrello/ordine**;
- offerte in anteprima;
- durata iscrizione predefinita 365 giorni, validità buono benvenuto 90 giorni e buono compleanno 30 giorni dal compleanno.

Il cliente privato preme **Voglio il Menja Club** nella sezione Fidelity: la richiesta crea anche un messaggio automatico in chat e una sola notifica/push dedicata all’admin. L’admin vede richieste, soci attivi, buoni disponibili e incassi in **Fidelity privati → Menja Club**; premendo **Attiva dopo pagamento** registra fattura pagata e pagamento/incasso, crea i buoni e attiva punti doppi e anteprime. Il cliente vede stato, scadenza punti doppi e buoni disponibili/in arrivo/usati/scaduti. **Usa buono** richiede conferma admin e il database impedisce il doppio utilizzo.

Migrazione da eseguire una volta in Supabase SQL Editor dopo Fidelity/audit/push:

```text
supabase/migrations/20261227_menja_club.sql
```

È idempotente e non cancella dati. Aggiunge data di nascita cliente, impostazioni Club, `menja_club_memberships`, `menja_club_vouchers`, RLS solo admin/proprietario privato, RPC atomiche per richiesta/attivazione/rifiuto/annullamento/uso buono, notifica chat dedicata e moltiplicatore punti server-side nell’accredito al ritiro. Prima della migrazione il frontend mostra l’avviso di attivazione e blocca richieste reali; la demo locale simula richiesta, attivazione, buoni e punti doppi.


## Ingredienti semplici

In **Ingredienti** l’admin trova una schermata pulita, pensata per l’uso quotidiano anche da telefono:

- Ricerca per ingrediente, fornitore o codice lotto.
- Una card semplice per ingrediente con giacenza, scadenza più vicina e stato **OK / Sotto soglia / Scade presto / Scaduto / Esaurito**.
- Pulsante grande **+ Ingrediente arrivato**: servono solo ingrediente, quantità, codice lotto e scadenza. Se il nome esiste già viene riconosciuto automaticamente e viene aggiunto solo il nuovo lotto; fornitore, costo, soglia, data arrivo e note sono in **Altri dati (facoltativi)**, chiusi di default.
- Su ogni card: **+ Aggiungi lotto** e **Modifica**. I lotti sono nascosti finché non si apre **Vedi lotti**; lì ogni lotto ha **Modifica / Elimina**, e in fondo è disponibile **Elimina ingrediente**.
- Giacenze aggiornate automaticamente; ogni rettifica di quantità genera un movimento di magazzino (motivo facoltativo).
- **Libertà completa admin:** ingredienti e lotti possono essere modificati ed eliminati in ogni momento, anche se già usati in produzione, inclusi unità, ingrediente del lotto, quantità, codice, scadenza e costi. Pulsanti sempre attivi.
- Per eliminare ingredienti o lotti serve sempre conferma forte (digitare `ELIMINA`) dopo avviso con quantità consumata, produzioni collegate e giacenza da azzerare. I consumi storici conservano snapshot di ingrediente/fornitore/unità/lotto/scadenze/costo e vengono scollegati (`ingredient_lot_id=NULL`), così tracciabilità e lotti finiti restano leggibili.
- Ingredienti, lotti, consumi e movimenti sono leggibili/scrivibili solo dall’admin tramite RLS; i clienti non li vedono.

### Migrazione ingredienti da eseguire su Supabase già attivo

Esegui **una volta** in **Supabase → SQL Editor** tutto il file:

```text
supabase/migrations/20261227_ingredienti_modificabili.sql
```

È idempotente e non cancella dati. Aggiunge note ingrediente, costo lotto, trigger di protezione tracciabilità e funzioni atomiche admin per arrivo ingrediente+lotto, modifica, rettifica ed eliminazione sicura. Prima della migrazione il frontend usa fallback compatibili, ma note/costo lotto e protezioni server complete diventano attivi dopo l’esecuzione.


### Migrazione libertà completa admin ingredienti

Su Supabase già attivo esegui **una volta** in **SQL Editor**:

```text
supabase/migrations/20261227_ingredienti_liberta_admin.sql
```

È idempotente. Rimuove i blocchi su modifica/eliminazione di ingredienti e lotti usati, aggiunge colonne snapshot ai consumi, rende scollegabile il riferimento al lotto (`ON DELETE SET NULL`), sostituisce le RPC admin con versioni force update/delete e ribadisce RLS solo admin: i clienti non vedono né modificano ingredienti, lotti, consumi o movimenti. Prima della migrazione il frontend mostra comunque pulsanti attivi, ma l’eliminazione server di elementi usati richiede questa migrazione per conservare lo snapshot.

## Area cliente premium

L’area cliente è stata ridisegnata in stile premium nero/oro Menja i Mut, usando solo CSS e il logo originale esistente:

- login accogliente con logo protagonista e vantaggi immediati;
- dashboard cliente con saluto, hero, azioni rapide Nuovo ordine / Ordini / Chat e Fidelity solo per i privati;
- navigazione mobile tipo app con barra inferiore touch e icone;
- ordini cliente a card con timeline visuale Ricevuto → Confermato → In produzione → Pronto → Completato;
- nuovo ordine con vetrina prodotto, prezzo chiaro, selettore quantità touch e totale in evidenza;
- Fidelity privati con anello punti, progresso premio, card informative, ordini che hanno generato punti e storico;
- consegne/ritiri e fatture/pagamenti cliente a card leggibili, con stati vuoti curati;
- aziende senza sezione Fidelity, come da regola esistente;
- admin mantenuto funzionale con ritocchi coerenti di card e tipografia.

Prezzi invariati: aziende **3,00 € + IVA**, minimo 50 e consegna; privati **3,50 €** e ritiro. Nessuna modifica a RLS o schema database per questo restyling.


## Movimenti magazzino protetti

In **Magazzino** le giacenze restano visibili all’amministratore, mentre l’elenco **Movimenti** è protetto da una password aggiuntiva di interfaccia. Prima dello sblocco i movimenti non vengono mostrati e, con Supabase attivo, non vengono caricati dal database; dopo l’inserimento corretto restano sbloccati solo per la sessione corrente del browser. Il pulsante **Blocca movimenti** li nasconde di nuovo immediatamente e l’uscita dall’account ripristina il blocco.

La password non è salvata in chiaro nel codice: il frontend confronta un hash SHA-256 con salt applicativo tramite WebCrypto. Questa è una protezione aggiuntiva dell’interfaccia e non sostituisce login amministratore e policy RLS di Supabase.

## Produzione: modifica ed eliminazione sempre disponibili

In **Produzione** ogni riga ha sempre attivi **Modifica**, **Ingredienti usati** ed **Elimina**, anche se la produzione è completata o collegata a lotti, ordini, consegne/ritiri e consumi ingredienti.

- **Modifica** consente di correggere prodotto, quantità pianificate/prodotte, scarti, data, stato, responsabile e note. Il lotto generato viene sincronizzato: prodotto, data produzione, scadenza, quantità iniziale e disponibile tengono conto delle allocazioni già riservate. Se le basi prodotte sono meno di quelle allocate o si riporta indietro lo stato, l’app avvisa e chiede conferma; le allocazioni non vengono cancellate in silenzio.
- **Elimina** mostra prima un riepilogo delle conseguenze e richiede di digitare `ELIMINA`. L’operazione database è atomica:
  - rimuove produzione e lotto generato e registra il movimento delle basi disponibili eliminate;
  - libera le allocazioni non ancora consegnate/ritirate, così gli ordini possono essere riassegnati;
  - conserva le allocazioni già consegnate/ritirate come snapshot storico scollegato (`lot_id=NULL`) con codice lotto, prodotto, date e scadenza, leggibile in ordini e documenti;
  - scollega eventuali messaggi chat dal lotto conservandone il codice snapshot;
  - ripristina le quantità nei lotti ingrediente consumati, registra movimenti di magazzino e conserva i consumi come snapshot storico scollegato dalla produzione;
  - ribadisce RLS: produzione, lotti, consumi e movimenti sono solo admin; il cliente può leggere solo le proprie allocazioni.
- Prezzi invariati: aziende **3,00 € + IVA**, minimo 50 e consegna; privati **3,50 €** e ritiro. Logo originale invariato.

### Migrazione produzione da eseguire su Supabase già attivo

Esegui **una volta** in **Supabase → SQL Editor** tutto il file:

```text
supabase/migrations/20261227_produzione_liberta_admin.sql
```

È idempotente. Aggiunge colonne snapshot a allocazioni/chat/consumi, rende scollegabili i riferimenti storici, aggiorna trigger lotto/completamento e crea le RPC admin `update_production_admin` e `delete_production_admin`. Prima della migrazione il frontend mostra comunque Modifica/Elimina e usa fallback compatibili, ma eliminazione atomica e snapshot completo diventano attivi dopo l’esecuzione.


## App mobile premium

Su smartphone admin e cliente vedono un’interfaccia da vera app Menja i Mut: header compatto con logo originale, stato e avatar; bottom navigation con cinque azioni principali e badge; menu **Altro** a griglia per tutte le sezioni, notifiche e uscita. La dashboard amministratore ha hero, azioni rapide e indicatori a card; quella cliente mantiene hero, ordini, chat e Fidelity solo per i privati. Tabelle trasformate in card senza scorrimento orizzontale, moduli come bottom sheet, chat a tutto schermo utile, pulsanti touch da almeno 48 px, safe-area per notch/barra inferiore e splash PWA nero/oro. Desktop professionale invariato; prezzi, logo e RLS invariati.


## Esci / Cambia account

Il pulsante **Esci / Cambia account** è sempre ben visibile: nell'header su smartphone, in alto nel menu **Altro** sotto nome, email e ruolo dell'account collegato, e nella sidebar desktop. L'uscita è immediata, senza passaggi macchinosi: chiude la sessione Supabase, blocca di nuovo i movimenti di magazzino, pulisce lo stato locale dell'account precedente e riporta alla schermata di accesso per entrare con un altro account. I dati del gestionale non vengono cancellati.


## Icone telefono stile iOS premium

Il sistema di icone mobile usa glifi SVG coerenti dentro contenitori squircle con gradienti raffinati, luce vetro e ombre morbide. La base resta nero/oro Menja i Mut, con accenti colore sobri per riconoscere subito home, ordini, produzione, chat, ingredienti, magazzino, HACCP, Fidelity, clienti, consegne, fatture, statistiche, notifiche, impostazioni ed Esci. Le icone sono applicate a bottom navigation, menu **Altro** in griglia tipo schermata app iPhone, azioni rapide admin/cliente, card informative e indicatori dashboard; la sidebar desktop resta coerente ma non stravolta. Nessuna emoji come icona principale e nessuna immagine esterna.


## Dashboard cliccabile

Dashboard amministratore e cliente sono navigabili toccando direttamente card e avvisi, con freccia di affordance, aree touch ampie e focus visibile da tastiera:

- **Avvisi** apre un pannello con approvazioni, ordini nuovi, ordini di oggi, messaggi, HACCP, lotti in scadenza, ingredienti sotto soglia, incassi e centro notifiche; ogni riga porta alla sezione collegata.
- KPI admin: **Ordini** apre gli ordini nuovi/da gestire, **Fatturato** le statistiche, **Basi in magazzino** il magazzino e **Messaggi** la chat.
- **Da fare oggi** collega approvazioni, ordini filtrati per stato/data, chat, HACCP, lotti, ingredienti e fatture.
- Cliente: card **Ordini in corso**, **Consegne/Ritiri**, **Da pagare**, **Messaggi** e, solo per i privati, **Fidelity**; anche la striscia Fidelity in dashboard è interamente cliccabile.
- Le notifiche nel centro notifiche sono cliccabili e aprono la sezione indicata dalla notifica.
- Card cliccabili coerenti anche in Magazzino, Statistiche e costi/margini.

Prezzi, logo originale, funzioni e RLS restano invariati.


## App telefono fissa

Su smartphone l’interfaccia è contenuta nella larghezza dello schermo e consente solo lo scorrimento verticale: shell, header, card, griglie, tabelle-card, moduli/bottom sheet, chat, menu laterale e bottom navigation non possono allargare la pagina. Testi lunghi, immagini e logo si adattano, le safe-area vengono rispettate e non sono previste liste a scorrimento orizzontale.

## Prezzi e sconti personalizzati per cliente

L’amministratore può applicare a un singolo cliente un prezzo diverso dal listino standard (aziende **3,00 € + IVA**, privati **3,50 €**), già in fase di **Approvazioni** e in qualsiasi momento successivo da **Clienti → Prezzo / sconto**.

- In approvazione si scelgono prodotto, prezzo finale personalizzato oppure sconto percentuale, con nota facoltativa e anteprima immediata rispetto al listino. Compilando prezzo o sconto, l’altro valore viene calcolato automaticamente; lasciando entrambi vuoti si approva al listino standard.
- Il prezzo speciale è salvato per coppia **cliente + prodotto** in `customer_product_prices`: non cambia il listino degli altri clienti.
- Da **Clienti** il prezzo/sconto può essere modificato o rimosso in ogni momento; la modifica vale dai prossimi ordini e **non cambia retroattivamente** ordini, totali o documenti già creati.
- Area cliente, nuovo ordine, ordine manuale admin, totali, IVA aziende, conferma ordine stampabile, statistiche e margini usano il prezzo effettivo del cliente. Il cliente vede chiaramente “il tuo prezzo personalizzato”, sconto e listino di confronto.
- Sicurezza: RLS consente al cliente solo la lettura del proprio prezzo; inserimento, modifica ed eliminazione sono solo admin. Il trigger database `validate_order_item_price` ignora/sostituisce il prezzo inviato dal browser e impone prezzo personalizzato o listino standard; sulla riga ordine conserva snapshot di listino, sconto, flag prezzo personalizzato e nota.

### Migrazione prezzi personalizzati da eseguire su Supabase già attivo

Esegui **una volta** in **Supabase → SQL Editor** tutto il file:

```text
supabase/migrations/20261227_prezzi_personalizzati_clienti.sql
```

È idempotente, non cancella dati e non modifica ordini esistenti. Crea tabella/policy prezzi cliente, snapshot sulle righe ordine, trigger di imposizione prezzo e RPC atomica `approve_profile_with_price`. Prima della migrazione l’app mostra i campi e avvisa che il salvataggio del prezzo speciale richiede la migrazione; il listino standard resta invariato.


## Audit e migliorie operative 2026-12-27

Audit completo di flussi admin/cliente, sicurezza, mobile e performance, con correzioni senza stravolgere l'app:

- **Bug corretto:** l'amministratore può di nuovo aprire **Nuovo ordine** da Ordini/dashboard; prima la sezione nascosta veniva resettata alla dashboard.
- **Ordini atomici:** con la migrazione audit, ordine, riga, consegna/ritiro e notifica admin vengono creati in una sola transazione tramite `create_order_atomic`. Validazioni server: account approvato, cliente proprio o admin, prodotto attivo, minimo 50 per aziende, data non passata, privati solo ritiro e indirizzo per consegne azienda. Il prezzo resta imposto dal database (listino standard o personalizzato).
- **Niente consegne duplicate:** con Supabase la consegna/ritiro è creata dal trigger database e il frontend non la inserisce una seconda volta; indice unico per ordine creato se i dati esistenti non hanno duplicati.
- **Chat/notifiche:** notifica creata dal trigger database insieme al messaggio, senza duplicati per messaggio; il cliente riceve anche notifica quando l'admin cambia stato ordine.
- **Registrazione più utile:** telefono obbligatorio, indirizzo di consegna e P. IVA/CF facoltativi, password nuova di almeno 8 caratteri; indirizzo e P. IVA vengono copiati nella scheda cliente all'approvazione.
- **Dashboard più vera:** saluto in base all'ora e nome account, basi disponibili solo da lotti in magazzino non scaduti, conteggio avvisi coerente, ultimo ordine ordinato per data reale.
- **Cliente:** pulsante **Ripeti ordine**, consegne/ritiri completati non conteggiati come prossimi, chat ordinate con non letti prima.
- **Admin:** creazione fattura direttamente da ordine, CSV ordini arricchito con basi/prezzi/sconto/lotti, backup JSON con data e avviso se una tabella supera 2.000 righe, pulsante installazione app.
- **Performance:** caricamento ordinato per data/rilevanza con limite e rilevazione troncamento, polling leggero ogni 20 secondi con fingerprint economico invece di serializzare tutto lo stato, notifiche marcate lette in parallelo.
- **Accessibilità/modali:** focus trap, ritorno del focus, blocco scroll pagina sotto modale, prevenzione doppio invio nei form generici, avvisi offline/online.
- **Database:** indici aggiuntivi, codice lotto produzione protetto da lock transazionale contro duplicati contemporanei, indici unici HACCP creati solo se non esistono duplicati da verificare.

### Migrazione audit da eseguire su Supabase già attivo

Esegui **una volta** in **Supabase → SQL Editor** tutto il file:

```text
supabase/migrations/20261227_audit_migliorie.sql
```

È idempotente e non cancella dati. Prima dell'esecuzione il frontend usa fallback compatibili, ma ordini atomici, notifiche chat da trigger, copia indirizzo/P. IVA in approvazione e protezioni database complete diventano attivi dopo la migrazione. Il frontend è compatibile prima e dopo la migrazione e non duplica le notifiche chat.

### Limiti residui noti

- Web Push ad app chiusa implementate; restano da deployare Edge Function, secrets e Vault sul progetto Supabase attivo come descritto in fondo.
- Ordini, chat, notifiche, storico cliente, Fidelity, HACCP, consegne, fatture, pagamenti e movimenti sono caricati a pagine con cursore; KPI e totali cliente arrivano da aggregati server. Alcune anagrafiche di riferimento restano in finestra iniziale (clienti/lotti/prezzi/account Fidelity) e vanno paginate se cresceranno oltre la finestra.
- Documenti fiscali/etichette restano da validare con commercialista/consulente HACCP prima dell'uso ufficiale.

### Audit sicurezza/UX — seconda passata (versione 20261227-audit2)

Correzioni incluse nella stessa migrazione `20261227_audit_migliorie.sql` (da eseguire una volta, dopo le migrazioni precedenti; **non** rieseguire migrazioni più vecchie dopo questa, perché potrebbero ripristinare regole superate):

- **Sicurezza RPC:** revoca EXECUTE ad `anon`/`authenticated` per le funzioni interne (fidelity, snapshot tracciabilità, prezzo effettivo) e ad `anon` per tutte le RPC applicative.
- **Ordini cliente:** rimossi gli insert diretti su ordini/righe: i clienti passano solo da `create_order_atomic`; cliente disattivato bloccato; annullamento cliente `nuovo → annullato` funzionante, con liberazione allocazioni e chiusura consegna.
- **Notifiche:** il cliente vede/marca lette solo le proprie (`recipient_role='cliente'`); niente insert notifiche da cliente, solo trigger/RPC.
- **Lotti/pagamenti:** allocazione solo su lotto in magazzino non scaduto, stesso prodotto, entro quantità ordinata, ordine non chiuso; rimozione allocazione vietata se già consegnata; pagamento coerente cliente/fattura e fattura annullata non pagabile; indice unico fattura-per-ordine se dati puliti.

- **Chat:** cliente può modificare solo `read_at`; corpo massimo 2.000 caratteri.
- **Mobile/UX:** modali sopra header/bottom-nav, selettore cliente in chat admin su telefono, niente modalità demo se la libreria dati non si carica (schermata errore con Riprova), avvio con gestione errori, liste ordinate dalla più recente, guard anti-sovrapposizione caricamenti con banner se dati non aggiornati, navigazione con scroll in alto e hash `#sezione`, approvazione controllata automaticamente, icone PWA quadrate PNG (180/192/512/maskable) derivate dal logo originale con margine nero, service worker più robusto, CSV protetti da formula injection.

Limiti residui aggiuntivi: costi prodotto (`unit_cost`) ancora leggibili via API da clienti approvati (serve vista/colonne limitate); backup JSON letto a blocchi server da 1.000 righe, senza account Auth/Vault/Storage e senza ripristino Supabase automatico; password movimenti magazzino solo protezione interfaccia.


## Web Push reali — attivazione Supabase

Versione frontend/cache corrente: `20270102-profilo-cliente1` (la sezione Web Push è stata introdotta in una versione precedente).

Card dashboard telefono ridimensionate: icona sopra il testo, tipografia `clamp()`, parole non spezzate e valori come `0 punti` / `0,00 €` su una riga, griglia a due colonne senza scorrimento laterale.

File da pubblicare: tutto il contenuto del repository **tranne** `.push-secrets.local.json` e file `.env*` (inclusi `index.html`, `styles.css`, `app.js`, `config.js`, `manifest.webmanifest`, `sw.js`, `assets/*`, `README.md`, `supabase/schema.sql`, `supabase/config.toml`, `supabase/functions/send-push/index.ts`, `supabase/migrations/*.sql`).

**Non pubblicare mai** `.push-secrets.local.json`: contiene VAPID privata e segreto webhook ed è escluso da `.gitignore`.

### 1. Migrazione database

Esegui una volta in **Supabase → SQL Editor**:

```text
supabase/migrations/20261227_web_push.sql
```

La migrazione è idempotente, abilita `pg_net`, aggiorna `push_subscriptions`, crea la RPC sicura `claim_push_subscription`, la notifica admin per nuove registrazioni e il trigger che chiama l’Edge Function a ogni nuova notifica in-app.

### 2. Secrets Edge Function

In **Supabase → Edge Functions → Secrets** inserisci i valori dal file locale protetto `.push-secrets.local.json`:

```text
VAPID_PUBLIC_KEY
VAPID_PRIVATE_KEY
VAPID_SUBJECT
PUSH_WEBHOOK_SECRET
```

`SUPABASE_URL`, `SUPABASE_ANON_KEY` e la chiave server/service-role sono fornite automaticamente da Supabase all’Edge Function: non vanno messe nel frontend o nel repository.

### 3. Deploy Edge Function

Deploya `supabase/functions/send-push/index.ts` con nome **`send-push`** e **Verify JWT disattivato** (`--no-verify-jwt` da CLI oppure opzione equivalente in dashboard). La funzione verifica da sé:

- `x-push-webhook-secret` per gli eventi reali dal trigger database;
- JWT dell’utente per la **push di prova**, inviata solo ai suoi dispositivi.

### 4. Vault per il trigger database

In SQL Editor crea/aggiorna due secrets Vault usando i valori del file locale protetto:

```sql
select vault.create_secret(
  'https://rvxgobzazbqdqogosvge.supabase.co/functions/v1/send-push',
  'push_function_url'
);
select vault.create_secret(
  'VALORE_PUSH_WEBHOOK_SECRET_DAL_FILE_LOCALE',
  'push_webhook_secret'
);
```

Se un secret Vault esiste già, usa `vault.update_secret` con il suo UUID invece di crearne un duplicato. Non scrivere il valore reale in file del repository.

### 5. Prova

1. Pubblica il frontend aggiornato e ricarica/riapri l’app.
2. Da admin apri **Altro → Attiva notifiche push** e concedi il permesso.
3. Premi **Invia push di prova**, chiudi l’app e verifica l’arrivo.
4. Ripeti con un cliente; su iPhone/iPad prima aggiungi l’app alla schermata Home e aprila dall’icona.
5. Verifica un nuovo ordine/chat: la push deve arrivare solo al destinatario e aprire la sezione corretta.

Tutto resta nei piani gratuiti GitHub Pages + Supabase Free, entro i limiti del piano.

### Ordine prodotti: Classica per prima (versione 20261227-classica1)

La base **Classica** è sempre il prodotto principale: compare per prima in dashboard/vetrina cliente, nuovo ordine (selezione predefinita), approvazioni, prezzi personalizzati, elenco prodotti e produzione. Il riconoscimento non dipende solo dallo SKU `BASE-30-CLASSICA`: valgono anche varianti di nome come “Classica”, “Base classica” o “Pizza Classica”. Le basi speciali restano selezionabili dopo le altre; i prodotti non attivi sono esclusi da ordine/approvazioni/prezzi, mostrati come “Non attivo” nell’elenco admin e riattivabili da **Prodotti → Modifica → Stato prodotto**. Prezzi invariati; nessuna migrazione Supabase necessaria.

### Fornitore ingredienti evidente (versione 20261227-fornitore1)

Nei form **Ingrediente arrivato**, **Modifica ingrediente** e **Aggiungi/Modifica lotto** il campo **Fornitore** è ora nella schermata principale (non più nascosto in “Altri dati”). Suggerisce i fornitori già usati e accetta anche un nuovo fornitore scritto liberamente. Se l’ingrediente esiste già, il fornitore viene compilato automaticamente e può essere cambiato; il valore viene salvato sull’ingrediente collegato al lotto. Nessuna migrazione Supabase necessaria.

### Area Fornitori (versione 20261227-fornitori1)

In **Altro → Fornitori** (solo amministratore) Massimo gestisce l’anagrafica completa dei fornitori: nome/ragione sociale, referente, telefono, WhatsApp, email, sito, indirizzo/città/CAP/provincia, P. IVA, codice fiscale, SDI/PEC, IBAN (mostrato mascherato nella scheda), note pagamento, tempi di consegna, ordine minimo, note e stato attivo/non attivo. La lista è cercabile e ogni scheda mostra ingredienti collegati, lotti recenti, quantità ricevute e spesa registrata dai costi lotto/ingrediente, con pulsanti Chiama, WhatsApp, Email e Mappa. Modifica ed eliminazione sono sempre disponibili; l’eliminazione chiede conferma forte e conserva ingredienti, lotti e nome storico scollegando solo `supplier_id`.

Nei form **Ingrediente arrivato**, **Modifica ingrediente** e **Aggiungi/Modifica lotto** il fornitore si sceglie dall’area Fornitori oppure si crea al volo con nome, telefono ed email. Vengono salvati sia `ingredients.supplier_id` sia il nome leggibile `ingredients.supplier`.

Migrazione da eseguire una volta in Supabase SQL Editor: `supabase/migrations/20261227_fornitori.sql`. Crea `suppliers` con RLS solo admin, aggiunge `ingredients.supplier_id`, popola i fornitori dai nomi già presenti negli ingredienti e li collega senza perdere dati.


### Menja Club (versione 20261227-menja-club1)

Menja Club facoltativo a 10,00 € solo per clienti privati, mai aziende: richiesta dalla Fidelity con chat/notifica admin, attivazione admin dopo incasso al ritiro, buono benvenuto, punti doppi automatici per 30 giorni, buono compleanno, offerte in anteprima, buoni anti-doppio-uso e impostazioni modificabili. Migrazione: `supabase/migrations/20261227_menja_club.sql`.

### Ordini senza fascia oraria cliente e simulazione (versione 20261227-ordini-simulazione1)

I clienti privati e aziende non vedono né scelgono una fascia oraria nel nuovo ordine, nelle schede ordine, nei ritiri/consegne o nella conferma stampabile. La fascia resta solo campo interno facoltativo per l'amministratore. Il server accetta ordini senza fascia e, con la migrazione `20261227_ordini_senza_fascia_clienti.sql`, azzera eventuali fasce inviate da account cliente.

Il nuovo ordine mostra sempre una simulazione aggiornata in tempo reale con cliente, prodotto, quantità, prezzo unitario, subtotale, IVA aziende, totale, data e modalità. Il pulsante **Simula senza salvare** conferma il riepilogo senza creare ordini o dati. Corretto anche il cambio cliente admin: quantità minima, passo quantità, modalità e note si aggiornano secondo privato/azienda; l'indirizzo è richiesto solo per consegna aziendale.

### Prezzo standard Classica garantito (versione 20261227-prezzo-classica1)

La Classica senza prezzo personalizzato costa sempre **3,50 € ai privati** e **3,00 € + IVA alle aziende**, anche se i campi prezzo del record prodotto fossero stati alterati: il frontend impone il listino standard per la Classica e la simulazione indica esplicitamente “listino standard” oppure “prezzo personalizzato (listino …)”. Un prezzo diverso per un privato può quindi derivare solo da un prezzo personalizzato salvato per quel cliente/prodotto. Migrazione `supabase/migrations/20261227_prezzo_classica_standard.sql`: riallinea il prodotto Classica nel database e aggiunge un trigger che mantiene 3,00/3,50 a ogni inserimento/modifica prodotto; i prezzi personalizzati cliente restano validi.


### Calendario per la data ordine (versione 20261227-calendario-ordini1)

Nel nuovo ordine cliente (privato e azienda) e nell'ordine manuale amministratore la data di consegna/ritiro si sceglie dal **calendario nativo** del telefono o del PC: basta toccare il campo data oppure il pulsante **Calendario**, senza doverla scrivere manualmente. Sotto il campo l'app mostra sempre la data scelta in italiano per esteso (es. “domenica 27 dicembre 2026”). La data iniziale è oggi, le date passate sono bloccate (`min` = oggi) e l'invio senza data o con data passata viene rifiutato con messaggio chiaro. Lo stesso calendario è usato nella gestione admin dell'ordine e della consegna/ritiro e, in generale, nei campi data dei form (fatture, pagamenti, data di nascita, ecc.). Nessuna migrazione Supabase necessaria.


### Storico ordini nella scheda cliente (versione 20261227-storico-clienti1)

In **Clienti** (solo amministratore) il nome del cliente e il pulsante **Storico ordini** aprono la scheda completa del singolo cliente. La scheda mostra contatti, prezzo base, azioni rapide e riepilogo con ordini totali, basi ordinate, totale speso, ultimo ordine e stato pagamenti/fatture. Lo storico è cronologico dal più recente e per ogni ordine mostra data, prodotti e quantità, subtotale, IVA, totale, stato, consegna/ritiro, lotti assegnati, fattura, pagamenti registrati e note. Sono disponibili ricerca libera e filtri per stato e periodo; da ogni ordine si possono aprire dettaglio completo, gestione admin, conferma stampabile e **Ripeti ordine** quando cliente e prodotto sono attivi e l'ordine è ripetibile in modo coerente. Usa solo dati già presenti: nessuna migrazione Supabase necessaria.

### Spunta Pagato nell'ordine (versione 20261227-ordine-pagato1)

Ogni ordine mostra chiaramente lo stato **Pagato**, **Da pagare** o **Pagato in parte**. Solo l'amministratore può modificare la spunta, disponibile in lista ordini, dettaglio/gestione ordine e storico ordini nella scheda cliente; il cliente vede lo stato nelle proprie card/dettagli ma non può cambiarlo. Toccando la spunta si apre un pannello rapido con totale, già pagato e residuo: metodo e data pagamento sono facoltativi (predefiniti Contanti e oggi).

Spuntando **Pagato**, la RPC atomica `set_order_paid` crea la fattura collegata se manca (o riattiva quella annullata), allinea l'importo al totale ordine se necessario e registra solo il residuo mancante, senza duplicati anche con click ripetuti o pagamenti parziali già presenti. Togliendo la spunta, i pagamenti creati dalla spunta vengono annullati e conservati nello storico con data/motivo, ripristinando l'eventuale parziale precedente; se l'ordine era stato pagato manualmente o si annullano i parziali, vengono annullati tutti i pagamenti attivi collegati dopo conferma. La fattura creata dalla spunta viene annullata, non cancellata; le altre fatture tornano da pagare/parzialmente pagate in base ai pagamenti attivi.

Sono disponibili filtri **Solo pagati / Solo da pagare / Pagati in parte** in Ordini e nello storico cliente. Dashboard, avvisi, statistiche, scheda cliente e area cliente calcolano incassato/da incassare dagli ordini validi più le fatture non collegate, senza doppio conteggio. Migrazione idempotente da eseguire una volta in Supabase SQL Editor: `supabase/migrations/20261227_ordine_pagato.sql`. Aggiunge storico annulli pagamenti (`voided_at`, `void_reason`, `source`, `order_id`), RPC admin `set_order_paid`, RLS esistente (admin gestisce, cliente legge solo i propri) e notifica cliente al cambio stato.

### Promemoria ordini di domani (versione 20261227-promemoria-domani1)

Solo l'amministratore riceve, il giorno prima di ogni consegna/ritiro, un avviso in-app e una Web Push (se le push sono attive sul suo dispositivo). Il cliente non riceve questo promemoria. In dashboard admin la sezione **Avvisi domani** elenca gli ordini del giorno successivo con cliente, basi, modalità, totale e stato; **Impostazioni promemoria** permette di attivare/disattivare l'avviso e scegliere l'orario, predefinito **18:00 Europe/Rome**.

Backend gratuito: migrazione idempotente `supabase/migrations/20261227_promemoria_ordini_domani.sql`. Crea `order_reminder_settings` (RLS solo admin), chiave anti-duplicato `reminder_key` sulle notifiche, funzione `create_tomorrow_order_reminders` e job pg_cron ogni 15 minuti. Il cron gira in UTC ma la funzione converte sempre in Europe/Rome, quindi gestisce automaticamente ora solare/legale (DST). La notifica inserita attiva il trigger Web Push esistente verso l'Edge Function `send-push`: non servono nuovi segreti, si riusano VAPID/Vault già configurati. Se l'ordine viene spostato, annullato o completato, i promemoria non validi vengono rimossi; un ordine creato/spostato a domani dopo l'orario genera subito l'avviso, sempre senza duplicati per ordine/data.

Setup: eseguire la migrazione una volta in Supabase SQL Editor. Se pg_cron non fosse abilitato nel progetto, abilitarlo da Supabase Dashboard → Database → Extensions e rieseguire la migrazione; verificare poi in SQL Editor `select jobname,schedule,active from cron.job where jobname='menja-order-reminders-tomorrow';`.


### Collegamento a cliente esistente ed email/telefono obbligatori (versione 20261230-cliente-esistente1)

In registrazione **email e numero di telefono sono obbligatori per tutti**, privati e aziende, con validazione italiana/internazionale e messaggi chiari. Gli account già esistenti senza telefono non vengono bloccati. Per i **privati è obbligatoria anche la data di nascita**, scelta dal calendario (età 14–110 anni), per Fidelity, Menja Club a pagamento e buono compleanno; le aziende non la inseriscono. La data viene salvata in profilo e scheda cliente, integrata se il cliente esistente ne è privo e mai sovrascritta in caso di conflitto, che viene segnalato in Approvazioni e con notifica admin. È visibile solo all'amministratore e al cliente stesso tramite RLS.

In **Approvazioni**, se nome+cognome (o nome azienda/contatto) normalizzati e telefono normalizzato coincidono con un cliente già in archivio dello stesso tipo, l'app mostra **“Cliente già in archivio: collegamento automatico”** e collega l'account a quella scheda senza doppioni, completando solo email, telefono, indirizzo, P. IVA/CF e contatto mancanti. Storico ordini, prezzi personalizzati, Fidelity, Menja Club e chat restano invariati. Normalizzazione: maiuscole, accenti, punteggiatura, forme societarie comuni, spazi e prefissi +39/0039.

Se coincide solo nome, solo telefono o solo email, oppure ci sono più candidati/tipo diverso/cliente già collegato a un altro account, non avviene alcun collegamento automatico: Massimo sceglie **Collega a cliente esistente** oppure **Crea un nuovo cliente**. La RPC atomica `approve_profile_with_price` applica le stesse regole lato server, blocca account già collegati a un altro profilo approvato e impedisce duplicati. Migrazione idempotente: `supabase/migrations/20261230_collegamento_cliente_esistente.sql`.


### Clienti compatti in un'unica riga (versione 20261230-clienti-compatti1)

La sezione **Clienti** usa ora una lista ad alta densità: su PC ogni cliente occupa una sola riga compatta con nome, tipo, stato attivo/non attivo, telefono, email, prezzo base, numero ordini, totale speso, ultimo ordine e azioni essenziali a icona con tooltip ed etichette accessibili. Referente, indirizzo, P. IVA/CF e data di nascita restano nella scheda completa, apribile dal nome o dall'icona Storico. Su telefono la stessa riga si riorganizza in blocchi compatti senza scorrimento laterale e senza parole spezzate; le sei azioni restano raggiungibili in una barra di icone. Ricerca e filtri per tipo/stato, Storico ordini, nuovo ordine, prezzo/sconto, modifica, chat e attiva/disattiva restano disponibili. Nessuna migrazione Supabase necessaria.


### Punti Fidelity nella scheda cliente (versione 20261230-punti-scheda1)

Aprendo un cliente dalla lista compatta, la scheda mostra subito il pannello **Punti totalizzati** per i privati: saldo attuale, punti maturati, punti usati (con quelli per premi riscattati), punti in scadenza (entro 30 giorni e prima scadenza), basi gratuite disponibili dai punti, stato Menja Club (attivo/richiesto, punti doppi, buoni disponibili/usabili da admin) e storico movimenti punti. Così Massimo può verificare e aggiornare i punti anche se il cliente non ha l'app con sé. Per le **aziende** il pannello dice chiaramente **Non applicabile**: nessun punto, premio o Menja Club.

Il pulsante **Aggiorna punti** (anche in Fidelity privati) permette di **aggiungere**, **togliere** o **impostare il saldo totale**, con anteprima saldo attuale → nuovo saldo, **motivo obbligatorio** e doppia conferma: prima "Controlla e conferma", poi il pulsante mostra il passaggio di saldo e va premuto di nuovo; modificare un campo richiede una nuova conferma. L'invio è anti-doppio: pulsante disabilitato durante il salvataggio e chiave di idempotenza univoca sul movimento.

Backend: nuova RPC atomica admin `admin_update_fidelity_points` (migrazione idempotente `supabase/migrations/20261230_punti_cliente_scheda.sql`, da eseguire una volta in Supabase SQL Editor). Rifiuta le aziende lato server, applica prima le scadenze, blocca la riga account, registra il movimento con motivo e notifica il cliente. Se la migrazione non è ancora stata eseguita, l'app ripiega automaticamente sulla RPC esistente `admin_adjust_fidelity_points` con la variazione calcolata. RLS invariata: admin tutto, privato solo i propri punti, aziende escluse.

### Allarme notifiche admin — 2 sirene (versione 20261230-allarme-notifiche1)

Per l'amministratore, nuove notifiche (nuovo ordine, nuova registrazione da approvare, nuovo messaggio cliente, richiesta Menja Club, promemoria e altre notifiche admin) fanno partire ad app aperta una **sirena forte WebAudio di esattamente 2 cicli** (salita/discesa, circa 3,1 secondi totali), poi l'allarme **si ferma da solo**: non è infinito e non si ripete finché non arriva una nuova notifica diversa. Compare un banner ben visibile con **Apri** e **Ferma allarme**; aprendo la notifica/sezione collegata o il centro notifiche l'allarme si ferma subito. La notifica resta non letta in Dashboard/Avvisi e nel badge finché Massimo non la legge/gestisce.

Impostazioni in **Altro → Allarme notifiche** (e sidebar su computer): **Attiva suono allarme** per dispositivo, **volume**, **Prova allarme** e **Ferma allarme**. Le impostazioni sono salvate nel browser/telefono usato. La prima volta serve un tocco su Prova allarme o un'altra interazione per sbloccare l'audio, come richiesto dai browser; dopo lo sblocco, con app aperta le nuove notifiche suonano automaticamente. Anti-duplicati: realtime, polling e messaggio dal service worker usano la stessa chiave notifica/messaggio, le notifiche già presenti all'accesso non suonano, le chat già aperte/lette e le azioni proprie dell'admin non fanno partire l'allarme.

Ad **app chiusa** la Web Push admin usa `requireInteraction`, `renotify`, vibrazione lunga, tag per tipo (`menja-admin-ordine`, `menja-admin-registrazione`, `menja-admin-chat`, ecc.) e azione **Apri**: resta visibile finché non viene toccata/chiusa. Limite del sistema: il suono della push a app chiusa dipende da Android/Windows (volume notifiche, suoneria assegnata a Menja i Mut/Chrome, silenzioso e Non disturbare); l'app/service worker **non può bypassare silenzioso o Non disturbare** né imporre una suoneria personalizzata. Per sentirla forte, impostare su telefono/computer suoneria alta e notifiche urgenti/consentite per Menja i Mut/Chrome. Nessuna migrazione Supabase necessaria.

### Notifiche compleanno — solo Menja Club attivi (versione 20261230-compleanni-club1)

Massimo riceve la notifica di compleanno **solo per i clienti privati con Menja Club attivo**. Per gli altri clienti — solo Fidelity, Menja Club richiesto/scaduto/non attivo, aziende o privati senza data di nascita — compleanno e buono **non spettano** e **non arriva nessuna notifica compleanno** a Massimo; non compaiono nemmeno nella sezione Dashboard **🎂 Compleanni oggi** né nell'avviso **Compleanni oggi**.

Ogni giorno, dalle **08:00 Europe/Rome**, il controllo automatico crea per ciascun Menja Club attivo che compie gli anni: notifica admin in Dashboard/Avvisi e centro notifiche con nome, età calcolata e stato del buono compleanno, Web Push sul telefono/computer e, ad app aperta, allarme con **2 sirene** che si ferma da solo. Dai pulsanti **Apri cliente**, **Chat** e **Auguri** Massimo apre la scheda, scrive al cliente o invia in chat gli auguri precompilati (con conferma e anti-doppio invio nello stesso anno). La notifica compleanno resta non letta finché Massimo non usa una di queste azioni.

Il buono compleanno viene creato/verificato con la funzione Menja Club esistente, senza duplicarlo: la notifica indica se è disponibile (1 base gratis, con scadenza), già usato, scaduto o in arrivo. Anti-duplicato: una sola notifica per cliente/anno (`birthday_key`). Chi è nato il **29 febbraio** viene festeggiato il **28 febbraio** negli anni non bisestili, come già previsto per il buono.

Backend gratuito: migrazione idempotente `supabase/migrations/20261230_notifiche_compleanno.sql`, da eseguire una volta in Supabase SQL Editor. Aggiunge chiavi anti-duplicato sulle notifiche, funzione giornaliera `create_customer_birthday_notifications` e job pg_cron `menja-customer-birthdays` ogni 15 minuti (la funzione agisce solo dalle 08:00 Europe/Rome, gestendo ora solare/legale); la notifica inserita attiva il trigger Web Push esistente, senza nuovi segreti. Test sicuro solo admin: `select public.admin_test_customer_birthday_notifications(current_date, true);` mostra l'anteprima senza scrivere nulla; con `false` crea le notifiche della data scelta, sempre senza duplicati e solo per Menja Club attivi. Verifica cron: `select jobname,schedule,active from cron.job where jobname='menja-customer-birthdays';`.


### Menu sinistro che resta dov'è (versione 20261230-menu-scroll1)

Il menu a sinistra **rimane nella posizione in cui Massimo lo lascia**: se scende nel menu e poi cambia sezione, arriva un aggiornamento realtime/polling, si apre o si chiude una modale, la sidebar non torna più in alto e la selezione resta visibile dov'era. La posizione di scroll viene ricordata per la sessione sul dispositivo (sessionStorage) e ripristinata a ogni render, perché la sidebar viene ricreata a ogni aggiornamento della pagina. La voce attiva viene riportata in vista solo se è fuori dall'area visibile, con il minimo spostamento possibile: mai un ritorno in alto automatico. Stesso principio per il menu **Altro** sul telefono: riaprendolo si ritrova la posizione lasciata. Navigando da una voce del menu il cassetto mobile si chiude come prima, ma la posizione del menu resta memorizzata. Nessuna migrazione Supabase necessaria.

### Ordine minimo privati: 2 basi (versione 20261230-minimo-privati2)

Per i **privati l'ordine minimo è 2 basi**: non è possibile scegliere 1 sola base. Nel nuovo ordine (cliente privato e ordine manuale admin per un privato) quantità iniziale, stepper e input partono da 2 e non scendono sotto 2; dashboard, vetrina ordine, riepilogo prezzi, simulazione e hint dicono chiaramente **minimo 2 · ritiro** / **Ordine minimo 2 basi: non puoi scegliere 1**. La validazione è sul **totale** dell'ordine (`validateOrderMinimum`): con più prodotti conta la somma delle quantità, che deve essere almeno 2. **Ripeti ordine** di un vecchio ordine da 1 base viene portato automaticamente a 2 con avviso. Prezzi invariati (privati 3,50 €, ritiro) e **aziende invariate: minimo 50 basi, 3,00 € + IVA, consegna**.

Backend anti-bypass: migrazione idempotente `supabase/migrations/20261230_minimo_privati_2.sql`, da eseguire una volta in Supabase SQL Editor. Aggiunge trigger differiti a fine transazione (`validate_order_minimum_total`) su righe ordine e ordine: se il totale finale è sotto il minimo (privati < 2, aziende < 50) la transazione viene rifiutata con messaggio chiaro, anche via `create_order_atomic` o insert diretto; un multi-prodotto 1+1 nella stessa transazione è valido. Ordini annullati, ordini ancora senza righe e normali cambi di stato di ordini storici non vengono bloccati; cambio cliente o riattivazione di un annullato rivalidano il totale. Nello `schema.sql` completo `create_order_atomic` rifiuta subito anche la quantità singola privata sotto 2.

### Completamento obbligatorio dati clienti già registrati (versione 20261230-dati-obbligatori2)

I clienti già registrati che non hanno ancora tutti i dati obbligatori, **al prossimo accesso** vedono la schermata **Completa i tuoi dati** prima di poter usare l'area o ordinare. Per **tutti** (privati e aziende) sono obbligatori **email e numero di telefono**; per i **privati** è obbligatoria anche la **data di nascita** (calendario, età 14–110 anni, per Fidelity/Menja Club/buono compleanno), mentre le **aziende non la inseriscono**. I dati già presenti in profilo o scheda cliente sono precompilati e vengono sincronizzati su entrambe senza creare doppioni; un account approvato senza scheda viene collegato a una scheda esistente univoca (nome+telefono o email coincidente) oppure la scheda viene creata una sola volta, mentre un possibile doppione ambiguo viene segnalato invece di duplicare. **L'amministratore non viene mai bloccato.**

Se il cliente inserisce un'**email diversa da quella di accesso**, l'app lo avvisa e chiede conferma: la nuova email viene salvata come **email di contatto** (`profiles.contact_email` + `customers.email`), il **login resta con l'email attuale** (non si rompe) e Massimo riceve una notifica admin. Se email/telefono coincidono anche con un'altra scheda, l'admin riceve una notifica **Dati cliente da verificare** per controllare l'eventuale doppione.

In **Clienti** (riga compatta e scheda), **Approvazioni** (registrazioni in attesa e utenti approvati) e **Chat** compare il badge **⚠ Dati mancanti: …** con i campi mancanti e, quando esiste la scheda cliente, il pulsante **Sollecita in chat**: invia un messaggio precompilato con i dati mancanti più notifica/push al cliente, con conferma e avviso anti-spam se già sollecitato nelle ultime 24 ore.

Backend gratuito: migrazione idempotente `supabase/migrations/20261230_completamento_dati_clienti.sql`, da eseguire una volta in Supabase SQL Editor. Aggiunge `profiles.contact_email`, validazioni email/telefono/data di nascita lato server, RPC atomica `complete_my_customer_data` (solo il cliente stesso, RLS invariata) e trigger anti-bypass sugli ordini creati dai clienti con dati incompleti; gli ordini creati dall'admin non vengono bloccati.

Hotfix 30/12/2026: se un cliente vede `column reference "customer_type" is ambiguous` completando i dati, eseguire una volta `supabase/migrations/20261230_fix_customer_type_ambiguous.sql`. La causa era la variabile PL/pgSQL `customer_type` con lo stesso nome della colonna `profiles.customer_type`; la funzione corretta usa `v_customer_type` e un UPDATE qualificato con alias. L'hotfix è idempotente e non modifica dati esistenti.


### Monitoraggio memoria database Supabase (versione 20261230-memoria-database1)

Massimo viene avvisato prima che la memoria del database arrivi al limite. In **Dashboard** e in **Backup/Impostazioni → Spazio database** l'indicatore mostra MB usati, MB di riferimento, percentuale, spazio restante stimato, barra con tacche al **70%, 85% e 95%** e le tabelle pubbliche più grandi con righe stimate. Il riferimento è il piano Supabase **Free: 500 MB**; la percentuale è una **stima** e il limite reale dipende dal piano attivo. Il calcolo usa `pg_database_size` e include tabelle, indici e schemi di sistema/auth; non include file Storage, banda o backup.

Controllo automatico giornaliero alle **08:00 Europe/Rome** tramite pg_cron. Al superamento di **70%, 85% o 95%** Massimo riceve notifica admin in Dashboard/Avvisi, Web Push e, ad app aperta, allarme con **2 sirene**; anti-duplicato per soglia/mese (`storage_key`), così arriva al massimo un avviso per soglia al mese. Se più soglie vengono saltate insieme, solo la più alta resta non letta e fa partire push/allarme. I consigli compaiono solo quando servono: al 70% controllo tabelle e preparazione archiviazione/paginazione; all'85% backup, archiviazione/pulizia storico e paginazione, piano a pagamento solo se serve davvero; al 95% intervento immediato e valutazione piano prima del blocco.

Backend gratuito: migrazione idempotente `supabase/migrations/20261230_monitoraggio_memoria_database.sql`, da eseguire una volta in Supabase SQL Editor. Aggiunge RPC sicura solo admin `admin_database_storage_status`, chiavi anti-duplicato sulle notifiche, funzioni di controllo e job pg_cron `menja-database-storage-daily`; all'attivazione fa subito un controllo e avvisa se una soglia è già superata. Test sicuro solo admin senza scrivere: `select public.admin_test_database_storage_alerts(true);`. Verifica cron: `select jobname,schedule,active from cron.job where jobname='menja-database-storage-daily';`.


### Audit anomalie 30/12/2026 (versione 20261230-audit1)

Controllo completo codice/SQL/RLS/mobile/backup. Correzioni sicure applicate localmente:

- **Approvazione clienti:** stessa ambiguità `customer_type` già vista nel completamento dati era presente anche in `approve_profile_with_price`; variabile rinominata `v_customer_type` in schema, migrazione collegamento e nuova migrazione `supabase/migrations/20261230_audit_anomalie.sql` (da eseguire una volta in Supabase).
- **Push:** endpoint accettati solo dai provider noti (Google FCM, Mozilla, Apple, Windows); niente INSERT/UPDATE diretti su `push_subscriptions` (solo RPC `claim_push_subscription` + lettura/cancellazione proprie).
- **Chat/notifiche/ordini:** cliente aggiorna solo `read_at`; riferimenti chat solo a propri ordini/lotti/Club; annullamento ordine cliente non può alterare totale/data/cliente.
- **Fidelity/Club:** cron giornaliero `menja-fidelity-club-daily` per scadenza punti e refresh Club; timezone database `Europe/Rome` per date intorno a mezzanotte.
- **Ordini/lotti/scheda:** profilo approvato senza scheda non può ordinare per altri (`is distinct from`); ricalcolo totali cliente consentito con whitelist (annullamento solo stato); allocazioni limitate alla quantità del singolo prodotto anche in UI; lotti scaduti non assegnabili; consumo ingredienti solo >0 con avviso scadenza; cliente disattivato bloccato in app; push scollegate localmente se il logout non riesce a rimuoverle dal server; banner globale se dati troncati a 2.000 righe; escaping card/avvisi dashboard. Scheda cliente: account non approvato non la modifica e data di nascita già registrata non è spostabile dal cliente (correzione admin).
- **Frontend:** schermata dedicata nuova password dopo reset; backup JSON avvisa se movimenti magazzino bloccati/troncati e dichiara completezza; polling completo ogni 60 secondi (realtime resta immediato) per risparmiare banda gratuita; fingerprint dati su tutte le righe; CSV protetti anche con spazi iniziali; service worker non attiva cache senza guscio app.

Limiti residui prioritari: costi prodotto leggibili da clienti approvati via API, procedura di ripristino backup provata, libreria Supabase CDN da fissare a versione esatta/SRI o copiare nel repo, test automatici/CI assenti.


### Paginazione storico 31/12/2026 (versione 20261231-paginazione2)

Massimo ha approvato la paginazione di ordini, chat, notifiche e storico. L'app non carica più 2.000 righe per tabella:

- **Caricamento iniziale per ruolo/sezione:** ordini recenti 50 più ordini aperti, chat recenti 50, notifiche recenti 50, Fidelity 50, HACCP ultime 62 giornate, consegne/fatture/pagamenti/movimenti 100; relazioni (righe ordine, allocazioni, fatture, consegne, pagamenti, controlli HACCP) caricate solo per gli ID già in pagina.
- **Cursore stabile `(created_at,id)`** (movimenti magazzino: `(movement_date,id)`, perché `stock_movements` non ha `created_at`): pulsanti **Carica altri ordini**, **Carica messaggi precedenti**, **Carica notifiche precedenti**, storico cliente, Fidelity, HACCP, consegne, fatture, pagamenti e movimenti magazzino. Realtime/polling fondono le righe per ID senza duplicati e conservano le pagine già caricate.
- **Ricerca/filtri server:** ordini e storico cliente interrogano Supabase per cliente, stato, periodo e testo/data; il filtro pagamento resta verificato sulle relazioni della pagina caricata. Chat caricata per conversazione (ultimi 50, poi precedenti); notifiche recenti più storico a pagine.
- **Aggregati RPC:** `pagination_dashboard_aggregates`, `pagination_customer_aggregates`, `pagination_chat_summaries` calcolano KPI, stock basi, ingredienti sotto soglia, incassato/da incassare, non letti, totali/basi/spesa/ultimo ordine per cliente e riepiloghi chat. Admin vede tutto; cliente solo la propria scheda (controllo server, oltre a RLS).
- **Backup/CSV completi:** lettura server a blocchi `range` da 1.000 righe fino a esaurimento; backup dichiara conteggi e completezza (movimenti omessi solo se bloccati). Non include Auth/Vault/Storage e il ripristino Supabase resta da provare.
- **Migrazione:** `supabase/migrations/20261231_paginazione_storico.sql`, idempotente, da eseguire una volta in Supabase SQL Editor prima/durante la pubblicazione frontend. Aggiunge indici cursore e le tre RPC aggregate; stessa logica in `supabase/schema.sql`.
- **Limiti residui:** anagrafiche di riferimento in finestra iniziale (clienti 500, lotti/ingredienti 500, prezzi/account Fidelity 1.000, produzioni 100); filtro pagamento ordini applicato alla pagina; ricerca nome cliente usa clienti caricati; costi prodotto ancora leggibili via API da clienti approvati.

- **Correzione 31/12/2026 (20261231-paginazione2):** indice movimenti su `(movement_date,id)` (la prima migrazione falliva per `created_at` inesistente su `stock_movements`, rollback completo); dashboard admin non si blocca più senza RPC paginazione (`statsPaid` definito con fallback sui dati caricati); cursore/ordinamento movimenti su `movement_date`; backup/CSV ordinati per chiave primaria stabile.

### Produzione rapida 31/12/2026 (versione 20261231-produzione1)
- Schermata unica mobile-first ispirata a shop-floor Odoo/Katana/MRPeasy/FlexiBake: chip prodotto (Classica prima), stepper quantità grande con preset 50/100/150/200, scarti, lotto e scadenza automatici in anteprima.
- Ingredienti calcolati da ricetta per base (preset Classica farina 0,167 kg, acqua 0,105 kg, sale 0,005 kg, lievito 0,002 kg, assorbitore/busta 1 pz; additivi non preimpostati) con semaforo verde/giallo/rosso, lotto fornitore FEFO e disponibilità. Ricetta modificabile in «Dettagli e ricetta», salvata sul dispositivo (localStorage), nessuna migrazione.
- Fasi facoltative con timer (Impasto/Lievitazione/Forno/Confezionamento) salvate nelle note; azioni in pochi tocchi: Completa e carica lotto / Avvia / Pianifica. Al completamento scarico ingredienti automatico FEFO (disattivabile), con conferma se insufficienti; nessun doppio scarico se consumi già registrati.
- Storico a schede con Modifica/Completa nella stessa schermata, Ingredienti manuali ed Elimina admin con conferma forte invariati.

### Scelta lotti materie prime in Produzione 31/12/2026 (versione 20261231-produzione2)
- Per ogni ingrediente, default **Automatico FEFO**: usa prima il lotto in scadenza e, se non basta, ripartisce automaticamente sui lotti successivi.
- Pulsante **Scegli lotti** (dettagli collassati): elenco lotti fornitore con fornitore, scadenza e disponibilità; lotti scaduti/esauriti visibili ma non selezionabili. **Scegli io i lotti** parte dalla ripartizione FEFO modificabile: selezione multipla con checkbox e quantità esatta da ciascun lotto, **Ripartisci automaticamente** per adeguare alla quantità prodotta, **Torna automatico FEFO** per annullare la scelta manuale.
- Totale selezionato vs necessario sempre visibile, con avvisi **Mancano/Eccesso** e blocco se una quantità supera la giacenza o il lotto è scaduto; al completamento conferma esplicita se selezionato insufficiente o in eccesso.
- Al completamento scarica esattamente i lotti/quantità selezionati tramite `consume_ingredient_lot` e `production_ingredient_usages` (tracciabilità lotto basi → lotti fornitore invariata); anti doppio scarico: consumi già registrati per la produzione vengono sottratti lotto per lotto, quindi una ripresa dopo errore parziale scarica solo il residuo. Nessuna migrazione necessaria.


### Kg usati e kg persi per lotto in Produzione 31/12/2026 (versione 20261231-produzione3)
- Correzione segnalata da Massimo: in **Produzione → Scegli lotti** i campi kg erano disabilitati finché non si premeva **Scegli io i lotti**. Ora i campi sono **sempre visibili e modificabili**, grandi su telefono, con stepper −/+; toccare o scrivere in un campo attiva subito la modalità manuale partendo dalla ripartizione FEFO.
- Per ogni lotto materia prima due quantità separate: **Usati in produzione** e **Persi / buttati** (es. kg caduti a terra), con **motivo perdita facoltativo**. Il necessario ricetta e gli avvisi **Mancano/Eccesso** confrontano solo gli usati; lo **scarico magazzino = usati + persi** e non può superare la giacenza del lotto. Lotto scaduto: non usabile in produzione, ma registrabile come perso/buttato.
- Al completamento conferma esplicita se ci sono kg persi. Tracciabilità lotto basi e storico movimenti mostrano usati, persi/motivo e scarico totale; anti doppio scarico separato per usati e persi (ripresa dopo errore parziale scarica solo il residuo).
- Backend: migrazione idempotente `supabase/migrations/20261231_produzione_perdite_lotti.sql`, da eseguire una volta in Supabase SQL Editor prima/durante la pubblicazione. Aggiunge `quantity_lost` e `loss_reason` a `production_ingredient_usages`, consente usati = 0 se persi > 0, e RPC atomica solo admin `consume_ingredient_lot_v2` che valida giacenza, salva snapshot/tracciabilità, scarica il lotto e scrive il movimento di magazzino. Stessa logica in `supabase/schema.sql`.


### Fabbisogno automatico MRP + ordini fornitori 31/12/2026 (versione 20261231-mrp-acquisti1; Fabbisogno rimosso in seguito, vedi sezione finale)
- Nuova area admin **Fabbisogno**: orizzonte giorni, scorta sicurezza basi/prodotto, multiplo produzione e inclusione ordini nuovi. Calcola per prodotto/data basi richieste, magazzino non scaduto, produzioni pianificate/in corso, mancanti temporali e basi da produrre.
- Ingredienti da ricetta per base: fabbisogno, giacenza non scaduta, arrivi da ordini fornitore inviati/confermati/parziali, scorta minima, mancanti e quantità suggerita arrotondata alla confezione acquisto. Suggerimenti raggruppati per fornitore con ultimo prezzo, stima e giorni medi consegna. Le bozze non contano come arrivo sicuro.
- Ricette sincronizzate su Supabase (`product_recipe_items`) quando la migrazione è eseguita; fallback localStorage/preset esistente. Scorta minima, confezione e lead time modificabili dalla riga ingrediente MRP.
- Nuova area admin **Ordini fornitori**: bozze MRP/manuali modificabili, stati bozza/inviato/confermato/parzialmente arrivato/arrivato/annullato, ricerca/filtro, totale previsto/arrivato.
- Invio solo confermato da Massimo: pulsanti WhatsApp/email aprono il testo precompilato e richiedono il suo Invia nell’app fornitore; stampa/PDF disponibile. Nessun invio automatico.
- Ricezione collegata a **Ingrediente arrivato**: quantità/prezzo precompilati, codice lotto/scadenze, conferma per eccesso o prezzo diverso, creazione lotto e movimento, aggiornamento quantità/prezzo/stato ordine. Confronto ordinato/ricevuto/prezzo previsto/prezzo reale e storico prezzi da ricevute e lotti.
- Dashboard admin: sezione produzione/acquisti e avvisi fabbisogno/ordini fornitori quando presenti.
- Backend: migrazione idempotente `supabase/migrations/20261231_mrp_ordini_fornitori.sql`, da eseguire una volta in Supabase SQL Editor prima/durante la pubblicazione. Crea `mrp_settings`, `product_recipe_items`, `supplier_orders`, `supplier_order_items`, `supplier_order_receipts`, colonne riordino ingredienti, RLS solo admin e RPC atomiche `save_supplier_order_admin` / `receive_supplier_order_item_admin`. Stessa logica in `supabase/schema.sql`.
- Limiti: calcolo basato su ordini/righe e anagrafiche caricati (ordini aperti fino a finestra esistente); ricetta da confermare in Produzione; prezzi attesi non sono conferme fornitore; nessun invio SDI/POS.


### Ingredienti Usa / Non usato in Produzione 31/12/2026 (versione 20261231-produzione4)
- Richiesta di Massimo: quando produce un lotto deve selezionare gli ingredienti usati; gli altri non devono essere presi in considerazione.
- In **Produzione → Ingredienti di questo lotto** ogni ingrediente ricetta ha un interruttore evidente **✓ Usa / ○ Non usato** (preset ricetta selezionati, modificabili in un tocco). Solo i selezionati entrano in calcolo necessario, scelta lotti materie prime, scarico magazzino, kg persi/buttati, avvisi Mancano/Eccesso e tracciabilità; i **Non usato** sono completamente ignorati (nessun avviso, nessuno scarico).
- **Aggiungi ingrediente extra**: qualsiasi ingrediente attivo non in ricetta può essere aggiunto al lotto; quantità per base modificabile nella riga (oppure lasciata a 0 scrivendo direttamente i kg usati/persi nei lotti scelti, senza avvisi di eccesso).
- Quantità per base modificabile anche per gli ingredienti ricetta direttamente nella riga, solo per questa produzione.
- La selezione viene **salvata sulla produzione** (`productions.selected_ingredients`) e riaperta coerente in Modifica/Completa; produzioni vecchie senza selezione salvata riaprono con selezionati solo gli ingredienti già scaricati (o preset ricetta se nessuno scarico). Un ingrediente già scaricato in quella produzione non può essere deselezionato, per non perdere la tracciabilità.
- Completare con zero ingredienti selezionati richiede conferma esplicita.
- Backend: migrazione idempotente `supabase/migrations/20261231_produzione_ingredienti_selezionati.sql`, da eseguire una volta in Supabase SQL Editor prima/durante la pubblicazione (aggiunge `selected_ingredients jsonb` a `productions`; stessa logica in `supabase/schema.sql`). Senza migrazione la produzione si salva comunque e la selezione resta valida per lo scarico, ma non viene persistita sul server.


### Calcolatore impasto + blend farine 31/12/2026 (versione 20261231-produzione5)
- Richiesta di Massimo con file `massimo_JS.js`: producendo es. 100 basi, farina/acqua/sale/olio/lievito devono venire **solo da quei calcoli**, con possibilità di usare più farine in percentuale.
- In **Produzione → Calcolatore impasto**: panielli = quantità basi, peso paniello default 280 g, idratazione default 63%, sale g/L, **olio g/L** (i "grassi" del file sono olio, collegato all'ingrediente olio con Usa/Non usato e scelta lotti/kg usati/persi), ore lievitazione, ore frigo, temperatura (opzione teglia rimossa su richiesta di Massimo). Formule e validazioni identiche al file; output forza W, farina totale, acqua, sale, olio, lievito (stessi arrotondamenti del file).
- **Pasta di riporto: NO** per precisa indicazione di Massimo — nascosta dal flusso, sempre 0 nel calcolo, nessuna selezione/scarico.
- **Blend farine**: più farine ingredienti con percentuale ciascuna, totale selezionate obbligatorio **100%** (blocco salvataggio se diverso), farina totale ripartita in proporzione; ogni farina ha Usa/Non usato, scelta lotti multipla, kg usati/persi. Aggiungi farina al blend dal calcolatore.
- Acqua/sale/olio/lievito collegabili all'ingrediente corrispondente (menu nel calcolatore), selezionabili Usa/Non usato con lotti; gli altri ingredienti ricetta/extra (es. busta/assorbitore) restano per base come prima.
- Parametri, output, blend e collegamenti salvati sulla produzione (`productions.dough_calculation`) e riaperti in Modifica/Completa; impostazioni per prodotto salvate (`product_dough_settings`, pulsante "Salva calcolo per prodotto" e a ogni salvataggio produzione). Fallback localStorage senza migrazione.
- Backend: migrazione idempotente `supabase/migrations/20261231_produzione_calcolatore_impasto.sql` (colonna `dough_calculation`, tabella `product_dough_settings` RLS solo admin; stessa logica in `supabase/schema.sql`), da eseguire una volta in Supabase SQL Editor prima/durante la pubblicazione.

### Correzione indicatore migrazione calcolatore 31/12/2026 (versione 20261231-produzione6)
- Corretto falso avviso “Migrazione calcolatore non ancora eseguita” quando `product_dough_settings` e `productions.dough_calculation` sono già attivi: la query impostazioni ordinava anche per `id`, colonna assente perché la chiave primaria è `product_id`.
- Il caricamento non richiede più l’ordinamento secondario per `id` su `product_dough_settings`; l’indicatore si attiva solo per errori specifici di tabella/colonna mancante (codici PostgREST/Postgres), non per RLS, rete o altri errori di query.
- Salvataggi impostazioni/produzione riprovano anche con indicatore precedente e lo azzerano al successo; se manca una sola tra `selected_ingredients` e `dough_calculation`, viene salvata l’altra. Nessuna nuova migrazione.

### Rimozione opzione Teglia 31/12/2026 (versione 20261231-produzione7)
- Rimossa l'opzione **In teglia** da UI, etichette e salvataggi del calcolatore impasto; il calcolo usa sempre la temperatura ambiente senza compensazione teglia.
- Compatibilità: produzioni e impostazioni vecchie contenenti `pan` vengono aperte ignorando quel valore e ricalcolate senza teglia; al nuovo salvataggio `pan` non viene più scritto.


### Ingredienti ricetta automatici da magazzino 31/12/2026 (versione 20261231-produzione8)
- In **Produzione** tutti gli ingredienti attivi esistenti in magazzino vengono caricati automaticamente nella ricetta, senza inserire nomi a mano e senza duplicati; un nuovo ingrediente attivo aggiunto in magazzino compare da solo alla riapertura/aggiornamento della produzione.
- Riconoscimento automatico per categoria dal nome (accenti/maiuscole ignorati): farine/semole nel **blend in percentuale** (totale selezionate 100%), acqua/sale/olio/lievito collegati al calcolatore impasto, altri ingredienti (es. busta/assorbitore) in lista per base.
- Se ci sono più candidati della stessa categoria, la scelta è **precompilata** (nome più preciso, disponibilità e ricetta) e modificabile dal menu nel calcolatore oppure toccando **Usa** sull'alternativa in elenco; solo l'ingrediente collegato riceve la quantità del calcolo.
- Ogni ingrediente ha **Usa / Non usato** e scelta lotti; le nuove farine entrano come Non usato 0% per non rompere il blend 100% già impostato. Rimossi i pulsanti manuali “Aggiungi farina/ingrediente extra”: non servono più.
- Nessuna migrazione necessaria; nessun dato reale modificato in fase di implementazione.

### Produzione semplificata in una schermata 31/12/2026 (versione 20261231-produzione9)
- Richiesta di Massimo: migliorare la pagina Produzione per non fare mille giri, semplificando ma mantenendo tutto.
- Nuovo flusso mobile-first in **una schermata** con riepilogo sticky (prodotto, basi buone, lotto, scadenza, stato pronto/da controllare) e azioni finali sempre visibili in basso: **Completa / Avvia / Pianifica** (+ Annulla in modifica).
- Quattro sezioni collassabili numerate: **1 Prodotto e quantità**, **2 Calcolo impasto**, **3 Ingredienti e lotti**, **4 Fasi e dettagli**. Default intelligenti: 1 e 3 aperte, 2 e 4 chiuse con riepilogo; calcolo/blend errati o ingredienti mancanti aprono automaticamente la sezione interessata e vengono segnalati nel riepilogo.
- Ingredienti compatti, eccezioni (mancanti/eccesso/oltre giacenza) in cima; lotti automatici FEFO riassunti in una riga e modificabili solo toccando **Modifica lotti** (lotti multipli, kg usati/persi, motivo, ripartizione automatica invariati). Ingredienti **Non usati** raggruppati e collassati, sempre ignorati.
- Percentuali farine rapide nella riga: campo % + pulsanti **0/25/50/75/100** e **Dividi in parti uguali** nel calcolo (totale obbligatorio 100% invariato).
- Mantenute tutte le funzioni: calcolatore impasto/blend, Usa/Non usato, ingredienti automatici da magazzino, scelta lotti, kg usati/persi, timer fasi, data/responsabile/note/ricetta, pianifica/avvia/completa, modifica/completa/ingredienti/elimina dalle produzioni recenti (ora collassabili). Nessuna migrazione, nessun dato reale modificato.

### Buste e assorbitori automatici in Produzione 31/12/2026 (versione 20261231-produzione10)
- Richiesta di Massimo: producendo es. 100 basi, automaticamente **1 busta e 1 assorbitore per base**, quindi 100 buste + 100 assorbitori.
- Riconoscimento automatico da magazzino anche al plurale (es. **BUSTE SIGILLATURA**, **ASSORBITORI D OSSIGENO**, sacchetti/oxygen absorber): il candidato principale di ciascuna categoria è selezionato **✓ Usa** di default con quantità **1 per base buona** (quantità − scarti; es. 100 basi con 5 scarti = 95 buste + 95 assorbitori), anche se la ricetta salvata non aveva ancora righe confezionamento.
- Se esistono più tipi di busta/assorbitore, gli altri restano **Non usato** come alternative: toccando **Usa** su un'alternativa si seleziona quella al posto della principale, senza doppi scarichi 100+100. Quantità per base buona modificabile in **Modifica lotti** o in ricetta; **Non usato** sempre possibile. Una quantità esplicita in ricetta (anche 0) viene rispettata e non viene sostituita dall'alternativa.
- Lotti automatici **FEFO** con ripartizione su più lotti se uno non basta, scelta manuale multi-lotto, pz usati/persi con motivo, avvisi **Mancano/Eccesso/oltre giacenza**, scarico e tracciabilità lotto basi → lotti buste/assorbitori come gli altri ingredienti.
- Nessuna migrazione, nessun dato reale modificato.

### Dashboard ordini coerente 31/12/2026 (versione 20261231-dashboard1)
- Correzione segnalazione Massimo: Dashboard poteva mostrare ordini non più presenti/non aggiornati. Cause corrette: righe cancellate altrove restavano in memoria per il merge delle pagine già caricate; il polling non considerava gli aggregati RPC nel rilevare cambiamenti; il KPI Ordini includeva anche gli annullati mentre l'elenco poteva essere filtrato.
- A ogni caricamento ordini/chat/notifiche già paginati vengono riconciliati col server: restano solo se esistono ancora; ID cancellati rimossi anche dalla paginazione elenco/storico.
- KPI Dashboard **Ordini** conta gli ordini **non annullati**; gli annullati sono indicati separatamente come storico. Elenco Ordini mostra quanti sono visualizzati, filtri attivi, **Mostra tutti** e **Aggiorna**.
- Aggiornamento automatico: polling completo ogni 30 secondi ad app visibile, refresh al ritorno in primo piano/focus se dati più vecchi di 15 secondi, refresh entrando in Dashboard/Ordini se più vecchi di 10 secondi, pulsante **↻ Aggiorna** in Dashboard e ora ultimo aggiornamento. Nessuna migrazione, nessun dato reale modificato.

### Dashboard avvisi chiari 31/12/2026 (versione 20261231-dashboard2)
- Audit completo Dashboard admin/cliente su richiesta di Massimo, che aveva un avviso non chiaro: KPI, card, sezioni, avvisi, notifiche, destinazioni clic e stati vuoti controllati e corretti.
- **Cose da fare** sostituisce il conteggio generico Avvisi: conta solo azioni realmente attive (approvazioni, ordini nuovi/oggi/domani, compleanni Menja Club, chat, HACCP, lotti scaduti/in scadenza, ordini fornitori aperti, ingredienti sotto soglia, incassi, richieste Club, memoria ≥70% o controllo fallito). Le notifiche non lette sono indicate separatamente, senza doppio conteggio nello stesso numero.
- Ogni avviso attivo spiega **cosa succede, chi/cosa riguarda e azione da fare**; gli avvisi a zero non occupano più la Dashboard e nel modale stanno in “Controlli senza problemi”. Se non c’è nulla: “✓ Tutto sotto controllo”.
- Conteggi coerenti: ordini nuovi/incassi/chat/notifiche/ingredienti sotto soglia dagli aggregati server quando disponibili; lotti solo disponibili in magazzino (scaduti separati da in scadenza ≤7 giorni); ingredienti solo attivi; HACCP distingue da aprire, controlli mancanti, non fatti e giornata chiusa; ultimi ordini validi escludono annullati.
- Destinazioni precise: ordini da gestire filtrati **aperti**, lotti filtrati scaduti/in scadenza, ingredienti filtrati sotto soglia, ordini fornitori filtrati aperti, HACCP sempre sulla data di oggi.
- Notifiche: testo esplicativo anche per notifiche vecchie/generiche, destinazione nominata nell’allarme, restano **nuove** finché non vengono aperte (prima aprire il centro notifiche le segnava tutte lette); pulsante **Segna tutte come lette**.
- Memoria database sotto 70% ridotta a riga compatta “Spazio sotto controllo · nessuna azione”; ordini domani vuoti nascosti; banner tecnici riscritti in linguaggio semplice. Mobile: avvisi a una colonna, valori lunghi non tagliati.
- Nessuna migrazione, nessun dato reale modificato.

### Rimozione Fabbisogno 31/12/2026 (versione 20261231-senza-fabbisogno1)
- Su richiesta di Massimo (“FABISOGNO ELIMINALO NON LO UTILIZZERO”) rimossi area **Fabbisogno**, voce di menu, sezione e avviso Dashboard, link da Ordini fornitori/Produzione e calcoli/suggerimenti visibili; `#mrp` ricade su Dashboard e le notifiche verso quella sezione non sono più ammesse.
- Restano **Ordini fornitori manuali** (creazione/modifica, invio confermato WhatsApp/email, stampa, arrivi, storico prezzi) e **Produzione con calcolatore impasto** invariati. Le bozze/ordini fornitori già esistenti restano apribili e gestibili.
- Nessun dato o tabella cancellato: `mrp_settings`, ricette, ordini fornitori e migrazione/schema esistenti restano nel database; la funzione Fabbisogno è solo inaccessibile dall’interfaccia e non genera avvisi. Nessuna nuova migrazione, nessun dato reale modificato.


### Ordini annullati nascosti 31/12/2026 (versione 20261231-annullati-nascosti1)

- Se Massimo o il cliente annulla un ordine, l'ordine sparisce subito da Dashboard, elenco Ordini, storico cliente, area cliente, consegne/ritiri, conteggi e notifiche operative.
- Nessun filtro normale permette di mostrarlo; anche i vecchi filtri salvati con stato «annullato» vengono riportati a «tutti».
- Le notifiche collegate all'ordine (nuovo ordine, cambio stato, promemoria giorno prima) vengono rimosse e non restano conteggiate come non lette.
- Realtime e polling rimuovono l'ordine dalle schermate già aperte, inclusi dettaglio/modifica aperti.
- Nel database resta solo il record tecnico nascosto, necessario per coerenza magazzino, pagamenti e tracciabilità; i lotti assegnati vengono liberati dal trigger esistente.
- Migration da eseguire una volta su Supabase: `supabase/migrations/20261231_ordini_annullati_nascosti.sql`.

### Migliorie operative 31/12/2026 (versione 20261231-migliorie-operative1)
- Nuova area admin **Controlli e QR**, pensata mobile e senza costi esterni:
  - **QR lotti basi e materie prime**: generazione locale offline (byte mode, ECC M, versioni 1–6), QR grande, stampa 12 copie, scansione fotocamera con `BarcodeDetector` quando supportata e inserimento manuale codice QR/codice lotto come fallback. Aprendo un lotto si vedono giacenza, scadenza, stato, tracciabilità e clienti coinvolti.
  - **Blocco / richiamo lotto**: blocco o richiamo con motivo obbligatorio per lotti basi e materie prime, elenco clienti coinvolti (incluse materie prime tramite produzioni/lotti basi/assegnazioni), avviso chat ai clienti solo dopo conferma e storico eventi. Guardie server impediscono assegnazione lotti basi bloccati e consumo materie prime bloccate; anche la produzione esclude i lotti materie prime bloccati/richiamati.
  - **Inventario guidato**: sessione con snapshot di tutti i lotti basi/materie prime, conteggio reale, differenza automatica, motivo obbligatorio per rettifiche, chiusura atomica via RPC con movimenti magazzino e storico sessioni. Annullamento senza modifiche.
  - **Scadenzario incassi**: fatture e ordini non saldati senza doppio conteggio, fasce di ritardo, residuo, ultimo sollecito e invio sollecito in chat solo dopo conferma, con storico `payment_reminders`.
  - **Ordini ricorrenti aziende**: ricorrenze settimanali/ogni 2 settimane/mensili solo per aziende, minimo 50 basi, proposte prossimi 14 giorni e creazione ordine solo dopo conferma esplicita di Massimo; possibilità di saltare/sospendere.
  - **Etichette complete**: ingredienti, allergeni, peso netto reale, lotto, produzione/scadenza, conservazione/uso, valori nutrizionali, produttore e QR. Testi modificabili per prodotto; dicitura **DA VALIDARE** con HACCP/consulente prima della vendita.
- **Backup verificabile e ripristino guidato sicuro**: export JSON completo a pagine con conteggi, tabelle omesse e checksum SHA-256; verifica file con checksum/conteggi/collegamenti principali senza modificare dati; registro metadati `backup_runs`. Su Supabase nessun ripristino distruttivo diretto: piano guidato con prova su progetto separato, schema, import in ordine di dipendenza e ricreazione account Auth (password non presenti nel JSON). In demo locale il ripristino sostituisce solo i dati demo dopo conferma.
- Sicurezza: nuove tabelle operative con RLS **solo admin**; RPC blocco/richiamo e applicazione inventario riservate all’admin; clienti non vedono Controlli e QR.
- Migration da eseguire una volta su Supabase: `supabase/migrations/20261231_migliorie_operative.sql`. Stessa logica aggiunta a `supabase/schema.sql`. Nessun dato reale modificato in fase di implementazione.

### QR lotto con scheda completa impasto 31/12/2026 (versione 20261231-qr-impasto1)
- Richiesta di Massimo: il QR generato deve mostrare **tutti i dati dell'impasto, compresi i lotti degli ingredienti**.
- Il QR contiene **solo un riferimento sicuro** (indirizzo del gestionale + id lotto, es. `?l=<id>#operations`; materie prime `?m=<id>`): nessun dato impasto, ingrediente o cliente è scritto nel codice. Scansionandolo con la fotocamera del telefono si apre il gestionale; la scheda completa compare **solo dopo login amministratore** (dati letti da Supabase sotto RLS). Se è collegato un cliente, compare solo l'avviso "riservata all'amministratore". Il riferimento resta in attesa durante il login (sessionStorage) e viene ripulito dall'indirizzo dopo l'apertura.
- Compatibilità: i vecchi QR testuali `MENJA1|BASE|…` / `MENJA1|ING|…` restano leggibili dallo scanner interno; se l'indirizzo dell'app fosse troppo lungo per il QR locale (versioni 1–6) viene generato il riferimento testuale MENJA1.
- **Scheda completa lotto basi** (da QR, da Lotti → QR/Tracciabilità, da Controlli e QR): prodotto/formato, lotto, produzione/scadenza, basi pianificate/prodotte/scarti/disponibili, stato lotto/produzione, responsabile; **calcolo impasto** con parametri (panielli, peso paniello, idratazione, sale/olio g/L, lievitazione, ore frigo, temperatura) e risultati (forza W, farina, acqua, sale, olio, lievito); **miscela farine** con percentuale e grammi calcolati; ingredienti collegati al calcolatore (acqua/sale/olio/lievito, Usa/Non usato); **ingredienti selezionati** con ruolo, quantità per base e totale previsto; **materie prime effettivamente usate** con fornitore, lotto fornitore, arrivo/scadenza, kg usati, persi/buttati con motivo e scarico magazzino; **confezionamento** separato con buste e assorbitori (lotti, usati/persi); selezionati senza scarico registrato segnalati; **fasi/timer** registrati, responsabile e note; **tracciabilità clienti** con quantità e stato consegna. Produzioni vecchie senza calcolo/selezione mostrano un avviso chiaro e comunque lotti scaricati e clienti.
- Caricamento mirato: se produzione, scarichi, lotti materie prime, allocazioni, ordini o clienti del lotto sono fuori dalle finestre iniziali paginate, vengono recuperati da Supabase solo per quel lotto (nessuna modifica dati).
- **Stampa**: pulsante "Stampa scheda completa" (documento interno con QR + tutti i dati, da non allegare all'etichetta cliente); l'etichetta cliente resta quella completa già esistente con lo stesso QR sicuro; stampa copie QR invariata.
- QR materia prima: scheda con produzioni che hanno usato quel lotto (data, prodotto, lotto basi apribile, usati/persi) oltre a clienti coinvolti; anche questa solo admin.
- Nessuna migrazione necessaria; nessun dato reale modificato in fase di implementazione.

### Verifica PC + telefono e nome cliente intero 31/12/2026 (versione 20261231-clienti-nome-intero1)

- **Clienti**: il nome non viene più tagliato con i puntini. Colonna nome più larga su PC, nome a tutta larghezza in prima riga su telefono, font ridotto automaticamente per nomi lunghi/molto lunghi; solo in casi estremi il nome va a capo restando intero, sempre una riga compatta per cliente. Telefono/email/storico restano secondari e abbreviati (`ord.`, `spec.`); su telefono la pillola tipo è nascosta per dare spazio al nome.
- **PWA/cache**: la libreria Supabase da CDN viene messa in cache dal service worker (avvio anche offline/connessione debole); l'app controlla aggiornamenti al ritorno in primo piano e ricarica da sola quando la nuova versione è attiva, senza interrompere modali o campi in compilazione (in quel caso avvisa).
- **Telefono**: tab Controlli e QR tutte visibili senza scorrimento laterale nascosto; input sempre ≥16px (niente zoom automatico iOS); altezze chat/modali con `dvh` per non essere tagliate dalla barra del browser.
- **PC/tablet/orientamento**: layout compatto per finestre basse e telefono in orizzontale, sidebar ridotta su schermi 861–1100px, chat con altezza limitata su monitor grandi.
- Verifica con harness locale e dati fittizi: tutte le sezioni admin/azienda/privato renderizzate senza `undefined`/`NaN`/ID duplicati; nomi cliente di circa 60 caratteri presenti per intero con classi di riduzione font. Nessun dato reale modificato, nessuna migrazione.

### Clienti a griglia regolare 31/12/2026 (versione 20261231-clienti-griglia1)

- **Stessi spazi per tutti**: intestazione e ogni cliente usano le medesime colonne fisse per nome, telefono, email, prezzo, storico e azioni, con separatori verticali e azioni allineate in 7 spazi uguali (spazio vuoto riservato quando manca il sollecito dati, così le icone non si spostano).
- **Nessun campo tagliato**: nome, telefono, email, prezzo e storico non usano più i puntini; restano interi e, se necessario, vanno a capo dentro la propria cella. Il nome riduce automaticamente il carattere in base a lunghezza totale e parola più lunga; tipo, stato e badge dati mancanti stanno sotto il nome e non gli rubano spazio.
- **Telefono**: griglia regolare a due colonne uguali — nome intero a tutta larghezza, telefono/prezzo ed email/storico allineati, azioni a tutta larghezza. Su schermi intermedi griglia a tre colonne uguali. Sempre una riga compatta per cliente, senza scorrimento laterale.
- Nessuna migrazione necessaria; nessun dato reale modificato in fase di implementazione.


### Menu condimenti Menja Club 01/01/2027 (versione 20270101-club-condimenti1)
- Richiesta di Massimo: chi aderisce al Menja Club deve avere un **menu di condimenti** a cui ispirarsi, aggiunto da Massimo nel gestionale nell'area Menja Club.
- **Admin (Fidelity e Menja Club → Menu condimenti):** crea, modifica, duplica, riordina (↑/↓), nasconde/attiva ed elimina condimenti con nome, descrizione, ingredienti e dosi (uno per riga), preparazione (un passaggio per riga), tempo, difficoltà, categoria, ordine, visibilità e **anteprima socio** mentre compila.
- **Foto:** caricamento da telefono/computer JPG/PNG/WebP fino a 5 MB nel bucket Storage **privato** `menja-club-toppings` (free tier, URL firmati temporanei) oppure URL esterno https. Rimozione/sostituzione foto gestita; eliminando il condimento viene rimosso anche il file caricato.
- **Soci attivi:** privati con Menja Club attivo vedono menu, filtri per categoria, schede con foto e dettaglio ingredienti/preparazione. **Non soci, richieste in attesa e scaduti:** vedono solo invito con anteprima sfocata bloccata e nessun dato condimento viene loro restituito dal server. **Aziende:** nessuna sezione Fidelity/Club/menu, come prima.
- **Sicurezza server:** tabella `menja_club_toppings` con RLS — admin tutto, select solo `active=true` per privati approvati con membership Club attiva e non scaduta (`is_active_menja_club_member()`); policy Storage analoghe per le foto collegate a condimenti attivi. Realtime sulla tabella.
- Migration da eseguire una volta su Supabase: `supabase/migrations/20270101_menja_club_condimenti.sql` (stessa logica aggiunta a `supabase/schema.sql`). Nessun dato reale modificato in fase di implementazione; nessun condimento di esempio inserito.
- **Anteprima foto più piccola e proporzionata (versione 20270101-club-condimenti2):** card socio/admin max 270 px su PC e anteprima admin centrata max 270 px; su telefono card max 300 px centrata e anteprima max 270 px. Foto e placeholder usano sempre rapporto **4:3** con `object-fit:cover` centrato, senza deformazioni e con taglio più contenuto rispetto al precedente 16:10; anche la foto nel dettaglio è ridotta e proporzionata (max 460 px, 4:3). Nessuna migrazione e nessun dato reale modificato.
- **Regole visibili al cliente (versione 20270101-club-condimenti3):** registrazione/completamento dati privati, Fidelity, benefici e modulo “Voglio il Menja Club”, invito ai non soci, Dashboard e menu attivo dicono chiaramente che aderendo al Menja Club, con iscrizione attiva, il cliente privato ha diritto anche al menu condimenti riservato. La stessa regola precisa che la Fidelity gratuita da sola non lo include e che richiesta in attesa, iscrizione scaduta e account azienda non danno accesso. Nessuna migrazione e nessun dato reale modificato.

- **Menu solo ispirazione, non acquistabile (versione 20270101-club-condimenti4):** tutti i testi cliente, admin e regole chiariscono che il menu condimenti Menja Club è un **menu di ispirazione**: i condimenti non si comprano, non si ordinano, non hanno prezzo/carrello e le ricette servono solo a ispirarsi o copiarle a casa. Card e dettaglio socio mostrano l’avviso “Solo ispirazione”; il pulsante nel dettaglio ordina solo le basi precotte. Admin aggiunge/modifica “ricette di ispirazione”. Nessuna migrazione e nessun dato reale modificato.
- **Logo Menja Club nella lista Clienti (versione 20270101-clienti-club1):** i clienti privati con membership Menja Club attiva mostrano subito, accanto al nome e senza aprire la scheda, un piccolo badge con logo Menja Club e scritta CLUB; tooltip e legenda spiegano il significato e la ricerca “Menja Club” li trova. Richiesta in attesa e iscrizione scaduta sono indicate in modo discreto sotto il nome. Le aziende non mostrano mai badge Club. Griglia regolare, nomi interi e una riga per cliente restano invariati su PC e telefono. Nessuna migrazione e nessun dato reale modificato.

- **Prezzo Menja Club 10,00 € (versione 20270101-club-prezzo10-1):** su correzione di Massimo il costo del Menja Club passa da 5,00 € a **10,00 €** per regole, benefici, richiesta, admin, notifiche e impostazioni/default. Le nuove richieste registrano 10,00 €; membership, richieste già esistenti, snapshot prezzo e pagamenti/incassi già registrati **non vengono modificati**. Migration da eseguire una volta su Supabase: `supabase/migrations/20270101_menja_club_prezzo_10.sql` (aggiorna solo `fidelity_settings.menja_club_price` e i default futuri, senza toccare `menja_club_memberships` o pagamenti). Default 10,00 € presenti anche in `supabase/schema.sql`; dall’audit 01/01/2027 lo schema non forza più l’UPDATE dell’impostazione esistente.


### HACCP · Controllo ASL e fascicolo stampabile 01/01/2027 (versione 20270101-haccp-asl1)
- In **HACCP** Massimo trova due schede: **Checklist giornaliera** e **Controllo ASL · fascicolo e stampa**. L'area è visibile solo all'amministratore; i clienti non la vedono.
- Il fascicolo riunisce dati azienda/attività, riepilogo automatico delle mancanze, checklist del periodo, **temperature**, **pulizie/igiene**, altri controlli, **non conformità e azioni correttive**, tracciabilità lotto basi → produzione → lotti materie prime/fornitori → clienti/consegne, lotti materie prime, scadenze passate o entro 30 giorni, allergeni/etichette, blocchi/richiami e indice documenti esterni.
- Filtri periodo rapidi **30/90/365 giorni** o date personalizzate. Con Supabase il fascicolo carica a pagine i dati completi del periodo e le giacenze correnti, senza modificare dati reali; se il caricamento completo fallisce, mostra un avviso e usa i dati già caricati.
- Stampa dedicata **A4** per fascicolo completo, checklist/temperature/pulizie, tracciabilità/scadenze o indice documenti. Dal browser si può stampare o salvare in PDF; tabelle con intestazioni ripetute, sezioni, periodo, data di generazione, avvisi e firme.
- **Profilo azienda** modificabile: ragione sociale, insegna, sede, P. IVA/codice fiscale, contatti/PEC, responsabile autocontrollo, attività, tipo/numero/data registrazione o SCIA e note.
- **Archivio documenti esterni** solo admin: categorie guidate, ricerca/filtro, titolo, emittente, date, scadenza/revisione, descrizione, note, file PDF/JPG/PNG/WebP fino a 20 MB in bucket Storage privato `haccp-documents` con URL firmati temporanei, oppure collegamento HTTPS. Apertura, modifica e eliminazione con rimozione del file caricato.
- Checklist documentale con categorie normalmente da tenere e stato da caricare/caricato/scaduto. **Documenti esterni da caricare da Massimo/consulente/fornitori/enti:** manuale di autocontrollo/HACCP firmato, SCIA o registrazione sanitaria, planimetria, attestati formazione, schede tecniche materie prime/imballaggi, dichiarazioni conformità materiali a contatto, schede sicurezza detergenti, tarature, manutenzioni, eventuali analisi acqua/prodotti/shelf-life, controllo infestanti, rifiuti, contratti fornitori, etichette approvate, procedure richiamo e verbali ASL. Il gestionale archivia e segnala mancanze/scadenze, ma non crea né valida questi documenti e il fascicolo non sostituisce gli originali.
- Riepilogo mancanze automatico: dati azienda/documenti mancanti o scaduti, checklist aperte/incomplete/non fatte, azioni correttive o temperature da verificare, giacenze scadute, lotti bloccati/in richiamo, produzioni senza lotti ingredienti, consegne senza lotto, etichette da completare/validare e fornitori con anagrafica incompleta. È un aiuto organizzativo, non una certificazione di conformità.
- Sicurezza: tabelle `haccp_company_profile` e `haccp_documents` con RLS solo admin; bucket `haccp-documents` privato e policy Storage solo admin. Backup JSON include metadati/percorso documenti, non i file caricati.
- Migration da eseguire una volta su Supabase: `supabase/migrations/20270101_haccp_controllo_asl.sql`. Stessa logica aggiunta a `supabase/schema.sql`. Nessun dato reale modificato in fase di implementazione.
- **Correzione abbonamento attivo Menja Club a 10,00 € (versione 20270101-club-attivo10-1):** su segnalazione di Massimo, la membership attiva ancora mostrata a 5,00 € viene corretta a **10,00 €** in snapshot, importo pagato, fattura collegata, pagamento collegato e Incassi Club. La migration idempotente `supabase/migrations/20270101_menja_club_attivo_prezzo_10.sql` aggiorna solo membership attive non scadute registrate a 5,00 € e i relativi record già collegati, senza creare o duplicare pagamenti e senza modificare richieste o membership non attive. Dall’audit 01/01/2027 questa correzione one-off **non è più incorporata in `schema.sql`**, per evitare riscritture se lo schema viene rieseguito.

- **Dicitura Menja Club “Offerte in anteprima” (versione 20270101-club-offerte-anteprima1):** su correzione di Massimo, “Offerte e assaggi in anteprima” diventa **“Offerte in anteprima”** in regole, benefici, testi admin/cliente e notifiche di attivazione. Migration idempotente `supabase/migrations/20270101_menja_club_offerte_anteprima.sql` aggiorna solo il testo delle future notifiche generate dal database, senza modificare notifiche o dati esistenti; stessa dicitura aggiornata in `supabase/schema.sql`.


### Audit anomalie 01/01/2027 (versione 20270101-audit1)
- Controllo completo codice/schema/migrazioni recenti Club/HACCP/prezzi/testi, sintassi, riferimenti, RLS, cache e coerenze. Nessun dato reale modificato in fase di implementazione.
- **Frontend:** relazioni caricate a pagine senza troncamento silenzioso a 1.000 righe; foto ricetta duplicata protetta dalla rimozione condivisa; URL firmati foto con scadenza cache; anteprima ricetta senza pulsante dettaglio non valido; fascicolo ASL con ricaricamento in coda se il periodo cambia durante il caricamento, stampa bloccata se il periodo non è ancora caricato e caricamento parziale dichiarato se fornitori/richiami/migrazione documenti non sono completi; impostazioni Fidelity/Club con valori nulli ricaduti sui default (Club 10,00 €); prezzi personalizzati/sconti da DB limitati a valori non negativi; form prodotto con avviso Classica a prezzo fisso 3,00 € + IVA / 3,50 € e prezzi non-Classica obbligatoriamente maggiori di zero; rimossa la vecchia definizione duplicata di etichetta lotto; backup con versione corrente e ambito esplicito (esclusi Auth/password, `push_subscriptions` e file Storage); realtime impostazioni Fidelity e ricaricamento fascicolo ASL dopo modifiche profilo/documenti.
- **PWA/cache:** versione `20270101-audit1`; libreria Supabase fissata a `2.121.0` invece del canale mobile `@2`; scritture cache del service worker attese con `waitUntil`. Resta da valutare SRI o copia locale della libreria.
- **SQL:** corretta in `schema.sql` la variabile `v_v_customer_type` che avrebbe rotto `complete_my_customer_data` in un’installazione fresca; rimossi da `schema.sql` l’UPDATE forzato del prezzo Club e la correzione dati one-off dell’abbonamento attivo, così rieseguire lo schema non riscrive impostazioni/membership/pagamenti. I default Club restano 10,00 €.
- **Migrazione da eseguire una volta su Supabase:** `supabase/migrations/20270101_audit_anomalie.sql` (transazionale/idempotente; stessa logica in fondo a `supabase/schema.sql`). Ripara eventuale refuso funzione, verifica in modo non silenzioso “offerte in anteprima”, rende espliciti grant tabelle con revoca `anon/public`, limita le policy recenti ad `authenticated`, revoca esecuzione anonima di funzioni interne recenti e richiede HTTPS per nuovi URL foto/documenti (`NOT VALID` per non bloccare eventuali vecchi link HTTP).
- **Ordine migrazioni:** installazione fresca da `schema.sql` ⇒ non applicare la cartella migrazioni. Database esistente ⇒ applicare solo le migrazioni nuove nell’ordine documentato; non rieseguire migrazioni vecchie dopo le nuove e non usare l’ordine alfabetico come ordine di dipendenza.
- **Anomalie residue note:** costi prodotto ancora leggibili via API dai clienti approvati (serve vista/RPC o privilegi di colonna con adeguamento app); backup senza Auth/password, subscription push e file Storage, senza ripristino Supabase automatico/testato; password movimenti magazzino solo protezione interfaccia; documenti/etichette/HACCP da validare con consulente; asset sorgente logo Club duplicato non riferito in `assets/`; handler inline con ID/categorie controllati restano un pattern da sostituire gradualmente con `data-*`/listener.


### Nomi e parole sempre interi 02/01/2027 (versione 20270102-parole-intere1)
- Su segnalazione di Massimo dallo screenshot Dashboard telefono, dove **Gestisci**, **Produzione** e **Aggiorna** si spezzavano a metà parola, è stata aggiunta una regola CSS finale globale per tutta l’app: `word-break:normal`, `hyphens:none`, niente ellipsis/line-clamp e testo che va a capo solo tra parole.
- Dashboard telefono riorganizzata: **Gestisci ordini** a tutta larghezza; **Produzione** e **Aggiorna** affiancati con spazio sufficiente. A 340 px anche questi pulsanti si impilano.
- Riorganizzati/ridimensionati header, menu inferiore e Altro, card KPI, azioni rapide, avvisi, liste Clienti, chat, tabelle-card, modali, Produzione, Controlli e QR, Fornitori, Menja Club e HACCP/ASL per larghezze telefono 320–430 px, tablet e desktop, senza scorrimento laterale della pagina.
- Nomi lunghi restano interi e vanno a capo tra parole dentro la propria cella; nella lista Clienti su telefono email e storico hanno una riga intera. Solo email, URL, codici e messaggi con stringhe senza spazi possono andare a capo dentro la stringa, per restare visibili per intero senza uscire dalla schermata.
- Stessa regola applicata alle stampe generate. Nessuna migrazione e nessun dato reale modificato.
- **Selettore cliente Chat con nome intero (versione 20270102-parole-intere2):** la verifica live ha mostrato che nella Chat admin la tendina nativa tagliava ancora il nome selezionato (es. “ALESSANDRO DI…”), perché nome e campo si dividevano la stessa riga e il valore selezionato di una `<select>` nativa non va a capo. Sostituita con un selettore personalizzato a tutta larghezza, visibile su telefono e desktop: il nome selezionato e tutti i nomi in elenco vanno a capo e restano visibili per intero, con badge messaggi non letti e segno sul cliente attivo; chiusura con Esc. Audit select/input (47 select, 126 input, 16 textarea nel frontend): campi con `min-width:0/max-width:100%`, tendine native a tutta larghezza nei form, filtri toolbar/Clienti/storico con colonne più larghe o impilate su telefono e carattere 16 px per evitare zoom/troncamenti. Nessuna migrazione e nessun dato reale modificato.

- **Home cliente stile iPhone (versione 20270102-home-cliente-iphone1):** la home cliente è stata ridisegnata come schermata iniziale di un iPhone premium, in nero e oro con logo originale. In alto widget immediati con account e cose principali: per i privati punti Fidelity con progresso premio, stato Menja Club/buoni, ordini in corso e saldo da pagare; per le aziende prezzo Classica personalizzato/standard, prossima consegna, ordini in corso e saldo, senza Fidelity, Menja Club o menu ispirazione. Subito sotto, senza cercare nei menu, griglia di grandi icone stile Apple con badge: Ordina basi, I miei ordini, Ritiri/Consegne, Fatture, Punti Fidelity e Menja Club solo privati, Ispirazione solo soci Club attivi (ricette da copiare a casa, non acquistabili/ordinabili), Chat, Basi e prezzi, Profilo, Notifiche e Aggiorna. Nuove schede Basi e prezzi (Classica sempre prima, prezzo effettivo del cliente) e Profilo/dati account con azioni rapide, notifiche push ed Esci. Nomi ed etichette restano interi, senza tagli o parole spezzate, su telefono 320–430 px, tablet e desktop. Funzioni, dati, prezzi, logo e regole ruoli invariati; nessuna migrazione e nessun dato reale modificato.

- **Cliente senza barra inferiore (versione 20270102-cliente-senza-barra1):** su richiesta di Massimo, rimossa la bottom navigation per clienti privati e aziende, perché tutte le icone principali sono già nella home cliente stile iPhone. L'amministratore conserva la barra mobile. In ogni sezione cliente diversa dalla home compare in alto una riga evidente con **‹ Home** a tutta evidenza e scorciatoie Ordina, Chat con badge messaggi non letti e Profilo; header conserva notifiche con badge, Esci e avatar che per il cliente apre direttamente il profilo. Anche Basi e prezzi e Profilo hanno azione Home. Recupero spazio inferiore su telefono: padding pagina, azioni form, toast/chat e safe-area non riservano più spazio alla barra rimossa. Nessuna migrazione e nessun dato reale modificato.

- **Home cliente più pulita (versione 20270102-home-cliente-pulita1):** su richiesta di Massimo, rimosse dalla home cliente le tre righe informative sotto i widget (formato/Classica, prezzo con minimo e ritiro/consegna, 4–8 minuti in forno), ritenute inutili nella prima pagina. Le informazioni restano disponibili in **Basi e prezzi** (formato, prezzo effettivo, minimo, ritiro/consegna e cottura 4–8 minuti a 220–250°C) e nella schermata **Ordina basi**. Nessuna migrazione e nessun dato reale modificato.

- **Barra scorciatoie cliente stile Apple (versione 20270102-barra-cliente-apple1):** su segnalazione di Massimo dallo screenshot Fidelity, la riga Home / Ordina / Chat / Profilo nelle sezioni cliente è stata rifatta come dock premium stile Apple: quattro colonne sempre uguali su telefono 320–430 px, tablet e desktop, icona grande sopra e scritta intera sotto, senza tagli, overflow o parole spezzate. Home resta dorata ed evidente, la sezione attiva è evidenziata e il badge Chat resta dentro il pulsante senza essere tagliato. Nessuna migrazione e nessun dato reale modificato.

- **Condividi app (versione 20270102-condividi-app1):** su richiesta di Massimo, aggiunta l’area **Condividi app** per clienti privati, aziende e amministratore, raggiungibile dall’icona nella home cliente, dalle azioni rapide admin e dai menu. Mostra QR generato localmente per il link ufficiale `https://menja-i-mut-pizza-lab.pages.dev/`, link copiabile, testo invito pronto, condivisione con Web Share quando disponibile, pulsanti WhatsApp ed email, download QR PNG e stampa/salvataggio PDF del cartello QR. Nomi ed etichette interi in stile Apple su telefono 320–430 px, tablet e desktop; il QR non contiene dati personali. Nessuna migrazione e nessun dato reale modificato.


- **Profilo cliente modificabile (versione 20270102-profilo-cliente1):** su richiesta di Massimo, il cliente può modificare dal proprio profilo i dati appropriati: privati nome e cognome, telefono, indirizzo e codice fiscale facoltativo; aziende ragione sociale, referente, telefono, indirizzo sede/consegna, partita IVA, codice fiscale, codice SDI e PEC. Email di accesso/contatto, data di nascita dei privati e tipo cliente sono mostrati in sola lettura; approvazione, collegamento scheda e prezzi personalizzati non sono modificabili dal cliente. Validazioni frontend e database per nome, telefono, partita IVA/codice fiscale, SDI e PEC. Il salvataggio Supabase avviene solo tramite RPC `update_my_customer_profile`, che ricava account e scheda da `auth.uid()`, richiede cliente approvato/collegato e tipo coerente, aggiorna soltanto colonne consentite di `customers`/`profiles` e crea una notifica admin con i campi cambiati; RLS continua a negare update diretti del cliente su `profiles`/`customers`. **Migrazione da eseguire una volta su Supabase:** `supabase/migrations/20270102_profilo_cliente_modificabile.sql` (stessa logica in fondo a `supabase/schema.sql`). Nessun dato reale modificato in implementazione.
