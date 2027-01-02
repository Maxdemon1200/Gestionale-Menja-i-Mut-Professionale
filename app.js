'use strict';
const CFG = window.MENJA_CONFIG || {};
const CONFIGURED = Boolean(CFG.SUPABASE_URL && CFG.SUPABASE_ANON_KEY);
const HAS_SUPABASE = Boolean(CONFIGURED && window.supabase);
const sb = HAS_SUPABASE ? window.supabase.createClient(CFG.SUPABASE_URL, CFG.SUPABASE_ANON_KEY) : null;
const TABLES = ['profiles','customers','products','orders','order_items','productions','lots','lot_allocations','ingredients','suppliers','ingredient_lots','production_ingredient_usages','stock_movements','deliveries','invoices','payments','haccp_items','haccp_days','haccp_checks','haccp_company_profile','haccp_documents','chat_messages','notifications','customer_product_prices','fidelity_settings','fidelity_accounts','fidelity_transactions','fidelity_point_lots','menja_club_memberships','menja_club_vouchers','menja_club_toppings','order_reminder_settings','mrp_settings','product_recipe_items','product_dough_settings','supplier_orders','supplier_order_items','supplier_order_receipts','lot_recall_events','inventory_sessions','inventory_items','payment_reminders','recurring_orders','recurring_order_items','recurring_order_occurrences','backup_runs'];
const OPTIONAL_TABLES = new Set(['haccp_company_profile','haccp_documents','suppliers','customer_product_prices','fidelity_settings','fidelity_accounts','fidelity_transactions','fidelity_point_lots','menja_club_memberships','menja_club_vouchers','menja_club_toppings','order_reminder_settings','mrp_settings','product_recipe_items','product_dough_settings','supplier_orders','supplier_order_items','supplier_order_receipts','lot_recall_events','inventory_sessions','inventory_items','payment_reminders','recurring_orders','recurring_order_items','recurring_order_occurrences','backup_runs']);
let fidelityMigrationMissing = false;
let menjaClubMigrationMissing = false;
let clubToppingsMigrationMissing = false;
let haccpAslMigrationMissing = false;
let clubToppingCategory='Tutte';
const clubToppingImageUrls=new Map();
let pricingMigrationMissing = false;
let suppliersMigrationMissing = false;
let orderReminderMigrationMissing = false;
let purchaseMigrationMissing = false;
let doughMigrationMissing = false;
let operationsMigrationMissing = false;
let auditMigrationMissing = false;
let dataTruncatedTables = [];
const PAGE_SIZE=50, CHAT_PAGE_SIZE=50, NOTIFICATION_PAGE_SIZE=50;
let dashboardAggregates=null, customerAggregates={}, chatSummaries={}, paginationMigrationMissing=false, dashboardUpdatedAt=0, dashboardRefreshing=false;
let pagination={
  orders:{cursor:null,hasMore:false,loading:false,ids:null,key:'recent',total:null},
  customerHistory:{cursor:null,hasMore:false,loading:false,ids:null,customerId:null,key:''},
  notifications:{cursor:null,hasMore:false,loading:false},
  chat:{},
  fidelity:{cursor:null,hasMore:false,loading:false,customerId:null},
  haccpDays:{cursor:null,hasMore:false,loading:false},
  deliveries:{cursor:null,hasMore:false,loading:false},
  invoices:{cursor:null,hasMore:false,loading:false},
  payments:{cursor:null,hasMore:false,loading:false},
  stockMovements:{cursor:null,hasMore:false,loading:false}
};
let ordersSearchTimer=null, customerHistorySearchTimer=null;
let databaseStorageStatus=null, databaseStorageLoading=false, databaseStorageError='', databaseStorageFetchedAt=0;
let loadInFlight=false, loadQueued=false, dataLoadError='', authDraft={}, completeDataDraft=null, completeDataError='';
let deferredInstallPrompt = null;
let passwordRecoveryMode=false;
let pushStatus = 'unknown';
let pushBusy = false;
let pushSyncProfileId = null;
let alarmAudioContext = null;
let alarmNodes = [];
let alarmTimer = null;
let alarmActive = false;
let alarmCurrent = null;
let alarmBaselineReady = false;
let alarmOwnActionUntil = 0;
let alarmSeenIds = new Set();
try { alarmSeenIds = new Set(JSON.parse(localStorage.getItem('menja-admin-alarm-seen-v1') || '[]').slice(-300)); } catch (_) {}
let lastFocusedElement = null;
/* Posizione scroll menu: la sidebar viene ricreata a ogni render, quindi la
   posizione va ricordata e ripristinata, altrimenti torna sempre in alto. */
const SIDEBAR_SCROLL_KEY='menja-sidebar-scroll-v1';
const MORE_MENU_SCROLL_KEY='menja-more-menu-scroll-v1';
function readStoredScroll(key){
  try{ const n=Number(sessionStorage.getItem(key)); return Number.isFinite(n)&&n>0?n:0; }catch(_){ return 0; }
}
function storeScroll(key,value){
  try{ sessionStorage.setItem(key,String(Math.max(0,Math.round(Number(value)||0)))); }catch(_){}
}
let sidebarScrollTop=readStoredScroll(SIDEBAR_SCROLL_KEY);
let sidebarWasOpen=false;
let moreMenuScrollTop=readStoredScroll(MORE_MENU_SCROLL_KEY);
function rememberSidebarScroll(keepOpenState=true){
  const el=document.getElementById('sidebar');
  if(!el) return;
  sidebarScrollTop=el.scrollTop;
  if(keepOpenState) sidebarWasOpen=el.classList.contains('open');
  storeScroll(SIDEBAR_SCROLL_KEY,sidebarScrollTop);
}
function closeSidebar(){
  rememberSidebarScroll();
  sidebarWasOpen=false;
  document.getElementById('sidebar')?.classList.remove('open');
}
function bindSidebarScroll(el){
  if(!el||el.dataset.scrollBound==='1') return;
  el.dataset.scrollBound='1';
  el.addEventListener('scroll',()=>{
    sidebarScrollTop=el.scrollTop;
    storeScroll(SIDEBAR_SCROLL_KEY,sidebarScrollTop);
  },{passive:true});
}
/* Ripristina esattamente dove Massimo ha lasciato il menu. La voce attiva
   viene riportata in vista solo se è fuori dall'area visibile, con il minimo
   spostamento possibile: mai un ritorno in alto. */
function restoreSidebarScroll(){
  const el=document.getElementById('sidebar');
  if(!el) return;
  if(sidebarWasOpen) el.classList.add('open');
  bindSidebarScroll(el);
  const apply=()=>{
    const max=Math.max(0,el.scrollHeight-el.clientHeight);
    let target=Math.min(Math.max(0,sidebarScrollTop||0),max);
    const active=el.querySelector('.nav button.active');
    if(active&&el.clientHeight>0){
      const pad=10;
      const top=active.getBoundingClientRect().top-el.getBoundingClientRect().top+el.scrollTop;
      const bottom=top+active.offsetHeight;
      if(top<target+pad) target=Math.max(0,top-pad);
      else if(bottom>target+el.clientHeight-pad) target=Math.min(max,bottom-el.clientHeight+pad);
    }
    el.scrollTop=target;
    sidebarScrollTop=el.scrollTop;
    storeScroll(SIDEBAR_SCROLL_KEY,sidebarScrollTop);
    return el.scrollTop;
  };
  const applied=apply();
  /* Logo/font possono cambiare l'altezza subito dopo: riapplica solo se
     nel frattempo Massimo non ha già scrollato di nuovo. */
  requestAnimationFrame(()=>{ if(el.isConnected&&Math.abs(el.scrollTop-applied)<2) apply(); });
}
function rememberMoreMenuScroll(){
  const modal=document.querySelector('.modal.more-menu-modal');
  if(!modal) return;
  moreMenuScrollTop=modal.scrollTop;
  storeScroll(MORE_MENU_SCROLL_KEY,moreMenuScrollTop);
}
function restoreMoreMenuScroll(){
  const modal=document.querySelector('.modal.more-menu-modal');
  if(!modal) return;
  const apply=()=>{
    const max=Math.max(0,modal.scrollHeight-modal.clientHeight);
    modal.scrollTop=Math.min(Math.max(0,moreMenuScrollTop||0),max);
    moreMenuScrollTop=modal.scrollTop;
    storeScroll(MORE_MENU_SCROLL_KEY,moreMenuScrollTop);
    return modal.scrollTop;
  };
  const applied=apply();
  requestAnimationFrame(()=>{ if(modal.isConnected&&Math.abs(modal.scrollTop-applied)<2) apply(); });
  if(modal.dataset.scrollBound!=='1'){
    modal.dataset.scrollBound='1';
    modal.addEventListener('scroll',()=>{
      moreMenuScrollTop=modal.scrollTop;
      storeScroll(MORE_MENU_SCROLL_KEY,moreMenuScrollTop);
    },{passive:true});
  }
}
const WAREHOUSE_MOVEMENTS_SALT = 'menja-i-mut-magazzino-v1';
const WAREHOUSE_MOVEMENTS_HASH = 'c18bc338f9f5f90e6311172d51515b7195767d1330bc1146b092e708a80c96ab';
let warehouseMovementsUnlocked = sessionStorage.getItem('menja-warehouse-movements-unlocked') === '1';
let warehouseMovementsError = '';
let state = Object.fromEntries(TABLES.map(t => [t, []]));
let user = null, profile = null, section = 'dashboard', selectedCustomerChat = null, selectedCustomerId = null, pendingOrderCustomerId = null, haccpDate = todayISO(), haccpTab = 'checklist', realtimeChannel = null, pollTimer = null, lastDataFingerprint = '', filters = {orders:'',customers:'',chat:'',orderStatus:'tutti',orderPayment:'tutti',fidelity:'',ingredients:'',suppliers:'',customerHistory:'',customerHistoryStatus:'tutti',customerHistoryPeriod:'tutti',customerHistoryPayment:'tutti',customerType:'tutti',customerStatus:'tutti',purchaseOrders:'',purchaseStatus:'tutti',lotsMode:'tutti',ingredientsMode:'tutti'};
const app = document.getElementById('app');
/* Ordini annullati: record tecnico conservato nel database per coerenza
   magazzino/pagamenti/tracciabilità, ma mai mostrato nelle schermate operative. */
const isCancelledOrder=o=>o?.status==='annullato';
const cancelledOrderIds=new Set();
const visibleOrders=(rows=state.orders)=>(rows||[]).filter(o=>!isCancelledOrder(o));
const normalizeOrderStatusFilter=v=>v==='annullato'?'tutti':(v||'tutti');
function isVisibleNotification(n){
  if(!n) return false;
  const text=`${n.title||''} ${n.body||''}`.toLowerCase();
  if(/ordine[^.]*annullat|annullat[^.]*ordine/.test(text)) return false;
  const orderId=n.source_order_id||n.reminder_order_id;
  if(orderId&&(cancelledOrderIds.has(orderId)||(state.orders||[]).some(o=>o.id===orderId&&isCancelledOrder(o)))) return false;
  return true;
}
function visibleNotifications(rows=state.notifications){ return (rows||[]).filter(isVisibleNotification); }
function pruneCancelledOrdersFromState(){
  for(const o of state.orders||[]) if(isCancelledOrder(o)) cancelledOrderIds.add(o.id);
  state.orders=visibleOrders(state.orders);
  state.order_items=(state.order_items||[]).filter(i=>!cancelledOrderIds.has(i.order_id));
  state.lot_allocations=(state.lot_allocations||[]).filter(a=>!cancelledOrderIds.has(a.order_id));
  state.deliveries=(state.deliveries||[]).filter(d=>!d.hidden_at&&!cancelledOrderIds.has(d.order_id));
  state.notifications=visibleNotifications(state.notifications);
  if(pagination.orders.ids) pagination.orders.ids=pagination.orders.ids.filter(id=>!cancelledOrderIds.has(id));
  if(pagination.customerHistory.ids) pagination.customerHistory.ids=pagination.customerHistory.ids.filter(id=>!cancelledOrderIds.has(id));
}
function removeCancelledOrderFromUi(orderId){
  if(!orderId) return false;
  cancelledOrderIds.add(orderId);
  const before=(state.orders||[]).length;
  state.orders=(state.orders||[]).filter(o=>o.id!==orderId);
  state.order_items=(state.order_items||[]).filter(i=>i.order_id!==orderId);
  state.lot_allocations=(state.lot_allocations||[]).filter(a=>a.order_id!==orderId);
  state.deliveries=(state.deliveries||[]).filter(d=>d.order_id!==orderId);
  state.notifications=(state.notifications||[]).filter(n=>n.source_order_id!==orderId&&n.reminder_order_id!==orderId&&isVisibleNotification(n));
  for(const key of ['orders','customerHistory']){
    if(pagination[key]?.ids) pagination[key].ids=pagination[key].ids.filter(id=>id!==orderId);
  }
  if(filters.orderStatus==='annullato') filters.orderStatus='tutti';
  if(filters.customerHistoryStatus==='annullato') filters.customerHistoryStatus='tutti';
  const modal=document.querySelector('.modal');
  if(modal?.dataset.openOrderId===orderId) closeModal();
  return before!==state.orders.length;
}
const $ = (s, r=document) => r.querySelector(s);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const euro = v => new Intl.NumberFormat('it-IT',{style:'currency',currency:'EUR'}).format(Number(v||0));
const fmtDate = v => v ? new Intl.DateTimeFormat('it-IT').format(new Date(v.length===10 ? v+'T12:00:00' : v)) : '—';
const fmtTime = v => v ? new Intl.DateTimeFormat('it-IT',{hour:'2-digit',minute:'2-digit'}).format(new Date(v)) : '';
function todayISO(){ const d=new Date(); return new Date(d.getTime()-d.getTimezoneOffset()*60000).toISOString().slice(0,10); }
function addDaysISO(iso,days){ const d=new Date(iso+'T12:00:00'); d.setDate(d.getDate()+days); return d.toISOString().slice(0,10); }
const fmtDateLong = v => v ? new Intl.DateTimeFormat('it-IT',{weekday:'long',day:'numeric',month:'long',year:'numeric'}).format(new Date(v.length===10 ? v+'T12:00:00' : v)) : 'Nessuna data scelta';
function calendarIcon(){ return '<svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><rect x="3.5" y="5" width="17" height="15.5" rx="3"/><path d="M3.5 9.5h17M8 3v4M16 3v4"/><circle cx="8.2" cy="13.2" r="1.15"/><circle cx="12" cy="13.2" r="1.15"/><circle cx="15.8" cy="13.2" r="1.15"/><circle cx="8.2" cy="16.8" r="1.15"/><circle cx="12" cy="16.8" r="1.15"/></svg>'; }
function datePickerField({name,label,value='',min='',max='',required=false,full=false,hint='Tocca il campo o il pulsante Calendario'}={}){
  return `<label class="date-field ${full?'full':''}"><span>${esc(label)}</span><span class="date-picker" data-date-picker><input name="${esc(name)}" type="date" lang="it-IT" value="${esc(value||'')}" ${min?`min="${esc(min)}"`:''} ${max?`max="${esc(max)}"`:''} ${required?'required':''} aria-label="${esc(label)}: apri il calendario per scegliere la data"><button type="button" class="date-picker-btn" data-open-date-picker aria-label="Apri calendario per ${esc(label)}">${calendarIcon()}<span>Calendario</span></button></span><small class="date-picker-value" data-date-picker-value>${value?'Data scelta: '+esc(fmtDateLong(value)):'Nessuna data scelta'} · ${esc(hint)}</small></label>`;
}
function bindDatePickers(root=document){
  const enhance=(wrap,input)=>{
    if(!wrap||!input||wrap.dataset.datePickerBound==='1') return;
    wrap.dataset.datePickerBound='1';
    let button=wrap.querySelector('[data-open-date-picker]');
    if(!button){
      button=document.createElement('button');
      button.type='button'; button.className='date-picker-btn'; button.dataset.openDatePicker='';
      button.setAttribute('aria-label','Apri calendario');
      button.innerHTML=calendarIcon()+'<span>Calendario</span>';
      wrap.appendChild(button);
    }
    let display=wrap.parentElement?.querySelector(':scope > [data-date-picker-value]');
    if(!display){
      display=document.createElement('small');
      display.className='date-picker-value'; display.dataset.datePickerValue='';
      wrap.insertAdjacentElement('afterend',display);
    }
    const update=()=>{
      const value=input.value;
      display.textContent=(value?'Data scelta: '+fmtDateLong(value):'Nessuna data scelta')+' · Tocca il campo o il pulsante Calendario';
      if(input.required&&!value) input.setCustomValidity('Scegli una data dal calendario.');
      else if(value&&input.min&&value<input.min) input.setCustomValidity('La data non può essere precedente a '+fmtDateLong(input.min)+'.');
      else if(value&&input.max&&value>input.max) input.setCustomValidity('La data non può essere successiva a '+fmtDateLong(input.max)+'.');
      else input.setCustomValidity('');
    };
    const open=e=>{
      if(e) e.preventDefault();
      input.focus({preventScroll:true});
      try{
        if(typeof input.showPicker==='function') input.showPicker();
        else input.click();
      }catch(_){ /* Il click nativo sul campo resta disponibile come fallback. */ }
    };
    button.addEventListener('click',open);
    input.addEventListener('click',e=>{
      if(typeof input.showPicker==='function') open(e);
    });
    input.addEventListener('input',update);
    input.addEventListener('change',update);
    update();
  };
  root.querySelectorAll('[data-date-picker]').forEach(wrap=>enhance(wrap,wrap.querySelector('input[type="date"]')));
  root.querySelectorAll('input[type="date"]').forEach(input=>{
    if(input.closest('[data-date-picker]')) return;
    const wrap=document.createElement('span');
    wrap.className='date-picker'; wrap.dataset.datePicker='';
    input.insertAdjacentElement('beforebegin',wrap);
    wrap.appendChild(input);
    if(!input.getAttribute('lang')) input.setAttribute('lang','it-IT');
    enhance(wrap,input);
  });
}
function isInteracting(){ return Boolean(document.querySelector('.modal-backdrop,.chat-customer-picker[open]')) || ['INPUT','TEXTAREA','SELECT'].includes(document.activeElement?.tagName); }
function friendlyError(e){ const m=String(e?.message||e||'Errore imprevisto'); if(/row-level security|permission denied/i.test(m)) return 'Operazione non consentita dai permessi. Aggiorna la pagina o contatta Menja i Mut.'; if(/duplicate key|unique/i.test(m)) return 'Dato già presente: controlla codice o lotto.'; if(/fetch|network/i.test(m)) return 'Connessione assente o instabile: riprova.'; return m; }
function isMissingSchemaObject(error,names=[]){
  const code=String(error?.code||''), text=`${error?.message||''} ${error?.details||''} ${error?.hint||''}`.toLowerCase();
  const named=!names.length||names.some(n=>text.includes(String(n).toLowerCase()));
  if(!named) return false;
  return ['PGRST204','PGRST205','42P01','42703'].includes(code)
    || /(could not find|does not exist|not found).*(table|column|relation|schema cache)/i.test(text)
    || /(table|column|relation).*(could not find|does not exist|not found)/i.test(text);
}
function uid(){ return crypto.randomUUID ? crypto.randomUUID() : 'id-'+Date.now()+'-'+Math.random().toString(16).slice(2); }
let toastTimer=null; function toast(msg){ const t=$('#toast'); t.textContent=msg; t.hidden=false; clearTimeout(toastTimer); toastTimer=setTimeout(()=>t.hidden=true,5200); }
function isAdmin(){ return profile?.role === 'admin' && profile?.approved; }
function myCustomer(){ return state.customers.find(c=>c.id===profile?.customer_id) || null; }
function customerName(id){ return state.customers.find(c=>c.id===id)?.name || 'Cliente'; }
function isPrivateCustomer(){ return !isAdmin() && profile?.role==='cliente' && profile?.approved && profile?.customer_type==='privato' && myCustomer()?.type==='privato'; }

/* ---------- Allarme sonoro admin: esattamente 2 cicli sirena ---------- */
const ADMIN_ALARM_SETTINGS_KEY='menja-admin-alarm-settings-v1';
const ADMIN_ALARM_SEEN_KEY='menja-admin-alarm-seen-v1';
function adminAlarmSettings(){
  let saved={};
  try { saved=JSON.parse(localStorage.getItem(ADMIN_ALARM_SETTINGS_KEY)||'{}'); } catch (_) {}
  return {enabled:saved.enabled!==false,volume:Math.min(1,Math.max(.1,Number(saved.volume)||.9))};
}
function saveAdminAlarmSettings(settings){
  const clean={enabled:settings.enabled!==false,volume:Math.min(1,Math.max(.1,Number(settings.volume)||.9))};
  try { localStorage.setItem(ADMIN_ALARM_SETTINGS_KEY,JSON.stringify(clean)); } catch (_) {}
  return clean;
}
function rememberAlarmKey(key){
  if(!key) return;
  alarmSeenIds.add(String(key));
  if(alarmSeenIds.size>300) alarmSeenIds=new Set([...alarmSeenIds].slice(-300));
  try { localStorage.setItem(ADMIN_ALARM_SEEN_KEY,JSON.stringify([...alarmSeenIds])); } catch (_) {}
}
function alarmKeyForNotification(n){
  if(!n) return '';
  if(n.source_message_id) return 'chat:'+n.source_message_id;
  if(n.id) return 'notification:'+n.id;
  return '';
}
function alarmTypeForNotification(n){
  const text=`${n?.title||''} ${n?.body||''}`.toLowerCase();
  if(/nuovo ordine/.test(text)) return 'ordine';
  if(/registrazione|da approvare/.test(text)) return 'registrazione';
  if(/messaggio|chat/.test(text)) return 'chat';
  if(/compleanno/.test(text)) return 'compleanno';
  if(/memoria database|spazio database/.test(text)) return 'memoria';
  if(/menja club/.test(text)) return 'menja-club';
  if(/domani|promemoria/.test(text)) return 'promemoria';
  return 'generale';
}
async function unlockAdminAlarmAudio(){
  const AudioCtor=window.AudioContext||window.webkitAudioContext;
  if(!AudioCtor) return false;
  if(!alarmAudioContext) alarmAudioContext=new AudioCtor();
  if(alarmAudioContext.state==='suspended') await alarmAudioContext.resume().catch(()=>{});
  return alarmAudioContext.state==='running';
}
function installAdminAlarmUnlock(){
  const unlock=()=>{ if(isAdmin()&&adminAlarmSettings().enabled) void unlockAdminAlarmAudio(); };
  window.addEventListener('pointerdown',unlock,{passive:true});
  window.addEventListener('keydown',unlock);
  window.addEventListener('touchstart',unlock,{passive:true});
}
function removeAdminAlarmBanner(){ document.getElementById('adminAlarmBanner')?.remove(); }
function sectionDisplayName(sectionName){
  return {dashboard:'Dashboard',approvals:'Approvazioni',customers:'Clienti',products:'Prodotti e listini',orders:'Ordini','new-order':'Nuovo ordine',production:'Produzione',lots:'Lotti basi',ingredients:'Ingredienti',suppliers:'Fornitori','purchase-orders':'Ordini fornitori',warehouse:'Magazzino',deliveries:'Consegne / ritiri',invoices:'Fatture e pagamenti',haccp:'HACCP',fidelity:'Fidelity e Menja Club',chat:'Chat',stats:'Statistiche',backup:'Backup e impostazioni'}[sectionName]||'Dashboard';
}
function notificationExplanation(n){
  const body=String(n?.body||'').trim();
  if(body&&!/^hai una nuova notifica da controllare\.?$/i.test(body)) return body;
  const title=String(n?.title||'').toLowerCase(), sectionName=n?.link_section||'dashboard';
  if(/nuovo ordine/.test(title)) return 'È arrivato un ordine: aprilo per controllare cliente, quantità, data e lotti.';
  if(/registrazione|approv/.test(title)) return 'Un cliente è in attesa: aprilo per approvarlo o rifiutarlo.';
  if(/messaggio|chat/.test(title)) return 'Un cliente ti ha scritto: apri la chat per rispondere.';
  if(/compleanno/.test(title)) return 'Compleanno Menja Club: apri per cliente, chat e buono.';
  if(/memoria|spazio database/.test(title)) return 'La memoria del gestionale ha raggiunto una soglia di avviso: apri i dettagli.';
  if(/menja club/.test(title)) return 'Richiesta o aggiornamento Menja Club: apri Fidelity per gestirlo.';
  if(/domani|promemoria/.test(title)) return 'Ordine per domani: aprilo per preparare basi e lotti.';
  return 'Tocca per aprire '+sectionDisplayName(sectionName)+' e vedere cosa richiede attenzione.';
}
function showAdminAlarmBanner(info,needsUnlock=false){
  removeAdminAlarmBanner();
  const sectionName=/^[a-z-]+$/.test(info?.section||'')?info.section:'dashboard';
  const banner=document.createElement('div');
  banner.id='adminAlarmBanner';
  banner.className='admin-alarm-banner';
  banner.setAttribute('role','alert');
  banner.innerHTML=`<div class="admin-alarm-copy"><strong>${esc(info?.title||'Nuova notifica')}</strong><span>${esc(notificationExplanation({title:info?.title,body:info?.body,link_section:sectionName}))}</span><small>${needsUnlock?'Tocca “Fai suonare ora” per sbloccare l’audio su questo dispositivo.':'Due sirene, poi si ferma da solo.'} Destinazione: ${esc(sectionDisplayName(sectionName))}. La notifica resta da leggere finché non la apri.</small></div><div class="admin-alarm-actions">${needsUnlock?'<button type="button" class="primary" data-alarm-play>Fai suonare ora</button>':''}<button type="button" class="primary" data-alarm-open>Apri ${esc(sectionDisplayName(sectionName))}</button><button type="button" data-alarm-stop>Ferma allarme</button></div>`;
  document.body.appendChild(banner);
  banner.querySelector('[data-alarm-open]').onclick=()=>openAdminAlarmTarget(sectionName);
  banner.querySelector('[data-alarm-stop]').onclick=()=>stopAdminAlarm(true);
  banner.querySelector('[data-alarm-play]')?.addEventListener('click',async()=>{ await unlockAdminAlarmAudio(); if(alarmCurrent) void startAdminAlarmSound(alarmCurrent); });
}
function stopAdminAlarm(removeBanner=false){
  clearTimeout(alarmTimer); alarmTimer=null;
  alarmNodes.forEach(node=>{ try { node.stop?.(); } catch (_) {} try { node.disconnect?.(); } catch (_) {} });
  alarmNodes=[]; alarmActive=false;
  try { navigator.vibrate?.(0); } catch (_) {}
  if(removeBanner){ alarmCurrent=null; removeAdminAlarmBanner(); }
}
async function startAdminAlarmSound(info){
  if(!isAdmin()||!adminAlarmSettings().enabled) return false;
  stopAdminAlarm(false);
  alarmCurrent=info;
  showAdminAlarmBanner(info,false);
  const unlocked=await unlockAdminAlarmAudio();
  if(!unlocked){ showAdminAlarmBanner(info,true); return false; }
  const ctx=alarmAudioContext;
  const settings=adminAlarmSettings();
  const master=ctx.createGain();
  master.gain.setValueAtTime(Math.max(.08,settings.volume*.72),ctx.currentTime);
  const compressor=ctx.createDynamicsCompressor();
  compressor.threshold.value=-12; compressor.knee.value=18; compressor.ratio.value=8; compressor.attack.value=.003; compressor.release.value=.18;
  master.connect(compressor); compressor.connect(ctx.destination);
  alarmNodes.push(master,compressor);
  alarmActive=true;
  // Un ciclo = salita + discesa (1,55 s). Esattamente 2 cicli, poi stop automatico.
  const cycleSeconds=1.55, cycles=2, startAt=ctx.currentTime+.03;
  for(let cycle=0;cycle<cycles;cycle++){
    const t=startAt+cycle*cycleSeconds;
    const osc=ctx.createOscillator();
    const gain=ctx.createGain();
    osc.type='triangle';
    osc.frequency.setValueAtTime(620,t);
    osc.frequency.exponentialRampToValueAtTime(1320,t+.72);
    osc.frequency.exponentialRampToValueAtTime(620,t+cycleSeconds-.08);
    gain.gain.setValueAtTime(0,t);
    gain.gain.linearRampToValueAtTime(1,t+.05);
    gain.gain.setValueAtTime(1,t+cycleSeconds-.12);
    gain.gain.linearRampToValueAtTime(0,t+cycleSeconds);
    osc.connect(gain); gain.connect(master);
    osc.start(t); osc.stop(t+cycleSeconds+.03);
    alarmNodes.push(osc,gain);
    const overtone=ctx.createOscillator();
    const overtoneGain=ctx.createGain();
    overtone.type='sine';
    overtone.frequency.setValueAtTime(1240,t);
    overtone.frequency.exponentialRampToValueAtTime(2640,t+.72);
    overtone.frequency.exponentialRampToValueAtTime(1240,t+cycleSeconds-.08);
    overtoneGain.gain.setValueAtTime(0,t);
    overtoneGain.gain.linearRampToValueAtTime(.28,t+.05);
    overtoneGain.gain.setValueAtTime(.28,t+cycleSeconds-.12);
    overtoneGain.gain.linearRampToValueAtTime(0,t+cycleSeconds);
    overtone.connect(overtoneGain); overtoneGain.connect(master);
    overtone.start(t); overtone.stop(t+cycleSeconds+.03);
    alarmNodes.push(overtone,overtoneGain);
  }
  try { navigator.vibrate?.([500,180,500,180,500,180,500]); } catch (_) {}
  alarmTimer=setTimeout(()=>stopAdminAlarm(true),(cycles*cycleSeconds+.25)*1000);
  return true;
}
function triggerAdminAlarm(info){
  if(!isAdmin()||!adminAlarmSettings().enabled) return false;
  const key=String(info?.key||'');
  if(key){
    if(alarmSeenIds.has(key)) return false;
    rememberAlarmKey(key);
  }
  const clean={title:String(info?.title||'Nuova notifica').slice(0,100),body:String(notificationExplanation({title:info?.title,body:info?.body,link_section:info?.section})).slice(0,240),section:/^[a-z-]+$/.test(info?.section||'')?info.section:'dashboard',key};
  void startAdminAlarmSound(clean);
  return true;
}
function maybeTriggerAdminAlarmForNotification(n,options={}){
  if(!isAdmin()||!n||n.recipient_role!=='admin'||n.read_at||!isVisibleNotification(n)) return false;
  const key=alarmKeyForNotification(n);
  if(options.baseline){ rememberAlarmKey(key); return false; }
  if(Date.now()<alarmOwnActionUntil&&/conflitto data di nascita/i.test(n.title||'')){ rememberAlarmKey(key); return false; }
  return triggerAdminAlarm({key,title:n.title||'Nuova notifica',body:n.body||'',section:n.link_section||'dashboard'});
}
function processAdminAlarmNotifications(){
  if(!isAdmin()){ alarmBaselineReady=false; return; }
  const rows=visibleNotifications().filter(n=>n.recipient_role==='admin'&&!n.read_at);
  if(!alarmBaselineReady){
    rows.forEach(n=>rememberAlarmKey(alarmKeyForNotification(n)));
    alarmBaselineReady=true;
    return;
  }
  const fresh=rows.filter(n=>{ const key=alarmKeyForNotification(n); return key&&!alarmSeenIds.has(key); })
    .sort((a,b)=>new Date(a.created_at||0)-new Date(b.created_at||0));
  if(!fresh.length) return;
  const actionable=fresh.filter(n=>!(Date.now()<alarmOwnActionUntil&&/conflitto data di nascita/i.test(n.title||'')));
  fresh.filter(n=>!actionable.includes(n)).forEach(n=>rememberAlarmKey(alarmKeyForNotification(n)));
  if(!actionable.length) return;
  const latest=actionable[actionable.length-1];
  actionable.slice(0,-1).forEach(n=>rememberAlarmKey(alarmKeyForNotification(n)));
  maybeTriggerAdminAlarmForNotification(latest);
}
function openAdminAlarmTarget(sectionName='dashboard'){
  stopAdminAlarm(true);
  closeModal();
  go(/^[a-z-]+$/.test(sectionName||'')?sectionName:'dashboard');
}
function adminAlarmSettingsButton(){ return isAdmin()?`<button onclick="openAdminAlarmSettings()">${navIcon('notifications')}<span>Allarme notifiche</span></button>`:''; }
function adminStorageSettingsButton(){ return isAdmin()?`<button onclick="openDatabaseStorageDetails()">${navIcon('warehouse')}<span>Spazio database${databaseStorageStatus&&Number(databaseStorageStatus.percent)>=70?' · '+formatStoragePercent(databaseStorageStatus.percent):''}</span></button>`:''; }
function openAdminAlarmSettings(){
  if(!isAdmin()) return;
  const settings=adminAlarmSettings();
  openModal('Allarme notifiche',`<div class="form admin-alarm-settings">
    <p class="muted modal-intro">Per nuovi ordini, clienti da approvare, chat e altre notifiche admin: <strong>esattamente 2 sirene forti</strong>, poi l’allarme si ferma da solo. La notifica resta in Dashboard/Avvisi con badge finché non la leggi o la gestisci.</p>
    <label class="approval-choice"><input id="adminAlarmEnabled" type="checkbox" ${settings.enabled?'checked':''}> Attiva suono allarme su questo dispositivo</label>
    <label>Volume allarme <span id="adminAlarmVolumeLabel">${Math.round(settings.volume*100)}%</span><input id="adminAlarmVolume" type="range" min="10" max="100" step="5" value="${Math.round(settings.volume*100)}"></label>
    <div class="row"><button type="button" class="primary" id="adminAlarmTest">Prova allarme</button><button type="button" id="adminAlarmStop">Ferma allarme</button></div>
    <div class="notice"><strong>App chiusa:</strong> la push resta visibile finché non la tocchi o la chiudi e vibra a lungo, ma il suono dipende da Android/Windows: volume notifiche, suoneria scelta per Menja i Mut/Chrome, silenzioso e Non disturbare. L’app non può bypassare silenzioso o Non disturbare. Per sentirla forte imposta nelle impostazioni del telefono/computer una suoneria alta per questa app/browser e consenti le notifiche urgenti.</div>
    <p class="muted">La prima volta tocca Prova allarme: il browser richiede un tuo tocco per sbloccare l’audio. Poi, con app aperta, le nuove notifiche suonano automaticamente.</p>
  </div>`);
  const enabled=$('#adminAlarmEnabled'), volume=$('#adminAlarmVolume'), label=$('#adminAlarmVolumeLabel');
  const save=()=>{ saveAdminAlarmSettings({enabled:enabled.checked,volume:Number(volume.value)/100}); label.textContent=volume.value+'%'; if(!enabled.checked) stopAdminAlarm(true); };
  enabled.onchange=async()=>{ save(); if(enabled.checked) await unlockAdminAlarmAudio(); };
  volume.oninput=save;
  $('#adminAlarmStop').onclick=()=>stopAdminAlarm(true);
  $('#adminAlarmTest').onclick=async()=>{
    save();
    if(!enabled.checked) return toast('Attiva prima il suono allarme.');
    await unlockAdminAlarmAudio();
    triggerAdminAlarm({key:'test:'+Date.now(),title:'Prova allarme Menja i Mut',body:'Due sirene forti, poi stop automatico.',section:'dashboard'});
  };
}

function normalizedProductText(value){
  return String(value||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/[^a-z0-9]+/g,' ').trim();
}
function productOrderRank(product){
  const sku=normalizedProductText(product?.sku);
  const name=normalizedProductText(product?.name);
  const special=/\b(speciale|speciali|special)\b/.test(`${sku} ${name}`);
  if(sku==='base 30 classica') return 0;
  if(!special && /\bclassica\b/.test(sku)) return 1;
  if(!special && ['classica','base classica','pizza classica','base pizza classica','base pizza precotta classica'].includes(name)) return 2;
  if(!special && /\b(classica|classico|classiche|classici)\b/.test(name)) return 3;
  return special?5:4;
}
function compareProducts(a,b){
  const rankA=productOrderRank(a), rankB=productOrderRank(b);
  const classicA=rankA<=3, classicB=rankB<=3;
  if(classicA!==classicB) return classicA?-1:1;
  const activeA=a?.active!==false, activeB=b?.active!==false;
  if(activeA!==activeB) return activeA?-1:1;
  if(rankA!==rankB) return rankA-rankB;
  const byName=String(a?.name||'').localeCompare(String(b?.name||''),'it',{numeric:true,sensitivity:'base'});
  if(byName) return byName;
  const byCreated=String(a?.created_at||'').localeCompare(String(b?.created_at||''));
  if(byCreated) return byCreated;
  return String(a?.sku||a?.id||'').localeCompare(String(b?.sku||b?.id||''),'it',{numeric:true,sensitivity:'base'});
}
function sortedProducts(activeOnly=false){
  return [...(state.products||[])].filter(product=>!activeOnly||product.active!==false).sort(compareProducts);
}
function mainProduct(){ return sortedProducts(true)[0]||null; }
function roundMoney(v){ return Math.round((Number(v)||0)*100)/100; }
function parseDecimal(v){ if(v===null||v===undefined||String(v).trim()==='') return null; const n=Number(String(v).trim().replace(',','.')); return Number.isFinite(n)?n:NaN; }
function isClassicProduct(product){ return Boolean(product)&&productOrderRank(product)<=3; }
function standardUnitPrice(customerOrType,product){
  const type=typeof customerOrType==='string'?customerOrType:customerOrType?.type;
  // Prezzo standard fissato dal titolare per la Classica: anche se il record
  // prodotto avesse price_private/price_business alterati, senza un prezzo
  // personalizzato del cliente il privato paga 3,50 e l'azienda 3,00 + IVA.
  if(!product||isClassicProduct(product)) return type==='azienda'?3:3.5;
  return Number(type==='azienda'?product.price_business:product.price_private)||0;
}
function customerPriceRecord(customerId,productId){ return (state.customer_product_prices||[]).find(r=>r.customer_id===customerId&&r.product_id===productId)||null; }
function effectivePrice(customer,product){
  const list=roundMoney(standardUnitPrice(customer,product));
  const record=customer&&product?customerPriceRecord(customer.id,product.id):null;
  const rawCustom=record?.custom_unit_price===null||record?.custom_unit_price===undefined?null:Number(record.custom_unit_price);
  const custom=Number.isFinite(rawCustom)?Math.max(0,rawCustom):null;
  const rawDiscount=record?.discount_percent===null||record?.discount_percent===undefined?null:Number(record.discount_percent);
  const storedDiscount=Number.isFinite(rawDiscount)?Math.min(100,Math.max(-1000,rawDiscount)):null;
  const unit=Math.max(0,roundMoney(custom!==null?custom:list*(1-(storedDiscount||0)/100)));
  const discount=storedDiscount!==null?storedDiscount:(record&&list>0?roundMoney((1-unit/list)*100):0);
  return {list,unit,record,customPrice:custom,discountPercent:discount,note:record?.note||'',hasCustom:Boolean(record),saving:roundMoney(list-unit)};
}
function priceVatSuffix(customer){ return customer?.type==='azienda'?' + IVA':''; }
function priceSummary(customer,product){
  const e=effectivePrice(customer,product); if(!customer||!product) return 'Prezzo da definire';
  if(!e.hasCustom) return `${euro(e.unit)}${priceVatSuffix(customer)} a base · listino standard`;
  const discount=e.discountPercent>0?` · sconto ${String(e.discountPercent).replace('.',',')}%`:'';
  return `${euro(e.unit)}${priceVatSuffix(customer)} a base · prezzo personalizzato${discount} (listino ${euro(e.list)}${priceVatSuffix(customer)})${e.note?' · '+e.note:''}`;
}
function priceBadge(customer,product){
  const e=effectivePrice(customer,product);
  return e.hasCustom?`<span class="pill green">Prezzo personalizzato ${euro(e.unit)}${priceVatSuffix(customer)}${e.discountPercent>0?' · -'+String(e.discountPercent).replace('.',',')+'%':''}</span>`:`<span class="muted">Listino ${euro(e.list)}${priceVatSuffix(customer)}</span>`;
}
function normalizedPriceSelection(list,customRaw,discountRaw){
  let custom=parseDecimal(customRaw), discount=parseDecimal(discountRaw);
  if(Number.isNaN(custom)||Number.isNaN(discount)) throw new Error('Prezzo o sconto non valido.');
  if(custom!==null&&custom<0) throw new Error('Il prezzo personalizzato non può essere negativo.');
  if(discount!==null&&(discount<0||discount>100)) throw new Error('Lo sconto deve essere tra 0 e 100%.');
  if(custom===null&&discount===null) return {custom_unit_price:null,discount_percent:null,unit:list};
  if(custom!==null&&discount===null) discount=list>0?roundMoney((1-custom/list)*100):0;
  if(custom===null&&discount!==null) custom=roundMoney(list*(1-discount/100));
  return {custom_unit_price:roundMoney(custom),discount_percent:roundMoney(discount),unit:roundMoney(custom)};
}
function pricePreviewHtml(type,product,customRaw,discountRaw){
  if(!product) return 'Seleziona un prodotto.';
  const list=standardUnitPrice(type,product);
  try{
    const sel=normalizedPriceSelection(list,customRaw,discountRaw);
    const suffix=type==='azienda'?' + IVA':'';
    if(sel.custom_unit_price===null) return `<strong>${euro(list)}${suffix}</strong> a base · listino standard`;
    return sel.discount_percent>=0?`<strong>${euro(sel.unit)}${suffix}</strong> a base · listino ${euro(list)}${suffix} · sconto ${String(sel.discount_percent).replace('.',',')}% · risparmio ${euro(list-sel.unit)} a base`:`<strong>${euro(sel.unit)}${suffix}</strong> a base · prezzo personalizzato superiore al listino ${euro(list)}${suffix}`;
  }catch(e){ return esc(e.message); }
}
const MENJA_CLUB_DEFAULTS = {menja_club_enabled:true,menja_club_price:10,menja_club_double_points_days:30,menja_club_points_multiplier:2,menja_club_membership_days:365,menja_club_welcome_voucher_days:90,menja_club_birthday_voucher_days:30};
function fidelitySettings(){ const row=Object.fromEntries(Object.entries(state.fidelity_settings?.[0]||{}).filter(([,v])=>v!==null&&v!==undefined)); return {...MENJA_CLUB_DEFAULTS,id:1,enabled:true,points_per_base:1,points_per_euro:0,reward_threshold:20,reward_description:'1 base pizza precotta gratis',points_expiry_days:365,accrual_event:'ritirato',...row}; }
function menjaClubSettings(){ const s=fidelitySettings(); return {enabled:s.enabled!==false&&s.menja_club_enabled!==false,price:Number(s.menja_club_price??10),doubleDays:Math.max(1,Number(s.menja_club_double_points_days||30)),multiplier:Math.max(1,Number(s.menja_club_points_multiplier||2)),membershipDays:Math.max(1,Number(s.menja_club_membership_days||365)),welcomeDays:Math.max(1,Number(s.menja_club_welcome_voucher_days||90)),birthdayDays:Math.max(1,Number(s.menja_club_birthday_voucher_days||30))}; }
function menjaClubMemberships(customerId=null){ return [...(state.menja_club_memberships||[])].filter(m=>!customerId||m.customer_id===customerId).sort((a,b)=>new Date(b.created_at)-new Date(a.created_at)); }
function menjaClubEffectiveStatus(m){
  if(!m) return 'none';
  if(m.status==='active'&&m.expires_at&&new Date(m.expires_at)<=new Date()) return 'expired';
  return m.status||'none';
}
function menjaClubCurrent(customerId){
  const customer=state.customers.find(c=>c.id===customerId);
  if(customer?.type!=='privato') return null;
  const rows=menjaClubMemberships(customerId);
  return rows.find(m=>['requested','active'].includes(menjaClubEffectiveStatus(m)))||rows[0]||null;
}
function customerMenjaClubBadge(customer,place='name'){
  if(customer?.type!=='privato') return '';
  const membership=menjaClubCurrent(customer.id);
  const status=menjaClubEffectiveStatus(membership);
  if(place==='name'&&status==='active'){
    const expiry=membership?.expires_at?' · scadenza '+fmtDate(membership.expires_at):'';
    return `<span class="customer-club-badge" title="Socio Menja Club attivo${esc(expiry)}" aria-label="Socio Menja Club attivo${esc(expiry)}"><img src="assets/menja-club-logo.webp" alt="" loading="lazy" decoding="async"><span>CLUB</span></span>`;
  }
  if(place==='meta'&&status==='requested') return '<span class="customer-club-state is-requested" title="Richiesta Menja Club in attesa di attivazione">Club richiesto</span>';
  if(place==='meta'&&status==='expired') return '<span class="customer-club-state is-expired" title="Iscrizione Menja Club scaduta">Club scaduto</span>';
  return '';
}
function customerMenjaClubSearchText(customer){
  if(customer?.type!=='privato') return '';
  const status=menjaClubEffectiveStatus(menjaClubCurrent(customer.id));
  return status==='active'?' menja club socio attivo':status==='requested'?' menja club richiesto':status==='expired'?' menja club scaduto':'';
}
function menjaClubVouchers(customerId=null){ return [...(state.menja_club_vouchers||[])].filter(v=>!customerId||v.customer_id===customerId).sort((a,b)=>String(a.valid_from||'').localeCompare(String(b.valid_from||''))||new Date(a.created_at)-new Date(b.created_at)); }
function menjaClubVoucherStatus(v){
  if(!v) return 'none';
  if(['used','cancelled'].includes(v.status)) return v.status;
  const today=todayISO();
  if(v.expires_at&&v.expires_at<today) return 'expired';
  const membership=(state.menja_club_memberships||[]).find(m=>m.id===v.membership_id);
  if(membership&&menjaClubEffectiveStatus(membership)!=='active') return 'expired';
  if(v.valid_from&&v.valid_from>today) return 'scheduled';
  return 'available';
}
function menjaClubStatusLabel(status){ return {requested:'Richiesta in attesa',active:'Attivo',expired:'Scaduto',rejected:'Non attivato',cancelled:'Annullato',none:'Non attivo'}[status]||status; }
function menjaClubVoucherLabel(v){ return v?.type==='birthday'?'Buono compleanno':'Buono benvenuto'; }
function menjaClubVoucherStatusLabel(status){ return {scheduled:'In arrivo',available:'Disponibile',used:'Usato',expired:'Scaduto',cancelled:'Annullato'}[status]||status; }
function menjaClubDoubleActive(m){ return menjaClubEffectiveStatus(m)==='active'&&m.double_points_until&&new Date(m.double_points_until)>=new Date(); }
function menjaClubRequests(){ return menjaClubMemberships().filter(m=>m.status==='requested'&&state.customers.find(c=>c.id===m.customer_id)?.type==='privato'); }
const CLUB_TOPPING_CATEGORIES=['Classiche','Sarde','Vegetariane','Piccanti','Premium','Dolci','Altre'];
function clubToppings(){ return [...(state.menja_club_toppings||[])].sort((a,b)=>Number(a.sort_order||0)-Number(b.sort_order||0)||String(a.name||'').localeCompare(String(b.name||''),'it')); }
function clubToppingIsActiveMember(customerId){ return state.customers.find(c=>c.id===customerId)?.type==='privato'&&menjaClubEffectiveStatus(menjaClubCurrent(customerId))==='active'; }
function clubToppingLines(text){ return String(text||'').split(/\r?\n/).map(x=>x.trim()).filter(Boolean); }
function clubToppingImageHtml(t,cls='club-topping-image'){
  const cached=t?.image_path?clubToppingImageUrls.get(t.image_path):null;
  const url=t?.image_url||(cached&&cached.expiresAt>Date.now()?cached.url:'');
  if(url) return `<img class="${cls}" src="${esc(url)}" alt="${esc(t.name||'Condimento Menja Club')}" loading="lazy" decoding="async">`;
  if(t?.image_path) return `<div class="${cls} club-topping-placeholder" data-club-topping-image="${esc(t.image_path)}" role="img" aria-label="Foto ${esc(t.name||'condimento')}">🍕</div>`;
  return `<div class="${cls} club-topping-placeholder" role="img" aria-label="Nessuna foto per ${esc(t?.name||'condimento')}">🍕</div>`;
}
async function hydrateClubToppingImages(root=document){
  if(!HAS_SUPABASE) return;
  const nodes=[...root.querySelectorAll('[data-club-topping-image]')];
  await Promise.all(nodes.map(async node=>{
    const path=node.dataset.clubToppingImage; if(!path) return;
    const cached=clubToppingImageUrls.get(path);
    let url=cached&&cached.expiresAt>Date.now()?cached.url:'';
    if(!url){
      const {data,error}=await sb.storage.from('menja-club-toppings').createSignedUrl(path,3600);
      if(error||!data?.signedUrl) return;
      url=data.signedUrl; clubToppingImageUrls.set(path,{url,expiresAt:Date.now()+55*60*1000});
    }
    const img=document.createElement('img'); img.className=node.className; img.src=url; img.alt=node.getAttribute('aria-label')||'Foto condimento'; img.loading='lazy'; img.decoding='async';
    node.replaceWith(img);
  }));
}
function clubToppingCardHtml(t,{admin=false,preview=false}={}){
  const meta=[t.category||'Altre',t.prep_minutes?`${t.prep_minutes} min`:'',t.difficulty||''].filter(Boolean).join(' · ');
  return `<article class="club-topping-card ${t.active===false?'inactive':''}">
    ${clubToppingImageHtml(t)}
    <div class="club-topping-body"><span class="eyebrow">${esc(meta)}</span><h3>${esc(t.name)}</h3>
    ${t.description?`<p>${esc(t.description)}</p>`:''}
    <p class="notice club-inspiration-note"><strong>Solo ispirazione:</strong> non acquistabile né ordinabile. Copia la ricetta e preparala a casa.</p>
    <div class="row club-topping-actions">${preview?'<button type="button" class="primary" disabled>Anteprima ricetta da copiare a casa</button>':`<button type="button" class="primary" onclick="clubToppingDetail('${t.id}')">Vedi ricetta da copiare a casa</button>`}
    ${admin?`<button type="button" onclick="clubToppingForm('${t.id}')">Modifica</button><button type="button" onclick="clubToppingDuplicate('${t.id}')">Duplica</button><button type="button" onclick="clubToppingMove('${t.id}',-1)" aria-label="Sposta su">↑</button><button type="button" onclick="clubToppingMove('${t.id}',1)" aria-label="Sposta giù">↓</button><button type="button" class="danger" onclick="clubToppingDelete('${t.id}')">Elimina</button>`:''}</div>
    ${admin?`<p class="muted">${t.active===false?'⚪ Nascosto ai soci':'🟢 Visibile ai soci attivi'} · ordine ${Number(t.sort_order||0)}</p>`:''}
    ${preview?'<p class="muted">Anteprima amministratore</p>':''}</div></article>`;
}
function clubToppingDetail(id){
  const t=clubToppings().find(x=>x.id===id); if(!t) return toast('Condimento non trovato.');
  if(!isAdmin()&&!(isPrivateCustomer()&&clubToppingIsActiveMember(profile.customer_id)&&t.active!==false)) return toast('Menu di ispirazione ai condimenti riservato ai soci Menja Club attivi.');
  const ingredients=clubToppingLines(t.ingredients), steps=clubToppingLines(t.preparation);
  openModal(t.name,`<div class="club-topping-detail">${clubToppingImageHtml(t,'club-topping-detail-image')}
    <p class="eyebrow">${esc([t.category,t.prep_minutes?t.prep_minutes+' minuti':'',t.difficulty].filter(Boolean).join(' · '))}</p>
    ${t.description?`<p>${esc(t.description)}</p>`:''}
    <p class="notice club-inspiration-note"><strong>Menu di ispirazione, non acquistabile:</strong> questo condimento non si ordina e non ha un prezzo. Puoi ispirarti alla ricetta o copiarla e prepararla a casa.</p>
    <h3>Ingredienti e dosi</h3>${ingredients.length?`<ul>${ingredients.map(x=>`<li>${esc(x)}</li>`).join('')}</ul>`:'<p class="muted">Ingredienti da completare.</p>'}
    <h3>Preparazione</h3>${steps.length?`<ol>${steps.map(x=>`<li>${esc(x)}</li>`).join('')}</ol>`:'<p class="muted">Preparazione da completare.</p>'}
    <div class="row"><button class="primary" onclick="closeModal();go('new-order')">Ordina le basi precotte</button><button onclick="closeModal()">Chiudi</button></div></div>`);
  hydrateClubToppingImages($('#modalBackdrop'));
}
function clubToppingsCustomerSection(customerId){
  const active=clubToppingIsActiveMember(customerId);
  if(!active){
    return `<section class="section club-toppings-locked" id="club-inspiration-home-target"><div class="section-head"><div><span class="eyebrow">Solo Menja Club</span><h2>🍕 Menu di ispirazione ai condimenti</h2><p class="muted">Idee e ricette da ispirarsi o copiare a casa. <strong>Non è un menu acquistabile:</strong> i condimenti non si ordinano e non hanno prezzo.</p></div><span class="pill">🔒 Riservato ai soci</span></div>
      <div class="club-topping-blur" aria-hidden="true">${[1,2,3].map(()=>'<article><div>🍕</div><span></span><span></span></article>').join('')}</div>
      <p><strong>Nelle regole del Menja Club è incluso anche il diritto al nostro menu di ispirazione ai condimenti:</strong> aderendo e con iscrizione attiva potrai vedere ricette da copiare a casa, oltre a base gratis, punti doppi e buono compleanno. I condimenti mostrati non sono acquistabili né ordinabili. La Fidelity gratuita da sola non include il menu; richieste in attesa o iscrizioni scadute non danno accesso.</p></section>`;
  }
  const rows=clubToppings().filter(t=>t.active!==false);
  const categories=['Tutte',...new Set(rows.map(t=>t.category||'Altre'))];
  if(!categories.includes(clubToppingCategory)) clubToppingCategory='Tutte';
  const visible=clubToppingCategory==='Tutte'?rows:rows.filter(t=>(t.category||'Altre')===clubToppingCategory);
  return `<section class="section club-toppings-section" id="club-inspiration-home-target"><div class="section-head"><div><span class="eyebrow">Menja Club attivo</span><h2>🍕 Menu di ispirazione ai condimenti</h2><p class="muted">È un diritto incluso nel tuo Menja Club attivo. <strong>Non è acquistabile né ordinabile:</strong> scegli un’idea, ispirati o copia ingredienti, dosi e preparazione e realizza la pizza a casa.</p></div><span class="pill green">${rows.length} idee</span></div>
    ${clubToppingsMigrationMissing?'<div class="notice error">Menu di ispirazione ai condimenti in attivazione tecnica.</div>':rows.length?`<div class="club-topping-filters">${categories.map(c=>`<button type="button" class="${c===clubToppingCategory?'primary':''}" onclick="clubToppingCategory='${esc(c)}';render()">${esc(c)}</button>`).join('')}</div><div class="club-toppings-grid">${visible.map(t=>clubToppingCardHtml(t)).join('')}</div>`:emptyState('Menu di ispirazione in preparazione','Massimo sta preparando le prime ricette di condimento da copiare a casa per i soci Menja Club. Non saranno acquistabili né ordinabili.','','')}
  </section>`;
}
function clubToppingsAdminSection(){
  const rows=clubToppings(), visible=rows.filter(t=>t.active!==false).length;
  return `<div class="club-toppings-admin"><div class="section-head"><div><span class="eyebrow">Contenuto riservato ai soci attivi · solo ispirazione</span><h3 class="club-subtitle">🍕 Menu di ispirazione ai condimenti Menja Club</h3><p class="muted">Aggiungi ricette con foto, ingredienti, dosi e preparazione perché i soci possano ispirarsi o copiarle a casa. <strong>Non sono prodotti acquistabili né ordinabili e non hanno prezzo/carrello.</strong> I privati non soci vedono solo l’invito bloccato; le aziende non lo vedono mai.</p></div><button type="button" class="primary" onclick="clubToppingForm()">+ Aggiungi ricetta di ispirazione</button></div>
  ${clubToppingsMigrationMissing?'<div class="notice error"><strong>Da attivare su Supabase:</strong> esegui <code>supabase/migrations/20270101_menja_club_condimenti.sql</code>. Fino ad allora non puoi salvare ricette reali.</div>':''}
  <p class="muted">${visible} visibili ai soci · ${rows.length-visible} nascosti</p>
  ${rows.length?`<div class="club-toppings-grid">${rows.map(t=>clubToppingCardHtml(t,{admin:true})).join('')}</div>`:emptyState('Nessuna ricetta di ispirazione ancora','Premi “Aggiungi ricetta di ispirazione” e crea la prima idea da copiare a casa per i soci Menja Club.','','')}
  </div>`;
}
async function clubToppingMove(id,direction){
  if(!isAdmin()) return;
  const rows=clubToppings(), i=rows.findIndex(t=>t.id===id), j=i+direction;
  if(i<0||j<0||j>=rows.length) return;
  const a=rows[i],b=rows[j],ao=Number(a.sort_order||0),bo=Number(b.sort_order||0);
  try{
    await dbUpdate('menja_club_toppings',a.id,{sort_order:bo===ao?ao+direction:bo});
    await dbUpdate('menja_club_toppings',b.id,{sort_order:ao});
    render();
  }catch(e){toast(friendlyError(e));}
}
async function clubToppingRemoveImageIfUnused(path,exceptId=null){ if(!HAS_SUPABASE||!path) return; if(clubToppings().some(x=>x.id!==exceptId&&x.image_path===path)) return; await sb.storage.from('menja-club-toppings').remove([path]); clubToppingImageUrls.delete(path); }
async function clubToppingDuplicate(id){
  if(!isAdmin()) return;
  const t=clubToppings().find(x=>x.id===id); if(!t) return;
  const {id:_id,created_at:_c,updated_at:_u,created_by:_b,...copy}=t;
  try{ await dbInsert('menja_club_toppings',{...copy,name:(t.name+' (copia)').slice(0,120),active:false,sort_order:Math.max(0,...clubToppings().map(x=>Number(x.sort_order||0)))+10}); toast('Ricetta di ispirazione duplicata e nascosta: modificala e attivala quando è pronta.'); render(); }
  catch(e){toast(friendlyError(e));}
}
async function clubToppingDelete(id){
  if(!isAdmin()) return;
  const t=clubToppings().find(x=>x.id===id); if(!t||!confirm(`Eliminare definitivamente “${t.name}” dal menu di ispirazione ai condimenti?`)) return;
  try{
    await dbDelete('menja_club_toppings',id);
    await clubToppingRemoveImageIfUnused(t.image_path,id); toast('Ricetta di ispirazione eliminata.'); render();
  }catch(e){toast(friendlyError(e));}
}
function clubToppingForm(id=''){
  if(!isAdmin()) return;
  if(clubToppingsMigrationMissing&&HAS_SUPABASE) return toast('Esegui prima la migrazione Menu di ispirazione ai condimenti su Supabase.');
  const t=clubToppings().find(x=>x.id===id)||{category:'Classiche',difficulty:'Facile',prep_minutes:10,active:true,sort_order:Math.max(0,...clubToppings().map(x=>Number(x.sort_order||0)))+10};
  openModal(id?'Modifica ricetta di ispirazione':'Nuova ricetta di ispirazione Menja Club',`<form id="clubToppingForm" class="form-grid">
    <p class="full notice club-inspiration-note"><strong>Solo ispirazione:</strong> questa ricetta non sarà acquistabile né ordinabile e non avrà prezzo. I soci potranno ispirarsi o copiarla a casa.</p>
    <label class="full">Nome ricetta / condimento<input name="name" required maxlength="120" value="${esc(t.name||'')}" placeholder="Es. Alghero Rossa"></label>
    <label>Categoria<select name="category">${CLUB_TOPPING_CATEGORIES.map(c=>`<option ${c===t.category?'selected':''}>${c}</option>`).join('')}</select></label>
    <label>Difficoltà<select name="difficulty">${['Facile','Media','Difficile'].map(c=>`<option ${c===t.difficulty?'selected':''}>${c}</option>`).join('')}</select></label>
    <label>Tempo preparazione (minuti)<input name="prep_minutes" type="number" min="1" max="240" value="${esc(t.prep_minutes||10)}"></label>
    <label>Ordine nel menu di ispirazione<input name="sort_order" type="number" step="1" value="${esc(t.sort_order||0)}"></label>
    <label>Visibilità<select name="active"><option value="true" ${t.active!==false?'selected':''}>Visibile ai soci attivi</option><option value="false" ${t.active===false?'selected':''}>Nascosto / bozza</option></select></label>
    <label class="full">Descrizione breve<textarea name="description" rows="3" maxlength="600" placeholder="Racconta la ricetta da copiare a casa in poche parole">${esc(t.description||'')}</textarea></label>
    <label class="full">Ingredienti e dosi (uno per riga)<textarea name="ingredients" rows="7" placeholder="Salsa di pomodoro — 80 g&#10;Mozzarella julienne — 90 g&#10;Basilico — 4 foglie">${esc(t.ingredients||'')}</textarea></label>
    <label class="full">Preparazione (un passaggio per riga)<textarea name="preparation" rows="7" placeholder="Stendi la salsa sulla base precotta&#10;Aggiungi la mozzarella&#10;Inforna a 240°C per 5 minuti">${esc(t.preparation||'')}</textarea></label>
    <label class="full">Foto dal telefono o computer<input name="photo" type="file" accept="image/jpeg,image/png,image/webp"><small class="muted">JPG, PNG o WebP, massimo 5 MB. La foto resta privata: la vedono solo admin e soci attivi.</small></label>
    <label class="full">Oppure indirizzo foto (URL)<input name="image_url" type="url" value="${esc(t.image_url||'')}" placeholder="https://…"></label>
    ${id&&(t.image_path||t.image_url)?'<label class="full checkbox-row"><input name="remove_photo" type="checkbox" value="1"> Rimuovi la foto attuale</label>':''}
    <div class="full club-topping-preview"><strong>Anteprima socio · solo ispirazione, non acquistabile</strong><div id="clubToppingPreview"></div></div>
    <div class="full row"><button class="primary">Salva ricetta di ispirazione</button><button type="button" onclick="closeModal()">Annulla</button></div></form>`,{modalClass:'wide-modal'});
  const form=$('#clubToppingForm'); let previewObjectUrl='';
  const preview=()=>{
    const f=new FormData(form), file=form.elements.photo.files?.[0];
    if(previewObjectUrl) URL.revokeObjectURL(previewObjectUrl);
    previewObjectUrl=file?URL.createObjectURL(file):'';
    const draft={...t,name:f.get('name')||'Nome ricetta / condimento',category:f.get('category'),difficulty:f.get('difficulty'),prep_minutes:f.get('prep_minutes'),description:f.get('description'),image_url:previewObjectUrl||(f.get('remove_photo')?'':f.get('image_url')),image_path:file||f.get('remove_photo')||f.get('image_url')?'':t.image_path,active:f.get('active')==='true',sort_order:f.get('sort_order')};
    $('#clubToppingPreview').innerHTML=clubToppingCardHtml(draft,{preview:true});
    hydrateClubToppingImages(form);
  };
  form.addEventListener('input',preview); form.addEventListener('change',preview); preview();
  form.onsubmit=async e=>{
    e.preventDefault();
    const submit=form.querySelector('button.primary'); if(submit.disabled) return;
    submit.disabled=true; submit.textContent='Salvataggio…';
    const f=new FormData(form), file=form.elements.photo.files?.[0];
    let uploadedPath='', oldPath=t.image_path||'';
    try{
      const row={name:String(f.get('name')||'').trim(),category:f.get('category'),difficulty:f.get('difficulty'),prep_minutes:f.get('prep_minutes')?Number(f.get('prep_minutes')):null,sort_order:Number(f.get('sort_order')||0),active:f.get('active')==='true',description:String(f.get('description')||'').trim()||null,ingredients:String(f.get('ingredients')||'').trim()||null,preparation:String(f.get('preparation')||'').trim()||null,image_url:String(f.get('image_url')||'').trim()||null,image_path:oldPath||null};
      if(!row.name) throw new Error('Inserisci il nome della ricetta / condimento.');
      if(row.image_url&&!/^https:\/\//i.test(row.image_url)) throw new Error('L’indirizzo foto deve iniziare con https://');
      if(file){
        if(!['image/jpeg','image/png','image/webp'].includes(file.type)) throw new Error('Foto non valida: usa JPG, PNG o WebP.');
        if(file.size>5*1024*1024) throw new Error('Foto troppo grande: massimo 5 MB.');
        if(HAS_SUPABASE){
          const ext=file.type==='image/png'?'png':file.type==='image/webp'?'webp':'jpg';
          uploadedPath=`${id||uid()}/${Date.now()}.${ext}`;
          const {error}=await sb.storage.from('menja-club-toppings').upload(uploadedPath,file,{contentType:file.type,upsert:false});
          if(error) throw error;
          row.image_path=uploadedPath; row.image_url=null;
        }else{
          row.image_url=await new Promise((resolve,reject)=>{const r=new FileReader();r.onload=()=>resolve(r.result);r.onerror=reject;r.readAsDataURL(file);});
          row.image_path=null;
        }
      }else if(f.get('remove_photo')){
        row.image_url=null; row.image_path=null;
      }else if(row.image_url){
        row.image_path=null;
      }
      if(id) await dbUpdate('menja_club_toppings',id,row); else await dbInsert('menja_club_toppings',row);
      if(oldPath&&oldPath!==row.image_path) await clubToppingRemoveImageIfUnused(oldPath,id||null);
      closeModal(); toast('Ricetta salvata nel menu di ispirazione Menja Club.'); render();
    }catch(err){
      if(HAS_SUPABASE&&uploadedPath) await sb.storage.from('menja-club-toppings').remove([uploadedPath]);
      toast(friendlyError(err)); submit.disabled=false; submit.textContent='Salva ricetta di ispirazione';
    }
  };
}

function fidelityAccount(customerId){ return state.fidelity_accounts?.find(a=>a.customer_id===customerId) || {customer_id:customerId,points_balance:0,lifetime_earned:0,lifetime_redeemed:0}; }
function fidelityTransactions(customerId=null){ return [...(state.fidelity_transactions||[])].filter(t=>!customerId||t.customer_id===customerId).sort((a,b)=>new Date(b.created_at)-new Date(a.created_at)); }
function fidelityNextExpiry(customerId){ return [...(state.fidelity_point_lots||[])].filter(l=>l.customer_id===customerId&&Number(l.points_remaining)>0&&l.expires_at).sort((a,b)=>new Date(a.expires_at)-new Date(b.expires_at))[0]||null; }
function productName(id){ return state.products.find(p=>p.id===id)?.name || 'Prodotto'; }
function allocationLot(a){ return a?.lot_id ? state.lots.find(l=>l.id===a.lot_id) : null; }
function allocationLotCode(a){ return allocationLot(a)?.code || a?.lot_code_snapshot || 'lotto eliminato'; }
function allocationLotExpiry(a){ return allocationLot(a)?.expiry_date || a?.expiry_date_snapshot || null; }
function allocationIsDelivered(a){
  const o=state.orders.find(x=>x.id===a.order_id);
  return Boolean(a.delivered || ['consegnato','ritirato'].includes(o?.status) || state.deliveries.some(d=>d.order_id===a.order_id&&['consegnata','ritirata'].includes(d.status)));
}
function productionStats(id){
  const lots=state.lots.filter(l=>l.production_id===id);
  const lotIds=new Set(lots.map(l=>l.id));
  const allocations=state.lot_allocations.filter(a=>lotIds.has(a.lot_id));
  const delivered=allocations.filter(allocationIsDelivered);
  const usages=state.production_ingredient_usages.filter(u=>u.production_id===id);
  return {lots,allocations,delivered,usages,
    available:lots.reduce((a,l)=>a+Number(l.quantity_available||0),0),
    allocated:allocations.reduce((a,x)=>a+Number(x.quantity||0),0),
    deliveredQty:delivered.reduce((a,x)=>a+Number(x.quantity||0),0),
    orders:new Set(allocations.map(a=>a.order_id)).size,
    deliveredOrders:new Set(delivered.map(a=>a.order_id)).size};
}
function fmtQty(v){ const n=Number(v||0); return Number.isInteger(n)?String(n):String(Math.round(n*100000)/100000).replace('.',','); }
function ingredientLotUsed(lotId){ return state.production_ingredient_usages.filter(u=>u.ingredient_lot_id===lotId).reduce((a,u)=>a+Number(u.quantity_used||0)+Number(u.quantity_lost||0),0); }
function ingredientUsed(ingredientId){ const ids=new Set(state.ingredient_lots.filter(l=>l.ingredient_id===ingredientId).map(l=>l.id)); return state.production_ingredient_usages.filter(u=>ids.has(u.ingredient_lot_id)||u.ingredient_id_snapshot===ingredientId).reduce((a,u)=>a+Number(u.quantity_used||0)+Number(u.quantity_lost||0),0); }
function ingredientUsageStats(ingredientId){ const ids=new Set(state.ingredient_lots.filter(l=>l.ingredient_id===ingredientId).map(l=>l.id)); const usages=state.production_ingredient_usages.filter(u=>ids.has(u.ingredient_lot_id)); return {usages,used:usages.reduce((a,u)=>a+Number(u.quantity_used||0),0),lost:usages.reduce((a,u)=>a+Number(u.quantity_lost||0),0),productions:new Set(usages.map(u=>u.production_id)).size}; }
function ingredientLotUsageStats(lotId){ const usages=state.production_ingredient_usages.filter(u=>u.ingredient_lot_id===lotId); return {usages,used:usages.reduce((a,u)=>a+Number(u.quantity_used||0),0),lost:usages.reduce((a,u)=>a+Number(u.quantity_lost||0),0),productions:new Set(usages.map(u=>u.production_id)).size}; }
function snapshotUsage(u,lotId=null){ const l=state.ingredient_lots.find(x=>x.id===(lotId||u.ingredient_lot_id)); const i=state.ingredients.find(x=>x.id===l?.ingredient_id); return {...u,ingredient_lot_id:null,ingredient_id_snapshot:u.ingredient_id_snapshot||i?.id||null,ingredient_name_snapshot:u.ingredient_name_snapshot||i?.name||'Ingrediente eliminato',supplier_snapshot:u.supplier_snapshot||i?.supplier||null,unit_snapshot:u.unit_snapshot||i?.unit||'',supplier_lot_code_snapshot:u.supplier_lot_code_snapshot||l?.supplier_lot_code||'Lotto eliminato',lot_received_date_snapshot:u.lot_received_date_snapshot||l?.received_date||null,lot_expiry_date_snapshot:u.lot_expiry_date_snapshot||l?.expiry_date||null,lot_unit_cost_snapshot:u.lot_unit_cost_snapshot??l?.unit_cost??i?.unit_cost??null,source_deleted_at:u.source_deleted_at||new Date().toISOString()}; }
function unreadChat(customerId=null){
  if(customerId&&chatSummaries[customerId]) return Number(chatSummaries[customerId].unread_count||0);
  if(!customerId&&dashboardAggregates?.unread_chat!==undefined) return Number(dashboardAggregates.unread_chat||0);
  return state.chat_messages.filter(m=>!m.read_at && (isAdmin() ? m.sender_role==='cliente' : m.sender_role==='admin') && (!customerId || m.customer_id===customerId)).length;
}
function unreadNotifications(){
  const scoped=n=>!n.read_at && (isAdmin() ? n.recipient_role==='admin' : n.recipient_role==='cliente' && n.recipient_customer_id===profile?.customer_id);
  if(dashboardAggregates?.unread_notifications!==undefined){
    const hiddenKnown=(state.notifications||[]).filter(n=>scoped(n)&&!isVisibleNotification(n)).length;
    return Math.max(0,Number(dashboardAggregates.unread_notifications||0)-hiddenKnown);
  }
  return visibleNotifications().filter(scoped).length;
}

/* ---------- DEMO locale ---------- */
function demoSeed(){
  const adminId='demo-admin', clientProfileId='demo-client-profile', customerId='demo-customer', privateProfileId='demo-private-profile', privateCustomerId='demo-private-customer', productId='demo-product';
  return {
    profiles:[
      {id:adminId,email:'admin@demo.local',full_name:'Massimo (demo)',role:'admin',approved:true,customer_id:null},
      {id:clientProfileId,email:'cliente@demo.local',full_name:'Cliente Demo',role:'cliente',customer_type:'azienda',approved:true,customer_id:customerId},
      {id:privateProfileId,email:'privato@demo.local',full_name:'Privato Demo',role:'cliente',customer_type:'privato',approved:true,customer_id:privateCustomerId}
    ],
    customers:[{id:customerId,name:'Hotel Demo',type:'azienda',contact_name:'Referente Demo',phone:'',email:'cliente@demo.local',delivery_address:'Alghero',active:true},{id:privateCustomerId,name:'Privato Demo',type:'privato',contact_name:'Privato Demo',phone:'',email:'privato@demo.local',delivery_address:'Alghero',birth_date:null,active:true}],
    products:[{id:productId,sku:'BASE-30-CLASSICA',name:'Base pizza precotta classica',format:'Ø 30 cm',weight_g:280,price_business:3,price_private:3.5,vat_rate:10,shelf_life_days:40,allergens:'Glutine',active:true}],
    customer_product_prices:[{id:'demo-price-hotel',customer_id:customerId,product_id:productId,custom_unit_price:2.7,discount_percent:10,note:'Prezzo demo riservato'}],
    orders:[],order_items:[],productions:[],lots:[],lot_allocations:[],ingredients:[],suppliers:[{id:'demo-supplier',name:'Ditta Calaresu (demo)',contact_name:'Referente demo',phone:'',whatsapp:'',email:'',city:'Alghero',active:true}],ingredient_lots:[],production_ingredient_usages:[],stock_movements:[],deliveries:[],invoices:[],payments:[],
    haccp_items:['Impastatrice','Impallinatrice','Banco di lavoro','Ferma-lievita / frigo','Forno','Sigillatrice','Lavapentole','Area confezionamento','Pavimenti','Servizi igienici'].map((equipment,i)=>({id:'haccp-'+i,equipment,check_type:equipment.includes('frigo')?'temperatura':'pulizia',frequency:'giornaliera',expected_value:equipment.includes('frigo')?'0–4 °C':'Pulito',active:true,sort_order:i})),
    haccp_days:[],haccp_checks:[],haccp_company_profile:[{id:1,trade_name:'Menja i Mut — Pizza Lab',city:'Alghero',province:'SS',activity_description:'Produzione e vendita di basi pizza precotte'}],haccp_documents:[],chat_messages:[],notifications:[],
    fidelity_settings:[{id:1,enabled:true,points_per_base:1,points_per_euro:0,reward_threshold:20,reward_description:'1 base pizza precotta gratis',points_expiry_days:365,accrual_event:'ritirato',...MENJA_CLUB_DEFAULTS}],
    fidelity_accounts:[{customer_id:privateCustomerId,points_balance:0,lifetime_earned:0,lifetime_redeemed:0}],mrp_settings:[{id:1,horizon_days:14,safety_bases:0,batch_multiple:1,include_new_orders:true}],product_recipe_items:[],product_dough_settings:[],supplier_orders:[],supplier_order_items:[],supplier_order_receipts:[],lot_recall_events:[],inventory_sessions:[],inventory_items:[],payment_reminders:[],recurring_orders:[],recurring_order_items:[],recurring_order_occurrences:[],backup_runs:[],
    fidelity_transactions:[],fidelity_point_lots:[],menja_club_memberships:[],menja_club_vouchers:[],menja_club_toppings:[],order_reminder_settings:[{id:1,enabled:true,reminder_time:'18:00',timezone:'Europe/Rome'}]
  };
}
function loadDemo(){
  try { const seed=demoSeed(); const saved=JSON.parse(localStorage.getItem('menja-demo-state')||'{}'); state={...seed,...saved}; for(const t of TABLES) if(!Array.isArray(state[t])) state[t]=seed[t]||[]; }
  catch { state = demoSeed(); }
  state.products=sortedProducts();
  const savedProfile = localStorage.getItem('menja-demo-profile');
  profile = state.profiles.find(p=>p.id===savedProfile) || null;
  user = profile ? {id:profile.id,email:profile.email} : null;
}
function saveDemo(){ if(!HAS_SUPABASE) localStorage.setItem('menja-demo-state',JSON.stringify(state)); }

/* ---------- Data layer ---------- */
async function loadData(){
  if(loadInFlight){ loadQueued=true; return; }
  loadInFlight=true;
  try{ await loadDataInner(); } finally { loadInFlight=false; if(loadQueued){loadQueued=false; setTimeout(()=>loadData().then(()=>{if(!isInteracting())render();}),60);} }
}
function rowCursor(row,column='created_at'){ return row&&row[column]!=null?{column,value:row[column],id:row.id}:null; }
function applyCursor(query,cursor){
  const column=cursor?.column||'created_at';
  const value=cursor?.value??cursor?.created_at;
  if(value==null||!cursor?.id||!/^[a-z_]+$/.test(column)) return query;
  const ts=String(value).replace(/"/g,'');
  return query.or(`${column}.lt."${ts}",and(${column}.eq."${ts}",id.lt.${cursor.id})`);
}
function sortNewest(rows,column='created_at'){ return [...rows].sort((a,b)=>String(b[column]||'').localeCompare(String(a[column]||''))||String(b.id||'').localeCompare(String(a.id||''))); }
function mergeRows(table,rows){
  if(table==='orders'){ for(const o of rows||[]) if(isCancelledOrder(o)) cancelledOrderIds.add(o.id); rows=visibleOrders(rows); }
  if(table==='notifications') rows=visibleNotifications(rows);
  if(table==='deliveries'){
    const hiddenIds=new Set((rows||[]).filter(d=>d.hidden_at||cancelledOrderIds.has(d.order_id)).map(d=>d.id));
    if(hiddenIds.size) state.deliveries=(state.deliveries||[]).filter(d=>!hiddenIds.has(d.id));
    rows=(rows||[]).filter(d=>!d.hidden_at&&!cancelledOrderIds.has(d.order_id));
  }
  const keyOf=r=>r?.id||r?.customer_id; const map=new Map((state[table]||[]).map(r=>[keyOf(r),r]));
  for(const row of rows||[]) if(keyOf(row)) map.set(keyOf(row),row);
  state[table]=[...map.values()];
  if(table==='stock_movements') state[table]=sortNewest(state[table],'movement_date');
  else if(['orders','chat_messages','notifications','fidelity_transactions','deliveries','invoices','payments'].includes(table)) state[table]=sortNewest(state[table]);
  return rows||[];
}
async function fetchRows(table,{limit=PAGE_SIZE,order=['created_at',false],apply=null,cursor=null,secondaryOrder=true}={}){
  let query=sb.from(table).select('*');
  if(apply) query=apply(query);
  query=applyCursor(query,cursor);
  if(order){ query=query.order(order[0],{ascending:order[1],nullsFirst:false}); if(secondaryOrder&&table!=='fidelity_accounts') query=query.order('id',{ascending:order[1]}); }
  const {data,error}=await query.limit(limit);
  if(error) throw error;
  return data||[];
}
async function fetchInChunks(table,column,ids,{limit=1000}={}){
  const unique=[...new Set((ids||[]).filter(Boolean))]; const out=[]; const seen=new Set();
  const pageSize=Math.max(1,Math.min(1000,Number(limit)||1000));
  for(let i=0;i<unique.length;i+=100){
    const chunk=unique.slice(i,i+100); let from=0;
    while(true){
      const {data,error}=await sb.from(table).select('*').in(column,chunk).order('id',{ascending:true}).range(from,from+pageSize-1);
      if(error) throw error;
      for(const row of data||[]){ const key=row?.id||JSON.stringify(row); if(!seen.has(key)){seen.add(key);out.push(row);} }
      if(!data||data.length<pageSize) break;
      from+=pageSize;
    }
  }
  return out;
}
async function loadOrderRelations(orderIds){
  if(!HAS_SUPABASE||!orderIds?.length) return;
  const [items,allocs,invoices,deliveries]=await Promise.all([
    fetchInChunks('order_items','order_id',orderIds),
    fetchInChunks('lot_allocations','order_id',orderIds),
    fetchInChunks('invoices','order_id',orderIds),
    fetchInChunks('deliveries','order_id',orderIds)
  ]);
  mergeRows('order_items',items); mergeRows('lot_allocations',allocs);
  mergeRows('invoices',invoices); mergeRows('deliveries',deliveries);
  const invoiceIds=invoices.map(i=>i.id);
  if(invoiceIds.length) mergeRows('payments',await fetchInChunks('payments','invoice_id',invoiceIds));
}
async function loadPaginationAggregates(){
  if(!HAS_SUPABASE||!profile?.approved) return;
  const [dash,customers,chats]=await Promise.all([
    sb.rpc('pagination_dashboard_aggregates'),
    sb.rpc('pagination_customer_aggregates',{p_customer_id:null}),
    sb.rpc('pagination_chat_summaries')
  ]);
  const errors=[dash.error,customers.error,chats.error].filter(Boolean);
  paginationMigrationMissing=errors.some(e=>/function|schema cache|PGRST202/i.test(e.message||''));
  dashboardAggregates=dash.error?null:(dash.data||null); if(dashboardAggregates) dashboardUpdatedAt=Date.now();
  customerAggregates=customers.error?{}:Object.fromEntries((customers.data||[]).map(r=>[r.customer_id,r]));
  chatSummaries=chats.error?{}:Object.fromEntries((chats.data||[]).map(r=>[r.customer_id,r]));
}
async function reconcileLoadedRows(table,previousRows,freshRows){
  const fresh=new Map((freshRows||[]).map(r=>[r.id,r]));
  const extraIds=[...new Set((previousRows||[]).map(r=>r.id).filter(id=>id&&!fresh.has(id)))];
  if(extraIds.length){
    const stillThere=await fetchInChunks(table,'id',extraIds);
    for(const row of stillThere) fresh.set(row.id,row);
  }
  return sortNewest([...fresh.values()]);
}
async function loadDataInner(){
  if(!HAS_SUPABASE){ saveDemo(); processAdminAlarmNotifications(); return; }
  fidelityMigrationMissing=false; menjaClubMigrationMissing=false; clubToppingsMigrationMissing=false; haccpAslMigrationMissing=false; pricingMigrationMissing=false;
  suppliersMigrationMissing=false; orderReminderMigrationMissing=false; purchaseMigrationMissing=false; doughMigrationMissing=false; operationsMigrationMissing=false; dataTruncatedTables=[];
  const previous=state;
  const specs={
    customers:{limit:500,order:['name',true]},products:{limit:200,order:['name',true]},
    productions:{limit:100,order:['production_date',false]},
    lots:{limit:500,order:['expiry_date',true]},ingredients:{limit:500,order:['name',true]},
    suppliers:{limit:500,order:['name',true]},ingredient_lots:{limit:500,order:['expiry_date',true]},
    production_ingredient_usages:{limit:100},deliveries:{limit:100},invoices:{limit:100},payments:{limit:100},
    haccp_items:{limit:500,order:['sort_order',true]},haccp_days:{limit:62,order:['day',false]},haccp_company_profile:{limit:1,order:null},haccp_documents:{limit:500,order:['expiry_date',true]},
    customer_product_prices:{limit:1000,order:['updated_at',false]},fidelity_settings:{limit:1,order:null},
    fidelity_accounts:{limit:1000,order:['updated_at',false]},fidelity_transactions:{limit:PAGE_SIZE},
    fidelity_point_lots:{limit:500,order:['expires_at',true],apply:q=>q.gt('points_remaining',0)},
    menja_club_memberships:{limit:500},menja_club_vouchers:{limit:500,order:['valid_from',true]},menja_club_toppings:{limit:500,order:['sort_order',true]},
    order_reminder_settings:{limit:1,order:null},mrp_settings:{limit:1,order:null},product_recipe_items:{limit:1000,order:['updated_at',false]},product_dough_settings:{limit:200,order:['updated_at',false],secondaryOrder:false},supplier_orders:{limit:200},supplier_order_items:{limit:1000},supplier_order_receipts:{limit:1000},lot_recall_events:{limit:200},inventory_sessions:{limit:100},inventory_items:{limit:1000,order:['updated_at',false]},payment_reminders:{limit:200},recurring_orders:{limit:200,order:['next_date',true]},recurring_order_items:{limit:1000},recurring_order_occurrences:{limit:500,order:['scheduled_date',true]},backup_runs:{limit:100}
  };
  if(warehouseMovementsUnlocked) specs.stock_movements={limit:100,order:['movement_date',false]};
  const failed=[];
  const loadSpec=async(table,spec)=>{
    try{ return [table,await fetchRows(table,spec),null]; }
    catch(error){
      console.warn(table,error.message);
      if(OPTIONAL_TABLES.has(table)){
        if(table==='suppliers') suppliersMigrationMissing=true;
        else if(table==='customer_product_prices') pricingMigrationMissing=true;
        else if(table==='order_reminder_settings') orderReminderMigrationMissing=true;
        else if(table==='product_dough_settings') doughMigrationMissing=isMissingSchemaObject(error,['product_dough_settings']);
        else if(['lot_recall_events','inventory_sessions','inventory_items','payment_reminders','recurring_orders','recurring_order_items','recurring_order_occurrences','backup_runs'].includes(table)) operationsMigrationMissing=true;
        else if(['mrp_settings','product_recipe_items','supplier_orders','supplier_order_items','supplier_order_receipts'].includes(table)) purchaseMigrationMissing=true;
        else if(table==='menja_club_toppings') clubToppingsMigrationMissing=true;
        else if(['haccp_company_profile','haccp_documents'].includes(table)) haccpAslMigrationMissing=true;
        else if(table.startsWith('menja_club_')) menjaClubMigrationMissing=true;
        else fidelityMigrationMissing=true;
      }
      return [table,null,error];
    }
  };
  const [profileRows,orderPageResult,openOrdersResult,cancelledOrdersResult,chatPageResult,notificationPageResult,...specResults]=await Promise.all([
    (async()=>{ try{
      const [pending,recent]=await Promise.all([
        isAdmin()?fetchRows('profiles',{limit:500,apply:q=>q.eq('approved',false)}):Promise.resolve([]),
        fetchRows('profiles',{limit:500})
      ]);
      const map=new Map([...recent,...pending].map(r=>[r.id,r])); return [...map.values()];
    }catch(e){ failed.push('profiles'); return previous.profiles||[]; } })(),
    fetchRows('orders',{limit:PAGE_SIZE,apply:q=>q.neq('status','annullato')}).then(rows=>({rows,ok:true})).catch(e=>{failed.push('orders');return {rows:previous.orders?.slice(0,PAGE_SIZE)||[],ok:false};}),
    fetchRows('orders',{limit:500,order:['requested_date',true],apply:q=>q.in('status',['nuovo','confermato','in_produzione','pronto'])}).then(rows=>({rows,ok:true})).catch(()=>({rows:[],ok:false})),
    fetchRows('orders',{limit:1000,apply:q=>q.eq('status','annullato')}).then(rows=>({rows,ok:true})).catch(()=>({rows:[],ok:false})),
    fetchRows('chat_messages',{limit:CHAT_PAGE_SIZE}).then(rows=>({rows,ok:true})).catch(e=>{failed.push('chat_messages');return {rows:[],ok:false};}),
    fetchRows('notifications',{limit:NOTIFICATION_PAGE_SIZE}).then(rows=>({rows,ok:true})).catch(e=>{failed.push('notifications');return {rows:[],ok:false};}),
    ...Object.entries(specs).map(([t,spec])=>loadSpec(t,spec))
  ]);
  state=Object.fromEntries(TABLES.map(t=>[t,previous[t]||[]]));
  state.profiles=profileRows;
  // Mantieni righe già caricate con "Carica altri" durante realtime/polling,
  // aggiornandole con la prima pagina e aggiungendo eventuali nuove.
  const keepMerged=(table,rows)=>{ const map=new Map((previous[table]||[]).map(r=>[r.id,r])); for(const r of rows||[]) map.set(r.id,r); return [...map.values()]; };
  const orderPage=orderPageResult.rows, openOrders=openOrdersResult.rows, chatPage=chatPageResult.rows, notificationPage=notificationPageResult.rows;
  state.orders=(orderPageResult.ok&&openOrdersResult.ok)
    ? await reconcileLoadedRows('orders',previous.orders,[...orderPage,...openOrders]).catch(()=>sortNewest(keepMerged('orders',[...orderPage,...openOrders])))
    : sortNewest(keepMerged('orders',[...orderPage,...openOrders]));
  state.chat_messages=chatPageResult.ok
    ? await reconcileLoadedRows('chat_messages',previous.chat_messages,chatPage).catch(()=>sortNewest(keepMerged('chat_messages',chatPage)))
    : sortNewest(keepMerged('chat_messages',chatPage));
  for(const o of cancelledOrdersResult.rows||[]) cancelledOrderIds.add(o.id);
  state.orders=visibleOrders(state.orders);
  state.notifications=visibleNotifications(notificationPageResult.ok
    ? await reconcileLoadedRows('notifications',previous.notifications,notificationPage).catch(()=>sortNewest(keepMerged('notifications',notificationPage)))
    : sortNewest(keepMerged('notifications',notificationPage)));
  if(pagination.orders.ids) pagination.orders.ids=pagination.orders.ids.filter(id=>state.orders.some(o=>o.id===id));
  if(pagination.customerHistory.ids) pagination.customerHistory.ids=pagination.customerHistory.ids.filter(id=>state.orders.some(o=>o.id===id));
  for(const [table,rows,error] of specResults){
    if(rows===null){ if(!OPTIONAL_TABLES.has(table)) failed.push(table); state[table]=previous[table]||[]; }
    else if(table==='stock_movements') state[table]=sortNewest(keepMerged(table,rows),'movement_date');
    else if(['deliveries','invoices','payments','fidelity_transactions'].includes(table)) state[table]=sortNewest(keepMerged(table,rows));
    else state[table]=rows;
    if(rows&&specs[table]?.limit&&rows.length>=specs[table].limit&&['customers','lots','ingredient_lots','customer_product_prices','fidelity_accounts'].includes(table)) dataTruncatedTables.push(table);
  }
  pruneCancelledOrdersFromState();
  if(!warehouseMovementsUnlocked) state.stock_movements=[];
  pagination.orders={...pagination.orders,cursor:rowCursor(orderPage[orderPage.length-1]),hasMore:orderPage.length===PAGE_SIZE,ids:pagination.orders.key==='recent'?null:pagination.orders.ids};
  pagination.notifications={...pagination.notifications,cursor:rowCursor(notificationPage[notificationPage.length-1]),hasMore:notificationPage.length===NOTIFICATION_PAGE_SIZE};
  pagination.fidelity={...pagination.fidelity,cursor:rowCursor((state.fidelity_transactions||[]).filter(t=>!pagination.fidelity.customerId||t.customer_id===pagination.fidelity.customerId).at(-1)),hasMore:(specResults.find(([t])=>t==='fidelity_transactions')?.[1]?.length||0)===PAGE_SIZE};
  pagination.haccpDays={...pagination.haccpDays,cursor:state.haccp_days.length?{day:[...state.haccp_days].sort((a,b)=>a.day.localeCompare(b.day))[0].day,id:[...state.haccp_days].sort((a,b)=>a.day.localeCompare(b.day))[0].id}:null,hasMore:(specResults.find(([t])=>t==='haccp_days')?.[1]?.length||0)===62};
  for(const table of ['deliveries','invoices','payments','stock_movements']){
    const key=table==='stock_movements'?'stockMovements':table;
    const rows=specResults.find(([t])=>t===table)?.[1]||[];
    pagination[key]={...pagination[key],cursor:rowCursor(rows[rows.length-1],table==='stock_movements'?'movement_date':'created_at'),hasMore:rows.length===100};
  }
  // Relazioni solo per ordini/giornate caricati: niente storico completo.
  try{
    await loadOrderRelations(state.orders.map(o=>o.id));
    const dayIds=state.haccp_days.map(d=>d.id);
    state.haccp_checks=dayIds.length?await fetchInChunks('haccp_checks','day_id',dayIds):[];
  }catch(error){ console.warn('relazioni paginate',error.message); failed.push('relazioni'); }
  state.products=sortedProducts();
  dataLoadError=failed.length?'Alcuni dati potrebbero non essere aggiornati. Controlla la connessione e premi Riprova aggiornamento.':'';
  await loadPaginationAggregates().catch(e=>console.warn('aggregati paginazione',e.message));
  processAdminAlarmNotifications();
  if(isAdmin()) void loadDatabaseStorageStatus(false);
}
function loadMoreButton(kind,label='Carica altri'){
  const p=pagination[kind]; if(!HAS_SUPABASE||!p?.hasMore) return '';
  return `<div class="load-more-row"><button type="button" class="glass-btn" ${p.loading?'disabled':''} onclick="loadMorePage('${kind}')">${p.loading?'Caricamento…':label}</button><span class="muted">Caricamento a pagine, senza troncare lo storico.</span></div>`;
}
async function loadMorePage(kind){
  if(kind==='orders') return loadMoreOrders();
  if(kind==='customerHistory') return loadMoreCustomerHistory();
  if(kind==='notifications') return loadMoreNotifications(true);
  if(kind==='fidelity') return loadMoreFidelity();
  if(kind==='haccpDays') return loadMoreHaccpDays();
  const table={deliveries:'deliveries',invoices:'invoices',payments:'payments',stockMovements:'stock_movements'}[kind];
  const p=pagination[kind]; if(!table||!p?.hasMore||p.loading) return;
  p.loading=true; render();
  const dateColumn=table==='stock_movements'?'movement_date':'created_at';
  try{ const rows=await fetchRows(table,{limit:100,order:[dateColumn,false],cursor:p.cursor}); mergeRows(table,rows); p.cursor=rowCursor(rows[rows.length-1],dateColumn)||p.cursor; p.hasMore=rows.length===100; }
  catch(e){ toast(friendlyError(e)); } finally{ p.loading=false; render(); }
}
function orderSearchCustomerIds(q){
  const needle=q.trim().toLowerCase(); if(!needle) return [];
  return state.customers.filter(c=>JSON.stringify(c).toLowerCase().includes(needle)).map(c=>c.id).slice(0,100);
}
function applyOrderQueryFilters(query,{search='',status='tutti',customerId=null,period='tutti'}={}){
  status=normalizeOrderStatusFilter(status);
  let q=query.neq('status','annullato');
  if(customerId) q=q.eq('customer_id',customerId);
  if(status==='aperti') q=q.in('status',['nuovo','confermato','in_produzione','pronto']);
  else if(status&&status!=='tutti') q=q.eq('status',status);
  if(period==='30') q=q.gte('created_at',addDaysISO(todayISO(),-30)+'T00:00:00');
  if(period==='90') q=q.gte('created_at',addDaysISO(todayISO(),-90)+'T00:00:00');
  if(period==='anno') q=q.gte('created_at',todayISO().slice(0,4)+'-01-01T00:00:00');
  if(period==='anno-scorso'){ const y=Number(todayISO().slice(0,4))-1; q=q.gte('created_at',y+'-01-01T00:00:00').lt('created_at',(y+1)+'-01-01T00:00:00'); }
  const term=String(search||'').trim();
  if(term){
    const safe=term.replace(/[%_,()"]/g,' ').trim();
    const clauses=[];
    const ids=orderSearchCustomerIds(term);
    if(ids.length) clauses.push(`customer_id.in.(${ids.join(',')})`);
    if(/^\d{4}-\d{2}-\d{2}$/.test(term)) clauses.push(`requested_date.eq.${term}`);
    if(safe){ clauses.push(`status.ilike.%${safe}%`,`notes.ilike.%${safe}%`,`address.ilike.%${safe}%`,`fulfillment.ilike.%${safe}%`); }
    if(clauses.length) q=q.or(clauses.join(','));
  }
  return q;
}
async function fetchOrderPage(pageState,options){
  const fetchedRows=await fetchRows('orders',{limit:PAGE_SIZE,cursor:pageState.cursor,apply:q=>applyOrderQueryFilters(q,options)}); const rows=visibleOrders(fetchedRows);
  mergeRows('orders',rows); await loadOrderRelations(rows.map(o=>o.id));
  pageState.cursor=rowCursor(rows[rows.length-1])||pageState.cursor;
  pageState.hasMore=fetchedRows.length===PAGE_SIZE;
  pageState.ids=[...(pageState.ids||[]),...rows.map(o=>o.id).filter(id=>!(pageState.ids||[]).includes(id))];
  return rows;
}
async function refreshOrdersPage(reset=true){
  if(!HAS_SUPABASE) return;
  const p=pagination.orders; if(p.loading) return;
  filters.orderStatus=normalizeOrderStatusFilter(filters.orderStatus); const key=JSON.stringify([filters.orders,filters.orderStatus,filters.orderPayment,isAdmin()?null:profile.customer_id]);
  if(reset){ p.cursor=null; p.ids=[]; p.key=key; p.hasMore=true; }
  p.loading=true;
  try{ await fetchOrderPage(p,{search:filters.orders,status:filters.orderStatus,customerId:isAdmin()?null:profile.customer_id}); }
  catch(e){ toast(friendlyError(e)); } finally{ p.loading=false; if(section==='orders'&&!isInteracting()) render(); else if(section==='orders') updateBadges(); }
}
function scheduleOrdersSearch(){ clearTimeout(ordersSearchTimer); ordersSearchTimer=setTimeout(()=>refreshOrdersPage(true),350); }
async function loadMoreOrders(){
  const p=pagination.orders; if(!p.hasMore||p.loading) return;
  filters.orderStatus=normalizeOrderStatusFilter(filters.orderStatus); if(p.key==='recent'&&!filters.orders&&filters.orderStatus==='tutti'&&filters.orderPayment==='tutti'){ p.ids=visibleOrders().map(o=>o.id); p.key='recent-more'; }
  p.loading=true; render();
  try{ await fetchOrderPage(p,{search:filters.orders,status:filters.orderStatus,customerId:isAdmin()?null:profile.customer_id}); }
  catch(e){ toast(friendlyError(e)); } finally{ p.loading=false; render(); }
}
async function refreshCustomerHistoryPage(reset=true){
  if(!HAS_SUPABASE||!selectedCustomerId) return;
  const p=pagination.customerHistory;
  filters.customerHistoryStatus=normalizeOrderStatusFilter(filters.customerHistoryStatus); const key=JSON.stringify([selectedCustomerId,filters.customerHistory,filters.customerHistoryStatus,filters.customerHistoryPeriod,filters.customerHistoryPayment]);
  if(reset){ p.cursor=null; p.ids=[]; p.customerId=selectedCustomerId; p.key=key; p.hasMore=true; }
  if(p.loading) return; p.loading=true;
  try{ await fetchOrderPage(p,{search:filters.customerHistory,status:filters.customerHistoryStatus,customerId:selectedCustomerId,period:filters.customerHistoryPeriod}); }
  catch(e){ toast(friendlyError(e)); } finally{ p.loading=false; if(section==='customers') render(); }
}
function scheduleCustomerHistorySearch(){ clearTimeout(customerHistorySearchTimer); customerHistorySearchTimer=setTimeout(()=>refreshCustomerHistoryPage(true),350); }
async function loadMoreCustomerHistory(){
  const p=pagination.customerHistory; if(!p.hasMore||p.loading) return;
  p.loading=true; render();
  try{ await fetchOrderPage(p,{search:filters.customerHistory,status:filters.customerHistoryStatus,customerId:selectedCustomerId,period:filters.customerHistoryPeriod}); }
  catch(e){ toast(friendlyError(e)); } finally{ p.loading=false; render(); }
}
async function loadMoreNotifications(reopen=false){
  const p=pagination.notifications; if(!HAS_SUPABASE||!p.hasMore||p.loading) return;
  p.loading=true; if(reopen) showNotifications();
  try{
    const rows=await fetchRows('notifications',{limit:NOTIFICATION_PAGE_SIZE,cursor:p.cursor,apply:q=>isAdmin()?q.eq('recipient_role','admin'):q.eq('recipient_role','cliente').eq('recipient_customer_id',profile.customer_id)});
    mergeRows('notifications',visibleNotifications(rows)); p.cursor=rowCursor(rows[rows.length-1])||p.cursor; p.hasMore=rows.length===NOTIFICATION_PAGE_SIZE;
  }catch(e){ toast(friendlyError(e)); } finally{ p.loading=false; if(reopen) showNotifications(); }
}
async function ensureChatConversation(customerId){
  if(!HAS_SUPABASE||!customerId) return;
  let p=pagination.chat[customerId];
  if(p?.loaded||p?.loading) return;
  p=pagination.chat[customerId]={cursor:null,hasMore:false,loading:true,loaded:false};
  try{
    const rows=await fetchRows('chat_messages',{limit:CHAT_PAGE_SIZE,apply:q=>q.eq('customer_id',customerId)});
    mergeRows('chat_messages',rows); p.cursor=rowCursor(rows[rows.length-1]); p.hasMore=rows.length===CHAT_PAGE_SIZE; p.loaded=true;
  }catch(e){ toast(friendlyError(e)); } finally{ p.loading=false; if(section==='chat'&&selectedCustomerChat===customerId&&!isInteracting()) render(); }
}
async function loadOlderChat(){
  const customerId=selectedCustomerChat; const p=pagination.chat[customerId];
  if(!HAS_SUPABASE||!p?.hasMore||p.loading) return;
  const box=$('#messages'); const oldHeight=box?.scrollHeight||0;
  p.loading=true; render();
  try{
    const rows=await fetchRows('chat_messages',{limit:CHAT_PAGE_SIZE,cursor:p.cursor,apply:q=>q.eq('customer_id',customerId)});
    mergeRows('chat_messages',rows); p.cursor=rowCursor(rows[rows.length-1])||p.cursor; p.hasMore=rows.length===CHAT_PAGE_SIZE;
  }catch(e){ toast(friendlyError(e)); } finally{
    p.loading=false; render();
    requestAnimationFrame(()=>{ const next=$('#messages'); if(next) next.scrollTop=next.scrollHeight-oldHeight; });
  }
}
async function loadMoreFidelity(customerId=null){
  const p=pagination.fidelity; if(!HAS_SUPABASE||!p.hasMore||p.loading) return;
  p.loading=true; render();
  try{
    const rows=await fetchRows('fidelity_transactions',{limit:PAGE_SIZE,cursor:p.cursor,apply:q=>customerId?q.eq('customer_id',customerId):q});
    mergeRows('fidelity_transactions',rows); p.cursor=rowCursor(rows[rows.length-1])||p.cursor; p.hasMore=rows.length===PAGE_SIZE; p.customerId=customerId;
  }catch(e){ toast(friendlyError(e)); } finally{ p.loading=false; render(); }
}
async function loadMoreHaccpDays(){
  const p=pagination.haccpDays; if(!HAS_SUPABASE||!p.hasMore||p.loading) return;
  p.loading=true; render();
  try{
    let query=sb.from('haccp_days').select('*');
    if(p.cursor?.day) query=query.or(`day.lt.${p.cursor.day},and(day.eq.${p.cursor.day},id.lt.${p.cursor.id})`);
    const {data,error}=await query.order('day',{ascending:false}).order('id',{ascending:false}).limit(62);
    if(error) throw error;
    mergeRows('haccp_days',data||[]);
    if(data?.length){ const last=data[data.length-1]; p.cursor={day:last.day,id:last.id}; }
    p.hasMore=(data||[]).length===62;
    if(data?.length) mergeRows('haccp_checks',await fetchInChunks('haccp_checks','day_id',data.map(d=>d.id)));
  }catch(e){ toast(friendlyError(e)); } finally{ p.loading=false; render(); }
}
async function ensureHaccpDateData(date){
  if(!HAS_SUPABASE||!date||state.haccp_days.some(d=>d.day===date)) return;
  try{
    const {data,error}=await sb.from('haccp_days').select('*').eq('day',date).maybeSingle();
    if(error) throw error;
    if(data){ mergeRows('haccp_days',[data]); mergeRows('haccp_checks',await fetchInChunks('haccp_checks','day_id',[data.id])); if(section==='haccp') render(); }
  }catch(e){ toast(friendlyError(e)); }
}
async function fetchAllRowsPaginated(table,{order=null,apply=null}={}){
  if(!HAS_SUPABASE) return state[table]||[];
  const out=[]; let from=0; const size=1000;
  const stableOrder=order||[table==='fidelity_accounts'?'customer_id':'id',true];
  while(true){
    let query=sb.from(table).select('*');
    if(apply) query=apply(query);
    query=query.order(stableOrder[0],{ascending:stableOrder[1],nullsFirst:false});
    const {data,error}=await query.range(from,from+size-1);
    if(error) throw error;
    out.push(...(data||[]));
    if(!data||data.length<size) break;
    from+=size;
  }
  return out;
}
async function dbInsert(table,row){
  row = {...row};
  if(!HAS_SUPABASE){
    row.id = row.id || uid(); row.created_at = row.created_at || new Date().toISOString();
    state[table].push(row); if(table==='notifications'&&isAdmin()) rememberAlarmKey(alarmKeyForNotification(row)); saveDemo(); return row;
  }
  const {data,error} = await sb.from(table).insert(row).select().single();
  if(error) throw error;
  state[table].push(data); if(table==='notifications'&&isAdmin()) rememberAlarmKey(alarmKeyForNotification(data)); return data;
}
async function dbUpdate(table,id,patch){
  if(!HAS_SUPABASE){
    const row=state[table].find(x=>x.id===id); if(row) Object.assign(row,patch); saveDemo(); return row;
  }
  const {data,error}=await sb.from(table).update(patch).eq('id',id).select().single();
  if(error) throw error;
  const i=state[table].findIndex(x=>x.id===id); if(i>=0) state[table][i]=data; return data;
}
async function rpcOrFallback(name,args,fallback){ const {data,error}=await sb.rpc(name,args); if(!error) return data; if(/function|schema cache|PGRST202/i.test(error.message||'')) return fallback(); throw error; }
async function dbDelete(table,id){
  if(!HAS_SUPABASE){ state[table]=state[table].filter(x=>x.id!==id); saveDemo(); return; }
  const {error}=await sb.from(table).delete().eq('id',id); if(error) throw error;
  state[table]=state[table].filter(x=>x.id!==id);
}
async function refresh(silent=false){
  if(HAS_SUPABASE && user){
    const {data,error} = await sb.from('profiles').select('*').eq('id',user.id).single();
    if(error) throw error; profile=data;
  }
  await loadData();
  if(!silent) render();
  void syncPushSubscription();
}

/* ---------- Auth ---------- */
function dataFingerprint(){
  // Hash leggero di tutte le righe: rileva anche modifiche "in mezzo" alla tabella,
  // non solo prima/ultima riga. I dati sono già in memoria, nessun traffico extra.
  let hash=2166136261;
  const mix=text=>{ for(let i=0;i<text.length;i++){ hash^=text.charCodeAt(i); hash=Math.imul(hash,16777619); } };
  for(const t of TABLES){ mix(t); mix(JSON.stringify(state[t]||[])); } mix(JSON.stringify(dashboardAggregates||{})); mix(JSON.stringify(customerAggregates||{})); mix(JSON.stringify(chatSummaries||{}));
  return (hash>>>0).toString(16)+'|chat:'+unreadChat()+'|notif:'+unreadNotifications();
}
async function init(){
  installAdminAlarmUnlock();
  window.addEventListener('beforeinstallprompt',e=>{e.preventDefault();deferredInstallPrompt=e;});
  window.addEventListener('offline',()=>toast('Sei offline: i dati mostrati potrebbero non essere aggiornati e le modifiche richiedono connessione.'));
  window.addEventListener('online',async()=>{toast('Connessione ripristinata.'); if(user&&profile?.approved){await loadData(); if(!isInteracting()) render();}});
  const refreshOnReturn=async()=>{ if(user&&profile?.approved&&!document.hidden&&navigator.onLine!==false&&Date.now()-dashboardUpdatedAt>15000){ const before=dataFingerprint(); await loadData(); if(dataFingerprint()!==before&&!isInteracting()) render(); } };
  window.addEventListener('focus',refreshOnReturn); document.addEventListener('visibilitychange',refreshOnReturn);
  if('serviceWorker' in navigator){
    navigator.serviceWorker.addEventListener('message',e=>{
      if(e.data?.type==='menja-notification' && profile?.approved){ stopAdminAlarm(true); const target=/^[a-z-]+$/.test(e.data.section||'')?e.data.section:'dashboard'; go(target); }
      if(e.data?.type==='menja-push-alarm' && isAdmin()){
        const key=e.data.notificationId?'notification:'+e.data.notificationId:(e.data.tag?'push:'+e.data.tag:'');
        triggerAdminAlarm({key,title:e.data.title||'Nuova notifica',body:e.data.body||'',section:e.data.section||'dashboard'});
      }
      if(e.data?.type==='menja-push-subscription-changed') void syncPushSubscription(true);
    });
    navigator.serviceWorker.register('sw.js').then(reg=>{
      updatePushButtons();
      // Controlla aggiornamenti al ritorno nell'app: niente più versioni vecchie in cache.
      const checkUpdate=()=>{ if(!document.hidden) reg.update().catch(()=>{}); };
      document.addEventListener('visibilitychange',checkUpdate); window.addEventListener('focus',checkUpdate);
    }).catch(()=>{});
    let swReloading=false; const hadSwController=Boolean(navigator.serviceWorker.controller);
    navigator.serviceWorker.addEventListener('controllerchange',()=>{
      if(swReloading||!hadSwController) return; // prima installazione: nessun ricaricamento
      if(isInteracting()){ toast('Aggiornamento pronto: chiudi la finestra aperta o ricarica la pagina per usarlo.'); return; }
      swReloading=true; location.reload();
    });
  }
  opsCapturePendingQr();
  const initialHash=(location.hash||'').replace('#',''); if(/(^|&)type=recovery(&|$)/.test(initialHash)) passwordRecoveryMode=true; else if(initialHash) section=initialHash;
  window.addEventListener('hashchange',()=>{const h=(location.hash||'').replace('#',''); if(h&&h!==section){section=h; if(profile?.approved){render(); window.scrollTo(0,0);}}});
  if(CONFIGURED && !HAS_SUPABASE){
    app.innerHTML=`<main class="auth-wrap"><section class="auth-card"><img class="logo" src="assets/logo-originale.jpg" alt="Logo Menja i Mut"><h1>Connessione non disponibile</h1><p class="muted">Non riesco a caricare il servizio dati. Controlla la connessione internet: nessun dato è stato inserito o modificato.</p><button class="primary" style="width:100%" onclick="location.reload()">Riprova</button></section></main>`;
    return;
  }
  try{
    if(HAS_SUPABASE){
      const {data:{session}} = await sb.auth.getSession();
      user=session?.user||null;
      if(user) await refresh(false); else renderAuth();
      sb.auth.onAuthStateChange(async (event,session)=>{ if(event==='PASSWORD_RECOVERY'){ passwordRecoveryMode=true; user=session?.user||null; renderPasswordRecovery(); return; } if(event==='TOKEN_REFRESHED'||event==='INITIAL_SESSION') return; user=session?.user||null; if(user){ if(!isInteracting()) await refresh(false); } else {profile=null;renderAuth();} });
    } else {
      loadDemo();
      if(profile) render(); else renderAuth();
    }
  }catch(error){
    console.error(error);
    app.innerHTML=`<main class="auth-wrap"><section class="auth-card"><img class="logo" src="assets/logo-originale.jpg" alt="Logo Menja i Mut"><h1>Qualcosa non ha funzionato</h1><p class="muted">${esc(friendlyError(error))}</p><button class="primary" style="width:100%" onclick="location.reload()">Riprova</button></section></main>`;
    return;
  }
  clearInterval(pollTimer);
  let lastFullPollAt=0; pollTimer=setInterval(async()=>{ if(user && profile && !profile.approved && !document.hidden && navigator.onLine!==false){ try{await refresh(false);}catch(_){} return; } if(user && profile?.approved && !document.hidden && navigator.onLine!==false && Date.now()-lastFullPollAt>=30000) { lastFullPollAt=Date.now(); const before=unreadChat(); const beforeFp=dataFingerprint(); const beforeOrderIds=new Set(visibleOrders().map(o=>o.id)); await loadData(); const changed=dataFingerprint()!==beforeFp; const removedOrder=[...beforeOrderIds].some(id=>!visibleOrders().some(o=>o.id===id)); if(unreadChat()>before&&!isAdmin()) notifyBrowser('Menja i Mut','Hai un nuovo messaggio'); if(changed && (!isInteracting()||(removedOrder&&['dashboard','orders','customers','deliveries'].includes(section)))) render(); else if(changed) updateBadges(); } },20000);
}

function isValidCustomerPhone(value){
  const raw=String(value||'').trim(); const digits=raw.replace(/\D/g,'');
  if(!/^\+?[0-9][0-9 .()/-]*$/.test(raw)) return false;
  if(raw.startsWith('+')) return digits.length>=8&&digits.length<=15&&!digits.startsWith('0');
  if(digits.startsWith('0039')) return digits.slice(4).length>=9&&digits.slice(4).length<=11;
  return /^[03]/.test(digits)&&digits.length>=9&&digits.length<=11;
}
function isValidCustomerEmail(value){return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(String(value||'').trim());}
function isValidBirthDate(value){if(!/^\d{4}-\d{2}-\d{2}$/.test(value||''))return false;const d=new Date(value+'T12:00:00'),now=new Date();if(Number.isNaN(d))return false;let age=now.getFullYear()-d.getFullYear();const m=now.getMonth()-d.getMonth();if(m<0||(m===0&&now.getDate()<d.getDate()))age--;return age>=14&&age<=110;}
function birthDateLimits(){const n=new Date(),f=d=>d.toISOString().slice(0,10);return{min:f(new Date(n.getFullYear()-110,n.getMonth(),n.getDate())),max:f(new Date(n.getFullYear()-14,n.getMonth(),n.getDate()))};}

/* ---------- Completamento obbligatorio dati clienti già registrati ---------- */
function customerDataType(profileRow,customer){ return customer?.type||profileRow?.customer_type||'privato'; }
function customerDataValues(profileRow,customer){
  return {
    email:String(customer?.email||profileRow?.contact_email||profileRow?.email||'').trim().toLowerCase(),
    phone:String(customer?.phone||profileRow?.phone||'').trim(),
    birth_date:customer?.birth_date||profileRow?.birth_date||''
  };
}
function missingCustomerData(profileRow,customer){
  if(!profileRow&&!customer) return [];
  if(profileRow?.role==='admin') return [];
  const type=customerDataType(profileRow,customer);
  const missing=[];
  const emailOk=customer?isValidCustomerEmail(customer.email):isValidCustomerEmail(profileRow?.contact_email||profileRow?.email);
  if(!emailOk) missing.push({key:'email',label:'email'});
  const phoneOk=customer&&profileRow
    ? isValidCustomerPhone(customer.phone)&&isValidCustomerPhone(profileRow.phone)
    : isValidCustomerPhone(customer?.phone||profileRow?.phone);
  if(!phoneOk) missing.push({key:'phone',label:'telefono'});
  if(type==='privato'){
    const birthOk=customer&&profileRow
      ? isValidBirthDate(customer.birth_date)&&isValidBirthDate(profileRow.birth_date)
      : isValidBirthDate(customer?.birth_date||profileRow?.birth_date);
    if(!birthOk) missing.push({key:'birth_date',label:'data di nascita'});
  }
  if(profileRow?.approved&&profileRow.role==='cliente'&&!customer) missing.push({key:'customer_link',label:'collegamento scheda cliente'});
  return missing;
}
function missingCustomerDataLabels(profileRow,customer){ return missingCustomerData(profileRow,customer).map(x=>x.label); }
function linkedProfileForCustomer(customerId){
  return state.profiles.find(p=>p.role==='cliente'&&p.customer_id===customerId)||null;
}
function customerEmailDiffersFromAccount(profileRow,customer){
  const account=String(profileRow?.email||'').trim().toLowerCase();
  const contact=String(customer?.email||profileRow?.contact_email||'').trim().toLowerCase();
  return Boolean(account&&contact&&account!==contact);
}
function missingDataBadge(profileRow,customer,{solicit=false}={}){
  const missing=missingCustomerDataLabels(profileRow,customer);
  const differs=customerEmailDiffersFromAccount(profileRow,customer);
  if(!missing.length&&!differs) return '';
  const parts=[];
  if(missing.length) parts.push(`<span class="pill missing-data-badge" title="Dati obbligatori mancanti: ${esc(missing.join(', '))}">⚠ Dati mancanti: ${esc(missing.join(', '))}</span>`);
  if(differs) parts.push(`<span class="pill amber" title="Email di contatto diversa dall'email di accesso: il login resta ${esc(profileRow.email)}">Email contatto diversa</span>`);
  if(solicit&&customer&&missing.length) parts.push(`<button type="button" class="small missing-data-solicit" onclick="solicitMissingData('${customer.id}')">Sollecita in chat</button>`);
  return `<span class="missing-data-wrap">${parts.join('')}</span>`;
}
function needsCustomerDataCompletion(){
  if(!profile||profile.role==='admin') return false;
  return missingCustomerData(profile,myCustomer()).length>0;
}
function renderCompleteCustomerData(){
  sidebarWasOpen=false;
  const customer=myCustomer();
  const type=customerDataType(profile,customer);
  const values={...customerDataValues(profile,customer),...(completeDataDraft||{})};
  const missing=missingCustomerDataLabels(profile,customer);
  const accountEmail=String(profile.email||user?.email||'').trim().toLowerCase();
  const differs=values.email&&accountEmail&&values.email!==accountEmail;
  app.innerHTML=`<main class="auth-wrap complete-data-wrap"><section class="auth-card complete-data-card">
    <div class="auth-hero"><img class="logo" src="assets/logo-originale.jpg" alt="Logo Menja i Mut"><span class="eyebrow">Un ultimo passaggio</span><h1>Completa i tuoi dati</h1>
    <p>Per usare la tua area e ordinare servono alcuni dati obbligatori${missing.length?`: <strong>${esc(missing.join(', '))}</strong>`:''}.</p></div>
    ${completeDataError?`<div class="notice error" role="alert">${esc(completeDataError)}</div>`:''}
    <div class="notice"><strong>${type==='privato'?'Cliente privato':'Cliente azienda'}.</strong> Email e telefono sono obbligatori per tutti${type==='privato'?' e per i privati serve anche la data di nascita, per Fidelity, Menja Club e buono compleanno':'; per le aziende la data di nascita non serve'}. I dati già presenti sono precompilati: controllali e salva.${type==='privato'?' <strong>Regola Menja Club:</strong> aderendo al Club, con iscrizione attiva, hai diritto anche al nostro menu di ispirazione ai condimenti riservato: ricette da copiare a casa, non acquistabili né ordinabili.':''}</div>
    <form id="completeDataForm" class="form" novalidate>
      <label>Email obbligatoria<input name="email" type="email" required autocomplete="email" inputmode="email" maxlength="180" placeholder="nome@email.it" value="${esc(values.email||'')}"><small class="muted">Email di accesso attuale: ${esc(accountEmail||'—')}. Se inserisci un'email diversa la useremo come email di contatto: <strong>il login non cambia</strong> e Menja i Mut verrà avvisata.</small></label>
      <div class="notice warning" id="completeEmailDiffers" ${differs?'':'hidden'}><strong>Email diversa da quella di accesso.</strong> Continuerai ad accedere con ${esc(accountEmail)}; la nuova email sarà salvata come contatto.</div>
      <label>Telefono obbligatorio<input name="phone" type="tel" required autocomplete="tel" inputmode="tel" maxlength="30" placeholder="Es. 333 1234567 oppure +39 333 1234567" value="${esc(values.phone||'')}"></label>
      ${type==='privato'?`<label>Data di nascita obbligatoria<span class="date-picker-row"><input name="birth_date" type="date" lang="it-IT" required autocomplete="bday" min="${birthDateLimits().min}" max="${birthDateLimits().max}" value="${esc(values.birth_date||'')}"><button type="button" class="calendar-btn" id="completeBirthCalendarBtn">📅 Calendario</button></span><small class="muted">La vedono solo Menja i Mut e tu.</small></label>`:''}
      <button class="primary" type="submit">Salva e continua</button>
    </form>
    <div class="row between" style="margin-top:14px"><button class="ghost" type="button" onclick="enableNotifications()"><span data-push-label>Attiva notifiche push</span></button>${logoutButton('logout-btn')}</div>
  </section></main>`;
  updatePushButtons();
  const form=$('#completeDataForm');
  const remember=()=>{ completeDataDraft={email:form.email.value.trim().toLowerCase(),phone:form.phone.value.trim(),birth_date:type==='privato'?form.birth_date.value:''};
    const warn=$('#completeEmailDiffers'); if(warn) warn.hidden=!(completeDataDraft.email&&accountEmail&&completeDataDraft.email!==accountEmail); };
  form.addEventListener('input',remember);
  const birthBtn=$('#completeBirthCalendarBtn');
  if(birthBtn) birthBtn.onclick=()=>{form.birth_date.focus();try{form.birth_date.showPicker?.()}catch(_){}};
  form.onsubmit=async e=>{
    e.preventDefault(); remember();
    const draft={...completeDataDraft};
    const fail=msg=>{completeDataError=msg;renderCompleteCustomerData();};
    if(!isValidCustomerEmail(draft.email)) return fail('Inserisci un indirizzo email valido: è obbligatorio.');
    if(!isValidCustomerPhone(draft.phone)) return fail('Inserisci un numero di telefono valido: è obbligatorio. Esempio: 333 1234567 oppure +39 333 1234567.');
    if(type==='privato'&&!isValidBirthDate(draft.birth_date)) return fail('Inserisci la data di nascita dal calendario: è obbligatoria per i privati.');
    if(draft.email!==accountEmail&&!confirm('Hai inserito un’email diversa da quella di accesso.\n\nAccesso: '+accountEmail+'\nEmail di contatto: '+draft.email+'\n\nIl login resterà con l’email attuale. Confermi?')) return;
    const btn=form.querySelector('button[type=submit]'); btn.disabled=true; btn.textContent='Salvataggio…';
    try{
      let result=null;
      if(HAS_SUPABASE){
        const {data,error}=await sb.rpc('complete_my_customer_data',{p_email:draft.email,p_phone:draft.phone,p_birth_date:type==='privato'?draft.birth_date:null});
        if(error){
          if(/function|schema cache|PGRST202/i.test(error.message||'')) throw new Error('Completamento dati non ancora attivo sul database: Menja i Mut deve eseguire la migrazione 20261230_completamento_dati_clienti.sql.');
          throw error;
        }
        result=data;
        await refresh(false);
      }else{
        result=demoCompleteCustomerData(draft,type);
        saveDemo();
      }
      completeDataDraft=null; completeDataError='';
      toast(result?.email_differs?'Dati salvati. Email di contatto diversa dal login: Menja i Mut è stata avvisata.':'Dati completati: ora puoi usare la tua area.');
      render();
    }catch(err){ fail(friendlyError(err)); }
  };
}
function demoCompleteCustomerData(draft,type){
  const accountEmail=String(profile.email||'').trim().toLowerCase();
  let customer=myCustomer();
  if(profile.approved&&!customer){
    customer=state.customers.find(c=>c.type===type&&!state.profiles.some(p=>p.id!==profile.id&&p.approved&&p.customer_id===c.id)&&
      (String(c.email||'').toLowerCase()===draft.email||normalizeCustomerPhone(c.phone)===normalizeCustomerPhone(draft.phone)))||null;
    if(!customer){
      customer={id:uid(),name:profile.full_name||draft.email,type,email:draft.email,phone:draft.phone,delivery_address:profile.delivery_address||'',address:profile.delivery_address||'',vat_number:profile.vat_number||'',birth_date:type==='privato'?draft.birth_date:null,active:true,created_at:new Date().toISOString()};
      state.customers.push(customer);
    }
    profile.customer_id=customer.id;
  }
  profile.phone=draft.phone;
  profile.contact_email=draft.email;
  profile.birth_date=type==='privato'?draft.birth_date:null;
  if(customer){
    customer.email=draft.email; customer.phone=draft.phone;
    customer.birth_date=type==='privato'?draft.birth_date:null;
  }
  return {email_differs:draft.email!==accountEmail,customer_id:customer?.id||null};
}
async function solicitMissingData(customerId){
  if(!isAdmin()) return;
  const customer=state.customers.find(c=>c.id===customerId); if(!customer) return;
  const profileRow=linkedProfileForCustomer(customerId);
  const missing=missingCustomerDataLabels(profileRow,customer);
  if(!missing.length) return toast('Dati già completi per '+customer.name+'.');
  const body='Ciao '+customer.name+', per completare la tua area Menja i Mut mancano questi dati obbligatori: '+missing.join(', ')+'. Al prossimo accesso l’app ti chiederà di inserirli prima di ordinare. Grazie!';
  const recent=state.chat_messages.some(m=>m.customer_id===customerId&&m.sender_role==='admin'&&m.body===body&&Date.now()-new Date(m.created_at).getTime()<864e5);
  if(recent&&!confirm('Hai già sollecitato '+customer.name+' nelle ultime 24 ore. Vuoi inviare di nuovo il messaggio in chat?')) return;
  if(!recent&&!confirm('Inviare in chat a '+customer.name+' il sollecito per: '+missing.join(', ')+'?')) return;
  try{
    alarmOwnActionUntil=Date.now()+15000;
    const message=await dbInsert('chat_messages',{customer_id:customerId,sender_profile_id:profile.id,sender_role:'admin',body});
    const notification={recipient_role:'cliente',recipient_customer_id:customerId,title:'Completa i tuoi dati',body:'Mancano: '+missing.join(', ')+'. Apri l’app e completali per ordinare.',link_section:'dashboard'};
    if(!HAS_SUPABASE) await dbInsert('notifications',notification);
    else{
      try{ await dbInsert('notifications',{...notification,source_message_id:message.id}); }
      catch(notificationError){
        if(/source_message_id|column/i.test(notificationError.message||'')) await dbInsert('notifications',notification);
        else if(!/duplicate|unique/i.test(notificationError.message||'')) console.warn('Notifica sollecito dati',notificationError.message);
      }
    }
    if(HAS_SUPABASE) await loadData();
    toast('Sollecito inviato in chat a '+customer.name+'.');
    render();
  }catch(err){ toast(friendlyError(err)); }
}


function renderPasswordRecovery(error=''){
  sidebarWasOpen=false;
  app.innerHTML=`<main class="auth-wrap"><section class="auth-card"><div class="auth-hero"><img class="logo" src="assets/logo-originale.jpg" alt="Logo Menja i Mut"><span class="eyebrow">Recupero password</span><h1>Imposta una nuova password</h1><p>Scegli una password di almeno 8 caratteri per il tuo account Menja i Mut.</p></div>
  ${error?`<div class="notice error">${esc(error)}</div>`:''}
  <form id="passwordRecoveryForm" class="form">
    <label>Nuova password<input name="password" type="password" required minlength="8" autocomplete="new-password"></label>
    <label>Ripeti nuova password<input name="password_confirm" type="password" required minlength="8" autocomplete="new-password"></label>
    <button class="primary">Salva nuova password</button>
  </form></section></main>`;
  $('#passwordRecoveryForm').onsubmit=async e=>{
    e.preventDefault(); const f=new FormData(e.target);
    const password=String(f.get('password')||''), confirmPassword=String(f.get('password_confirm')||'');
    if(password.length<8) return renderPasswordRecovery('La password deve avere almeno 8 caratteri.');
    if(password!==confirmPassword) return renderPasswordRecovery('Le due password non coincidono.');
    const btn=e.target.querySelector('button.primary'); if(btn){ if(btn.disabled) return; btn.disabled=true; btn.textContent='Salvataggio…'; }
    try{
      const {error}=await sb.auth.updateUser({password});
      if(error) throw error;
      passwordRecoveryMode=false;
      history.replaceState(null,'',location.pathname+location.search);
      toast('Password aggiornata. Ora sei dentro il tuo account.');
      await refresh(false);
    }catch(err){ renderPasswordRecovery(friendlyError(err)); }
  };
}
function renderAuth(mode='login',error=''){ sidebarWasOpen=false;
  app.innerHTML = `<main class="auth-wrap"><section class="auth-card"><div class="auth-hero"><img class="logo" src="assets/logo-originale.jpg" alt="Logo originale Menja i Mut"><span class="eyebrow">Pizza Lab · Alghero</span><h1>Benvenuto in Menja i Mut</h1><p>Ordina le tue basi precotte, segui ogni ordine e parla direttamente con noi.</p><div class="auth-perks"><span>Base Ø 30 cm</span><span>Pronta da condire</span><span>Privati: menu ispirazione condimenti con Menja Club attivo · non acquistabile</span></div></div>
    ${!HAS_SUPABASE?'<div class="notice"><strong>Modalità demo locale:</strong> Supabase non è ancora configurato in config.js. I dati restano solo in questo browser.</div>':''}
    ${error?`<div class="notice error">${esc(error)}</div>`:''}
    <form id="authForm" class="form">
      ${mode==='register'?`<label>Nome / ragione sociale<input name="full_name" required autocomplete="name" maxlength="120" value="${esc(authDraft.full_name||'')}"></label><label>Telefono obbligatorio<input name="phone" type="tel" inputmode="tel" autocomplete="tel" maxlength="30" required placeholder="Es. 333 1234567 oppure +39 333 1234567" title="Inserisci un numero valido, anche con prefisso internazionale" value="${esc(authDraft.phone||'')}"></label><label>Indirizzo di consegna<input name="delivery_address" autocomplete="street-address" maxlength="180" placeholder="Via, numero civico, città" value="${esc(authDraft.delivery_address||'')}"></label><label>P. IVA / Codice fiscale<input name="vat_number" autocomplete="off" maxlength="32" placeholder="Facoltativo, utile per fattura" value="${esc(authDraft.vat_number||'')}"></label>
      <label>Tipo cliente<select name="customer_type" id="customerType"><option value="azienda" ${authDraft.customer_type==='azienda'?'selected':''}>Azienda</option><option value="privato" ${authDraft.customer_type!=='azienda'?'selected':''}>Privato</option></select></label>
      <div id="birthDateField"><label>Data di nascita obbligatoria per privati<span class="date-picker-row"><input name="birth_date" type="date" lang="it-IT" autocomplete="bday" min="${birthDateLimits().min}" max="${birthDateLimits().max}" value="${esc(authDraft.birth_date||'')}"><button type="button" class="calendar-btn" id="birthCalendarBtn">📅 Calendario</button></span><small class="muted">Serve per Fidelity, Menja Club e buono compleanno. La vedono solo Menja i Mut e tu. <strong>Se aderisci al Menja Club e l’iscrizione è attiva, hai diritto anche al nostro menu di ispirazione ai condimenti riservato: ricette da copiare a casa, non acquistabili né ordinabili.</strong></small></label></div>`:''}
      <label>Email obbligatoria<input name="email" type="email" required placeholder="nome@email.it" title="Inserisci un indirizzo email valido" autocomplete="email" inputmode="email" value="${esc(authDraft.email||'')}"></label>
      <label>Password<input name="password" type="password" required minlength="${mode==='register'?8:6}" autocomplete="${mode==='register'?'new-password':'current-password'}"></label>
      <button class="primary">${mode==='register'?'Registrati':'Accedi'}</button>
    </form>
    <div class="row between" style="margin-top:14px">
      ${mode==='login'&&HAS_SUPABASE?'<button class="ghost" id="resetPassword" type="button">Password dimenticata?</button>':''}<button class="ghost" id="switchAuth">${mode==='register'?'Hai già un account? Accedi':'Nuovo cliente? Registrati'}</button>
    </div>
    ${!HAS_SUPABASE?`<div class="row" style="margin-top:12px"><button id="demoAdmin">Demo amministratore</button><button id="demoClient">Demo azienda</button><button id="demoPrivate">Demo privato</button></div>`:''}
  </section></main>`;
  $('#switchAuth').onclick=()=>renderAuth(mode==='register'?'login':'register');
  if(mode==='register'){const typeSel=$('#customerType'),birthWrap=$('#birthDateField'),birthInput=birthWrap?.querySelector('input');const syncBirth=()=>{const priv=typeSel.value==='privato';birthWrap.style.display=priv?'':'none';birthInput.required=priv;if(!priv)birthInput.value='';};typeSel.onchange=syncBirth;syncBirth();$('#birthCalendarBtn').onclick=()=>{birthInput.focus();try{birthInput.showPicker?.()}catch(_){}};} const rp=$('#resetPassword'); if(rp) rp.onclick=async()=>{const email=$('#authForm [name=email]').value.trim(); if(!email) return renderAuth('login','Inserisci prima la tua email.'); const {error}=await sb.auth.resetPasswordForEmail(email,{redirectTo:location.href.split('#')[0]}); if(error) renderAuth('login',friendlyError(error)); else toast('Email di recupero inviata. Controlla anche lo spam.');};
  if(!HAS_SUPABASE){
    $('#demoAdmin').onclick=()=>{profile=state.profiles.find(p=>p.role==='admin');user={id:profile.id,email:profile.email};localStorage.setItem('menja-demo-profile',profile.id);render();};
    $('#demoClient').onclick=()=>{profile=state.profiles.find(p=>p.customer_type==='azienda'&&p.approved);user={id:profile.id,email:profile.email};localStorage.setItem('menja-demo-profile',profile.id);render();};
    $('#demoPrivate').onclick=()=>{profile=state.profiles.find(p=>p.customer_type==='privato'&&p.approved);user={id:profile.id,email:profile.email};localStorage.setItem('menja-demo-profile',profile.id);render();};
  }
  $('#authForm').onsubmit=async e=>{
    e.preventDefault(); const f=new FormData(e.target);
    authDraft={full_name:f.get('full_name')||'',phone:String(f.get('phone')||'').trim(),delivery_address:f.get('delivery_address')||'',vat_number:f.get('vat_number')||'',customer_type:f.get('customer_type')||'privato',birth_date:f.get('customer_type')==='privato'?(f.get('birth_date')||''):'' ,email:String(f.get('email')||'').trim().toLowerCase()}; if(mode==='register'&&!isValidCustomerEmail(authDraft.email)){renderAuth('register','Inserisci un indirizzo email valido: è obbligatorio per registrarti.');return;} if(mode==='register'&&authDraft.customer_type==='privato'&&!isValidBirthDate(authDraft.birth_date)){renderAuth('register','Inserisci la data di nascita dal calendario: è obbligatoria per i privati e serve per Fidelity, Menja Club e buono compleanno.');return;} if(mode==='register'&&!isValidCustomerPhone(authDraft.phone)){renderAuth('register','Inserisci un numero di telefono valido: è obbligatorio per tutti, privati e aziende. Esempio: 333 1234567 oppure +39 333 1234567.');return;}
    const submitBtn=e.target.querySelector('button.primary'); if(submitBtn){if(submitBtn.disabled)return; submitBtn.disabled=true; submitBtn.textContent='Attendi…';}
    try{
      if(HAS_SUPABASE){
        if(mode==='register'){
          const {error}=await sb.auth.signUp({email:authDraft.email,password:f.get('password'),options:{data:{full_name:f.get('full_name'),customer_type:f.get('customer_type'),phone:authDraft.phone,delivery_address:f.get('delivery_address'),vat_number:f.get('vat_number'),birth_date:authDraft.birth_date||null},emailRedirectTo:location.href.split('#')[0]}});
          if(error) throw error;
          toast('Registrazione inviata. Attendi approvazione e conferma email se attiva.');
          renderAuth('login');
        } else {
          const {error}=await sb.auth.signInWithPassword({email:f.get('email'),password:f.get('password')});
          if(error) throw error;
        }
      } else {
        if(mode==='register'){
          const p={id:uid(),email:authDraft.email,full_name:f.get('full_name'),phone:authDraft.phone,delivery_address:f.get('delivery_address'),vat_number:f.get('vat_number'),birth_date:authDraft.birth_date||null,role:'cliente',customer_type:f.get('customer_type'),approved:false,customer_id:null};
          state.profiles.push(p); saveDemo(); toast('Registrazione demo inviata: entra come admin demo per approvarla.'); renderAuth('login');
        } else renderAuth('login','In demo usa i pulsanti Demo amministratore / Demo cliente.');
      }
    }catch(err){ renderAuth(mode,friendlyError(err)); }
  };
}
function accountName(){ return profile?.full_name||myCustomer()?.name||user?.email||profile?.email||'Menja i Mut'; }
function accountEmail(){ return profile?.email||user?.email||myCustomer()?.email||''; }
function accountRole(){ if(isAdmin()) return 'Amministratore'; if(profile?.role==='admin') return 'Amministratore in attesa'; return myCustomer()?.type==='azienda'||profile?.customer_type==='azienda'?'Cliente azienda':'Cliente privato'; }
function logoutButton(className='logout-btn',label='Esci / Cambia account'){ return `<button type="button" class="${className}" onclick="logout()" aria-label="Esci e cambia account">${navIcon('logout')}<span>${esc(label)}</span></button>`; }
async function logout(){
  stopAdminAlarm(true); alarmBaselineReady=false;
  closeModal();
  lockWarehouseMovements(false);
  try{ await releasePushAssociation(); }catch(err){ console.warn('Scollegamento push',err); try{ const sub=await currentPushSubscription(); if(sub) await sub.unsubscribe(); }catch(_){} pushStatus='inactive'; }
  try{ if(HAS_SUPABASE) await sb.auth.signOut(); }catch(err){ console.warn('Logout Supabase',err); }
  if(realtimeChannel){ try{ await sb.removeChannel(realtimeChannel); }catch(_){} realtimeChannel=null; }
  localStorage.removeItem('menja-demo-profile');
  user=null; profile=null; section='dashboard'; selectedCustomerChat=null;
  filters={orders:'',customers:'',chat:'',orderStatus:'tutti',fidelity:'',ingredients:'',suppliers:'',customerHistory:'',customerHistoryStatus:'tutti',customerHistoryPeriod:'tutti',customerType:'tutti',customerStatus:'tutti'}; selectedCustomerId=null; pendingOrderCustomerId=null;
  state=Object.fromEntries(TABLES.map(t=>[t,[]])); lastDataFingerprint='';
  renderAuth(); toast('Sei uscito. Ora puoi accedere con un altro account.');
}
function notifyBrowser(title,body){
  toast(body);
  if('Notification' in window && Notification.permission==='granted'){ const opts={body,icon:'assets/icon-192.png'}; if(navigator.serviceWorker?.ready) navigator.serviceWorker.ready.then(r=>r.showNotification(title,opts)).catch(()=>{try{new Notification(title,opts)}catch(_){}}); else try{new Notification(title,opts)}catch(_){} }
}
function isIOSDevice(){ return /iphone|ipad|ipod/i.test(navigator.userAgent) || (navigator.platform==='MacIntel' && navigator.maxTouchPoints>1); }
function isStandaloneApp(){ return window.matchMedia?.('(display-mode: standalone)').matches || window.navigator.standalone===true; }
function pushSupported(){ return HAS_SUPABASE && Boolean(CFG.VAPID_PUBLIC_KEY) && 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window; }
function vapidKeyBytes(){
  const padding='='.repeat((4-CFG.VAPID_PUBLIC_KEY.length%4)%4);
  const raw=atob((CFG.VAPID_PUBLIC_KEY+padding).replace(/-/g,'+').replace(/_/g,'/'));
  return Uint8Array.from(raw,c=>c.charCodeAt(0));
}
function sameKey(a,b){ if(!a||!b||a.length!==b.length) return false; return a.every((v,i)=>v===b[i]); }
async function currentPushSubscription(){
  if(!('serviceWorker' in navigator) || !('PushManager' in window)) return null;
  const registration=await navigator.serviceWorker.ready;
  return registration.pushManager.getSubscription();
}
function pushLabel(){
  if(pushBusy) return 'Notifiche push…';
  if(isIOSDevice() && !isStandaloneApp()) return 'Push: aggiungi a Home';
  if(!pushSupported()) return 'Notifiche push non disponibili';
  if(Notification.permission==='denied') return 'Push bloccate dal telefono';
  if(pushStatus==='active') return 'Notifiche push attive';
  return 'Attiva notifiche push';
}
function updatePushButtons(){
  document.querySelectorAll('[data-push-label]').forEach(el=>{ el.textContent=pushLabel(); });
  document.querySelectorAll('[data-push-test]').forEach(el=>{ el.hidden=pushStatus!=='active'; });
}
async function savePushSubscription(subscription){
  const json=subscription.toJSON();
  const {error}=await sb.rpc('claim_push_subscription',{
    p_endpoint:subscription.endpoint,
    p_subscription:json,
    p_user_agent:navigator.userAgent.slice(0,300)
  });
  if(error) throw error;
}
async function syncPushSubscription(force=false){
  if(!profile?.id || !pushSupported() || Notification.permission!=='granted') { updatePushButtons(); return; }
  if(!force && pushSyncProfileId===profile.id && pushStatus==='active'){ updatePushButtons(); return; }
  try{
    const subscription=await currentPushSubscription();
    if(!subscription){ pushStatus='inactive'; pushSyncProfileId=profile.id; updatePushButtons(); return; }
    const currentKey=subscription.options?.applicationServerKey ? new Uint8Array(subscription.options.applicationServerKey) : null;
    if(currentKey && !sameKey(currentKey,vapidKeyBytes())){ pushStatus='inactive'; updatePushButtons(); return; }
    await savePushSubscription(subscription);
    pushStatus='active'; pushSyncProfileId=profile.id;
  }catch(err){ console.warn('Sincronizzazione push',err); pushStatus='inactive'; }
  updatePushButtons();
}
async function releasePushAssociation(){
  if(!HAS_SUPABASE || !profile?.id) return;
  const subscription=await currentPushSubscription().catch(()=>null);
  if(subscription){ const {error}=await sb.from('push_subscriptions').delete().eq('endpoint',subscription.endpoint).eq('profile_id',profile.id); if(error) throw error; }
  pushSyncProfileId=null;
}
async function enableNotifications(){
  if(pushBusy) return;
  if(!HAS_SUPABASE) return toast('Le notifiche push funzionano solo con account Supabase, non in demo.');
  if(isIOSDevice() && !isStandaloneApp()) return toast('Su iPhone/iPad: condividi → Aggiungi alla schermata Home, apri Menja i Mut dall’icona e poi attiva le push.');
  if(!pushSupported()) return toast('Questo browser non supporta le notifiche push. Prova Chrome su Android o l’app installata.');
  pushBusy=true; updatePushButtons();
  try{
    const registration=await navigator.serviceWorker.ready;
    let subscription=await registration.pushManager.getSubscription();
    if(subscription && pushStatus==='active'){
      if(!confirm('Disattivare le notifiche push su questo dispositivo?')) return;
      await releasePushAssociation();
      await subscription.unsubscribe();
      pushStatus='inactive'; pushSyncProfileId=profile?.id||null;
      toast('Notifiche push disattivate su questo dispositivo.');
      return;
    }
    const permission=await Notification.requestPermission();
    if(permission!=='granted'){ pushStatus='inactive'; return toast('Permesso notifiche non concesso. Puoi abilitarlo dalle impostazioni del telefono/browser.'); }
    const key=vapidKeyBytes();
    if(subscription){
      const currentKey=subscription.options?.applicationServerKey ? new Uint8Array(subscription.options.applicationServerKey) : null;
      if(currentKey && !sameKey(currentKey,key)){ await subscription.unsubscribe(); subscription=null; }
    }
    if(!subscription) subscription=await registration.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:key});
    await savePushSubscription(subscription);
    pushStatus='active'; pushSyncProfileId=profile?.id||null;
    toast('Notifiche push attive: le riceverai anche ad app chiusa.');
  }catch(err){
    console.error(err); pushStatus='inactive';
    toast('Non sono riuscito ad attivare le push: '+friendlyError(err));
  }finally{ pushBusy=false; updatePushButtons(); }
}
async function testPushNotification(){
  if(pushStatus!=='active') return toast('Attiva prima le notifiche push su questo dispositivo.');
  try{
    const {data,error}=await sb.functions.invoke('send-push',{body:{test:true}});
    if(error) throw error;
    if(!data?.sent) throw new Error('Nessun dispositivo ha ricevuto la prova.');
    toast('Push di prova inviata: chiudi l’app e controlla la notifica.');
  }catch(err){ toast('Prova push non riuscita: '+friendlyError(err)); }
}

/* ---------- Layout ---------- */
function navItems(){
  if(isAdmin()) return [
    ['dashboard','Dashboard'],['approvals','Approvazioni'],['customers','Clienti'],['products','Prodotti e listini'],
    ['orders','Ordini'],['production','Produzione'],['lots','Lotti'],['ingredients','Ingredienti'],['suppliers','Fornitori'],['purchase-orders','Ordini fornitori'],
    ['warehouse','Magazzino'],['operations','Controlli e QR'],['deliveries','Consegne / ritiri'],['invoices','Fatture e pagamenti'],
    ['haccp','HACCP'],['fidelity','Fidelity privati'],['chat','Messaggi'],['share-app','Condividi app'],['stats','Statistiche'],['backup','Backup']
  ];
  const items=[['dashboard','La mia area'],['new-order','Nuovo ordine'],['orders','I miei ordini'],['deliveries','Consegne / ritiri'],['invoices','Fatture']];
  if(isPrivateCustomer()) items.push(['fidelity','Fidelity']);
  items.push(['chat','Chat con Menja i Mut'],['share-app','Condividi app']);
  return items;
}

function navBadge(id){
  if(id==='chat'&&unreadChat()) return unreadChat();
  if(id==='approvals'){ const n=state.profiles.filter(p=>!p.approved).length; if(n) return n; }
  if(id==='orders'&&isAdmin()){ const n=visibleOrders().filter(o=>o.status==='nuovo').length; if(n) return n; }
  return 0;
}
function initials(){
  const name=String(profile?.full_name||myCustomer()?.name||profile?.email||'M').trim();
  return name.split(/\s+/).slice(0,2).map(x=>x[0]).join('').toUpperCase()||'M';
}
function mobilePrimaryItems(items){
  const wanted=['dashboard','orders','production','chat'];
  return wanted.map(id=>items.find(i=>i[0]===id)).filter(Boolean);
}
function customerSectionNav(){
  if(isAdmin()||section==='dashboard') return '';
  return `<nav class="customer-section-nav" aria-label="Torna alla home o apri le funzioni principali">
    <button type="button" class="customer-home-back" onclick="go('dashboard')" aria-label="Torna alla home con tutte le icone">${navIcon('dashboard')}<span class="customer-section-nav-label">Home</span></button>
    <button type="button" class="${section==='new-order'?'active':''}" onclick="go('new-order')" ${section==='new-order'?'aria-current="page"':''}>${navIcon('new-order')}<span class="customer-section-nav-label">Ordina</span></button>
    <button type="button" class="${section==='chat'?'active':''}" onclick="go('chat')" ${section==='chat'?'aria-current="page"':''}>${navIcon('chat')}<span class="customer-section-nav-label">Chat</span>${unreadChat()?`<span class="badge">${unreadChat()}</span>`:''}</button>
    <button type="button" onclick="openCustomerProfile()">${navIcon('profile')}<span class="customer-section-nav-label">Profilo</span></button>
  </nav>`;
}
function bottomNav(items){
  if(!isAdmin()) return '';
  const primary=mobilePrimaryItems(items);
  const inPrimary=primary.some(i=>i[0]===section);
  return `<nav class="bottom-nav" aria-label="Navigazione principale">${primary.map(([id,label])=>`<button data-section="${id}" class="${section===id?'active':''}" ${section===id?'aria-current="page"':''}>${navIcon(id)}<span>${shortNavLabel(id,label)}</span>${navBadge(id)?`<span class="badge">${navBadge(id)}</span>`:''}</button>`).join('')}<button class="${!inPrimary?'active':''}" onclick="openMoreMenu()" aria-haspopup="dialog">${navIcon('more')}<span>Altro</span>${unreadNotifications()?`<span class="badge">${unreadNotifications()}</span>`:''}</button></nav>`;
}
function openMoreMenu(){
  const items=navItems();
  openModal(isAdmin()?'Menu Menja i Mut':'La mia area',`<div class="more-profile"><span class="avatar" aria-hidden="true">${esc(initials())}</span><div><strong>${esc(accountName())}</strong>${accountEmail()?`<span class="account-email">${esc(accountEmail())}</span>`:''}<span>${esc(accountRole())}</span></div></div>
  ${logoutButton('logout-btn logout-btn-large')}
  <div class="more-grid">${items.map(([id,label])=>`<button class="more-item ${section===id?'active':''}" data-more-section="${id}">${navIcon(id)}<span>${esc(label)}</span>${navBadge(id)?`<span class="badge">${navBadge(id)}</span>`:''}</button>`).join('')}</div>
  <div class="more-actions"><button onclick="closeModal();showNotifications()">${navIcon('notifications')}<span>Notifiche${unreadNotifications()?' ('+unreadNotifications()+')':''}</span></button><button onclick="enableNotifications()">${navIcon('settings')}<span data-push-label>Attiva notifiche push</span></button><button data-push-test hidden onclick="testPushNotification()">${navIcon('notifications')}<span>Invia push di prova</span></button>${adminAlarmSettingsButton()}${adminStorageSettingsButton()}</div>`,{modalClass:'more-menu-modal'});
  restoreMoreMenuScroll();
  updatePushButtons();
  document.querySelectorAll('[data-more-section]').forEach(b=>b.onclick=()=>{rememberMoreMenuScroll();closeModal();section=b.dataset.moreSection;render();window.scrollTo({top:0,behavior:'smooth'});});
}
function enhanceResponsiveTables(root=document){
  root.querySelectorAll('table').forEach(table=>{
    const heads=[...table.querySelectorAll('thead th')].map(th=>th.textContent.trim());
    table.querySelectorAll('tbody tr').forEach(tr=>[...tr.children].forEach((td,i)=>{ if(heads[i]) td.dataset.label=heads[i]; }));
  });
}
function updateBadges(){ document.querySelectorAll('[data-section=chat] .badge').forEach(b=>b.textContent=unreadChat()); }
function render(){
  rememberSidebarScroll();
  if(passwordRecoveryMode) return renderPasswordRecovery();
  if(!profile) return renderAuth();
  if(needsCustomerDataCompletion()) return renderCompleteCustomerData();
  if(!profile.approved){
    app.innerHTML=`<main class="auth-wrap"><section class="auth-card"><div class="auth-hero"><img class="logo" src="assets/logo-originale.jpg" alt="Logo Menja i Mut"><span class="eyebrow">Grazie per la registrazione</span><h1>Account in attesa di approvazione</h1></div><p class="muted">La registrazione è stata ricevuta. Menja i Mut deve approvare il tuo account prima che tu possa vedere catalogo, ordini e chat.</p>
    <div class="row"><button class="primary" onclick="refresh()">Controlla approvazione</button><button onclick="enableNotifications()"><span data-push-label>Attiva notifiche push</span></button>${logoutButton('logout-btn')}</div><p class="muted">Attiva le push ora: ti avviseremo quando l’account sarà approvato.</p><p class="muted">Se sei stato appena approvato, premi “Controlla approvazione” senza registrarti di nuovo.</p></section></main>`; return;
  }
  if(!isAdmin()&&myCustomer()&&myCustomer().active===false){ app.innerHTML=`<main class="auth-wrap"><section class="auth-card"><div class="auth-hero"><img class="logo" src="assets/logo-originale.jpg" alt="Logo Menja i Mut"><span class="eyebrow">Account disattivato</span><h1>Area cliente non attiva</h1></div><p class="muted">Il tuo account è stato disattivato da Menja i Mut: non puoi ordinare o chattare finché non viene riattivato.</p><div class="row">${logoutButton('logout-btn')}</div></section></main>`; return; }
  document.body.classList.toggle('customer-no-bottom-nav',!isAdmin());
  document.body.classList.toggle('admin-has-bottom-nav',isAdmin());
  const items=navItems();
  const allowedSections=new Set([...items.map(i=>i[0]),...(isAdmin()?['new-order']:[])]);
  if(!allowedSections.has(section)) section='dashboard';
  app.innerHTML=`<div class="layout ${isAdmin()?'admin-app':'customer-app'}">
    <button class="sidebar-scrim" aria-label="Chiudi menu" onclick="closeSidebar()"></button>
    <aside class="sidebar" id="sidebar">
      <div class="brand"><img src="assets/logo-originale.jpg" alt="Logo originale Menja i Mut"><h2>Menja i Mut — Pizza Lab</h2>
      <p>${isAdmin()?'Amministratore':esc(myCustomer()?.name||profile.full_name||'Cliente')}</p></div>
      <section class="account-card" aria-label="Account collegato"><div class="account-card-head"><span class="avatar" aria-hidden="true">${esc(initials())}</span><div><strong>${esc(accountName())}</strong>${accountEmail()?`<span class="account-email">${esc(accountEmail())}</span>`:''}<span>${esc(accountRole())}</span></div></div>${logoutButton('logout-btn logout-btn-sidebar')}</section>
      <nav class="nav">${items.map(([id,label])=>`<button data-section="${id}" class="${section===id?'active':''}" ${section===id?'aria-current="page"':''}>${navIcon(id)}<span>${label}</span>${id==='chat'&&unreadChat()?`<span class="badge">${unreadChat()}</span>`:''}${id==='approvals'&&state.profiles.some(p=>!p.approved)?`<span class="badge">${state.profiles.filter(p=>!p.approved).length}</span>`:''}</button>`).join('')}</nav>
      <div class="form"><button class="sidebar-settings" onclick="enableNotifications()">${navIcon('settings')}<span data-push-label>Attiva notifiche push</span></button><button class="sidebar-settings" data-push-test hidden onclick="testPushNotification()">${navIcon('notifications')}<span>Invia push di prova</span></button>${isAdmin()?`<button class="sidebar-settings" onclick="openAdminAlarmSettings()">${navIcon('notifications')}<span>Allarme notifiche</span></button><button class="sidebar-settings" onclick="openDatabaseStorageDetails()">${navIcon('warehouse')}<span>Spazio database${databaseStorageStatus&&Number(databaseStorageStatus.percent)>=70?' · '+formatStoragePercent(databaseStorageStatus.percent):''}</span></button>`:''}</div>
      <p class="muted" style="font-size:.82rem">${HAS_SUPABASE?'Dati protetti da Supabase RLS':'Modalità demo locale'}</p>
    </aside>
    <main class="main">
      <header class="app-header"><button class="app-brand" onclick="go('dashboard')" aria-label="Vai alla home"><img src="assets/logo-originale.jpg" alt=""><span><strong>Menja i Mut</strong><small>${isAdmin()?'Pizza Lab · Admin':esc(myCustomer()?.type==='azienda'?'Area azienda':'Area privata')}</small></span></button>
      <div class="app-header-actions"><span class="online-dot" title="Area sicura attiva" aria-label="Area sicura attiva"></span><button class="icon-btn" onclick="showNotifications()" aria-label="Apri notifiche">${navIcon('notifications')}${unreadNotifications()?`<span class="badge">${unreadNotifications()}</span>`:''}</button>${logoutButton('logout-btn logout-btn-header','Esci')}<button class="avatar-btn" onclick="${isAdmin()?'openMoreMenu()':'openCustomerProfile()'}" aria-label="${isAdmin()?'Apri profilo e menu Altro':'Apri il mio profilo'}"><span class="avatar">${esc(initials())}</span></button></div></header>
      <div class="topbar ${!isAdmin()&&section==='dashboard'?'customer-home-topbar':''}"><div><h1>${esc(items.find(i=>i[0]===section)?.[1]||(section==='new-order'?'Nuovo ordine':'Gestionale'))}</h1>
      <p>${isAdmin()?'Controllo completo di Menja i Mut':'Vedi solo ordini, consegne, fatture e chat della tua area'}</p></div>
      <div class="row desktop-actions"><button class="pill" onclick="showNotifications()" aria-label="Apri notifiche">${unreadNotifications()} notifiche</button><button onclick="refresh()">Aggiorna</button></div></div>
      ${customerSectionNav()}
      ${dataLoadError?`<div class="notice error" role="alert" style="margin-bottom:14px"><strong>Aggiornamento non riuscito.</strong> ${esc(dataLoadError)} <button class="small" onclick="refresh()">Riprova aggiornamento</button></div>`:``}${isAdmin()&&dataTruncatedTables.length&&['dashboard','backup'].includes(section)?`<div class="notice" role="status" style="margin-bottom:14px"><strong>Nessuna azione necessaria:</strong> alcuni elenchi molto lunghi sono mostrati a pagine per restare veloci. I totali Dashboard arrivano dal server e non sono tagliati.</div>`:``}<div id="content">${renderSection()}</div>
    </main>${bottomNav(items)}</div>`;
  restoreSidebarScroll();
  document.querySelectorAll('[data-section]').forEach(b=>b.onclick=()=>go(b.dataset.section));
  enhanceResponsiveTables();
  bindDatePickers(app);
  updatePushButtons();
  bindSection();
  setupRealtime();
  opsMaybeOpenPendingQr();
}
function setupRealtime(){
  if(!HAS_SUPABASE || realtimeChannel) return;
  realtimeChannel=sb.channel('menja-live')
    .on('postgres_changes',{event:'INSERT',schema:'public',table:'chat_messages'},async payload=>{
      const m=payload.new;
      if(isAdmin()&&m.sender_role==='cliente'){
        const alreadyReading=!document.hidden&&section==='chat'&&selectedCustomerChat===m.customer_id;
        if(alreadyReading) rememberAlarmKey('chat:'+m.id);
        else triggerAdminAlarm({key:'chat:'+m.id,title:'Nuovo messaggio cliente',body:String(m.body||'Hai un nuovo messaggio in chat').slice(0,180),section:'chat'});
      } else if(!isAdmin()&&m.sender_role==='admin'&&m.customer_id===profile.customer_id) {
        notifyBrowser('Menja i Mut','Nuovo messaggio in chat');
      }
      await loadData(); if(!isInteracting()) render(); else updateBadges();
    })
    .on('postgres_changes',{event:'INSERT',schema:'public',table:'notifications'},async payload=>{
      if(isVisibleNotification(payload.new)) maybeTriggerAdminAlarmForNotification(payload.new);
      await loadData(); if(!isInteracting()) render(); else updateBadges();
    })
    .on('postgres_changes',{event:'*',schema:'public',table:'orders'},async payload=>{
      const changed=payload.new||payload.old||{};
      const cancelled=payload.eventType==='DELETE'||changed.status==='annullato';
      if(cancelled) removeCancelledOrderFromUi(changed.id);
      await loadData();
      if(cancelled) removeCancelledOrderFromUi(changed.id);
      if(!isInteracting()||(cancelled&&['dashboard','orders','customers','deliveries'].includes(section))) render(); else updateBadges();
    })
    .on('postgres_changes',{event:'*',schema:'public',table:'fidelity_settings'},async()=>{await loadData(); if(!isInteracting()) render();})
    .on('postgres_changes',{event:'*',schema:'public',table:'fidelity_transactions'},async()=>{await loadData(); if(!isInteracting()) render();})
    .on('postgres_changes',{event:'*',schema:'public',table:'fidelity_accounts'},async()=>{await loadData(); if(!isInteracting()) render();})
    .on('postgres_changes',{event:'*',schema:'public',table:'menja_club_memberships'},async()=>{await loadData(); if(!isInteracting()) render();})
    .on('postgres_changes',{event:'*',schema:'public',table:'menja_club_vouchers'},async()=>{await loadData(); if(!isInteracting()) render();})
    .on('postgres_changes',{event:'*',schema:'public',table:'menja_club_toppings'},async()=>{clubToppingImageUrls.clear();await loadData(); if(!isInteracting()) render();})
    .on('postgres_changes',{event:'*',schema:'public',table:'haccp_company_profile'},async()=>{aslDataset=null;await loadData(); if(section==='haccp'&&haccpTab==='asl') void aslLoadDataset(true); if(!isInteracting()) render();})
    .on('postgres_changes',{event:'*',schema:'public',table:'haccp_documents'},async()=>{aslDataset=null;await loadData(); if(section==='haccp'&&haccpTab==='asl') void aslLoadDataset(true); if(!isInteracting()) render();})
    .subscribe();
}
function renderSection(){
  const fn={dashboard:viewDashboard,approvals:viewApprovals,customers:viewCustomers,products:viewProducts,orders:viewOrders,'new-order':viewNewOrder,production:viewProduction,lots:viewLots,ingredients:viewIngredients,suppliers:viewSuppliers,'purchase-orders':viewPurchaseOrders,warehouse:viewWarehouse,operations:viewOperations,deliveries:viewDeliveries,invoices:viewInvoices,haccp:viewHaccp,fidelity:viewFidelity,chat:viewChat,'share-app':viewShareApp,stats:viewStats,backup:viewBackup}[section];
  return fn ? fn() : '<div class="card">Sezione non disponibile.</div>';
}
function bindSection(){
  const fn={chat:bindChat,haccp:bindHaccp,'new-order':bindNewOrder,approvals:bindApprovals,fidelity:hydrateClubToppingImages}[section];
  if(fn) fn();
}
function table(headers,rows){
  if(!rows.length) return '<div class="table-wrap"><div class="empty">Nessun dato presente.</div></div>';
  return `<div class="table-wrap"><table><thead><tr>${headers.map(h=>`<th>${esc(h)}</th>`).join('')}</tr></thead><tbody>${rows.join('')}</tbody></table></div>`;
}
function statusPill(s){ return `<span class="pill ${['consegnato','ritirato','pagata','completata','in_magazzino'].includes(s)?'green':['annullato','scaduta','bloccato'].includes(s)?'red':''}">${esc(String(s||'').replaceAll('_',' '))}</span>`; }

function navIcon(id){
  const glyphs={
    dashboard:'<path d="M4.5 10.8 12 4l7.5 6.8"/><path d="M6.5 9.5V20h11V9.5"/><path class="icon-fill" d="M10 20v-5.2a2 2 0 0 1 4 0V20z"/>',
    'new-order':'<circle cx="12" cy="12" r="8.2"/><path d="M12 8v8M8 12h8"/>',
    orders:'<path d="M6.5 3.8h11v16.4l-2.75-1.7L12 20.2l-2.75-1.7-2.75 1.7z"/><path d="M9.2 8h5.6M9.2 11.5h5.6"/><path class="icon-fill" d="m9.3 15.2 1.7 1.7 3.7-3.9 1.2 1.2-4.9 5.1-2.9-2.9z"/>',
    deliveries:'<path d="M3.5 7h10.7v9.5H3.5z"/><path d="M14.2 10h3.4l2.9 3.2v3.3h-6.3"/><circle class="icon-fill" cx="7" cy="18" r="1.8"/><circle class="icon-fill" cx="17.2" cy="18" r="1.8"/><path d="M8.8 18h6.6"/>',
    invoices:'<path d="M7 3.8h10v16.4l-2.5-1.5L12 20.2l-2.5-1.5L7 20.2z"/><path d="M12 7.2v8.6M14.8 9.1c-.55-.75-1.55-1.1-2.8-1.1-1.55 0-2.6.75-2.6 1.85 0 2.7 5.5 1.35 5.5 3.75 0 1.15-1.15 1.9-2.9 1.9-1.35 0-2.45-.45-3.05-1.25"/>',
    fidelity:'<path d="M12 20.3S4.7 15.7 3.2 11.2C2 7.6 4.5 4.3 7.8 4.3c1.7 0 3.3.9 4.2 2.3.9-1.4 2.5-2.3 4.2-2.3 3.3 0 5.8 3.3 4.6 6.9C19.3 15.7 12 20.3 12 20.3z"/><path class="icon-fill" d="m12 8.1.95 1.95 2.15.3-1.55 1.5.37 2.13L12 13l-1.92 1.02.37-2.13-1.55-1.5 2.15-.3z"/>',
    chat:'<path d="M20.5 11.8a7.8 7.8 0 0 1-7.8 7.8c-1.15 0-2.25-.22-3.25-.64L4 20l1.15-4.9A7.8 7.8 0 1 1 20.5 11.8z"/><circle class="icon-fill" cx="8.4" cy="11.8" r="1.05"/><circle class="icon-fill" cx="12" cy="11.8" r="1.05"/><circle class="icon-fill" cx="15.6" cy="11.8" r="1.05"/>',
    production:'<path d="M4 19h16"/><path d="M6 19v-4.7a6 6 0 0 1 12 0V19"/><path d="M12 8.3V5.4M9.2 5.4h5.6"/><path class="icon-soft" d="M8.2 16.7c1.15-.85 2.4-1.28 3.8-1.28s2.65.43 3.8 1.28"/>',
    more:'<rect x="4" y="4" width="6.4" height="6.4" rx="2"/><rect x="13.6" y="4" width="6.4" height="6.4" rx="2"/><rect x="4" y="13.6" width="6.4" height="6.4" rx="2"/><rect class="icon-fill" x="13.6" y="13.6" width="6.4" height="6.4" rx="2"/>',
    approvals:'<circle cx="10.2" cy="8" r="3.6"/><path d="M4.2 20c.65-3.25 2.95-5 6-5 1.2 0 2.3.28 3.2.82"/><path class="icon-fill" d="m14.2 17.4 1.9 1.9 4.2-4.5 1.35 1.25-5.55 5.95-3.25-3.25z"/>',
    customers:'<circle cx="9" cy="8" r="3.7"/><path d="M3.5 20c.55-3.5 2.65-5.3 5.5-5.3s4.95 1.8 5.5 5.3"/><path d="M15.7 5.1a3.7 3.7 0 0 1 0 5.8M17.8 15.1c1.65.75 2.55 2.35 2.85 4.9"/>',
    products:'<path d="M12 3.5 20 7.6v8.8l-8 4.1-8-4.1V7.6z"/><path d="m4.3 7.8 7.7 3.9 7.7-3.9M12 11.7v8.5"/><path class="icon-fill" d="M9.2 5.9 12 4.5l2.8 1.4-2.8 1.45z"/>',
    lots:'<path d="M5 4.5h11.5L20 8v11.5H5z"/><path d="M16.5 4.5V8H20"/><circle cx="9" cy="11" r="1.35"/><path d="M9 12.4 14.8 18M13.5 11.5h3M13.5 14.5h3"/>',
    ingredients:'<path d="M12 3.2c2.9 3.8 5.8 6.25 5.8 9.7a5.8 5.8 0 1 1-11.6 0C6.2 9.45 9.1 7 12 3.2z"/><path class="icon-soft" d="M9.2 14.2a2.9 2.9 0 0 0 2.15 3.15"/>',
    'purchase-orders':'<path d="M4 5h2l2.2 11h9.6l2-8H7"/><circle class="icon-fill" cx="9" cy="20" r="1.6"/><circle class="icon-fill" cx="17" cy="20" r="1.6"/><path d="M10 9h7M10 12h6"/>',
    suppliers:'<path d="M4 20.5v-13h11v13"/><path d="M15 11h2.6l2.9 3.1v6.4H15"/><path d="M7 11h5M7 14.5h5"/><circle class="icon-fill" cx="7.2" cy="19" r="1.7"/><circle class="icon-fill" cx="17.4" cy="19" r="1.7"/><path d="M8.9 19h6.8"/>',
    operations:'<rect x="4" y="4" width="6" height="6" rx="1"/><rect x="14" y="4" width="6" height="6" rx="1"/><rect x="4" y="14" width="6" height="6" rx="1"/><path d="M14 14h3v3h-3zM20 14v.01M14 20v.01M17.5 17.5H20V20"/>',
    warehouse:'<path d="M3.5 20.5v-11L12 4l8.5 5.5v11"/><path d="M7 20.5v-8h10v8M7 16.5h10M7 12.5h10"/><path class="icon-fill" d="M10.2 20.5v-2.7h3.6v2.7z"/>',
    haccp:'<path d="M9 4.2h6l.8 2.1h3v13.9H5.2V6.3h3z"/><rect x="9" y="3.2" width="6" height="3.4" rx="1.4"/><path class="icon-fill" d="m8.6 14.1 2.15 2.15 4.65-4.9 1.3 1.25-5.95 6.25-3.45-3.45z"/>',
    stats:'<path d="M4 20.2h16.5"/><rect class="icon-soft" x="5.2" y="12" width="3.2" height="6.8" rx="1"/><rect x="10.4" y="7.2" width="3.2" height="11.6" rx="1"/><rect class="icon-fill" x="15.6" y="4.2" width="3.2" height="14.6" rx="1"/>',
    backup:'<path d="M19.5 12a7.5 7.5 0 1 1-2.2-5.3"/><path d="M19.8 3.8v4.6h-4.6"/><path class="icon-fill" d="M12 8.2 8.9 11.3l1.25 1.25L11.2 11.5v5.3h1.6v-5.3l1.05 1.05 1.25-1.25z"/>',
    notifications:'<path d="M18 16.2v-5.1a6 6 0 1 0-12 0v5.1L4.3 19h15.4z"/><path d="M10 20.2a2.25 2.25 0 0 0 4 0"/><circle class="icon-fill" cx="17.8" cy="5.2" r="2.15"/>',
    settings:'<circle cx="12" cy="12" r="3.15"/><path d="M12 3.4v2.6M12 18v2.6M3.4 12H6M18 12h2.6M5.9 5.9l1.85 1.85M16.25 16.25l1.85 1.85M18.1 5.9l-1.85 1.85M7.75 16.25 5.9 18.1"/>',
    logout:'<path d="M14.5 4.5h3.2a2.3 2.3 0 0 1 2.3 2.3v10.4a2.3 2.3 0 0 1-2.3 2.3h-3.2"/><path d="M10.8 16.8 15.6 12l-4.8-4.8M15.2 12H4"/>',
    profile:'<circle cx="12" cy="8" r="4"/><path d="M4.5 20.5c.8-4 3.7-6 7.5-6s6.7 2 7.5 6"/><path class="icon-soft" d="M8.5 20.5c.45-2.2 1.65-3.3 3.5-3.3s3.05 1.1 3.5 3.3z"/>',
    prices:'<path d="M4 4h7.2L20 12.8 12.8 20 4 11.2z"/><circle class="icon-fill" cx="8.2" cy="8.2" r="1.7"/><path d="M9.5 15.5l5-5M9.7 10.2h.01M14.3 15.8h.01"/>',
    inspiration:'<path d="M12 3.5 14 8l4.8.5-3.6 3.2 1 4.7L12 13.9l-4.2 2.5 1-4.7L5.2 8.5 10 8z"/><path class="icon-fill" d="M18.8 15.8l.7 1.7 1.7.7-1.7.7-.7 1.7-.7-1.7-1.7-.7 1.7-.7z"/>',
    refresh:'<path d="M19.5 12a7.5 7.5 0 1 1-2.2-5.3"/><path d="M19.8 3.8v4.6h-4.6"/>',
    'share-app':'<path d="M12 15.5V4.2"/><path d="m7.8 8 4.2-4.2L16.2 8"/><path d="M6.5 11.5H5.2A1.7 1.7 0 0 0 3.5 13.2v5.1A1.7 1.7 0 0 0 5.2 20h13.6a1.7 1.7 0 0 0 1.7-1.7v-5.1a1.7 1.7 0 0 0-1.7-1.7h-1.3"/>',
    lock:'<rect x="5" y="10" width="14" height="10" rx="3"/><path d="M8.2 10V7.8a3.8 3.8 0 0 1 7.6 0V10"/><circle class="icon-fill" cx="12" cy="14.3" r="1.35"/><path d="M12 15.4v1.7"/>'
  };
  const palette={
    dashboard:['#f7df9f','#b9822e'], 'new-order':['#ffe29a','#d97706'], orders:['#f6c453','#b45309'],
    deliveries:['#7dd3fc','#0369a1'], invoices:['#a7f3d0','#047857'], fidelity:['#fda4af','#be123c'],
    chat:['#6ee7b7','#047857'], production:['#fdba74','#c2410c'], 'purchase-orders':['#bae6fd','#0369a1'], more:['#e7e5e4','#57534e'],
    approvals:['#86efac','#15803d'], customers:['#93c5fd','#1d4ed8'], products:['#fcd34d','#92400e'],
    lots:['#c4b5fd','#6d28d9'], ingredients:['#fde68a','#b45309'], suppliers:['#7dd3fc','#075985'], warehouse:['#fbbf24','#78350f'],
    operations:['#fde68a','#92400e'], haccp:['#5eead4','#0f766e'], stats:['#a5b4fc','#4338ca'], backup:['#d6d3d1','#44403c'],
    notifications:['#fca5a5','#b91c1c'], profile:['#93c5fd','#1d4ed8'], prices:['#fcd34d','#b45309'], inspiration:['#f0abfc','#a21caf'], 'share-app':['#7dd3fc','#2563eb'], refresh:['#a5b4fc','#4338ca'], settings:['#e7e5e4','#57534e'], logout:['#fca5a5','#991b1b'], lock:['#f7df9f','#92400e']
  };
  const [a,b]=palette[id]||palette.dashboard;
  return `<span class="app-icon icon-${id}" style="--icon-a:${a};--icon-b:${b}" aria-hidden="true"><svg class="nav-icon" viewBox="0 0 24 24" focusable="false">${glyphs[id]||glyphs.dashboard}</svg></span>`;
}
function menjaClubLogo(cls='club-logo',alt='Logo Menja Club Pizza Lab'){ return `<span class="${cls}" aria-hidden="${alt?'false':'true'}"><img src="assets/menja-club-logo.webp" alt="${esc(alt)}" loading="lazy" decoding="async"></span>`; }
function isMenjaClubNotification(n){ return /menja club|buono compleanno|buono benvenuto/i.test(`${n?.title||''} ${n?.body||''}`); }
function shortNavLabel(id,label){ return {dashboard:'Home','new-order':'Ordina',orders:'Ordini',production:'Produci',deliveries:'Ritiri',invoices:'Fatture',fidelity:'Fidelity',chat:'Chat',more:'Altro'}[id]||label; }
function emptyState(title,text,action='',sectionName=''){
  return `<div class="empty-state"><div class="empty-mark" aria-hidden="true">M</div><h3>${esc(title)}</h3><p>${esc(text)}</p>${action?`<button class="primary big-btn" onclick="go('${sectionName}')">${esc(action)}</button>`:''}</div>`;
}
function orderTimeline(status){
  const steps=['nuovo','confermato','in_produzione','pronto','consegnato'];
  const labels=['Ricevuto','Confermato','In produzione','Pronto','Completato'];
  if(status==='annullato') return '';
  const normalized=status==='ritirato'?'consegnato':status;
  const idx=Math.max(0,steps.indexOf(normalized));
  return `<ol class="timeline" aria-label="Avanzamento ordine: ${esc(labels[idx])}">${labels.map((label,i)=>`<li class="${i<idx?'done':i===idx?'current':''}"><span class="timeline-dot">${i<idx?'✓':''}</span><span>${label}</span></li>`).join('')}</ol>`;
}
function customerOrderCards(orders){ orders=visibleOrders(orders);
  if(!orders.length) return emptyState('Nessun ordine ancora','Quando ordinerai le tue basi Menja i Mut, qui vedrai stato, data e totale in tempo reale.','Fai il primo ordine','new-order');
  return `<div class="order-cards">${orders.map(o=>{
    const items=state.order_items.filter(i=>i.order_id===o.id);
    const qty=items.reduce((a,i)=>a+Number(i.quantity||0),0);
    const allocs=state.lot_allocations.filter(a=>a.order_id===o.id);
    const lotText=allocs.map(a=>`${allocationLotCode(a)} ×${a.quantity}`).join(', ');
    return `<article class="order-card">
      <div class="order-card-head"><div><span class="eyebrow">${esc(o.fulfillment||'Ordine')} · ${fmtDate(o.requested_date)}${isAdmin()&&o.time_slot?' · '+esc(o.time_slot):''}</span><h3>${qty?qty+' basi precotte':'Ordine Menja i Mut'}</h3><p>${esc(items.map(i=>i.product_name).join(', ')||'Base pizza precotta')}</p></div><div class="order-total"><strong>${euro(o.total)}</strong>${statusPill(o.status)}</div></div>
      ${orderTimeline(o.status)}
      <div class="order-meta">${orderPaymentBadge(o)}<span>Ordinato il ${fmtDate(o.created_at)}</span>${lotText?`<span>Lotti: ${esc(lotText)}</span>`:'<span>Lotti in assegnazione</span>'}</div>
      <div class="order-actions"><button class="primary" onclick="orderDetails('${o.id}')">Dettagli</button><button onclick="printOrder('${o.id}')">Conferma</button><button onclick="repeatOrder('${o.id}')">Ripeti ordine</button>${o.status==='nuovo'?`<button class="danger" onclick="cancelOwnOrder('${o.id}')">Annulla</button>`:''}</div>
    </article>`;}).join('')}</div>`;
}
function minimumOrderQuantity(customerOrType){
  const type=typeof customerOrType==='string'?customerOrType:customerOrType?.type;
  return type==='azienda'?50:2;
}
function minimumOrderMessage(customerOrType){
  return minimumOrderQuantity(customerOrType)===50?'Ordine minimo aziende: 50 basi.':'Ordine minimo privati: 2 basi. Non è possibile ordinare 1 sola base.';
}
function validateOrderMinimum(customer,quantities){
  const list=Array.isArray(quantities)?quantities:[quantities];
  const total=list.reduce((sum,q)=>sum+(Number(q)||0),0);
  const minimum=minimumOrderQuantity(customer);
  if(total<minimum) throw new Error(minimumOrderMessage(customer));
  return total;
}
function adjustQty(delta){
  const input=document.querySelector('#orderForm [name=quantity]'); if(!input) return;
  const min=Number(input.min||1); const step=min>=50?10:1; input.value=Math.max(min,(Number(input.value)||min)+delta*step);
  input.dispatchEvent(new Event('input',{bubbles:true})); input.focus();
}

/* ---------- Monitoraggio memoria database Supabase ---------- */
const DATABASE_STORAGE_LIMIT_BYTES=524288000; // riferimento Free: 500 MB
function formatStorageMb(v){ const n=Number(v); if(!Number.isFinite(n)) return '—'; return n.toLocaleString('it-IT',{minimumFractionDigits:n<10?1:0,maximumFractionDigits:1})+' MB'; }
function formatStoragePercent(v){ const n=Number(v); if(!Number.isFinite(n)) return '—'; return n.toLocaleString('it-IT',{minimumFractionDigits:n<10?1:0,maximumFractionDigits:1})+'%'; }
function storageThresholdForPercent(percent){ const n=Number(percent)||0; return n>=95?95:n>=85?85:n>=70?70:0; }
function storageAdvice(threshold){
  if(threshold>=95) return 'Intervieni subito: backup completo, archiviazione/pulizia dello storico e valutazione del piano Supabase prima del blocco.';
  if(threshold>=85) return 'Esporta un backup, archivia o pulisci lo storico non necessario e prepara la paginazione. Piano a pagamento solo se serve davvero.';
  if(threshold>=70) return 'Controlla le tabelle più grandi e prepara archiviazione/paginazione di notifiche, chat e storico vecchi.';
  return 'Spazio sotto controllo. Gli avvisi automatici partiranno al 70%, 85% e 95%.';
}
function demoDatabaseStorageStatus(){
  let bytes=0; try{ bytes=new Blob([JSON.stringify(state||{})]).size; }catch(_){ bytes=JSON.stringify(state||{}).length; }
  const percent=Math.round(bytes*10000/DATABASE_STORAGE_LIMIT_BYTES)/100;
  const tables=TABLES.map(t=>({table_name:t,total_bytes:JSON.stringify(state[t]||[]).length,estimated_rows:(state[t]||[]).length})).sort((a,b)=>b.total_bytes-a.total_bytes).slice(0,12);
  return {database_bytes:bytes,public_schema_bytes:bytes,limit_bytes:DATABASE_STORAGE_LIMIT_BYTES,limit_mb:500,used_mb:bytes/1048576,public_schema_mb:bytes/1048576,remaining_mb:Math.max(0,(DATABASE_STORAGE_LIMIT_BYTES-bytes)/1048576),percent,threshold:storageThresholdForPercent(percent),tables,checked_at:new Date().toISOString(),demo:true};
}
async function loadDatabaseStorageStatus(force=false){
  if(!isAdmin()||databaseStorageLoading) return databaseStorageStatus;
  if(!force&&databaseStorageStatus&&Date.now()-databaseStorageFetchedAt<3600000) return databaseStorageStatus;
  databaseStorageLoading=true;
  try{
    if(!HAS_SUPABASE){ databaseStorageStatus=demoDatabaseStorageStatus(); databaseStorageError=''; }
    else{
      const {data,error}=await sb.rpc('admin_database_storage_status',{p_limit_bytes:DATABASE_STORAGE_LIMIT_BYTES});
      if(error) throw error;
      databaseStorageStatus=data; databaseStorageError='';
    }
    databaseStorageFetchedAt=Date.now();
  }catch(err){
    databaseStorageError=/function|schema cache|PGRST202/i.test(err?.message||'')
      ? 'Monitoraggio memoria da attivare: esegui la migrazione Supabase 20261230_monitoraggio_memoria_database.sql.'
      : 'Controllo memoria non riuscito: '+(err?.message||err);
  }finally{
    databaseStorageLoading=false;
    if(profile&&isAdmin()&&['dashboard','backup'].includes(section)&&!isInteracting()) render();
  }
  return databaseStorageStatus;
}
async function refreshDatabaseStorage(){ await loadDatabaseStorageStatus(true); if(databaseStorageError) toast(databaseStorageError); else toast('Spazio database aggiornato: '+formatStoragePercent(databaseStorageStatus?.percent)+'.'); render(); }
function databaseStorageSection(detailed=false){
  if(!isAdmin()) return '';
  const st=databaseStorageStatus;
  if(!st){
    if(!detailed&&!databaseStorageError) return '';
    return `<section class="section storage-monitor"><div class="section-head"><div><span class="eyebrow">Memoria gestionale</span><h2>${databaseStorageError?'Controllo memoria da verificare':'Memoria database'}</h2><p class="muted">${databaseStorageError?esc(databaseStorageError)+' Tocca Controlla ora per riprovare.':'Controllo dello spazio in corso…'}</p></div><button onclick="refreshDatabaseStorage()">Controlla ora</button></div></section>`;
  }
  const percent=Math.max(0,Number(st.percent)||0), threshold=storageThresholdForPercent(percent);
  const cls=threshold>=95?'storage-critical':threshold>=85?'storage-danger':threshold>=70?'storage-warning':'storage-ok';
  const tables=Array.isArray(st.tables)?st.tables:[];
  const top=tables.slice(0,detailed?12:5);
  if(!detailed&&!threshold){
    return `<section class="section storage-monitor storage-ok storage-compact"><div class="section-head"><div><span class="eyebrow">Memoria gestionale · nessuna azione</span><h2>Spazio sotto controllo</h2><p class="muted">Usi ${formatStorageMb(st.used_mb)} su ${formatStorageMb(st.limit_mb)} (${formatStoragePercent(percent)}). Ti avviserò automaticamente al 70%.</p></div><button onclick="openDatabaseStorageDetails()">Dettagli memoria</button></div></section>`;
  }
  return `<section class="section storage-monitor ${cls}">
    <div class="section-head"><div><span class="eyebrow">Supabase gratuito · controllo giornaliero</span><h2>Memoria database</h2>
    <p class="muted"><strong>${formatStorageMb(st.used_mb)} su ${formatStorageMb(st.limit_mb)}</strong> di riferimento Free · restano circa ${formatStorageMb(st.remaining_mb)}</p></div>
    <div class="row"><button onclick="refreshDatabaseStorage()">Aggiorna</button>${detailed?'':`<button class="primary" onclick="openDatabaseStorageDetails()">Dettagli</button>`}</div></div>
    <div class="storage-meter" role="meter" aria-label="Memoria database utilizzata" aria-valuemin="0" aria-valuemax="100" aria-valuenow="${Math.min(100,Math.round(percent))}"><span style="width:${Math.min(100,percent)}%"></span><i style="left:70%" title="Avviso 70%"></i><i style="left:85%" title="Avviso 85%"></i><i style="left:95%" title="Avviso 95%"></i></div>
    <div class="storage-summary"><strong>${formatStoragePercent(percent)}</strong><span>${threshold?('Soglia '+threshold+'% superata'):'Sotto la soglia di avviso del 70%'}</span><span>Avvisi automatici: 70% · 85% · 95%</span></div>
    <p class="${threshold?'notice error':'muted'}">${esc(storageAdvice(threshold))}</p>
    ${top.length?`<div class="storage-tables">${top.map(t=>`<div><span>${esc(t.table_name)}</span><strong>${formatStorageMb(Number(t.total_bytes||0)/1048576)}</strong><small>${Number(t.estimated_rows||0).toLocaleString('it-IT')} righe stimate</small></div>`).join('')}</div>`:''}
    <p class="muted storage-note">Stima rispetto al riferimento Free di 500 MB: il limite reale dipende dal piano Supabase attivo. Il calcolo include tabelle, indici e schemi di sistema/auth; non include file Storage, banda o backup.${st.demo?' In demo è stimato dai dati locali.':''}</p>
  </section>`;
}
async function openDatabaseStorageDetails(){
  if(!isAdmin()) return;
  if(!databaseStorageStatus) await loadDatabaseStorageStatus(true);
  openModal('Spazio database Supabase',databaseStorageSection(true)+`<div class="notice"><strong>Come ti avviso:</strong> controllo automatico ogni giorno alle 08:00 Europe/Rome. Al 70%, 85% e 95% ricevi notifica in Dashboard, push e, ad app aperta, allarme con 2 sirene. Massimo un avviso per soglia al mese, così non ti riempio di notifiche.</div>`);
}


/* ---------- Home cliente stile iPhone ---------- */
function customerHomeIcon({icon,label,sub='',action,badge=0,club=false}){
  return `<button type="button" class="customer-home-icon" onclick="${action}" aria-label="${esc(label+(sub?': '+sub:''))}">
    <span class="customer-home-icon-art">${club?menjaClubLogo('club-logo club-logo-home-icon',''):navIcon(icon)}${badge?`<span class="badge customer-home-badge">${badge}</span>`:''}</span>
    <span class="customer-home-icon-label">${esc(label)}</span>${sub?`<span class="customer-home-icon-sub">${esc(sub)}</span>`:''}
  </button>`;
}
function goCustomerFidelityTarget(target=''){
  go('fidelity');
  if(!target) return;
  setTimeout(()=>document.getElementById(target)?.scrollIntoView({behavior:'smooth',block:'start'}),80);
}
function openCustomerPrices(){
  if(isAdmin()) return go('products');
  const customer=myCustomer();
  const products=sortedProducts(true);
  openModal('Basi e prezzi',`<div class="customer-price-list">
    <p class="notice"><strong>${customer?.type==='azienda'?'Prezzi aziende':'Prezzi privati'}:</strong> ${customer?.type==='azienda'?'ordine minimo 50 basi, consegna':'ordine minimo 2 basi, ritiro in sede'}. La Classica è sempre la prima. Condire e infornare a 220–250°C per 4–8 minuti.</p>
    ${products.length?products.map(product=>{const price=effectivePrice(customer,product);return `<article class="customer-price-card">
      <div>${navIcon('products')}<div><strong>${esc(product.name)}</strong><span>${esc(product.format||'Base precotta')}${product.weight_g?' · '+esc(product.weight_g)+' g':''}</span>${price.hasCustom?'<span class="pill green">Il tuo prezzo personalizzato</span>':''}</div></div>
      <div class="customer-price-value"><strong>${euro(price.unit)}${priceVatSuffix(customer)}</strong><span>a base</span></div>
    </article>`;}).join(''):emptyState('Catalogo in preparazione','Le basi disponibili appariranno qui appena attive.','','')}
    <div class="customer-modal-home-actions"><button type="button" onclick="closeModal();go('dashboard')">${navIcon('dashboard')}<span>Home</span></button><button type="button" class="primary big-btn customer-price-order" onclick="closeModal();go('new-order')">Ordina le basi</button></div>
  </div>`,{modalClass:'customer-prices-modal'});
  updatePushButtons();
}
function customerProfileField({name,label,value='',type='text',required=false,full=false,autocomplete='',inputmode='',maxlength=180,hint=''}){
  return `<label class="${full?'full':''}"><span>${esc(label)}${required?' *':''}</span><input name="${name}" type="${type}" value="${esc(value||'')}" ${required?'required':''} maxlength="${maxlength}" ${autocomplete?`autocomplete="${autocomplete}"`:''} ${inputmode?`inputmode="${inputmode}"`:''}>${hint?`<small class="muted">${esc(hint)}</small>`:''}</label>`;
}
function customerProfileReadonlyField(label,value,hint=''){
  return `<label class="customer-profile-readonly"><span>${esc(label)} 🔒</span><input type="text" value="${esc(value||'—')}" readonly aria-readonly="true" tabindex="-1">${hint?`<small class="muted">${esc(hint)}</small>`:''}</label>`;
}
function openCustomerProfile(){
  if(isAdmin()) return openMoreMenu();
  const customer=myCustomer()||{};
  const privateCustomer=isPrivateCustomer();
  const isBusiness=customer.type==='azienda'||profile.customer_type==='azienda';
  const club=privateCustomer?menjaClubCurrent(profile.customer_id):null;
  const clubStatus=privateCustomer?menjaClubEffectiveStatus(club):'';
  const fidelity=privateCustomer?fidelityProgress(profile.customer_id):null;
  const accountMail=accountEmail()||customer.email||'';
  const contactMail=customer.email||profile.contact_email||'';
  const birthDate=customer.birth_date||profile.birth_date||'';
  const editableFields=isBusiness?[
    customerProfileField({name:'name',label:'Ragione sociale',value:customer.name||profile.full_name,required:true,full:true,autocomplete:'organization',maxlength:160}),
    customerProfileField({name:'contact_name',label:'Referente',value:customer.contact_name||'',autocomplete:'name',maxlength:120}),
    customerProfileField({name:'phone',label:'Telefono',value:customer.phone||profile.phone,type:'tel',required:true,autocomplete:'tel',inputmode:'tel',maxlength:30,hint:'Esempio: 333 1234567 oppure +39 333 1234567.'}),
    customerProfileField({name:'address',label:'Indirizzo sede',value:customer.address||'',full:true,autocomplete:'street-address',maxlength:220}),
    customerProfileField({name:'delivery_address',label:'Indirizzo di consegna',value:customer.delivery_address||customer.address||'',full:true,autocomplete:'street-address',maxlength:220,hint:'Se vuoto, useremo l’indirizzo sede.'}),
    customerProfileField({name:'vat_number',label:'Partita IVA',value:customer.vat_number||'',maxlength:32,autocomplete:'off'}),
    customerProfileField({name:'fiscal_code',label:'Codice fiscale',value:customer.fiscal_code||'',maxlength:32,autocomplete:'off'}),
    customerProfileField({name:'sdi_code',label:'Codice SDI',value:customer.sdi_code||'',maxlength:16,autocomplete:'off'}),
    customerProfileField({name:'pec',label:'PEC',value:customer.pec||'',type:'email',maxlength:180,autocomplete:'email',inputmode:'email',hint:'La PEC aziendale è modificabile; l’email di accesso resta bloccata.'})
  ]:[
    customerProfileField({name:'name',label:'Nome e cognome',value:customer.name||profile.full_name,required:true,full:true,autocomplete:'name',maxlength:140}),
    customerProfileField({name:'phone',label:'Telefono',value:customer.phone||profile.phone,type:'tel',required:true,autocomplete:'tel',inputmode:'tel',maxlength:30,hint:'Esempio: 333 1234567 oppure +39 333 1234567.'}),
    customerProfileField({name:'address',label:'Indirizzo',value:customer.address||customer.delivery_address||'',full:true,autocomplete:'street-address',maxlength:220}),
    customerProfileField({name:'fiscal_code',label:'Codice fiscale (facoltativo)',value:customer.fiscal_code||'',maxlength:32,autocomplete:'off'})
  ];
  openModal('Il mio profilo',`<div class="customer-profile-sheet">
    <div class="customer-profile-head"><span class="avatar" aria-hidden="true">${esc(initials())}</span><div><strong>${esc(accountName())}</strong><span>${esc(accountRole())}</span>${accountMail?`<span class="account-email">${esc(accountMail)}</span>`:''}</div>${privateCustomer&&clubStatus==='active'?menjaClubLogo('club-logo club-logo-profile',''):''}</div>
    ${privateCustomer?`<div class="customer-profile-summary"><div><span>Punti Fidelity</span><strong>${fidelity.balance} punti</strong></div><div><span>Menja Club</span><strong>${clubStatus==='active'?'Attivo fino al '+esc(fmtDate(club.expires_at)):clubStatus==='requested'?'Richiesta in attesa':clubStatus==='expired'?'Scaduto':'Non attivo'}</strong></div></div>`:''}
    <form id="customerProfileForm" class="form-grid customer-profile-form" novalidate>
      <div class="notice full"><strong>Puoi modificare i tuoi dati.</strong> Email${isBusiness?'':' e data di nascita'} non sono modificabili da qui: per correggerle scrivici in chat. Tipo cliente, approvazione e prezzi personalizzati restano gestiti da Menja i Mut.</div>
      <div class="notice error full" id="customerProfileError" role="alert" hidden></div>
      ${customerProfileReadonlyField('Tipo cliente',accountRole(),'Non modificabile dal cliente.')}
      ${customerProfileReadonlyField('Email di accesso',accountMail,'Non modificabile dal cliente.')}
      ${contactMail&&contactMail.toLowerCase()!==accountMail.toLowerCase()?customerProfileReadonlyField('Email di contatto',contactMail,'Non modificabile dal cliente.'):''}
      ${!isBusiness?customerProfileReadonlyField('Data di nascita',birthDate?fmtDate(birthDate):'—','Non modificabile dal cliente: serve per Fidelity, Menja Club e buono compleanno.'):''}
      ${editableFields.join('')}
      <div class="full customer-profile-save-actions"><button type="submit" class="primary big-btn">Salva modifiche</button><button type="button" onclick="openCustomerProfile()">Annulla modifiche</button></div>
    </form>
    <div class="customer-profile-actions">
      <button type="button" onclick="closeModal();go('dashboard')">${navIcon('dashboard')}<span>Home · tutte le icone</span></button>
      <button type="button" onclick="closeModal();go('orders')">${navIcon('orders')}<span>I miei ordini</span></button>
      <button type="button" onclick="closeModal();go('chat')">${navIcon('chat')}<span>Chat con noi</span></button>
      <button type="button" onclick="closeModal();showNotifications()">${navIcon('notifications')}<span>Notifiche${unreadNotifications()?' ('+unreadNotifications()+')':''}</span></button>
      <button type="button" onclick="enableNotifications()">${navIcon('settings')}<span data-push-label>Attiva notifiche push</span></button>
    </div>
    ${logoutButton('logout-btn logout-btn-large')}
  </div>`,{modalClass:'customer-profile-modal'});
  updatePushButtons();
  const form=document.getElementById('customerProfileForm');
  if(form) form.onsubmit=saveCustomerProfile;
}
async function saveCustomerProfile(event){
  event.preventDefault();
  const form=event.currentTarget;
  const errorBox=document.getElementById('customerProfileError');
  const submit=form.querySelector('button[type="submit"]');
  const fail=message=>{ if(errorBox){errorBox.textContent=message;errorBox.hidden=false;errorBox.scrollIntoView({behavior:'smooth',block:'center'});} toast(message); };
  if(submit?.disabled) return;
  const customer=myCustomer();
  if(!customer) return fail('Scheda cliente non collegata: scrivici in chat per sistemarla.');
  const isBusiness=customer.type==='azienda';
  const raw=Object.fromEntries(new FormData(form));
  const clean=value=>String(value||'').trim().replace(/\s+/g,' ');
  const values={
    name:clean(raw.name), contact_name:isBusiness?clean(raw.contact_name):clean(raw.name),
    phone:clean(raw.phone), address:clean(raw.address),
    delivery_address:isBusiness?(clean(raw.delivery_address)||clean(raw.address)):clean(raw.address),
    vat_number:isBusiness?clean(raw.vat_number).toUpperCase():'',
    fiscal_code:clean(raw.fiscal_code).toUpperCase(),
    sdi_code:isBusiness?clean(raw.sdi_code).toUpperCase():'',
    pec:isBusiness?clean(raw.pec).toLowerCase():''
  };
  if(values.name.length<2) return fail(isBusiness?'Inserisci la ragione sociale.':'Inserisci nome e cognome.');
  if(!isValidCustomerPhone(values.phone)) return fail('Inserisci un numero di telefono valido. Esempio: 333 1234567 oppure +39 333 1234567.');
  if(values.vat_number&&!/^[A-Z0-9]{5,32}$/.test(values.vat_number)) return fail('Controlla la partita IVA: usa solo lettere e numeri, senza spazi.');
  if(values.fiscal_code&&!/^[A-Z0-9]{5,32}$/.test(values.fiscal_code)) return fail('Controlla il codice fiscale: usa solo lettere e numeri, senza spazi.');
  if(values.sdi_code&&!/^[A-Z0-9]{6,7}$/.test(values.sdi_code)) return fail('Il codice SDI deve avere 6 o 7 caratteri, solo lettere e numeri.');
  if(values.pec&&!isValidCustomerEmail(values.pec)) return fail('Inserisci un indirizzo PEC valido oppure lascia il campo vuoto.');
  const originalText=submit?.textContent;
  if(submit){submit.disabled=true;submit.textContent='Salvataggio…';}
  if(errorBox) errorBox.hidden=true;
  try{
    if(HAS_SUPABASE){
      const {data,error}=await sb.rpc('update_my_customer_profile',{
        p_name:values.name,p_contact_name:values.contact_name||null,p_phone:values.phone,
        p_address:values.address||null,p_delivery_address:values.delivery_address||null,
        p_vat_number:values.vat_number||null,p_fiscal_code:values.fiscal_code||null,
        p_sdi_code:values.sdi_code||null,p_pec:values.pec||null
      });
      if(error){
        if(/update_my_customer_profile|function.*does not exist|schema cache/i.test(error.message||'')) throw new Error('Aggiornamento profilo non ancora attivo sul database: avvisa Menja i Mut.');
        throw error;
      }
      await loadData();
      toast(data?.changed?'Profilo aggiornato. Menja i Mut ha ricevuto la notifica.':'Nessuna modifica da salvare.');
    }else{
      const before={...customer};
      Object.assign(customer,values);
      Object.assign(profile,{full_name:values.name,phone:values.phone,delivery_address:values.delivery_address,vat_number:values.vat_number});
      const changed=['name','contact_name','phone','address','delivery_address','vat_number','fiscal_code','sdi_code','pec'].filter(key=>String(before[key]||'')!==String(values[key]||''));
      if(changed.length) state.notifications.push({id:uid(),recipient_role:'admin',recipient_customer_id:customer.id,title:'Profilo cliente aggiornato',body:values.name+' ha aggiornato: '+changed.join(', ')+'.',link_section:'customers',created_at:new Date().toISOString(),read_at:null});
      saveDemo();
      toast(changed.length?'Profilo aggiornato. Menja i Mut ha ricevuto la notifica.':'Nessuna modifica da salvare.');
    }
    render();
    openCustomerProfile();
  }catch(err){
    fail(friendlyError(err));
    if(submit){submit.disabled=false;submit.textContent=originalText||'Salva modifiche';}
  }
}

async function refreshDashboardNow(){
  if(dashboardRefreshing) return; dashboardRefreshing=true; render();
  try{ await loadData(); toast('Dashboard aggiornata.'); }
  catch(e){ toast(friendlyError(e)); }
  finally{ dashboardRefreshing=false; render(); }
}
function clearOrderFilters(){ filters.orders=''; filters.orderStatus='tutti'; filters.orderPayment='tutti'; void refreshOrdersPage(true); render(); }
function viewDashboard(){
  const orders=visibleOrders(isAdmin()?state.orders:state.orders.filter(o=>o.customer_id===profile.customer_id));
  const revenue=dashboardAggregates?Number(dashboardAggregates.revenue_valid||0):orders.filter(o=>o.status!=='annullato').reduce((a,o)=>a+Number(o.total||0),0);
  const bases=dashboardAggregates&&isAdmin()?Number(dashboardAggregates.bases_stock||0):state.lots.filter(l=>l.status==='in_magazzino'&&l.expiry_date>=todayISO()).reduce((a,l)=>a+Number(l.quantity_available||0),0);
  const low=state.ingredients.filter(i=>state.ingredient_lots.filter(l=>l.ingredient_id===i.id).reduce((a,l)=>a+Number(l.quantity_available||0),0)<=Number(i.min_stock||0));
  const lowCount=dashboardAggregates&&isAdmin()?Number(dashboardAggregates.low_ingredients||0):low.length;
  const paymentSummary=dashboardAggregates
    ? {paid:Number(dashboardAggregates.collected||0),residual:Number(dashboardAggregates.unpaid_residual||0),openCount:Number(dashboardAggregates.unpaid_open_count||0)}
    : paymentSummaryForOrders(orders);
  const statsPaid=paymentSummary.paid;
  const ordersTotal=dashboardAggregates?Number(dashboardAggregates.orders_valid??dashboardAggregates.orders_total??orders.length):orders.length;
  const ordersOpen=dashboardAggregates?Number(dashboardAggregates.orders_open||0):orders.filter(o=>['nuovo','confermato','in_produzione','pronto'].includes(o.status)).length;
  const ordersNew=dashboardAggregates&&dashboardAggregates.orders_new!==undefined?Number(dashboardAggregates.orders_new||0):orders.filter(o=>o.status==='nuovo').length;
  if(!isAdmin()){
    const customer=myCustomer(); const privateCustomer=isPrivateCustomer();
    const firstName=String(profile.full_name||customer?.name||'').trim().split(/\s+/)[0]||'';
    const open=orders.filter(o=>['nuovo','confermato','in_produzione','pronto'].includes(o.status));
    const openCount=dashboardAggregates?Number(dashboardAggregates.orders_open||0):open.length;
    const latest=[...orders].sort((a,b)=>new Date(b.created_at)-new Date(a.created_at))[0];
    const fidelity=privateCustomer?fidelityProgress(profile.customer_id):null;
    const club=privateCustomer?menjaClubCurrent(profile.customer_id):null;
    const clubStatus=privateCustomer?menjaClubEffectiveStatus(club):'';
    const availableVouchers=privateCustomer?menjaClubVouchers(profile.customer_id).filter(v=>menjaClubVoucherStatus(v)==='available').length:0;
    const heroProduct=mainProduct(); const heroPrice=effectivePrice(customer,heroProduct);
    const hour=new Date().getHours(); const greeting=hour<12?'Buongiorno':hour<18?'Buon pomeriggio':'Buonasera';
    const unpaidSummary=dashboardAggregates?{residual:Number(dashboardAggregates.unpaid_residual||0),openCount:Number(dashboardAggregates.unpaid_open_count||0)}:paymentSummaryForOrders(orders,profile.customer_id);
    const deliveries=state.deliveries.filter(d=>d.customer_id===profile.customer_id&&!d.hidden_at&&!cancelledOrderIds.has(d.order_id)&&!['consegnata','ritirata','fallita'].includes(d.status));
    const nextDelivery=[...deliveries].sort((a,b)=>String(a.scheduled_date||'9999').localeCompare(String(b.scheduled_date||'9999')))[0];
    const clubLabel=clubStatus==='active'?'Club attivo':clubStatus==='requested'?'Club richiesto':clubStatus==='expired'?'Club scaduto':'Menja Club';
    const clubSub=clubStatus==='active'?(availableVouchers?availableVouchers+' buoni disponibili':'fino al '+fmtDate(club.expires_at)):clubStatus==='requested'?'in attesa di attivazione':clubStatus==='expired'?'da rinnovare':'vantaggi privati';
    const icons=[
      customerHomeIcon({icon:'new-order',label:'Ordina basi',sub:customer?.type==='azienda'?'minimo 50':'minimo 2',action:"go('new-order')"}),
      customerHomeIcon({icon:'orders',label:'I miei ordini',sub:openCount?openCount+' in corso':'storico completo',action:"go('orders')",badge:openCount}),
      customerHomeIcon({icon:'deliveries',label:customer?.type==='azienda'?'Consegne':'Ritiri',sub:nextDelivery?fmtDate(nextDelivery.scheduled_date):'date e documenti',action:"go('deliveries')"}),
      customerHomeIcon({icon:'invoices',label:'Fatture',sub:unpaidSummary.residual>0?euro(unpaidSummary.residual)+' da pagare':'pagamenti',action:"go('invoices')"}),
      ...(privateCustomer?[
        customerHomeIcon({icon:'fidelity',label:'Punti Fidelity',sub:fidelity.balance+' punti',action:"goCustomerFidelityTarget()"}),
        customerHomeIcon({label:'Menja Club',sub:clubSub,action:"goCustomerFidelityTarget('menja-club-home-target')",club:true}),
        ...(clubStatus==='active'?[customerHomeIcon({icon:'inspiration',label:'Ispirazione',sub:'ricette da copiare',action:"goCustomerFidelityTarget('club-inspiration-home-target')"})]:[])
      ]:[]),
      customerHomeIcon({icon:'chat',label:'Chat',sub:'scrivici subito',action:"go('chat')",badge:unreadChat()}),
      customerHomeIcon({icon:'prices',label:'Basi e prezzi',sub:euro(heroPrice.unit)+(customer?.type==='azienda'?' + IVA':''),action:'openCustomerPrices()'}),
      customerHomeIcon({icon:'profile',label:'Profilo',sub:'dati account',action:'openCustomerProfile()'}),
      customerHomeIcon({icon:'notifications',label:'Notifiche',sub:unreadNotifications()?unreadNotifications()+' nuove':'avvisi e novità',action:'showNotifications()',badge:unreadNotifications()}),
      customerHomeIcon({icon:'share-app',label:'Condividi app',sub:'invita gli amici',action:"go('share-app')"}),
      customerHomeIcon({icon:'refresh',label:'Aggiorna',sub:'dati in tempo reale',action:'refreshDashboardNow()'})
    ].join('');
    return `<div class="customer-iphone-home">
    <section class="customer-home-widgets" aria-label="Le cose principali del tuo account">
      <div class="customer-home-account">
        <button type="button" class="customer-home-person" onclick="openCustomerProfile()" aria-label="Apri il mio profilo">
          <span class="avatar" aria-hidden="true">${esc(initials())}</span>
          <span class="customer-home-person-copy"><small>${greeting}${firstName?', '+esc(firstName):''}</small><strong>${esc(accountName())}</strong><span>${esc(accountRole())}${privateCustomer&&clubStatus==='active'?' · Menja Club attivo':''}</span></span>
          <span class="card-chevron" aria-hidden="true">›</span>
        </button>
        <img class="customer-home-logo" src="assets/logo-originale.jpg" alt="Logo originale Menja i Mut">
      </div>
      <div class="customer-home-summary">
        ${privateCustomer?`<button type="button" class="customer-summary-widget is-points" onclick="goCustomerFidelityTarget()" aria-label="Apri punti Fidelity">
          <span class="customer-summary-label">Punti Fidelity</span><strong>${fidelity.balance}</strong>
          <span>${fidelity.rewardAvailable?'Premio disponibile':fidelity.missing+' punti al premio'}</span>
          <span class="customer-home-progress" aria-hidden="true"><span style="width:${fidelity.pct}%"></span></span>
        </button>
        <button type="button" class="customer-summary-widget is-club" onclick="goCustomerFidelityTarget('menja-club-home-target')" aria-label="Apri Menja Club">
          ${menjaClubLogo('club-logo club-logo-summary','')}<span class="customer-summary-label">${clubLabel}</span><strong>${clubStatus==='active'?'Attivo':clubStatus==='requested'?'Richiesto':clubStatus==='expired'?'Scaduto':'Scopri'}</strong><span>${esc(clubSub)}</span>
        </button>`:`<button type="button" class="customer-summary-widget is-price" onclick="openCustomerPrices()" aria-label="Apri basi e prezzi">
          <span class="customer-summary-label">Classica · il tuo prezzo</span><strong>${euro(heroPrice.unit)} + IVA</strong><span>minimo 50 basi · consegna</span>
        </button>
        <button type="button" class="customer-summary-widget is-delivery" onclick="go('deliveries')" aria-label="Apri consegne">
          <span class="customer-summary-label">Prossima consegna</span><strong>${nextDelivery?fmtDate(nextDelivery.scheduled_date):'Nessuna'}</strong><span>${deliveries.length?deliveries.length+' appuntamenti aperti':'date e documenti'}</span>
        </button>`}
        <button type="button" class="customer-summary-widget is-orders" onclick="goOrdersFiltered('aperti')" aria-label="Apri ordini in corso">
          <span class="customer-summary-label">Ordini in corso</span><strong>${openCount}</strong><span>${latest?'ultimo: '+esc(String(latest.status||'').replaceAll('_',' ')):'nessun ordine ancora'}</span>
        </button>
        <button type="button" class="customer-summary-widget is-balance" onclick="go('invoices')" aria-label="Apri fatture e pagamenti">
          <span class="customer-summary-label">Da pagare</span><strong>${euro(unpaidSummary.residual)}</strong><span>${unpaidSummary.openCount?unpaidSummary.openCount+' ordini da saldare':'saldo in regola'}</span>
        </button>
      </div>
    </section>
    <section class="customer-home-apps" aria-label="Accesso immediato alle funzioni">
      <div class="customer-home-apps-head"><div><span class="eyebrow">Tocca un’icona</span><h2>Tutto subito, senza cercare</h2></div>${unreadNotifications()?`<button type="button" class="pill" onclick="showNotifications()">${unreadNotifications()} notifiche nuove</button>`:''}</div>
      <div class="customer-home-icon-grid">${icons}</div>
    </section>
    <section class="section customer-home-latest"><div class="section-head"><div><span class="eyebrow">Sempre sotto controllo</span><h2>${latest?'Il tuo ultimo ordine':'Inizia da qui'}</h2></div><button class="primary" onclick="go('${latest?'orders':'new-order'}')">${latest?'Tutti gli ordini':'Nuovo ordine'}</button></div>
    ${latest?customerOrderCards([latest]):emptyState('La tua prima pizza comincia qui','Ordina le basi precotte Menja i Mut e segui qui preparazione e ritiro o consegna.','Ordina ora','new-order')}</section>
    </div>`;
  }
  return `<section class="admin-mobile-hero"><span class="eyebrow">Menja i Mut · Pizza Lab</span><h2>${new Date().getHours()<12?'Buongiorno':new Date().getHours()<18?'Buon pomeriggio':'Buonasera'}, ${esc(String(accountName()).trim().split(/\s+/)[0]||'Massimo')}</h2><p class="hero-summary"><button type="button" onclick="goOrdersFiltered('nuovo')">${ordersNew} nuovi ordini <span aria-hidden="true">›</span></button><span aria-hidden="true">·</span><button type="button" onclick="go('chat')">${unreadChat()} messaggi da leggere <span aria-hidden="true">›</span></button><span aria-hidden="true">·</span><button type="button" onclick="openDashboardAlerts()">${dashboardActiveAlertCount()} cose da fare <span aria-hidden="true">›</span></button></p><div class="hero-actions"><button class="primary big-btn" onclick="go('orders')">Gestisci ordini</button><button class="glass-btn big-btn" onclick="go('production')">Produzione</button><button class="glass-btn big-btn" ${dashboardRefreshing?'disabled':''} onclick="refreshDashboardNow()">${dashboardRefreshing?'Aggiorno…':'↻ Aggiorna'}</button></div>${dashboardUpdatedAt?`<p class="muted" style="margin:8px 0 0">Aggiornata alle ${fmtTime(new Date(dashboardUpdatedAt).toISOString())}</p>`:''}</section><div class="quick-actions admin-quick" aria-label="Azioni rapide amministratore"><button onclick="go('production')">${navIcon('production')}<span><strong>Nuova produzione</strong><small>Lotti e ingredienti</small></span></button><button onclick="go('ingredients')">${navIcon('ingredients')}<span><strong>Ingredienti</strong><small>Giacenze e scadenze</small></span></button><button onclick="go('chat')">${navIcon('chat')}<span><strong>Messaggi</strong><small>Chat clienti</small></span>${unreadChat()?`<span class="badge">${unreadChat()}</span>`:''}</button><button onclick="go('haccp')">${navIcon('haccp')}<span><strong>HACCP</strong><small>Controlli di oggi</small></span></button><button onclick="go('share-app')">${navIcon('share-app')}<span><strong>Condividi app</strong><small>Link e QR per gli amici</small></span></button></div><div class="grid kpi-grid">
    ${clickableCard({icon:'orders',title:'Ordini',value:ordersTotal,sub:ordersOpen+' da gestire · tocca per aprire',action:"goOrdersFiltered('aperti')",label:'Apri ordini e storico',cls:'kpi-card'})}
    ${clickableCard({icon:'invoices',title:'Valore ordini',value:euro(revenue),sub:'storico ordini · tocca per statistiche',action:"go('stats')",label:'Apri statistiche e fatturato',cls:'kpi-card'})}
    ${clickableCard({icon:'invoices',title:'Incassato',value:euro(statsPaid),sub:'pagamenti registrati · tocca per ordini pagati',action:"goOrdersPaymentFiltered('pagato')",label:'Apri ordini pagati',cls:'kpi-card'})}
    ${clickableCard({icon:'invoices',title:'Da incassare',value:euro(paymentSummary.residual),sub:paymentSummary.openCount+' ordini da saldare · tocca per gestirli',action:"goOrdersPaymentFiltered('da_pagare')",label:'Apri ordini da pagare',cls:'kpi-card '+(paymentSummary.residual>0?'alert-kpi':'ok-kpi')})}
    ${clickableCard({icon:'warehouse',title:'Basi in magazzino',value:bases,sub:state.lots.filter(l=>l.status==='in_magazzino'&&Number(l.quantity_available)>0&&l.expiry_date>=todayISO()).length+' lotti non scaduti con basi · tocca per magazzino',action:"go('warehouse')",label:'Apri magazzino basi',cls:'kpi-card'})}
    ${clickableCard({icon:'notifications',title:'Cose da fare',value:dashboardActiveAlertCount(),sub:dashboardActiveAlertCount()?dashboardAlertSummary():'nessuna azione urgente · '+unreadNotifications()+' notifiche non lette',action:'openDashboardAlerts()',label:'Apri elenco cose da fare',cls:'kpi-card '+(dashboardActiveAlertCount()?'alert-kpi':'ok-kpi')})}
    ${clickableCard({icon:'chat',title:'Messaggi non letti',value:unreadChat(),sub:unreadChat()?'clienti in attesa di risposta · tocca per chat':'nessun messaggio da leggere · tocca per chat',action:"go('chat')",label:'Apri chat clienti',cls:'kpi-card '+(unreadChat()?'alert-kpi':'ok-kpi')})}
  </div>
  ${dashboardAlerts()}${birthdaysTodaySection()}${tomorrowOrdersSection()}${databaseStorageSection()}<section class="section"><div class="section-head"><div><h2>Ultimi ordini</h2><p class="muted">Gli ordini annullati spariscono automaticamente.</p></div><button onclick="go('orders')">Vedi tutti gli ordini</button></div>
  ${orders.length?ordersTable(orders.slice(0,8)):emptyState('Nessun ordine','Quando arriverà un ordine lo vedrai qui e in Cose da fare.','Apri ordini','orders')}</section>`;
}

/* ---------- Condividi app ---------- */
const APP_SHARE_URL='https://menja-i-mut-pizza-lab.pages.dev/';
const APP_SHARE_TITLE='Menja i Mut — Pizza Lab';
function appShareInvite(){
  return 'Ciao! Ti invito a provare Menja i Mut — Pizza Lab: basi pizza precotte artigianali, pronte da condire e infornare a casa in 4–8 minuti. Apri l’app, registrati e ordina le tue basi: '+APP_SHARE_URL;
}
function viewShareApp(){
  const invite=appShareInvite();
  const whatsapp='https://wa.me/?text='+encodeURIComponent(invite);
  const email='mailto:?subject='+encodeURIComponent('Prova Menja i Mut — Pizza Lab')+'&body='+encodeURIComponent(invite);
  return `<section class="share-app-page" aria-labelledby="share-app-title">
    <div class="share-app-hero">
      <div class="share-app-hero-copy">
        <span class="eyebrow">Invita chi vuoi</span>
        <h2 id="share-app-title">Condividi app con gli amici</h2>
        <p>Mostra il QR, copia il link oppure invia subito l’invito. Chi lo riceve apre Menja i Mut e può registrarsi.</p>
        <div class="share-app-primary-actions">
          <button type="button" class="primary big-btn" onclick="shareAppNow()">${navIcon('share-app')}<span>Condividi ora</span></button>
          <button type="button" class="big-btn" onclick="copyAppShareLink()"><span>Copia link</span></button>
        </div>
      </div>
      <img src="assets/logo-originale.jpg" alt="Logo originale Menja i Mut">
    </div>

    <div class="share-app-grid">
      <article class="share-app-card share-app-qr-card">
        <span class="eyebrow">Inquadra e apri</span>
        <h3>QR dell’app</h3>
        <div class="share-app-qr-frame">${qrSvg(APP_SHARE_URL,280,'Codice QR per aprire Menja i Mut')}</div>
        <strong>Menja i Mut — Pizza Lab</strong>
        <span>La base è pronta. Tu pensa solo a mangiare.</span>
        <div class="share-app-card-actions">
          <button type="button" class="primary" onclick="downloadAppShareQr()">Scarica QR</button>
          <button type="button" onclick="printAppShareQr()">Stampa QR</button>
        </div>
      </article>

      <article class="share-app-card share-app-link-card">
        <span class="eyebrow">Link diretto</span>
        <h3>Invia il collegamento</h3>
        <label class="share-app-field"><span>Link app</span>
          <input id="appShareLink" type="url" readonly value="${APP_SHARE_URL}" onclick="this.select()" aria-label="Link diretto all’app Menja i Mut">
        </label>
        <div class="share-app-action-grid">
          <button type="button" class="primary" onclick="copyAppShareLink()">Copia link</button>
          <a class="button-link share-whatsapp" href="${whatsapp}" target="_blank" rel="noopener noreferrer">WhatsApp</a>
          <a class="button-link" href="${email}">Email</a>
          <button type="button" onclick="shareAppNow()">Altre app</button>
        </div>
        <label class="share-app-field share-app-invite-field"><span>Testo invito pronto</span>
          <textarea id="appShareInvite" rows="6" readonly onclick="this.select()">${esc(invite)}</textarea>
        </label>
        <button type="button" class="big-btn share-app-copy-invite" onclick="copyAppShareInvite()">Copia invito completo</button>
        <p class="muted">Il QR e il link portano sempre all’indirizzo ufficiale dell’app. Non contengono dati personali.</p>
      </article>
    </div>
  </section>`;
}
async function copyShareText(text,successMessage){
  try{
    if(navigator.clipboard?.writeText){
      await navigator.clipboard.writeText(text);
    }else{
      const field=document.createElement('textarea');
      field.value=text; field.setAttribute('readonly','');
      field.style.position='fixed'; field.style.opacity='0';
      document.body.appendChild(field); field.select();
      const copied=document.execCommand('copy');
      field.remove();
      if(!copied) throw new Error('Copia non riuscita');
    }
    toast(successMessage);
    return true;
  }catch(_){
    toast('Copia non riuscita: tieni premuto sul testo e copialo manualmente.');
    return false;
  }
}
function copyAppShareLink(){ return copyShareText(APP_SHARE_URL,'Link app copiato. Ora puoi incollarlo dove vuoi.'); }
function copyAppShareInvite(){ return copyShareText(appShareInvite(),'Invito copiato. Ora puoi incollarlo dove vuoi.'); }
async function shareAppNow(){
  const data={title:APP_SHARE_TITLE,text:appShareInvite(),url:APP_SHARE_URL};
  if(navigator.share){
    try{ await navigator.share(data); return; }
    catch(err){ if(err?.name==='AbortError') return; }
  }
  await copyAppShareInvite();
}
function downloadAppShareQr(){
  try{
    const matrix=qrMatrix(APP_SHARE_URL), quiet=4, modules=matrix.length+quiet*2, scale=32;
    const canvas=document.createElement('canvas');
    canvas.width=modules*scale; canvas.height=modules*scale;
    const ctx=canvas.getContext('2d');
    ctx.fillStyle='#ffffff'; ctx.fillRect(0,0,canvas.width,canvas.height);
    ctx.fillStyle='#000000';
    matrix.forEach((row,y)=>row.forEach((value,x)=>{
      if(value) ctx.fillRect((x+quiet)*scale,(y+quiet)*scale,scale,scale);
    }));
    const link=document.createElement('a');
    link.download='qr-menja-i-mut-app.png';
    link.href=canvas.toDataURL('image/png');
    document.body.appendChild(link); link.click(); link.remove();
    toast('QR scaricato: puoi inviarlo o stamparlo.');
  }catch(_){ toast('Download QR non riuscito su questo dispositivo.'); }
}
function printAppShareQr(){
  const w=window.open('','_blank');
  if(!w) return toast('Consenti le finestre pop-up per stampare il QR.');
  const logo=location.origin+location.pathname.replace(/[^/]*$/,'')+'assets/logo-originale.jpg';
  w.document.write(`<!doctype html><html lang="it"><head><meta charset="utf-8"><title>QR Menja i Mut</title><style>
    *{box-sizing:border-box}body{font-family:Arial,sans-serif;color:#17130c;margin:0;padding:32px;background:#fff;text-align:center}
    .poster{max-width:620px;margin:auto;border:4px solid #c9a24b;border-radius:32px;padding:34px 28px;background:linear-gradient(160deg,#fffaf0,#fff)}
    img{width:190px;height:120px;object-fit:contain;background:#000;border-radius:18px}h1{font-size:38px;margin:18px 0 6px}
    .claim{font-size:21px;font-weight:700;margin:0 0 24px}.qr{display:inline-block;padding:16px;background:#fff;border:2px solid #17130c;border-radius:22px}
    .qr svg{display:block;width:min(72vw,390px);height:auto}.link{font-size:18px;font-weight:700;overflow-wrap:anywhere;margin:22px 0 8px}
    .invite{font-size:16px;line-height:1.45;margin:12px auto 0;max-width:520px}button{margin-top:24px;padding:12px 22px;font-size:17px;font-weight:700}
    @media print{body{padding:0}button{display:none}.poster{border-width:3px}}
  </style></head><body><main class="poster"><img src="${logo}" alt="Logo Menja i Mut">
  <h1>Menja i Mut — Pizza Lab</h1><p class="claim">La base è pronta. Tu pensa solo a mangiare.</p>
  <div class="qr">${qrSvg(APP_SHARE_URL,390,'Codice QR per aprire Menja i Mut')}</div>
  <p class="link">${APP_SHARE_URL}</p><p class="invite">Inquadra il QR, registrati e ordina le tue basi pizza precotte artigianali.</p>
  <button onclick="print()">Stampa / salva PDF</button></main></body></html>`);
  w.document.close();
}

function go(s){ closeSidebar(); section=s; if(location.hash!=='#'+s) history.pushState(null,'','#'+s); render(); window.scrollTo(0,0); if(HAS_SUPABASE&&profile?.approved&&(s==='dashboard'||s==='orders')&&Date.now()-dashboardUpdatedAt>10000){ void loadData().then(()=>{ if(section===s&&!isInteracting()) render(); if(s==='orders') void refreshOrdersPage(true); }).catch(()=>{}); } }
function goOrdersFiltered(status='tutti',query='',payment='tutti'){ filters.orderStatus=normalizeOrderStatusFilter(status); filters.orders=query; filters.orderPayment=payment; go('orders'); void refreshOrdersPage(true); }
function goOrdersPaymentFiltered(payment='da_pagare'){ goOrdersFiltered('tutti','',payment); }
function goTodayOrders(){ goOrdersFiltered('tutti',todayISO()); }
function clickableCard({icon='',title,value,sub='',action,label='',cls='',severity='',actionText=''}){
  const aria=label||`Apri ${title}`;
  return `<button type="button" class="card clickable-card ${esc(cls)} ${severity?'alert-severity-'+esc(severity):''}" onclick="${action}" aria-label="${esc(aria)}">${icon?navIcon(icon):''}<span class="clickable-card-body"><span class="clickable-card-title">${esc(title)}</span><span class="kpi">${esc(value)}</span>${sub?`<span class="muted clickable-card-sub">${esc(sub)}</span>`:''}${actionText?`<span class="clickable-card-action">${esc(actionText)} <span aria-hidden="true">›</span></span>`:''}</span><span class="card-chevron" aria-hidden="true">›</span></button>`;
}
async function openNotificationById(id,sectionName){
  const n=state.notifications.find(x=>x.id===id);
  if(n&&!n.read_at){
    n.read_at=new Date().toISOString();
    if(dashboardAggregates) dashboardAggregates.unread_notifications=Math.max(0,Number(dashboardAggregates.unread_notifications||0)-1);
    try{ await dbUpdate('notifications',id,{read_at:n.read_at}); }catch(_){}
  }
  openNotificationSection(sectionName);
}
async function markAllNotificationsRead(){
  const rows=visibleNotifications().filter(n=>!n.read_at&&(isAdmin()?n.recipient_role==='admin':n.recipient_role==='cliente'&&n.recipient_customer_id===profile.customer_id));
  const now=new Date().toISOString(); rows.forEach(n=>n.read_at=now);
  if(dashboardAggregates) dashboardAggregates.unread_notifications=Math.max(0,Number(dashboardAggregates.unread_notifications||0)-rows.length);
  await Promise.all(rows.map(n=>dbUpdate('notifications',n.id,{read_at:now}).catch(()=>null)));
  updateBadges(); showNotifications(); toast(rows.length?'Notifiche segnate come lette.':'Nessuna notifica da leggere.');
}
function openNotificationSection(sectionName){
  stopAdminAlarm(true);
  const allowed=isAdmin()
    ? ['dashboard','approvals','customers','products','orders','new-order','production','lots','ingredients','suppliers','purchase-orders','warehouse','deliveries','invoices','haccp','fidelity','chat','stats','backup']
    : ['dashboard','new-order','orders','deliveries','invoices','fidelity','chat'];
  closeModal(); go(allowed.includes(sectionName)?sectionName:'dashboard');
}

function orderReminderSettings(){ const r=(state.order_reminder_settings||[])[0]||{}; return {id:1,enabled:r.enabled!==false,reminder_time:String(r.reminder_time||'18:00').slice(0,5),timezone:r.timezone||'Europe/Rome'}; }
function tomorrowISO(){ return addDaysISO(todayISO(),1); }
function tomorrowOrders(){ const d=tomorrowISO(); return visibleOrders().filter(o=>o.requested_date===d&&!['annullato','consegnato','ritirato'].includes(o.status)).sort((a,b)=>String(a.created_at).localeCompare(String(b.created_at))); }
function goTomorrowOrders(){ goOrdersFiltered('tutti',tomorrowISO()); }
function orderReminderSettingsForm(){
  const r=orderReminderSettings();
  genericForm('Promemoria ordini di domani',[
    {name:'enabled',label:'Avviso giorno prima',type:'select',options:[{value:'true',label:'Attivo'},{value:'false',label:'Disattivato'}]},
    {name:'reminder_time',label:'Orario avviso (Europe/Rome)',type:'time',required:true}
  ],{enabled:String(r.enabled),reminder_time:r.reminder_time},async v=>{
    if(!/^\d{2}:\d{2}$/.test(v.reminder_time)) throw new Error('Scegli un orario valido.');
    const row={id:1,enabled:v.enabled==='true',reminder_time:v.reminder_time,timezone:'Europe/Rome',updated_at:new Date().toISOString(),updated_by:profile.id};
    if(HAS_SUPABASE){
      const {error}=await sb.from('order_reminder_settings').upsert(row);
      if(error) throw new Error(/order_reminder_settings|schema cache|does not exist/i.test(error.message||'')?'Esegui prima la migrazione Supabase 20261227_promemoria_ordini_domani.sql.':error.message);
      await loadData();
    } else { state.order_reminder_settings=[row]; saveDemo(); }
    toast(row.enabled?`Promemoria attivo: avviso alle ${row.reminder_time} del giorno prima.`:'Promemoria ordini disattivato.');
  });
}
function tomorrowOrdersSection(){
  if(!isAdmin()) return '';
  const rows=tomorrowOrders(), r=orderReminderSettings(), d=tomorrowISO();
  if(!rows.length&&!orderReminderMigrationMissing) return '';
  const bases=rows.reduce((a,o)=>a+state.order_items.filter(i=>i.order_id===o.id).reduce((x,i)=>x+Number(i.quantity||0),0),0);
  return `<section class="section tomorrow-orders"><div class="section-head"><div><span class="eyebrow">Promemoria automatico</span><h2>Ordini di domani da preparare</h2><p class="muted">${fmtDateLong(d)} · ${r.enabled?'avviso alle '+esc(r.reminder_time):'promemoria disattivato'} · solo amministratore</p></div><div class="row"><button onclick="orderReminderSettingsForm()">Impostazioni promemoria</button><button class="primary" onclick="goTomorrowOrders()">Apri ordini domani</button></div></div>
  ${orderReminderMigrationMissing?'<div class="notice error">Per attivare notifica e push automatiche esegui la migrazione Supabase <code>20261227_promemoria_ordini_domani.sql</code>.</div>':''}
  ${rows.length?`<div class="grid">${rows.map(o=>{const qty=state.order_items.filter(i=>i.order_id===o.id).reduce((a,i)=>a+Number(i.quantity||0),0);return clickableCard({icon:'deliveries',title:customerName(o.customer_id),value:qty+' basi',sub:(o.fulfillment==='consegna'?'Consegna':'Ritiro')+' domani · '+euro(o.total)+' · '+String(o.status).replaceAll('_',' '),action:"goTomorrowOrders()",label:'Apri ordine di domani di '+customerName(o.customer_id),cls:'alert-card'});}).join('')}</div><p class="muted">Totale domani: <strong>${rows.length} ordini · ${bases} basi</strong>.</p>`:'<div class="empty">Nessun ordine per domani: nessuna preparazione necessaria.</div>'}</section>`;
}

/* ---------- Compleanni: solo Menja Club attivi ---------- */
function romeTodayISO(){
  try{
    const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'Europe/Rome',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date());
    const v=Object.fromEntries(parts.map(x=>[x.type,x.value]));
    return `${v.year}-${v.month}-${v.day}`;
  }catch(_){ return todayISO(); }
}
function birthdayInYearISO(birthDate,year){
  if(!/^\d{4}-\d{2}-\d{2}$/.test(birthDate||'')) return null;
  const [,m,d]=birthDate.split('-').map(Number);
  const leap=(year%4===0&&year%100!==0)||year%400===0;
  const day=(m===2&&d===29&&!leap)?28:d;
  return `${year}-${String(m).padStart(2,'0')}-${String(day).padStart(2,'0')}`;
}
function birthdayAge(customer,dateISO=romeTodayISO()){
  if(!customer?.birth_date) return null;
  const age=Number(dateISO.slice(0,4))-Number(customer.birth_date.slice(0,4));
  return age>=0&&age<=120?age:null;
}
function birthdayVoucherInfo(customer,dateISO=romeTodayISO()){
  const membership=menjaClubCurrent(customer.id);
  const status=menjaClubEffectiveStatus(membership);
  if(customer.type!=='privato'||status!=='active') return {eligible:false,membership,status,voucher:null,state:'non_spetta',text:'Menja Club non attivo: compleanno e buono non spettano'};
  const voucher=menjaClubVouchers(customer.id).find(v=>v.membership_id===membership.id&&v.type==='birthday')||null;
  if(!voucher) return {eligible:true,membership,status,voucher:null,state:'da_creare',text:'Menja Club attivo · buono compleanno verrà creato/verificato'};
  if(voucher.status==='used') return {eligible:true,membership,status,voucher,state:'usato',text:'Menja Club attivo · buono compleanno già usato'};
  if(voucher.status==='cancelled'||(voucher.expires_at&&voucher.expires_at<dateISO)) return {eligible:true,membership,status,voucher,state:'scaduto',text:'Menja Club attivo · buono compleanno scaduto il '+fmtDate(voucher.expires_at)};
  if(voucher.valid_from&&voucher.valid_from>dateISO) return {eligible:true,membership,status,voucher,state:'in_arrivo',text:'Menja Club attivo · buono compleanno dal '+fmtDate(voucher.valid_from)+' al '+fmtDate(voucher.expires_at)};
  return {eligible:true,membership,status,voucher,state:'disponibile',text:'Menja Club attivo · buono compleanno disponibile: 1 base gratis fino al '+fmtDate(voucher.expires_at)};
}
function todayBirthdays(dateISO=romeTodayISO()){
  if(!isAdmin()) return [];
  const year=Number(dateISO.slice(0,4));
  return state.customers
    .filter(c=>c.type==='privato'&&c.active!==false&&c.birth_date&&birthdayInYearISO(c.birth_date,year)===dateISO)
    .map(customer=>({customer,age:birthdayAge(customer,dateISO),info:birthdayVoucherInfo(customer,dateISO)}))
    .filter(x=>x.info.eligible)
    .sort((a,b)=>String(a.customer.name).localeCompare(String(b.customer.name),'it'));
}
function birthdayCardHtml(row){
  const c=row.customer;
  return `<article class="card birthday-card"><div class="birthday-card-head"><span class="birthday-cake" aria-hidden="true">🎂</span><div><strong>${esc(c.name)}</strong><span>${row.age!==null?'Compie '+row.age+' anni oggi':'Compleanno oggi'} · ${esc(row.info.text)}</span></div></div><div class="row birthday-actions"><button class="small primary" onclick="openBirthdayCustomer('${c.id}')">Apri cliente</button><button class="small" onclick="openBirthdayChat('${c.id}')">Chat</button><button class="small" onclick="sendBirthdayWishes('${c.id}')">Auguri</button></div></article>`;
}
function birthdaysTodaySection(){
  const rows=todayBirthdays();
  if(!rows.length) return '';
  return `<section class="section birthdays-today"><div class="section-head"><div><span class="eyebrow">Solo Menja Club attivi</span><h2>🎂 Compleanni oggi</h2><p class="muted">${fmtDateLong(romeTodayISO())} · avviso automatico dalle 08:00 Europe/Rome</p></div><span class="pill">${rows.length}</span></div><div class="grid">${rows.map(birthdayCardHtml).join('')}</div></section>`;
}
function openBirthdayAlerts(){
  const rows=todayBirthdays();
  openModal('🎂 Compleanni oggi',rows.length?`<p class="muted modal-intro">Solo clienti privati con <strong>Menja Club attivo</strong>. Agli altri compleanno e buono non spettano e non arriva nessuna notifica.</p><div class="grid">${rows.map(birthdayCardHtml).join('')}</div>`:'<div class="empty">Nessun compleanno oggi tra i clienti Menja Club attivi.</div>');
}
async function markBirthdayNotificationRead(customerId){
  const year=Number(romeTodayISO().slice(0,4));
  const rows=state.notifications.filter(n=>n.recipient_role==='admin'&&!n.read_at&&(n.birthday_customer_id===customerId||(n.recipient_customer_id===customerId&&/compleanno/i.test(n.title||'')))&&(!n.birthday_year||Number(n.birthday_year)===year));
  for(const n of rows){ try{ await dbUpdate('notifications',n.id,{read_at:new Date().toISOString()}); }catch(_){} }
  if(rows.length) updateBadges();
}
async function openBirthdayCustomer(customerId){ stopAdminAlarm(true); closeModal(); await markBirthdayNotificationRead(customerId); openCustomer(customerId); }
async function openBirthdayChat(customerId){ stopAdminAlarm(true); closeModal(); await markBirthdayNotificationRead(customerId); openChat(customerId); }
async function sendBirthdayWishes(customerId){
  const row=todayBirthdays().find(x=>x.customer.id===customerId);
  if(!row) return toast('Compleanno e buono spettano solo ai clienti Menja Club attivi.');
  const firstName=String(row.customer.name||'').trim().split(/\s+/)[0]||'';
  const voucherLine=row.info.state==='disponibile'?' Per festeggiare hai il buono compleanno Menja Club: 1 base gratis disponibile nel tuo profilo.':'';
  const body=`🎂 Buon compleanno${firstName?', '+firstName:''}! Tanti auguri da Menja i Mut — Pizza Lab.${voucherLine}`;
  const year=romeTodayISO().slice(0,4);
  const already=state.chat_messages.some(m=>m.customer_id===customerId&&m.sender_role==='admin'&&String(m.created_at||'').startsWith(year)&&/🎂 Buon compleanno/.test(m.body||''));
  if(already){ toast('Auguri già inviati quest’anno a '+row.customer.name+'.'); return; }
  if(!confirm('Inviare in chat questi auguri a '+row.customer.name+'?\n\n'+body)) return;
  selectedCustomerChat=customerId;
  await sendChat(body);
  await markBirthdayNotificationRead(customerId);
  closeModal(); section='chat'; render();
  toast('Auguri inviati a '+row.customer.name+'.');
}
function dashboardNames(rows,nameOf,limit=2){
  const names=(rows||[]).map(nameOf).filter(Boolean);
  if(!names.length) return '';
  return names.slice(0,limit).join(', ')+(names.length>limit?' e altri '+(names.length-limit):'');
}
function dashboardAlertItems(){
  const today=todayISO(), soon=addDaysISO(today,7);
  const pendingRows=state.profiles.filter(p=>!p.approved);
  const newCount=dashboardAggregates?.orders_new!==undefined?Number(dashboardAggregates.orders_new||0):state.orders.filter(o=>o.status==='nuovo').length;
  const newRows=visibleOrders().filter(o=>o.status==='nuovo');
  const todayRows=visibleOrders().filter(o=>o.requested_date===today&&['nuovo','confermato','in_produzione','pronto'].includes(o.status));
  const tomorrowRows=tomorrowOrders();
  const birthdayRows=todayBirthdays();
  const chatCount=unreadChat();
  const chatRows=Object.entries(chatSummaries||{}).filter(([,v])=>Number(v?.unread_count||0)>0)
    .map(([id,v])=>({customer:state.customers.find(c=>c.id===id),count:Number(v.unread_count||0)}))
    .filter(x=>x.customer).sort((a,b)=>b.count-a.count);
  const haccp=state.haccp_days.find(d=>d.day===today);
  const checks=haccp?state.haccp_checks.filter(c=>c.day_id===haccp.id):[];
  const haccpDone=checks.filter(c=>c.done===true).length;
  const haccpNotDone=checks.filter(c=>c.done===false).length;
  const haccpRemaining=Math.max(0,checks.length-haccpDone-haccpNotDone);
  const haccpActive=!haccp||(!haccp.closed&&(!checks.length||haccpRemaining>0||haccpNotDone>0));
  const lotRows=state.lots.filter(l=>l.status==='in_magazzino'&&Number(l.quantity_available)>0);
  const expiredLots=lotRows.filter(l=>l.expiry_date<today);
  const expiringLots=lotRows.filter(l=>l.expiry_date>=today&&l.expiry_date<=soon);
  const purchaseRows=openPurchaseOrders();
  const lowRows=state.ingredients.filter(i=>i.active!==false).map(i=>({ingredient:i,qty:ingredientAvailableQty(i.id),min:Number(i.min_stock||0)}))
    .filter(x=>x.qty<=x.min&&(x.min>0||x.qty<=0))
    .sort((a,b)=>(a.qty-a.min)-(b.qty-b.min));
  const lowCount=dashboardAggregates?.low_ingredients!==undefined?Number(dashboardAggregates.low_ingredients||0):lowRows.length;
  const unpaidSummary=dashboardAggregates
    ? {residual:Number(dashboardAggregates.unpaid_residual||0),openCount:Number(dashboardAggregates.unpaid_open_count||0)}
    : paymentSummaryForOrders(visibleOrders());
  const clubRows=menjaClubRequests();
  const storagePercent=Number(databaseStorageStatus?.percent||0);
  const storageActive=!!databaseStorageError||storagePercent>=70;
  const items=[
    {icon:'approvals',title:'Clienti da approvare',value:pendingRows.length,active:pendingRows.length>0,severity:'urgent',
      sub:pendingRows.length?dashboardNames(pendingRows,p=>p.full_name||p.email)+' · non possono ordinare finché non approvi':'nessuna registrazione in attesa',
      actionText:'Apri approvazioni',action:"go('approvals')"},
    {icon:'orders',title:'Ordini nuovi da confermare',value:newCount,active:newCount>0,severity:'urgent',
      sub:newCount?(dashboardNames(newRows,o=>customerName(o.customer_id))||'clienti da controllare')+' · controlla quantità, data e lotti':'nessun ordine nuovo da confermare',
      actionText:'Apri ordini nuovi',action:"goOrdersFiltered('nuovo')"},
    {icon:'deliveries',title:'Ordini da preparare oggi',value:todayRows.length,active:todayRows.length>0,severity:'urgent',
      sub:todayRows.length?dashboardNames(todayRows,o=>customerName(o.customer_id))+' · consegna/ritiro oggi '+fmtDate(today):'nessun ordine aperto per oggi',
      actionText:'Apri ordini di oggi',action:'goTodayOrders()'},
    {icon:'notifications',title:'Ordini di domani',value:tomorrowRows.length,active:tomorrowRows.length>0,severity:'attention',
      sub:tomorrowRows.length?dashboardNames(tomorrowRows,o=>customerName(o.customer_id))+' · prepara basi e lotti per '+fmtDate(tomorrowISO()):'nessun ordine per domani',
      actionText:'Apri ordini di domani',action:'goTomorrowOrders()'},
    {icon:'fidelity',logo:'menja-club',title:'Compleanni Menja Club oggi',value:birthdayRows.length,active:birthdayRows.length>0,severity:'attention',
      sub:birthdayRows.length?dashboardNames(birthdayRows,x=>x.customer.name)+' · buono compleanno da gestire':'nessun compleanno Menja Club attivo oggi',
      actionText:'Apri compleanni',action:'openBirthdayAlerts()'},
    {icon:'chat',title:'Messaggi clienti non letti',value:chatCount,active:chatCount>0,severity:'urgent',
      sub:chatCount?(chatRows.length?dashboardNames(chatRows,x=>x.customer.name+' ('+x.count+')'):'clienti in attesa')+' · rispondi in chat':'nessun messaggio da leggere',
      actionText:'Apri chat',action:"go('chat')"},
    {icon:'haccp',title:'Controlli HACCP di oggi',value:!haccp?'Da aprire':haccp.closed?'Chiusa':(haccpDone+'/'+checks.length),active:haccpActive,severity:haccpNotDone?'urgent':'attention',
      sub:!haccp?'la checklist di oggi non è ancora aperta':haccp.closed?'giornata chiusa, nessuna azione':haccpNotDone?haccpNotDone+' controlli segnati non fatti · verifica azioni correttive':!checks.length?'giornata aperta senza controlli caricati · verifica la checklist':haccpRemaining?haccpRemaining+' controlli ancora da spuntare':'tutti i controlli spuntati · chiudi la giornata',
      actionText:'Apri HACCP di oggi',action:'goHaccpToday()'},
    {icon:'lots',title:'Lotti basi scaduti o in scadenza',value:expiredLots.length+expiringLots.length,active:(expiredLots.length+expiringLots.length)>0,severity:expiredLots.length?'urgent':'attention',
      sub:(expiredLots.length+expiringLots.length)?expiredLots.length+' scaduti · '+expiringLots.length+' in scadenza entro 7 giorni · '+(dashboardNames([...expiredLots,...expiringLots],l=>l.code)||'controlla i lotti'):'nessun lotto disponibile scaduto o in scadenza entro 7 giorni',
      actionText:'Apri lotti da controllare',action:"goLotsFiltered('scadenza')"},
    {icon:'purchase-orders',title:'Ordini fornitori aperti',value:purchaseRows.length,active:purchaseRows.length>0,severity:'attention',
      sub:purchaseRows.length?dashboardNames(purchaseRows,o=>o.code+' · '+(PURCHASE_ORDER_LABELS[o.status]||o.status))+' · invia, conferma o registra arrivo':'nessun ordine fornitore aperto',
      actionText:'Apri ordini fornitori aperti',action:"goPurchaseOrdersFiltered('aperti')"},
    {icon:'ingredients',title:'Ingredienti sotto soglia',value:lowCount,active:lowCount>0,severity:'attention',
      sub:lowCount?(dashboardNames(lowRows,x=>x.ingredient.name+' '+fmtQty(x.qty)+' '+x.ingredient.unit)||'controlla le giacenze')+' · riordina o aggiorna la soglia':'nessun ingrediente attivo sotto soglia',
      actionText:'Apri ingredienti da controllare',action:"goIngredientsFiltered('sotto-soglia')"},
    {icon:'invoices',title:'Soldi da incassare',value:euro(unpaidSummary.residual),active:unpaidSummary.residual>0.005,severity:'attention',
      sub:unpaidSummary.residual>0.005?unpaidSummary.openCount+' ordini non saldati · segna Pagato quando incassi':'nessun ordine da saldare',
      actionText:'Apri ordini da pagare',action:"goOrdersPaymentFiltered('da_pagare')"},
    {icon:'fidelity',logo:'menja-club',title:'Richieste Menja Club',value:clubRows.length,active:clubRows.length>0,severity:'attention',
      sub:clubRows.length?dashboardNames(clubRows,m=>customerName(m.customer_id))+' · attiva dopo il pagamento'+(()=>{const amounts=[...new Set(clubRows.map(m=>Number(m.price_snapshot??menjaClubSettings().price)))];return amounts.length===1?' di '+euro(amounts[0]):'';})():'nessuna richiesta Menja Club in attesa',
      actionText:'Apri richieste Menja Club',action:"go('fidelity')"},
    {icon:'warehouse',title:'Memoria gestionale',value:databaseStorageError?'Da verificare':storagePercent>=70?formatStoragePercent(storagePercent):'OK',
      active:storageActive,severity:storagePercent>=85?'urgent':'attention',
      sub:databaseStorageError?'il controllo spazio non è riuscito · tocca per riprovare':databaseStorageStatus?formatStorageMb(databaseStorageStatus.used_mb)+' su '+formatStorageMb(databaseStorageStatus.limit_mb)+' · '+(storagePercent>=70?'avviso automatico già scattato':'sotto il 70%, nessuna azione'):'controllo spazio in corso',
      actionText:'Apri dettagli memoria',action:'openDatabaseStorageDetails()'}
  ];
  const rank={urgent:0,attention:1,info:2,ok:3};
  return items.sort((a,b)=>(Number(b.active)-Number(a.active))||((rank[a.severity]??2)-(rank[b.severity]??2)));
}
function dashboardActiveAlerts(){ return dashboardAlertItems().filter(item=>item.active); }
function dashboardActiveAlertCount(){ return dashboardActiveAlerts().length; }
function dashboardAlertSummary(){
  const active=dashboardActiveAlerts();
  if(!active.length) return 'nessuna azione urgente';
  return active.slice(0,2).map(item=>item.title.toLowerCase()).join(' · ')+(active.length>2?' · +'+(active.length-2)+' altre':'');
}
function goHaccpToday(){ haccpDate=todayISO(); go('haccp'); }
function goLotsFiltered(mode='tutti'){ filters.lotsMode=mode; go('lots'); }
function goIngredientsFiltered(mode='tutti'){ filters.ingredientsMode=mode; filters.ingredients=''; go('ingredients'); }
function goPurchaseOrdersFiltered(status='tutti'){ selectedPurchaseOrderId=null; filters.purchaseStatus=status; filters.purchaseOrders=''; go('purchase-orders'); }
function openDashboardAlerts(){
  if(!isAdmin()){ showNotifications(); return; }
  const items=dashboardAlertItems(), active=items.filter(item=>item.active), ok=items.filter(item=>!item.active);
  const row=item=>`<button type="button" class="alert-row alert-severity-${esc(item.severity||'info')}" onclick="closeModal();${item.action}" aria-label="${esc(item.actionText||('Apri '+item.title))}">${item.logo==='menja-club'?menjaClubLogo('club-logo club-logo-alert',''):navIcon(item.icon)}<span class="alert-row-body"><strong>${esc(item.title)}</strong><small>${esc(item.sub)}</small><small class="alert-row-action">${esc(item.actionText||'Apri')} ›</small></span><span class="alert-row-value">${esc(item.value)}</span><span class="card-chevron" aria-hidden="true">›</span></button>`;
  openModal('Cose da fare',`<p class="muted modal-intro">${active.length?'Questi sono gli avvisi attivi: ognuno dice cosa succede e dove andare per gestirlo.':'Nessuna azione urgente in questo momento.'} Le notifiche non lette sono separate e possono riferirsi agli stessi eventi.</p>
  ${active.length?`<div class="alert-list">${active.map(row).join('')}</div>`:''}
  <button type="button" class="alert-row" onclick="closeModal();showNotifications()" aria-label="Apri centro notifiche">${navIcon('notifications')}<span class="alert-row-body"><strong>Notifiche non lette</strong><small>messaggi automatici ricevuti · aprili per leggerli e andare alla sezione collegata</small><small class="alert-row-action">Apri centro notifiche ›</small></span><span class="alert-row-value">${unreadNotifications()}</span><span class="card-chevron" aria-hidden="true">›</span></button>
  ${ok.length?`<details class="dashboard-ok-details"><summary>Controlli senza problemi (${ok.length})</summary><div class="alert-list">${ok.map(row).join('')}</div></details>`:''}`);
}


function normalizeCustomerName(v){return String(v||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/[^a-z0-9]+/g,' ').replace(/\b(srl|spa|snc|sas|scarl|ditta|impresa)\b/g,' ').replace(/\s+/g,' ').trim();}
function normalizeCustomerPhone(v){let d=String(v||'').replace(/\D/g,''); if(d.startsWith('0039'))d=d.slice(4); else if(d.startsWith('39')&&d.length>10)d=d.slice(2); return d;}
function registrationMatches(p){
  const name=normalizeCustomerName(p.full_name),phone=normalizeCustomerPhone(p.phone),email=String(p.email||'').trim().toLowerCase(),type=p.customer_type||'privato';
  const rows=state.customers.map(c=>{
    const nameMatch=!!name&&(normalizeCustomerName(c.name)===name||normalizeCustomerName(c.contact_name)===name);
    const phoneMatch=!!phone&&normalizeCustomerPhone(c.phone)===phone;
    const emailMatch=!!email&&String(c.email||'').trim().toLowerCase()===email;
    const linked=state.profiles.some(x=>x.id!==p.id&&x.approved&&x.role==='cliente'&&x.customer_id===c.id);
    return {customer:c,nameMatch,phoneMatch,emailMatch,linked,exact:nameMatch&&phoneMatch&&c.type===type};
  }).filter(x=>x.nameMatch||x.phoneMatch||x.emailMatch);
  const exact=rows.filter(x=>x.exact&&!x.linked);
  return {rows,exact,possible:rows.filter(x=>!exact.includes(x))};
}
function matchReason(x){return [x.nameMatch?'nome e cognome coincidenti':null,x.phoneMatch?'telefono coincidente':null,x.emailMatch?'email coincidente':null].filter(Boolean).join(' · ');}
function approvalPriceFields(p){
  const products=sortedProducts(true);
  const product=mainProduct();
  const matches=registrationMatches(p);
  const auto=matches.exact.length===1?matches.exact[0]:null;
  const already=p.customer_id?state.customers.find(c=>c.id===p.customer_id):null;
  const existing=already||auto?.customer||null;
  const record=existing&&product?customerPriceRecord(existing.id,product.id):null;
  const type=existing?.type||p.customer_type||'privato';
  let linkHtml='';
  if(already){
    linkHtml=`<div class="notice approval-link"><strong>Account già collegato</strong><span>${esc(already.name)} · ${esc(already.phone||'telefono non indicato')} · ${esc(already.email||'email non indicata')}</span><span>Approvando, storico ordini, prezzi, Fidelity, Menja Club e chat restano su questa scheda.</span></div><input type="hidden" name="link_mode" value="existing"><input type="hidden" name="existing_customer_id" value="${already.id}">`;
  }else if(auto){
    linkHtml=`<div class="notice approval-link success"><strong>Cliente già in archivio: collegamento automatico</strong><span>${esc(auto.customer.name)} · ${esc(auto.customer.phone||'')} · ${esc(auto.customer.email||'email non indicata')}</span><span>Coincidono: ${esc(matchReason(auto))}. Non verrà creato un doppione; verranno completati solo i dati mancanti.</span></div><input type="hidden" name="link_mode" value="auto"><input type="hidden" name="existing_customer_id" value="${auto.customer.id}">`;
  }else if(matches.rows.length){
    const options=matches.rows.map(x=>`<option value="${x.customer.id}" ${x.linked?'disabled':''}>${esc(x.customer.name)} — ${esc(x.customer.phone||'senza telefono')} — ${esc(x.customer.email||'senza email')}${x.linked?' (già collegato a un altro account)':''}</option>`).join('');
    const details=matches.rows.map(x=>`<span><strong>${esc(x.customer.name)}</strong>: ${esc(matchReason(x))}${x.customer.type!==(p.customer_type||'privato')?' · tipo diverso':''}${x.linked?' · già collegato a un altro account':''}</span>`).join('');
    linkHtml=`<div class="notice approval-link warning"><strong>Possibile duplicato: scegli tu</strong>${details}<span>Non collego automaticamente perché non coincidono insieme nome, telefono e tipo cliente.</span>
      <label class="approval-choice"><input type="radio" name="link_mode" value="existing" required> Collega a cliente esistente</label>
      <select name="existing_customer_id" aria-label="Cliente esistente da collegare">${options}</select>
      <label class="approval-choice"><input type="radio" name="link_mode" value="new" required> Crea un nuovo cliente</label></div>`;
  }else{
    linkHtml=`<input type="hidden" name="link_mode" value="auto"><input type="hidden" name="existing_customer_id" value="">`;
  }
  return `<form class="approval-form" data-approval-form="${p.id}">
    <div class="approval-person"><div><strong>${esc(p.full_name||'—')}</strong><span>${esc(p.email)}</span><span>${esc(p.phone||'Telefono non indicato')} · ${esc(type)} · registrato ${fmtDate(p.created_at)}</span>${p.delivery_address?`<span>Consegna: ${esc(p.delivery_address)}</span>`:''}${p.vat_number?`<span>P. IVA / CF: ${esc(p.vat_number)}</span>`:''}${p.customer_type==='privato'?`<span>Data di nascita: ${p.birth_date?esc(fmtDate(p.birth_date)):'non indicata'}</span>`:''}</div>${existing?'<span class="pill">Scheda cliente già presente</span>':''}${missingDataBadge(p,existing||null,{solicit:Boolean(p.customer_id)})}</div>
    ${linkHtml}
    ${existing&&p.birth_date&&existing.birth_date&&existing.birth_date!==p.birth_date?`<div class="notice approval-link warning"><strong>Conflitto data di nascita</strong><span>In archivio: ${esc(fmtDate(existing.birth_date))} · In registrazione: ${esc(fmtDate(p.birth_date))}. Non la sovrascrivo: resta quella in archivio, puoi correggerla dalla scheda cliente.</span></div>`:''}
    <div class="form-grid approval-price-grid">
      <label>Prodotto<select name="product_id">${products.map(x=>`<option value="${x.id}" ${product?.id===x.id?'selected':''}>${esc(x.name)} ${esc(x.format||'')}</option>`).join('')}</select></label>
      <label>Prezzo personalizzato €<input name="custom_unit_price" type="number" inputmode="decimal" min="0" step="0.01" placeholder="Vuoto = listino" value="${record?.custom_unit_price??''}"></label>
      <label>Sconto %<input name="discount_percent" type="number" inputmode="decimal" min="0" max="100" step="0.01" placeholder="Es. 10" value="${record?.discount_percent??''}"></label>
      <label>Nota prezzo<input name="price_note" maxlength="160" placeholder="Es. accordo hotel stagione 2027" value="${esc(record?.note||'')}"></label>
    </div>
    <div class="price-preview" data-price-preview aria-live="polite">${pricePreviewHtml(type,product,record?.custom_unit_price,record?.discount_percent)}</div>
    <p class="muted approval-help">Lascia prezzo e sconto vuoti per approvare al listino standard. Se compili uno dei due, l’altro viene calcolato. Il prezzo vale solo per questo cliente e prodotto.</p>
    <div class="row"><button class="primary" type="submit">Approva con questo prezzo</button><button class="danger" type="button" onclick="rejectProfile('${p.id}')">Rifiuta</button></div>
  </form>`;
}
function viewApprovals(){
  const pending=state.profiles.filter(p=>!p.approved);
  return `<div class="notice">Approva solo clienti conosciuti. In questa fase puoi già impostare uno <strong>sconto o prezzo personalizzato</strong> valido solo per quel cliente. Listino standard: aziende <strong>3,00 € + IVA</strong>, privati <strong>3,50 €</strong>.</div>
  ${pricingMigrationMissing?'<div class="notice error">Per salvare prezzi personalizzati esegui la migrazione Supabase <code>20261227_prezzi_personalizzati_clienti.sql</code>.</div>':''}
  <section class="section"><h2>Registrazioni da approvare</h2>${pending.length?`<div class="approval-list">${pending.map(approvalPriceFields).join('')}</div>`:'<div class="empty">Nessuna registrazione in attesa.</div>'}</section>
  <section class="section"><h2>Utenti approvati</h2>${table(['Nome','Email','Ruolo','Cliente collegato','Dati obbligatori','Prezzo base'],state.profiles.filter(p=>p.approved).map(p=>{const c=state.customers.find(x=>x.id===p.customer_id);const badge=p.role==='admin'?'<span class="muted">Admin: nessun blocco</span>':(missingDataBadge(p,c,{solicit:Boolean(c)})||'<span class="pill green">Completi</span>');return `<tr><td>${esc(p.full_name||'—')}</td><td>${esc(p.email)}${p.contact_email&&p.contact_email!==p.email?`<br><span class="muted">contatto: ${esc(p.contact_email)}</span>`:''}</td><td>${esc(p.role)}</td><td>${esc(customerName(p.customer_id))}</td><td>${badge}</td><td>${c?priceBadge(c,mainProduct()):'—'}</td></tr>`;}))}</section>`;
}
function bindApprovals(){
  document.querySelectorAll('[data-approval-form]').forEach(form=>{
    const profileRow=state.profiles.find(p=>p.id===form.dataset.approvalForm);
    const type=profileRow?.customer_type||'privato';
    const update=(source)=>{
      const product=state.products.find(p=>p.id===form.product_id.value);
      if(!product) return;
      const list=standardUnitPrice(type,product);
      try{
        if(source==='custom'&&form.custom_unit_price.value!==''){
          const custom=parseDecimal(form.custom_unit_price.value);
          if(custom!==null&&!Number.isNaN(custom)&&list>0) form.discount_percent.value=String(roundMoney((1-custom/list)*100));
        }
        if(source==='discount'&&form.discount_percent.value!==''){
          const discount=parseDecimal(form.discount_percent.value);
          if(discount!==null&&!Number.isNaN(discount)) form.custom_unit_price.value=String(roundMoney(list*(1-discount/100)));
        }
        if(source==='product'){
          const chosenId=form.existing_customer_id?.value||'';
          const existing=chosenId?state.customers.find(c=>c.id===chosenId):null;
          const record=existing?customerPriceRecord(existing.id,product.id):null;
          form.custom_unit_price.value=record?.custom_unit_price??'';
          form.discount_percent.value=record?.discount_percent??'';
          form.price_note.value=record?.note||'';
        }
      }catch{}
      form.querySelector('[data-price-preview]').innerHTML=pricePreviewHtml(type,product,form.custom_unit_price.value,form.discount_percent.value);
    };
    form.product_id.onchange=()=>update('product'); if(form.existing_customer_id) form.existing_customer_id.onchange=()=>update('product'); form.querySelectorAll('[name=link_mode]').forEach(r=>r.onchange=()=>update('product'));
    form.custom_unit_price.oninput=()=>update('custom');
    form.discount_percent.oninput=()=>update('discount');
    form.onsubmit=async e=>{
      e.preventDefault();
      const btn=form.querySelector('button[type=submit]'); btn.disabled=true; btn.textContent='Approvazione…';
      try{
        const product=state.products.find(p=>p.id===form.product_id.value);
        const sel=normalizedPriceSelection(standardUnitPrice(type,product),form.custom_unit_price.value,form.discount_percent.value);
        const linkMode=form.querySelector('[name=link_mode]:checked')?.value||form.link_mode?.value||'auto'; await approveProfile(profileRow.id,{product_id:product?.id||null,...sel,price_note:form.price_note.value.trim(),link_mode:linkMode,existing_customer_id:form.existing_customer_id?.value||null});
      }catch(err){ toast(friendlyError(err)); btn.disabled=false; btn.textContent='Approva con questo prezzo'; }
    };
    update();
  });
}
async function saveCustomerPrice(customerId,productId,selection,note=''){
  const record=customerPriceRecord(customerId,productId);
  if(selection.custom_unit_price===null&&selection.discount_percent===null){
    if(record) await dbDelete('customer_product_prices',record.id);
    return null;
  }
  const row={customer_id:customerId,product_id:productId,custom_unit_price:selection.custom_unit_price,discount_percent:selection.discount_percent,note:note||null,created_by:profile?.id||null,updated_at:new Date().toISOString()};
  if(record) return dbUpdate('customer_product_prices',record.id,row);
  return dbInsert('customer_product_prices',row);
}
async function approveProfile(id,priceSelection=null){
  alarmOwnActionUntil=Date.now()+15000;
  const p=state.profiles.find(x=>x.id===id); if(!p) return;
  const selection=priceSelection||{product_id:mainProduct()?.id||null,custom_unit_price:null,discount_percent:null,price_note:''};
  if(HAS_SUPABASE&&!pricingMigrationMissing){
    const {error}=await sb.rpc('approve_profile_with_price',{
      p_profile_id:id,
      p_product_id:selection.product_id||null,
      p_custom_unit_price:selection.custom_unit_price,
      p_discount_percent:selection.discount_percent,
      p_price_note:selection.price_note||null,
      p_link_mode:selection.link_mode||'auto',
      p_existing_customer_id:selection.existing_customer_id||null
    });
    if(error&&!/function|schema cache|PGRST202/i.test(error.message||'')) throw error;
    if(!error){ await loadData(); toast(selection.custom_unit_price===null?'Cliente approvato al listino standard.':'Cliente approvato con prezzo personalizzato.'); render(); return; }
  }
  if(pricingMigrationMissing&&(selection.custom_unit_price!==null||selection.discount_percent!==null)) throw new Error('Esegui prima la migrazione prezzi personalizzati su Supabase.');
  const matches=registrationMatches(p);
  let customer=p.customer_id?state.customers.find(c=>c.id===p.customer_id):null;
  if(!customer&&(selection.link_mode||'auto')==='auto'){
    if(matches.exact.length===1) customer=matches.exact[0].customer;
    else if(matches.rows.length) throw new Error('Possibile duplicato: scegli se collegare a un cliente esistente o crearne uno nuovo.');
  }
  if(!customer&&selection.link_mode==='existing'){
    const chosen=matches.rows.find(x=>x.customer.id===selection.existing_customer_id);
    if(!chosen) throw new Error('Seleziona un cliente esistente coincidente per nome, telefono o email.');
    if(chosen.linked) throw new Error('Cliente già collegato a un altro account approvato.');
    customer=chosen.customer;
  }
  if(customer&&state.profiles.some(x=>x.id!==id&&x.approved&&x.role==='cliente'&&x.customer_id===customer.id)) throw new Error('Cliente già collegato a un altro account approvato.');
  if(!customer) customer=await dbInsert('customers',{name:p.full_name||p.email,type:p.customer_type||'privato',email:p.email,phone:p.phone||'',delivery_address:p.delivery_address||'',address:p.delivery_address||'',vat_number:p.vat_number||'',birth_date:p.customer_type==='privato'?(p.birth_date||null):null,active:true});
  else customer=await dbUpdate('customers',customer.id,{
    email:customer.email||p.email,
    phone:customer.phone||p.phone||'',
    delivery_address:customer.delivery_address||p.delivery_address||'',
    address:customer.address||p.delivery_address||'',
    vat_number:customer.vat_number||p.vat_number||'',
    contact_name:customer.type==='azienda'?(customer.contact_name||p.full_name||''):customer.contact_name,
    birth_date:customer.type==='privato'?(customer.birth_date||p.birth_date||null):null,
    active:true
  });
  if(selection.product_id){
    if(pricingMigrationMissing&&(selection.custom_unit_price!==null||selection.discount_percent!==null)) throw new Error('Esegui prima la migrazione prezzi personalizzati su Supabase.');
    await saveCustomerPrice(customer.id,selection.product_id,selection,selection.price_note);
  }
  await dbUpdate('profiles',id,{approved:true,customer_id:customer.id,role:'cliente',customer_type:customer.type});
  if(customer.type==='privato' && !state.fidelity_accounts.some(a=>a.customer_id===customer.id)){
    try{ await dbInsert('fidelity_accounts',{customer_id:customer.id,points_balance:0,lifetime_earned:0,lifetime_redeemed:0}); }catch(e){ console.warn('Fidelity account non creato',e.message); }
  }
  await dbInsert('notifications',{recipient_role:'cliente',recipient_customer_id:customer.id,title:'Account approvato',body:'Ora puoi ordinare e chattare con Menja i Mut.',link_section:'dashboard'});
  if(HAS_SUPABASE) await loadData();
  toast(selection.custom_unit_price===null?'Cliente approvato al listino standard.':'Cliente approvato con prezzo personalizzato.'); render();
}
function openCustomer(id){
  if(!isAdmin()) return;
  selectedCustomerId=id;
  filters.customerHistory=''; filters.customerHistoryStatus='tutti'; filters.customerHistoryPeriod='tutti';
  section='customers'; render(); window.scrollTo(0,0);
 void refreshCustomerHistoryPage(true);
}
function closeCustomer(){ selectedCustomerId=null; render(); window.scrollTo(0,0); }
function newOrderForCustomer(id){
  if(!isAdmin()) return;
  const customer=state.customers.find(c=>c.id===id);
  if(!customer||customer.active===false) return toast('Cliente non attivo: riattivalo prima di creare un ordine.');
  pendingOrderCustomerId=id; go('new-order');
}
function customerOrderRows(customerId){
  return visibleOrders().filter(o=>o.customer_id===customerId)
    .sort((a,b)=>new Date(b.created_at||b.requested_date||0)-new Date(a.created_at||a.requested_date||0));
}
function orderItemsOf(orderId){ return state.order_items.filter(i=>i.order_id===orderId); }
function orderBases(orderId){ return orderItemsOf(orderId).reduce((a,i)=>a+Number(i.quantity||0),0); }
function orderInvoices(orderId){
  return state.invoices.filter(i=>i.order_id===orderId)
    .sort((a,b)=>(a.status==='annullata')-(b.status==='annullata')||new Date(a.created_at||a.issue_date||0)-new Date(b.created_at||b.issue_date||0));
}
function orderInvoice(orderId){ return orderInvoices(orderId).find(i=>i.status!=='annullata')||orderInvoices(orderId)[0]||null; }
function activePayments(rows){ return (rows||[]).filter(p=>!p.voided_at); }
function orderPayments(order){
  const invoiceIds=new Set(orderInvoices(order.id).map(i=>i.id));
  return state.payments.filter(p=>p.order_id===order.id||invoiceIds.has(p.invoice_id))
    .sort((a,b)=>new Date(b.paid_at||b.created_at||0)-new Date(a.paid_at||a.created_at||0));
}
function orderPaymentInfo(order){
  const invoices=orderInvoices(order.id).filter(i=>i.status!=='annullata');
  const payments=orderPayments(order);
  const active=activePayments(payments);
  if(order.status==='annullato'){
    const paid=roundMoney(invoices.reduce((a,i)=>a+Number(i.paid_amount||0),0));
    return {status:'cancelled',paid:false,partial:false,total:roundMoney(order.total||0),paidAmount:paid,residual:0,invoices,payments,activePayments:active,label:'Ordine annullato'};
  }
  const invoiceTotal=roundMoney(invoices.reduce((a,i)=>a+Number(i.amount||0),0));
  const total=roundMoney(Math.max(Number(order.total||0),invoiceTotal));
  const paidAmount=roundMoney(invoices.length
    ? invoices.reduce((a,i)=>a+Number(i.paid_amount||0),0)
    : active.reduce((a,p)=>a+Number(p.amount||0),0));
  const residual=roundMoney(Math.max(0,total-paidAmount));
  const status=residual<=0?'paid':paidAmount>0?'partial':'unpaid';
  const label=status==='paid'?'Pagato':status==='partial'?'Pagato in parte · restano '+euro(residual):'Da pagare · '+euro(residual);
  return {status,paid:status==='paid',partial:status==='partial',total,paidAmount,residual,invoices,payments,activePayments:active,label};
}
function paymentSummaryForOrders(orders,customerId=null){
  const valid=(orders||[]).filter(o=>o.status!=='annullato'&&(!customerId||o.customer_id===customerId));
  const linkedInvoiceIds=new Set();
  let total=0,paid=0,residual=0,openCount=0;
  valid.forEach(order=>{
    const info=orderPaymentInfo(order);
    info.invoices.forEach(i=>linkedInvoiceIds.add(i.id));
    total+=info.total; paid+=info.paidAmount; residual+=info.residual;
    if(info.residual>0) openCount++;
  });
  // Fatture non collegate a un ordine (es. Menja Club): conteggiate una sola volta.
  state.invoices.filter(i=>i.status!=='annullata'&&!linkedInvoiceIds.has(i.id)&&(!customerId||i.customer_id===customerId)).forEach(i=>{
    const amount=Number(i.amount||0), paidAmount=Number(i.paid_amount||0), due=Math.max(0,amount-paidAmount);
    total+=amount; paid+=paidAmount; residual+=due;
    if(due>0) openCount++;
  });
  total=roundMoney(total); paid=roundMoney(paid); residual=roundMoney(residual);
  return {total,paid,residual,openCount,
    label:total<=0?'Nessun importo da incassare':residual>0?euro(residual)+' da incassare':'Tutto pagato'};
}
function customerPaymentSummary(customerId){
  const summary=paymentSummaryForOrders(visibleOrders(),customerId);
  return {...summary,invoices:state.invoices.filter(i=>i.customer_id===customerId&&i.status!=='annullata')};
}
function orderPaymentLabel(order){ return orderPaymentInfo(order).label; }
function orderPaymentMatches(order,filter){
  if(!filter||filter==='tutti') return true;
  const info=orderPaymentInfo(order);
  if(filter==='pagato') return info.status==='paid';
  if(filter==='da_pagare') return ['unpaid','partial'].includes(info.status);
  if(filter==='parziale') return info.status==='partial';
  return true;
}
function orderPaymentBadge(order){
  const info=orderPaymentInfo(order);
  const cls=info.status==='paid'?'green':info.status==='partial'?'amber':info.status==='cancelled'?'red':'';
  const icon=info.status==='paid'?'✓ ':info.status==='partial'?'◐ ':'';
  return `<span class="pill ${cls} payment-pill">${icon}${esc(info.label)}</span>`;
}
function orderPaidToggle(order,context='list'){
  const info=orderPaymentInfo(order);
  if(!isAdmin()) return orderPaymentBadge(order);
  const disabled=order.status==='annullato';
  return `<label class="paid-toggle ${info.paid?'is-paid':info.partial?'is-partial':'is-unpaid'}" title="${disabled?'Ordine annullato':info.paid?'Togli la spunta per segnare non pagato':info.partial?'Completa o annulla i pagamenti registrati':'Segna ordine pagato'}">
    <input type="checkbox" data-order-paid-toggle="${order.id}" ${info.paid?'checked':''} ${info.partial?'data-partial="1"':''} ${disabled?'disabled':''} aria-label="Pagato: ${esc(customerName(order.customer_id))}, ${esc(info.label)}" onchange="orderPaidToggleChanged(this,'${order.id}','${context}')">
    <span class="paid-check" aria-hidden="true">${info.paid?'✓':info.partial?'–':''}</span>
    <span class="paid-toggle-text"><strong>Pagato</strong><small>${esc(info.label)}</small></span>
  </label>`;
}
function paymentHistoryHtml(order){
  const payments=orderPayments(order);
  if(!payments.length) return 'Nessun pagamento registrato';
  return payments.map(p=>`<span class="${p.voided_at?'payment-voided':''}">${euro(p.amount)} · ${fmtDate(p.paid_at)}${p.method?' · '+esc(p.method):''}${p.source==='order_paid_checkbox'?' · spunta Pagato':''}${p.voided_at?' · <strong>annullato</strong>'+(p.void_reason?' ('+esc(p.void_reason)+')':''):''}</span>`).join('<br>');
}
function orderHistoryPeriodMatch(order,period){
  if(period==='tutti') return true;
  const raw=String(order.requested_date||order.created_at||'').slice(0,10);
  if(!raw) return false;
  const today=todayISO();
  if(period==='30') return raw>=addDaysISO(today,-30);
  if(period==='90') return raw>=addDaysISO(today,-90);
  if(period==='anno') return raw.slice(0,4)===today.slice(0,4);
  if(period==='anno-scorso') return raw.slice(0,4)===String(Number(today.slice(0,4))-1);
  return true;
}
function orderHistorySearchText(order){
  const items=orderItemsOf(order.id);
  const invoice=orderInvoice(order.id);
  const lots=state.lot_allocations.filter(a=>a.order_id===order.id).map(a=>allocationLotCode(a)).join(' ');
  return [order.created_at,order.requested_date,fmtDate(order.created_at),fmtDate(order.requested_date),order.status,order.fulfillment,order.notes,order.address,items.map(i=>i.product_name).join(' '),lots,invoice?.number,orderPaymentLabel(order)].join(' ').toLowerCase();
}
function canRepeatCustomerOrder(order){
  const customer=state.customers.find(c=>c.id===order.customer_id);
  const items=orderItemsOf(order.id);
  return Boolean(isAdmin()&&order.status!=='annullato'&&customer&&customer.active!==false&&items.length===1&&state.products.some(p=>p.id===items[0].product_id&&p.active!==false));
}
function customerHistoryOrderCard(order){
  const items=orderItemsOf(order.id);
  const bases=orderBases(order.id);
  const allocs=state.lot_allocations.filter(a=>a.order_id===order.id);
  const lotText=allocs.map(a=>`${allocationLotCode(a)} ×${a.quantity}`).join(', ');
  const delivery=state.deliveries.find(d=>d.order_id===order.id);
  const invoice=orderInvoice(order.id);
  const payments=orderPayments(order);
  const paymentText=paymentHistoryHtml(order);
  return `<article class="customer-history-order">
    <div class="customer-history-order-head">
      <div><span class="eyebrow">${esc(order.fulfillment||'Ordine')} · ${fmtDate(order.requested_date)}</span>
      <h3>${bases?bases+' basi precotte':'Ordine Menja i Mut'}</h3>
      <p>Ordinato il ${fmtDate(order.created_at)}${order.time_slot?' · fascia interna '+esc(order.time_slot):''}</p></div>
      <div class="order-total"><strong>${euro(order.total)}</strong>${statusPill(order.status)}</div>
    </div>
    <div class="customer-history-lines">
      ${items.length?items.map(i=>`<div><span>${esc(i.product_name||productName(i.product_id))}</span><strong>${i.quantity} × ${euro(i.unit_price)}</strong></div>`).join(''):'<div><span>Prodotti non registrati</span><strong>—</strong></div>'}
      <div><span>Subtotale</span><strong>${euro(order.subtotal)}</strong></div>
      <div><span>IVA</span><strong>${euro(order.vat_total)}</strong></div>
    </div>
    <dl class="customer-history-meta">
      <div><dt>Consegna / ritiro</dt><dd>${esc(order.fulfillment||'—')} · ${fmtDate(delivery?.scheduled_date||order.requested_date)}${delivery?.status?' · '+esc(String(delivery.status).replaceAll('_',' ')):''}${delivery?.address||order.address?'<br>'+esc(delivery?.address||order.address):''}</dd></div>
      <div><dt>Lotti</dt><dd>${lotText?esc(lotText):'Da assegnare'}</dd></div>
      <div><dt>Fattura</dt><dd>${invoice?esc(invoice.number||'Da numerare')+' · '+esc(String(invoice.status||'').replaceAll('_',' '))+' · scadenza '+fmtDate(invoice.due_date):'Non creata'}</dd></div>
      <div><dt>Pagamento</dt><dd>${orderPaidToggle(order,'customer-history')}<br>${paymentText}</dd></div>
      ${order.notes?`<div class="full"><dt>Note</dt><dd>${esc(order.notes)}</dd></div>`:''}
    </dl>
    <div class="order-actions">
      <button class="primary" onclick="orderDetails('${order.id}')">Dettagli ordine</button>
      <button onclick="orderAdmin('${order.id}')">Gestisci</button>
      <button onclick="printOrder('${order.id}')">Conferma</button>
      ${canRepeatCustomerOrder(order)?`<button onclick="repeatOrder('${order.id}')">Ripeti ordine</button>`:''}
    </div>
  </article>`;
}
function viewCustomerDetail(customer){
  const allLoadedOrders=customerOrderRows(customer.id);
  const agg=customerAggregates[customer.id]||null;
  const historyIds=pagination.customerHistory.customerId===customer.id?pagination.customerHistory.ids:null;
  const orders=historyIds?historyIds.map(id=>state.orders.find(o=>o.id===id)).filter(Boolean):allLoadedOrders;
  const valid=allLoadedOrders;
  const bases=agg?Number(agg.bases_ordered||0):valid.reduce((a,o)=>a+orderBases(o.id),0);
  const spent=agg?roundMoney(agg.spent):roundMoney(valid.reduce((a,o)=>a+Number(o.total||0),0));
  const last=allLoadedOrders[0]||(agg?.last_order_at&&agg.last_order_status!=='annullato'?{created_at:agg.last_order_at,status:agg.last_order_status,total:agg.last_order_total}:null);
  const payments=agg?{label:Number(agg.payment_residual||0)>0.005?'Da incassare':'Pagato',total:Number(agg.payment_total||0),paid:Number(agg.payment_paid||0),residual:Number(agg.payment_residual||0),openCount:Number(agg.payment_open_count||0)}:customerPaymentSummary(customer.id);
  const q=filters.customerHistory.trim().toLowerCase();
  const filtered=orders.filter(o=>
    (filters.customerHistoryStatus==='tutti'||o.status===filters.customerHistoryStatus)&&
    orderHistoryPeriodMatch(o,filters.customerHistoryPeriod)&&orderPaymentMatches(o,filters.customerHistoryPayment)&&
    (!q||orderHistorySearchText(o).includes(q)));
  filters.customerHistoryStatus=normalizeOrderStatusFilter(filters.customerHistoryStatus); const statusOptions=['tutti','nuovo','confermato','in_produzione','pronto','consegnato','ritirato'];
  return `<div class="section-head customer-detail-head"><div><span class="eyebrow">Scheda cliente · storico ordini</span><h2>${esc(customer.name)}</h2><p class="muted">${esc(customer.type)}${customer.active===false?' · non attivo':''}${customer.contact_name?' · '+esc(customer.contact_name):''}</p></div>
    <div class="row customer-detail-actions"><button onclick="closeCustomer()">‹ Tutti i clienti</button><button class="primary" onclick="newOrderForCustomer('${customer.id}')" ${customer.active===false?'disabled':''}>+ Nuovo ordine</button></div></div>
  ${missingCustomerDataLabels(linkedProfileForCustomer(customer.id),customer).length||customerEmailDiffersFromAccount(linkedProfileForCustomer(customer.id),customer)?`<div class="notice warning customer-missing-data"><strong>Dati obbligatori da completare</strong><span>Al prossimo accesso il cliente dovrà inserirli prima di ordinare/usare l’area.</span>${missingDataBadge(linkedProfileForCustomer(customer.id),customer,{solicit:true})}</div>`:''}
  <section class="customer-profile-card">
    <div><span>Telefono</span><strong>${esc(customer.phone||'—')}</strong></div>
    <div><span>Email</span><strong>${esc(customer.email||'—')}</strong></div>
    <div><span>Prezzo base</span><strong>${priceBadge(customer,mainProduct())}</strong></div>
    <div><span>Consegna / indirizzo</span><strong>${esc(customer.delivery_address||customer.address||'—')}</strong></div>
    <div class="customer-profile-actions"><button class="small primary" onclick="customerPriceForm('${customer.id}')">Prezzo / sconto</button><button class="small" onclick="customerForm('${customer.id}')">Modifica cliente</button><button class="small" onclick="openChat('${customer.id}')">Chat</button><button class="small" onclick="toggleCustomer('${customer.id}')">${customer.active===false?'Riattiva':'Disattiva'}</button></div>
  </section>
  <div class="grid customer-history-kpis">
    <div class="card"><span class="clickable-card-title">Ordini</span><div class="kpi">${agg?Number(agg.orders_valid??agg.orders_total??0):allLoadedOrders.length}</div><span class="muted">gli annullati spariscono</span></div>
    <div class="card"><span class="clickable-card-title">Basi ordinate</span><div class="kpi">${bases}</div><span class="muted">ordini presenti</span></div>
    <div class="card"><span class="clickable-card-title">Totale speso</span><div class="kpi">${euro(spent)}</div><span class="muted">valore ordini presenti</span></div>
    <div class="card"><span class="clickable-card-title">Ultimo ordine</span><div class="kpi customer-history-date">${last?fmtDate(last.created_at):'—'}</div><span class="muted">${last?esc(String(last.status||'').replaceAll('_',' '))+' · '+euro(last.total):'nessun ordine'}</span></div>
    <div class="card"><span class="clickable-card-title">Pagamenti</span><div class="kpi customer-history-money">${esc(payments.label)}</div><span class="muted">da incassare in totale ${euro(payments.total)} · incassato ${euro(payments.paid)}${payments.openCount?' · '+payments.openCount+' da saldare':''}</span></div>
  </div>
  ${customerFidelitySection(customer)}
  <section class="section customer-history-section">
    <div class="section-head"><div><span class="eyebrow">Cronologia completa</span><h2>Storico ordini</h2></div><span class="muted">${filtered.length} mostrati${agg?' · '+Number(agg.orders_valid??agg.orders_total??0)+' totali':''} · pagine da ${PAGE_SIZE}</span></div>
    <div class="toolbar customer-history-toolbar">
      <input aria-label="Cerca nello storico ordini" placeholder="Cerca prodotto, lotto, nota, fattura…" value="${esc(filters.customerHistory)}" oninput="filters.customerHistory=this.value;scheduleCustomerHistorySearch();render();restoreFocus(this)">
      <select aria-label="Filtro stato storico" onchange="filters.customerHistoryStatus=this.value;refreshCustomerHistoryPage(true);render()">${statusOptions.map(x=>`<option value="${x}" ${filters.customerHistoryStatus===x?'selected':''}>${x==='tutti'?'Tutti gli stati':x.replaceAll('_',' ')}</option>`).join('')}</select>
      <select aria-label="Filtro periodo storico" onchange="filters.customerHistoryPeriod=this.value;refreshCustomerHistoryPage(true);render()">
        <option value="tutti" ${filters.customerHistoryPeriod==='tutti'?'selected':''}>Tutto il periodo</option>
        <option value="30" ${filters.customerHistoryPeriod==='30'?'selected':''}>Ultimi 30 giorni</option>
        <option value="90" ${filters.customerHistoryPeriod==='90'?'selected':''}>Ultimi 90 giorni</option>
        <option value="anno" ${filters.customerHistoryPeriod==='anno'?'selected':''}>Anno corrente</option>
        <option value="anno-scorso" ${filters.customerHistoryPeriod==='anno-scorso'?'selected':''}>Anno scorso</option>
      </select>
      <select aria-label="Filtro pagamento storico" onchange="filters.customerHistoryPayment=this.value;refreshCustomerHistoryPage(true);render()">
        <option value="tutti" ${filters.customerHistoryPayment==='tutti'?'selected':''}>Pagati e da pagare</option>
        <option value="pagato" ${filters.customerHistoryPayment==='pagato'?'selected':''}>Solo pagati</option>
        <option value="da_pagare" ${filters.customerHistoryPayment==='da_pagare'?'selected':''}>Solo da pagare</option>
        <option value="parziale" ${filters.customerHistoryPayment==='parziale'?'selected':''}>Pagati in parte</option>
      </select>
    </div>
    ${filtered.length?`<div class="customer-history-list">${filtered.map(customerHistoryOrderCard).join('')}</div>`:
      (agg?Number(agg.orders_valid??agg.orders_total??0):allLoadedOrders.length)?emptyState('Nessun ordine con questi filtri','Prova a cambiare ricerca, stato o periodo.'):
      emptyState('Nessun ordine ancora','Quando questo cliente ordinerà, qui troverai tutto lo storico completo.')}
    ${loadMoreButton('customerHistory','Carica altri ordini')}
  </section>`;
}
function customerCompactIcon(name){
  const paths={
    history:'<path d="M4 5.5h16M4 12h16M4 18.5h10"/><path d="m16.5 16.5 2 2 3.5-4"/>',
    order:'<circle cx="12" cy="12" r="8.5"/><path d="M12 8v8M8 12h8"/>',
    price:'<path d="M4 4h7l9 9-7 7-9-9z"/><circle cx="8.5" cy="8.5" r="1.6"/>',
    edit:'<path d="m4 20 4.2-1L20 7.2a2.1 2.1 0 0 0-3-3L5.2 16z"/><path d="m14.8 6.4 3 3"/>',
    chat:'<path d="M4 5.5h16v11H9l-5 4z"/><path d="M8 10h8M8 13h5"/>',
    power:'<path d="M12 3v8"/><path d="M6.3 6.8a8 8 0 1 0 11.4 0"/>'
  };
  return `<svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">${paths[name]||''}</svg>`;
}
function customerCompactAction(icon,label,onclick,cls=''){
  return `<button type="button" class="customer-icon-btn ${cls}" onclick="${onclick}" title="${esc(label)}" aria-label="${esc(label)}">${customerCompactIcon(icon)}</button>`;
}
function viewCustomers(){
  if(!isAdmin()) return '<div class="card">Sezione riservata all’amministratore.</div>';
  const selected=selectedCustomerId?state.customers.find(c=>c.id===selectedCustomerId):null;
  if(selected) return viewCustomerDetail(selected);
  if(selectedCustomerId) selectedCustomerId=null;
  const q=filters.customers.trim().toLowerCase();
  const rows=state.customers.filter(c=>
    (filters.customerType==='tutti'||c.type===filters.customerType)&&
    (filters.customerStatus==='tutti'||(filters.customerStatus==='attivo'?c.active!==false:c.active===false))&&
    (!q||(JSON.stringify(c)+customerMenjaClubSearchText(c)).toLowerCase().includes(q)));
  const product=mainProduct();
  const rowHtml=rows.map(c=>{
    const orders=customerOrderRows(c.id);
    const agg=customerAggregates[c.id]||null;
    const valid=orders;
    const spent=agg?Number(agg.spent||0):valid.reduce((a,o)=>a+Number(o.total||0),0);
    const orderCount=agg?Number(agg.orders_valid??agg.orders_total??0):orders.length;
    const last=orders[0]||(agg?.last_order_at&&agg.last_order_status!=='annullato'?{created_at:agg.last_order_at}:null);
    const price=effectivePrice(c,product);
    const active=c.active!==false;
    const secondary=[c.contact_name&&c.contact_name!==c.name?'Referente: '+c.contact_name:'',c.delivery_address||c.address||'',c.vat_number?'P. IVA/CF: '+c.vat_number:'',c.birth_date?'Nascita: '+fmtDate(c.birth_date):''].filter(Boolean).join(' · ');
    const historyText=`${orderCount} ordini · ${euro(spent)} · ultimo ${last?fmtDate(last.created_at):'—'}`;
    const nameText=String(c.name||'').trim();
    const nameLen=nameText.length;
    const longestWord=nameText.split(/\s+/).reduce((max,word)=>Math.max(max,word.length),0);
    const nameCls=nameLen>68||longestWord>30?' name-xxxlong':nameLen>52||longestWord>24?' name-xxlong':nameLen>38||longestWord>19?' name-xlong':nameLen>26||longestWord>15?' name-long':'';
    const clubStatus=c.type==='privato'?menjaClubEffectiveStatus(menjaClubCurrent(c.id)):'none';
    const clubLabel=clubStatus==='active'?', socio Menja Club attivo':clubStatus==='requested'?', richiesta Menja Club in attesa':clubStatus==='expired'?', Menja Club scaduto':'';
    return `<article class="customer-compact-row ${active?'':'is-inactive'}" aria-label="${esc(c.name)}, ${esc(c.type)}, ${active?'attivo':'non attivo'}${clubLabel}">
      <div class="customer-compact-main">
        <button type="button" class="customer-compact-name${nameCls}" onclick="openCustomer('${c.id}')" title="${esc(c.name)}${clubLabel}${secondary?' · '+esc(secondary):''}" aria-label="Apri scheda e storico ordini di ${esc(c.name)}${clubLabel}">
          <span class="customer-name-line"><span class="customer-status-dot" aria-hidden="true"></span><strong>${esc(c.name)}</strong>${customerMenjaClubBadge(c,'name')}</span>
          <span class="customer-name-meta"><span class="customer-type-pill">${esc(c.type)}</span><span class="customer-state-text">${active?'Attivo':'Non attivo'}</span>${customerMenjaClubBadge(c,'meta')}${missingDataBadge(linkedProfileForCustomer(c.id),c)}</span>
        </button>
        <span class="customer-compact-cell customer-phone" title="${esc(c.phone||'Telefono non indicato')}">${esc(c.phone||'—')}</span>
        <span class="customer-compact-cell customer-email" title="${esc(c.email||'Email non indicata')}">${esc(c.email||'—')}</span>
        <span class="customer-compact-cell customer-price ${price.hasCustom?'is-custom':''}" title="${esc(priceSummary(c,product))}">${euro(price.unit)}${priceVatSuffix(c)}${price.hasCustom?'<small title="Prezzo speciale">spec.</small>':''}</span>
        <button type="button" class="customer-compact-history" onclick="openCustomer('${c.id}')" title="Apri storico ordini di ${esc(c.name)}" aria-label="Storico ordini di ${esc(c.name)}: ${esc(historyText)}"><strong>${orderCount} ord.</strong><span>${euro(spent)} · ${last?fmtDate(last.created_at):'—'}</span></button>
      </div>
      <div class="customer-compact-actions" aria-label="Azioni per ${esc(c.name)}">
        ${customerCompactAction('history','Storico ordini di '+c.name,`openCustomer('${c.id}')`,'is-primary')}
        ${customerCompactAction('order','Nuovo ordine per '+c.name,`newOrderForCustomer('${c.id}')`)}
        ${customerCompactAction('price','Prezzo o sconto di '+c.name,`customerPriceForm('${c.id}')`)}
        ${customerCompactAction('edit','Modifica '+c.name,`customerForm('${c.id}')`)}
        ${missingCustomerDataLabels(linkedProfileForCustomer(c.id),c).length?customerCompactAction('chat','Sollecita dati mancanti a '+c.name,`solicitMissingData('${c.id}')`,'is-warning'):'<span class="customer-icon-placeholder" aria-hidden="true"></span>'}
        ${customerCompactAction('chat','Chat con '+c.name,`openChat('${c.id}')`)}
        ${customerCompactAction('power',(active?'Disattiva ':'Riattiva ')+c.name,`toggleCustomer('${c.id}')`,active?'':'is-primary')}
      </div>
    </article>`;
  }).join('');
  return `<div class="section-head customers-head"><div><h2>Clienti</h2><p class="muted customers-subtitle">${rows.length} di ${state.customers.length} clienti · griglia regolare, una riga per cliente · <span class="customer-club-legend"><img src="assets/menja-club-logo.webp" alt="" loading="lazy" decoding="async"> = socio Menja Club attivo</span></p></div><button class="primary" onclick="customerForm()">+ Cliente</button></div>
  <div class="toolbar customers-toolbar">
    <input aria-label="Cerca clienti" placeholder="Cerca nome, telefono, email, città…" value="${esc(filters.customers)}" oninput="filters.customers=this.value;render();restoreFocus(this)">
    <select aria-label="Filtro tipo cliente" onchange="filters.customerType=this.value;render()"><option value="tutti" ${filters.customerType==='tutti'?'selected':''}>Privati e aziende</option><option value="privato" ${filters.customerType==='privato'?'selected':''}>Solo privati</option><option value="azienda" ${filters.customerType==='azienda'?'selected':''}>Solo aziende</option></select>
    <select aria-label="Filtro stato cliente" onchange="filters.customerStatus=this.value;render()"><option value="tutti" ${filters.customerStatus==='tutti'?'selected':''}>Attivi e non attivi</option><option value="attivo" ${filters.customerStatus==='attivo'?'selected':''}>Solo attivi</option><option value="non_attivo" ${filters.customerStatus==='non_attivo'?'selected':''}>Solo non attivi</option></select>
  </div>
  ${pricingMigrationMissing?'<div class="notice error">Prezzi personalizzati non ancora attivi sul database: esegui la migrazione Supabase dedicata.</div>':''}
  <section class="customers-compact" aria-label="Elenco clienti compatto">
    <div class="customer-compact-header" aria-hidden="true"><span>Cliente · tipo · stato</span><span>Telefono</span><span>Email</span><span>Prezzo</span><span>Storico / totale</span><span>Azioni</span></div>
    ${rows.length?rowHtml:'<div class="empty">Nessun cliente trovato con ricerca e filtri scelti.</div>'}
  </section>`;
}
function customerPriceForm(customerId){
  const customer=state.customers.find(c=>c.id===customerId); if(!customer) return;
  const products=sortedProducts(true);
  openModal('Prezzo personalizzato · '+customer.name,`<p class="muted modal-intro">Il prezzo vale solo per <strong>${esc(customer.name)}</strong>. Lascia vuoti prezzo e sconto per tornare al listino standard. Gli ordini già creati non cambiano.</p>
  ${pricingMigrationMissing?'<div class="notice error">Esegui prima la migrazione Supabase dei prezzi personalizzati.</div>':''}
  <form id="customerPriceForm" class="customer-price-list">${products.map(product=>{const e=effectivePrice(customer,product);return `<fieldset class="customer-price-row" data-product-id="${product.id}"><legend>${esc(product.name)} ${esc(product.format||'')}</legend>
    <div class="form-grid">
      <label>Prezzo personalizzato €<input name="custom_${product.id}" type="number" inputmode="decimal" min="0" step="0.01" placeholder="Vuoto = listino" value="${e.record?.custom_unit_price??''}"></label>
      <label>Sconto %<input name="discount_${product.id}" type="number" inputmode="decimal" min="0" max="100" step="0.01" placeholder="Es. 10" value="${e.record?.discount_percent??''}"></label>
      <label>Nota<input name="note_${product.id}" maxlength="160" placeholder="Motivo / accordo" value="${esc(e.note)}"></label>
    </div><div class="price-preview" data-preview>${pricePreviewHtml(customer.type,product,e.record?.custom_unit_price,e.record?.discount_percent)}</div>
    ${e.hasCustom?`<button type="button" class="small danger" data-remove-price="${product.id}">Rimuovi prezzo speciale</button>`:''}
  </fieldset>`;}).join('')}
  <div class="row"><button class="primary">Salva prezzi</button><button type="button" onclick="closeModal()">Annulla</button></div></form>`);
  const form=$('#customerPriceForm');
  form.querySelectorAll('.customer-price-row').forEach(row=>{
    const product=products.find(p=>p.id===row.dataset.productId);
    const custom=row.querySelector(`[name="custom_${product.id}"]`), discount=row.querySelector(`[name="discount_${product.id}"]`), preview=row.querySelector('[data-preview]');
    const update=source=>{
      const list=standardUnitPrice(customer,product);
      if(source==='custom'&&custom.value!==''){const v=parseDecimal(custom.value); if(v!==null&&!Number.isNaN(v)&&list>0) discount.value=String(roundMoney((1-v/list)*100));}
      if(source==='discount'&&discount.value!==''){const v=parseDecimal(discount.value); if(v!==null&&!Number.isNaN(v)) custom.value=String(roundMoney(list*(1-v/100)));}
      preview.innerHTML=pricePreviewHtml(customer.type,product,custom.value,discount.value);
    };
    custom.oninput=()=>update('custom'); discount.oninput=()=>update('discount');
    row.querySelector('[data-remove-price]')?.addEventListener('click',()=>{custom.value='';discount.value='';row.querySelector(`[name="note_${product.id}"]`).value='';update();toast('Prezzo speciale rimosso dal modulo: premi Salva prezzi per confermare.');});
  });
  form.onsubmit=async e=>{
    e.preventDefault();
    try{
      if(pricingMigrationMissing) throw new Error('Esegui prima la migrazione prezzi personalizzati su Supabase.');
      for(const product of products){
        const sel=normalizedPriceSelection(standardUnitPrice(customer,product),form[`custom_${product.id}`].value,form[`discount_${product.id}`].value);
        await saveCustomerPrice(customer.id,product.id,sel,form[`note_${product.id}`].value.trim());
      }
      if(HAS_SUPABASE) await loadData();
      closeModal(); toast('Prezzo cliente aggiornato. Vale dai prossimi ordini.'); render();
    }catch(err){ toast(friendlyError(err)); }
  };
}
function viewProducts(){
  return `<div class="notice">Listino standard: aziende <strong>3,00 € + IVA</strong>, minimo 50 basi e consegna; privati <strong>3,50 €</strong>, minimo 2 basi, ritiro. In Approvazioni o Clienti puoi impostare un prezzo/sconto diverso per il singolo cliente.</div>
  <section class="section"><div class="section-head"><h2>Prodotti</h2>${isAdmin()?'<button class="primary" onclick="productForm()">+ Prodotto</button>':''}</div>
  ${table(['Prodotto','Formato','Peso','Aziende','Privati','IVA','Shelf life','Azioni'],sortedProducts().map(p=>`<tr><td><strong>${esc(p.name)}</strong>${p.active===false?' <span class="pill">Non attivo</span>':''}<br><span class="muted">${esc(p.sku||'')}</span></td><td>${esc(p.format||'—')}</td><td>${esc(p.weight_g||'—')} g</td><td>${euro(standardUnitPrice('azienda',p))} + IVA</td><td>${euro(standardUnitPrice('privato',p))}</td><td>${esc(p.vat_rate)}%</td><td>${esc(p.shelf_life_days)} giorni</td><td>${isAdmin()?`<button class="small" onclick="productForm('${p.id}')">Modifica</button>`:''}</td></tr>`))}</section>`;
}
function ordersTable(orders){ orders=visibleOrders(orders);
  return table(['Data','Cliente','Tipo','Consegna/ritiro','Totale','Pagamento','Stato','Lotti','Azioni'],orders.map(o=>{
    const allocs=state.lot_allocations.filter(a=>a.order_id===o.id);
    const lotText=allocs.map(a=>`${allocationLotCode(a)} ×${a.quantity}`).join(', ')||'—';
    return `<tr><td>${fmtDate(o.created_at)}<br><span class="muted">richiesto ${fmtDate(o.requested_date)}</span></td><td>${esc(customerName(o.customer_id))}</td><td>${esc(state.customers.find(c=>c.id===o.customer_id)?.type||'')}</td><td>${esc(o.fulfillment)}</td><td><strong>${euro(o.total)}</strong></td><td>${orderPaidToggle(o,'orders')}</td><td>${statusPill(o.status)}</td><td>${esc(lotText)}</td>
    <td>${isAdmin()?`<button class="small" onclick="orderAdmin('${o.id}')">Gestisci</button>`:`<button class="small" onclick="orderDetails('${o.id}')">Dettagli</button>`} <button class="small" onclick="printOrder('${o.id}')">Stampa</button>${!isAdmin()&&o.status==='nuovo'?` <button class="small danger" onclick="cancelOwnOrder('${o.id}')">Annulla</button>`:''}</td></tr>`;
  }));
}
function viewOrders(){
  filters.orderStatus=normalizeOrderStatusFilter(filters.orderStatus); let orders=visibleOrders(pagination.orders.ids?pagination.orders.ids.map(id=>state.orders.find(o=>o.id===id)).filter(Boolean):(isAdmin()?state.orders:state.orders.filter(o=>o.customer_id===profile.customer_id)));
  const q=filters.orders.toLowerCase(); orders=orders.filter(o=>(filters.orderStatus==='tutti'||(filters.orderStatus==='aperti'?['nuovo','confermato','in_produzione','pronto'].includes(o.status):o.status===filters.orderStatus))&&orderPaymentMatches(o,filters.orderPayment)&&(!q||(customerName(o.customer_id)+' '+o.status+' '+o.requested_date+' '+orderPaymentLabel(o)).toLowerCase().includes(q)));
  const sorted=[...orders];
  if(!isAdmin()) return `<section class="page-intro"><div><span class="eyebrow">Menja i Mut</span><h2>I miei ordini</h2><p>Segui preparazione, lotti e stato di ogni ordine.</p></div><button class="primary big-btn" onclick="go('new-order')">+ Nuovo ordine</button></section>
  <div class="notice">${sorted.length} ordini mostrati${filters.orders||filters.orderStatus!=='tutti'||filters.orderPayment!=='tutti'?' con i filtri attivi':''}. <button class="small" onclick="clearOrderFilters()">Mostra tutti</button> <button class="small" onclick="refreshDashboardNow()">↻ Aggiorna</button></div>
  <div class="toolbar customer-toolbar"><input aria-label="Cerca ordini" placeholder="Cerca per data o stato…" value="${esc(filters.orders)}" oninput="filters.orders=this.value;scheduleOrdersSearch();render();restoreFocus(this)"><select aria-label="Filtro stato ordine" onchange="filters.orderStatus=this.value;refreshOrdersPage(true);render()">${['tutti','aperti','nuovo','confermato','in_produzione','pronto','consegnato','ritirato'].map(x=>`<option ${filters.orderStatus===x?'selected':''} value="${x}">${x==='aperti'?'da gestire (aperti)':x.replaceAll('_',' ')}</option>`).join('')}</select><select aria-label="Filtro pagamento ordine" onchange="filters.orderPayment=this.value;refreshOrdersPage(true);render()">${[['tutti','Pagati e da pagare'],['pagato','Solo pagati'],['da_pagare','Solo da pagare'],['parziale','Pagati in parte']].map(([v,l])=>`<option ${filters.orderPayment===v?'selected':''} value="${v}">${l}</option>`).join('')}</select></div>
  ${sorted.length?customerOrderCards(sorted):emptyState('Nessun ordine trovato','Prova a cambiare filtro oppure crea un nuovo ordine.','Nuovo ordine','new-order')}${loadMoreButton('orders','Carica altri ordini')}`;
  return `<div class="section-head"><h2>Ordini</h2><div class="row"><button onclick="clearOrderFilters()">Mostra tutti</button><button onclick="refreshDashboardNow()">↻ Aggiorna</button><button class="primary" onclick="go('new-order')">+ Nuovo ordine</button></div></div><div class="notice">${sorted.length} ordini mostrati${filters.orders||filters.orderStatus!=='tutti'||filters.orderPayment!=='tutti'?' con i filtri attivi (stato: '+esc(filters.orderStatus.replaceAll('_',' '))+')':''}. Gli ordini annullati spariscono automaticamente da Dashboard, elenco e storico.</div><div class="toolbar"><input aria-label="Cerca ordini" placeholder="Cerca cliente, data, stato…" value="${esc(filters.orders)}" oninput="filters.orders=this.value;scheduleOrdersSearch();render();restoreFocus(this)"><select aria-label="Filtro stato ordine" onchange="filters.orderStatus=this.value;refreshOrdersPage(true);render()">${['tutti','aperti','nuovo','confermato','in_produzione','pronto','consegnato','ritirato'].map(x=>`<option ${filters.orderStatus===x?'selected':''} value="${x}">${x==='aperti'?'da gestire (aperti)':x.replaceAll('_',' ')}</option>`).join('')}</select><select aria-label="Filtro pagamento ordine" onchange="filters.orderPayment=this.value;refreshOrdersPage(true);render()">${[['tutti','Pagati e da pagare'],['pagato','Solo pagati'],['da_pagare','Solo da pagare'],['parziale','Pagati in parte']].map(([v,l])=>`<option ${filters.orderPayment===v?'selected':''} value="${v}">${l}</option>`).join('')}</select></div>${ordersTable(sorted)}${loadMoreButton('orders','Carica altri ordini')}`;
}
function viewNewOrder(){
  const customer=isAdmin()?(state.customers.find(c=>c.id===pendingOrderCustomerId&&c.active!==false)||state.customers.find(c=>c.active!==false)||null):myCustomer();
  const type=customer?.type||'azienda';
  const product=mainProduct();
  const initialPrice=effectivePrice(customer,product);
  return `<section class="order-layout">
  <aside class="order-showcase"><img src="assets/logo-originale.jpg" alt="Logo originale Menja i Mut"><span class="eyebrow" id="showcaseProductName">${esc(product?.name||'Base pizza precotta classica')} · ${esc(product?.format||'Ø 30 cm')}</span><h2>Pronta da condire, fatta ad Alghero.</h2><p>Apri la busta, aggiungi sugo e mozzarella, un filo d’olio sul cornicione e inforna a 220–250°C per 4–8 minuti.</p>
  <div class="showcase-price"><strong id="showcasePrice">${euro(initialPrice.unit)}${type==='azienda'?' + IVA':''}</strong><span id="showcasePriceNote">${initialPrice.hasCustom?'il tuo prezzo personalizzato · ':''}${type==='azienda'?'a base · minimo 50 · consegna':'a base · minimo 2 · ritiro'}</span></div>
  <ol class="mini-steps"><li><span>1</span>Scegli quantità e data</li><li><span>2</span>Confermiamo l’ordine</li><li><span>3</span>${type==='azienda'?'Consegniamo in azienda':'Ritiri le tue basi'}</li></ol></aside>
  <div class="card order-form-card"><span class="eyebrow">${isAdmin()?'Ordine manuale':type==='azienda'?'Ordine azienda':'Ordine privato'}</span><h3>Nuovo ordine</h3><p class="muted" id="orderPriceSummary">${esc(priceSummary(customer,product))}${type==='azienda'?' · minimo 50 basi, consegna.':' · minimo 2 basi, ritiro.'}</p>
  <form id="orderForm" class="form-grid">
    ${isAdmin()?`<label>Cliente<select name="customer_id" required>${state.customers.filter(c=>c.active!==false).map(c=>`<option value="${c.id}" ${customer?.id===c.id?'selected':''}>${esc(c.name)} (${esc(c.type)}) · ${euro(effectivePrice(c,product).unit)}${c.type==='azienda'?' + IVA':''}</option>`).join('')}</select></label>`:''}
    <label class="full">Prodotto<select name="product_id" required>${sortedProducts(true).map(p=>`<option value="${p.id}" ${product?.id===p.id?'selected':''}>${esc(p.name)} ${esc(p.format||'')}</option>`).join('')}</select></label>
    <label>Quantità basi<span class="qty-stepper"><button type="button" aria-label="Diminuisci quantità" onclick="adjustQty(-1)">−</button><input name="quantity" type="number" inputmode="numeric" step="1" min="${type==='azienda'?50:2}" value="${type==='azienda'?50:2}" required><button type="button" aria-label="Aumenta quantità" onclick="adjustQty(1)">+</button></span><small id="quantityHint">${type==='azienda'?'Ordine minimo 50 basi':'Ordine minimo 2 basi: non puoi scegliere 1'}</small></label>
    ${datePickerField({name:'requested_date',label:'Data di '+(type==='azienda'?'consegna':'ritiro'),value:todayISO(),min:todayISO(),required:true,hint:'sceglila dal calendario, senza scriverla'})}
    ${isAdmin()?`<label>Fascia oraria interna <small>(facoltativa, non visibile al cliente)</small><input name="time_slot" placeholder="es. 10:00–12:00"></label>`:''}
    <label>Modalità<select name="fulfillment"><option value="${type==='azienda'?'consegna':'ritiro'}">${type==='azienda'?'Consegna':'Ritiro'}</option>${isAdmin()?'<option value="consegna">Consegna</option><option value="ritiro">Ritiro</option>':''}</select></label>
    <label class="full"><span id="orderNotesLabel">${type==='azienda'?'Indirizzo di consegna / note':'Note per il ritiro'}</span><textarea name="notes" rows="3" placeholder="${type==='azienda'?'Indirizzo, referente e note utili':'Eventuali note'}"></textarea></label>
    <div class="full order-simulation" id="orderSimulation" aria-live="polite"></div>
    <div class="full order-submit"><div><span>Totale simulazione</span><strong id="orderTotal">—</strong></div><div class="row"><button type="button" class="glass-btn big-btn" id="simulateOrderBtn">Simula senza salvare</button><button class="primary big-btn">Invia ordine</button></div></div>
  </form></div></section>`;
}
function bindNewOrder(){
  const form=$('#orderForm'); if(!form) return;
  const update=()=>{
    const customer=isAdmin()?state.customers.find(c=>c.id===form.customer_id?.value):myCustomer();
    const product=state.products.find(p=>p.id===form.product_id?.value);
    const sim=$('#orderSimulation');
    if(!customer||!product){
      $('#orderTotal').textContent='—';
      if(sim) sim.innerHTML=`<strong>Simulazione non disponibile</strong><span>${!customer?'Seleziona o approva prima un cliente.':'Nessun prodotto attivo: controlla Prodotti e listini.'}</span>`;
      return null;
    }
    const minQty=minimumOrderQuantity(customer);
    form.quantity.min=minQty;
    if(!Number.isFinite(Number(form.quantity.value))||Number(form.quantity.value)<minQty) form.quantity.value=minQty;
    const qty=Number(form.quantity.value||0);
    const hint=$('#quantityHint'); if(hint) hint.textContent=customer.type==='azienda'?'Ordine minimo 50 basi':'Ordine minimo 2 basi: non puoi scegliere 1';
    if(!isAdmin()) form.fulfillment.value=customer.type==='azienda'?'consegna':'ritiro';
    else if(!form.dataset.fulfillmentTouched) form.fulfillment.value=customer.type==='azienda'?'consegna':'ritiro';
    const notesLabel=$('#orderNotesLabel'); if(notesLabel) notesLabel.textContent=form.fulfillment.value==='consegna'?'Indirizzo di consegna / note':'Note per il ritiro';
    const dateLabel=form.querySelector('.date-field > span'); if(dateLabel) dateLabel.textContent=form.fulfillment.value==='consegna'?'Data di consegna':'Data di ritiro';
    form.notes.placeholder=form.fulfillment.value==='consegna'?'Indirizzo, referente e note utili':'Eventuali note';
    const price=effectivePrice(customer,product); const unit=price.unit;
    const subtotal=roundMoney(qty*unit);
    const vat=customer.type==='azienda'?roundMoney(subtotal*Number(product.vat_rate||0)/100):0;
    const total=roundMoney(subtotal+vat);
    $('#orderTotal').textContent=`${euro(total)}${customer.type==='azienda'?' IVA inclusa':''}`;
    const summary=$('#orderPriceSummary'); if(summary) summary.textContent=priceSummary(customer,product)+(customer.type==='azienda'?' · minimo 50 basi, consegna.':' · minimo 2 basi, ritiro, nessuna fascia oraria da scegliere.');
    const showcaseName=$('#showcaseProductName'); if(showcaseName) showcaseName.textContent=`${product.name} · ${product.format||''}`.trim();
    const showcase=$('#showcasePrice'); if(showcase) showcase.textContent=euro(unit)+(customer.type==='azienda'?' + IVA':'');
    const showcaseNote=$('#showcasePriceNote'); if(showcaseNote) showcaseNote.textContent=(price.hasCustom?'prezzo personalizzato · ':'')+(customer.type==='azienda'?'a base · minimo 50 · consegna':'a base · minimo 2 · ritiro');
    if(sim) sim.innerHTML=`<strong>Simulazione ordine</strong><span>${esc(customer.name)} · ${qty} × ${esc(product.name)} a ${euro(unit)}${customer.type==='azienda'?' + IVA':''}${price.hasCustom?' · prezzo personalizzato (listino '+euro(price.list)+(customer.type==='azienda'?' + IVA':'')+')':' · listino standard'}</span><span>Subtotale ${euro(subtotal)}${customer.type==='azienda'?' · IVA '+euro(vat):''} · <b>Totale ${euro(total)}</b></span><span>${form.fulfillment.value==='consegna'?'Consegna':'Ritiro'} · ${fmtDate(form.requested_date.value)}${isAdmin()?'':' · nessuna fascia oraria richiesta'} · ordine minimo ${minQty} basi</span>`;
    return {customer,product,qty,price,unit,subtotal,vat,total};
  };
  form.oninput=update;
  form.onchange=e=>{ if(e.target?.name==='fulfillment') form.dataset.fulfillmentTouched='1'; if(e.target?.name==='customer_id') delete form.dataset.fulfillmentTouched; update(); };
  const simulateBtn=$('#simulateOrderBtn');
  if(simulateBtn) simulateBtn.onclick=()=>{
    const result=update();
    if(!result){ toast('Simulazione non disponibile: controlla cliente e prodotto.'); return; }
    toast(`Simulazione pronta: ${result.qty} basi, totale ${euro(result.total)}. Nessun ordine salvato.`);
    $('#orderSimulation')?.scrollIntoView({behavior:'smooth',block:'center'});
  };
  update();
  form.onsubmit=async e=>{
    e.preventDefault();
    try{
      const customer=isAdmin()?state.customers.find(c=>c.id===form.customer_id.value):myCustomer();
      const product=state.products.find(p=>p.id===form.product_id.value);
      const qty=Number(form.quantity.value);
      if(!customer||!product) throw new Error('Cliente o prodotto mancante.');
      if(!Number.isInteger(qty)||qty<1) throw new Error('Inserisci una quantità intera valida.'); validateOrderMinimum(customer,[qty]); if(!form.requested_date.value) throw new Error('Scegli la data dal calendario.'); if(form.requested_date.value<todayISO()) throw new Error('La data scelta non può essere passata: scegline una dal calendario.'); if(form.fulfillment.value==='consegna'&&customer.type==='azienda'&&!(customer.delivery_address||customer.address||form.notes.value.trim())) throw new Error('Inserisci indirizzo di consegna nelle note o nella scheda cliente.'); const submitBtn=form.querySelector('button.primary'); submitBtn.disabled=true; submitBtn.textContent='Invio in corso…';
      const fulfillment=customer.type==='privato'&&!isAdmin()?'ritiro':form.fulfillment.value;
      const price=effectivePrice(customer,product); const unit=price.unit;
      const subtotal=roundMoney(qty*unit), vat=customer.type==='azienda'?roundMoney(subtotal*Number(product.vat_rate||0)/100):0;
      let order=null;
      if(HAS_SUPABASE && !auditMigrationMissing){
        const {data,error}=await sb.rpc('create_order_atomic',{
          p_customer_id:customer.id,p_product_id:product.id,p_quantity:qty,
          p_requested_date:form.requested_date.value,p_time_slot:isAdmin()?(form.time_slot?.value||null):null,
          p_fulfillment:fulfillment,p_address:customer.delivery_address||customer.address||form.notes.value||'',
          p_notes:form.notes.value||null
        });
        if(error && /function|schema cache|PGRST202/i.test(error.message||'')) auditMigrationMissing=true;
        else if(error) throw error;
        else order=data;
      }
      if(!order){
        order=await dbInsert('orders',{customer_id:customer.id,status:'nuovo',fulfillment,requested_date:form.requested_date.value,time_slot:isAdmin()?(form.time_slot?.value||null):null,address:customer.delivery_address||customer.address||'',notes:form.notes.value,subtotal,vat_total:vat,total:subtotal+vat,created_by:profile.id});
        const itemRow={order_id:order.id,product_id:product.id,product_name:product.name,quantity:qty,unit_price:unit,vat_rate:customer.type==='azienda'?product.vat_rate:0,list_unit_price:price.list,discount_percent_snapshot:price.hasCustom?price.discountPercent:null,custom_price_applied:price.hasCustom,price_note_snapshot:price.note||null};
        try{ await dbInsert('order_items',itemRow); }
        catch(itemError){
          try{
            if(!/list_unit_price|discount_percent_snapshot|custom_price_applied|price_note_snapshot|column/i.test(itemError.message||'')) throw itemError;
            const {list_unit_price,discount_percent_snapshot,custom_price_applied,price_note_snapshot,...basicItem}=itemRow;
            await dbInsert('order_items',basicItem);
          }catch(finalError){
            try{ await dbDelete('orders',order.id); }catch(_){ /* RLS cliente: la RPC audit evita ordini orfani */ }
            throw finalError;
          }
        }
        // Con Supabase la consegna/ritiro è creata dal trigger database: non duplicarla.
        if(!HAS_SUPABASE) await dbInsert('deliveries',{order_id:order.id,customer_id:customer.id,scheduled_date:form.requested_date.value,time_slot:isAdmin()?(form.time_slot?.value||null):null,address:customer.delivery_address||customer.address||form.notes.value||'',status:'da_preparare'});
        if(!isAdmin() && auditMigrationMissing){ const notification={recipient_role:'admin',recipient_customer_id:customer.id,title:'Nuovo ordine',body:`${customer.name}: ${qty} basi`,link_section:'orders',source_order_id:order.id}; try{ await dbInsert('notifications',notification); }catch(e){ if(/source_order_id|column/i.test(e.message||'')){ delete notification.source_order_id; await dbInsert('notifications',notification); } else throw e; } }
      }
      if(HAS_SUPABASE) await loadData();
      toast('Ordine inviato.'); section='orders'; render();
    }catch(err){ toast(friendlyError(err)); const b=form.querySelector('button.primary'); if(b){b.disabled=false;b.textContent='Invia ordine';} }
  };
}
function orderDetails(id){
  const o=state.orders.find(x=>x.id===id); if(!o||isCancelledOrder(o)){ removeCancelledOrderFromUi(id); return; }
  const items=orderItemsOf(id);
  const allocs=state.lot_allocations.filter(a=>a.order_id===id);
  const delivery=state.deliveries.find(d=>d.order_id===id);
  const invoice=orderInvoice(id);
  const payments=orderPayments(o);
  openModal('Dettaglio ordine',`<p><strong>${esc(customerName(o.customer_id))}</strong> · ${statusPill(o.status)}</p>
  <p class="muted">Ordinato il ${fmtDate(o.created_at)} · ${esc(o.fulfillment||'Ordine')} ${fmtDate(o.requested_date)}${isAdmin()&&o.time_slot?' · fascia interna '+esc(o.time_slot):''}</p>
  ${table(['Prodotto','Quantità','Prezzo','Totale'],items.map(i=>`<tr><td>${esc(i.product_name)}${i.custom_price_applied?`<br><span class="muted">Prezzo personalizzato${i.discount_percent_snapshot?' · sconto '+String(i.discount_percent_snapshot).replace('.',',')+'%':''}${i.list_unit_price?' · listino '+euro(i.list_unit_price):''}</span>`:''}</td><td>${i.quantity}</td><td>${euro(i.unit_price)}</td><td>${euro(i.quantity*i.unit_price)}</td></tr>`))}
  <p>Subtotale ${euro(o.subtotal)} · IVA ${euro(o.vat_total)} · <strong>Totale ${euro(o.total)}</strong></p>
  <dl class="customer-history-meta modal-order-meta">
    <div><dt>Consegna / ritiro</dt><dd>${esc(o.fulfillment||'—')} · ${fmtDate(delivery?.scheduled_date||o.requested_date)}${delivery?.status?' · '+esc(String(delivery.status).replaceAll('_',' ')):''}${delivery?.address||o.address?'<br>'+esc(delivery?.address||o.address):''}</dd></div>
    <div><dt>Lotti assegnati</dt><dd>${allocs.length?esc(allocs.map(a=>allocationLotCode(a)+' ×'+a.quantity).join(', ')):'Da assegnare'}</dd></div>
    <div><dt>Fattura</dt><dd>${invoice?esc(invoice.number||'Da numerare')+' · '+esc(String(invoice.status||'').replaceAll('_',' '))+' · scadenza '+fmtDate(invoice.due_date):'Non creata'}</dd></div>
    <div><dt>Pagamento</dt><dd>${orderPaidToggle(o,'details')}<br>${paymentHistoryHtml(o)}</dd></div>
    ${o.notes?`<div class="full"><dt>Note</dt><dd>${esc(o.notes)}</dd></div>`:''}
  </dl>
  <div class="row"><button onclick="printOrder('${o.id}')">Conferma ordine</button>${canRepeatCustomerOrder(o)?`<button class="primary" onclick="closeModal();repeatOrder('${o.id}')">Ripeti ordine</button>`:''}</div>`); document.querySelector('.modal')?.setAttribute('data-open-order-id',o.id);
}
function orderAdmin(id){
  const o=state.orders.find(x=>x.id===id); if(!o||isCancelledOrder(o)){ removeCancelledOrderFromUi(id); return; }
  const items=state.order_items.filter(i=>i.order_id===id);
  const needed=items.reduce((a,i)=>a+Number(i.quantity),0);
  const assigned=state.lot_allocations.filter(a=>a.order_id===id).reduce((a,x)=>a+Number(x.quantity),0);
  openModal('Gestisci ordine',`
    <p><strong>${esc(customerName(o.customer_id))}</strong> · ${needed} basi · assegnate ${assigned} · totale ${euro(o.total)}</p>
    <section class="order-payment-panel" aria-label="Pagamento ordine">
      <div>${orderPaidToggle(o,'admin')}<p class="muted">${orderPaymentInfo(o).invoices.length?'Fattura collegata: '+esc(orderPaymentInfo(o).invoices.map(i=>i.number||'da numerare').join(', ')):'Nessuna fattura collegata: spuntando Pagato viene creata automaticamente.'}</p></div>
      <div class="payment-history">${paymentHistoryHtml(o)}</div>
    </section>
    <form id="orderStatusForm" class="form-grid">
      <label>Stato<select name="status">${['nuovo','confermato','in_produzione','pronto','consegnato','ritirato','annullato'].map(s=>`<option value="${s}" ${o.status===s?'selected':''}>${s==='annullato'?'annullato · rimuovi ordine':s}</option>`).join('')}</select></label>
      ${datePickerField({name:'requested_date',label:'Data consegna / ritiro',value:o.requested_date||todayISO(),min:(o.requested_date&&o.requested_date<todayISO()?o.requested_date:todayISO()),required:true,hint:'sceglila dal calendario, senza scriverla'})}
      <label>Fascia<input name="time_slot" value="${esc(o.time_slot||'')}"></label>
      <div class="full row"><button class="primary">Salva ordine</button>${orderInvoice(o.id)?'':'<button type="button" onclick="createInvoiceFromOrder(\''+o.id+'\')">Crea fattura da ordine</button>'}</div>
    </form>
    <hr><h3>Scegli lotto</h3>
    <form id="allocForm" class="form-grid">
      <label>Lotto disponibile<select name="lot_id" required>${state.lots.filter(l=>Number(l.quantity_available)>0&&l.status==='in_magazzino'&&items.some(i=>i.product_id===l.product_id)).sort((a,b)=>String(a.expiry_date).localeCompare(String(b.expiry_date))).map(l=>`<option value="${l.id}">${esc(l.code)} · ${esc(productName(l.product_id))} · scad. ${fmtDate(l.expiry_date)} · disp. ${l.quantity_available}</option>`).join('')}</select></label>
      <label>Quantità<input name="quantity" type="number" min="1" step="1" max="${Math.max(1,needed-assigned)}" value="${Math.max(1,needed-assigned)}" required></label>
      <div class="full"><button class="primary">Assegna lotto</button></div>
    </form>
    <section class="section">${table(['Lotto','Scadenza','Quantità','Azioni'],state.lot_allocations.filter(a=>a.order_id===id).map(a=>`<tr><td>${esc(allocationLotCode(a))}${a.source_deleted_at?'<br><span class="muted">snapshot storico</span>':''}</td><td>${fmtDate(allocationLotExpiry(a))}</td><td>${a.quantity}</td><td><button class="small danger" onclick="removeAllocation('${a.id}','${id}')">Rimuovi</button></td></tr>`))}</section>`); document.querySelector('.modal')?.setAttribute('data-open-order-id',o.id);
  $('#orderStatusForm').onsubmit=async e=>{e.preventDefault();const f=new FormData(e.target);const nextStatus=f.get('status');if(nextStatus==='annullato'&&!confirm('Annullare questo ordine? Sparirà subito da Dashboard, elenco e storico; i lotti assegnati saranno liberati.'))return;const updated=await dbUpdate('orders',id,{status:nextStatus,requested_date:f.get('requested_date'),time_slot:f.get('time_slot')});if(nextStatus==='annullato'){removeCancelledOrderFromUi(id);if(HAS_SUPABASE)await loadData();removeCancelledOrderFromUi(id);toast('Ordine annullato e rimosso. Lotti liberati.');closeModal();render();return;}demoAwardFidelityForOrder(updated||state.orders.find(o=>o.id===id));if(HAS_SUPABASE)await loadData();toast('Ordine aggiornato.');closeModal();render();};
  $('#allocForm').onsubmit=async e=>{
    e.preventDefault();const f=new FormData(e.target);const lot=state.lots.find(l=>l.id===f.get('lot_id'));const qty=Number(f.get('quantity'));
    try{
      if(!lot) throw new Error('Nessun lotto disponibile per il prodotto ordinato: completa una produzione.');
      if(['annullato','consegnato','ritirato'].includes(o.status)) throw new Error('Ordine chiuso: allocazione non consentita.');
      const orderedForProduct=items.filter(i=>i.product_id===lot.product_id).reduce((a,i)=>a+Number(i.quantity||0),0);
      const assignedForProduct=state.lot_allocations.filter(a=>a.order_id===id&&(a.product_id_snapshot||state.lots.find(l=>l.id===a.lot_id)?.product_id)===lot.product_id).reduce((a,x)=>a+Number(x.quantity||0),0);
      if(!orderedForProduct) throw new Error('Il lotto è di un prodotto diverso da quello ordinato.');
      if(!Number.isInteger(qty)||qty<1) throw new Error('Inserisci una quantità intera maggiore di zero.');
      if(assignedForProduct+qty>orderedForProduct) throw new Error('Allocazione oltre la quantità ordinata di questo prodotto ('+(orderedForProduct-assignedForProduct)+' residue).');
      if(qty>Number(lot.quantity_available)) throw new Error('Quantità superiore alla giacenza del lotto.'); if(lot.expiry_date<todayISO()) throw new Error('Questo lotto risulta scaduto: non può essere assegnato.');
      if(HAS_SUPABASE){ await rpcOrFallback('allocate_lot',{p_order_id:id,p_lot_id:lot.id,p_quantity:qty},async()=>{const existing=state.lot_allocations.find(a=>a.order_id===id&&a.lot_id===lot.id); if(existing) await dbUpdate('lot_allocations',existing.id,{quantity:Number(existing.quantity)+qty}); else await dbInsert('lot_allocations',{order_id:id,lot_id:lot.id,quantity:qty,lot_code_snapshot:lot.code,product_id_snapshot:lot.product_id,product_name_snapshot:productName(lot.product_id),production_id_snapshot:lot.production_id,production_date_snapshot:lot.production_date,expiry_date_snapshot:lot.expiry_date}); await dbUpdate('lots',lot.id,{quantity_available:Number(lot.quantity_available)-qty,status:Number(lot.quantity_available)-qty<=0?'esaurito':lot.status});}); await loadData(); }
      else { const existing=state.lot_allocations.find(a=>a.order_id===id&&a.lot_id===lot.id);
        if(existing) await dbUpdate('lot_allocations',existing.id,{quantity:Number(existing.quantity)+qty});
        else await dbInsert('lot_allocations',{order_id:id,lot_id:lot.id,quantity:qty,lot_code_snapshot:lot.code,product_id_snapshot:lot.product_id,product_name_snapshot:productName(lot.product_id),production_id_snapshot:lot.production_id,production_date_snapshot:lot.production_date,expiry_date_snapshot:lot.expiry_date});
        await dbUpdate('lots',lot.id,{quantity_available:Number(lot.quantity_available)-qty,status:Number(lot.quantity_available)-qty<=0?'esaurito':lot.status}); }
      toast('Lotto assegnato.'); closeModal(); render();
    }catch(err){toast(friendlyError(err));}
  };
}
async function removeAllocation(id,orderId){
  const a=state.lot_allocations.find(x=>x.id===id); if(!a) return;
  if(HAS_SUPABASE){ try{await rpcOrFallback('remove_lot_allocation',{p_allocation_id:id},async()=>{const lot=state.lots.find(l=>l.id===a.lot_id); if(lot) await dbUpdate('lots',lot.id,{quantity_available:Math.min(Number(lot.quantity_initial||0),Number(lot.quantity_available)+Number(a.quantity)),status:'in_magazzino'}); await dbDelete('lot_allocations',id);});}catch(e){toast(friendlyError(e));return;} await loadData(); }
  else { const lot=state.lots.find(l=>l.id===a.lot_id); if(lot) await dbUpdate('lots',lot.id,{quantity_available:Math.min(Number(lot.quantity_initial||0),Number(lot.quantity_available)+Number(a.quantity)),status:'in_magazzino'}); await dbDelete('lot_allocations',id); }
  closeModal(); render();
}


/* Produzione rapida (ispirata a shop-floor Odoo/Katana/MRPeasy/FlexiBake):
   una schermata, preset ricetta, stepper grande, semaforo ingredienti,
   lotto/scadenza automatici, fasi/timer opzionali, dettagli collassati. */
let prodDraft=null, prodTimerInt=null;
function prodRecipeStore(){ try{return JSON.parse(localStorage.getItem('menja-prod-recipes')||'{}')}catch{return{}} }
function prodDefaultPerBase(ing){
  const n=prodIngredientNorm(ing), u=(ing.unit||'kg').toLowerCase();
  const kg=v=>u==='g'?v*1000:u==='kg'||u==='l'||u==='lt'?v:0;
  if(prodIsFlour(ing)) return kg(0.167);
  if(/acqua/.test(n)) return kg(0.105);
  if(/sale/.test(n)) return kg(0.005);
  if(/lievito/.test(n)) return kg(0.002);
  if(prodPackagingRole(ing)) return 0; // busta/assorbitore: 1/base buona solo per il candidato principale (prodRecipe)
  if(/etichetta/.test(n)) return 1;
  return 0;
}
function prodRecipe(productId){
  const saved=prodRecipeStore()[productId]||{};
  const dbRows=(state.product_recipe_items||[]).filter(r=>r.product_id===productId);
  const dbMap=Object.fromEntries(dbRows.map(r=>[r.ingredient_id,Number(r.quantity_per_base||0)]));
  // Confezionamento automatico: se nessuna busta/assorbitore ha una quantità
  // esplicita in ricetta, il candidato principale di magazzino vale 1 per base
  // buona. Quantità esplicite (anche 0 = Non usato) vengono sempre rispettate;
  // più quantità esplicite >0 restano tutte in ricetta.
  const packagingDefaultIds=new Set();
  for(const role of Object.keys(PACKAGING_ROLE_LABELS)){
    const candidates=prodPackagingCandidates(role,productId);
    if(candidates.length&&candidates[0].explicitPer===null&&!candidates.some(c=>c.explicitPer!==null&&c.explicitPer>0)) packagingDefaultIds.add(candidates[0].ing.id);
  }
  return state.ingredients.filter(i=>i.active!==false).map(ing=>{
    const hasDb=Object.prototype.hasOwnProperty.call(dbMap,ing.id);
    const hasSaved=saved[ing.id]!==undefined;
    const per=hasDb?dbMap[ing.id]:(hasSaved?Number(saved[ing.id]):(packagingDefaultIds.has(ing.id)?1:prodDefaultPerBase(ing)));
    const allLots=state.ingredient_lots.filter(l=>l.ingredient_id===ing.id)
      .sort((a,b)=>String(a.expiry_date||'9999').localeCompare(String(b.expiry_date||'9999'))||String(a.received_date||'').localeCompare(String(b.received_date||'')));
    const lots=allLots.filter(l=>Number(l.quantity_available)>0&&(!l.expiry_date||l.expiry_date>=todayISO())&&!['blocked','recall'].includes(l.recall_status));
    const avail=lots.reduce((a,l)=>a+Number(l.quantity_available),0);
    const packagingRole=prodPackagingRole(ing);
    return {ing,per,lots,allLots,avail,packagingRole,packagingPrimary:!!packagingRole&&(packagingDefaultIds.has(ing.id)||per>0)};
  }).filter(r=>r.per>0);
}
function prodIngredientRows(productId){
  const recipe=prodRecipe(productId), byId=Object.fromEntries(recipe.map(r=>[r.ing.id,r]));
  return state.ingredients.filter(i=>i.active!==false).map(ing=>{
    if(byId[ing.id]) return {...byId[ing.id],inRecipe:true};
    const allLots=state.ingredient_lots.filter(l=>l.ingredient_id===ing.id)
      .sort((a,b)=>String(a.expiry_date||'9999').localeCompare(String(b.expiry_date||'9999'))||String(a.received_date||'').localeCompare(String(b.received_date||'')));
    const lots=allLots.filter(l=>Number(l.quantity_available)>0&&(!l.expiry_date||l.expiry_date>=todayISO())&&!['blocked','recall'].includes(l.recall_status));
    return {ing,per:0,lots,allLots,avail:lots.reduce((a,l)=>a+Number(l.quantity_available),0),inRecipe:false};
  });
}
/* Calcolatore impasto: formule e validazioni dal file massimo_JS.js fornito da Massimo.
   Precisazione Massimo: pasta di riporto NO (sempre 0, nascosta, nessuno scarico);
   i "grassi" del file sono OLIO. */
function prodIngredientNorm(ing){ return String(ing?.name||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/[^a-z0-9]+/g,' ').trim(); }
function prodIsFlour(ing){ return /(^| )(farina|semola)( |$)/.test(prodIngredientNorm(ing)); }
function prodDoughRole(ing){
  const n=' '+prodIngredientNorm(ing)+' ';
  if(/ pasta di riporto | riporto /.test(n)) return 'pdr';
  if(prodIsFlour(ing)) return 'flour';
  if(/ acqua /.test(n)) return 'water';
  if(/ sale /.test(n)) return 'salt';
  if(/ lievito /.test(n)) return 'yeast';
  if(/ olio /.test(n)) return 'oil';
  return 'other';
}
function prodWarehouseIngredients(){ return state.ingredients.filter(i=>i.active!==false&&prodDoughRole(i)!=='pdr'); }
/* Confezionamento: buste e assorbitori di magazzino riconosciuti dal nome,
   anche al plurale (es. "BUSTE SIGILLATURA", "ASSORBITORI D OSSIGENO").
   Default: 1 per base buona (quantità - scarti), selezionato Usa. */
const PACKAGING_ROLE_LABELS={bag:'Busta',absorber:'Assorbitore'};
function prodPackagingRole(ing){
  const n=' '+prodIngredientNorm(ing)+' ';
  if(/ (assorbitore|assorbitori|assorbente|assorbenti|oxygen absorber|oxygen absorbers) /.test(n)||/ assorbitor[ei] .*ossigeno /.test(n)) return 'absorber';
  if(/ (busta|buste|bustina|bustine|sacchetto|sacchetti|sacco|sacchi) /.test(n)) return 'bag';
  return null;
}
function prodPackagingCandidates(role,productId=prodDraft?.product_id||''){
  const saved=prodRecipeStore()[productId]||{};
  const dbMap=Object.fromEntries((state.product_recipe_items||[]).filter(r=>r.product_id===productId).map(r=>[r.ingredient_id,Number(r.quantity_per_base||0)]));
  return prodWarehouseIngredients().filter(i=>prodPackagingRole(i)===role).map(ing=>{
    const n=prodIngredientNorm(ing);
    const explicitPer=Object.prototype.hasOwnProperty.call(dbMap,ing.id)?dbMap[ing.id]:(saved[ing.id]!==undefined?Number(saved[ing.id]):null);
    const avail=state.ingredient_lots.filter(l=>l.ingredient_id===ing.id&&Number(l.quantity_available)>0&&(!l.expiry_date||l.expiry_date>=todayISO()))
      .reduce((a,l)=>a+Number(l.quantity_available||0),0);
    const unit=String(ing.unit||'').toLowerCase();
    const score=(role==='bag'&&/^(busta|buste|sacchetto|sacchetti)\b/.test(n)?60:0)
      +(role==='absorber'&&/^assorbitor[ei]\b/.test(n)?60:0)
      +(role==='bag'&&/sigillatura|barriera|pp|bx/.test(n)?15:0)
      +(role==='absorber'&&/ossigeno|oxygen/.test(n)?15:0)
      +(unit==='pz'||unit==='pezzi'?20:0)
      +(avail>0?15:0);
    return {ing,score,avail,explicitPer};
  }).sort((a,b)=>b.score-a.score||b.avail-a.avail||String(a.ing.name).localeCompare(String(b.ing.name),'it'));
}
function prodPackagingPrimaryId(role,productId=prodDraft?.product_id||''){ return prodPackagingCandidates(role,productId)[0]?.ing.id||''; }
function prodRoleCandidates(role){
  const rows=Object.fromEntries(prodIngredientRows(prodDraft?.product_id||'').map(r=>[r.ing.id,r]));
  return prodWarehouseIngredients().filter(i=>prodDoughRole(i)===role).map(ing=>{
    const n=prodIngredientNorm(ing), exact={water:'acqua',salt:'sale',oil:'olio',yeast:'lievito'}[role];
    const score=(n===exact?100:n.startsWith(exact+' ')?60:20)+(rows[ing.id]?.avail>0?15:0)+(rows[ing.id]?.per>0?10:0)+(rows[ing.id]?.lots?.length?5:0);
    return {ing,score,avail:rows[ing.id]?.avail||0};
  }).sort((a,b)=>b.score-a.score||b.avail-a.avail||String(a.ing.name).localeCompare(String(b.ing.name),'it'));
}
function prodAutoRoleIngredient(role){ return prodRoleCandidates(role)[0]?.ing.id||''; }
const DOUGH_ROLE_LABELS={water:'Acqua',salt:'Sale',oil:'Olio',yeast:'Lievito'};
function doughDefaults(){ return {enabled:true,weight_g:280,hydration:63,salt_g_l:50,leavening_hours:24,fridge_hours:0,temperature:20,oil_g_l:0,blend:{},roles:{},roleSelected:{water:true,salt:true,oil:true,yeast:true}}; }
function doughStore(){ try{return JSON.parse(localStorage.getItem('menja-dough-settings')||'{}')}catch{return{}} }
function doughSavedSettings(productId){
  const row=(state.product_dough_settings||[]).find(r=>r.product_id===productId);
  if(row?.settings&&typeof row.settings==='object') return row.settings;
  return doughStore()[productId]||null;
}
function doughInit(productId,saved=null){
  const base={...doughDefaults(),...(saved||{})};
  delete base.pan; // Compatibilità: vecchie produzioni/impostazioni con teglia vengono ricalcolate senza teglia.
  base.enabled=base.enabled!==false;
  base.blend={...(saved?.blend||{})}; base.roles={...(saved?.roles||{})};
  base.roleSelected={...doughDefaults().roleSelected,...(saved?.roleSelected||{})};
  // Tutti gli ingredienti attivi di magazzino entrano automaticamente in ricetta:
  // farine nel blend (nuove = Non usato 0%, senza rompere il totale 100%),
  // acqua/sale/olio/lievito collegati per categoria riconosciuta dal nome.
  const warehouseFlours=prodWarehouseIngredients().filter(prodIsFlour);
  base.blend=Object.fromEntries(Object.entries(base.blend).filter(([id])=>warehouseFlours.some(i=>i.id===id)));
  if(!Object.keys(base.blend).length){
    const flours=prodRecipe(productId).filter(r=>prodIsFlour(r.ing));
    const total=flours.reduce((a,r)=>a+r.per,0);
    if(flours.length&&total>0) for(const r of flours) base.blend[r.ing.id]={selected:true,percent:Math.round(r.per/total*10000)/100};
    else if(warehouseFlours[0]) base.blend[warehouseFlours[0].id]={selected:true,percent:100};
  }
  for(const ing of warehouseFlours) if(!base.blend[ing.id]) base.blend[ing.id]={selected:false,percent:0};
  for(const role of Object.keys(DOUGH_ROLE_LABELS)){
    const savedIng=prodWarehouseIngredients().find(i=>i.id===base.roles[role]);
    if(!savedIng||prodDoughRole(savedIng)!==role) base.roles[role]=prodAutoRoleIngredient(role);
  }
  return base;
}
function doughEnsure(){
  if(!prodDraft) prodDraftInit();
  prodDraft.dough=doughInit(prodDraft.product_id,prodDraft.dough||doughSavedSettings(prodDraft.product_id));
  return prodDraft.dough;
}
function doughCalculate(params,panielli){
  const num=v=>Number(String(v??'').replace(',','.'));
  const p={weight_g:num(params.weight_g),hydration:num(params.hydration),salt_g_l:num(params.salt_g_l),
    leavening_hours:num(params.leavening_hours),fridge_hours:num(params.fridge_hours),
    temperature:num(params.temperature),oil_g_l:num(params.oil_g_l)};
  const errors={};
  if(!Number.isInteger(panielli)||panielli<1) errors.panielli='Panielli: numero intero minimo 1';
  if(!(p.weight_g>0)) errors.weight_g='Peso paniello: maggiore di 0';
  if(!(p.hydration>=50&&p.hydration<=100)) errors.hydration='Idratazione: tra 50 e 100%';
  if(!(p.salt_g_l>=0&&p.salt_g_l<=70)) errors.salt_g_l='Sale: tra 0 e 70 g/L';
  if(!(p.leavening_hours>=3&&p.leavening_hours<=96)) errors.leavening_hours='Ore lievitazione: tra 3 e 96';
  if(!(p.fridge_hours===0||(p.fridge_hours>0&&p.fridge_hours<=p.leavening_hours-1))) errors.fridge_hours='Ore frigo: 0 oppure non oltre ore lievitazione − 1';
  if(!(p.temperature>=15&&p.temperature<=35)) errors.temperature='Temperatura: tra 15 e 35 °C';
  if(!(p.oil_g_l>=0&&p.oil_g_l<=150)) errors.oil_g_l='Olio: tra 0 e 150 g/L';
  if(Object.keys(errors).length) return {valid:false,errors,params:p,outputs:null};
  // Formule dal file (grassi = olio; pasta di riporto = 0 e teglia sempre esclusa per scelta Massimo).
  const c=p.leavening_hours-9*p.fridge_hours/10;
  const N=81.4206918743428+78.3939060802556*Math.log(p.leavening_hours);
  const forza=10*Math.round(N/10);
  const h=2250*(1+p.salt_g_l/200)*(1+p.oil_g_l/300)/((4.2*p.hydration-80-.0305*p.hydration*p.hydration)*Math.pow(p.temperature,2.5)*Math.pow(c,1.2));
  const totalePanielliInGr=panielli*p.weight_g;
  const C=p.hydration*(p.salt_g_l+p.oil_g_l)+1e3*(p.hydration+100);
  const pastaDiRiportoInGrammi=0;
  const farinaRaw=1e5*(totalePanielliInGr-pastaDiRiportoInGrammi)/C;
  const outputs={
    forza,
    flour_g:Number(farinaRaw.toFixed(0)),
    water_g:Number((1e3*p.hydration*(totalePanielliInGr-pastaDiRiportoInGrammi)/C).toFixed(0)),
    salt_g:Number((p.salt_g_l*p.hydration*(totalePanielliInGr-pastaDiRiportoInGrammi)/C).toFixed(0)),
    oil_g:Number((p.oil_g_l*p.hydration*(totalePanielliInGr-pastaDiRiportoInGrammi)/C).toFixed(0)),
    yeast_g:Number((farinaRaw*h).toFixed(2))
  };
  return {valid:true,errors:{},params:p,outputs};
}
function doughBlendTotal(dough){ return Math.round(Object.values(dough?.blend||{}).filter(x=>x.selected).reduce((a,x)=>a+(Number(x.percent)||0),0)*100)/100; }
function doughGramsToUnit(grams,unit){
  const u=String(unit||'kg').toLowerCase();
  if(u==='kg'||u==='l'||u==='lt') return prodRound(grams/1000);
  if(u==='g'||u==='ml') return prodRound(grams);
  return prodRound(grams/1000);
}
function doughRows(productId,qty,dough){
  if(!dough?.enabled) return [];
  const calc=doughCalculate(dough,Math.trunc(Number(qty)||0));
  const baseRows=Object.fromEntries(prodIngredientRows(productId).map(r=>[r.ing.id,r]));
  const rows=[];
  for(const [ingId,b] of Object.entries(dough.blend||{})){
    const r=baseRows[ingId]; if(!r) continue;
    const percent=Number(b.percent)||0;
    const grams=calc.valid?calc.outputs.flour_g*percent/100:0;
    const needTotal=doughGramsToUnit(grams,r.ing.unit);
    rows.push({...r,inRecipe:true,selected:!!b.selected,extra:false,doughRole:'flour',blendPercent:percent,needTotal,per:qty>0?needTotal/qty:0});
  }
  for(const role of Object.keys(DOUGH_ROLE_LABELS)){
    const grams=calc.valid?calc.outputs[role+'_g']:0;
    // Anche con più candidati stessa categoria: tutti compaiono automaticamente;
    // solo quello collegato (precompilato, modificabile) riceve la quantità del calcolo.
    for(const ing of prodWarehouseIngredients().filter(i=>prodDoughRole(i)===role)){
      const r=baseRows[ing.id]; if(!r) continue;
      const linked=dough.roles?.[role]===ing.id;
      const needTotal=linked?doughGramsToUnit(grams,r.ing.unit):0;
      rows.push({...r,inRecipe:true,selected:linked&&dough.roleSelected?.[role]!==false,extra:false,doughRole:role,roleLinked:linked,needTotal,per:qty>0?needTotal/qty:0});
    }
  }
  return rows;
}
function doughManagedIds(dough){
  if(!dough?.enabled) return new Set();
  return new Set([...Object.keys(dough.blend||{}),...Object.values(dough.roles||{}).filter(Boolean)]);
}
function prodNeed(r,produced){ return r.needTotal!==undefined&&r.needTotal!==null?prodRound(r.needTotal):prodRound(r.per*produced); }
function doughValidation(dough,qty){
  if(!dough?.enabled) return [];
  const calc=doughCalculate(dough,Math.trunc(Number(qty)||0));
  const errs=Object.values(calc.errors);
  const total=doughBlendTotal(dough);
  if(total!==100) errs.push(`Percentuali farine selezionate: totale ${String(total).replace('.',',')}% — deve essere 100%`);
  if(calc.valid){
    if(!Object.entries(dough.blend||{}).some(([id,b])=>b.selected&&state.ingredients.some(i=>i.id===id))) errs.push('Seleziona almeno una farina nel blend');
    for(const role of ['salt','oil','yeast']) if(calc.outputs[role+'_g']>0&&!dough.roles?.[role]) errs.push(`Collega l’ingrediente ${DOUGH_ROLE_LABELS[role]} nel calcolatore`);
  }
  return errs;
}
function doughPayload(){
  const dough=doughEnsure(), calc=doughCalculate(dough,Math.trunc(Number(prodDraft.qty)||0));
  return {params:{weight_g:Number(dough.weight_g),hydration:Number(dough.hydration),salt_g_l:Number(dough.salt_g_l),leavening_hours:Number(dough.leavening_hours),fridge_hours:Number(dough.fridge_hours),temperature:Number(dough.temperature),oil_g_l:Number(dough.oil_g_l),panielli:Math.trunc(Number(prodDraft.qty)||0)},
    outputs:calc.valid?calc.outputs:null,blend:dough.blend,roles:dough.roles,roleSelected:dough.roleSelected,enabled:!!dough.enabled};
}
async function doughSaveSettings(){
  const dough=doughEnsure(), productId=prodDraft.product_id;
  const settings={enabled:!!dough.enabled,weight_g:Number(dough.weight_g),hydration:Number(dough.hydration),salt_g_l:Number(dough.salt_g_l),leavening_hours:Number(dough.leavening_hours),fridge_hours:Number(dough.fridge_hours),temperature:Number(dough.temperature),oil_g_l:Number(dough.oil_g_l),blend:dough.blend,roles:dough.roles,roleSelected:dough.roleSelected};
  const store=doughStore(); store[productId]=settings; localStorage.setItem('menja-dough-settings',JSON.stringify(store));
  if(HAS_SUPABASE){
    try{
      const {error}=await sb.from('product_dough_settings').upsert({product_id:productId,settings,updated_at:new Date().toISOString()});
      if(error) throw error;
      doughMigrationMissing=false;
      const rows=(state.product_dough_settings||[]).filter(r=>r.product_id!==productId);
      rows.push({product_id:productId,settings,updated_at:new Date().toISOString()}); state.product_dough_settings=rows;
    }catch(e){ doughMigrationMissing=isMissingSchemaObject(e,['product_dough_settings']); toast(doughMigrationMissing?'Calcolo salvato sul dispositivo. Esegui la migrazione calcolatore impasto per sincronizzarlo tra dispositivi.':'Calcolo salvato sul dispositivo; sincronizzazione non riuscita: '+friendlyError(e)); }
  }
  return settings;
}
function prodDoughSet(k,val){
  const dough=doughEnsure();
  if(k==='pan') return render(); // Opzione rimossa: ignora eventuali chiamate residue.
  dough[k]=k==='enabled'?!!val:Number(String(val).replace(',','.'));
  const store=doughStore(); store[prodDraft.product_id]={...dough}; localStorage.setItem('menja-dough-settings',JSON.stringify(store));
  render();
}
function prodDoughRoleSet(role,ingId){ const dough=doughEnsure(); dough.roles[role]=ingId; render(); }
function prodBlendPercent(ingId,val){
  const dough=doughEnsure(); const cur=dough.blend[ingId]||{selected:true,percent:0};
  cur.selected=true; cur.percent=Math.max(0,Number(String(val).replace(',','.'))||0); dough.blend[ingId]=cur; render();
}
function prodUi(){ if(!prodDraft)prodDraftInit(); if(!prodDraft.ui)prodDraft.ui={s1:true,s2:false,s3:true,s4:false,unused:false}; return prodDraft.ui; }
function prodSectionToggle(k){ const ui=prodUi(); ui[k]=!ui[k]; render(); }
function prodBlendEqual(){
  const dough=doughEnsure(); const ids=Object.entries(dough.blend||{}).filter(([,x])=>x.selected).map(([id])=>id);
  if(!ids.length) return toast('Seleziona almeno una farina.');
  const each=Math.floor(10000/ids.length)/100; let assigned=0;
  ids.forEach((id,i)=>{ const val=i===ids.length-1?Math.round((100-assigned)*100)/100:each; dough.blend[id].percent=val; assigned=Math.round((assigned+val)*100)/100; });
  render();
}
function prodAddFlour(){
  const ingId=document.getElementById('prod-add-flour')?.value; if(!ingId) return toast('Scegli la farina da aggiungere al blend.');
  const dough=doughEnsure(); dough.blend[ingId]={selected:true,percent:dough.blend[ingId]?.percent||0}; render();
}
function prodSelectionInit(productId){
  const sel={}, recipe=Object.fromEntries(prodRecipe(productId).map(r=>[r.ing.id,r]));
  for(const ing of prodWarehouseIngredients()){
    const r=recipe[ing.id];
    sel[ing.id]={selected:!!r,per:r?.per||0,extra:false};
  }
  return sel;
}
function prodEnsureSelection(){
  if(!prodDraft) prodDraftInit();
  if(!prodDraft.ingredientSelection) prodDraft.ingredientSelection=prodSelectionInit(prodDraft.product_id);
  // Nuovi ingredienti attivi in magazzino: aggiunti automaticamente, senza duplicati.
  const recipe=Object.fromEntries(prodRecipe(prodDraft.product_id).map(r=>[r.ing.id,r]));
  for(const ing of prodWarehouseIngredients()) if(!prodDraft.ingredientSelection[ing.id])
    prodDraft.ingredientSelection[ing.id]={selected:prodDraft.selectionExplicit?false:!!recipe[ing.id],per:recipe[ing.id]?.per||0,extra:false};
  return prodDraft.ingredientSelection;
}
function prodSelectedRecipe(){
  return prodCandidateRows().filter(r=>r.selected);
}
function prodCandidateRows(){
  const sel=prodEnsureSelection(), dough=doughEnsure(), managed=doughManagedIds(dough);
  const doughList=doughRows(prodDraft.product_id,Math.trunc(Number(prodDraft.qty)||0),dough);
  const others=prodIngredientRows(prodDraft.product_id)
    .filter(r=>!managed.has(r.ing.id)&&prodDoughRole(r.ing)==='other')
    .map(r=>{
      const packagingRole=prodPackagingRole(r.ing);
      const per=sel[r.ing.id]?.per!==undefined&&sel[r.ing.id]?.per!==null?Number(sel[r.ing.id].per)||0:r.per;
      return {...r,selected:!!sel[r.ing.id]?.selected,per,extra:!!sel[r.ing.id]?.extra,packagingRole,
        packagingPrimary:!!packagingRole&&(r.packagingPrimary||per>0||prodPackagingPrimaryId(packagingRole,prodDraft.product_id)===r.ing.id)};
    })
    .sort((a,b)=>({bag:0,absorber:1}[a.packagingRole]??2)-({bag:0,absorber:1}[b.packagingRole]??2));
  const seen=new Set();
  return [...doughList,...others].filter(r=>!seen.has(r.ing.id)&&seen.add(r.ing.id));
}
function prodIngredientToggle(ingId){
  const dough=doughEnsure();
  const doughRow=doughRows(prodDraft.product_id,Math.trunc(Number(prodDraft.qty)||0),dough).find(r=>r.ing.id===ingId);
  if(doughRow){
    if(doughRow.selected&&prodDraft.id&&state.production_ingredient_usages.some(u=>u.production_id===prodDraft.id&&state.ingredient_lots.some(l=>l.id===u.ingredient_lot_id&&l.ingredient_id===ingId)))
      return toast('Questo ingrediente è già stato scaricato in questa produzione: resta selezionato per non perdere la tracciabilità.');
    if(doughRow.doughRole==='flour') dough.blend[ingId].selected=!dough.blend[ingId].selected;
    else if(!doughRow.roleLinked){ dough.roles[doughRow.doughRole]=ingId; dough.roleSelected[doughRow.doughRole]=true; }
    else dough.roleSelected[doughRow.doughRole]=dough.roleSelected[doughRow.doughRole]===false;
    if(prodDraft.lotSelections?.[ingId]) prodDraft.lotSelections[ingId].open=false;
    render(); return;
  }
  const sel=prodEnsureSelection();
  const ing=state.ingredients.find(i=>i.id===ingId);
  const packagingRole=prodPackagingRole(ing);
  const cur=sel[ingId]||{selected:false,per:prodIngredientRows(prodDraft.product_id).find(r=>r.ing.id===ingId)?.per||0,extra:false};
  if(cur.selected&&prodDraft.id&&state.production_ingredient_usages.some(u=>u.production_id===prodDraft.id&&state.ingredient_lots.some(l=>l.id===u.ingredient_lot_id&&l.ingredient_id===ingId))){
    return toast('Questo ingrediente è già stato scaricato in questa produzione: resta selezionato per non perdere la tracciabilità.');
  }
  cur.selected=!cur.selected;
  if(packagingRole&&cur.selected){
    if(!(Number(cur.per)>0)) cur.per=1; // default confezionamento: 1 per base buona
    // Alternative della stessa categoria (es. due tipi di busta): ne resta
    // selezionata una, così non si scaricano 100 + 100 per errore. Un'alternativa
    // già scaricata in questa produzione resta selezionata per tracciabilità.
    for(const other of prodWarehouseIngredients().filter(i=>i.id!==ingId&&prodPackagingRole(i)===packagingRole)){
      const otherSel=sel[other.id]; if(!otherSel?.selected) continue;
      const consumed=prodDraft.id&&state.production_ingredient_usages.some(u=>u.production_id===prodDraft.id&&state.ingredient_lots.some(l=>l.id===u.ingredient_lot_id&&l.ingredient_id===other.id));
      if(!consumed){ otherSel.selected=false; if(prodDraft.lotSelections?.[other.id]) prodDraft.lotSelections[other.id].open=false; }
    }
  }
  sel[ingId]=cur;
  if(!cur.selected&&prodDraft.lotSelections?.[ingId]) prodDraft.lotSelections[ingId].open=false;
  render();
}
function prodIngredientPer(ingId,val){
  const sel=prodEnsureSelection();
  const cur=sel[ingId]||{selected:true,per:0,extra:true};
  cur.selected=true; cur.per=Math.max(0,Number(String(val).replace(',','.'))||0);
  sel[ingId]=cur; render();
}
function prodAddExtraIngredient(){
  const el=document.getElementById('prod-extra-ingredient');
  const ingId=el?.value; if(!ingId) return toast('Scegli l’ingrediente extra da aggiungere.');
  const ing=state.ingredients.find(i=>i.id===ingId);
  if(ing&&prodIsFlour(ing)){ const dough=doughEnsure(); dough.blend[ingId]={selected:true,percent:dough.blend[ingId]?.percent||0}; render(); return; }
  const sel=prodEnsureSelection();
  sel[ingId]={selected:true,per:sel[ingId]?.per||0,extra:true};
  if(!prodDraft.lotSelections) prodDraft.lotSelections={};
  prodDraft.lotSelections[ingId]={mode:'manual',picks:prodDraft.lotSelections[ingId]?.picks||{},open:true};
  render();
}
function prodSelectionPayload(){
  return prodSelectedRecipe().map(r=>({ingredient_id:r.ing.id,name:r.ing.name,unit:r.ing.unit||'',quantity_per_base:r.per,quantity_total:r.needTotal??null,dough_role:r.doughRole||null,packaging_role:r.packagingRole||prodPackagingRole(r.ing),blend_percent:r.blendPercent??null,extra:!!r.extra}));
}
function prodDraftInit(){
  const prod=sortedProducts(true)[0]||sortedProducts()[0];
  const last=[...state.productions].sort((a,b)=>String(b.production_date).localeCompare(String(a.production_date)))[0];
  prodDraft={id:null,product_id:prod?.id||'',qty:last?.planned_quantity||100,waste:0,date:todayISO(),responsible:last?.responsible||'',notes:'',phase:null,phases:{},consume:true,ui:{s1:true,s2:false,s3:true,s4:false,unused:false},lotSelections:{},ingredientSelection:prodSelectionInit(prod?.id||''),dough:doughInit(prod?.id||'',doughSavedSettings(prod?.id||''))};
  return prodDraft;
}
function prodSet(k,v){ if(!prodDraft)prodDraftInit(); if(k==='product_id'&&v!==prodDraft.product_id){prodDraft.ingredientSelection=prodSelectionInit(v);prodDraft.lotSelections={};prodDraft.dough=doughInit(v,doughSavedSettings(v));} prodDraft[k]=v; render(); }
function prodQty(delta){ prodDraft.qty=Math.max(0,(Number(prodDraft.qty)||0)+delta); render(); }
const prodRound=v=>Math.round((Number(v)||0)*100000)/100000;
function prodProducedQty(){ return Math.max(0,(Number(prodDraft?.qty)||0)-(Number(prodDraft?.waste)||0)); }
function prodPickNorm(v){
  if(v&&typeof v==='object') return {used:prodRound(Math.max(0,Number(v.used??v.qty??0)||0)),lost:prodRound(Math.max(0,Number(v.lost||0)||0)),reason:String(v.reason||'').slice(0,200)};
  return {used:prodRound(Math.max(0,Number(v)||0)),lost:0,reason:''};
}
function prodAutoPicks(r,need){
  const picks={}; let left=prodRound(need);
  for(const lot of r.lots){ if(left<=0)break; const take=prodRound(Math.min(left,Number(lot.quantity_available))); if(take>0){picks[lot.id]={used:take,lost:0,reason:''}; left=prodRound(left-take);} }
  return picks;
}
function prodSelection(r,need,existingByLot={}){
  const sel=prodDraft?.lotSelections?.[r.ing.id];
  const manual=sel?.mode==='manual';
  const raw=manual?(sel.picks||{}):prodAutoPicks(r,need);
  const picks=Object.entries(raw).map(([lotId,v])=>{const q=prodPickNorm(v);return {lot:r.allLots.find(l=>l.id===lotId),qty:q.used,used:q.used,lost:q.lost,reason:q.reason,stock:prodRound(q.used+q.lost)};}).filter(x=>x.lot&&(x.used>0||x.lost>0));
  const totalUsed=prodRound(picks.reduce((a,x)=>a+x.used,0));
  const totalLost=prodRound(picks.reduce((a,x)=>a+x.lost,0));
  const totalStock=prodRound(totalUsed+totalLost);
  const overAvail=picks.filter(x=>x.stock>Number(x.lot.quantity_available)+Number(existingByLot[x.lot.id]?.used||0)+Number(existingByLot[x.lot.id]?.lost||0)+0.0005||(x.used>0&&x.lot.expiry_date&&x.lot.expiry_date<todayISO()));
  const freeQty=!(Number(r.per)>0)&&manual;
  const effNeed=freeQty?totalUsed:prodRound(need);
  return {manual,picks,total:totalUsed,totalUsed,totalLost,totalStock,need:effNeed,missing:freeQty?0:prodRound(Math.max(0,need-totalUsed)),excess:freeQty?0:prodRound(Math.max(0,totalUsed-need)),overAvail,open:!!sel?.open};
}
function prodLotToggleOpen(ingId){ if(!prodDraft.lotSelections)prodDraft.lotSelections={}; const sel=prodDraft.lotSelections[ingId]||(prodDraft.lotSelections[ingId]={mode:'auto',picks:{},open:false}); sel.open=!sel.open; render(); }
function prodLotEnsureManual(ingId,renderAfter=true){
  const r=prodSelectedRecipe().find(x=>x.ing.id===ingId); if(!r)return null;
  if(!prodDraft.lotSelections)prodDraft.lotSelections={};
  let sel=prodDraft.lotSelections[ingId];
  if(!sel||sel.mode!=='manual'){
    sel={mode:'manual',picks:prodAutoPicks(r,prodNeed(r,prodProducedQty())),open:true};
    prodDraft.lotSelections[ingId]=sel;
  }else{
    sel.open=true;
    for(const [lotId,v] of Object.entries(sel.picks||{})) sel.picks[lotId]=prodPickNorm(v);
  }
  if(renderAfter) render();
  return sel;
}
function prodLotManual(ingId){ prodLotEnsureManual(ingId,true); }
function prodLotAuto(ingId){ if(!prodDraft.lotSelections)prodDraft.lotSelections={}; prodDraft.lotSelections[ingId]={mode:'auto',picks:{},open:true}; render(); }
function prodLotRedistribute(ingId){
  const r=prodSelectedRecipe().find(x=>x.ing.id===ingId); if(!r)return;
  const old=prodDraft.lotSelections?.[ingId]?.picks||{};
  const picks=prodAutoPicks(r,prodNeed(r,prodProducedQty()));
  // Mantieni le perdite già scritte: la ripartizione riguarda solo gli usati in produzione.
  for(const [lotId,v] of Object.entries(old)){ const q=prodPickNorm(v); if(q.lost>0||q.reason){ picks[lotId]=picks[lotId]||{used:0,lost:0,reason:''}; picks[lotId].lost=q.lost; picks[lotId].reason=q.reason; } }
  if(!prodDraft.lotSelections)prodDraft.lotSelections={};
  prodDraft.lotSelections[ingId]={mode:'manual',picks,open:true}; render();
}
function prodLotCheck(ingId,lotId,checked){
  const r=prodSelectedRecipe().find(x=>x.ing.id===ingId); if(!r)return;
  const sel=prodLotEnsureManual(ingId,false), lot=r.allLots.find(l=>l.id===lotId); if(!sel||!lot)return;
  if(!checked) delete sel.picks[lotId];
  else {
    const need=prodNeed(r,prodProducedQty());
    const totalUsed=prodRound(Object.values(sel.picks).reduce((a,v)=>a+prodPickNorm(v).used,0));
    const cur=prodPickNorm(sel.picks[lotId]);
    cur.used=prodRound(Math.min(Math.max(0,Number(lot.quantity_available)-cur.lost),Math.max(0,need-totalUsed)));
    sel.picks[lotId]=cur;
  }
  sel.open=true; render();
}
function prodLotQty(ingId,lotId,kind,val){
  // Toccare/scrivere nel campo attiva subito la modalità manuale, senza prima cercare un pulsante.
  const sel=prodLotEnsureManual(ingId,false); if(!sel)return;
  const qty=prodRound(Math.max(0,Number(String(val).replace(',','.'))||0));
  const cur=prodPickNorm(sel.picks[lotId]);
  cur[kind==='lost'?'lost':'used']=qty;
  if(cur.used>0||cur.lost>0||cur.reason) sel.picks[lotId]=cur; else delete sel.picks[lotId];
  sel.open=true; render();
}
function prodLotStep(ingId,lotId,kind,delta){
  const sel=prodLotEnsureManual(ingId,false); if(!sel)return;
  const cur=prodPickNorm(sel.picks[lotId]);
  const key=kind==='lost'?'lost':'used';
  cur[key]=prodRound(Math.max(0,cur[key]+delta));
  if(cur.used>0||cur.lost>0||cur.reason) sel.picks[lotId]=cur; else delete sel.picks[lotId];
  sel.open=true; render();
}
function prodLotReason(ingId,lotId,val){
  const sel=prodLotEnsureManual(ingId,false); if(!sel)return;
  const cur=prodPickNorm(sel.picks[lotId]); cur.reason=String(val||'').trim().slice(0,200);
  if(cur.used>0||cur.lost>0||cur.reason) sel.picks[lotId]=cur; else delete sel.picks[lotId];
  sel.open=true; render();
}
function prodLotStepSize(unit){ const u=String(unit||'').toLowerCase(); if(u==='pz'||u==='pezzi')return 1; if(u==='g')return 10; return 0.1; }
async function prodRecipeEdit(productId,ingId,val){
  const qty=Math.max(0,Number(String(val).replace(',','.'))||0);
  const store=prodRecipeStore(); store[productId]=store[productId]||{};
  store[productId][ingId]=qty;
  if(prodDraft&&prodDraft.product_id===productId){ const sel=prodEnsureSelection(); if(sel[ingId]) sel[ingId].per=qty; else if(qty>0) sel[ingId]={selected:true,per:qty,extra:false}; }
  localStorage.setItem('menja-prod-recipes',JSON.stringify(store));
  if(HAS_SUPABASE&&!purchaseMigrationMissing){
    try{
      const rows=(state.product_recipe_items||[]).filter(r=>r.product_id===productId);
      if(!rows.length){
        // Prima sincronizzazione: salva tutta la ricetta corrente, così gli altri
        // ingredienti preset/locali non spariscono quando se ne modifica uno solo.
        for(const r of prodRecipe(productId)) await dbInsert('product_recipe_items',{product_id:productId,ingredient_id:r.ing.id,quantity_per_base:r.ing.id===ingId?qty:r.per});
        if(qty===0&&!prodRecipe(productId).some(r=>r.ing.id===ingId)) await dbInsert('product_recipe_items',{product_id:productId,ingredient_id:ingId,quantity_per_base:0});
      }else{
        const existing=rows.find(r=>r.ingredient_id===ingId);
        if(existing) await dbUpdate('product_recipe_items',existing.id,{quantity_per_base:qty,updated_at:new Date().toISOString()});
        else await dbInsert('product_recipe_items',{product_id:productId,ingredient_id:ingId,quantity_per_base:qty});
      }
    }catch(e){ purchaseMigrationMissing=/product_recipe_items|schema cache|does not exist/i.test(e.message||''); toast(purchaseMigrationMissing?'Ricetta salvata sul dispositivo. Esegui la migrazione ordini fornitori/ricette per sincronizzarla.':friendlyError(e)); }
  }
  render();
}
function prodPhase(name){
  const d=prodDraft, now=Date.now();
  if(d.phase&&d.phase!==name){ d.phases[d.phase]=(d.phases[d.phase]||0)+Math.round((now-d.phaseStart)/1000); }
  if(d.phase===name){ d.phases[name]=(d.phases[name]||0)+Math.round((now-d.phaseStart)/1000); d.phase=null; }
  else { d.phase=name; d.phaseStart=now; }
  clearInterval(prodTimerInt);
  if(d.phase) prodTimerInt=setInterval(()=>{const el=document.getElementById('prod-timer'); if(el&&prodDraft?.phase) el.textContent=prodFmtSecs((prodDraft.phases[prodDraft.phase]||0)+Math.round((Date.now()-prodDraft.phaseStart)/1000)); else clearInterval(prodTimerInt);},1000);
  render();
}
function prodFmtSecs(sec){ sec=Math.max(0,Math.round(sec)); const m=Math.floor(sec/60),s=sec%60; return m?`${m} min ${String(s).padStart(2,'0')} s`:`${s} s`; }
function prodLotPreview(d){
  const existing=d.id?state.lots.find(l=>l.production_id===d.id):null;
  if(existing) return existing.code;
  let seq=1,code; do{ code=`L-${d.date.replaceAll('-','')}-${String(seq++).padStart(3,'0')}`; }while(state.lots.some(l=>l.code===code));
  return code+' (auto)';
}
async function prodConsumeOne(productionId,r,lot,used,lost,reason){
  const total=prodRound(used+lost); if(total<=0)return;
  const payload={production_id:productionId,ingredient_lot_id:lot.id,quantity_used:used,quantity_lost:lost,loss_reason:lost>0?(reason||null):null};
  const movement={item_type:'ingrediente',item_id:r.ing.id,description:`Scarico produzione ${r.ing.name} · lotto ${lot.supplier_lot_code}`,quantity:-total,notes:`Usati in produzione ${fmtQty(used)} ${r.ing.unit||''}; persi/buttati ${fmtQty(lost)} ${r.ing.unit||''}${lost>0&&reason?'; motivo: '+reason:''}.`};
  if(HAS_SUPABASE){
    await rpcOrFallback('consume_ingredient_lot_v2',{
      p_production_id:productionId,p_ingredient_lot_id:lot.id,p_quantity_used:used,p_quantity_lost:lost,p_loss_reason:lost>0?(reason||null):null
    },async()=>{
      try{ await dbInsert('production_ingredient_usages',payload); }
      catch(e){ if(/quantity_lost|loss_reason|column|check/i.test(e.message||'')) throw new Error('Esegui la migrazione 20261231_produzione_perdite_lotti.sql per salvare kg usati e kg persi separati.'); throw e; }
      await dbUpdate('ingredient_lots',lot.id,{quantity_available:prodRound(Number(lot.quantity_available)-total)});
      await dbInsert('stock_movements',movement);
    });
  }else{
    await dbInsert('production_ingredient_usages',payload);
    await dbUpdate('ingredient_lots',lot.id,{quantity_available:prodRound(Number(lot.quantity_available)-total)});
    await dbInsert('stock_movements',movement);
  }
}
async function prodConsume(productionId,recipe,produced){
  const missing=[];
  const existing={};
  for(const u of state.production_ingredient_usages.filter(u=>u.production_id===productionId)){
    const cur=existing[u.ingredient_lot_id]||{used:0,lost:0};
    cur.used=prodRound(cur.used+Number(u.quantity_used||0));
    cur.lost=prodRound(cur.lost+Number(u.quantity_lost||0));
    existing[u.ingredient_lot_id]=cur;
  }
  for(const r of recipe){
    const need=prodNeed(r,produced), sel=prodSelection(r,need);
    for(const pick of sel.picks){
      const already=existing[pick.lot.id]||{used:0,lost:0};
      const used=prodRound(Math.max(0,pick.used-already.used));
      const lost=prodRound(Math.max(0,pick.lost-already.lost));
      if(used<=0&&lost<=0) continue; // anti doppio scarico / ripresa dopo errore parziale
      await prodConsumeOne(productionId,r,pick.lot,used,lost,pick.reason);
      existing[pick.lot.id]={used:prodRound(already.used+used),lost:prodRound(already.lost+lost)};
    }
    const alreadyUsed=prodRound(r.allLots.reduce((a,l)=>a+(existing[l.id]?.used||0),0));
    if(alreadyUsed<need) missing.push(`${r.ing.name}: mancano ${fmtQty(prodRound(need-alreadyUsed))} ${r.ing.unit||''} usati`);
  }
  return missing;
}
async function prodSave(status){
  const d=prodDraft; if(!d?.product_id) return toast('Seleziona un prodotto.');
  const qty=Math.trunc(Number(d.qty)||0), waste=Math.trunc(Number(d.waste)||0);
  if(qty<=0) return toast('Inserisci quante basi produci.');
  if(waste<0||waste>qty) return toast('Scarti non validi.');
  const doughErrs=doughValidation(doughEnsure(),qty);
  if(doughErrs.length) return toast('Calcolatore impasto:\n• '+doughErrs.join('\n• '));
  const produced=status==='completata'?qty-waste:0;
  const recipe=prodSelectedRecipe();
  if(status==='completata'&&d.consume&&!recipe.length&&!confirm('Nessun ingrediente selezionato per questo lotto.\n\nCompletare senza scaricare nessuna materia prima?')) return;
  const existingByLot={}; if(d.id) for(const u of state.production_ingredient_usages.filter(u=>u.production_id===d.id)){const cur=existingByLot[u.ingredient_lot_id]||{used:0,lost:0};cur.used=prodRound(cur.used+Number(u.quantity_used||0));cur.lost=prodRound(cur.lost+Number(u.quantity_lost||0));existingByLot[u.ingredient_lot_id]=cur;}
  const plans=recipe.map(r=>({r,sel:prodSelection(r,prodNeed(r,produced),existingByLot)}));
  const willConsume=status==='completata'&&d.consume&&plans.some(({sel})=>sel.picks.some(p=>p.used-(existingByLot[p.lot.id]?.used||0)>0.0005||p.lost-(existingByLot[p.lot.id]?.lost||0)>0.0005));
  if(status==='completata'&&d.consume){
    const invalid=plans.filter(({sel})=>sel.overAvail.length);
    if(invalid.length) return toast('Controlla i lotti scelti: usati + persi superano la giacenza oppure lotto scaduto usato in produzione per '+invalid.map(({r})=>r.ing.name).join(', ')+'.');
    const short=plans.filter(({r,sel})=>{const already=prodRound(r.allLots.reduce((a,l)=>a+(existingByLot[l.id]?.used||0),0)); return prodRound(already+sel.picks.reduce((a,p)=>a+Math.max(0,p.used-(existingByLot[p.lot.id]?.used||0)),0))<sel.need;});
    if(short.length&&!confirm('Kg usati in produzione insufficienti (i persi non contano nella ricetta):\n'+short.map(({r,sel})=>`• ${r.ing.name}: servono ${fmtQty(sel.need)}, usati ${fmtQty(sel.totalUsed)} ${r.ing.unit||''}`).join('\n')+'\n\nCompletare comunque scaricando usati + persi selezionati?')) return;
    const excess=plans.filter(({sel})=>sel.excess>0);
    if(excess.length&&!confirm('Hai indicato più kg usati del necessario:\n'+excess.map(({r,sel})=>`• ${r.ing.name}: servono ${fmtQty(sel.need)}, usati ${fmtQty(sel.totalUsed)} ${r.ing.unit||''}`).join('\n')+'\n\nScaricare esattamente usati + persi selezionati?')) return;
    const losses=plans.filter(({sel})=>sel.totalLost>0);
    if(losses.length&&!confirm('Kg persi/buttati da scaricare dal magazzino:\n'+losses.map(({r,sel})=>`• ${r.ing.name}: persi ${fmtQty(sel.totalLost)} ${r.ing.unit||''} · scarico totale ${fmtQty(sel.totalStock)}`).join('\n')+'\n\nConfermi?')) return;
  }
  if(d.id){ const st=productionStats(d.id);
    if(st.allocated>0&&(status!=='completata'||produced<st.allocated)&&!confirm(`Ci sono ${st.allocated} basi allocate a ordini. Continuare? La giacenza disponibile può diventare 0.`)) return;
  }
  const phases={...d.phases};
  if(d.phase) phases[d.phase]=(phases[d.phase]||0)+Math.round((Date.now()-d.phaseStart)/1000);
  const phaseNote=Object.entries(phases).filter(([,v])=>v>0).map(([k,v])=>`${k} ${prodFmtSecs(v)}`).join(' · ');
  const notes=[d.notes,phaseNote?('Fasi: '+phaseNote):''].filter(Boolean).join('\n');
  try{
    const id=await saveProduction(d.id,{product_id:d.product_id,planned_quantity:qty,produced_quantity:produced,waste_quantity:waste,production_date:d.date,responsible:d.responsible||'',status,notes});
    if(id){
      const payload={selected_ingredients:prodSelectionPayload(),dough_calculation:doughPayload()};
      try{ await dbUpdate('productions',id,payload); doughMigrationMissing=false; }
      catch(e){
        const missingDough=isMissingSchemaObject(e,['dough_calculation']);
        const missingSelected=isMissingSchemaObject(e,['selected_ingredients']);
        if(!missingDough&&!missingSelected) throw e;
        doughMigrationMissing=missingDough;
        const retry={...(missingSelected?{}:{selected_ingredients:payload.selected_ingredients}),...(missingDough?{}:{dough_calculation:payload.dough_calculation})};
        if(Object.keys(retry).length) await dbUpdate('productions',id,retry);
        toast(missingDough?'Produzione salvata. Esegui la migrazione calcolatore impasto per salvare i parametri sul server.':'Produzione salvata. Esegui la migrazione ingredienti selezionati per salvare la selezione sul server.');
      }
    }
    await doughSaveSettings();
    let missing=[];
    if(willConsume&&id) missing=await prodConsume(id,recipe,produced);
    if(HAS_SUPABASE) await loadData();
    const lot=state.lots.find(l=>l.production_id===id);
    clearInterval(prodTimerInt); prodDraft=null;
    toast(status==='completata'?`Completata: ${produced} basi nel lotto ${lot?.code||''}${missing.length?' · '+missing.join('; '):' · ingredienti scaricati'}`:status==='in_corso'?'Produzione avviata.':'Produzione pianificata.');
    render();
  }catch(e){ toast(friendlyError(e)); }
}
function viewProduction(){
  if(!isAdmin()) return '<div class="card">Sezione riservata all’amministratore.</div>';
  const d=prodDraft||prodDraftInit();
  const product=state.products.find(p=>p.id===d.product_id);
  const recipe=prodRecipe(d.product_id);
  const candidates=prodCandidateRows();
  const selectedCount=candidates.filter(r=>r.selected).length;
  const warehouseCount=prodWarehouseIngredients().length;
  const dough=doughEnsure(), doughCalc=doughCalculate(dough,Math.trunc(Number(d.qty)||0)), blendTotal=doughBlendTotal(dough), doughErrs=doughValidation(dough,Math.trunc(Number(d.qty)||0));
    const produced=Math.max(0,(Number(d.qty)||0)-(Number(d.waste)||0));
  const expiry=addDaysISO(d.date,Number(product?.shelf_life_days||40));
  const phases=['Impasto','Lievitazione','Forno','Confezionamento'];
  const existingByLot={}; if(d.id) for(const u of state.production_ingredient_usages.filter(u=>u.production_id===d.id)){const cur=existingByLot[u.ingredient_lot_id]||{used:0,lost:0};cur.used=prodRound(cur.used+Number(u.quantity_used||0));cur.lost=prodRound(cur.lost+Number(u.quantity_lost||0));existingByLot[u.ingredient_lot_id]=cur;}
  const ui=prodUi();
  const plans=candidates.filter(r=>r.selected).map(r=>({r,sel:prodSelection(r,prodNeed(r,produced),existingByLot)}));
  const exceptionPlans=plans.filter(({sel})=>sel.missing>0||sel.excess>0||sel.overAvail.length);
  const lostPlans=plans.filter(({sel})=>sel.totalLost>0);
  const doughProblem=dough.enabled&&(doughErrs.length||blendTotal!==100);
  const open1=ui.s1, open2=ui.s2||doughProblem, open3=ui.s3||exceptionPlans.length>0, open4=ui.s4||!!d.phase;
  const sectionHead=(num,key,open,title,summary,badge='')=>`<button type="button" class="prod-step-head" aria-expanded="${open}" onclick="prodSectionToggle('${key}')"><span class="prod-step-num">${num}</span><span class="prod-step-title"><strong>${title}</strong><small>${summary}</small></span>${badge?`<span class="prod-step-badge">${badge}</span>`:''}<span class="prod-step-chevron" aria-hidden="true">${open?'⌃':'⌄'}</span></button>`;
  const ingRows=candidates.map(r=>{
    if(!r.selected) return `<div class="prod-ing-wrap unused"><div class="prod-ing unused compact"><span class="prod-dot" aria-hidden="true"></span>
      <div class="prod-ing-main"><strong>${esc(r.ing.name)}</strong>${r.extra?' <span class="prod-mode manual">Extra</span>':''}<small>${r.doughRole==='flour'?`Farina · ${fmtQty(r.blendPercent)}% · `:r.doughRole&&!r.roleLinked?`Alternativa ${DOUGH_ROLE_LABELS[r.doughRole]} · `:r.packagingRole?`${r.packagingPrimary?PACKAGING_ROLE_LABELS[r.packagingRole]:'Alternativa '+PACKAGING_ROLE_LABELS[r.packagingRole].toLowerCase()} · `:''}ignorato</small></div>
      <button type="button" class="prod-use-toggle off" aria-pressed="false" onclick="prodIngredientToggle('${r.ing.id}')">○ Non usato</button></div></div>`;
    const need=prodNeed(r,produced), sel=prodSelection(r,need,existingByLot);
    const ok=sel.missing<=0&&!sel.overAvail.length, low=!ok&&sel.totalUsed>0; const step=prodLotStepSize(r.ing.unit);
    const supplier=ingredientSupplierName(r.ing);
    const chosen=sel.picks.length?sel.picks.map(x=>`${esc(x.lot.supplier_lot_code)} ${fmtQty(x.used)}${x.lost?` (+${fmtQty(x.lost)} persi)`:''}`).join(' · '):'nessun lotto';
    const already=d.id?state.production_ingredient_usages.filter(u=>u.production_id===d.id&&r.allLots.some(l=>l.id===u.ingredient_lot_id)):[];
    const lotRows=r.allLots.length?r.allLots.map(lot=>{
      const expired=lot.expiry_date&&lot.expiry_date<todayISO(), empty=Number(lot.quantity_available)<=0&&!sel.picks.some(x=>x.lot.id===lot.id);
      const pick=sel.picks.find(x=>x.lot.id===lot.id);
      const used=pick?.used||0, lost=pick?.lost||0, stock=prodRound(used+lost);
      const alreadyLot=existingByLot[lot.id]||{used:0,lost:0}; const effectiveAvail=prodRound(Number(lot.quantity_available)+alreadyLot.used+alreadyLot.lost); const over=stock>effectiveAvail+0.0005;
      const qtyField=(kind,label,value)=>`<div class="prod-lot-qty ${kind}">
          <span>${label}</span>
          <div class="prod-stepper">
            <button type="button" aria-label="Diminuisci ${label} lotto ${esc(lot.supplier_lot_code)}" ${empty?'disabled':''} onclick="prodLotStep('${r.ing.id}','${lot.id}','${kind}',-${step})">−</button>
            <input aria-label="${label} ${esc(r.ing.unit||'')} lotto ${esc(lot.supplier_lot_code)}" inputmode="decimal" type="number" min="0" step="0.001" value="${value||''}" placeholder="0" ${empty?'disabled':''} onfocus="prodLotEnsureManual('${r.ing.id}',false)" onchange="prodLotQty('${r.ing.id}','${lot.id}','${kind}',this.value)">
            <button type="button" aria-label="Aumenta ${label} lotto ${esc(lot.supplier_lot_code)}" ${empty?'disabled':''} onclick="prodLotStep('${r.ing.id}','${lot.id}','${kind}',${step})">+</button>
          </div><small>${esc(r.ing.unit||'')}</small>
        </div>`;
      return `<div class="prod-lot-row ${empty?'unusable':''} ${pick?'selected':''} ${over?'over':''}">
        <label class="prod-lot-check"><input type="checkbox" ${pick?'checked':''} ${empty||expired?'disabled':''} onchange="prodLotCheck('${r.ing.id}','${lot.id}',this.checked)">
        <span><strong>Lotto ${esc(lot.supplier_lot_code)}</strong><small>${supplier?esc(supplier)+' · ':''}${lot.expiry_date?'scad. '+fmtDate(lot.expiry_date):'senza scadenza'}${expired?' · SCADUTO (solo persi/buttati)':''} · giacenza ${fmtQty(lot.quantity_available)} ${esc(r.ing.unit||'')}${alreadyLot.used||alreadyLot.lost?` · già scaricati usati ${fmtQty(alreadyLot.used)} / persi ${fmtQty(alreadyLot.lost)}`:''}</small></span></label>
        <div class="prod-lot-qtys">
          ${qtyField('used','Usati in produzione',used)}
          ${qtyField('lost','Persi / buttati',lost)}
        </div>
        ${lost>0?`<label class="prod-loss-reason">Motivo perdita (facoltativo)<input value="${esc(pick?.reason||'')}" placeholder="Es. caduti a terra e buttati" maxlength="200" onfocus="prodLotEnsureManual('${r.ing.id}',false)" onchange="prodLotReason('${r.ing.id}','${lot.id}',this.value)"></label>`:''}
        <p class="prod-lot-stock ${over?'warn':''}">Scarico magazzino da questo lotto: <strong>${fmtQty(stock)} ${esc(r.ing.unit||'')}</strong> = usati ${fmtQty(used)} + persi ${fmtQty(lost)}${over?' · oltre giacenza!':''}</p>
      </div>`;}).join(''):'<p class="muted">Nessun lotto fornitore registrato.</p>';
    return `<div class="prod-ing-wrap ${ok?'ok':low?'low':'missing'}">
      <div class="prod-ing compact ${ok?'ok':low?'low':'missing'}"><span class="prod-dot" aria-hidden="true"></span>
        <div class="prod-ing-main"><strong>${esc(r.ing.name)}</strong>${r.extra?' <span class="prod-mode manual">Extra</span>':''} <span class="prod-mode ${sel.manual?'manual':''}">${sel.manual?'Manuale':'FEFO auto'}</span>
        <small class="prod-lot-summary">${chosen} ${esc(r.ing.unit||'')}</small>
        ${r.doughRole==='flour'?`<div class="prod-blend-quick"><label><input aria-label="Percentuale ${esc(r.ing.name)}" inputmode="decimal" type="number" min="0" max="100" step="0.01" value="${r.blendPercent||''}" placeholder="0" onchange="prodBlendPercent('${r.ing.id}',this.value)">%</label>${[0,25,50,75,100].map(v=>`<button type="button" class="${Number(r.blendPercent)===v?'active':''}" onclick="prodBlendPercent('${r.ing.id}',${v})">${v}</button>`).join('')}</div>`
        :r.doughRole?`<small>Calcolo: <strong>${fmtQty(r.needTotal)} ${esc(r.ing.unit||'')}</strong></small>`
        :r.packagingRole?`<small>Confezionamento automatico: <strong>${fmtQty(r.per)} ${esc(r.ing.unit||'')}/base buona × ${produced} basi buone = ${fmtQty(need)} ${esc(r.ing.unit||'')}</strong></small>`
        :`<small>${fmtQty(r.per)} ${esc(r.ing.unit||'')}/base</small>`}
        ${sel.missing>0?`<small class="prod-warn">⚠ Mancano ${fmtQty(sel.missing)} ${esc(r.ing.unit||'')}</small>`:''}
        ${sel.excess>0?`<small class="prod-warn">⚠ Eccesso ${fmtQty(sel.excess)} ${esc(r.ing.unit||'')}</small>`:''}
        ${sel.totalLost>0?`<small>Persi ${fmtQty(sel.totalLost)} · scarico ${fmtQty(sel.totalStock)} ${esc(r.ing.unit||'')}</small>`:''}
        ${sel.overAvail.length?'<small class="prod-warn">⚠ Oltre giacenza o lotto scaduto</small>':''}
        ${already.length?`<small>Già scaricato: ${already.map(u=>{const l=r.allLots.find(x=>x.id===u.ingredient_lot_id);return esc(l?.supplier_lot_code||'lotto')+' '+fmtQty(u.quantity_used)+(Number(u.quantity_lost||0)?' · persi '+fmtQty(u.quantity_lost):'')}).join(', ')} ${esc(r.ing.unit||'')}</small>`:''}</div>
        <div class="prod-ing-qty"><button type="button" class="prod-use-toggle on" aria-pressed="true" onclick="prodIngredientToggle('${r.ing.id}')">✓ Usa</button><strong>${fmtQty(sel.totalUsed)} / ${fmtQty(sel.need)} ${esc(r.ing.unit||'')}</strong><small>disp. ${fmtQty(r.avail)}</small>
        <button type="button" class="small prod-choose" aria-expanded="${sel.open}" onclick="prodLotToggleOpen('${r.ing.id}')">${sel.open?'Chiudi':'Modifica lotti'}</button></div></div>
      ${sel.open?`<div class="prod-lot-picker">
        ${!r.doughRole?`<label class="prod-per">Quantità per base${r.packagingRole?' buona':''} <input inputmode="decimal" type="number" min="0" step="0.001" value="${r.per||''}" placeholder="0" onchange="prodIngredientPer('${r.ing.id}',this.value)"> ${esc(r.ing.unit||'')}/base${r.per>0?'':' · oppure scrivi i kg nei lotti'}</label>`:''}
        <div class="prod-lot-tools">
          ${sel.manual?`<button type="button" class="small" onclick="prodLotRedistribute('${r.ing.id}')">Ripartisci automaticamente</button><button type="button" class="small" onclick="prodLotAuto('${r.ing.id}')">Torna automatico FEFO</button>`
                      :`<button type="button" class="small primary" onclick="prodLotManual('${r.ing.id}')">Scegli io i lotti</button><span class="muted">Oppure tocca direttamente un campo kg: diventa manuale subito. Automatico usa prima i lotti in scadenza.</span>`}
        </div>
        ${lotRows}
        <p class="prod-lot-total ${sel.missing>0||sel.excess>0||sel.overAvail.length?'warn':'ok'}">Usati in produzione <strong>${fmtQty(sel.totalUsed)} ${esc(r.ing.unit||'')}</strong> su <strong>${fmtQty(sel.need)} ${esc(r.ing.unit||'')}</strong> necessari${sel.missing>0?` · mancano ${fmtQty(sel.missing)} usati`:sel.excess>0?` · eccesso usati ${fmtQty(sel.excess)}`:' · quantità esatta ✓'}<br>Persi/buttati <strong>${fmtQty(sel.totalLost)} ${esc(r.ing.unit||'')}</strong> · Scarico magazzino <strong>${fmtQty(sel.totalStock)} ${esc(r.ing.unit||'')}</strong> (usati + persi)</p>
      </div>`:''}
    </div>`;
  });
  const selectedRows=candidates.map((r,i)=>r.selected?ingRows[i]:'').join('');
  const unusedRows=candidates.map((r,i)=>!r.selected?ingRows[i]:'').join('');
  const unusedCount=candidates.length-selectedCount;
  const history=[...state.productions].map(p=>{
    const lot=state.lots.find(l=>l.production_id===p.id);
    return `<article class="prod-card"><div><strong>${esc(productName(p.product_id))}</strong> <span class="muted">${fmtDate(p.production_date)}</span><br><small>Lotto ${esc(lot?.code||'—')} · scad. ${fmtDate(lot?.expiry_date)} · disp. ${lot?.quantity_available??0} · prodotte ${p.produced_quantity||0}/${p.planned_quantity}${p.waste_quantity?` · scarti ${p.waste_quantity}`:''}</small></div>${statusPill(p.status)}<div class="prod-card-actions"><button class="small" onclick="productionForm('${p.id}')">Modifica</button>${p.status!=='completata'?`<button class="small primary" onclick="productionForm('${p.id}')">Completa</button>`:''}<button class="small" onclick="usageForm('${p.id}')">Ingredienti</button><button class="small danger" onclick="deleteProduction('${p.id}')">Elimina</button></div></article>`;
  }).join('')||'<p class="muted">Nessuna produzione registrata.</p>';
  return `<div class="section-head prod-page-head"><h2>Produzione</h2><span class="muted">Una schermata · tocchi solo ciò che cambia</span></div>
  <section class="prod-quick card prod-flow">
    <div class="prod-sticky-summary" role="status">
      <div><small>Prodotto</small><strong>${esc(product?.name?.replace(/^Base pizza precotta\s*/i,'')||'—')}</strong></div>
      <div><small>Basi buone</small><strong>${produced}</strong></div>
      <div><small>Lotto</small><strong>${esc(prodLotPreview(d))}</strong></div>
      <div><small>Scadenza</small><strong>${fmtDate(expiry)}</strong></div>
      <div class="${exceptionPlans.length||doughProblem?'warn':'ok'}"><small>Stato</small><strong>${doughProblem?'⚠ Calcolo da correggere':exceptionPlans.length?`⚠ ${exceptionPlans.length} ingredienti da controllare`:'✓ Pronto'}</strong></div>
    </div>

    <section class="prod-step">
      ${sectionHead(1,'s1',open1,'Prodotto e quantità',`${produced} basi buone · scarti ${Number(d.waste)||0}`)}
      ${open1?`<div class="prod-step-body">
    <div class="prod-products" role="group" aria-label="Prodotto">${sortedProducts().map(p=>`<button type="button" class="${p.id===d.product_id?'active':''}" onclick="prodSet('product_id','${p.id}')">${esc(p.name.replace(/^Base pizza precotta\s*/i,''))}${p.active===false?' (off)':''}</button>`).join('')}</div>
    <div class="prod-qty"><button type="button" aria-label="Meno 10" onclick="prodQty(-10)">−10</button><button type="button" aria-label="Meno 1" onclick="prodQty(-1)">−</button>
      <label>Basi da produrre<input inputmode="numeric" type="number" min="0" value="${d.qty}" onchange="prodSet('qty',Math.max(0,Math.trunc(Number(this.value)||0)))"></label>
      <button type="button" aria-label="Più 1" onclick="prodQty(1)">+</button><button type="button" aria-label="Più 10" onclick="prodQty(10)">+10</button></div>
    <div class="prod-presets">${[50,100,150,200].map(n=>`<button type="button" class="${Number(d.qty)===n?'active':''}" onclick="prodSet('qty',${n})">${n}</button>`).join('')}
      <label class="prod-waste">Scarti <input inputmode="numeric" type="number" min="0" value="${d.waste}" onchange="prodSet('waste',Math.max(0,Math.trunc(Number(this.value)||0)))"></label></div>
      </div>`:''}
    </section>

    <section class="prod-step">
      ${sectionHead(2,'s2',open2,'Calcolo impasto',dough.enabled?(doughCalc.valid?`Farina ${fmtQty(doughCalc.outputs.flour_g)} g · acqua ${fmtQty(doughCalc.outputs.water_g)} g · lievito ${String(doughCalc.outputs.yeast_g).replace('.',',')} g`:'Parametri da correggere'):'Calcolatore disattivato',doughProblem?'⚠':'')}
      ${open2?`<div class="prod-step-body dough-calc">
        <label class="prod-check dough-enable"><input type="checkbox" ${dough.enabled?'checked':''} onchange="prodDoughSet('enabled',this.checked)"> Usa calcolatore</label>
        ${dough.enabled?`
      <div class="dough-grid">
        <label>Peso paniello (g)<input inputmode="decimal" type="number" min="0" step="1" value="${dough.weight_g}" onchange="prodDoughSet('weight_g',this.value)"></label>
        <label>Idratazione (%)<input inputmode="decimal" type="number" min="50" max="100" step="0.1" value="${dough.hydration}" onchange="prodDoughSet('hydration',this.value)"></label>
        <label>Sale (g/L acqua)<input inputmode="decimal" type="number" min="0" max="70" step="0.1" value="${dough.salt_g_l}" onchange="prodDoughSet('salt_g_l',this.value)"></label>
        <label>Olio (g/L acqua)<input inputmode="decimal" type="number" min="0" max="150" step="0.1" value="${dough.oil_g_l}" onchange="prodDoughSet('oil_g_l',this.value)"></label>
        <label>Ore lievitazione<input inputmode="decimal" type="number" min="3" max="96" step="0.5" value="${dough.leavening_hours}" onchange="prodDoughSet('leavening_hours',this.value)"></label>
        <label>Ore frigo<input inputmode="decimal" type="number" min="0" step="0.5" value="${dough.fridge_hours}" onchange="prodDoughSet('fridge_hours',this.value)"></label>
        <label>Temperatura ambiente (°C)<input inputmode="decimal" type="number" min="15" max="35" step="0.5" value="${dough.temperature}" onchange="prodDoughSet('temperature',this.value)"></label>
      </div>
        <details class="prod-subdetails"><summary>Ingredienti collegati dal magazzino (${warehouseCount} attivi)</summary>
      <div class="dough-roles">${Object.entries(DOUGH_ROLE_LABELS).map(([role,label])=>{const cands=prodRoleCandidates(role);return `<label>${label} — da magazzino${cands.length>1?` (${cands.length} candidati)`:''}<select onchange="prodDoughRoleSet('${role}',this.value)" ${cands.length?'':'disabled'}>${cands.length?cands.map(({ing})=>`<option value="${ing.id}" ${dough.roles[role]===ing.id?'selected':''}>${esc(ing.name)} (${esc(ing.unit||'')})</option>`).join(''):'<option value="">Nessun ingrediente in magazzino</option>'}</select></label>`}).join('')}</div>
        </details>
      ${doughCalc.valid?`<div class="dough-outputs">
        <span>Forza farina<strong>W ${doughCalc.outputs.forza}</strong></span>
        <span>Farina totale<strong>${fmtQty(doughCalc.outputs.flour_g)} g</strong></span>
        <span>Acqua<strong>${fmtQty(doughCalc.outputs.water_g)} g</strong></span>
        <span>Sale<strong>${fmtQty(doughCalc.outputs.salt_g)} g</strong></span>
        <span>Olio<strong>${fmtQty(doughCalc.outputs.oil_g)} g</strong></span>
        <span>Lievito<strong>${String(doughCalc.outputs.yeast_g).replace('.',',')} g</strong></span>
      </div>`:'<p class="notice error">Correggi i parametri del calcolatore per vedere le quantità.</p>'}
        <p class="dough-blend-total ${blendTotal===100?'ok':'warn'}">Blend farine: <strong>${String(blendTotal).replace('.',',')}%</strong> ${blendTotal===100?'✓':'— deve fare 100%'} <button type="button" class="small" onclick="prodBlendEqual()">Dividi in parti uguali</button></p>
        ${doughErrs.length?`<div class="notice error">${doughErrs.map(e=>esc(e)).join('<br>')}</div>`:''}
        <button type="button" class="small" onclick="doughSaveSettings().then(()=>toast('Calcolo impasto salvato per questo prodotto.'))">Salva calcolo per prodotto</button>
        ${doughMigrationMissing?'<p class="muted">Migrazione calcolatore non ancora eseguita: calcolo salvato sul dispositivo.</p>':''}
        `:'<p class="muted">Valgono le quantità ricetta per base.</p>'}
      </div>`:''}
    </section>

    <section class="prod-step">
      ${sectionHead(3,'s3',open3,'Ingredienti e lotti',`${selectedCount} usati · ${unusedCount} non usati${lostPlans.length?` · persi in ${lostPlans.length}`:''}`,exceptionPlans.length?`⚠ ${exceptionPlans.length}`:'✓')}
      ${open3?`<div class="prod-step-body">
        ${exceptionPlans.length?`<p class="prod-exception-note">⚠ Da controllare: ${exceptionPlans.map(({r})=>esc(r.ing.name)).join(', ')}. Gli altri sono già a posto con lotti automatici FEFO.</p>`:'<p class="prod-ok-note">✓ Lotti automatici FEFO già assegnati. Tocca “Modifica lotti” solo se vuoi cambiarli o registrare kg persi.</p>'}
        <div class="prod-ings">${selectedRows||'<p class="muted">Nessun ingrediente selezionato.</p>'}</div>
        ${unusedCount?`<details class="prod-unused" ${ui.unused?'open':''} ontoggle="prodDraft.ui.unused=this.open"><summary>Non usati (${unusedCount}) — ignorati</summary><div class="prod-ings">${unusedRows}</div></details>`:''}
        ${!candidates.length?'<p class="muted">Nessun ingrediente attivo in magazzino: registralo prima in Ingredienti e comparirà qui automaticamente.</p>':''}
      </div>`:''}
    </section>

    <section class="prod-step">
      ${sectionHead(4,'s4',open4,'Fasi e dettagli',d.phase?`Timer ${d.phase} in corso`:'Timer, data, note e ricetta (facoltativi)')}
      ${open4?`<div class="prod-step-body">
        <div class="prod-phases"><span>Fasi (facoltative)</span>${phases.map(ph=>`<button type="button" class="${d.phase===ph?'active':''}" onclick="prodPhase('${ph}')">${d.phase===ph?'■':'▶'} ${ph}${d.phases[ph]?` · ${prodFmtSecs(d.phases[ph])}`:''}</button>`).join('')}${d.phase?`<strong id="prod-timer">${prodFmtSecs((d.phases[d.phase]||0)+Math.round((Date.now()-d.phaseStart)/1000))}</strong>`:''}</div>

      <div class="prod-advanced-grid">
        <label>Data<input type="date" value="${d.date}" onchange="prodSet('date',this.value||todayISO())"></label>
        <label>Responsabile<input value="${esc(d.responsible||'')}" placeholder="Massimo" onchange="prodDraft.responsible=this.value"></label>
        <label class="full">Note<textarea rows="2" onchange="prodDraft.notes=this.value">${esc(d.notes||'')}</textarea></label>
        <label class="full prod-check"><input type="checkbox" ${d.consume?'checked':''} onchange="prodDraft.consume=this.checked"> Al completamento scarica solo gli ingredienti marcati “Usa”, dai lotti selezionati (automatico FEFO o scelti da te)</label>
      </div>
      <h4>Ricetta per 1 base — salvata sul dispositivo</h4>
      <div class="prod-recipe">${state.ingredients.filter(i=>i.active!==false).map(ing=>{const r=candidates.find(x=>x.ing.id===ing.id)||recipe.find(x=>x.ing.id===ing.id);return `<label>${esc(ing.name)} <span class="muted">(${esc(ing.unit||'')}/base)</span><input inputmode="decimal" type="number" min="0" step="0.001" value="${r?r.per:0}" onchange="prodRecipeEdit('${d.product_id}','${ing.id}',this.value)"></label>`}).join('')||'<p class="muted">Aggiungi prima gli ingredienti in magazzino.</p>'}</div>
      <p class="muted">Farina, acqua, sale, olio e lievito vengono dal calcolatore impasto qui sopra. Busta e assorbitore riconosciuti in magazzino sono automatici: 1 per base buona (es. 100 basi buone = 100 buste + 100 assorbitori), modificabili o Non usato. Additivi non preimpostati finché il dosaggio non è confermato.</p>
          </div>`:''}
    </section>

    <div class="prod-sticky-actions">
      <button type="button" class="primary prod-complete" onclick="prodSave('completata')">✓ Completa (${produced})</button>
      <button type="button" onclick="prodSave('in_corso')">▶ Avvia</button>
      <button type="button" onclick="prodSave('pianificata')">Pianifica</button>
      ${d.id?`<button type="button" onclick="prodDraft=null;render()">Annulla</button>`:''}
    </div>
  </section>
  <details class="section prod-history"><summary><strong>Produzioni recenti</strong> <span class="muted">modifica · completa · ingredienti · elimina</span></summary><div class="prod-list">${history}</div>
  <p class="muted">Modifica/elimina sempre disponibili da amministratore; eliminazione con conferma forte, allocazioni liberate e ingredienti ripristinati.</p></details>`;
}

async function completeProduction(id){
  if(!isAdmin()) return;
  const p=state.productions.find(x=>x.id===id); if(!p) return;
  const producedRaw=prompt('Basi effettivamente prodotte:',p.planned_quantity); if(producedRaw===null) return;
  const wasteRaw=prompt('Scarti:',p.waste_quantity||0); if(wasteRaw===null) return;
  const produced=Number(producedRaw), waste=Number(wasteRaw);
  if(!Number.isInteger(produced)||produced<0||!Number.isInteger(waste)||waste<0) return toast('Inserisci quantità intere non negative.');
  try{
    await saveProduction(id,{product_id:p.product_id,planned_quantity:p.planned_quantity,produced_quantity:produced,waste_quantity:waste,production_date:p.production_date,responsible:p.responsible||'',status:'completata',notes:p.notes||''});
    toast('Produzione completata e lotto caricato.'); render();
  }catch(e){ toast(friendlyError(e)); }
}
async function deleteProduction(id){
  if(!isAdmin()) return;
  const p=state.productions.find(x=>x.id===id); if(!p) return;
  const stats=productionStats(id);
  const lotText=stats.lots.map(l=>l.code).join(', ')||'nessun lotto';
  const usageText=stats.usages.length?stats.usages.map(u=>{
    const il=state.ingredient_lots.find(x=>x.id===u.ingredient_lot_id);
    const ing=state.ingredients.find(x=>x.id===il?.ingredient_id);
    return `• ${ing?.name||u.ingredient_name_snapshot||'Ingrediente'}: usati ${fmtQty(u.quantity_used)}${Number(u.quantity_lost||0)?` · persi/buttati ${fmtQty(u.quantity_lost)}${u.loss_reason?' ('+u.loss_reason+')':''}`:''} ${ing?.unit||u.unit_snapshot||''} (lotto ${il?.supplier_lot_code||u.supplier_lot_code_snapshot||'eliminato'})`;
  }).join('\n'):'• nessun consumo registrato';
  const summary=`Eliminare definitivamente questa produzione?

• Data: ${fmtDate(p.production_date)}
• Prodotto: ${productName(p.product_id)}
• Stato: ${p.status}
• Pianificate/prodotte/scarti: ${p.planned_quantity}/${p.produced_quantity||0}/${p.waste_quantity||0}
• Lotto generato: ${lotText}
• Basi disponibili da rimuovere: ${stats.available}
• Allocazioni collegate: ${stats.allocated} basi in ${stats.orders} ordini
• Già consegnate/ritirate: ${stats.deliveredQty} basi in ${stats.deliveredOrders} ordini (resteranno come snapshot storico negli ordini/documenti)
• Allocazioni non consegnate: verranno liberate e gli ordini andranno riassegnati
• Ingredienti consumati da ripristinare:
${usageText}

La produzione e il lotto verranno rimossi; movimenti e snapshot storici resteranno registrati.`;
  if(!confirm(summary)) return;
  if(prompt('Conferma forte: scrivi ELIMINA per eliminare definitivamente la produzione.')!=='ELIMINA') return toast('Eliminazione annullata.');
  try{
    if(HAS_SUPABASE){
      await rpcOrFallback('delete_production_admin',{p_id:id},async()=>deleteProductionFallback(p,stats));
      await loadData();
    }else{
      await deleteProductionLocal(p,stats);
    }
    toast('Produzione eliminata; allocazioni e ingredienti aggiornati.'); render();
  }catch(e){ toast(friendlyError(e)); }
}
async function deleteProductionLocal(p,stats){
  const now=new Date().toISOString();
  for(const a of stats.allocations){
    const lot=stats.lots.find(l=>l.id===a.lot_id);
    if(allocationIsDelivered(a)){
      await dbUpdate('lot_allocations',a.id,{lot_id:null,delivered:true,lot_code_snapshot:a.lot_code_snapshot||lot?.code||'lotto eliminato',product_id_snapshot:a.product_id_snapshot||lot?.product_id||p.product_id,product_name_snapshot:a.product_name_snapshot||productName(lot?.product_id||p.product_id),production_id_snapshot:a.production_id_snapshot||p.id,production_date_snapshot:a.production_date_snapshot||lot?.production_date||p.production_date,expiry_date_snapshot:a.expiry_date_snapshot||lot?.expiry_date||null,source_deleted_at:now});
    }else{
      await dbDelete('lot_allocations',a.id);
    }
  }
  for(const m of state.chat_messages.filter(m=>stats.lots.some(l=>l.id===m.lot_id))){
    const lot=stats.lots.find(l=>l.id===m.lot_id);
    await dbUpdate('chat_messages',m.id,{lot_id:null,lot_code_snapshot:m.lot_code_snapshot||lot?.code||null});
  }
  for(const u of stats.usages){
    const il=state.ingredient_lots.find(x=>x.id===u.ingredient_lot_id);
    const ing=state.ingredients.find(x=>x.id===il?.ingredient_id);
    if(il){
      await dbUpdate('ingredient_lots',il.id,{quantity_available:Number(il.quantity_available)+Number(u.quantity_used)});
      await dbInsert('stock_movements',{item_type:'ingrediente',item_id:ing?.id||u.ingredient_id_snapshot||null,description:'Ripristino ingrediente da eliminazione produzione '+(stats.lots.map(l=>l.code).join(', ')||''),quantity:Number(u.quantity_used),notes:`Produzione eliminata dall’amministratore. Ingrediente: ${ing?.name||u.ingredient_name_snapshot||''}; lotto fornitore: ${il.supplier_lot_code}.`});
    }
    await dbUpdate('production_ingredient_usages',u.id,{production_id:null,production_id_snapshot:u.production_id_snapshot||p.id,production_date_snapshot:u.production_date_snapshot||p.production_date,production_product_name_snapshot:u.production_product_name_snapshot||productName(p.product_id),production_status_snapshot:u.production_status_snapshot||p.status,production_deleted_at:now,source_deleted_at:u.source_deleted_at||now});
  }
  for(const lot of stats.lots){
    if(Number(lot.quantity_available)) await dbInsert('stock_movements',{item_type:'base',item_id:lot.id,description:'Eliminazione produzione lotto '+lot.code,quantity:-Number(lot.quantity_available),notes:`Produzione eliminata dall’amministratore. Allocate ${stats.allocated}; consegnate snapshot ${stats.deliveredQty}.`});
    await dbDelete('lots',lot.id);
  }
  await dbDelete('productions',p.id); saveDemo();
}
async function deleteProductionFallback(p,stats){
  // Prima della migrazione: conserva lotto storico bloccato se ci sono consegne,
  // libera le altre allocazioni, ripristina ingredienti e rimuove la produzione.
  for(const a of stats.allocations) if(!allocationIsDelivered(a)) await dbDelete('lot_allocations',a.id);
  for(const u of stats.usages){
    const il=state.ingredient_lots.find(x=>x.id===u.ingredient_lot_id);
    if(il) await dbUpdate('ingredient_lots',il.id,{quantity_available:Number(il.quantity_available)+Number(u.quantity_used)});
    await dbDelete('production_ingredient_usages',u.id);
  }
  for(const lot of stats.lots){
    if(Number(lot.quantity_available)) await dbInsert('stock_movements',{item_type:'base',item_id:lot.id,description:'Eliminazione produzione lotto '+lot.code,quantity:-Number(lot.quantity_available),notes:'Produzione eliminata dall’amministratore. Eseguire la migrazione produzione per snapshot completo.'});
    if(stats.delivered.length) await dbUpdate('lots',lot.id,{production_id:null,quantity_available:0,status:'bloccato'});
    else await dbDelete('lots',lot.id);
  }
  await dbDelete('productions',p.id);
  toast('Produzione eliminata. Esegui la migrazione produzione per lo snapshot completo delle consegne.');
}
function viewLots(){
  const mode=filters.lotsMode||'tutti', today=todayISO(), soon=addDaysISO(today,7);
  const all=[...state.lots].sort((a,b)=>String(a.expiry_date).localeCompare(String(b.expiry_date)));
  const rows=mode==='scadenza'?all.filter(l=>l.status==='in_magazzino'&&Number(l.quantity_available)>0&&l.expiry_date<=soon):all;
  return `<div class="section-head"><div><h2>Lotti basi</h2><p class="muted">${mode==='scadenza'?'Mostro solo lotti disponibili scaduti o in scadenza entro 7 giorni.':'FIFO: usa prima le scadenze più vicine.'}</p></div><div class="row"><button class="${mode==='scadenza'?'primary':''}" onclick="goLotsFiltered('scadenza')">Scaduti / in scadenza</button><button class="${mode==='tutti'?'primary':''}" onclick="goLotsFiltered('tutti')">Mostra tutti</button></div></div>
  ${rows.length?table(['Codice','Prodotto','Produzione','Scadenza','Iniziali','Disponibili','Stato','Azioni'],rows.map(l=>`<tr><td><strong>${esc(l.code)}</strong></td><td>${esc(productName(l.product_id))}</td><td>${fmtDate(l.production_date)}</td><td>${fmtDate(l.expiry_date)}${l.expiry_date<today?' <span class="pill red">scaduto</span>':l.expiry_date<=soon?' <span class="pill">scade presto</span>':''}</td><td>${l.quantity_initial}</td><td>${l.quantity_available}</td><td>${statusPill(l.status)}</td><td><button class="small" onclick="opsShowBaseQr('${l.id}')">QR</button> <button class="small" onclick="printLotLabel('${l.id}')">Etichetta</button> <button class="small" onclick="lotTrace('${l.id}')">Tracciabilità</button> <button class="small ${opsIsBlocked(l)?'':'danger-ghost'}" onclick="opsSetLotBlock('base','${l.id}','${opsIsBlocked(l)?'unblocked':'blocked'}')">${opsIsBlocked(l)?'Sblocca':'Blocca'}</button></td></tr>`))
    :emptyState(mode==='scadenza'?'Nessun lotto da controllare':'Nessun lotto presente',mode==='scadenza'?'Nessun lotto disponibile è scaduto o in scadenza entro 7 giorni.':'I lotti creati in Produzione appariranno qui.','','')}`;
}
function ingredientCardData(i){
  const lots=state.ingredient_lots.filter(l=>l.ingredient_id===i.id)
    .sort((a,b)=>String(a.expiry_date||'9999-12-31').localeCompare(String(b.expiry_date||'9999-12-31')));
  const qty=lots.reduce((a,l)=>a+Number(l.quantity_available||0),0);
  const availableLots=lots.filter(l=>Number(l.quantity_available||0)>0);
  const nearest=availableLots.find(l=>l.expiry_date)||null;
  const today=todayISO();
  let status={label:'OK',cls:'green',rank:3};
  if(nearest?.expiry_date<today) status={label:'Scaduto',cls:'red',rank:0};
  else if(qty<=0) status={label:'Esaurito',cls:'red',rank:1};
  else if(Number(i.min_stock||0)>0&&qty<=Number(i.min_stock)) status={label:'Sotto soglia',cls:'amber',rank:1};
  else if(nearest?.expiry_date&&nearest.expiry_date<=addDaysISO(today,30)) status={label:'Scade presto',cls:'amber',rank:2};
  return {i,lots,qty,nearest,status};
}
function viewIngredients(){
  if(!isAdmin()) return '<div class="card">Sezione riservata all’amministratore.</div>';
  const q=filters.ingredients.trim().toLowerCase();
  const all=state.ingredients.map(ingredientCardData)
    .sort((a,b)=>a.status.rank-b.status.rank||String(a.nearest?.expiry_date||'9999').localeCompare(String(b.nearest?.expiry_date||'9999'))||a.i.name.localeCompare(b.i.name,'it'));
  const mode=filters.ingredientsMode||'tutti';
  const rows=all.filter(({i,lots,qty,status})=>mode!=='sotto-soglia'||(i.active!==false&&qty<=Number(i.min_stock||0)&&(Number(i.min_stock||0)>0||qty<=0))).filter(({i,lots})=>!q||[i.name,ingredientSupplierName(i),i.supplier,...lots.map(l=>l.supplier_lot_code)].join(' ').toLowerCase().includes(q));
  const attention=all.filter(x=>x.status.rank<3).length;
  const cards=rows.map(({i,lots,qty,nearest,status})=>`
    <article class="ingredient-card">
      <div class="ingredient-card-head">
        <div><h3>${esc(i.name)}</h3>${ingredientSupplierName(i)?`<p>${esc(ingredientSupplierName(i))}</p>`:''}</div>
        <span class="pill ${status.cls}">${status.label}</span>
      </div>
      <div class="ingredient-metrics">
        <div><span>Giacenza</span><strong>${fmtQty(qty)} ${esc(i.unit)}</strong></div>
        <div><span>Scadenza più vicina</span><strong>${nearest?fmtDate(nearest.expiry_date):'—'}</strong></div>
      </div>
      <div class="ingredient-actions">
        <button class="primary" onclick="arrivedIngredientForm('${i.id}')">+ Aggiungi lotto</button>
        <button onclick="ingredientForm('${i.id}')">Modifica</button>
      </div>
      <details class="ingredient-lots">
        <summary>Vedi lotti (${lots.length})</summary>
        ${lots.length?`<div class="ingredient-lot-list">${lots.map(l=>{
          const expired=l.expiry_date&&l.expiry_date<todayISO()&&Number(l.quantity_available||0)>0;
          return `<div class="ingredient-lot">
            <div class="ingredient-lot-main"><strong>Lotto ${esc(l.supplier_lot_code)}</strong><span>${fmtQty(l.quantity_available)} ${esc(i.unit)} disponibili</span></div>
            <div class="ingredient-lot-meta"><span class="${expired?'text-danger':''}">Scade ${fmtDate(l.expiry_date)}</span>${l.received_date?`<span>Arrivato ${fmtDate(l.received_date)}</span>`:''}${l.unit_cost!=null?`<span>${euro(l.unit_cost)}/${esc(i.unit)}</span>`:''}${l.notes?`<span>${esc(l.notes)}</span>`:''}</div>
            <div class="ingredient-lot-actions"><button class="small" onclick="opsShowIngredientQr('${l.id}')">QR</button><button class="small" onclick="ingredientLotForm('${l.id}')">Modifica</button><button class="small ${opsIsBlocked(l)?'':'danger-ghost'}" onclick="opsSetLotBlock('ingredient','${l.id}','${opsIsBlocked(l)?'unblocked':'blocked'}')">${opsIsBlocked(l)?'Sblocca':'Blocca'}</button><button class="small danger-ghost" onclick="deleteIngredientLot('${l.id}')">Elimina</button></div>
          </div>`;}).join('')}</div>`:'<p class="muted ingredient-empty-lots">Nessun lotto. Premi “Aggiungi lotto” quando arriva.</p>'}
        <button class="danger-ghost ingredient-delete" onclick="deleteIngredient('${i.id}')">Elimina ingrediente</button>
      </details>
    </article>`).join('');
  return `<section class="ingredients-page">
    <div class="ingredients-hero">
      <div><h2>Ingredienti</h2><p>${mode==='sotto-soglia'?'Mostro solo ingredienti attivi sotto soglia o esauriti. Tocca Mostra tutti per l’elenco completo.':all.length?`${all.length} ingredienti${attention?` · ${attention} da controllare`:''}`:'Registra quello che arriva in laboratorio.'}</p></div>
      <div class="ingredients-head-actions">${mode==='sotto-soglia'?'<button onclick="goIngredientsFiltered(\'tutti\')">Mostra tutti</button>':''}<button onclick="go('suppliers')">Fornitori</button><button class="primary ingredients-add" onclick="arrivedIngredientForm()">+ Ingrediente arrivato</button></div>
    </div>
    <div class="ingredients-search"><input type="search" aria-label="Cerca ingrediente" placeholder="Cerca ingrediente, fornitore o lotto…" value="${esc(filters.ingredients)}" oninput="filters.ingredients=this.value;render();restoreFocus(this)"></div>
    ${cards?`<div class="ingredient-grid">${cards}</div>`:q?`<div class="card ingredient-empty"><h3>Nessun risultato</h3><p class="muted">Prova con un altro nome.</p><button onclick="filters.ingredients='';filters.ingredientsMode='tutti';render()">Mostra tutti</button></div>`:`<div class="card ingredient-empty"><h3>Nessun ingrediente</h3><p class="muted">Quando arriva una consegna, registrala in pochi secondi.</p><button class="primary" onclick="arrivedIngredientForm()">+ Ingrediente arrivato</button></div>`}
  </section>`;
}

async function sha256Hex(text){
  const bytes=new TextEncoder().encode(text);
  const digest=await crypto.subtle.digest('SHA-256',bytes);
  return [...new Uint8Array(digest)].map(b=>b.toString(16).padStart(2,'0')).join('');
}
async function unlockWarehouseMovements(event){
  event.preventDefault();
  if(!isAdmin()) return;
  const input=event.target.querySelector('[name=warehouse_password]');
  const password=input?.value||'';
  try{
    const hash=await sha256Hex(`${WAREHOUSE_MOVEMENTS_SALT}:${password}`);
    if(hash!==WAREHOUSE_MOVEMENTS_HASH){
      warehouseMovementsError='Password errata. Riprova.';
      render();
      setTimeout(()=>document.querySelector('[name=warehouse_password]')?.focus(),0);
      return;
    }
    warehouseMovementsUnlocked=true;
    warehouseMovementsError='';
    sessionStorage.setItem('menja-warehouse-movements-unlocked','1');
    if(HAS_SUPABASE) await loadData();
    toast('Movimenti magazzino sbloccati per questa sessione.');
    render();
  }catch(e){
    warehouseMovementsError='Impossibile verificare la password su questo browser.';
    render();
  }
}
function lockWarehouseMovements(rerender=true){
  warehouseMovementsUnlocked=false;
  warehouseMovementsError='';
  sessionStorage.removeItem('menja-warehouse-movements-unlocked');
  if(HAS_SUPABASE) state.stock_movements=[];
  if(rerender) render();
}
function viewWarehouse(){
  if(!isAdmin()) return '<div class="card">Sezione riservata all’amministratore.</div>';
  const bases=dashboardAggregates?Number(dashboardAggregates.bases_stock||0):state.lots.filter(l=>l.status==='in_magazzino'&&l.expiry_date>=todayISO()).reduce((a,l)=>a+Number(l.quantity_available||0),0);
  const movements=warehouseMovementsUnlocked
    ? `<section class="section"><div class="section-head"><h2>Movimenti</h2><button onclick="lockWarehouseMovements()">Blocca movimenti</button></div>${table(['Data','Tipo','Descrizione','Quantità','Note'],[...state.stock_movements].map(m=>`<tr><td>${fmtDate(m.movement_date||m.created_at)}</td><td>${esc(m.item_type)}</td><td>${esc(m.description)}</td><td>${m.quantity}</td><td>${esc(m.notes||'')}</td></tr>`))}${loadMoreButton('stockMovements','Carica altri movimenti')}</section>`
    : `<section class="section"><div class="card warehouse-lock"><div class="warehouse-lock-icon" aria-hidden="true">${navIcon('lock')}</div><div><h2>Movimenti protetti</h2><p class="muted">Inserisci la password amministratore per vedere i movimenti di magazzino. Lo sblocco resta attivo solo per questa sessione del browser.</p>
      ${warehouseMovementsError?`<div class="notice error" role="alert">${esc(warehouseMovementsError)}</div>`:''}
      <form class="warehouse-unlock-form" onsubmit="unlockWarehouseMovements(event)"><label>Password movimenti<input name="warehouse_password" type="password" inputmode="numeric" autocomplete="current-password" required autofocus></label><button class="primary" type="submit">Sblocca movimenti</button></form></div></div></section>`;
  return `<div class="grid">
  ${clickableCard({icon:'warehouse',title:'Basi disponibili',value:bases,sub:'vedi i lotti in magazzino',action:"go('lots')",label:'Apri lotti basi disponibili'})}
  ${clickableCard({icon:'lots',title:'Lotti in scadenza ≤7 giorni',value:state.lots.filter(l=>new Date(l.expiry_date)-new Date(todayISO())<=7*864e5&&Number(l.quantity_available)>0).length,sub:'controlla scadenze e FIFO',action:"go('lots')",label:'Apri lotti in scadenza'})}
  ${clickableCard({icon:'ingredients',title:'Ingredienti sotto soglia',value:state.ingredients.filter(i=>state.ingredient_lots.filter(l=>l.ingredient_id===i.id).reduce((a,l)=>a+Number(l.quantity_available||0),0)<=Number(i.min_stock||0)).length,sub:'controlla giacenze ingredienti',action:"go('ingredients')",label:'Apri ingredienti sotto soglia'})}
  </div>
  ${movements}`;
}
function viewDeliveries(){
  const rows=(isAdmin()?state.deliveries:state.deliveries.filter(d=>d.customer_id===profile.customer_id)).filter(d=>!d.hidden_at&&!cancelledOrderIds.has(d.order_id));
  if(!isAdmin()){
    const sorted=[...rows].sort((a,b)=>String(b.scheduled_date||'').localeCompare(String(a.scheduled_date||''))||new Date(b.created_at)-new Date(a.created_at));
    return `<section class="page-intro"><div><span class="eyebrow">Menja i Mut</span><h2>Consegne / ritiri</h2><p>Date e documenti dei tuoi ordini.</p></div><button class="primary big-btn" onclick="go('new-order')">Nuovo ordine</button></section>
    ${sorted.length?`<div class="info-cards">${sorted.map(d=>`<article class="info-card"><div class="info-icon">${navIcon('deliveries')}</div><div><span class="eyebrow">${fmtDate(d.scheduled_date)}</span><h3>${esc(d.address||'Ritiro in sede')}</h3><p>${d.ddt_number?'DDT '+esc(d.ddt_number):'Documento in preparazione'}</p></div><div class="info-side">${statusPill(d.status)}<button onclick="printDelivery('${d.id}')">Documento</button></div></article>`).join('')}</div>`:emptyState('Nessuna consegna o ritiro','I prossimi appuntamenti dei tuoi ordini appariranno qui.','Ordina ora','new-order')}${loadMoreButton('deliveries','Carica altre consegne/ritiri')}`;
  }
  return `<div class="section-head"><h2>Consegne / ritiri</h2></div>
  ${table(['Data','Cliente','Fascia','Indirizzo','DDT','Stato','Azioni'],[...rows].map(d=>`<tr><td>${fmtDate(d.scheduled_date)}</td><td>${esc(customerName(d.customer_id))}</td><td>${esc(d.time_slot||'—')}</td><td>${esc(d.address||'—')}</td><td>${esc(d.ddt_number||'—')}</td><td>${statusPill(d.status)}</td>
  <td><button class="small" onclick="deliveryForm('${d.id}')">Gestisci</button> <button class="small" onclick="printDelivery('${d.id}')">DDT</button></td></tr>`))}${loadMoreButton('deliveries','Carica altre consegne/ritiri')}`;
}
function viewInvoices(){
  const invoices=isAdmin()?state.invoices:state.invoices.filter(i=>i.customer_id===profile.customer_id);
  if(!isAdmin()){
    const payments=state.payments.filter(p=>p.customer_id===profile.customer_id);
    const open=dashboardAggregates?Number(dashboardAggregates.unpaid_residual||0):paymentSummaryForOrders(visibleOrders().filter(o=>o.customer_id===profile.customer_id),profile.customer_id).residual;
    return `<section class="page-intro"><div><span class="eyebrow">Menja i Mut</span><h2>Fatture e pagamenti</h2><p>Documenti e saldo sempre disponibili nella tua area.</p></div><div class="balance-card"><span>Da pagare</span><strong>${euro(open)}</strong></div></section>
    ${invoices.length?`<div class="info-cards">${[...invoices].map(i=>`<article class="info-card"><div class="info-icon">${navIcon('invoices')}</div><div><span class="eyebrow">Fattura ${esc(i.number||'—')} · ${fmtDate(i.issue_date)}</span><h3>${euro(i.amount)}</h3><p>Pagato ${euro(i.paid_amount)} · residuo ${euro(i.status==='annullata'?0:Math.max(0,Number(i.amount)-Number(i.paid_amount||0)))} · scadenza ${fmtDate(i.due_date)}${i.order_id?' · ordine collegato':''}</p></div><div class="info-side">${statusPill(i.status)}</div></article>`).join('')}</div>`:emptyState('Nessuna fattura presente','Le fatture dei tuoi ordini appariranno qui.','Vai agli ordini','orders')}
    <section class="section"><h2>Pagamenti</h2>${payments.length?`<div class="info-cards">${[...payments].map(p=>`<article class="info-card compact"><div><span class="eyebrow">${fmtDate(p.paid_at)} · ${esc(p.method||'Pagamento')}</span><h3>${euro(p.amount)}</h3><p>${esc(p.notes||'Pagamento registrato')}${p.voided_at?' · <strong>annullato</strong>'+(p.void_reason?' ('+esc(p.void_reason)+')':''):''}</p></div></article>`).join('')}</div>`:emptyState('Nessun pagamento registrato','Quando registreremo un pagamento lo vedrai in questa sezione.','','')}${loadMoreButton('invoices','Carica altre fatture')}${loadMoreButton('payments','Carica altri pagamenti')}</section>`;
  }
  return `<div class="section-head"><div><h2>Fatture e pagamenti</h2><p class="muted">Incassato ${euro(dashboardAggregates?dashboardAggregates.collected:paymentSummaryForOrders(visibleOrders()).paid)} · da incassare ${euro(dashboardAggregates?dashboardAggregates.unpaid_residual:paymentSummaryForOrders(visibleOrders()).residual)}</p></div><div class="row"><button onclick="paymentForm()">+ Pagamento</button><button class="primary" onclick="invoiceForm()">+ Fattura</button></div></div>
  ${table(['Numero','Cliente','Emissione','Scadenza','Importo','Pagato','Residuo','Stato'],[...invoices].map(i=>`<tr><td>${esc(i.number||'—')}</td><td>${esc(customerName(i.customer_id))}</td><td>${fmtDate(i.issue_date)}</td><td>${fmtDate(i.due_date)}</td><td>${euro(i.amount)}</td><td>${euro(i.paid_amount)}</td><td>${euro(i.status==='annullata'?0:Math.max(0,Number(i.amount)-Number(i.paid_amount||0)))}</td><td>${statusPill(i.status)}${i.order_id?'<br><span class="muted">ordine collegato</span>':''}</td></tr>`))}
  <section class="section"><h2>Pagamenti</h2>${table(['Data','Cliente','Importo','Metodo','Note'],[...state.payments].map(p=>`<tr class="${p.voided_at?'payment-row-voided':''}"><td>${fmtDate(p.paid_at)}</td><td>${esc(customerName(p.customer_id))}</td><td>${euro(p.amount)}${p.voided_at?'<br><span class="pill red">annullato</span>':''}</td><td>${esc(p.method||'—')}</td><td>${esc(p.notes||'')}${p.void_reason?'<br><span class="muted">Annullo: '+esc(p.void_reason)+'</span>':''}</td></tr>`))}${loadMoreButton('invoices','Carica altre fatture')}${loadMoreButton('payments','Carica altri pagamenti')}</section>`;
}
/* ---------- HACCP · Controllo ASL ----------
   Fascicolo solo admin: riunisce dati già registrati nel gestionale e
   l'archivio dei documenti esterni. Non crea manuale, SCIA, analisi o
   certificati: quelli vanno caricati da Massimo/consulente. */
const ASL_DOCUMENT_CATEGORIES=[
  ['manuale_autocontrollo','Manuale di autocontrollo / HACCP',true],
  ['scia_registrazione','SCIA / registrazione sanitaria',true],
  ['planimetria','Planimetria e layout locali',true],
  ['formazione','Formazione alimentaristi / HACCP',true],
  ['schede_tecniche','Schede tecniche materie prime',true],
  ['conformita_imballaggi','Conformità imballaggi e materiali a contatto',true],
  ['schede_sicurezza','Schede sicurezza detergenti',true],
  ['tarature','Taratura termometri / bilance',true],
  ['manutenzione','Manutenzione attrezzature',false],
  ['analisi','Analisi acqua / prodotti / shelf-life',false],
  ['controllo_infestanti','Controllo infestanti',false],
  ['rifiuti','Gestione rifiuti',false],
  ['contratti_fornitori','Contratti e documenti fornitori',false],
  ['etichette_approvate','Etichette approvate',true],
  ['procedure_richiamo','Procedure di richiamo / ritiro',true],
  ['verbali_asl','Verbali ASL e prescrizioni',false],
  ['altro','Altro documento',false]
];
const ASL_EXTERNAL_DOCS_TEXT='Documenti esterni da caricare: manuale di autocontrollo/HACCP firmato, SCIA o registrazione sanitaria, planimetria, attestati di formazione, schede tecniche di materie prime e imballaggi, dichiarazioni di conformità dei materiali a contatto, schede di sicurezza dei detergenti, tarature, manutenzioni, eventuali analisi, controllo infestanti, rifiuti, etichette approvate, procedure di richiamo e verbali ASL. Il gestionale li archivia e ne segnala scadenze/mancanze, ma non li crea né li valida.';
let aslFrom=addDaysISO(todayISO(),-89), aslTo=todayISO(), aslDataset=null, aslDatasetKey='', aslLoading=false, aslReloadPending=false, aslLoadError='', aslDocCategory='tutte', aslDocSearch='';
function aslCategoryLabel(v){ return ASL_DOCUMENT_CATEGORIES.find(c=>c[0]===v)?.[1]||'Altro documento'; }
function aslCompany(){ return (state.haccp_company_profile||[]).find(x=>Number(x.id)===1)||(state.haccp_company_profile||[])[0]||{}; }
function aslDocuments(){ return [...(state.haccp_documents||[])].filter(d=>d.active!==false).sort((a,b)=>String(a.expiry_date||'9999-12-31').localeCompare(String(b.expiry_date||'9999-12-31'))||String(b.document_date||b.created_at||'').localeCompare(String(a.document_date||a.created_at||''))); }
function aslDateInRange(v,from=aslFrom,to=aslTo){ const d=String(v||'').slice(0,10); return !!d&&d>=from&&d<=to; }
function aslUniqueRows(rows){ const map=new Map(); for(const r of rows||[]) if(r?.id) map.set(r.id,r); return [...map.values()]; }
function aslStateDataset(){
  const productions=(state.productions||[]).filter(p=>aslDateInRange(p.production_date)||['pianificata','in_corso'].includes(p.status));
  const prodIds=new Set(productions.map(p=>p.id));
  const lots=(state.lots||[]).filter(l=>prodIds.has(l.production_id)||aslDateInRange(l.production_date)||Number(l.quantity_available||0)>0);
  const lotIds=new Set(lots.map(l=>l.id));
  const usages=(state.production_ingredient_usages||[]).filter(u=>prodIds.has(u.production_id));
  const usedLotIds=new Set(usages.map(u=>u.ingredient_lot_id).filter(Boolean));
  const ingredientLots=(state.ingredient_lots||[]).filter(l=>usedLotIds.has(l.id)||Number(l.quantity_available||0)>0||(l.expiry_date&&l.expiry_date>=aslFrom));
  const allocations=(state.lot_allocations||[]).filter(a=>lotIds.has(a.lot_id));
  const allocOrderIds=new Set(allocations.map(a=>a.order_id));
  const orders=(state.orders||[]).filter(o=>o.status!=='annullato'&&(allocOrderIds.has(o.id)||aslDateInRange(o.requested_date)||aslDateInRange(o.created_at)));
  const orderIds=new Set(orders.map(o=>o.id));
  const days=(state.haccp_days||[]).filter(d=>aslDateInRange(d.day));
  const dayIds=new Set(days.map(d=>d.id));
  return {
    source:HAS_SUPABASE?'dati già caricati nel gestionale':'demo locale',complete:!HAS_SUPABASE,loadedAt:new Date().toISOString(),
    company:aslCompany(),documents:aslDocuments(),products:state.products||[],customers:state.customers||[],
    suppliers:state.suppliers||[],ingredients:state.ingredients||[],haccp_items:state.haccp_items||[],
    haccp_days:days,haccp_checks:(state.haccp_checks||[]).filter(c=>dayIds.has(c.day_id)),
    productions,lots,usages,ingredient_lots:ingredientLots,allocations,orders,
    deliveries:(state.deliveries||[]).filter(d=>orderIds.has(d.order_id)||aslDateInRange(d.scheduled_date)),
    recall_events:(state.lot_recall_events||[]).filter(e=>aslDateInRange(e.created_at)||['blocked','recall'].includes(e.action))
  };
}
async function aslFetchByIds(table,column,ids){
  const unique=[...new Set((ids||[]).filter(Boolean))], out=[];
  for(let i=0;i<unique.length;i+=100){
    const chunk=unique.slice(i,i+100); let from=0;
    while(true){
      const {data,error}=await sb.from(table).select('*').in(column,chunk).order('id',{ascending:true}).range(from,from+999);
      if(error) throw error;
      out.push(...(data||[]));
      if(!data||data.length<1000) break;
      from+=1000;
    }
  }
  return aslUniqueRows(out);
}
async function aslLoadDataset(force=false){
  if(!isAdmin()) return;
  if(aslLoading){ aslReloadPending=true; return; }
  const key=aslFrom+'|'+aslTo;
  if(!force&&aslDataset&&aslDatasetKey===key) return;
  if(!HAS_SUPABASE){ aslDataset=aslStateDataset(); aslDatasetKey=key; aslLoadError=''; return; }
  aslLoading=true; aslLoadError=''; if(section==='haccp'&&haccpTab==='asl') render();
  try{
    const [companyRows,documents,products,customers,suppliers,ingredients,haccpItems,days,productionsPeriod,productionsOpen,lotsPeriod,lotsAvailable,ingredientAvailable,recallPeriod]=await Promise.all([
      haccpAslMigrationMissing?Promise.resolve([]):fetchAllRowsPaginated('haccp_company_profile'),
      haccpAslMigrationMissing?Promise.resolve([]):fetchAllRowsPaginated('haccp_documents',{apply:q=>q.eq('active',true)}),
      fetchAllRowsPaginated('products'),fetchAllRowsPaginated('customers'),
      fetchAllRowsPaginated('suppliers').then(rows=>({rows,ok:true})).catch(()=>({rows:state.suppliers||[],ok:false})),
      fetchAllRowsPaginated('ingredients'),fetchAllRowsPaginated('haccp_items'),
      fetchAllRowsPaginated('haccp_days',{apply:q=>q.gte('day',aslFrom).lte('day',aslTo)}),
      fetchAllRowsPaginated('productions',{apply:q=>q.gte('production_date',aslFrom).lte('production_date',aslTo)}),
      fetchAllRowsPaginated('productions',{apply:q=>q.in('status',['pianificata','in_corso'])}),
      fetchAllRowsPaginated('lots',{apply:q=>q.gte('production_date',aslFrom).lte('production_date',aslTo)}),
      fetchAllRowsPaginated('lots',{apply:q=>q.gt('quantity_available',0)}),
      fetchAllRowsPaginated('ingredient_lots',{apply:q=>q.or(`quantity_available.gt.0,expiry_date.gte.${aslFrom}`)}),
      fetchAllRowsPaginated('lot_recall_events',{apply:q=>q.gte('created_at',aslFrom+'T00:00:00').lte('created_at',aslTo+'T23:59:59')}).then(rows=>({rows,ok:true})).catch(()=>({rows:[],ok:false}))
    ]);
    const suppliersRows=suppliers.rows, recallPeriodRows=recallPeriod.rows;
    const productions=aslUniqueRows([...productionsPeriod,...productionsOpen]);
    const lotsByProduction=await aslFetchByIds('lots','production_id',productions.map(p=>p.id));
    const lots=aslUniqueRows([...lotsPeriod,...lotsAvailable,...lotsByProduction]);
    const [checks,usages,allocations]=await Promise.all([
      aslFetchByIds('haccp_checks','day_id',days.map(d=>d.id)),
      aslFetchByIds('production_ingredient_usages','production_id',productions.map(p=>p.id)),
      aslFetchByIds('lot_allocations','lot_id',lots.map(l=>l.id))
    ]);
    const usedIngredientLots=await aslFetchByIds('ingredient_lots','id',usages.map(u=>u.ingredient_lot_id));
    const ingredientLots=aslUniqueRows([...ingredientAvailable,...usedIngredientLots]);
    const [ordersByAllocation,ordersPeriod]=await Promise.all([
      aslFetchByIds('orders','id',allocations.map(a=>a.order_id)),
      fetchAllRowsPaginated('orders',{apply:q=>q.neq('status','annullato').gte('requested_date',aslFrom).lte('requested_date',aslTo)})
    ]);
    const orders=aslUniqueRows([...ordersByAllocation,...ordersPeriod]).filter(o=>o.status!=='annullato');
    const deliveries=await aslFetchByIds('deliveries','order_id',orders.map(o=>o.id));
    const blockedResult=await fetchAllRowsPaginated('lot_recall_events',{apply:q=>q.in('action',['blocked','recall'])}).then(rows=>({rows,ok:true})).catch(()=>({rows:[],ok:false})); const blockedEvents=blockedResult.rows;
    const aslComplete=!haccpAslMigrationMissing&&suppliers.ok&&recallPeriod.ok&&blockedResult.ok;
    if(!aslComplete) aslLoadError='Caricamento ASL parziale: '+(haccpAslMigrationMissing?'migrazione profilo/documenti non attiva. ':'')+(!suppliers.ok?'fornitori non caricati completamente. ':'')+(!recallPeriod.ok||!blockedResult.ok?'blocchi/richiami non caricati completamente.':'');
    aslDataset={source:aslComplete?'Supabase, caricamento completo del periodo':'Supabase, caricamento parziale del periodo',complete:aslComplete,loadedAt:new Date().toISOString(),
      company:companyRows.find(x=>Number(x.id)===1)||companyRows[0]||aslCompany(),
      documents:[...documents].sort((a,b)=>String(a.expiry_date||'9999-12-31').localeCompare(String(b.expiry_date||'9999-12-31'))),
      products,customers,suppliers:suppliersRows,ingredients,haccp_items:haccpItems,haccp_days:days,haccp_checks:checks,
      productions,lots,usages,ingredient_lots:ingredientLots,allocations,orders,deliveries,
      recall_events:aslUniqueRows([...recallPeriodRows,...blockedEvents])};
    aslDatasetKey=key;
  }catch(e){
    aslLoadError=friendlyError(e);
    aslDataset=aslStateDataset(); aslDatasetKey=key;
  }finally{
    aslLoading=false;
    if(section==='haccp'&&haccpTab==='asl'&&!isInteracting()) render();
    if(aslReloadPending){ aslReloadPending=false; void aslLoadDataset(true); }
  }
}
function aslData(){ return aslDataset&&aslDatasetKey===aslFrom+'|'+aslTo?aslDataset:aslStateDataset(); }
function aslSetPeriod(days){
  if(days==='custom') return;
  aslTo=todayISO(); aslFrom=addDaysISO(aslTo,-(Number(days)-1)); aslDataset=null; render(); void aslLoadDataset(true);
}
function aslSetDate(which,value){
  if(!value) return;
  if(which==='from') aslFrom=value; else aslTo=value;
  if(aslFrom>aslTo){ const t=aslFrom; aslFrom=aslTo; aslTo=t; }
  aslDataset=null; render(); void aslLoadDataset(true);
}
function aslCheckKind(item){
  const t=`${item?.equipment||''} ${item?.check_type||''}`.toLowerCase();
  if(/temperatura|frigo|freezer|congelatore|termometro/.test(t)) return 'temperature';
  if(/puliz|igien|sanific|lavaggio|disinf/.test(t)) return 'pulizie';
  return 'altri';
}
function aslCheckRows(data){
  const items=new Map((data.haccp_items||[]).map(i=>[i.id,i]));
  const days=new Map((data.haccp_days||[]).map(d=>[d.id,d]));
  return (data.haccp_checks||[]).map(c=>{
    const item=items.get(c.item_id)||{}, day=days.get(c.day_id)||{};
    return {...c,item,day:day.day||'',closed:!!day.closed,kind:aslCheckKind(item)};
  }).sort((a,b)=>String(a.day).localeCompare(String(b.day))||String(a.item.equipment||'').localeCompare(String(b.item.equipment||''),'it'));
}
function aslTempStatus(row){
  if(row.kind!=='temperature') return '';
  const value=String(row.value||'').replace(',','.');
  const num=Number((value.match(/-?\d+(?:\.\d+)?/)||[])[0]);
  if(!Number.isFinite(num)) return row.done===true?'valore non numerico':'valore mancante';
  const expected=String(row.item.expected_value||'');
  const nums=[...expected.replaceAll(',','.').matchAll(/-?\d+(?:\.\d+)?/g)].map(m=>Number(m[0]));
  if(nums.length>=2){ const min=Math.min(nums[0],nums[1]),max=Math.max(nums[0],nums[1]); return num<min||num>max?`fuori intervallo ${min}–${max} °C`:'nei limiti indicati'; }
  if(nums.length===1&&/max|massimo|≤|<=|entro/.test(expected.toLowerCase())) return num>nums[0]?`sopra ${nums[0]} °C`:'nei limiti indicati';
  return 'da confrontare con il limite del manuale';
}
function aslSupplierForIngredient(data,ingredient){
  return (data.suppliers||[]).find(s=>s.id===ingredient?.supplier_id)?.name||ingredient?.supplier||'—';
}
function aslTraceRows(data){
  const products=new Map((data.products||[]).map(p=>[p.id,p]));
  const productions=new Map((data.productions||[]).map(p=>[p.id,p]));
  const ingredients=new Map((data.ingredients||[]).map(i=>[i.id,i]));
  const ingredientLots=new Map((data.ingredient_lots||[]).map(l=>[l.id,l]));
  const orders=new Map((data.orders||[]).map(o=>[o.id,o]));
  const customers=new Map((data.customers||[]).map(c=>[c.id,c]));
  return [...(data.lots||[])].sort((a,b)=>String(b.production_date||'').localeCompare(String(a.production_date||''))||String(a.code).localeCompare(String(b.code))).map(lot=>{
    const production=productions.get(lot.production_id)||null;
    const usages=(data.usages||[]).filter(u=>u.production_id===lot.production_id).map(u=>{
      const il=ingredientLots.get(u.ingredient_lot_id), ing=ingredients.get(il?.ingredient_id||u.ingredient_id_snapshot);
      return {usage:u,lot:il,ingredient:ing,name:ing?.name||u.ingredient_name_snapshot||'Ingrediente eliminato',
        supplier:ing?aslSupplierForIngredient(data,ing):(u.supplier_snapshot||'—'),
        code:il?.supplier_lot_code||u.supplier_lot_code_snapshot||'lotto eliminato',
        expiry:il?.expiry_date||u.lot_expiry_date_snapshot||null,unit:ing?.unit||u.unit_snapshot||''};
    });
    const customerMap=new Map();
    for(const a of (data.allocations||[]).filter(x=>x.lot_id===lot.id)){
      const order=orders.get(a.order_id); if(!order||order.status==='annullato') continue;
      const customer=customers.get(order.customer_id);
      const delivery=(data.deliveries||[]).find(d=>d.order_id===order.id&&!d.hidden_at);
      const delivered=!!a.delivered||['consegnato','ritirato'].includes(order.status)||['consegnata','ritirata'].includes(delivery?.status);
      const key=order.customer_id;
      const row=customerMap.get(key)||{name:customer?.name||'Cliente',type:customer?.type||'',quantity:0,deliveredQuantity:0,orders:[]};
      row.quantity+=Number(a.quantity||0); if(delivered) row.deliveredQuantity+=Number(a.quantity||0);
      row.orders.push({date:delivery?.scheduled_date||order.requested_date||String(order.created_at||'').slice(0,10),quantity:a.quantity,status:order.status,delivered,ddt:delivery?.ddt_number||''});
      customerMap.set(key,row);
    }
    return {lot,production,product:products.get(lot.product_id)||null,usages,customers:[...customerMap.values()]};
  });
}
function aslMissingSummary(data){
  const today=todayISO(), soon=addDaysISO(today,30), missing=[];
  const company=data.company||{};
  const companyFields=[['legal_name','ragione sociale'],['address','indirizzo sede'],['city','città'],['postal_code','CAP'],['province','provincia'],['vat_number','P. IVA'],['responsible_name','responsabile autocontrollo'],['activity_description','attività'],['registration_type','tipo registrazione/SCIA'],['registration_number','numero registrazione/SCIA']];
  const companyMissing=companyFields.filter(([k])=>!String(company[k]||'').trim()).map(([,label])=>label);
  if(companyMissing.length) missing.push({level:'attenzione',title:'Dati azienda incompleti',detail:companyMissing.join(', ')});
  const docs=data.documents||[];
  for(const [category,label,required] of ASL_DOCUMENT_CATEGORIES){
    const rows=docs.filter(d=>d.category===category);
    if(required&&!rows.length) missing.push({level:'mancante',title:'Documento esterno mancante',detail:label});
    for(const d of rows){
      if(d.expiry_date&&d.expiry_date<today) missing.push({level:'scaduto',title:'Documento scaduto',detail:`${d.title} · ${label} · scaduto il ${fmtDate(d.expiry_date)}`});
      else if(d.expiry_date&&d.expiry_date<=soon) missing.push({level:'attenzione',title:'Documento in scadenza',detail:`${d.title} · ${label} · scade il ${fmtDate(d.expiry_date)}`});
      if(!d.file_path&&!d.external_url) missing.push({level:'attenzione',title:'Documento senza file o collegamento',detail:`${d.title} · ${label}`});
    }
  }
  const checks=aslCheckRows(data);
  const openDays=(data.haccp_days||[]).filter(d=>!d.closed).length;
  const incomplete=checks.filter(c=>c.done===null||c.done===undefined);
  const notDone=checks.filter(c=>c.done===false);
  const noCorrective=notDone.filter(c=>!String(c.corrective_action||c.notes||'').trim());
  const tempIssues=checks.filter(c=>/fuori|mancante|sopra|non numerico/.test(aslTempStatus(c)));
  if(!(data.haccp_days||[]).length) missing.push({level:'mancante',title:'Nessuna checklist nel periodo',detail:`Nessuna giornata HACCP registrata dal ${fmtDate(aslFrom)} al ${fmtDate(aslTo)}`});
  if(openDays) missing.push({level:'attenzione',title:'Giornate HACCP non chiuse',detail:`${openDays} giornate nel periodo risultano ancora aperte`});
  if(incomplete.length) missing.push({level:'attenzione',title:'Controlli non compilati',detail:`${incomplete.length} controlli senza esito fatto/non fatto`});
  if(notDone.length) missing.push({level:'non conformità',title:'Controlli non fatti',detail:`${notDone.length} controlli segnati non fatti nel periodo`});
  if(noCorrective.length) missing.push({level:'mancante',title:'Azioni correttive mancanti',detail:`${noCorrective.length} controlli non fatti senza nota/azione correttiva`});
  if(tempIssues.length) missing.push({level:'non conformità',title:'Temperature da verificare',detail:`${tempIssues.length} valori mancanti, non numerici o fuori dai limiti indicati nella checklist`});
  const expiredBase=(data.lots||[]).filter(l=>Number(l.quantity_available||0)>0&&l.expiry_date<today);
  const expiredIng=(data.ingredient_lots||[]).filter(l=>Number(l.quantity_available||0)>0&&l.expiry_date&&l.expiry_date<today);
  if(expiredBase.length) missing.push({level:'scaduto',title:'Basi scadute ancora disponibili',detail:expiredBase.map(l=>`${l.code} (${l.quantity_available} pz, scad. ${fmtDate(l.expiry_date)})`).join('; ')});
  if(expiredIng.length) missing.push({level:'scaduto',title:'Materie prime scadute ancora disponibili',detail:expiredIng.map(l=>`${l.supplier_lot_code} (scad. ${fmtDate(l.expiry_date)})`).join('; ')});
  const blocked=[...(data.lots||[]).filter(l=>['blocked','recall'].includes(l.recall_status)||l.status==='bloccato'),...(data.ingredient_lots||[]).filter(l=>['blocked','recall'].includes(l.recall_status))];
  if(blocked.length) missing.push({level:'bloccato',title:'Lotti bloccati o in richiamo',detail:`${blocked.length} lotti da mantenere separati e non utilizzare/consegnare`});
  const trace=aslTraceRows(data);
  const noUsage=trace.filter(r=>r.production?.status==='completata'&&!r.usages.length);
  if(noUsage.length) missing.push({level:'attenzione',title:'Produzioni senza lotti ingredienti registrati',detail:noUsage.map(r=>r.lot.code).join(', ')});
  const deliveredNoLot=(data.orders||[]).filter(o=>['consegnato','ritirato'].includes(o.status)&&!(data.allocations||[]).some(a=>a.order_id===o.id));
  if(deliveredNoLot.length) missing.push({level:'attenzione',title:'Ordini consegnati/ritirati senza lotto assegnato',detail:`${deliveredNoLot.length} ordini nel periodo senza tracciabilità lotto`});
  for(const p of (data.products||[]).filter(p=>p.active!==false)){
    const fields=[];
    if(!String(p.allergens||'').trim()) fields.push('allergeni');
    if(!String(p.ingredients_label||'').trim()) fields.push('ingredienti etichetta');
    if(!(p.label_net_weight_g||p.weight_g)) fields.push('peso netto');
    if(!String(p.storage_label||'').trim()) fields.push('conservazione/uso');
    if(!String(p.producer_label||'').trim()||/da completare/i.test(p.producer_label||'')) fields.push('produttore/indirizzo');
    if(!String(p.nutrition_label||'').trim()||/da inserire|da validare/i.test(p.nutrition_label||'')) fields.push('valori nutrizionali validati');
    if(fields.length) missing.push({level:'attenzione',title:'Etichetta da completare/validare',detail:`${p.name}: ${fields.join(', ')}`});
  }
  const supplierIssues=(data.suppliers||[]).filter(s=>s.active!==false&&(!String(s.address||'').trim()||!String(s.vat_number||s.fiscal_code||'').trim()));
  if(supplierIssues.length) missing.push({level:'attenzione',title:'Fornitori con anagrafica incompleta',detail:supplierIssues.map(s=>s.name).join(', ')+' · manca indirizzo e/o P. IVA/codice fiscale'});
  if(haccpAslMigrationMissing) missing.push({level:'mancante',title:'Archivio ASL non ancora attivato su Supabase',detail:'Esegui la migrazione 20270101_haccp_controllo_asl.sql per salvare profilo azienda e documenti'});
  if(aslLoadError) missing.push({level:'attenzione',title:'Caricamento completo non riuscito',detail:aslLoadError+' · il fascicolo usa i dati già caricati'});
  return missing;
}
function aslCompanyHtml(data,print=false){
  const c=data.company||{};
  const address=[c.address,[c.postal_code,c.city,c.province?`(${c.province})`:''].filter(Boolean).join(' ')].filter(Boolean).join(', ');
  const rows=[
    ['Ragione sociale',c.legal_name],['Insegna / attività',c.trade_name||'Menja i Mut — Pizza Lab'],
    ['Sede',address],['P. IVA / codice fiscale',[c.vat_number,c.fiscal_code].filter(Boolean).join(' · ')],
    ['Telefono / email',[c.phone,c.email,c.pec].filter(Boolean).join(' · ')],
    ['Responsabile autocontrollo',[c.responsible_name,c.responsible_role].filter(Boolean).join(' · ')],
    ['Attività',c.activity_description],
    ['Registrazione / SCIA',[c.registration_type,c.registration_number,c.registration_date?fmtDate(c.registration_date):''].filter(Boolean).join(' · ')],
    ['Note',c.notes]
  ];
  if(print) return `<table><tbody>${rows.map(([k,v])=>`<tr><th style="width:28%">${esc(k)}</th><td>${esc(v||'DA COMPLETARE')}</td></tr>`).join('')}</tbody></table>`;
  return `<div class="asl-company-grid">${rows.map(([k,v])=>`<div><span>${esc(k)}</span><strong>${esc(v||'Da completare')}</strong></div>`).join('')}</div>`;
}
function aslMissingHtml(data){
  const rows=aslMissingSummary(data);
  if(!rows.length) return '<div class="notice asl-ok"><strong>✓ Nessuna mancanza rilevata dai dati registrati.</strong><br>Restano da mostrare i documenti esterni caricati e da verificare con il consulente HACCP che manuale, procedure e limiti siano aggiornati.</div>';
  return `<div class="asl-missing-list">${rows.map(r=>`<article class="asl-missing ${/scaduto|non conformità|bloccato/.test(r.level)?'danger':''}"><span class="pill ${/scaduto|non conformità|bloccato/.test(r.level)?'red':'amber'}">${esc(r.level)}</span><div><strong>${esc(r.title)}</strong><p>${esc(r.detail)}</p></div></article>`).join('')}</div>`;
}
function aslCheckSummary(data){
  const rows=aslCheckRows(data);
  const count=kind=>rows.filter(r=>r.kind===kind);
  const stat=list=>({total:list.length,done:list.filter(r=>r.done===true).length,notDone:list.filter(r=>r.done===false).length,open:list.filter(r=>r.done===null||r.done===undefined).length});
  return {rows,total:stat(rows),temperature:stat(count('temperature')),cleaning:stat(count('pulizie')),other:stat(count('altri')),
    days:(data.haccp_days||[]).length,closedDays:(data.haccp_days||[]).filter(d=>d.closed).length};
}
function aslChecksTable(data,kind=''){
  const rows=aslCheckRows(data).filter(r=>!kind||r.kind===kind);
  if(!rows.length) return '<div class="empty">Nessun controllo registrato in questa categoria nel periodo scelto.</div>';
  return table(['Data','Attrezzatura / area','Controllo','Esito','Valore','Limite atteso','Note / azione correttiva','Registrato'],rows.map(r=>`<tr>
    <td>${fmtDate(r.day)}${r.closed?'<br><span class="muted">giornata chiusa</span>':''}</td>
    <td><strong>${esc(r.item.equipment||'Controllo')}</strong><br><span class="muted">${esc(r.item.responsible||'')}</span></td>
    <td>${esc(r.item.check_type||'—')}</td>
    <td>${r.done===true?'<span class="pill green">Fatto</span>':r.done===false?'<span class="pill red">Non fatto</span>':'<span class="pill amber">Da compilare</span>'}${r.kind==='temperature'?'<br><span class="muted">'+esc(aslTempStatus(r))+'</span>':''}</td>
    <td>${esc(r.value||'—')}</td><td>${esc(r.item.expected_value||'—')}</td>
    <td>${esc(r.corrective_action||r.notes||'—')}</td><td>${r.checked_at?fmtDate(r.checked_at)+' '+fmtTime(r.checked_at):'—'}</td></tr>`));
}
function aslNonconformitiesTable(data){
  const rows=aslCheckRows(data).filter(r=>r.done===false||String(r.corrective_action||'').trim()||/fuori|sopra/.test(aslTempStatus(r)));
  if(!rows.length) return '<div class="empty">Nessuna non conformità o azione correttiva registrata nel periodo.</div>';
  return table(['Data','Controllo','Problema','Azione correttiva / note','Stato'],rows.map(r=>`<tr><td>${fmtDate(r.day)}</td><td><strong>${esc(r.item.equipment||'Controllo')}</strong><br>${esc(r.item.check_type||'')}</td>
    <td>${r.done===false?'Controllo non fatto':esc(aslTempStatus(r))}${r.value?'<br>Valore: '+esc(r.value):''}</td>
    <td>${esc(r.corrective_action||r.notes||'DA REGISTRARE')}</td><td>${String(r.corrective_action||r.notes||'').trim()?'<span class="pill amber">Da verificare chiusura</span>':'<span class="pill red">Azione mancante</span>'}</td></tr>`));
}
function aslTraceTable(data){
  const rows=aslTraceRows(data);
  if(!rows.length) return '<div class="empty">Nessun lotto basi nel periodo o in magazzino.</div>';
  return table(['Lotto basi','Prodotto / produzione','Quantità e stato','Materie prime e lotti fornitori','Clienti e consegne'],rows.map(r=>`<tr>
    <td><strong>${esc(r.lot.code)}</strong><br>Produzione ${fmtDate(r.lot.production_date)}<br>Scadenza ${fmtDate(r.lot.expiry_date)}</td>
    <td>${esc(r.product?.name||'Prodotto')}<br>${esc(r.production?.status||'produzione non collegata')}${r.production?.responsible?'<br>Responsabile: '+esc(r.production.responsible):''}${r.production?.notes?'<br><span class="muted">'+esc(r.production.notes)+'</span>':''}</td>
    <td>Iniziali ${Number(r.lot.quantity_initial||0)} · disponibili ${Number(r.lot.quantity_available||0)}<br>${statusPill(r.lot.status)}${['blocked','recall'].includes(r.lot.recall_status)?'<br><span class="pill red">'+esc(r.lot.recall_status==='recall'?'Richiamo':'Bloccato')+'</span>':''}</td>
    <td>${r.usages.length?r.usages.map(u=>`<strong>${esc(u.name)}</strong> · lotto ${esc(u.code)} · ${esc(u.supplier)}<br><span class="muted">usati ${fmtQty(u.usage.quantity_used)} ${esc(u.unit)}${Number(u.usage.quantity_lost||0)?' · persi/buttati '+fmtQty(u.usage.quantity_lost)+' '+esc(u.unit)+(u.usage.loss_reason?' ('+esc(u.usage.loss_reason)+')':''):''} · scad. ${fmtDate(u.expiry)}</span>`).join('<hr>'):'<span class="text-danger">Nessun lotto ingrediente registrato</span>'}</td>
    <td>${r.customers.length?r.customers.map(c=>`<strong>${esc(c.name)}</strong> (${esc(c.type||'cliente')}) · ${c.quantity} basi${c.deliveredQuantity?' · '+c.deliveredQuantity+' consegnate/ritirate':''}<br><span class="muted">${c.orders.map(o=>fmtDate(o.date)+' · '+o.quantity+' · '+esc(o.status)+(o.ddt?' · DDT '+esc(o.ddt):'')).join('<br>')}</span>`).join('<hr>'):'Nessun cliente assegnato'}</td></tr>`));
}
function aslIngredientLotsTable(data){
  const rows=[...(data.ingredient_lots||[])].sort((a,b)=>String(a.expiry_date||'9999-12-31').localeCompare(String(b.expiry_date||'9999-12-31')));
  if(!rows.length) return '<div class="empty">Nessun lotto materia prima disponibile o usato nel periodo.</div>';
  const ingredients=new Map((data.ingredients||[]).map(i=>[i.id,i])), today=todayISO();
  return table(['Materia prima','Fornitore','Lotto fornitore','Arrivo','Scadenza','Disponibile','Stato'],rows.map(l=>{
    const ing=ingredients.get(l.ingredient_id)||{};
    const expired=l.expiry_date&&l.expiry_date<today&&Number(l.quantity_available||0)>0;
    return `<tr><td><strong>${esc(ing.name||'Ingrediente')}</strong>${ing.notes?'<br><span class="muted">'+esc(ing.notes)+'</span>':''}</td>
      <td>${esc(aslSupplierForIngredient(data,ing))}</td><td>${esc(l.supplier_lot_code)}</td><td>${fmtDate(l.received_date)}</td>
      <td>${fmtDate(l.expiry_date)}${expired?' <span class="pill red">scaduto</span>':''}</td>
      <td>${fmtQty(l.quantity_available)} ${esc(ing.unit||'')}</td>
      <td>${['blocked','recall'].includes(l.recall_status)?'<span class="pill red">'+esc(l.recall_status==='recall'?'Richiamo':'Bloccato')+'</span>':'<span class="pill green">Utilizzabile</span>'}${l.notes?'<br><span class="muted">'+esc(l.notes)+'</span>':''}</td></tr>`;
  }));
}
function aslExpiriesTable(data){
  const today=todayISO(), soon=addDaysISO(today,30), rows=[];
  for(const l of data.lots||[]) if(Number(l.quantity_available||0)>0&&l.expiry_date<=soon) rows.push({date:l.expiry_date,type:'Lotto basi',name:l.code,detail:`${l.quantity_available} basi disponibili · ${(data.products||[]).find(p=>p.id===l.product_id)?.name||'Prodotto'}`});
  const ingredients=new Map((data.ingredients||[]).map(i=>[i.id,i]));
  for(const l of data.ingredient_lots||[]) if(Number(l.quantity_available||0)>0&&l.expiry_date&&l.expiry_date<=soon) rows.push({date:l.expiry_date,type:'Materia prima',name:`${ingredients.get(l.ingredient_id)?.name||'Ingrediente'} · ${l.supplier_lot_code}`,detail:`${fmtQty(l.quantity_available)} ${ingredients.get(l.ingredient_id)?.unit||''} disponibili`});
  for(const d of data.documents||[]) if(d.expiry_date&&d.expiry_date<=soon) rows.push({date:d.expiry_date,type:'Documento',name:d.title,detail:aslCategoryLabel(d.category)});
  rows.sort((a,b)=>String(a.date).localeCompare(String(b.date)));
  if(!rows.length) return '<div class="empty">Nessuna scadenza già passata o entro 30 giorni tra giacenze e documenti caricati.</div>';
  return table(['Scadenza','Tipo','Elemento','Dettaglio','Stato'],rows.map(r=>`<tr><td>${fmtDate(r.date)}</td><td>${esc(r.type)}</td><td><strong>${esc(r.name)}</strong></td><td>${esc(r.detail)}</td><td>${r.date<today?'<span class="pill red">Scaduto</span>':'<span class="pill amber">Entro 30 giorni</span>'}</td></tr>`));
}
function aslLabelsTable(data){
  const products=[...(data.products||[])].filter(p=>p.active!==false);
  if(!products.length) return '<div class="empty">Nessun prodotto attivo.</div>';
  return table(['Prodotto','Ingredienti','Allergeni','Peso netto / shelf-life','Conservazione e uso','Produttore','Nutrizione'],products.map(p=>`<tr>
    <td><strong>${esc(p.name)}</strong><br>${esc(p.format||'')}</td><td>${esc(p.ingredients_label||'DA COMPLETARE')}</td>
    <td><strong>${esc(p.allergens||'DA COMPLETARE')}</strong></td><td>${esc(p.label_net_weight_g||p.weight_g||'—')} g<br>${esc(p.shelf_life_days||'—')} giorni</td>
    <td>${esc(p.storage_label||'DA COMPLETARE')}</td><td>${esc(p.producer_label||'DA COMPLETARE')}</td><td>${esc(p.nutrition_label||'DA COMPLETARE')}</td></tr>`));
}
function aslRecallTable(data){
  const rows=[...(data.recall_events||[])].sort((a,b)=>String(b.created_at||'').localeCompare(String(a.created_at||'')));
  if(!rows.length) return '<div class="empty">Nessun blocco, richiamo o evento collegato registrato nel periodo.</div>';
  return table(['Data','Tipo lotto','Lotto','Azione','Motivo','Clienti coinvolti registrati'],rows.map(e=>`<tr><td>${fmtDate(e.created_at)} ${fmtTime(e.created_at)}</td>
    <td>${e.lot_type==='base'?'Basi':'Materia prima'}</td><td><strong>${esc(e.lot_code_snapshot||e.lot_id||'—')}</strong></td>
    <td>${esc({blocked:'Blocco',recall:'Richiamo',unblocked:'Sblocco',closed:'Chiusura',note:'Nota'}[e.action]||e.action)}</td><td>${esc(e.reason||'—')}</td>
    <td>${Array.isArray(e.affected_customers)&&e.affected_customers.length?e.affected_customers.map(c=>esc(c.customer_name||c.name||'Cliente')+' · '+Number(c.quantity||0)+' basi').join('<br>'):'Nessuno registrato'}</td></tr>`));
}
function aslDocumentsTable(data,{adminActions=false}={}){
  let rows=data.documents||[];
  if(adminActions){
    const q=aslDocSearch.trim().toLowerCase();
    rows=rows.filter(d=>(aslDocCategory==='tutte'||d.category===aslDocCategory)&&(!q||JSON.stringify([d.title,d.description,d.issuer,d.file_name,aslCategoryLabel(d.category)]).toLowerCase().includes(q)));
  }
  const today=todayISO(), soon=addDaysISO(today,30);
  if(!rows.length) return `<div class="empty">${adminActions?'Nessun documento trovato con questi filtri.':'Nessun documento esterno caricato.'}</div>`;
  return table(['Categoria','Documento','Emittente / date','Scadenza','File','Note',...(adminActions?['Azioni']:[])],rows.map(d=>`<tr>
    <td>${esc(aslCategoryLabel(d.category))}</td><td><strong>${esc(d.title)}</strong>${d.description?'<br><span class="muted">'+esc(d.description)+'</span>':''}</td>
    <td>${esc(d.issuer||'—')}<br><span class="muted">Documento: ${fmtDate(d.document_date)}</span></td>
    <td>${fmtDate(d.expiry_date)}${d.expiry_date&&d.expiry_date<today?' <span class="pill red">scaduto</span>':d.expiry_date&&d.expiry_date<=soon?' <span class="pill amber">in scadenza</span>':''}</td>
    <td>${d.file_path?esc(d.file_name||'File caricato')+(d.file_size?'<br><span class="muted">'+aslFileSize(d.file_size)+'</span>':''):d.external_url?'Collegamento esterno':'<span class="text-danger">File mancante</span>'}</td>
    <td>${esc(d.notes||'—')}</td>
    ${adminActions?`<td><div class="row asl-doc-actions">${d.file_path||d.external_url?`<button class="small primary" onclick="aslOpenDocument('${d.id}')">Apri</button>`:''}<button class="small" onclick="aslDocumentForm('${d.id}')">Modifica</button><button class="small danger" onclick="aslDeleteDocument('${d.id}')">Elimina</button></div></td>`:''}</tr>`));
}
function aslFileSize(bytes){
  const n=Number(bytes||0); if(!n) return '';
  return n<1024?n+' B':n<1048576?fmtQty(Math.round(n/102.4)/10)+' KB':fmtQty(Math.round(n/104857.6)/10)+' MB';
}
function aslDocumentChecklistHtml(data){
  const docs=data.documents||[], today=todayISO();
  return `<div class="asl-doc-checklist">${ASL_DOCUMENT_CATEGORIES.map(([category,label,required])=>{
    const rows=docs.filter(d=>d.category===category);
    const expired=rows.filter(d=>d.expiry_date&&d.expiry_date<today).length;
    const status=!rows.length?(required?'<span class="pill red">Da caricare</span>':'<span class="pill">Se applicabile</span>'):expired?'<span class="pill red">Scaduto</span>':'<span class="pill green">'+rows.length+' caricati</span>';
    return `<div><span>${esc(label)}${required?' *':''}</span>${status}</div>`;
  }).join('')}</div><p class="muted">* Categoria normalmente da tenere nel fascicolo. L’elenco è un aiuto organizzativo: applicabilità e contenuti vanno confermati con consulente HACCP/ASL in base all’attività reale.</p>`;
}
function aslCompanyForm(){
  if(!isAdmin()) return;
  if(haccpAslMigrationMissing&&HAS_SUPABASE) return toast('Esegui prima la migrazione HACCP Controllo ASL su Supabase.');
  const c=aslCompany();
  genericForm('Dati azienda per controllo ASL',[
    {name:'legal_name',label:'Ragione sociale',full:true},{name:'trade_name',label:'Insegna / attività',full:true},
    {name:'address',label:'Indirizzo sede',full:true},{name:'city',label:'Città'},{name:'postal_code',label:'CAP'},{name:'province',label:'Provincia'},
    {name:'vat_number',label:'P. IVA'},{name:'fiscal_code',label:'Codice fiscale'},{name:'phone',label:'Telefono'},
    {name:'email',label:'Email',type:'email'},{name:'pec',label:'PEC',type:'email'},
    {name:'responsible_name',label:'Responsabile autocontrollo'},{name:'responsible_role',label:'Ruolo responsabile'},
    {name:'activity_description',label:'Descrizione attività',type:'textarea'},
    {name:'registration_type',label:'Tipo registrazione / SCIA'},{name:'registration_number',label:'Numero registrazione / SCIA'},
    {name:'registration_date',label:'Data registrazione / SCIA',type:'date'},
    {name:'notes',label:'Note per fascicolo ASL',type:'textarea'}
  ],c,async v=>{
    const row={id:1,...Object.fromEntries(Object.entries(v).map(([k,val])=>[k,typeof val==='string'?(val.trim()||null):val]))};
    if(HAS_SUPABASE){
      const {data,error}=await sb.from('haccp_company_profile').upsert(row).select().single();
      if(error) throw error;
      state.haccp_company_profile=[data];
    }else{
      const existing=state.haccp_company_profile.find(x=>Number(x.id)===1);
      if(existing) Object.assign(existing,row); else state.haccp_company_profile.push(row);
      saveDemo();
    }
    aslDataset=null; toast('Dati azienda salvati nel fascicolo ASL.');
  });
}
function aslDocumentForm(id=''){
  if(!isAdmin()) return;
  if(haccpAslMigrationMissing&&HAS_SUPABASE) return toast('Esegui prima la migrazione HACCP Controllo ASL su Supabase.');
  const d=(state.haccp_documents||[]).find(x=>x.id===id)||{category:'manuale_autocontrollo',active:true};
  openModal(id?'Modifica documento ASL':'Carica documento esterno ASL',`<form id="aslDocumentForm" class="form-grid">
    <p class="full notice"><strong>Documento esterno:</strong> carica qui il file già predisposto o firmato da te, consulente, laboratorio, fornitore o ente. Il gestionale lo conserva in archivio privato e segnala la scadenza, ma non lo crea né lo valida.</p>
    <label>Categoria<select name="category">${ASL_DOCUMENT_CATEGORIES.map(([v,label])=>`<option value="${v}" ${v===d.category?'selected':''}>${esc(label)}</option>`).join('')}</select></label>
    <label class="full">Titolo documento<input name="title" required maxlength="180" value="${esc(d.title||'')}" placeholder="Es. Manuale autocontrollo firmato 2027"></label>
    <label>Emittente / autore<input name="issuer" value="${esc(d.issuer||'')}" placeholder="Consulente, laboratorio, fornitore, Comune/ASL…"></label>
    <label>Data documento<input name="document_date" type="date" value="${esc(d.document_date||'')}"></label>
    <label>Scadenza / revisione<input name="expiry_date" type="date" value="${esc(d.expiry_date||'')}"></label>
    <label class="full">Descrizione<textarea name="description" rows="3" placeholder="A cosa serve, versione, prodotto o attrezzatura collegata">${esc(d.description||'')}</textarea></label>
    <label class="full">File PDF o immagine<input name="file" type="file" accept="application/pdf,image/jpeg,image/png,image/webp"><small class="muted">PDF, JPG, PNG o WebP, massimo 20 MB. Archivio privato solo amministratore.${d.file_name?' File attuale: '+esc(d.file_name):''}</small></label>
    <label class="full">Oppure collegamento esterno HTTPS<input name="external_url" type="url" value="${esc(d.external_url||'')}" placeholder="https://…"></label>
    ${id&&(d.file_path||d.external_url)?'<label class="full checkbox-row"><input name="remove_file" type="checkbox" value="1"> Rimuovi file/collegamento attuale</label>':''}
    <label class="full">Note<textarea name="notes" rows="3" placeholder="Dove si trova l’originale, prescrizioni, prossima revisione…">${esc(d.notes||'')}</textarea></label>
    <div class="full row"><button class="primary">Salva documento</button><button type="button" onclick="closeModal()">Annulla</button></div>
  </form>`,{modalClass:'wide-modal'});
  const form=$('#aslDocumentForm');
  form.onsubmit=async e=>{
    e.preventDefault();
    const submit=form.querySelector('button.primary'); if(submit.disabled) return;
    submit.disabled=true; submit.textContent='Salvataggio…';
    const f=new FormData(form), file=form.elements.file.files?.[0];
    let uploadedPath='', oldPath=d.file_path||'';
    try{
      const row={category:f.get('category'),title:String(f.get('title')||'').trim(),
        description:String(f.get('description')||'').trim()||null,issuer:String(f.get('issuer')||'').trim()||null,
        document_date:f.get('document_date')||null,expiry_date:f.get('expiry_date')||null,
        external_url:String(f.get('external_url')||'').trim()||null,notes:String(f.get('notes')||'').trim()||null,
        active:true,file_path:oldPath||null,file_name:d.file_name||null,mime_type:d.mime_type||null,file_size:d.file_size||null};
      if(!row.title) throw new Error('Inserisci il titolo del documento.');
      if(row.document_date&&row.expiry_date&&row.expiry_date<row.document_date) throw new Error('La scadenza non può essere prima della data del documento.');
      if(row.external_url&&!/^https:\/\//i.test(row.external_url)) throw new Error('Il collegamento deve iniziare con https://');
      if(file){
        if(!['application/pdf','image/jpeg','image/png','image/webp'].includes(file.type)) throw new Error('File non valido: usa PDF, JPG, PNG o WebP.');
        if(file.size>20*1024*1024) throw new Error('File troppo grande: massimo 20 MB.');
        row.file_name=file.name; row.mime_type=file.type; row.file_size=file.size; row.external_url=null;
        if(HAS_SUPABASE){
          const ext=file.type==='application/pdf'?'pdf':file.type==='image/png'?'png':file.type==='image/webp'?'webp':'jpg';
          uploadedPath=`${id||uid()}/${Date.now()}.${ext}`;
          const {error}=await sb.storage.from('haccp-documents').upload(uploadedPath,file,{contentType:file.type,upsert:false});
          if(error) throw error;
          row.file_path=uploadedPath;
        }else{
          if(file.size>2*1024*1024) throw new Error('In demo locale il file può essere al massimo 2 MB.');
          row.external_url=await new Promise((resolve,reject)=>{const r=new FileReader();r.onload=()=>resolve(r.result);r.onerror=reject;r.readAsDataURL(file);});
          row.file_path=null;
        }
      }else if(f.get('remove_file')){
        row.file_path=null; row.file_name=null; row.mime_type=null; row.file_size=null; row.external_url=null;
      }else if(row.external_url){
        row.file_path=null; row.file_name=null; row.mime_type=null; row.file_size=null;
      }
      if(id) await dbUpdate('haccp_documents',id,row); else await dbInsert('haccp_documents',row);
      if(HAS_SUPABASE&&oldPath&&oldPath!==row.file_path) await sb.storage.from('haccp-documents').remove([oldPath]);
      aslDataset=null; closeModal(); toast('Documento salvato nell’archivio Controllo ASL.'); render();
    }catch(err){
      if(HAS_SUPABASE&&uploadedPath) await sb.storage.from('haccp-documents').remove([uploadedPath]);
      toast(friendlyError(err)); submit.disabled=false; submit.textContent='Salva documento';
    }
  };
}
async function aslOpenDocument(id){
  if(!isAdmin()) return;
  const d=(state.haccp_documents||[]).find(x=>x.id===id); if(!d) return toast('Documento non trovato.');
  try{
    if(d.file_path&&HAS_SUPABASE){
      const {data,error}=await sb.storage.from('haccp-documents').createSignedUrl(d.file_path,600);
      if(error||!data?.signedUrl) throw error||new Error('Collegamento temporaneo non creato.');
      window.open(data.signedUrl,'_blank','noopener');
    }else if(d.external_url) window.open(d.external_url,'_blank','noopener');
    else toast('Questo documento non ha ancora un file o collegamento.');
  }catch(e){ toast('Apertura documento non riuscita: '+friendlyError(e)); }
}
async function aslDeleteDocument(id){
  if(!isAdmin()) return;
  const d=(state.haccp_documents||[]).find(x=>x.id===id);
  if(!d||!confirm(`Eliminare “${d.title}” dall’archivio Controllo ASL? Il file caricato verrà rimosso.`)) return;
  try{
    await dbDelete('haccp_documents',id);
    if(HAS_SUPABASE&&d.file_path) await sb.storage.from('haccp-documents').remove([d.file_path]);
    aslDataset=null; toast('Documento eliminato dall’archivio ASL.'); render();
  }catch(e){ toast(friendlyError(e)); }
}
function aslPrintTable(headers,rows){
  if(!rows.length) return '<p class="empty-print">Nessun dato registrato.</p>';
  return `<table><thead><tr>${headers.map(h=>`<th>${esc(h)}</th>`).join('')}</tr></thead><tbody>${rows.join('')}</tbody></table>`;
}
function aslPrintSections(data,mode='completo'){
  const summary=aslCheckSummary(data), missing=aslMissingSummary(data);
  const sections=[];
  const add=(title,html)=>sections.push(`<section class="print-section"><h2>${esc(title)}</h2>${html}</section>`);
  if(mode==='completo'){
    add('1. Dati azienda e attività',aslCompanyHtml(data,true));
    add('2. Riepilogo e mancanze rilevate',missing.length?aslPrintTable(['Livello','Elemento','Dettaglio'],missing.map(r=>`<tr><td>${esc(r.level)}</td><td><strong>${esc(r.title)}</strong></td><td>${esc(r.detail)}</td></tr>`)):'<p>Nessuna mancanza rilevata dai dati registrati. Verificare comunque documenti esterni e manuale con il consulente HACCP.</p>');
  }
  if(['completo','checklist'].includes(mode)){
    add('Checklist giornaliere — riepilogo',`<p>Giornate registrate: <strong>${summary.days}</strong> · chiuse: <strong>${summary.closedDays}</strong> · controlli: <strong>${summary.total.total}</strong> · fatti: <strong>${summary.total.done}</strong> · non fatti: <strong>${summary.total.notDone}</strong> · da compilare: <strong>${summary.total.open}</strong>.</p>
      <p>Temperature: ${summary.temperature.done}/${summary.temperature.total} fatte · Pulizie: ${summary.cleaning.done}/${summary.cleaning.total} fatte · Altri controlli: ${summary.other.done}/${summary.other.total} fatti.</p>`);
    add('Temperature registrate',aslChecksTable(data,'temperature'));
    add('Pulizie e igiene registrate',aslChecksTable(data,'pulizie'));
    add('Altri controlli HACCP',aslChecksTable(data,'altri'));
    add('Non conformità e azioni correttive',aslNonconformitiesTable(data));
  }
  if(['completo','tracciabilita'].includes(mode)){
    add('Tracciabilità lotti basi, materie prime, fornitori e clienti',aslTraceTable(data));
    add('Lotti materie prime disponibili o usati nel periodo',aslIngredientLotsTable(data));
    add('Scadenze passate o entro 30 giorni',aslExpiriesTable(data));
    add('Blocchi, richiami e ritiri',aslRecallTable(data));
  }
  if(mode==='completo'){
    add('Prodotti, ingredienti, allergeni ed etichette',aslLabelsTable(data)+'<p><strong>Da validare</strong> con consulente HACCP/etichettatura prima della vendita: ingredienti in ordine decrescente, allergeni e possibili contaminazioni, peso netto reale, shelf-life, conservazione, valori nutrizionali, produttore e diciture.</p>');
  }
  if(['completo','documenti'].includes(mode)){
    add('Indice documenti esterni caricati',aslDocumentsTable(data)+'<p>I file allegati non sono incorporati in questa stampa: aprili dall’archivio Controllo ASL o stampali separatamente. '+esc(ASL_EXTERNAL_DOCS_TEXT)+'</p>');
  }
  return sections.join('');
}
function printAslFascicolo(mode='completo'){
  if(!isAdmin()) return toast('Fascicolo ASL riservato all’amministratore.');
  if(aslLoading||aslReloadPending) return toast('Attendi il caricamento completo dei dati ASL, poi stampa.');
  if(HAS_SUPABASE&&aslDatasetKey!==aslFrom+'|'+aslTo){ void aslLoadDataset(true); return toast('Dati ASL del periodo non ancora caricati: attendi qualche secondo e riprova la stampa.'); }
  const data=aslData(), titles={completo:'Fascicolo completo controllo ASL',checklist:'Checklist HACCP, temperature e pulizie',tracciabilita:'Tracciabilità lotti e scadenze',documenti:'Indice documenti esterni ASL'};
  const w=window.open('','_blank'); if(!w) return toast('Consenti le finestre pop-up per stampare o salvare il PDF.');
  const company=data.company||{};
  w.document.write(`<!doctype html><html lang="it"><head><meta charset="utf-8"><title>${esc(titles[mode]||titles.completo)}</title>
  <style>
    @page{size:A4 portrait;margin:13mm 11mm 15mm}
    *{box-sizing:border-box} body{font-family:Arial,Helvetica,sans-serif;color:#111;margin:0;font-size:10.5pt;line-height:1.35}
    header{display:flex;gap:16px;align-items:center;border-bottom:3px solid #b9822e;padding-bottom:12px;margin-bottom:16px}
    header img{width:128px;height:76px;object-fit:contain;background:#000} h1{font-size:20pt;margin:0 0 4px} h2{font-size:14pt;margin:0 0 9px;color:#5b430f}
    .meta{color:#444}.print-section{break-inside:auto;margin:0 0 20px}.print-section>h2{break-after:avoid;border-bottom:1px solid #c9a24b;padding-bottom:5px}
    table{width:100%;border-collapse:collapse;margin:8px 0 14px;font-size:8.6pt} th,td{border:1px solid #aaa;padding:5px 6px;text-align:left;vertical-align:top;overflow-wrap:normal;word-break:normal;hyphens:none}
    th{background:#f3ead2} thead{display:table-header-group} tr{break-inside:avoid} hr{border:0;border-top:1px solid #ddd;margin:5px 0}
    .pill{display:inline-block;border:1px solid #777;border-radius:99px;padding:1px 6px;font-size:8pt;font-weight:700}.pill.green{background:#e4f4e8}.pill.red{background:#fbe3e3}.pill.amber{background:#fff0c9}
    .muted{color:#555}.text-danger{color:#9b1111;font-weight:700}.empty,.empty-print{border:1px dashed #999;padding:10px;color:#444}
    .signatures{display:grid;grid-template-columns:1fr 1fr;gap:28px;margin-top:34px}.signatures div{border-top:1px solid #111;padding-top:7px}
    .toolbar{position:sticky;top:0;background:#fff;padding:10px 0;border-bottom:1px solid #ddd;margin-bottom:14px}.toolbar button{font-size:12pt;padding:9px 16px}
    @media print{.toolbar{display:none} body{margin:0} a{color:#111;text-decoration:none}}
  </style></head><body>
  <div class="toolbar"><button onclick="print()">Stampa / salva PDF A4</button></div>
  <header><img src="${location.origin}${location.pathname.replace(/[^/]*$/,'')}assets/logo-originale.jpg" alt="">
    <div><h1>${esc(titles[mode]||titles.completo)}</h1><div><strong>${esc(company.trade_name||'Menja i Mut — Pizza Lab')}</strong>${company.legal_name?' · '+esc(company.legal_name):''}</div>
    <div class="meta">Periodo: ${fmtDate(aslFrom)} – ${fmtDate(aslTo)} · Generato il ${fmtDate(todayISO())} alle ${fmtTime(new Date().toISOString())}<br>Fonte: ${esc(data.source||'Gestionale Menja i Mut')}${data.complete?' · caricamento completo del periodo':' · dati già caricati, verificare completezza'}</div></div></header>
  ${aslPrintSections(data,mode)}
  <section class="print-section"><h2>Dichiarazione e firme</h2>
    <p>Il presente fascicolo raccoglie i dati registrati nel gestionale e l’indice dei documenti esterni caricati. Non sostituisce manuale di autocontrollo, SCIA/registrazione, schede tecniche, analisi, attestati o altri documenti originali, che devono essere esibiti separatamente quando richiesti.</p>
    <div class="signatures"><div>Responsabile autocontrollo<br><br>${esc(company.responsible_name||'Nome e firma')}</div><div>Data e luogo<br><br>${fmtDate(todayISO())}${company.city?' · '+esc(company.city):''}</div></div>
  </section>
  </body></html>`);
  w.document.close();
}
function viewHaccpAsl(){
  const data=aslData(), summary=aslCheckSummary(data), missing=aslMissingSummary(data);
  const docs=data.documents||[], expiredDocs=docs.filter(d=>d.expiry_date&&d.expiry_date<todayISO()).length;
  const trace=aslTraceRows(data);
  return `<section class="asl-page">
    <div class="card asl-hero"><div><span class="eyebrow">Solo amministratore · pronto da mostrare</span><h2>Controllo ASL</h2>
      <p>Fascicolo unico con dati azienda, checklist, temperature, pulizie, non conformità, tracciabilità lotti/fornitori/clienti, scadenze, allergeni/etichette, richiami e indice dei documenti esterni.</p>
      <p class="notice"><strong>Documenti esterni:</strong> ${esc(ASL_EXTERNAL_DOCS_TEXT)}</p></div>
      <div class="asl-print-actions"><button class="primary big-btn" onclick="printAslFascicolo('completo')">🖨 Stampa fascicolo completo / PDF</button>
      <button onclick="printAslFascicolo('checklist')">Checklist, temperature e pulizie</button>
      <button onclick="printAslFascicolo('tracciabilita')">Tracciabilità e scadenze</button>
      <button onclick="printAslFascicolo('documenti')">Indice documenti</button></div></div>
    ${haccpAslMigrationMissing?'<div class="notice error"><strong>Da attivare su Supabase:</strong> esegui una volta <code>supabase/migrations/20270101_haccp_controllo_asl.sql</code>. Fino ad allora puoi consultare/stampare i dati operativi già presenti, ma non salvare profilo azienda o documenti esterni.</div>':''}
    ${aslLoadError?'<div class="notice error"><strong>Caricamento completo del periodo non riuscito:</strong> '+esc(aslLoadError)+' Il fascicolo mostra i dati già caricati nel gestionale.</div>':''}
    <div class="card asl-filters"><div><h3>Periodo del fascicolo</h3><p class="muted">${aslLoading?'Caricamento completo da Supabase…':esc(data.source||'Dati gestionale')+' · aggiornato '+(data.loadedAt?fmtDate(data.loadedAt)+' '+fmtTime(data.loadedAt):'ora')}</p></div>
      <div class="row"><button onclick="aslSetPeriod(30)">Ultimi 30 giorni</button><button onclick="aslSetPeriod(90)">Ultimi 90 giorni</button><button onclick="aslSetPeriod(365)">Ultimo anno</button>
      <label>Dal<input type="date" value="${aslFrom}" onchange="aslSetDate('from',this.value)"></label>
      <label>Al<input type="date" value="${aslTo}" onchange="aslSetDate('to',this.value)"></label>
      <button class="primary" ${aslLoading?'disabled':''} onclick="aslLoadDataset(true)">${aslLoading?'Caricamento…':'↻ Aggiorna dati'}</button></div></div>
    <div class="grid asl-kpis">
      <div class="card"><span class="muted">Mancanze rilevate</span><div class="kpi">${missing.length}</div><p>${missing.length?'Da controllare prima del controllo':'Nessuna dai dati registrati'}</p></div>
      <div class="card"><span class="muted">Checklist periodo</span><div class="kpi">${summary.total.done}/${summary.total.total}</div><p>${summary.days} giornate · ${summary.total.notDone} non fatti · ${summary.total.open} da compilare</p></div>
      <div class="card"><span class="muted">Lotti basi</span><div class="kpi">${trace.length}</div><p>Periodo + giacenze disponibili</p></div>
      <div class="card"><span class="muted">Documenti esterni</span><div class="kpi">${docs.length}</div><p>${expiredDocs?expiredDocs+' scaduti':'Nessun documento scaduto caricato'}</p></div>
    </div>
    <section class="section card"><div class="section-head"><div><h2>Riepilogo mancanze</h2><p class="muted">Controllo automatico sui dati registrati: non è una certificazione di conformità.</p></div></div>${aslMissingHtml(data)}</section>
    <section class="section card"><div class="section-head"><div><h2>Dati azienda e attività</h2><p class="muted">Da completare con i dati reali della sede e della registrazione sanitaria/SCIA.</p></div><button class="primary" onclick="aslCompanyForm()">Modifica dati azienda</button></div>${aslCompanyHtml(data)}</section>
    <section class="section card"><div class="section-head"><div><h2>Archivio documenti esterni</h2><p class="muted">File privati solo admin. Aprili durante il controllo o stampali separatamente; nel fascicolo completo viene stampato l’indice.</p></div><button class="primary" onclick="aslDocumentForm()">+ Carica documento</button></div>
      ${aslDocumentChecklistHtml(data)}
      <div class="asl-doc-filters"><input type="search" placeholder="Cerca documento, emittente o categoria…" value="${esc(aslDocSearch)}" oninput="aslDocSearch=this.value;render();restoreFocus(this)">
      <select aria-label="Categoria documento ASL" onchange="aslDocCategory=this.value;render()"><option value="tutte" ${aslDocCategory==='tutte'?'selected':''}>Tutte le categorie</option>${ASL_DOCUMENT_CATEGORIES.map(([v,label])=>`<option value="${v}" ${aslDocCategory===v?'selected':''}>${esc(label)}</option>`).join('')}</select></div>
      ${aslDocumentsTable(data,{adminActions:true})}</section>
    <section class="section card"><div class="section-head"><div><h2>Temperature</h2><p class="muted">Valori registrati nelle checklist del periodo e confronto con il limite scritto nel controllo.</p></div><button onclick="printAslFascicolo('checklist')">Stampa checklist</button></div>${aslChecksTable(data,'temperature')}</section>
    <section class="section card"><h2>Pulizie e igiene</h2>${aslChecksTable(data,'pulizie')}</section>
    <section class="section card"><h2>Altri controlli HACCP</h2>${aslChecksTable(data,'altri')}</section>
    <section class="section card"><h2>Non conformità e azioni correttive</h2>${aslNonconformitiesTable(data)}</section>
    <section class="section card"><div class="section-head"><div><h2>Tracciabilità completa</h2><p class="muted">Lotto basi → produzione → lotti materie prime/fornitori → clienti e consegne.</p></div><button onclick="printAslFascicolo('tracciabilita')">Stampa tracciabilità</button></div>${aslTraceTable(data)}</section>
    <section class="section card"><h2>Lotti materie prime e fornitori</h2>${aslIngredientLotsTable(data)}</section>
    <section class="section card"><h2>Scadenze</h2><p class="muted">Giacenze e documenti già scaduti o in scadenza entro 30 giorni.</p>${aslExpiriesTable(data)}</section>
    <section class="section card"><h2>Allergeni ed etichette</h2><p class="muted">Testi salvati per prodotto. Ingredienti, allergeni, peso netto, shelf-life e nutrizione restano da validare con consulente prima della vendita.</p>${aslLabelsTable(data)}</section>
    <section class="section card"><h2>Blocchi, richiami e ritiri</h2>${aslRecallTable(data)}</section>
  </section>`;
}

function viewHaccp(){
  if(!isAdmin()) return '<div class="card">Sezione HACCP riservata all’amministratore.</div>';
  const tabs=`<div class="asl-tabs" role="tablist" aria-label="Sezioni HACCP">
    <button type="button" role="tab" aria-selected="${haccpTab==='checklist'}" class="${haccpTab==='checklist'?'primary':''}" onclick="haccpTab='checklist';render()">Checklist giornaliera</button>
    <button type="button" role="tab" aria-selected="${haccpTab==='asl'}" class="${haccpTab==='asl'?'primary':''}" onclick="haccpTab='asl';render();void aslLoadDataset()">Controllo ASL · fascicolo e stampa</button>
  </div>`;
  if(haccpTab==='asl') return tabs+viewHaccpAsl();
  const day=state.haccp_days.find(d=>d.day===haccpDate);
  const checks=day?state.haccp_checks.filter(c=>c.day_id===day.id):[];
  const done=checks.filter(c=>c.done===true).length;
  const pct=checks.length?Math.round(done/checks.length*100):0;
  return `<div class="card"><div class="row between"><div><h3>Checklist HACCP giornaliera</h3><p class="muted">Attrezzature già inserite: spunti fatto/non fatto e si salva automaticamente.</p></div>
  <div class="row"><input id="haccpDate" type="date" value="${haccpDate}" style="width:auto"><button onclick="haccpEquipmentForm()">+ Attrezzatura</button><button class="primary" onclick="ensureHaccpDay()">Apri giornata</button></div></div>
  <p><strong>${pct}% completato</strong> · ${done}/${checks.length} controlli fatti ${day?.closed?'· giornata chiusa':''}</p>${day?`<div class="row"><button onclick="toggleHaccpClose('${day.id}')">${day.closed?'Riapri giornata':'Chiudi giornata'}</button><button onclick="printHaccpDay()">Stampa scheda</button><button class="primary" onclick="haccpTab='asl';render();void aslLoadDataset()">Controllo ASL</button></div>`:''}</div>
  <section class="section check-list">${checks.length?checks.map(c=>{
    const item=state.haccp_items.find(i=>i.id===c.item_id);
    return `<div class="check ${c.done===true?'done':c.done===false?'notdone':''}"><div><strong>${esc(item?.equipment||'Controllo')}</strong><br><span class="muted">${esc(item?.check_type||'')} · atteso: ${esc(item?.expected_value||'—')}</span>
    <div class="row" style="margin-top:8px"><input data-haccp-value="${c.id}" placeholder="Valore / temperatura" value="${esc(c.value||'')}" style="max-width:190px"><input data-haccp-note="${c.id}" placeholder="Note / azione correttiva" value="${esc(c.notes||c.corrective_action||'')}" style="max-width:320px"></div></div>
    <div class="row"><button class="primary" onclick="setHaccp('${c.id}',true)">✓ Fatto</button><button class="danger" onclick="setHaccp('${c.id}',false)">✕ Non fatto</button></div></div>`;
  }).join(''):'<div class="card empty">Apri la giornata per generare la checklist.</div>'}</section>
  <section class="section"><div class="section-head"><h2>Storico</h2><button onclick="exportHaccp()">Esporta CSV</button></div>
  ${table(['Giorno','Completamento','Chiusa','Azioni'],[...state.haccp_days].sort((a,b)=>b.day.localeCompare(a.day)).map(d=>{
    const cs=state.haccp_checks.filter(c=>c.day_id===d.id);const pc=cs.length?Math.round(cs.filter(c=>c.done).length/cs.length*100):0;
    return `<tr><td>${fmtDate(d.day)}</td><td>${pc}% (${cs.filter(c=>c.done).length}/${cs.length})</td><td>${d.closed?'Sì':'No'}</td><td><button class="small" onclick="haccpDate='${d.day}';render();ensureHaccpDateData('${d.day}')">Apri</button></td></tr>`;}))}${loadMoreButton('haccpDays','Carica giornate precedenti')}</section>`;
}
async function ensureHaccpDay(){
  let day=state.haccp_days.find(d=>d.day===haccpDate);
  if(!day) day=await dbInsert('haccp_days',{day:haccpDate,closed:false});
  const weekday=new Date(haccpDate+'T12:00:00').getDay();
  for(const item of state.haccp_items.filter(i=>i.active!==false&&(i.frequency==='giornaliera'||(i.frequency==='settimanale'&&weekday===1)))){
    if(!state.haccp_checks.some(c=>c.day_id===day.id&&c.item_id===item.id))
      await dbInsert('haccp_checks',{day_id:day.id,item_id:item.id,done:null});
  }
  toast('Checklist pronta.'); render();
}
async function setHaccp(id,done){ const check=state.haccp_checks.find(c=>c.id===id); const day=state.haccp_days.find(d=>d.id===check?.day_id); if(day?.closed) return toast('Giornata HACCP chiusa: riaprila per modificare.');
  const value=document.querySelector(`[data-haccp-value="${id}"]`)?.value||'';
  const notes=document.querySelector(`[data-haccp-note="${id}"]`)?.value||'';
  await dbUpdate('haccp_checks',id,{done,value,notes,corrective_action:done?'':notes,checked_at:new Date().toISOString()});
  toast('Salvato automaticamente.'); render();
}
function bindHaccp(){ if(haccpTab==='asl'){ void aslLoadDataset(); return; } const d=$('#haccpDate'); if(d)d.onchange=()=>{haccpDate=d.value;render();void ensureHaccpDateData(haccpDate);}; void ensureHaccpDateData(haccpDate); }
function exportHaccp(){
  const rows=[['giorno','attrezzatura','controllo','fatto','valore','limite_atteso','note','azione_correttiva','registrato_il']];
  for(const d of state.haccp_days) for(const c of state.haccp_checks.filter(x=>x.day_id===d.id)){
    const i=state.haccp_items.find(x=>x.id===c.item_id);
    rows.push([d.day,i?.equipment||'',i?.check_type||'',c.done===true?'fatto':c.done===false?'non fatto':'',c.value||'',i?.expected_value||'',c.notes||'',c.corrective_action||'',c.checked_at||'']);
  }
  download('haccp-menja-i-mut.csv',rows.map(r=>r.map(csvCell).join(';')).join('\n'),'text/csv');
}
function csvCell(v){ let t=String(v??''); if(/^\s*[=+\-@]/.test(t)||/^[\t\r]/.test(t)) t="'"+t; return '"'+t.replaceAll('"','""')+'"'; }
function download(name,content,type='application/json'){
  const a=document.createElement('a');a.href=URL.createObjectURL(new Blob([content],{type}));a.download=name;a.click();URL.revokeObjectURL(a.href);
}

/* ---------- Chat ---------- */
function openChat(customerId){ selectedCustomerChat=customerId; section='chat'; render(); void ensureChatConversation(customerId); }
function viewChat(){
  const customers=isAdmin()?[...state.customers].sort((a,b)=>(unreadChat(b.id)-unreadChat(a.id))||String(a.name).localeCompare(String(b.name),'it')):[myCustomer()].filter(Boolean);
  if(!selectedCustomerChat||!customers.some(c=>c.id===selectedCustomerChat)) selectedCustomerChat=customers[0]?.id||null;
  const messages=state.chat_messages.filter(m=>m.customer_id===selectedCustomerChat).sort((a,b)=>new Date(a.created_at)-new Date(b.created_at));
  return `<div class="chat-layout">
    <aside class="conversations" id="conversations">${isAdmin()?`<div class="chat-search"><input aria-label="Cerca conversazioni" placeholder="Cerca cliente…" value="${esc(filters.chat)}" oninput="filters.chat=this.value;render();restoreFocus(this)"></div>`:''}${customers.filter(c=>!filters.chat||c.name.toLowerCase().includes(filters.chat.toLowerCase())).map(c=>{
      const summary=chatSummaries[c.id];
      const last=summary?{body:summary.last_body}:[...state.chat_messages].filter(m=>m.customer_id===c.id).sort((a,b)=>new Date(b.created_at)-new Date(a.created_at))[0];
      return `<button class="conv ${c.id===selectedCustomerChat?'active':''}" onclick="openChat('${c.id}')"><strong><span>${esc(c.name)}</span>${unreadChat(c.id)?`<span class="badge">${unreadChat(c.id)}</span>`:''}</strong><span>${esc(last?.body||'Nessun messaggio')}</span></button>`;
    }).join('')||'<div class="empty">Nessun cliente.</div>'}</aside>
    <section class="chat-pane">
      <div class="chat-head">${isAdmin()?`<details class="chat-customer-picker" onkeydown="if(event.key==='Escape'){this.removeAttribute('open');this.querySelector('summary')?.focus()}"><summary aria-label="Scegli cliente: ${esc(customerName(selectedCustomerChat))}"><span class="chat-picker-current"><small>Cliente</small><strong>${esc(customerName(selectedCustomerChat))}</strong></span><span class="chat-picker-chevron" aria-hidden="true">⌄</span></summary><div class="chat-picker-list" role="group" aria-label="Clienti">${customers.map(c=>`<button type="button" class="chat-picker-option ${c.id===selectedCustomerChat?'active':''}" ${c.id===selectedCustomerChat?'aria-current="true"':''} onclick="openChat('${c.id}')"><span class="chat-picker-name">${esc(c.name)}</span>${unreadChat(c.id)?`<span class="badge">${unreadChat(c.id)}</span>`:''}${c.id===selectedCustomerChat?'<span class="chat-picker-check" aria-hidden="true">✓</span>':''}</button>`).join('')||'<div class="empty">Nessun cliente.</div>'}</div></details>`:`<strong class="chat-head-name">${esc(customerName(selectedCustomerChat))}</strong><span class="muted">chat diretta</span>`}</div>
      <div class="messages" id="messages">${pagination.chat[selectedCustomerChat]?.hasMore?`<div class="load-more-row"><button type="button" class="glass-btn" ${pagination.chat[selectedCustomerChat].loading?'disabled':''} onclick="loadOlderChat()">${pagination.chat[selectedCustomerChat].loading?'Caricamento…':'Carica messaggi precedenti'}</button></div>`:''}${messages.map(m=>{
        const mine=isAdmin()?m.sender_role==='admin':m.sender_role==='cliente';
        return `<div class="bubble ${mine?'me':'other'}">${esc(m.body)}<time>${fmtDate(m.created_at)} ${fmtTime(m.created_at)} ${mine?(m.read_at?'✓✓':'✓'):''}</time></div>`;
      }).join('')||'<div class="empty">Scrivi il primo messaggio.</div>'}</div>
      ${isAdmin()?`<div class="row" style="padding:8px 12px;background:#202c33"><button class="small" onclick="quickChat('Il tuo ordine è pronto.')">Ordine pronto</button><button class="small" onclick="quickChat('La consegna è in arrivo.')">Consegna in arrivo</button><button class="small" onclick="quickChat('Ti ricordo gentilmente il pagamento in scadenza. Grazie!')">Promemoria pagamento</button>${missingCustomerDataLabels(linkedProfileForCustomer(selectedCustomerChat),state.customers.find(c=>c.id===selectedCustomerChat)).length?`<button class="small" onclick="solicitMissingData('${selectedCustomerChat}')">Sollecita dati mancanti</button>`:''}</div>`:''}
      <form class="composer" id="chatForm"><textarea id="chatBody" placeholder="Scrivi un messaggio" maxlength="2000" required></textarea><button aria-label="Invia">➤</button></form>
    </section></div>`;
}
async function bindChat(){
  if(selectedCustomerChat) void ensureChatConversation(selectedCustomerChat);
  const box=$('#messages'); if(box&&!pagination.chat[selectedCustomerChat]?.loading) box.scrollTop=box.scrollHeight;
  const form=$('#chatForm'); if(!form) return;
  form.onsubmit=async e=>{e.preventDefault();const btn=form.querySelector('button');if(btn?.disabled)return;if(btn)btn.disabled=true;try{await sendChat($('#chatBody').value);}finally{if(btn)btn.disabled=false;}};
  $('#chatBody').onkeydown=e=>{if(e.key==='Enter'&&!e.shiftKey){e.preventDefault();form.requestSubmit();}};
  const unread=state.chat_messages.filter(m=>m.customer_id===selectedCustomerChat&&!m.read_at&&(isAdmin()?m.sender_role==='cliente':m.sender_role==='admin'));
  for(const m of unread) await dbUpdate('chat_messages',m.id,{read_at:new Date().toISOString()});
  if(unread.length){
    if(chatSummaries[selectedCustomerChat]) chatSummaries[selectedCustomerChat].unread_count=Math.max(0,Number(chatSummaries[selectedCustomerChat].unread_count||0)-unread.length);
    if(dashboardAggregates) dashboardAggregates.unread_chat=Math.max(0,Number(dashboardAggregates.unread_chat||0)-unread.length);
    setTimeout(render,50);
  }
}
async function sendChat(body){
  body=String(body||'').trim(); if(!body||!selectedCustomerChat) return;
  try{
    const message=await dbInsert('chat_messages',{customer_id:selectedCustomerChat,sender_profile_id:profile.id,sender_role:isAdmin()?'admin':'cliente',body});
    // Migrazione audit attiva: trigger atomico. Prima della migrazione: fallback senza duplicati.
    const notification=isAdmin()
      ?{recipient_role:'cliente',recipient_customer_id:selectedCustomerChat,title:'Nuovo messaggio',body,link_section:'chat'}
      :{recipient_role:'admin',recipient_customer_id:selectedCustomerChat,title:'Nuovo messaggio cliente',body,link_section:'chat'};
    if(!HAS_SUPABASE) await dbInsert('notifications',notification);
    else {
      try{ await dbInsert('notifications',{...notification,source_message_id:message.id}); }
      catch(notificationError){
        if(/source_message_id|column/i.test(notificationError.message||'')) await dbInsert('notifications',notification);
        else if(!/duplicate|unique/i.test(notificationError.message||'')) console.warn('Notifica chat',notificationError.message);
      }
    }
    if(HAS_SUPABASE) await loadData();
    render();
  }catch(e){toast(e.message);}
}
function quickChat(text){ sendChat(text); }

/* ---------- Fidelity: esclusivamente clienti privati ---------- */
function fidelityCustomerStats(customerId){
  const account=fidelityAccount(customerId);
  const p=fidelityProgress(customerId);
  const txs=fidelityTransactions(customerId);
  const used=txs.filter(t=>['redeem','manual_subtract'].includes(t.type)).reduce((a,t)=>a+Math.abs(Number(t.points||0)),0);
  const expired=txs.filter(t=>t.type==='expire').reduce((a,t)=>a+Math.abs(Number(t.points||0)),0);
  const lots=[...(state.fidelity_point_lots||[])].filter(l=>l.customer_id===customerId&&Number(l.points_remaining)>0);
  const soonLimit=Date.now()+30*864e5;
  const expiringSoon=lots.filter(l=>l.expires_at&&new Date(l.expires_at).getTime()<=soonLimit)
    .reduce((a,l)=>a+Number(l.points_remaining||0),0);
  const nextExpiry=fidelityNextExpiry(customerId);
  const freeBases=Math.floor(p.balance/p.threshold);
  const clubVouchersAvailable=menjaClubVouchers(customerId).filter(v=>menjaClubVoucherStatus(v)==='available').length;
  return {account,p,txs,used,expired,expiringSoon,nextExpiry,freeBases,clubVouchersAvailable,
    earned:Number(account.lifetime_earned||0),redeemed:Number(account.lifetime_redeemed||0)};
}
function customerFidelitySection(customer){
  if(customer.type!=='privato'){
    return `<section class="section customer-fidelity is-business" aria-label="Fidelity non applicabile">
      <div class="customer-fidelity-head"><div><span class="eyebrow">Fidelity e Menja Club</span><h2>Non applicabile alle aziende</h2>
      <p class="muted">Punti, premi e Menja Club sono riservati esclusivamente ai clienti privati: questa azienda non accumula punti.</p></div>
      <span class="pill red">Solo privati</span></div></section>`;
  }
  const st=fidelityCustomerStats(customer.id);
  const club=menjaClubCurrent(customer.id);
  const clubStatus=menjaClubEffectiveStatus(club);
  const recent=st.txs.slice(0,8);
  return `<section class="section customer-fidelity" aria-label="Punti Fidelity di ${esc(customer.name)}">
    ${fidelityMigrationMissing?fidelityMigrationNotice():''}
    <div class="customer-fidelity-head">
      <div><span class="eyebrow">Fidelity privati${clubStatus==='active'?' · Menja Club attivo':''}</span>
      <h2>Punti totalizzati: ${st.p.balance}</h2>
      <p class="muted">${st.freeBases?`<strong>${st.freeBases} ${st.freeBases===1?'base gratuita disponibile':'basi gratuite disponibili'}</strong> con i punti`:`Mancano ${st.p.missing} punti per ${esc(st.p.settings.reward_description)}`}${st.clubVouchersAvailable?` · ${st.clubVouchersAvailable} ${st.clubVouchersAvailable===1?'buono Menja Club disponibile':'buoni Menja Club disponibili'}`:''}. Puoi aggiornarli da qui anche se il cliente non ha l’app con sé.</p></div>
      <div class="points-orb customer-points-orb" role="img" aria-label="${st.p.balance} punti Fidelity"><strong>${st.p.balance}</strong><span>punti</span></div>
    </div>
    <div class="customer-fidelity-stats">
      <div><span>Saldo attuale</span><strong>${st.p.balance} punti</strong><small>premio ogni ${st.p.threshold} punti</small></div>
      <div><span>Punti maturati</span><strong>${st.earned}</strong><small>totale storico</small></div>
      <div><span>Punti usati</span><strong>${st.used}</strong><small>${st.redeemed} per premi riscattati</small></div>
      <div><span>In scadenza</span><strong>${st.expiringSoon} punti</strong><small>${st.nextExpiry?`primi ${st.nextExpiry.points_remaining} il ${fmtDate(st.nextExpiry.expires_at)}`:'nessuna scadenza registrata'}</small></div>
      <div><span>Basi gratuite</span><strong>${st.freeBases}</strong><small>da punti${st.clubVouchersAvailable?` + ${st.clubVouchersAvailable} buoni Club`:''}</small></div>
      <div><span>Menja Club</span><strong>${esc(menjaClubStatusLabel(clubStatus))}</strong><small>${clubStatus==='active'?(menjaClubDoubleActive(club)?'punti doppi fino al '+fmtDate(club.double_points_until):'scadenza '+fmtDate(club.expires_at)):clubStatus==='requested'?'in attesa di attivazione':'non attivo'}</small></div>
    </div>
    <div class="progress customer-fidelity-progress" aria-hidden="true"><span style="width:${st.p.pct}%"></span></div>
    <div class="row customer-fidelity-actions">
      <button type="button" class="primary" onclick="fidelityAdjustForm('${customer.id}')">Aggiorna punti</button>
      <button type="button" ${st.freeBases?'':'disabled'} onclick="fidelityRedeemForm('${customer.id}')">Riscatta premio${st.freeBases?' ('+st.freeBases+' disponibili)':''}</button>
      ${clubStatus==='requested'&&club?`<button type="button" class="primary" onclick="activateMenjaClubForm('${club.id}')">Attiva Menja Club</button>`:''}
    </div>
    ${clubStatus==='active'||menjaClubVouchers(customer.id).length?`<div class="customer-fidelity-vouchers"><h3>Buoni Menja Club</h3>${menjaClubVoucherCards(customer.id,true)}</div>`:''}
    <div class="customer-fidelity-history"><h3>Storico movimenti punti</h3>
    ${recent.length?fidelityHistoryTable(customer.id,false):emptyState('Nessun movimento punti','Accrediti, aggiornamenti manuali e riscatti appariranno qui.','','')}
    ${st.txs.length>recent.length?`<p class="muted">Ultimi ${recent.length} di ${st.txs.length} movimenti. Storico completo in Fidelity privati.</p>`:''}
    </div>
  </section>`;
}
function fidelityTypeLabel(type){
  return {earn:'Punti ordine',manual_add:'Aggiunta manuale',manual_subtract:'Sottrazione manuale',redeem:'Premio riscattato',expire:'Punti scaduti'}[type]||type;
}
function fidelityProgress(customerId){
  const settings=fidelitySettings();
  const balance=Number(fidelityAccount(customerId).points_balance||0);
  const threshold=Math.max(1,Number(settings.reward_threshold||20));
  const inCycle=balance%threshold;
  const missing=balance>=threshold?0:threshold-inCycle;
  const pct=balance>=threshold?100:Math.round(inCycle/threshold*100);
  return {settings,balance,threshold,missing,pct,rewardAvailable:balance>=threshold};
}
function fidelityHistoryTable(customerId=null,showCustomer=false){
  const rows=fidelityTransactions(customerId);
  const headers=showCustomer?['Data','Cliente','Movimento','Punti','Saldo','Ordine','Motivo']:['Data','Movimento','Punti','Saldo','Ordine','Motivo'];
  return table(headers,rows.map(t=>{
    const order=state.orders.find(o=>o.id===t.order_id);
    const orderLabel=order?`${fmtDate(order.requested_date||order.created_at)} · ${euro(order.total)}`:'—';
    const cells=[`<td>${fmtDate(t.created_at)} ${fmtTime(t.created_at)}</td>`];
    if(showCustomer) cells.push(`<td>${esc(customerName(t.customer_id))}</td>`);
    cells.push(`<td>${esc(fidelityTypeLabel(t.type))}${t.reward_description?`<br><span class="muted">${esc(t.reward_description)}</span>`:''}</td>`);
    cells.push(`<td><strong>${Number(t.points)>0?'+':''}${t.points}</strong></td>`);
    cells.push(`<td>${t.balance_after}</td><td>${esc(orderLabel)}</td><td>${esc(t.reason||'—')}${t.expires_at?`<br><span class="muted">scadenza punti ${fmtDate(t.expires_at)}</span>`:''}</td>`);
    return `<tr>${cells.join('')}</tr>`;
  }));+loadMoreButton('fidelity','Carica altri movimenti')
}
function fidelityMigrationNotice(){
  return fidelityMigrationMissing?`<div class="notice error" style="margin-bottom:14px"><strong>Fidelity da attivare su Supabase:</strong> esegui la migrazione <code>supabase/migrations/20261227_fidelity_privati.sql</code>. Fino ad allora vedi l’area e le regole predefinite, ma punti e movimenti reali non sono ancora salvati nel database.</div>`:'';
}

function menjaClubMigrationNotice(){
  return menjaClubMigrationMissing?`<div class="notice error" style="margin-bottom:14px"><strong>Menja Club da attivare su Supabase:</strong> esegui la migrazione <code>supabase/migrations/20261227_menja_club.sql</code>. Fino ad allora richieste, buoni e punti doppi reali non possono essere salvati.</div>`:'';
}
function menjaClubBenefitsHtml(price,doubleDays,multiplier){
  const pointsText=Number(multiplier)===2?'punti doppi':`punti x${String(multiplier).replace('.',',')}`;
  return `<h3 class="club-rules-title">Regole e vantaggi Menja Club</h3><ul class="club-benefits">
    <li><strong>1 base gratis subito</strong><span>buono benvenuto appena attivo</span></li>
    <li><strong>${pointsText} per ${doubleDays} giorni</strong><span>accredito automatico a ogni ritiro</span></li>
    <li><strong>1 base gratis al compleanno</strong><span>buono dedicato nel tuo profilo</span></li>
    <li><strong>Diritto al menu di ispirazione ai condimenti</strong><span>incluso con Menja Club attivo: ricette da ispirarsi o copiare a casa, non acquistabili né ordinabili</span></li>
    <li><strong>Offerte in anteprima</strong><span>novità riservate ai soci privati</span></li>
  </ul><p class="notice club-rules-note"><strong>Regola del menu:</strong> è un menu di ispirazione incluso per i soli clienti privati con Menja Club attivo. I condimenti non sono acquistabili né ordinabili, non hanno prezzo e non si aggiungono a carrello/ordine: servono solo a ispirarsi o copiare le ricette a casa. Non è compreso nella Fidelity gratuita e non è accessibile con richiesta in attesa, iscrizione scaduta o account azienda.</p><p class="club-price"><strong>${euro(price)}</strong><span>una tantum · paghi al ritiro</span></p>`;
}
function menjaClubVoucherCards(customerId,admin=false){
  const vouchers=menjaClubVouchers(customerId);
  if(!vouchers.length) return emptyState('Nessun buono Menja Club','I buoni benvenuto e compleanno appariranno qui dopo l’attivazione.','','');
  return `<div class="club-vouchers">${vouchers.map(v=>{
    const status=menjaClubVoucherStatus(v);
    return `<article class="club-voucher ${status}">
      ${menjaClubLogo('club-logo club-logo-voucher','')}<div class="club-voucher-main"><span class="eyebrow">${esc(menjaClubVoucherLabel(v))}</span>
      <h3>${esc(v.title||'1 base gratis')}</h3>
      <p>Codice <strong>${esc(v.code)}</strong></p>
      <p class="muted">${status==='scheduled'?'Valido dal '+fmtDate(v.valid_from)+' al '+fmtDate(v.expires_at):status==='used'?'Usato il '+fmtDate(v.used_at)+' '+fmtTime(v.used_at):status==='expired'?'Scaduto il '+fmtDate(v.expires_at):'Usabile entro il '+fmtDate(v.expires_at)}</p></div>
      <div class="club-voucher-side"><span class="pill ${status==='available'?'green':status==='expired'||status==='cancelled'?'red':''}">${esc(menjaClubVoucherStatusLabel(status))}</span>
      ${admin&&status==='available'?`<button class="primary" onclick="useMenjaClubVoucherForm('${v.id}')">Usa buono</button>`:''}</div>
    </article>`;
  }).join('')}</div>`;
}
function menjaClubCustomerSection(customerId){
  const customer=state.customers.find(c=>c.id===customerId);
  if(customer?.type!=='privato') return '';
  const settings=menjaClubSettings();
  const membership=menjaClubCurrent(customerId);
  const status=menjaClubEffectiveStatus(membership);
  const keepSnapshot=['active','requested'].includes(status);
  const price=Number(keepSnapshot?(membership?.price_snapshot??settings.price):settings.price);
  const doubleDays=Number(keepSnapshot?(membership?.double_points_days_snapshot||settings.doubleDays):settings.doubleDays);
  const multiplier=Number(keepSnapshot?(membership?.points_multiplier_snapshot||settings.multiplier):settings.multiplier);
  let action='';
  let intro='';
  if(menjaClubMigrationMissing){
    intro='<p>Il Menja Club è quasi pronto: l’amministratore deve completare l’attivazione tecnica.</p>';
    action='<button class="primary big-btn" disabled>Attivazione in corso</button>';
  } else if(status==='active'){
    intro=`<p><strong>Sei socio Menja Club.</strong> ${menjaClubDoubleActive(membership)?`Punti doppi attivi fino al <strong>${fmtDate(membership.double_points_until)}</strong>.`:'Il periodo punti doppi è terminato, ma restano buoni e anteprime.'} Finché l’iscrizione è attiva hai diritto anche al <strong>menu di ispirazione ai condimenti riservato</strong>: ricette da copiare a casa, non acquistabili né ordinabili.</p>
      <div class="club-status-grid">
        <span><small>Stato</small><strong>Attivo</strong></span>
        <span><small>Scadenza Club</small><strong>${fmtDate(membership.expires_at)}</strong></span>
        <span><small>Punti doppi</small><strong>${menjaClubDoubleActive(membership)?'Fino al '+fmtDate(membership.double_points_until):'Terminati'}</strong></span>
        <span><small>Anteprime</small><strong>${membership.preview_access?'Attive':'Non attive'}</strong></span>
      </div>`;
    action=customer.birth_date?'':'<button class="primary big-btn" onclick="menjaClubBirthDateForm()">Aggiungi data di nascita</button>';
  } else if(status==='requested'){
    intro=`<p><strong>Richiesta inviata.</strong> Pagherai ${euro(price)} al ritiro: appena Massimo conferma il pagamento e attiva il Club, avrai base gratis, punti doppi e <strong>diritto al menu di ispirazione ai condimenti riservato</strong> (ricette da copiare a casa, non acquistabili né ordinabili). Fino all’attivazione il menu resta bloccato.</p>`;
    action=`<div class="row"><button class="primary big-btn" onclick="go('chat')">Scrivi in chat</button>${customer.birth_date?'':'<button class="glass-btn big-btn" onclick="menjaClubBirthDateForm()">Aggiungi compleanno</button>'}<button class="glass-btn big-btn" onclick="cancelMenjaClubRequest('${membership.id}')">Annulla richiesta</button></div>`;
  } else if(!settings.enabled){
    intro='<p>Il Menja Club è temporaneamente sospeso. La tua Fidelity gratuita resta attiva.</p>';
    action='<button class="primary big-btn" disabled>Menja Club sospeso</button>';
  } else {
    intro=status==='expired'?`<p><strong>Menja Club scaduto.</strong> Rinnovando l’iscrizione tornerai ad avere anche il <strong>diritto al menu di ispirazione ai condimenti riservato</strong> (ricette da copiare a casa, non acquistabili né ordinabili), oltre agli altri vantaggi. La Fidelity gratuita resta attiva, ma da sola non include il menu.</p>`:`<p>La Fidelity resta <strong>gratis per tutti i privati</strong>, ma non include il menu di ispirazione ai condimenti. Aderendo al <strong>Menja Club</strong>, con iscrizione attiva, hai diritto anche al nostro <strong>menu di ispirazione ai condimenti riservato</strong> — ricette da copiare a casa, non acquistabili né ordinabili — oltre agli altri vantaggi. Solo per privati, mai per aziende.</p>`;
    action=`<button class="primary big-btn" onclick="requestMenjaClubForm()">Voglio il Menja Club</button>`;
  }
  const birthdayNote=status==='active'&&!customer.birth_date
    ? '<div class="notice club-birthday-note"><strong>Compleanno da inserire:</strong> aggiungi la data di nascita per ricevere il buono compleanno. L’attivazione resta valida anche senza.</div>'
    : status==='active'&&customer.birth_date&&!menjaClubVouchers(customerId).some(v=>v.type==='birthday')
      ? '<div class="notice club-birthday-note"><strong>Buono compleanno:</strong> verrà preparato in base alla tua data di nascita.</div>' : '';
  return `<section class="section menja-club-card" id="menja-club-home-target">
    <div class="club-head"><div><span class="eyebrow">Menja Club · solo privati</span><h2>${status==='active'?'Il tuo Menja Club':status==='requested'?'Menja Club richiesto':'Vuoi vantaggi in più?'}</h2>${intro}</div>
    ${menjaClubLogo('club-logo club-logo-hero')}</div>
    ${menjaClubBenefitsHtml(price,doubleDays,multiplier)}
    ${birthdayNote}
    <div class="club-actions">${action}</div>
    ${['active','expired'].includes(status)||menjaClubVouchers(customerId).length?`<div class="club-voucher-section"><h3>I tuoi buoni</h3>${menjaClubVoucherCards(customerId,false)}</div>`:''}
  </section>`;
}
function menjaClubAdminSection(){
  const settings=menjaClubSettings();
  const memberships=menjaClubMemberships().filter(m=>state.customers.find(c=>c.id===m.customer_id)?.type==='privato');
  const requests=memberships.filter(m=>m.status==='requested');
  const active=memberships.filter(m=>menjaClubEffectiveStatus(m)==='active');
  const availableVouchers=menjaClubVouchers().filter(v=>menjaClubVoucherStatus(v)==='available'&&state.customers.find(c=>c.id===v.customer_id)?.type==='privato');
  const revenue=memberships.reduce((a,m)=>a+Number(m.price_paid||0),0);
  return `<section class="section menja-club-admin">
    <div class="section-head club-admin-head"><div class="club-admin-title">${menjaClubLogo('club-logo club-logo-admin')}<div><span class="eyebrow">Solo clienti privati · mai aziende</span><h2>Menja Club</h2></div></div>
    <button class="primary" onclick="fidelitySettingsForm()">Impostazioni Club</button></div>
    <div class="grid club-kpis">
      <div class="card"><h3>Richieste da attivare</h3><div class="kpi">${requests.length}</div></div>
      <div class="card"><h3>Soci attivi</h3><div class="kpi">${active.length}</div></div>
      <div class="card"><h3>Buoni disponibili</h3><div class="kpi">${availableVouchers.length}</div></div>
      <div class="card"><h3>Incassi Club</h3><div class="kpi">${euro(revenue)}</div><p class="muted">${euro(settings.price)} · punti x${String(settings.multiplier).replace('.',',')} per ${settings.doubleDays} giorni</p></div>
    </div>
    ${clubToppingsAdminSection()}
    <h3 class="club-subtitle">Richieste Menja Club</h3>
    ${requests.length?`<div class="club-requests">${requests.map(m=>{
      const c=state.customers.find(x=>x.id===m.customer_id);
      return `<article class="club-request-card"><div><strong>${esc(c?.name||'Cliente privato')}</strong>
        <p class="muted">${esc(c?.email||c?.phone||'')} · richiesto il ${fmtDate(m.requested_at)} ${fmtTime(m.requested_at)}</p>
        <p>${euro(m.price_snapshot)} da incassare al ritiro · compleanno ${c?.birth_date?fmtDate(c.birth_date):'non inserito'}${m.request_note?' · '+esc(m.request_note):''}</p></div>
        <div class="row club-request-actions"><button class="primary" onclick="activateMenjaClubForm('${m.id}')">Attiva dopo pagamento</button>
        <button onclick="openChat('${m.customer_id}')">Chat</button>
        <button class="danger" onclick="rejectMenjaClubForm('${m.id}')">Rifiuta</button></div></article>`;
    }).join('')}</div>`:emptyState('Nessuna richiesta Menja Club','Quando un cliente privato preme “Voglio il Menja Club”, la richiesta apparirà qui.','','')}
    <h3 class="club-subtitle">Soci attivi e buoni</h3>
    ${active.length?`<div class="club-members">${active.map(m=>{
      const c=state.customers.find(x=>x.id===m.customer_id);
      return `<article class="club-member-card"><div class="club-member-head"><div><strong>${esc(c?.name||'Cliente privato')}</strong>
        <p class="muted">Attivo dal ${fmtDate(m.activated_at)} · scadenza ${fmtDate(m.expires_at)} · pagato ${euro(m.price_paid||0)}</p>
        <p>${menjaClubDoubleActive(m)?'<span class="pill green">Punti doppi fino al '+fmtDate(m.double_points_until)+'</span>':'<span class="pill">Punti doppi terminati</span>'} <span class="pill">${m.preview_access?'Anteprime attive':'Anteprime non attive'}</span></p>
        ${c?.birth_date?`<p class="muted">Compleanno: ${fmtDate(c.birth_date)}</p>`:`<p class="muted">Compleanno non inserito.</p>`}</div>
        <div class="row"><button onclick="menjaClubBirthDateForm('${m.customer_id}')">${c?.birth_date?'Modifica compleanno':'Aggiungi compleanno'}</button><button onclick="openChat('${m.customer_id}')">Chat</button></div></div>
        ${menjaClubVoucherCards(m.customer_id,true)}</article>`;
    }).join('')}</div>`:emptyState('Nessun socio Menja Club attivo','Attiva una richiesta dopo aver incassato il pagamento al ritiro.','','')}
  </section>`;
}

function viewFidelity(){
  if(isAdmin()) return viewFidelityAdmin();
  if(!isPrivateCustomer()) return '<div class="card"><h3>Fidelity non disponibile</h3><p class="muted">La Fidelity Menja i Mut è riservata esclusivamente ai clienti privati.</p></div>';
  const customerId=profile.customer_id;
  const account=fidelityAccount(customerId);
  const p=fidelityProgress(customerId);
  const nextExpiry=fidelityNextExpiry(customerId);
  const earnOrders=fidelityTransactions(customerId).filter(t=>t.type==='earn'&&t.order_id);
  const history=fidelityTransactions(customerId);
  return `${fidelityMigrationNotice()}${menjaClubMigrationNotice()}
  <section class="fidelity-premium">
    <div class="fidelity-copy"><span class="eyebrow">Fidelity · solo privati</span><h2>Ogni base ti avvicina al premio.</h2>
    <p>${p.rewardAvailable?'Hai raggiunto la soglia: il tuo premio è disponibile.':`Ti mancano <strong>${p.missing} punti</strong> per ${esc(p.settings.reward_description)}.`}</p>
    <div class="fidelity-reward"><span>Premio a ${p.threshold} punti</span><strong>${esc(p.settings.reward_description)}</strong></div>
    <div class="row"><button class="primary big-btn" onclick="go('new-order')">Ordina e accumula</button><button class="glass-btn big-btn" onclick="go('chat')">Chiedi in chat</button></div></div>
    <div class="points-ring" style="--pct:${p.pct}" role="img" aria-label="${p.balance} punti, ${p.pct}% verso il premio"><div><strong>${p.balance}</strong><span>punti</span><small>${p.pct}% del premio</small></div></div>
  </section>
  <div class="grid fidelity-grid">
    <div class="card feature-card"><span class="eyebrow">Come funziona</span><h3>${esc(p.settings.points_per_base)} punto per base ritirata</h3><p class="muted"><strong>Regola:</strong> la Fidelity gratuita accumula punti, ma il menu di ispirazione ai condimenti è un diritto riservato ai privati con Menja Club attivo: contiene ricette da copiare a casa e i condimenti non sono acquistabili né ordinabili. Accredito automatico, una sola volta per ordine, quando risulta ritirato.${menjaClubDoubleActive(menjaClubCurrent(customerId))?' Con Menja Club ora i punti sono doppi fino al '+fmtDate(menjaClubCurrent(customerId).double_points_until)+'.':''}${Number(p.settings.points_per_euro)>0?` In più: ${esc(p.settings.points_per_euro)} punti per euro speso.`:''}</p></div>
    <div class="card feature-card"><span class="eyebrow">Il tuo percorso</span><h3>${account.lifetime_earned||0} punti guadagnati</h3><p class="muted">${account.lifetime_redeemed||0} punti riscattati · programma ${p.settings.enabled?'attivo':'temporaneamente sospeso'}</p></div>
    <div class="card feature-card"><span class="eyebrow">Scadenza</span><h3>${nextExpiry?fmtDate(nextExpiry.expires_at):'Nessuna imminente'}</h3><p class="muted">${nextExpiry?`${nextExpiry.points_remaining} punti scadono per primi`:(p.settings.points_expiry_days?`Validità ${p.settings.points_expiry_days} giorni dall’accredito`:'Nessuna scadenza impostata')}</p></div>
  </div>
  ${menjaClubCustomerSection(customerId)}
  ${clubToppingsCustomerSection(customerId)}
  <section class="section"><div class="section-head"><div><span class="eyebrow">I tuoi progressi</span><h2>Ordini che hanno generato punti</h2></div><button class="primary" onclick="go('new-order')">Nuovo ordine</button></div>
    ${earnOrders.length?`<div class="info-cards">${earnOrders.map(t=>{const order=state.orders.find(o=>o.id===t.order_id);const bases=state.order_items.filter(i=>i.order_id===t.order_id).reduce((a,i)=>a+Number(i.quantity||0),0);return `<article class="info-card compact"><div class="info-icon">${navIcon('fidelity')}</div><div><span class="eyebrow">${fmtDate(order?.requested_date||t.created_at)}</span><h3>${bases||'—'} basi · ${euro(order?.total||0)}</h3><p>Saldo dopo l’ordine: ${t.balance_after} punti</p></div><div class="points-plus">+${t.points}</div></article>`;}).join('')}</div>`:emptyState('I tuoi punti partiranno dal primo ritiro','Ordina le basi, ritirale e vedrai qui i punti accreditati automaticamente.','Fai un ordine','new-order')}
  </section>
  <section class="section"><h2>Storico movimenti</h2>${history.length?fidelityHistoryTable(customerId,false):emptyState('Nessun movimento Fidelity','Accrediti, riscatti e rettifiche appariranno qui.','','')}</section>`;
}
function viewFidelityAdmin(){
  const settings=fidelitySettings();
  const privates=state.customers.filter(c=>c.type==='privato'&&c.active!==false);
  const q=filters.fidelity.toLowerCase();
  const rows=privates.filter(c=>!q||(c.name+' '+(c.email||'')+' '+(c.phone||'')).toLowerCase().includes(q));
  const totalPoints=privates.reduce((a,c)=>a+Number(fidelityAccount(c.id).points_balance||0),0);
  const rewardsReady=privates.filter(c=>Number(fidelityAccount(c.id).points_balance||0)>=Number(settings.reward_threshold||20)).length;
  return `${fidelityMigrationNotice()}${menjaClubMigrationNotice()}
  <div class="notice" style="margin-bottom:14px"><strong>Fidelity e Menja Club solo privati:</strong> le aziende non vedono questa sezione, non hanno account punti, non accumulano punti e non possono entrare nel Menja Club. Accredito automatico al ritiro completato, una sola volta per ordine.</div>
  <div class="grid">
    <div class="card"><h3>Clienti privati</h3><div class="kpi">${privates.length}</div></div>
    <div class="card"><h3>Punti in circolazione</h3><div class="kpi">${totalPoints}</div></div>
    <div class="card"><h3>Premi disponibili</h3><div class="kpi">${rewardsReady}</div><p class="muted">${esc(settings.reward_description)}</p></div>
    <div class="card"><h3>Regola attuale</h3><p><strong>${settings.enabled?'Attiva':'Sospesa'}</strong><br>${esc(settings.points_per_base)} punti/base${Number(settings.points_per_euro)>0?` + ${esc(settings.points_per_euro)} punti/€`:''}<br>Premio a ${esc(settings.reward_threshold)} punti<br>Scadenza: ${settings.points_expiry_days?esc(settings.points_expiry_days)+' giorni':'nessuna'}<br><strong>Menja Club:</strong> ${settings.menja_club_enabled!==false?'attivo':'sospeso'} · ${euro(settings.menja_club_price)} · punti x${String(settings.menja_club_points_multiplier).replace('.',',')} per ${esc(settings.menja_club_double_points_days)} giorni</p>
      <div class="row"><button class="primary" onclick="fidelitySettingsForm()">Modifica regole</button><button onclick="expireFidelityNow()">Controlla scadenze</button><button onclick="exportCsv('fidelity')">CSV movimenti</button></div></div>
  </div>
  ${menjaClubAdminSection()}
  <section class="section"><div class="section-head"><h2>Clienti privati e punti</h2><button class="primary" onclick="fidelityAdjustForm()">Aggiorna punti</button></div>
    <div class="toolbar"><input aria-label="Cerca clienti privati" placeholder="Cerca privato, email, telefono…" value="${esc(filters.fidelity)}" oninput="filters.fidelity=this.value;render();restoreFocus(this)"></div>
    ${table(['Cliente privato','Punti','Mancano al premio','Menja Club','Guadagnati','Riscattati','Prossima scadenza','Azioni'],rows.map(c=>{
      const account=fidelityAccount(c.id); const p=fidelityProgress(c.id); const expiry=fidelityNextExpiry(c.id); const club=menjaClubCurrent(c.id); const clubStatus=menjaClubEffectiveStatus(club);
      return `<tr><td><strong>${esc(c.name)}</strong><br><span class="muted">${esc(c.email||c.phone||'')}</span></td><td><strong>${account.points_balance||0}</strong></td>
      <td>${p.rewardAvailable?'<span class="pill green">Premio disponibile</span>':p.missing}</td><td><span class="pill ${clubStatus==='active'?'green':clubStatus==='requested'?'':'red'}">${esc(menjaClubStatusLabel(clubStatus))}</span>${menjaClubDoubleActive(club)?'<br><span class="muted">punti doppi fino al '+fmtDate(club.double_points_until)+'</span>':''}</td><td>${account.lifetime_earned||0}</td><td>${account.lifetime_redeemed||0}</td>
      <td>${expiry?fmtDate(expiry.expires_at)+' · '+expiry.points_remaining+' punti':'—'}</td>
      <td><button class="small" onclick="fidelityAdjustForm('${c.id}')">Aggiorna punti</button>
      <button class="small primary" ${p.rewardAvailable?'':'disabled'} onclick="fidelityRedeemForm('${c.id}')">Riscatta premio</button>
      <button class="small" onclick="fidelityCustomerHistory('${c.id}')">Storico</button>${clubStatus==='requested'?`<button class="small primary" onclick="activateMenjaClubForm('${club.id}')">Attiva Club</button>`:clubStatus!=='active'?`<button class="small" onclick="activateMenjaClubForCustomerForm('${c.id}')">Attiva Club</button>`:''}</td></tr>`;
    }))}
  </section>
  <section class="section"><h2>Ultimi movimenti Fidelity</h2>${fidelityHistoryTable(null,true)}</section>`;
}
function fidelityCustomerHistory(customerId){
  const c=state.customers.find(x=>x.id===customerId);
  if(!c||c.type!=='privato') return toast('Fidelity disponibile solo per clienti privati.');
  const club=menjaClubCurrent(customerId); openModal('Fidelity · '+c.name,`<p><strong>${fidelityAccount(customerId).points_balance||0} punti</strong> · premio: ${esc(fidelitySettings().reward_description)}</p><p><strong>Menja Club:</strong> ${esc(menjaClubStatusLabel(menjaClubEffectiveStatus(club)))}${menjaClubDoubleActive(club)?' · punti doppi fino al '+fmtDate(club.double_points_until):''}</p>${menjaClubVoucherCards(customerId,true)}<h3>Storico punti</h3>${fidelityHistoryTable(customerId,false)}`);
}
function fidelitySettingsForm(){
  if(!isAdmin()) return;
  const s=fidelitySettings();
  genericForm('Regole Fidelity privati',[
    {name:'enabled',label:'Programma',type:'select',options:[{value:'true',label:'Attivo'},{value:'false',label:'Sospeso'}]},
    {name:'points_per_base',label:'Punti per base ritirata',type:'number',step:'0.01',min:0,required:true},
    {name:'points_per_euro',label:'Punti per euro speso',type:'number',step:'0.01',min:0,required:true},
    {name:'reward_threshold',label:'Punti necessari per premio',type:'number',step:'1',min:1,required:true},
    {name:'reward_description',label:'Premio',required:true,full:true},
    {name:'points_expiry_days',label:'Scadenza punti (giorni, vuoto = mai)',type:'number',step:'1',min:1},
    {name:'menja_club_enabled',label:'Menja Club (solo privati)',type:'select',options:[{value:'true',label:'Attivo'},{value:'false',label:'Sospeso'}]},
    {name:'menja_club_price',label:'Prezzo Menja Club €',type:'number',step:'0.01',min:0,required:true},
    {name:'menja_club_double_points_days',label:'Giorni punti doppi Club',type:'number',step:'1',min:1,required:true},
    {name:'menja_club_points_multiplier',label:'Moltiplicatore punti Club',type:'number',step:'0.01',min:1,required:true},
    {name:'menja_club_membership_days',label:'Durata Menja Club (giorni)',type:'number',step:'1',min:1,required:true},
    {name:'menja_club_welcome_voucher_days',label:'Validità buono benvenuto (giorni)',type:'number',step:'1',min:1,required:true},
    {name:'menja_club_birthday_voucher_days',label:'Validità buono compleanno (giorni)',type:'number',step:'1',min:1,required:true}
  ],{...s,enabled:String(s.enabled!==false),menja_club_enabled:String(s.menja_club_enabled!==false)},async v=>{
    if(fidelityMigrationMissing||menjaClubMigrationMissing) throw new Error('Esegui prima le migrazioni Fidelity e Menja Club su Supabase.');
    const row={id:1,enabled:v.enabled==='true',points_per_base:Number(v.points_per_base),points_per_euro:Number(v.points_per_euro),reward_threshold:Math.trunc(Number(v.reward_threshold)),reward_description:v.reward_description.trim(),points_expiry_days:v.points_expiry_days?Math.trunc(Number(v.points_expiry_days)):null,accrual_event:'ritirato',menja_club_enabled:v.menja_club_enabled==='true',menja_club_price:Number(v.menja_club_price),menja_club_double_points_days:Math.trunc(Number(v.menja_club_double_points_days)),menja_club_points_multiplier:Number(v.menja_club_points_multiplier),menja_club_membership_days:Math.trunc(Number(v.menja_club_membership_days)),menja_club_welcome_voucher_days:Math.trunc(Number(v.menja_club_welcome_voucher_days)),menja_club_birthday_voucher_days:Math.trunc(Number(v.menja_club_birthday_voucher_days)),updated_at:new Date().toISOString(),updated_by:profile.id};
    if(row.points_per_base<0||row.points_per_euro<0||row.reward_threshold<1||row.menja_club_price<0||row.menja_club_double_points_days<1||row.menja_club_points_multiplier<1||row.menja_club_membership_days<1||row.menja_club_welcome_voucher_days<1||row.menja_club_birthday_voucher_days<1) throw new Error('Controlla valori Fidelity e Menja Club.');
    if(HAS_SUPABASE){
      const {data,error}=await sb.from('fidelity_settings').upsert(row).select().single();
      if(error) throw error;
      state.fidelity_settings=[data];
    } else {
      state.fidelity_settings=[row]; saveDemo();
    }
    toast('Regole Fidelity e Menja Club salvate.');
  });
}
function fidelityAdjustForm(customerId=''){
  if(!isAdmin()) return;
  const privates=state.customers.filter(c=>c.type==='privato'&&c.active!==false);
  if(!privates.length) return toast('Nessun cliente privato presente.');
  const selectedId=privates.some(c=>c.id===customerId)?customerId:privates[0].id;
  const idempotencyKey='manual-ui:'+uid();
  openModal('Aggiorna punti Fidelity',`
    <p class="muted">Usalo anche quando il cliente non ha l’app con sé: il nuovo saldo sarà subito visibile nella sua scheda e nella sua Fidelity.</p>
    <form id="fidelityAdjustForm" class="form-grid">
      <label class="full">Cliente privato<select name="customer_id" ${customerId?'disabled':''}>${privates.map(c=>`<option value="${c.id}" ${c.id===selectedId?'selected':''}>${esc(c.name)} · ${fidelityAccount(c.id).points_balance||0} punti</option>`).join('')}</select></label>
      <label>Operazione<select name="mode">
        <option value="add">Aggiungi punti</option>
        <option value="subtract">Togli punti</option>
        <option value="set">Imposta saldo totale</option>
      </select></label>
      <label><span id="fidelityPointsLabel">Punti da aggiungere</span><input name="points" type="number" step="1" min="0" required inputmode="numeric" placeholder="Es. 5"></label>
      <label class="full">Motivo obbligatorio<textarea name="reason" rows="3" required placeholder="Es. 5 basi ritirate in negozio, cliente senza app"></textarea></label>
      <div class="full notice" id="fidelityAdjustPreview" aria-live="polite"></div>
      <div class="full row"><button class="primary" id="fidelityAdjustSubmit">Controlla e conferma</button><button type="button" onclick="closeModal()">Annulla</button></div>
    </form>`);
  const form=$('#fidelityAdjustForm');
  const read=()=>{
    const id=customerId||form.elements.customer_id.value;
    const customer=state.customers.find(c=>c.id===id);
    const balance=Number(fidelityAccount(id).points_balance||0);
    const mode=form.elements.mode.value;
    const raw=form.elements.points.value;
    const points=raw===''?null:Math.trunc(Number(raw));
    const reason=form.elements.reason.value.trim();
    const delta=points===null?null:mode==='add'?points:mode==='subtract'?-points:points-balance;
    const newBalance=delta===null?null:balance+delta;
    return {id,customer,balance,mode,points,reason,delta,newBalance};
  };
  const validate=v=>{
    if(!v.customer||v.customer.type!=='privato') return 'Cliente privato non valido.';
    if(v.points===null||!Number.isFinite(v.points)) return 'Inserisci i punti.';
    if(v.mode!=='set'&&v.points<=0) return 'Inserisci punti maggiori di zero.';
    if(v.mode==='set'&&v.points<0) return 'Il saldo non può essere negativo.';
    if(v.points>100000) return 'Quantità punti troppo alta.';
    if(v.delta===0) return 'Il saldo è già '+v.balance+' punti: nessuna modifica da registrare.';
    if(v.newBalance<0) return 'Punti insufficienti: saldo attuale '+v.balance+'.';
    if(!v.reason) return 'Il motivo è obbligatorio.';
    return '';
  };
  const preview=()=>{
    const v=read();
    $('#fidelityPointsLabel').textContent=v.mode==='add'?'Punti da aggiungere':v.mode==='subtract'?'Punti da togliere':'Nuovo saldo totale';
    const err=validate(v);
    $('#fidelityAdjustPreview').innerHTML=v.points===null
      ? `<strong>${esc(v.customer?.name||'Cliente')}</strong> · saldo attuale <strong>${v.balance} punti</strong>`
      : `<strong>${esc(v.customer?.name||'Cliente')}</strong> · saldo attuale <strong>${v.balance}</strong> → nuovo saldo <strong>${v.newBalance} punti</strong> (${v.delta>0?'+':''}${v.delta})${err?`<br><span class="danger-text">${esc(err)}</span>`:''}`;
    return v;
  };
  form.addEventListener('input',preview);
  form.addEventListener('change',preview);
  preview();
  let confirming=false, submitting=false;
  form.onsubmit=async e=>{
    e.preventDefault();
    if(submitting) return;
    const v=preview();
    const err=validate(v);
    if(err) return toast(err);
    const submit=$('#fidelityAdjustSubmit');
    if(!confirming){
      confirming=true;
      submit.textContent=`Conferma: ${v.balance} → ${v.newBalance} punti`;
      $('#fidelityAdjustPreview').innerHTML=`<strong>Confermi l’aggiornamento?</strong><br>${esc(v.customer.name)}: ${v.balance} → <strong>${v.newBalance} punti</strong> (${v.delta>0?'+':''}${v.delta})<br>Motivo: ${esc(v.reason)}<br><span class="muted">Premi di nuovo per salvare una sola volta. Per correggere, modifica i campi.</span>`;
      submit.focus();
      return;
    }
    submitting=true;
    submit.disabled=true; submit.textContent='Salvataggio…';
    try{
      await fidelityManualAdjust(v.id,v.mode,v.points,v.reason,idempotencyKey);
      closeModal(); render();
      toast(`Punti aggiornati: ${v.customer.name} ora ha ${v.newBalance} punti.`);
    }catch(err2){
      submitting=false; confirming=false;
      submit.disabled=false; submit.textContent='Controlla e conferma';
      toast(friendlyError(err2));
    }
  };
  // Any edit after the confirmation step requires confirming again.
  form.addEventListener('input',()=>{ if(confirming&&!submitting){ confirming=false; const b=$('#fidelityAdjustSubmit'); if(b) b.textContent='Controlla e conferma'; } });
}
function fidelityRedeemForm(customerId){
  if(!isAdmin()) return;
  const c=state.customers.find(x=>x.id===customerId);
  if(!c||c.type!=='privato') return toast('Premio Fidelity solo per clienti privati.');
  const s=fidelitySettings();
  genericForm('Riscatta premio Fidelity',[
    {name:'reason',label:'Nota riscatto',type:'textarea',value:`Premio consegnato: ${s.reward_description}`}
  ],null,async v=>{
    await fidelityRedeem(customerId,String(v.reason||'').trim());
    toast('Premio riscattato e punti scalati.');
  });
}

function assertMenjaClubPrivate(customerId){
  const customer=state.customers.find(c=>c.id===customerId);
  if(customer?.type!=='privato') throw new Error('Menja Club disponibile esclusivamente per clienti privati, mai per aziende.');
  return customer;
}
function requestMenjaClubForm(){
  if(!isPrivateCustomer()) return toast('Menja Club disponibile esclusivamente per clienti privati, mai per aziende.');
  if(menjaClubMigrationMissing) return toast('Menja Club da attivare su Supabase: esegui la migrazione dedicata.');
  const customer=myCustomer();
  const settings=menjaClubSettings();
  genericForm(`Voglio il Menja Club · ${euro(settings.price)}`,[
    {type:'note',html:'<strong>Regole Menja Club:</strong> aderendo al Club, quando Massimo conferma il pagamento e attiva l’iscrizione, hai diritto anche al <strong>nostro menu di ispirazione ai condimenti riservato</strong>, oltre a base gratis, punti doppi e buono compleanno. È solo ispirazione: i condimenti non sono acquistabili né ordinabili e le ricette servono a copiarle a casa. Il menu è accessibile solo ai clienti privati con Menja Club attivo; la Fidelity gratuita da sola non lo include.'},
    {name:'birth_date',label:'Data di nascita per buono compleanno (facoltativa)',type:'date',full:true},
    {name:'note',label:'Nota per Menja i Mut (facoltativa)',type:'textarea'}
  ],{birth_date:customer?.birth_date||''},async v=>{
    if(v.birth_date&&v.birth_date>todayISO()) throw new Error('Data di nascita non valida.');
    if(HAS_SUPABASE){
      const {error}=await sb.rpc('request_menja_club',{p_birth_date:v.birth_date||null,p_note:v.note||null});
      if(error) throw error;
      await loadData();
    } else {
      demoRequestMenjaClub(profile.customer_id,v.birth_date||null,v.note||null);
    }
    toast('Richiesta Menja Club inviata. Pagherai al ritiro.');
  });
}
async function cancelMenjaClubRequest(membershipId){
  if(!isPrivateCustomer()) return toast('Menja Club disponibile esclusivamente per clienti privati, mai per aziende.');
  if(!confirm('Annullare la richiesta Menja Club?')) return;
  try{
    if(HAS_SUPABASE){
      const {error}=await sb.rpc('cancel_own_menja_club_request',{p_membership_id:membershipId});
      if(error) throw error;
      await loadData();
    } else {
      const m=state.menja_club_memberships.find(x=>x.id===membershipId&&x.customer_id===profile.customer_id);
      if(m&&m.status==='requested'){ m.status='cancelled'; m.preview_access=false; m.updated_at=new Date().toISOString(); saveDemo(); }
    }
    toast('Richiesta Menja Club annullata.'); render();
  }catch(e){ toast(friendlyError(e)); }
}
function menjaClubBirthDateForm(customerId=''){
  const targetId=isAdmin()?customerId:profile?.customer_id;
  const customer=state.customers.find(c=>c.id===targetId);
  if(customer?.type!=='privato') return toast('Menja Club disponibile esclusivamente per clienti privati, mai per aziende.');
  if(!isAdmin()&&!isPrivateCustomer()) return toast('Menja Club disponibile esclusivamente per clienti privati, mai per aziende.');
  genericForm('Data di nascita · buono compleanno',[
    {name:'birth_date',label:'Data di nascita',type:'date',required:true,full:true}
  ],{birth_date:customer.birth_date||''},async v=>{
    if(!v.birth_date||v.birth_date>todayISO()) throw new Error('Data di nascita non valida.');
    if(HAS_SUPABASE){
      if(menjaClubMigrationMissing) throw new Error('Esegui prima la migrazione Menja Club su Supabase.');
      const {error}=await sb.rpc('set_menja_club_birth_date',{p_customer_id:targetId,p_birth_date:v.birth_date});
      if(error) throw error;
      await loadData();
    } else {
      customer.birth_date=v.birth_date;
      const membership=menjaClubCurrent(targetId);
      if(menjaClubEffectiveStatus(membership)==='active'){
        state.menja_club_vouchers=state.menja_club_vouchers.filter(x=>!(x.membership_id===membership.id&&x.type==='birthday'&&['scheduled','available','expired'].includes(menjaClubVoucherStatus(x))));
        demoEnsureBirthdayVoucher(membership);
      }
      saveDemo();
    }
    toast('Data di nascita salvata e buono compleanno preparato.');
  });
}
function activateMenjaClubForm(membershipId){
  if(!isAdmin()) return;
  const membership=state.menja_club_memberships.find(m=>m.id===membershipId);
  if(!membership) return toast('Richiesta Menja Club non trovata.');
  const customer=state.customers.find(c=>c.id===membership.customer_id);
  if(customer?.type!=='privato') return toast('Menja Club disponibile esclusivamente per clienti privati, mai per aziende.');
  genericForm(`Attiva Menja Club · ${customer.name}`,[
    {name:'amount',label:'Importo incassato €',type:'number',step:'0.01',min:0,required:true},
    {name:'payment_method',label:'Metodo pagamento',type:'select',options:[{value:'Contanti al ritiro',label:'Contanti al ritiro'},{value:'Carta / POS',label:'Carta / POS'},{value:'Bonifico',label:'Bonifico'},{value:'Altro',label:'Altro'}]},
    {name:'paid_at',label:'Data incasso',type:'date',required:true},
    {name:'birth_date',label:'Data di nascita per buono compleanno (facoltativa)',type:'date'},
    {name:'note',label:'Nota admin (facoltativa)',type:'textarea'}
  ],{amount:membership.price_snapshot,payment_method:'Contanti al ritiro',paid_at:todayISO(),birth_date:customer.birth_date||''},async v=>{
    if(Number(v.amount)<0) throw new Error('Importo non valido.');
    if(v.birth_date&&v.birth_date>todayISO()) throw new Error('Data di nascita non valida.');
    if(HAS_SUPABASE){
      if(menjaClubMigrationMissing) throw new Error('Esegui prima la migrazione Menja Club su Supabase.');
      const {error}=await sb.rpc('admin_activate_menja_club',{p_membership_id:membershipId,p_amount:Number(v.amount),p_payment_method:v.payment_method,p_paid_at:v.paid_at,p_birth_date:v.birth_date||null,p_note:v.note||null});
      if(error) throw error;
      await loadData();
    } else {
      demoActivateMenjaClub(membershipId,v);
    }
    toast('Menja Club attivato: buono benvenuto e punti doppi pronti.');
  });
}
function activateMenjaClubForCustomerForm(customerId){
  if(!isAdmin()) return;
  const customer=state.customers.find(c=>c.id===customerId);
  if(customer?.type!=='privato') return toast('Menja Club disponibile esclusivamente per clienti privati, mai per aziende.');
  const settings=menjaClubSettings();
  genericForm(`Attiva Menja Club · ${customer.name}`,[
    {name:'amount',label:'Importo incassato €',type:'number',step:'0.01',min:0,required:true},
    {name:'payment_method',label:'Metodo pagamento',type:'select',options:[{value:'Contanti al ritiro',label:'Contanti al ritiro'},{value:'Carta / POS',label:'Carta / POS'},{value:'Bonifico',label:'Bonifico'},{value:'Altro',label:'Altro'}]},
    {name:'paid_at',label:'Data incasso',type:'date',required:true},
    {name:'birth_date',label:'Data di nascita per buono compleanno (facoltativa)',type:'date'},
    {name:'note',label:'Nota admin (facoltativa)',type:'textarea'}
  ],{amount:settings.price,payment_method:'Contanti al ritiro',paid_at:todayISO(),birth_date:customer.birth_date||''},async v=>{
    if(Number(v.amount)<0) throw new Error('Importo non valido.');
    if(v.birth_date&&v.birth_date>todayISO()) throw new Error('Data di nascita non valida.');
    if(HAS_SUPABASE){
      if(menjaClubMigrationMissing) throw new Error('Esegui prima la migrazione Menja Club su Supabase.');
      const {error}=await sb.rpc('admin_activate_menja_club_for_customer',{p_customer_id:customerId,p_amount:Number(v.amount),p_payment_method:v.payment_method,p_paid_at:v.paid_at,p_birth_date:v.birth_date||null,p_note:v.note||null});
      if(error) throw error;
      await loadData();
    } else {
      const membership=demoRequestMenjaClub(customerId,v.birth_date||null,'Attivazione inserita dall’amministratore',false);
      demoActivateMenjaClub(membership.id,v);
    }
    toast('Menja Club attivato: buono benvenuto e punti doppi pronti.');
  });
}
function rejectMenjaClubForm(membershipId){
  if(!isAdmin()) return;
  genericForm('Rifiuta richiesta Menja Club',[
    {name:'note',label:'Nota interna (facoltativa)',type:'textarea'}
  ],null,async v=>{
    if(HAS_SUPABASE){
      const {error}=await sb.rpc('admin_reject_menja_club',{p_membership_id:membershipId,p_note:v.note||null});
      if(error) throw error;
      await loadData();
    } else {
      const m=state.menja_club_memberships.find(x=>x.id===membershipId);
      if(m&&m.status==='requested'){ m.status='rejected'; m.preview_access=false; m.admin_note=v.note||m.admin_note; saveDemo(); }
    }
    toast('Richiesta Menja Club rifiutata.');
  });
}
function useMenjaClubVoucherForm(voucherId){
  if(!isAdmin()) return;
  const voucher=state.menja_club_vouchers.find(v=>v.id===voucherId);
  if(!voucher||menjaClubVoucherStatus(voucher)!=='available') return toast('Buono Menja Club non utilizzabile ora.');
  const customer=state.customers.find(c=>c.id===voucher.customer_id);
  if(customer?.type!=='privato') return toast('Menja Club disponibile esclusivamente per clienti privati, mai per aziende.');
  genericForm(`Usa buono · ${customer.name}`,[
    {name:'confirm',label:'Conferma utilizzo',type:'select',options:[{value:'',label:'Seleziona conferma'},{value:'USA',label:'Confermo: base gratis consegnata'}],required:true,full:true},
    {name:'note',label:'Nota utilizzo (facoltativa)',type:'textarea'}
  ],null,async v=>{
    if(v.confirm!=='USA') throw new Error('Conferma l’utilizzo del buono.');
    if(HAS_SUPABASE){
      const {error}=await sb.rpc('admin_use_menja_club_voucher',{p_voucher_id:voucherId,p_note:v.note||null});
      if(error) throw error;
      await loadData();
    } else {
      const current=state.menja_club_vouchers.find(x=>x.id===voucherId);
      if(!current||menjaClubVoucherStatus(current)!=='available') throw new Error('Buono già utilizzato o non più disponibile.');
      current.status='used'; current.used_at=new Date().toISOString(); current.used_by=profile.id; current.use_note=v.note||null;
      state.notifications.push({id:uid(),recipient_role:'cliente',recipient_customer_id:current.customer_id,title:'Buono Menja Club utilizzato',body:'Hai utilizzato: '+current.title+'.',link_section:'fidelity',created_at:new Date().toISOString()});
      saveDemo();
    }
    toast('Buono Menja Club utilizzato.');
  });
}
function demoMenjaClubCode(){ return 'MC-'+uid().replaceAll('-','').slice(0,10).toUpperCase(); }
function demoBirthdayInYear(birthDate,year){
  const [,month,day]=birthDate.split('-').map(Number);
  const d=new Date(Date.UTC(year,month-1,day));
  if(d.getUTCMonth()!==month-1) return `${year}-02-28`;
  return d.toISOString().slice(0,10);
}
function demoEnsureBirthdayVoucher(membership){
  const customer=assertMenjaClubPrivate(membership.customer_id);
  if(!customer.birth_date||menjaClubEffectiveStatus(membership)!=='active') return null;
  let voucher=state.menja_club_vouchers.find(v=>v.membership_id===membership.id&&v.type==='birthday');
  if(voucher) return voucher;
  const activation=(membership.activated_at||new Date().toISOString()).slice(0,10);
  let candidate=demoBirthdayInYear(customer.birth_date,Number(activation.slice(0,4)));
  if(addDaysISO(candidate,Number(membership.birthday_voucher_days_snapshot||30))<activation)
    candidate=demoBirthdayInYear(customer.birth_date,Number(activation.slice(0,4))+1);
  const validFrom=candidate>activation?candidate:activation;
  let validUntil=addDaysISO(candidate,Number(membership.birthday_voucher_days_snapshot||30));
  if(membership.expires_at&&membership.expires_at.slice(0,10)<validUntil) validUntil=membership.expires_at.slice(0,10);
  if(validUntil<validFrom) return null;
  voucher={id:uid(),membership_id:membership.id,customer_id:membership.customer_id,type:'birthday',title:'Buono compleanno · 1 base gratis',code:demoMenjaClubCode(),status:validFrom<=todayISO()?'available':'scheduled',valid_from:validFrom,expires_at:validUntil,created_at:new Date().toISOString()};
  state.menja_club_vouchers.push(voucher);
  return voucher;
}
function demoRequestMenjaClub(customerId,birthDate=null,note=null,notify=true){
  const customer=assertMenjaClubPrivate(customerId);
  const settings=menjaClubSettings();
  if(!settings.enabled) throw new Error('Menja Club temporaneamente non disponibile.');
  if(birthDate) customer.birth_date=birthDate;
  let membership=menjaClubCurrent(customerId);
  if(membership&&['requested','active'].includes(menjaClubEffectiveStatus(membership))){
    if(menjaClubEffectiveStatus(membership)==='active') demoEnsureBirthdayVoucher(membership);
    saveDemo(); return membership;
  }
  membership={id:uid(),customer_id:customerId,status:'requested',requested_at:new Date().toISOString(),price_snapshot:settings.price,double_points_days_snapshot:settings.doubleDays,points_multiplier_snapshot:settings.multiplier,membership_days_snapshot:settings.membershipDays,welcome_voucher_days_snapshot:settings.welcomeDays,birthday_voucher_days_snapshot:settings.birthdayDays,preview_access:false,request_note:note||null,created_at:new Date().toISOString(),updated_at:new Date().toISOString()};
  state.menja_club_memberships.push(membership);
  if(notify){
    const body=`Ciao! Vorrei attivare il Menja Club a ${euro(settings.price)}. Pagherò al ritiro. Grazie!${note?' Nota: '+note:''}`;
    const message={id:uid(),customer_id:customerId,sender_profile_id:profile?.id||null,sender_role:'cliente',body,menja_club_membership_id:membership.id,created_at:new Date().toISOString()};
    state.chat_messages.push(message);
    state.notifications.push({id:uid(),recipient_role:'admin',recipient_customer_id:customerId,title:'Richiesta Menja Club',body,link_section:'fidelity',source_message_id:message.id,created_at:new Date().toISOString()});
  }
  saveDemo();
  return membership;
}
function demoActivateMenjaClub(membershipId,v){
  const membership=state.menja_club_memberships.find(m=>m.id===membershipId);
  if(!membership) throw new Error('Richiesta Menja Club inesistente.');
  const customer=assertMenjaClubPrivate(membership.customer_id);
  if(menjaClubEffectiveStatus(membership)==='active'){ demoEnsureBirthdayVoucher(membership); saveDemo(); return membership; }
  if(membership.status!=='requested') throw new Error('Questa richiesta Menja Club non è attivabile.');
  if(v.birth_date) customer.birth_date=v.birth_date;
  const amount=Number(v.amount??membership.price_snapshot);
  let invoice=null,payment=null;
  if(amount>0){
    invoice={id:uid(),customer_id:customer.id,order_id:null,number:'',issue_date:v.paid_at||todayISO(),due_date:v.paid_at||todayISO(),amount,paid_amount:amount,status:'pagata',notes:'Menja Club · attivazione privata',created_at:new Date().toISOString()};
    payment={id:uid(),invoice_id:invoice.id,customer_id:customer.id,amount,method:v.payment_method||'Contanti al ritiro',paid_at:v.paid_at||todayISO(),notes:'Incasso Menja Club al ritiro',created_at:new Date().toISOString()};
    state.invoices.push(invoice); state.payments.push(payment);
  }
  const now=new Date();
  membership.status='active'; membership.activated_at=now.toISOString();
  membership.expires_at=new Date(now.getTime()+Number(membership.membership_days_snapshot||365)*864e5).toISOString();
  membership.double_points_until=new Date(now.getTime()+Number(membership.double_points_days_snapshot||30)*864e5).toISOString();
  membership.price_paid=amount; membership.payment_method=v.payment_method||'Contanti al ritiro';
  membership.invoice_id=invoice?.id||null; membership.payment_id=payment?.id||null;
  membership.preview_access=true; membership.admin_note=v.note||membership.admin_note||null;
  membership.activated_by=profile?.id||null; membership.updated_at=now.toISOString();
  demoEnsureFidelityAccount(customer.id);
  if(!state.menja_club_vouchers.some(x=>x.membership_id===membership.id&&x.type==='welcome')){
    const welcomeUntil=[addDaysISO(todayISO(),Number(membership.welcome_voucher_days_snapshot||90)),membership.expires_at.slice(0,10)].sort()[0];
    state.menja_club_vouchers.push({id:uid(),membership_id:membership.id,customer_id:customer.id,type:'welcome',title:'Buono benvenuto · 1 base gratis',code:demoMenjaClubCode(),status:'available',valid_from:todayISO(),expires_at:welcomeUntil,created_at:now.toISOString()});
  }
  demoEnsureBirthdayVoucher(membership);
  state.notifications.push({id:uid(),recipient_role:'cliente',recipient_customer_id:customer.id,title:'Menja Club attivo',body:`Benvenuto nel Menja Club: hai 1 base gratis, punti doppi per ${membership.double_points_days_snapshot} giorni, diritto al menu di ispirazione ai condimenti riservato (ricette da copiare a casa, non acquistabili né ordinabili) e offerte in anteprima.`,link_section:'fidelity',created_at:now.toISOString()});
  saveDemo();
  return membership;
}

async function fidelityManualAdjust(customerId,modeOrPoints,pointsOrReason,reasonArg=null,idempotencyKey=null){
  // Compatibilità: vecchia chiamata (customerId, puntiConSegno, motivo).
  let mode, points, reason;
  if(typeof modeOrPoints==='number'){
    mode=modeOrPoints>0?'add':'subtract'; points=Math.abs(modeOrPoints); reason=pointsOrReason;
  } else { mode=modeOrPoints; points=pointsOrReason; reason=reasonArg; }
  reason=String(reason||'').trim();
  points=Math.trunc(Number(points));
  if(!['add','subtract','set'].includes(mode)) throw new Error('Operazione punti non valida.');
  if(!reason) throw new Error('Motivo obbligatorio.');
  if(mode==='set'?points<0:points<=0) throw new Error('Quantità punti non valida.');
  const customer=state.customers.find(c=>c.id===customerId);
  if(customer?.type!=='privato') throw new Error('Fidelity disponibile solo per clienti privati.');
  if(fidelityMigrationMissing) throw new Error('Esegui prima la migrazione Fidelity su Supabase.');
  const key=idempotencyKey||('manual-ui:'+uid());
  if(HAS_SUPABASE){
    const {error}=await sb.rpc('admin_update_fidelity_points',{
      p_customer_id:customerId,p_mode:mode,p_points:points,p_reason:reason,p_idempotency_key:key});
    if(!error){ await loadData(); return; }
    const missingRpc=/admin_update_fidelity_points|PGRST202|function .* does not exist|could not find/i.test(error.message||error.code||'');
    if(!missingRpc) throw error;
    // Migrazione punti-scheda non ancora eseguita: usa la RPC esistente con la variazione.
    const balance=Number(fidelityAccount(customerId).points_balance||0);
    const delta=mode==='add'?points:mode==='subtract'?-points:points-balance;
    if(!delta) throw new Error('Il saldo è già '+balance+' punti.');
    const {error:fallbackError}=await sb.rpc('admin_adjust_fidelity_points',{p_customer_id:customerId,p_points:delta,p_reason:reason});
    if(fallbackError) throw fallbackError;
    await loadData(); return;
  }
  if(state.fidelity_transactions.some(t=>t.idempotency_key===key)) return; // anti-doppio demo
  demoExpireFidelity(customerId);
  const balance=Number(fidelityAccount(customerId).points_balance||0);
  const delta=mode==='add'?points:mode==='subtract'?-points:points-balance;
  if(!delta) throw new Error('Il saldo è già '+balance+' punti.');
  if(delta>0) demoFidelityAdd(customerId,delta,'manual_add',reason,null,key);
  else demoFidelityConsume(customerId,Math.abs(delta),'manual_subtract',reason,key);
  saveDemo();
}
async function fidelityRedeem(customerId,reason){
  if(fidelityMigrationMissing) throw new Error('Esegui prima la migrazione Fidelity su Supabase.');
  if(HAS_SUPABASE){
    const {error}=await sb.rpc('admin_redeem_fidelity_reward',{p_customer_id:customerId,p_reason:reason||null});
    if(error) throw error;
    await loadData(); return;
  }
  demoExpireFidelity(customerId);
  const s=fidelitySettings();
  if(!s.enabled) throw new Error('Fidelity non attiva.');
  demoFidelityConsume(customerId,Number(s.reward_threshold),'redeem',reason||'Premio riscattato',s.reward_description);
  const account=state.fidelity_accounts.find(a=>a.customer_id===customerId);
  if(account) account.lifetime_redeemed=Number(account.lifetime_redeemed||0)+Number(s.reward_threshold);
  saveDemo();
}
async function expireFidelityNow(){
  try{
    if(fidelityMigrationMissing) throw new Error('Esegui prima la migrazione Fidelity su Supabase.');
    if(HAS_SUPABASE){
      const {data,error}=await sb.rpc('expire_fidelity_points',{p_customer_id:isAdmin()?null:profile.customer_id});
      if(error) throw error;
      await loadData(); toast(data?`Scaduti ${data} punti.`:'Nessun punto scaduto.');
    } else {
      const expired=demoExpireFidelity(isAdmin()?null:profile.customer_id); saveDemo();
      toast(expired?`Scaduti ${expired} punti.`:'Nessun punto scaduto.');
    }
    render();
  }catch(e){ toast(friendlyError(e)); }
}
function demoEnsureFidelityAccount(customerId){
  const customer=state.customers.find(c=>c.id===customerId);
  if(customer?.type!=='privato') throw new Error('Fidelity disponibile solo per clienti privati.');
  let account=state.fidelity_accounts.find(a=>a.customer_id===customerId);
  if(!account){ account={customer_id:customerId,points_balance:0,lifetime_earned:0,lifetime_redeemed:0}; state.fidelity_accounts.push(account); }
  return account;
}
function demoFidelityAdd(customerId,points,type,reason,orderId=null,idempotencyKey=null){
  if(idempotencyKey&&state.fidelity_transactions.some(t=>t.idempotency_key===idempotencyKey)) return null;
  const account=demoEnsureFidelityAccount(customerId);
  const settings=fidelitySettings();
  const expiresAt=settings.points_expiry_days?new Date(Date.now()+Number(settings.points_expiry_days)*864e5).toISOString():null;
  account.points_balance=Number(account.points_balance||0)+points;
  account.lifetime_earned=Number(account.lifetime_earned||0)+points;
  const tx={id:uid(),customer_id:customerId,order_id:orderId,type,points,balance_after:account.points_balance,reason,expires_at:expiresAt,idempotency_key:idempotencyKey,created_by:profile?.id||null,created_at:new Date().toISOString()};
  state.fidelity_transactions.push(tx);
  state.fidelity_point_lots.push({id:uid(),customer_id:customerId,source_transaction_id:tx.id,order_id:orderId,points_initial:points,points_remaining:points,expires_at:expiresAt,created_at:tx.created_at});
  return tx;
}
function demoFidelityConsume(customerId,points,type,reason,rewardDescription=null,idempotencyKey=null){
  const account=demoEnsureFidelityAccount(customerId);
  if(Number(account.points_balance||0)<points) throw new Error('Punti insufficienti.');
  let remaining=points;
  const lots=state.fidelity_point_lots.filter(l=>l.customer_id===customerId&&Number(l.points_remaining)>0)
    .sort((a,b)=>String(a.expires_at||'9999').localeCompare(String(b.expires_at||'9999'))||String(a.created_at).localeCompare(String(b.created_at)));
  for(const lot of lots){
    if(!remaining) break;
    const take=Math.min(remaining,Number(lot.points_remaining));
    lot.points_remaining=Number(lot.points_remaining)-take; remaining-=take;
  }
  if(remaining) throw new Error('Saldo punti incoerente.');
  account.points_balance=Number(account.points_balance)-points;
  const tx={id:uid(),customer_id:customerId,order_id:null,type,points:-points,balance_after:account.points_balance,reason,reward_description:rewardDescription,idempotency_key:idempotencyKey||('demo:'+uid()),created_by:profile?.id||null,created_at:new Date().toISOString()};
  state.fidelity_transactions.push(tx);
  return tx;
}
function demoExpireFidelity(customerId=null){
  let expired=0;
  const lots=state.fidelity_point_lots.filter(l=>(!customerId||l.customer_id===customerId)&&Number(l.points_remaining)>0&&l.expires_at&&new Date(l.expires_at)<=new Date());
  for(const lot of lots){
    const customer=state.customers.find(c=>c.id===lot.customer_id);
    if(customer?.type!=='privato') continue;
    const points=Number(lot.points_remaining); lot.points_remaining=0;
    const account=demoEnsureFidelityAccount(lot.customer_id);
    account.points_balance=Math.max(0,Number(account.points_balance||0)-points);
    state.fidelity_transactions.push({id:uid(),customer_id:lot.customer_id,order_id:lot.order_id||null,type:'expire',points:-points,balance_after:account.points_balance,reason:'Punti scaduti',idempotency_key:'expire:'+lot.id,created_at:new Date().toISOString()});
    expired+=points;
  }
  return expired;
}
function demoAwardFidelityForOrder(order){
  if(HAS_SUPABASE||!order||order.status!=='ritirato') return;
  const customer=state.customers.find(c=>c.id===order.customer_id);
  const settings=fidelitySettings();
  if(customer?.type!=='privato'||!settings.enabled) return;
  demoExpireFidelity(customer.id);
  const bases=state.order_items.filter(i=>i.order_id===order.id).reduce((a,i)=>a+Number(i.quantity||0),0);
  const club=menjaClubCurrent(customer.id);
  const multiplier=menjaClubDoubleActive(club)?Number(club.points_multiplier_snapshot||2):1;
  const earned=Math.floor((bases*Number(settings.points_per_base||0)+Number(order.total||0)*Number(settings.points_per_euro||0))*multiplier);
  if(earned>0) demoFidelityAdd(customer.id,earned,'earn',`Punti ordine ritirato: ${bases} basi${multiplier>1?' · Menja Club punti x'+String(multiplier).replace('.',','):''}`,order.id,'order:'+order.id+':earn');
  saveDemo();
}

function viewStats(){
  const orders=state.orders.filter(o=>o.status!=='annullato');
  const byCustomer={}; Object.values(customerAggregates).forEach(a=>byCustomer[a.customer_id]=Number(a.spent||0));
  if(!Object.keys(byCustomer).length) orders.forEach(o=>byCustomer[o.customer_id]=(byCustomer[o.customer_id]||0)+Number(o.total||0));
  const validOrderIds=new Set(orders.map(o=>o.id));
  const basesSold=dashboardAggregates?Number(dashboardAggregates.bases_sold||0):state.order_items.filter(i=>validOrderIds.has(i.order_id)).reduce((a,i)=>a+Number(i.quantity||0),0);
  const statsOrders=dashboardAggregates?Number(dashboardAggregates.orders_valid||0):orders.length;
  const statsRevenue=dashboardAggregates?Number(dashboardAggregates.revenue_valid||0):orders.reduce((a,o)=>a+Number(o.total||0),0);
  const statsPaid=dashboardAggregates?Number(dashboardAggregates.collected||0):paymentSummaryForOrders(orders).paid;
  const statsResidual=dashboardAggregates?Number(dashboardAggregates.unpaid_residual||0):paymentSummaryForOrders(orders).residual;
  const statsOpen=dashboardAggregates?Number(dashboardAggregates.unpaid_open_count||0):paymentSummaryForOrders(orders).openCount;
  const statsCustomers=dashboardAggregates?Number(dashboardAggregates.customers_total||0):state.customers.length;
  return `<div class="grid">
  ${clickableCard({icon:'orders',title:'Ordini',value:statsOrders,sub:'apri tutti gli ordini',action:"goOrdersFiltered('tutti')",label:'Apri tutti gli ordini'})}
  ${clickableCard({icon:'production',title:'Basi ordinate',value:basesSold,sub:'vai alla produzione',action:"go('production')",label:'Apri produzione'})}
  ${clickableCard({icon:'invoices',title:'Valore ordini',value:euro(statsRevenue),sub:'fatture e incassi',action:"go('invoices')",label:'Apri fatture e incassi'})}
  ${clickableCard({icon:'invoices',title:'Incassato',value:euro(statsPaid),sub:'ordini pagati e pagamenti registrati',action:"goOrdersPaymentFiltered('pagato')",label:'Apri ordini pagati'})}
  ${clickableCard({icon:'invoices',title:'Da incassare',value:euro(statsResidual),sub:statsOpen+' da saldare',action:"goOrdersPaymentFiltered('da_pagare')",label:'Apri ordini da pagare'})}
  ${clickableCard({icon:'customers',title:'Clienti',value:statsCustomers,sub:'apri anagrafica clienti',action:"go('customers')",label:'Apri clienti'})}
  </div>
  ${costMarginCards(orders,basesSold)}<section class="section"><h2>Clienti per valore ordini</h2>${table(['Cliente','Tipo','Valore'],Object.entries(byCustomer).sort((a,b)=>b[1]-a[1]).map(([id,v])=>`<tr><td>${esc(customerName(id))}</td><td>${esc(state.customers.find(c=>c.id===id)?.type||'')}</td><td>${euro(v)}</td></tr>`))}</section>`;
}
function viewBackup(){
  return `${databaseStorageSection(true)}<div class="card"><h3>Backup dati</h3><p class="muted">Esporta un file JSON con i dati visibili al tuo account. Con Supabase, il database resta la fonte principale; scarica backup periodici e conservali fuori dall’app.</p>
  ${paginationMigrationMissing?'<div class="notice error">Migrazione paginazione non ancora eseguita: aggregati server non disponibili, uso i dati caricati a pagine.</div>':''}${HAS_SUPABASE&&!warehouseMovementsUnlocked?'<div class="notice error">Attenzione: i movimenti di magazzino sono bloccati e NON saranno inclusi nel backup JSON. Sbloccali in Magazzino prima di scaricare un backup completo.</div>':''}<div class="notice">Il file JSON contiene dati personali e aziendali in chiaro: conservalo in un luogo sicuro, fuori dal telefono. Non include password/account di accesso, subscription push, file caricati nell’archivio Controllo ASL o foto Menja Club (solo metadati e percorsi) e non si ripristina automaticamente su Supabase.</div><div class="row"><button class="primary" onclick="exportBackup()">Scarica backup JSON</button><button onclick="installApp()">Installa app sul telefono</button><button onclick="exportCsv('ordini')">CSV ordini</button><button onclick="exportCsv('clienti')">CSV clienti</button><button onclick="exportCsv('lotti')">CSV lotti</button><button onclick="exportCsv('fidelity')">CSV Fidelity privati</button>
  ${!HAS_SUPABASE?'<label style="display:inline-block">Ripristina demo<input type="file" accept="application/json" onchange="importBackup(event)"></label>':''}</div></div>
  <section class="section card"><h3>Verifica e ripristino guidato</h3>${opsBackupVerifyHtml()}<div class="row"><label class="file-button">Verifica file backup<input type="file" accept="application/json,.json" onchange="opsVerifyBackupFile(event)" hidden></label></div><p class="muted">La verifica non modifica dati. Su Supabase il ripristino è guidato e non distruttivo: prima prova su progetto separato, mai sovrascrittura diretta.</p></section>
  <section class="section card"><h3>Sicurezza</h3><p>Admin vede tutto. Ogni cliente, tramite Supabase Auth + RLS, può leggere solo righe con il proprio <code>customer_id</code>: ordini, consegne, fatture, pagamenti e chat; la Fidelity e il Menja Club sono visibili solo ai clienti privati e solo per i propri punti, richieste e buoni; il menu di ispirazione ai condimenti attivo (non acquistabile né ordinabile) è leggibile via RLS solo da admin e privati con Menja Club attivo, mentre foto caricate stanno in bucket Storage privato con URL firmati; le aziende sono bloccate in interfaccia, RLS e funzioni database; il prezzo personalizzato è leggibile solo dal cliente interessato e modificabile solo dall’amministratore, mentre il database impone il prezzo corretto nelle righe ordine. La chiave nel frontend deve essere solo <strong>anon/public</strong>, mai service_role.</p></section>`;
}
async function exportBackup(){
  const omitted=HAS_SUPABASE&&!warehouseMovementsUnlocked?['stock_movements']:[];
  if(omitted.length&&!confirm('I movimenti di magazzino sono bloccati e NON saranno inclusi. Scaricare comunque un backup incompleto?')) return;
  try{
    toast('Preparazione backup completo a pagine…');
    const exported={};
    for(const table of TABLES){
      if(omitted.includes(table)){ exported[table]=[]; continue; }
      if(HAS_SUPABASE){
        try{ exported[table]=await fetchAllRowsPaginated(table,{order:null}); }
        catch(e){ if(!OPTIONAL_TABLES.has(table)) throw e; exported[table]=[]; if(!omitted.includes(table)) omitted.push(table); }
      }else exported[table]=state[table]||[];
    }
    const counts=Object.fromEntries(Object.entries(exported).map(([t,rows])=>[t,rows.length]));
    const sha256=await opsBackupChecksum(exported);
    const fileName='backup-gestionale-menja-i-mut-'+todayISO()+'.json';
    download(fileName,JSON.stringify({
      exported_at:new Date().toISOString(),app:'Gestionale Menja i Mut',version:'20270102-parole-intere1',
      pagination:'server-range-1000',counts,truncated_tables:[],omitted_tables:omitted,
      complete:!omitted.length,complete_scope:'tabelle applicative del gestionale; esclusi account/password Auth, push_subscriptions e file Storage',excluded_tables:['push_subscriptions'],sha256,state:exported
    },null,2));
    await opsRecordBackupRun('export',fileName,sha256,counts,!omitted.length,omitted,omitted.length?'Backup incompleto':'Backup completo verificabile');
    toast('Backup completo scaricato.');
  }catch(e){ toast('Backup non riuscito: '+friendlyError(e)); }
}
async function installApp(){
  if(deferredInstallPrompt){ deferredInstallPrompt.prompt(); await deferredInstallPrompt.userChoice.catch(()=>null); deferredInstallPrompt=null; return; }
  toast('Per installarla: menu del browser → Aggiungi a schermata Home / Installa app.');
}
async function importBackup(e){
  const file=e.target.files[0]; if(!file) return;
  try{ const data=JSON.parse(await file.text()); const incoming=data.state||data; if(!incoming||typeof incoming!=='object'||!Array.isArray(incoming.customers)||!Array.isArray(incoming.products)) throw new Error('File backup non valido'); const seed=demoSeed(); state={...seed}; for(const t of TABLES) state[t]=Array.isArray(incoming[t])?incoming[t]:(seed[t]||[]); saveDemo(); toast('Backup demo ripristinato.'); render(); }catch(err){ toast('Ripristino non riuscito: '+friendlyError(err)); }
}


/* ---------- Ordini fornitori manuali ---------- */
const PURCHASE_ORDER_STATUSES=['bozza','inviato','confermato','parzialmente_arrivato','arrivato','annullato'];
const PURCHASE_ORDER_LABELS={bozza:'Bozza',inviato:'Inviato',confermato:'Confermato dal fornitore',parzialmente_arrivato:'Parzialmente arrivato',arrivato:'Arrivato',annullato:'Annullato'};
let selectedPurchaseOrderId=null;
let purchaseDraft=null;
const purchaseRound=v=>Math.round((Number(v)||0)*1000)/1000;
function purchaseOrders(){ return [...(state.supplier_orders||[])].sort((a,b)=>String(b.created_at||b.order_date||'').localeCompare(String(a.created_at||a.order_date||''))); }
function purchaseOrderItems(orderId){ return (state.supplier_order_items||[]).filter(i=>i.supplier_order_id===orderId); }
function purchaseOrderReceipts(orderId){ return (state.supplier_order_receipts||[]).filter(r=>r.supplier_order_id===orderId).sort((a,b)=>String(b.received_date||b.created_at||'').localeCompare(String(a.received_date||a.created_at||''))); }
function openPurchaseOrders(){ return purchaseOrders().filter(o=>['bozza','inviato','confermato','parzialmente_arrivato'].includes(o.status)); }
function purchaseOrderSupplier(order){ return supplierById(order?.supplier_id)||null; }
function purchaseOrderSupplierName(order){ return purchaseOrderSupplier(order)?.name||order?.supplier_name_snapshot||'Fornitore da assegnare'; }
function purchaseOrderTotals(order){
  const items=purchaseOrderItems(order.id);
  return {
    items,
    orderedQty:purchaseRound(items.reduce((a,i)=>a+Number(i.quantity_ordered||0),0)),
    receivedQty:purchaseRound(items.reduce((a,i)=>a+Number(i.quantity_received||0),0)),
    expectedTotal:purchaseRound(items.reduce((a,i)=>a+Number(i.quantity_ordered||0)*Number(i.unit_price_expected||0),0)),
    receivedTotal:purchaseRound(items.reduce((a,i)=>a+Number(i.quantity_received||0)*Number(i.unit_price_received??i.unit_price_expected??0),0))
  };
}
function ingredientAvailableQty(ingredientId){
  return purchaseRound(state.ingredient_lots.filter(l=>l.ingredient_id===ingredientId&&Number(l.quantity_available)>0&&(!l.expiry_date||l.expiry_date>=todayISO())&&!['blocked','recall'].includes(l.recall_status)).reduce((a,l)=>a+Number(l.quantity_available||0),0));
}
function ingredientPriceHistory(ingredientId){
  const ing=state.ingredients.find(i=>i.id===ingredientId);
  const receipts=(state.supplier_order_receipts||[]).filter(r=>r.ingredient_id===ingredientId&&r.unit_price!=null).map(r=>({date:r.received_date||String(r.created_at||'').slice(0,10),price:Number(r.unit_price),qty:Number(r.quantity_received||0),source:'Ordine fornitore',lot:r.supplier_lot_code||''}));
  const lots=state.ingredient_lots.filter(l=>l.ingredient_id===ingredientId&&l.unit_cost!=null).map(l=>({date:l.received_date||String(l.created_at||'').slice(0,10),price:Number(l.unit_cost),qty:Number(l.quantity_initial||0),source:'Lotto arrivato',lot:l.supplier_lot_code||''}));
  const rows=[...receipts,...lots].filter(r=>Number.isFinite(r.price)).sort((a,b)=>String(b.date).localeCompare(String(a.date)));
  if(!rows.length&&Number(ing?.unit_cost||0)>0) rows.push({date:'',price:Number(ing.unit_cost),qty:0,source:'Costo scheda ingrediente',lot:''});
  return rows;
}
function ingredientLastPrice(ingredientId){ return ingredientPriceHistory(ingredientId)[0]?.price??null; }
function purchaseCode(){
  const base='OF-'+todayISO().replaceAll('-','')+'-'; let n=1,code;
  do{ code=base+String(n++).padStart(3,'0'); }while((state.supplier_orders||[]).some(o=>o.code===code));
  return code;
}
async function savePurchaseOrder(order,items){
  if(!isAdmin()) throw new Error('Solo amministratore.');
  const cleanItems=items.filter(i=>i.ingredient_id&&Number(i.quantity_ordered)>0).map(i=>{
    const ing=state.ingredients.find(x=>x.id===i.ingredient_id);
    return {id:i.id||null,ingredient_id:i.ingredient_id,ingredient_name_snapshot:ing?.name||i.ingredient_name_snapshot||'Ingrediente',unit:ing?.unit||i.unit||'',quantity_ordered:purchaseRound(i.quantity_ordered),unit_price_expected:i.unit_price_expected===''||i.unit_price_expected==null?null:Number(i.unit_price_expected),notes:i.notes||null};
  });
  if(!cleanItems.length) throw new Error('Aggiungi almeno un ingrediente con quantità maggiore di zero.');
  for(const item of cleanItems){
    const old=item.id?(state.supplier_order_items||[]).find(i=>i.id===item.id):null;
    if(old&&item.quantity_ordered<Number(old.quantity_received||0)) throw new Error('La quantità ordinata non può essere inferiore a quella già arrivata per '+item.ingredient_name_snapshot+'.');
  }
  const supplier=supplierById(order.supplier_id);
  const payload={id:order.id||null,code:order.code||purchaseCode(),supplier_id:supplier?.id||null,supplier_name_snapshot:supplier?.name||order.supplier_name_snapshot||'Fornitore da assegnare',status:order.status||'bozza',order_date:order.order_date||todayISO(),expected_date:order.expected_date||null,notes:order.notes||null,source:order.source||'manuale'};
  if(HAS_SUPABASE&&!purchaseMigrationMissing){
    try{
      const data=await rpcOrFallback('save_supplier_order_admin',{p_id:payload.id,p_code:payload.code,p_supplier_id:payload.supplier_id,p_supplier_name:payload.supplier_name_snapshot,p_status:payload.status,p_order_date:payload.order_date,p_expected_date:payload.expected_date,p_notes:payload.notes,p_source:payload.source,p_items:cleanItems},async()=>{throw new Error('__fallback_purchase__');});
      await loadData();
      return state.supplier_orders.find(o=>o.id===(data?.id||data))||state.supplier_orders.find(o=>o.code===payload.code);
    }catch(e){ if(e.message!=='__fallback_purchase__'&&!/function|schema cache|PGRST202/i.test(e.message||'')) throw e; purchaseMigrationMissing=true; throw new Error('Esegui prima la migrazione 20261231_mrp_ordini_fornitori.sql per salvare gli ordini fornitori.'); }
  }
  if(HAS_SUPABASE&&purchaseMigrationMissing) throw new Error('Esegui prima la migrazione 20261231_mrp_ordini_fornitori.sql per salvare gli ordini fornitori.');
  let saved;
  if(payload.id) saved=await dbUpdate('supplier_orders',payload.id,{...payload,updated_at:new Date().toISOString()});
  else saved=await dbInsert('supplier_orders',{...payload,created_by:profile.id});
  const existing=purchaseOrderItems(saved.id), keep=new Set(cleanItems.map(i=>i.id).filter(Boolean));
  for(const old of existing) if(!keep.has(old.id)){
    if((state.supplier_order_receipts||[]).some(r=>r.supplier_order_item_id===old.id)) throw new Error('Non puoi rimuovere una riga già arrivata.');
    await dbDelete('supplier_order_items',old.id);
  }
  for(const item of cleanItems){
    if(item.id&&existing.some(i=>i.id===item.id)) await dbUpdate('supplier_order_items',item.id,{...item,supplier_order_id:saved.id,updated_at:new Date().toISOString()});
    else { const {id,...rest}=item; await dbInsert('supplier_order_items',{...rest,supplier_order_id:saved.id,quantity_received:0}); }
  }
  saveDemo(); return saved;
}
function purchaseMigrationNotice(){ return purchaseMigrationMissing?'<div class="notice error">Per salvare ricette sincronizzate e ordini fornitori esegui una volta la migrazione Supabase <strong>20261231_mrp_ordini_fornitori.sql</strong>.</div>':''; }
function viewPurchaseOrders(){
  if(!isAdmin()) return '<div class="card">Sezione riservata all’amministratore.</div>';
  const selected=selectedPurchaseOrderId?purchaseOrders().find(o=>o.id===selectedPurchaseOrderId):null;
  if(selected) return purchaseOrderDetail(selected);
  const q=String(filters.purchaseOrders||'').trim().toLowerCase(), status=filters.purchaseStatus||'tutti';
  const rows=purchaseOrders().filter(o=>(status==='tutti'||(status==='aperti'?['bozza','inviato','confermato','parzialmente_arrivato'].includes(o.status):o.status===status))&&(!q||JSON.stringify([o.code,purchaseOrderSupplierName(o),o.status,purchaseOrderItems(o.id).map(i=>i.ingredient_name_snapshot)]).toLowerCase().includes(q)));
  return `<section class="purchase-page"><div class="ingredients-hero"><div><h2>Ordini fornitori</h2><p>Ordini manuali, invio confermato, arrivi e storico prezzi.</p></div><div class="row"><button class="primary ingredients-add" onclick="purchaseOrderForm()">+ Nuovo ordine</button></div></div>
  ${purchaseMigrationNotice()}
  <div class="purchase-filters"><input type="search" placeholder="Cerca codice, fornitore o ingrediente…" value="${esc(filters.purchaseOrders||'')}" oninput="filters.purchaseOrders=this.value;render();restoreFocus(this)">
  <select aria-label="Stato ordine fornitore" onchange="filters.purchaseStatus=this.value;render()"><option value="tutti" ${status==='tutti'?'selected':''}>Tutti gli stati</option><option value="aperti" ${status==='aperti'?'selected':''}>Aperti da gestire</option>${PURCHASE_ORDER_STATUSES.map(s=>`<option value="${s}" ${status===s?'selected':''}>${PURCHASE_ORDER_LABELS[s]}</option>`).join('')}</select></div>
  ${rows.length?`<div class="purchase-grid">${rows.map(o=>{const t=purchaseOrderTotals(o);return `<article class="purchase-card"><div class="purchase-card-head"><div><h3>${esc(o.code)}</h3><p>${esc(purchaseOrderSupplierName(o))}</p></div><span class="pill ${o.status==='arrivato'?'green':o.status==='annullato'?'red':''}">${PURCHASE_ORDER_LABELS[o.status]||esc(o.status)}</span></div>
    <div class="purchase-metrics"><span>Data<strong>${fmtDate(o.order_date)}</strong></span><span>Arrivo previsto<strong>${o.expected_date?fmtDate(o.expected_date):'—'}</strong></span><span>Righe<strong>${t.items.length}</strong></span><span>Stima<strong>${euro(t.expectedTotal)}</strong></span></div>
    <p class="muted">${esc(t.items.map(i=>i.ingredient_name_snapshot+' '+fmtQty(i.quantity_ordered)+' '+(i.unit||'')).join(' · '))}</p>
    <div class="row"><button class="primary" onclick="openPurchaseOrder('${o.id}')">Apri</button>${['bozza','inviato','confermato'].includes(o.status)?`<button onclick="purchaseOrderForm('${o.id}')">Modifica</button>`:''}</div></article>`;}).join('')}</div>` :`<div class="card ingredient-empty"><h3>${status==='aperti'?'Nessun ordine fornitore aperto':'Nessun ordine fornitore'}</h3><p class="muted">${status==='aperti'?'Non ci sono bozze, ordini inviati o arrivi parziali da gestire.':'Crea un ordine fornitore manuale.'}</p><div class="row"><button class="primary" onclick="purchaseOrderForm()">Nuovo ordine manuale</button></div></div>`}
  </section>`;
}
function openPurchaseOrder(id){ selectedPurchaseOrderId=id; section='purchase-orders'; render(); window.scrollTo(0,0); }
function closePurchaseOrder(){ selectedPurchaseOrderId=null; render(); }
function purchaseOrderDetail(order){
  const t=purchaseOrderTotals(order), receipts=purchaseOrderReceipts(order.id), supplier=purchaseOrderSupplier(order);
  const canEdit=['bozza','inviato','confermato'].includes(order.status);
  const canReceive=['inviato','confermato','parzialmente_arrivato'].includes(order.status);
  return `<section class="purchase-page"><button onclick="closePurchaseOrder()">← Tutti gli ordini fornitori</button>
  <div class="ingredients-hero purchase-detail-hero"><div><span class="eyebrow">${esc(order.code)} · ${order.source==='mrp'?'ordine esistente':'manuale'}</span><h2>${esc(purchaseOrderSupplierName(order))}</h2><p>${PURCHASE_ORDER_LABELS[order.status]||esc(order.status)} · ordine ${fmtDate(order.order_date)}${order.expected_date?' · arrivo previsto '+fmtDate(order.expected_date):''}</p></div><span class="pill ${order.status==='arrivato'?'green':order.status==='annullato'?'red':''}">${PURCHASE_ORDER_LABELS[order.status]||esc(order.status)}</span></div>
  ${purchaseMigrationNotice()}
  <div class="grid"><div class="card"><span class="muted">Totale previsto</span><div class="kpi">${euro(t.expectedTotal)}</div></div><div class="card"><span class="muted">Arrivato registrato</span><div class="kpi">${euro(t.receivedTotal)}</div></div><div class="card"><span class="muted">Righe</span><div class="kpi">${t.items.length}</div></div></div>
  <div class="card purchase-actions"><h3>Invio e stato</h3><p class="muted">Nessun invio automatico: WhatsApp ed email si aprono solo dopo la tua conferma e puoi controllare il testo prima di inviarlo.</p><div class="row">
    <button class="primary" onclick="sendPurchaseOrder('${order.id}','whatsapp')" ${supplier&&(supplier.whatsapp||supplier.phone)?'':'disabled'}>WhatsApp</button>
    <button onclick="sendPurchaseOrder('${order.id}','email')" ${supplier?.email?'':'disabled'}>Email</button>
    <button onclick="printPurchaseOrder('${order.id}')">Stampa / PDF</button>
    ${order.status==='bozza'?`<button onclick="setPurchaseOrderStatus('${order.id}','inviato')">Segna inviato</button>`:''}
    ${order.status==='inviato'?`<button class="primary" onclick="setPurchaseOrderStatus('${order.id}','confermato')">Fornitore ha confermato</button>`:''}
    ${canEdit?`<button onclick="purchaseOrderForm('${order.id}')">Modifica</button>`:''}
    ${['bozza','inviato','confermato'].includes(order.status)&&!receipts.length?`<button class="danger" onclick="setPurchaseOrderStatus('${order.id}','annullato')">Annulla ordine</button>`:''}
    ${order.status==='bozza'&&!receipts.length?`<button class="danger" onclick="deletePurchaseOrder('${order.id}')">Elimina bozza</button>`:''}
  </div>${!supplier?'<p class="notice">Assegna un fornitore con telefono/email per usare WhatsApp o email.</p>':''}</div>
  <section class="section"><h2>Ordinato, arrivato e prezzi</h2><div class="purchase-items">${t.items.map(item=>{
    const remaining=purchaseRound(Math.max(0,Number(item.quantity_ordered||0)-Number(item.quantity_received||0)));
    const expected=item.unit_price_expected==null?null:Number(item.unit_price_expected), receivedPrice=item.unit_price_received==null?null:Number(item.unit_price_received);
    const variance=expected!=null&&receivedPrice!=null?purchaseRound(receivedPrice-expected):null;
    const history=item.ingredient_id?ingredientPriceHistory(item.ingredient_id).slice(0,5):[];
    return `<article class="purchase-item"><div class="purchase-item-head"><div><h3>${esc(item.ingredient_name_snapshot)}</h3><p>Ordinati <strong>${fmtQty(item.quantity_ordered)} ${esc(item.unit||'')}</strong> · arrivati <strong>${fmtQty(item.quantity_received||0)}</strong> · restano <strong>${fmtQty(remaining)}</strong></p></div>${canReceive&&remaining>0?`<button class="primary" onclick="receivePurchaseItem('${item.id}')">Registra arrivo</button>`:''}</div>
    <div class="purchase-metrics"><span>Prezzo previsto<strong>${expected==null?'—':euro(expected)}</strong></span><span>Prezzo arrivato<strong>${receivedPrice==null?'—':euro(receivedPrice)}</strong></span><span>Differenza<strong>${variance==null?'—':(variance>0?'+':'')+euro(variance)}</strong></span><span>Totale previsto<strong>${euro(Number(item.quantity_ordered||0)*(expected||0))}</strong></span></div>
    ${history.length?`<details class="purchase-details"><summary>Storico prezzi</summary>${table(['Data','Prezzo','Quantità','Fonte','Lotto'],history.map(h=>`<tr><td>${h.date?fmtDate(h.date):'—'}</td><td>${euro(h.price)}</td><td>${h.qty?fmtQty(h.qty)+' '+esc(item.unit||''):'—'}</td><td>${esc(h.source)}</td><td>${esc(h.lot||'—')}</td></tr>`))}</details>`:''}
    </article>`;}).join('')}</div></section>
  <section class="section"><h2>Arrivi registrati</h2>${receipts.length?table(['Data','Ingrediente','Quantità','Prezzo','Lotto','Scadenza'],receipts.map(r=>`<tr><td>${fmtDate(r.received_date)}</td><td>${esc(r.ingredient_name_snapshot)}</td><td>${fmtQty(r.quantity_received)} ${esc(r.unit||'')}</td><td>${r.unit_price==null?'—':euro(r.unit_price)}</td><td>${esc(r.supplier_lot_code||'—')}</td><td>${r.expiry_date?fmtDate(r.expiry_date):'—'}</td></tr>`)):'<div class="empty">Nessun arrivo registrato.</div>'}</section>
  ${order.notes?`<div class="card"><h3>Note</h3><p>${esc(order.notes)}</p></div>`:''}
  </section>`;
}
function purchaseOrderText(order){
  const t=purchaseOrderTotals(order);
  return `Buongiorno, sono Massimo di Menja i Mut — Pizza Lab (Alghero).\nVorrei ordinare:\n${t.items.map(i=>`• ${i.ingredient_name_snapshot}: ${fmtQty(i.quantity_ordered)} ${i.unit||''}${i.unit_price_expected!=null?' · prezzo atteso '+euro(i.unit_price_expected)+'/'+(i.unit||'unità'):''}`).join('\n')}\n${order.expected_date?'Arrivo desiderato: '+fmtDate(order.expected_date)+'\n':''}Riferimento ordine: ${order.code}\nPotete confermarmi disponibilità, prezzo totale e data di consegna? Grazie.`;
}
async function sendPurchaseOrder(id,channel){
  const order=purchaseOrders().find(o=>o.id===id); if(!order) return;
  const supplier=purchaseOrderSupplier(order), text=purchaseOrderText(order);
  let url='';
  if(channel==='whatsapp'){ const phone=phoneDigits(supplier?.whatsapp||supplier?.phone); if(!phone) return toast('Telefono WhatsApp fornitore mancante.'); url='https://wa.me/'+phone+'?text='+encodeURIComponent(text); }
  else { if(!supplier?.email) return toast('Email fornitore mancante.'); url='mailto:'+String(supplier.email).trim()+'?subject='+encodeURIComponent('Ordine Menja i Mut '+order.code)+'&body='+encodeURIComponent(text); }
  if(!confirm(`Aprire ${channel==='whatsapp'?'WhatsApp':'email'} con questo ordine per ${purchaseOrderSupplierName(order)}?\n\n${text}\n\nDovrai premere tu Invia nell’app del fornitore.`)) return;
  window.open(url,'_blank','noopener');
  if(order.status==='bozza'){
    try{ await setPurchaseOrderStatus(id,'inviato',false); toast('Ordine segnato come inviato. Controlla di aver premuto Invia.'); }
    catch(e){ toast(friendlyError(e)); }
  }
}
function printPurchaseOrder(id){
  const order=purchaseOrders().find(o=>o.id===id); if(!order) return;
  const t=purchaseOrderTotals(order);
  printDocument('Ordine fornitore '+order.code,`<h2>Ordine fornitore ${esc(order.code)}</h2><p><strong>Fornitore:</strong> ${esc(purchaseOrderSupplierName(order))}<br><strong>Data:</strong> ${fmtDate(order.order_date)}<br><strong>Arrivo desiderato:</strong> ${order.expected_date?fmtDate(order.expected_date):'da confermare'}<br><strong>Stato:</strong> ${esc(PURCHASE_ORDER_LABELS[order.status]||order.status)}</p><table><tr><th>Ingrediente</th><th>Quantità</th><th>Prezzo atteso</th><th>Totale</th></tr>${t.items.map(i=>`<tr><td>${esc(i.ingredient_name_snapshot)}</td><td>${fmtQty(i.quantity_ordered)} ${esc(i.unit||'')}</td><td>${i.unit_price_expected==null?'da confermare':euro(i.unit_price_expected)}</td><td>${euro(Number(i.quantity_ordered||0)*Number(i.unit_price_expected||0))}</td></tr>`).join('')}</table><p>Totale stimato <span class="big">${euro(t.expectedTotal)}</span></p><p>${esc(order.notes||'')}</p>`);
}
async function setPurchaseOrderStatus(id,status,rerender=true){
  const order=purchaseOrders().find(o=>o.id===id); if(!order) return;
  if(status==='annullato'&&!confirm('Annullare questo ordine fornitore?')) return;
  const patch={status,updated_at:new Date().toISOString()};
  if(status==='inviato') patch.sent_at=new Date().toISOString();
  if(status==='confermato') patch.confirmed_at=new Date().toISOString();
  if(status==='annullato') patch.cancelled_at=new Date().toISOString();
  if(HAS_SUPABASE&&purchaseMigrationMissing) throw new Error('Esegui prima la migrazione ordini fornitori.');
  await dbUpdate('supplier_orders',id,patch);
  if(HAS_SUPABASE) await loadData(); else saveDemo();
  if(rerender){ toast('Stato ordine aggiornato: '+PURCHASE_ORDER_LABELS[status]+'.'); render(); }
}
async function deletePurchaseOrder(id){
  const order=purchaseOrders().find(o=>o.id===id); if(!order||order.status!=='bozza') return;
  if(!confirm('Eliminare definitivamente questa bozza ordine fornitore?')) return;
  try{
    for(const item of purchaseOrderItems(id)) await dbDelete('supplier_order_items',item.id);
    await dbDelete('supplier_orders',id); selectedPurchaseOrderId=null; toast('Bozza eliminata.'); render();
  }catch(e){ toast(friendlyError(e)); }
}
function purchaseOrderForm(id=null){
  if(!isAdmin()) return toast('Solo amministratore.');
  const order=id?purchaseOrders().find(o=>o.id===id):null;
  purchaseDraft=order?{id:order.id,code:order.code,supplier_id:order.supplier_id||'',supplier_name_snapshot:order.supplier_name_snapshot,status:order.status,order_date:order.order_date,expected_date:order.expected_date||'',notes:order.notes||'',source:order.source,items:purchaseOrderItems(order.id).map(i=>({...i}))}
    :{id:null,code:purchaseCode(),supplier_id:'',supplier_name_snapshot:'',status:'bozza',order_date:todayISO(),expected_date:'',notes:'',source:'manuale',items:[{ingredient_id:state.ingredients.find(i=>i.active!==false)?.id||'',quantity_ordered:'',unit_price_expected:''}]};
  renderPurchaseDraft();
}
function purchaseDraftSyncFromDom(){
  const form=$('#purchaseOrderForm'); if(!form||!purchaseDraft) return;
  const f=Object.fromEntries(new FormData(form));
  purchaseDraft={...purchaseDraft,supplier_id:f.supplier_id||'',order_date:f.order_date||todayISO(),expected_date:f.expected_date||'',notes:f.notes||''};
  purchaseDraft.items=purchaseDraft.items.map((item,i)=>({...item,ingredient_id:f['ingredient_'+i]||item.ingredient_id,quantity_ordered:f['quantity_'+i]??item.quantity_ordered,unit_price_expected:f['price_'+i]??item.unit_price_expected}));
}
function renderPurchaseDraft(){
  const d=purchaseDraft; if(!d) return;
  const ingredients=state.ingredients.filter(i=>i.active!==false);
  openModal(d.id?'Modifica ordine fornitore':'Nuovo ordine fornitore',`<form id="purchaseOrderForm" class="simple-form">
    <p class="simple-form-intro">Bozza modificabile. L’invio a WhatsApp/email avviene solo dalla scheda ordine, dopo conferma.</p>
    <label>Fornitore<select name="supplier_id"><option value="">Fornitore da assegnare</option>${sortedSuppliers().map(s=>`<option value="${esc(s.id)}" ${d.supplier_id===s.id?'selected':''}>${esc(s.name)}${s.active===false?' (non attivo)':''}</option>`).join('')}</select></label>
    <div class="form-grid"><label>Data ordine<input name="order_date" type="date" value="${esc(d.order_date||todayISO())}" required></label><label>Arrivo desiderato<input name="expected_date" type="date" value="${esc(d.expected_date||'')}"></label></div>
    <div class="purchase-draft-items">${d.items.map((item,i)=>{
      const ing=state.ingredients.find(x=>x.id===item.ingredient_id);
      const received=Number(item.quantity_received||0);
      return `<div class="purchase-draft-item"><label>Ingrediente<select name="ingredient_${i}" onchange="purchaseDraftIngredient(${i},this.value)">${ingredients.map(x=>`<option value="${esc(x.id)}" ${item.ingredient_id===x.id?'selected':''}>${esc(x.name)} (${esc(x.unit||'')})</option>`).join('')}</select></label>
      <label>Quantità ${esc(ing?.unit||'')}<input name="quantity_${i}" type="number" step="0.001" min="0.001" required value="${esc(item.quantity_ordered)}"></label>
      <label>Prezzo atteso €/${esc(ing?.unit||'unità')}<input name="price_${i}" type="number" step="0.0001" min="0" value="${esc(item.unit_price_expected??'')}"></label>
      ${received?`<p class="muted">Già arrivati ${fmtQty(received)} ${esc(item.unit||'')}: la riga non può essere rimossa.</p>`:`<button type="button" class="danger small" onclick="purchaseDraftRemove(${i})">Rimuovi riga</button>`}</div>`;
    }).join('')}</div>
    <button type="button" onclick="purchaseDraftAdd()">+ Aggiungi ingrediente</button>
    <label>Note<textarea name="notes" rows="3">${esc(d.notes||'')}</textarea></label>
    <div class="form-actions"><button class="primary">Salva bozza</button><button type="button" onclick="closeModal()">Annulla</button></div></form>`);
  $('#purchaseOrderForm').onsubmit=async e=>{
    e.preventDefault(); purchaseDraftSyncFromDom();
    try{
      const supplier=supplierById(purchaseDraft.supplier_id);
      const saved=await savePurchaseOrder({...purchaseDraft,supplier_name_snapshot:supplier?.name||purchaseDraft.supplier_name_snapshot||'Fornitore da assegnare'},purchaseDraft.items);
      closeModal(); selectedPurchaseOrderId=saved?.id||purchaseDraft.id; section='purchase-orders'; toast('Ordine fornitore salvato.'); render();
    }catch(err){ toast(friendlyError(err)); }
  };
}
function purchaseDraftAdd(){ purchaseDraftSyncFromDom(); purchaseDraft.items.push({ingredient_id:state.ingredients.find(i=>i.active!==false)?.id||'',quantity_ordered:'',unit_price_expected:''}); renderPurchaseDraft(); }
function purchaseDraftRemove(index){ purchaseDraftSyncFromDom(); if(purchaseDraft.items.length<=1) return toast('Serve almeno una riga.'); purchaseDraft.items.splice(index,1); renderPurchaseDraft(); }
function purchaseDraftIngredient(index,ingredientId){
  purchaseDraftSyncFromDom();
  const item=purchaseDraft.items[index], ing=state.ingredients.find(i=>i.id===ingredientId);
  item.ingredient_id=ingredientId;
  if(item.unit_price_expected===''||item.unit_price_expected==null) item.unit_price_expected=ingredientLastPrice(ingredientId)??'';
  if(ing&&!purchaseDraft.supplier_id){ const s=ingredientSupplier(ing); if(s) purchaseDraft.supplier_id=s.id; }
  renderPurchaseDraft();
}
function receivePurchaseItem(itemId){
  const item=(state.supplier_order_items||[]).find(i=>i.id===itemId); if(!item) return;
  const order=purchaseOrders().find(o=>o.id===item.supplier_order_id); if(!order) return;
  const remaining=purchaseRound(Math.max(0,Number(item.quantity_ordered||0)-Number(item.quantity_received||0)));
  arrivedIngredientForm(item.ingredient_id,{purchaseOrderId:order.id,purchaseOrderItemId:item.id,quantity:remaining,unitPrice:item.unit_price_expected,supplierId:order.supplier_id,supplierName:purchaseOrderSupplierName(order),orderCode:order.code});
}

/* ---------- Modali e form ---------- */
function openModal(title,html,options={}){
  closeModal();
  lastFocusedElement=document.activeElement;
  document.body.classList.add('modal-open');
  document.body.insertAdjacentHTML('beforeend',`<div class="modal-backdrop" id="modalBackdrop"><section class="modal ${esc(options.modalClass||'')}" role="dialog" aria-modal="true" aria-label="${esc(title)}"><div class="row between"><h2>${esc(title)}</h2><button aria-label="Chiudi" onclick="closeModal()">✕</button></div>${html}</section></div>`);
  enhanceResponsiveTables(document.getElementById('modalBackdrop'));
  bindDatePickers(document.getElementById('modalBackdrop'));
  const modal=$('.modal');
  const focusables=()=>[...modal.querySelectorAll('button:not([disabled]),input:not([disabled]),select:not([disabled]),textarea:not([disabled]),a[href],[tabindex]:not([tabindex="-1"])')].filter(el=>el.offsetParent!==null);
  (modal.querySelector('input,select,textarea')||focusables()[0])?.focus({preventScroll:true});
  $('#modalBackdrop').addEventListener('click',e=>{if(e.target.id==='modalBackdrop')closeModal();});
  document.onkeydown=e=>{
    if(e.key==='Escape') closeModal();
    if(e.key==='Tab'){
      const items=focusables(); if(!items.length) return;
      const first=items[0], last=items[items.length-1];
      if(e.shiftKey&&document.activeElement===first){e.preventDefault();last.focus();}
      else if(!e.shiftKey&&document.activeElement===last){e.preventDefault();first.focus();}
    }
  };
}
function closeModal(){
  rememberMoreMenuScroll();
  const existed=Boolean($('#modalBackdrop'));
  $('#modalBackdrop')?.remove();
  document.body.classList.remove('modal-open');
  document.onkeydown=null;
  if(existed&&lastFocusedElement?.isConnected) lastFocusedElement.focus?.({preventScroll:true});
  lastFocusedElement=null;
}
function genericForm(title,fields,initial,onSubmit){
  openModal(title,`<form id="genericForm" class="form-grid">${fields.map(f=>{
    if(f.type==='note') return `<div class="notice full">${f.html||esc(f.label||'')}</div>`;
    const v=initial?.[f.name]??f.value??'';
    if(f.type==='select') return `<label class="${f.full?'full':''}">${esc(f.label)}<select name="${f.name}" ${f.required?'required':''}>${f.options.map(o=>`<option value="${esc(o.value)}" ${String(o.value)===String(v)?'selected':''}>${esc(o.label)}</option>`).join('')}</select></label>`;
    if(f.type==='textarea') return `<label class="full">${esc(f.label)}<textarea name="${f.name}" rows="3">${esc(v)}</textarea></label>`;
    if(f.type==='date') return datePickerField({name:f.name,label:f.label,value:v,min:f.min||'',max:f.max||'',required:!!f.required,full:!!f.full,hint:'sceglila dal calendario, senza scriverla'});
    return `<label class="${f.full?'full':''}">${esc(f.label)}<input name="${f.name}" type="${f.type||'text'}" value="${esc(v)}" ${f.required?'required':''} ${f.step?`step="${f.step}"`:''} ${f.min!==undefined?`min="${f.min}"`:''}></label>`;
  }).join('')}<div class="full row"><button class="primary">Salva</button><button type="button" onclick="closeModal()">Annulla</button></div></form>`);
  $('#genericForm').onsubmit=async e=>{
    e.preventDefault();
    const submit=e.target.querySelector('button.primary');
    if(submit?.disabled) return;
    const original=submit?.textContent;
    if(submit){submit.disabled=true;submit.textContent='Salvataggio…';}
    const raw=Object.fromEntries(new FormData(e.target));
    fields.forEach(f=>{ if(f.type==='number') raw[f.name]=raw[f.name]===''?null:Number(raw[f.name]); });
    try{ await onSubmit(raw); closeModal(); render(); }
    catch(err){toast(friendlyError(err)); if(submit){submit.disabled=false;submit.textContent=original;}}
  };
}
function customerForm(id){
  const c=state.customers.find(x=>x.id===id);
  genericForm(c?'Modifica cliente':'Nuovo cliente',[
    {name:'name',label:'Nome / ragione sociale',required:true,full:true},{name:'type',label:'Tipo',type:'select',options:[{value:'azienda',label:'Azienda'},{value:'privato',label:'Privato'}]},
    {name:'contact_name',label:'Referente'},{name:'phone',label:'Telefono'},{name:'email',label:'Email',type:'email'},{name:'birth_date',label:'Data di nascita (solo privati · Menja Club)',type:'date'},
    {name:'delivery_address',label:'Indirizzo consegna',full:true},{name:'vat_number',label:'P. IVA'},{name:'fiscal_code',label:'Codice fiscale'},
    {name:'sdi_code',label:'Codice SDI'},{name:'pec',label:'PEC'},{name:'payment_terms',label:'Condizioni pagamento'},{name:'delivery_days',label:'Giorni consegna'},
    {name:'notes',label:'Note',type:'textarea'}
  ],c,async v=>{ if(v.type!=='privato') v.birth_date=null; if(v.birth_date&&v.birth_date>todayISO()) throw new Error('Data di nascita non valida.'); try{ if(c) await dbUpdate('customers',id,v); else await dbInsert('customers',{...v,active:true}); }catch(e){ if(!/birth_date|column/i.test(e.message||'')) throw e; const {birth_date,...rest}=v; if(c) await dbUpdate('customers',id,rest); else await dbInsert('customers',{...rest,active:true}); toast('Cliente salvato. Esegui la migrazione Menja Club per salvare la data di nascita.'); return; } toast('Cliente salvato.'); });
}
function productForm(id){
  const p=state.products.find(x=>x.id===id);
  genericForm(p?'Modifica prodotto':'Nuovo prodotto',[
    {type:'note',html:'<strong>Classica:</strong> prezzo sempre fissato a <strong>3,00 € + IVA aziende</strong> e <strong>3,50 € privati</strong>, anche se modifichi i campi prezzo. Per gli altri prodotti i prezzi devono essere maggiori di zero.'},
    {name:'name',label:'Nome',required:true,full:true},{name:'sku',label:'SKU'},{name:'format',label:'Formato'},
    {name:'weight_g',label:'Peso g',type:'number'},{name:'price_business',label:'Prezzo aziende + IVA',type:'number',step:'0.01',value:3},
    {name:'price_private',label:'Prezzo privati',type:'number',step:'0.01',value:3.5},{name:'vat_rate',label:'IVA %',type:'number',step:'0.01',value:10},
    {name:'shelf_life_days',label:'Shelf life giorni',type:'number',value:40},{name:'unit_cost',label:'Costo produzione per base €',type:'number',step:'0.0001',value:0},{name:'packaging_cost',label:'Packaging/assorbitore €',type:'number',step:'0.0001',value:0},{name:'allergens',label:'Allergeni',full:true},{name:'active',label:'Stato prodotto',type:'select',value:'true',options:[{value:'true',label:'Attivo'},{value:'false',label:'Non attivo'}]}
  ],p?{...p,active:String(p.active!==false)}:null,async v=>{ v={...v,active:v.active!=='false'}; if(isClassicProduct({...p,...v})){v.price_business=3;v.price_private=3.5;} else if(!(Number(v.price_business)>0)||!(Number(v.price_private)>0)) throw new Error('Per un prodotto non Classica inserisci prezzi aziende e privati maggiori di zero.'); if(Number(v.unit_cost||0)<0||Number(v.packaging_cost||0)<0) throw new Error('I costi prodotto non possono essere negativi.'); try{ if(p) await dbUpdate('products',id,v); else await dbInsert('products',v); }catch(e){ if(!/unit_cost|packaging_cost|column/i.test(e.message)) throw e; const {unit_cost,packaging_cost,...rest}=v; if(p) await dbUpdate('products',id,rest); else await dbInsert('products',{...rest,active:true}); toast('Prodotto salvato. Esegui la migrazione Supabase per salvare anche i costi.'); return; } toast('Prodotto salvato.'); });
}
async function saveProduction(id,v){
  const current=id?state.productions.find(x=>x.id===id):null;
  if(id&&HAS_SUPABASE){
    await rpcOrFallback('update_production_admin',{
      p_id:id,p_product_id:v.product_id||null,p_planned_quantity:v.planned_quantity,
      p_produced_quantity:v.produced_quantity,p_waste_quantity:v.waste_quantity,
      p_production_date:v.production_date,p_responsible:v.responsible||'',p_status:v.status,p_notes:v.notes||''
    },async()=>{
      await dbUpdate('productions',id,v);
      await syncProductionLotLocal({...current,...v,id});
    });
    await loadData(); return id;
  }
  if(id){
    await dbUpdate('productions',id,v);
    await syncProductionLotLocal({...current,...v,id});
    saveDemo(); return id;
  }
  const prod=await dbInsert('productions',v);
  if(!HAS_SUPABASE){
    const product=state.products.find(p=>p.id===v.product_id);
    let seq=1, code;
    do{ code=`L-${v.production_date.replaceAll('-','')}-${String(seq++).padStart(3,'0')}`; }while(state.lots.some(l=>l.code===code));
    await dbInsert('lots',{code,product_id:v.product_id,production_id:prod.id,production_date:v.production_date,expiry_date:addDaysISO(v.production_date,Number(product?.shelf_life_days||40)),quantity_initial:v.status==='completata'?v.produced_quantity:v.planned_quantity,quantity_available:v.status==='completata'?v.produced_quantity:0,status:v.status==='completata'?(v.produced_quantity>0?'in_magazzino':'esaurito'):'da_produrre'});
  }else { await loadData(); if(v.status==='completata') await saveProduction(prod.id,v); }
  return prod.id;
}
async function syncProductionLotLocal(p){
  let lot=state.lots.find(l=>l.production_id===p.id);
  const product=state.products.find(x=>x.id===p.product_id);
  const expiry=addDaysISO(p.production_date,Number(product?.shelf_life_days||40));
  if(!lot){
    let seq=1, code;
    do{ code=`L-${p.production_date.replaceAll('-','')}-${String(seq++).padStart(3,'0')}`; }while(state.lots.some(l=>l.code===code));
    lot=await dbInsert('lots',{code,product_id:p.product_id,production_id:p.id,production_date:p.production_date,expiry_date:expiry,quantity_initial:0,quantity_available:0,status:'da_produrre'});
  }
  const allocated=state.lot_allocations.filter(a=>a.lot_id===lot.id).reduce((a,x)=>a+Number(x.quantity||0),0);
  const completed=p.status==='completata';
  const initial=completed?Number(p.produced_quantity||0):Math.max(Number(p.planned_quantity||0),allocated);
  const available=completed?Math.max(initial-allocated,0):0;
  await dbUpdate('lots',lot.id,{product_id:p.product_id,production_date:p.production_date,expiry_date:expiry,quantity_initial:initial,quantity_available:available,status:!completed?'da_produrre':available>0?'in_magazzino':'esaurito'});
  for(const a of state.lot_allocations.filter(a=>a.lot_id===lot.id)){
    try{ await dbUpdate('lot_allocations',a.id,{lot_code_snapshot:lot.code,product_id_snapshot:p.product_id,product_name_snapshot:productName(p.product_id),production_id_snapshot:p.id,production_date_snapshot:p.production_date,expiry_date_snapshot:expiry}); }catch{}
  }
}
function productionForm(id=null){
  if(!isAdmin()) return toast('Solo amministratore.');
  const p=id?state.productions.find(x=>x.id===id):null;
  if(p){
    const lotSelections={};
    for(const u of state.production_ingredient_usages.filter(u=>u.production_id===p.id&&u.ingredient_lot_id)){
      const lot=state.ingredient_lots.find(l=>l.id===u.ingredient_lot_id); if(!lot)continue;
      const sel=lotSelections[lot.ingredient_id]||(lotSelections[lot.ingredient_id]={mode:'manual',picks:{},open:false});
      const cur=sel.picks[lot.id]||{used:0,lost:0,reason:''};
      cur.used=prodRound(cur.used+Number(u.quantity_used||0));
      cur.lost=prodRound(cur.lost+Number(u.quantity_lost||0));
      if(u.loss_reason) cur.reason=[cur.reason,u.loss_reason].filter(Boolean).join('; ');
      sel.picks[lot.id]=cur;
    }
    let ingredientSelection;
    if(Array.isArray(p.selected_ingredients)){
      ingredientSelection={};
      const recipeIds=new Set(prodRecipe(p.product_id).map(r=>r.ing.id));
      for(const r of prodRecipe(p.product_id)) ingredientSelection[r.ing.id]={selected:false,per:r.per,extra:false};
      for(const item of p.selected_ingredients){ if(item?.ingredient_id) ingredientSelection[item.ingredient_id]={selected:true,per:Number(item.quantity_per_base)||0,extra:!!item.extra||!recipeIds.has(item.ingredient_id)}; }
    }else if(Object.keys(lotSelections).length){
      // Produzioni vecchie senza selezione salvata: selezionati solo gli ingredienti già scaricati.
      ingredientSelection={};
      for(const r of prodRecipe(p.product_id)) ingredientSelection[r.ing.id]={selected:false,per:r.per,extra:false};
      for(const ingId of Object.keys(lotSelections)) ingredientSelection[ingId]={selected:true,per:prodRecipe(p.product_id).find(r=>r.ing.id===ingId)?.per||0,extra:!prodRecipe(p.product_id).some(r=>r.ing.id===ingId)};
    }else ingredientSelection=prodSelectionInit(p.product_id);
    const savedDough=p.dough_calculation?{enabled:p.dough_calculation.enabled!==false,...(p.dough_calculation.params||{}),blend:p.dough_calculation.blend||{},roles:p.dough_calculation.roles||{},roleSelected:p.dough_calculation.roleSelected||{}}:doughSavedSettings(p.product_id);
    prodDraft={id:p.id,product_id:p.product_id,qty:p.planned_quantity,waste:p.waste_quantity||0,date:p.production_date,responsible:p.responsible||'',notes:p.notes||'',phase:null,phases:{},consume:true,selectionExplicit:Array.isArray(p.selected_ingredients)||Object.keys(lotSelections).length>0,ui:{s1:true,s2:false,s3:true,s4:false,unused:false},lotSelections,ingredientSelection,dough:doughInit(p.product_id,savedDough)};
  }
  else prodDraft=null;
  go('production'); window.scrollTo({top:0,behavior:'smooth'});
}
async function saveIngredient(id,v){
  const current=id?state.ingredients.find(x=>x.id===id):null;
  const supplierId=v.supplier_id===undefined?(current?.supplier_id||null):v.supplier_id;
  const linkedSupplier=supplierById(supplierId);
  const row={...v,supplier_id:supplierId,supplier:linkedSupplier?.name||v.supplier||null};
  if(id&&HAS_SUPABASE){
    try{
      await rpcOrFallback('update_ingredient_admin',{p_id:id,p_name:row.name,p_supplier:row.supplier||null,p_unit:row.unit,p_unit_cost:row.unit_cost??0,p_min_stock:row.min_stock??0,p_notes:row.notes||null},async()=>{
        const {supplier_id,...fallbackRow}=row;
        await dbUpdate('ingredients',id,fallbackRow);
      });
      try{ await dbUpdate('ingredients',id,{supplier_id:supplierId,supplier:row.supplier}); }
      catch(e){
        if(!/supplier_id|column|schema cache/i.test(e.message||'')) throw e;
        suppliersMigrationMissing=true;
        toast('Ingrediente salvato. Esegui la migrazione fornitori per salvare il collegamento.');
      }
      await loadData(); return;
    }catch(e){
      if(!/notes|column/i.test(e.message||'')) throw e;
      const {notes,...rest}=row;
      try{ await dbUpdate('ingredients',id,rest); }
      catch(e2){
        if(!/supplier_id|column|schema cache/i.test(e2.message||'')) throw e2;
        const {supplier_id,...withoutSupplierId}=rest;
        await dbUpdate('ingredients',id,withoutSupplierId);
        suppliersMigrationMissing=true;
      }
      toast('Ingrediente salvato. Esegui le migrazioni ingredienti/fornitori per salvare tutti i collegamenti.'); return;
    }
  }
  if(id) await dbUpdate('ingredients',id,row);
  else {
    try{ await dbInsert('ingredients',{...row,active:true}); }
    catch(e){
      if(!/notes|supplier_id|column|schema cache/i.test(e.message||'')) throw e;
      const {notes,supplier_id,...rest}=row;
      await dbInsert('ingredients',{...rest,active:true});
      if(/supplier_id/i.test(e.message||'')) suppliersMigrationMissing=true;
      toast('Ingrediente salvato. Esegui le migrazioni ingredienti/fornitori per salvare tutti i collegamenti.');
    }
  }
}
function normalizeSupplierName(value){ return String(value||'').trim().replace(/\s+/g,' ').toLocaleLowerCase('it'); }
function supplierById(id){ return (state.suppliers||[]).find(s=>s.id===id)||null; }
function supplierByName(name){ const n=normalizeSupplierName(name); return n?(state.suppliers||[]).find(s=>normalizeSupplierName(s.name)===n)||null:null; }
function ingredientSupplier(ingredient){ return supplierById(ingredient?.supplier_id)||supplierByName(ingredient?.supplier); }
function ingredientSupplierName(ingredient){ return ingredientSupplier(ingredient)?.name||String(ingredient?.supplier||'').trim()||''; }
function sortedSuppliers(){ return [...(state.suppliers||[])].sort((a,b)=>(a.active===false)-(b.active===false)||String(a.name||'').localeCompare(String(b.name||''),'it',{sensitivity:'base'})); }
function supplierIngredients(supplier){
  if(!supplier) return [];
  return state.ingredients.filter(i=>i.supplier_id===supplier.id||(!i.supplier_id&&normalizeSupplierName(i.supplier)===normalizeSupplierName(supplier.name)));
}
function supplierStats(supplier){
  const ingredients=supplierIngredients(supplier);
  const ingredientIds=new Set(ingredients.map(i=>i.id));
  const lots=state.ingredient_lots.filter(l=>ingredientIds.has(l.ingredient_id))
    .sort((a,b)=>String(b.received_date||b.created_at||'').localeCompare(String(a.received_date||a.created_at||'')));
  const spend=lots.reduce((sum,l)=>{
    const ingredient=ingredients.find(i=>i.id===l.ingredient_id);
    const unitCost=l.unit_cost??ingredient?.unit_cost;
    return unitCost==null?sum:sum+Number(l.quantity_initial||0)*Number(unitCost||0);
  },0);
  const quantities={};
  lots.forEach(l=>{
    const ingredient=ingredients.find(i=>i.id===l.ingredient_id);
    const unit=ingredient?.unit||'unità';
    quantities[unit]=(quantities[unit]||0)+Number(l.quantity_initial||0);
  });
  return {ingredients,lots,spend,quantities,lastLot:lots[0]||null};
}
function supplierAddress(supplier){
  return [supplier?.address,[supplier?.postal_code,supplier?.city,supplier?.province?`(${supplier.province})`:''].filter(Boolean).join(' ')].filter(Boolean).join(', ');
}
function phoneDigits(value){
  let digits=String(value||'').replace(/\D/g,'');
  if(digits.startsWith('00')) digits=digits.slice(2);
  if(digits.length===10&&digits.startsWith('3')) digits='39'+digits;
  return digits;
}
function supplierWebsiteUrl(value){
  const raw=String(value||'').trim();
  if(!raw) return '';
  if(/^https?:\/\//i.test(raw)) return raw;
  return 'https://'+raw.replace(/^\/+/,'');
}
function maskedIban(value){
  const iban=String(value||'').replace(/\s+/g,'').toUpperCase();
  if(!iban) return '';
  return iban.length<=8?'••••':`${iban.slice(0,4)} •••• •••• •••• ${iban.slice(-4)}`;
}
function revealSupplierIban(id,button){
  const supplier=supplierById(id); if(!supplier?.iban) return;
  const showing=button.dataset.showing==='1';
  button.previousElementSibling.textContent=showing?maskedIban(supplier.iban):String(supplier.iban).replace(/(.{4})/g,'$1 ').trim();
  button.textContent=showing?'Mostra':'Nascondi';
  button.dataset.showing=showing?'0':'1';
}
function supplierContactActions(supplier,compact=false){
  if(!supplier) return '';
  const phone=String(supplier.phone||'').trim();
  const whatsapp=phoneDigits(supplier.whatsapp||supplier.phone);
  const email=String(supplier.email||'').trim();
  const address=supplierAddress(supplier);
  const actions=[];
  if(phone) actions.push(`<a href="tel:${esc(phone.replace(/[^+\d]/g,''))}">Chiama</a>`);
  if(whatsapp) actions.push(`<a href="https://wa.me/${esc(whatsapp)}" target="_blank" rel="noopener noreferrer">WhatsApp</a>`);
  if(email) actions.push(`<a href="mailto:${esc(email)}">Email</a>`);
  if(address) actions.push(`<a href="https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(address)}" target="_blank" rel="noopener noreferrer">Mappa</a>`);
  return actions.length?`<div class="supplier-contact-actions${compact?' compact':''}">${actions.join('')}</div>`:'';
}
function viewSuppliers(){
  if(!isAdmin()) return '<div class="card">Sezione riservata all’amministratore.</div>';
  const q=String(filters.suppliers||'').trim().toLocaleLowerCase('it');
  const all=sortedSuppliers();
  const rows=all.filter(s=>!q||[s.name,s.contact_name,s.phone,s.whatsapp,s.email,s.city,s.province,s.vat_number,s.fiscal_code,...supplierIngredients(s).map(i=>i.name)].join(' ').toLocaleLowerCase('it').includes(q));
  const cards=rows.map(s=>{
    const stats=supplierStats(s);
    const place=[s.city,s.province].filter(Boolean).join(' · ');
    return `<article class="supplier-card">
      <div class="supplier-card-head"><div><h3>${esc(s.name)}</h3>${s.contact_name?`<p>${esc(s.contact_name)}</p>`:''}${place?`<p>${esc(place)}</p>`:''}</div><span class="pill ${s.active===false?'red':'green'}">${s.active===false?'Non attivo':'Attivo'}</span></div>
      <div class="supplier-metrics">
        <div><span>Ingredienti</span><strong>${stats.ingredients.length}</strong></div>
        <div><span>Lotti ricevuti</span><strong>${stats.lots.length}</strong></div>
        <div><span>Spesa registrata</span><strong>${stats.lots.length?euro(stats.spend):'—'}</strong></div>
      </div>
      ${stats.ingredients.length?`<p class="supplier-ingredient-names">${esc(stats.ingredients.map(i=>i.name).join(' · '))}</p>`:''}
      ${supplierContactActions(s,true)}
      <div class="supplier-actions">
        <button class="primary" onclick="supplierDetail('${s.id}')">Scheda</button>
        <button onclick="supplierForm('${s.id}')">Modifica</button>
        <button class="danger" onclick="deleteSupplier('${s.id}')">Elimina</button>
      </div>
    </article>`;
  }).join('');
  return `<section class="suppliers-page">
    <div class="ingredients-hero"><div><h2>Fornitori</h2><p>${all.length?`${all.length} fornitori · contatti, dati fiscali e ingredienti collegati`:'Registra chi ti fornisce ingredienti e materiali.'}</p></div>
    <button class="primary ingredients-add" onclick="supplierForm()">+ Nuovo fornitore</button></div>
    ${suppliersMigrationMissing?'<div class="notice error">Per salvare i fornitori esegui una volta la migrazione Supabase <strong>20261227_fornitori.sql</strong>. I nomi già presenti negli ingredienti non vengono persi.</div>':''}
    <div class="ingredients-search"><input type="search" aria-label="Cerca fornitore" placeholder="Cerca fornitore, referente, città, P. IVA o ingrediente…" value="${esc(filters.suppliers||'')}" oninput="filters.suppliers=this.value;render();restoreFocus(this)"></div>
    ${cards?`<div class="supplier-grid">${cards}</div>`:q?'<div class="card ingredient-empty"><h3>Nessun risultato</h3><p class="muted">Prova con un altro nome.</p><button onclick="filters.suppliers=\'\';render()">Mostra tutti</button></div>':'<div class="card ingredient-empty"><h3>Nessun fornitore</h3><p class="muted">Aggiungi il primo fornitore oppure crealo mentre registri un ingrediente arrivato.</p><button class="primary" onclick="supplierForm()">+ Nuovo fornitore</button></div>'}
  </section>`;
}
function supplierDetail(id){
  if(!isAdmin()) return toast('Solo amministratore.');
  const s=supplierById(id); if(!s) return toast('Fornitore non trovato.');
  const stats=supplierStats(s);
  const address=supplierAddress(s);
  const quantityText=Object.entries(stats.quantities).map(([unit,qty])=>`${fmtQty(qty)} ${unit}`).join(' · ');
  const detailRows=[
    ['Referente',s.contact_name],['Telefono',s.phone],['WhatsApp',s.whatsapp],['Email',s.email],
    ['Sito web',s.website],['Indirizzo',address],['P. IVA',s.vat_number],['Codice fiscale',s.fiscal_code],
    ['Codice SDI',s.sdi_code],['PEC',s.pec],['Tempi di consegna',s.delivery_times],
    ['Ordine minimo',s.minimum_order==null?'':euro(s.minimum_order)],['Note pagamento',s.payment_notes],['Note',s.notes]
  ].filter(([,value])=>String(value||'').trim());
  openModal('Fornitore · '+s.name,`<div class="supplier-detail">
    <div class="supplier-detail-head"><div><span class="pill ${s.active===false?'red':'green'}">${s.active===false?'Non attivo':'Attivo'}</span><h3>${esc(s.name)}</h3>${s.contact_name?`<p>${esc(s.contact_name)}</p>`:''}</div>
    <div class="supplier-actions"><button class="primary" onclick="supplierForm('${s.id}')">Modifica</button><button class="danger" onclick="deleteSupplier('${s.id}')">Elimina</button></div></div>
    ${supplierContactActions(s)}
    <div class="supplier-metrics supplier-detail-metrics">
      <div><span>Ingredienti collegati</span><strong>${stats.ingredients.length}</strong></div>
      <div><span>Lotti ricevuti</span><strong>${stats.lots.length}</strong></div>
      <div><span>Spesa registrata</span><strong>${stats.lots.length?euro(stats.spend):'—'}</strong></div>
      <div><span>Quantità ricevute</span><strong>${esc(quantityText||'—')}</strong></div>
    </div>
    <h3>Dati fornitore</h3>
    ${detailRows.length?`<dl class="supplier-data">${detailRows.map(([label,value])=>`<div><dt>${esc(label)}</dt><dd>${label==='Sito web'?`<a href="${esc(supplierWebsiteUrl(value))}" target="_blank" rel="noopener noreferrer">${esc(value)}</a>`:esc(value)}</dd></div>`).join('')}
      ${s.iban?`<div><dt>IBAN</dt><dd><span class="supplier-iban">${esc(maskedIban(s.iban))}</span> <button type="button" class="small" data-showing="0" onclick="revealSupplierIban('${s.id}',this)">Mostra</button></dd></div>`:''}
    </dl>`:'<p class="muted">Nessun dato aggiuntivo inserito.</p>'}
    <h3>Ingredienti collegati</h3>
    ${stats.ingredients.length?`<div class="supplier-linked-list">${stats.ingredients.map(i=>{const lots=state.ingredient_lots.filter(l=>l.ingredient_id===i.id);const qty=lots.reduce((a,l)=>a+Number(l.quantity_available||0),0);return `<div><strong>${esc(i.name)}</strong><span>${fmtQty(qty)} ${esc(i.unit)} disponibili · ${lots.length} lotti</span></div>`;}).join('')}</div>`:'<p class="muted">Nessun ingrediente collegato.</p>'}
    <h3>Lotti recenti</h3>
    ${stats.lots.length?`<div class="supplier-linked-list">${stats.lots.slice(0,10).map(l=>{const i=state.ingredients.find(x=>x.id===l.ingredient_id);return `<div><strong>${esc(i?.name||'Ingrediente')} · lotto ${esc(l.supplier_lot_code)}</strong><span>Arrivato ${fmtDate(l.received_date)} · ${fmtQty(l.quantity_initial)} ${esc(i?.unit||'')} · scade ${fmtDate(l.expiry_date)}${l.unit_cost!=null?' · '+euro(l.unit_cost)+'/'+esc(i?.unit||'unità'):''}</span></div>`;}).join('')}</div>`:'<p class="muted">Nessun lotto ricevuto registrato.</p>'}
  </div>`);
}
function supplierForm(id=null){
  if(!isAdmin()) return toast('Solo amministratore.');
  const s=id?supplierById(id):null;
  const field=(name,label,value='',attrs='')=>`<label>${label}<input name="${name}" value="${esc(value||'')}" ${attrs}></label>`;
  openModal(s?'Modifica fornitore':'Nuovo fornitore',`<form id="supplierForm" class="simple-form supplier-form">
    <div class="form-grid">
      <label class="full">Nome / ragione sociale<input name="name" required value="${esc(s?.name||'')}" placeholder="Es. Ditta Calaresu" autocomplete="organization"></label>
      ${field('contact_name','Referente',s?.contact_name,'autocomplete="name"')}
      ${field('phone','Telefono',s?.phone,'type="tel" autocomplete="tel"')}
      ${field('whatsapp','WhatsApp',s?.whatsapp,'type="tel" placeholder="Se diverso dal telefono"')}
      ${field('email','Email',s?.email,'type="email" autocomplete="email"')}
      <label class="full">Sito web<input name="website" value="${esc(s?.website||'')}" placeholder="www.esempio.it" autocomplete="url"></label>
      <label class="full">Indirizzo<input name="address" value="${esc(s?.address||'')}" autocomplete="street-address"></label>
      ${field('city','Città',s?.city,'autocomplete="address-level2"')}
      ${field('postal_code','CAP',s?.postal_code,'inputmode="numeric" autocomplete="postal-code"')}
      ${field('province','Provincia',s?.province,'maxlength="2" placeholder="SS"')}
      ${field('vat_number','P. IVA',s?.vat_number,'inputmode="numeric"')}
      ${field('fiscal_code','Codice fiscale',s?.fiscal_code)}
      ${field('sdi_code','Codice SDI',s?.sdi_code,'maxlength="7"')}
      ${field('pec','PEC',s?.pec,'type="email"')}
      <label class="full">IBAN<input name="iban" value="${esc(s?.iban||'')}" autocomplete="off" placeholder="IT00 X000 0000 0000 0000 0000 000"><small class="field-hint">Visibile solo a te e mostrato mascherato nella scheda.</small></label>
      ${field('delivery_times','Tempi di consegna',s?.delivery_times,'placeholder="Es. 2–3 giorni"')}
      <label>Ordine minimo €<input name="minimum_order" type="number" min="0" step="0.01" value="${esc(s?.minimum_order??'')}"></label>
      <label>Stato<select name="active"><option value="true" ${s?.active!==false?'selected':''}>Attivo</option><option value="false" ${s?.active===false?'selected':''}>Non attivo</option></select></label>
      <label class="full">Note pagamento<textarea name="payment_notes" rows="2" placeholder="Es. bonifico 30 giorni">${esc(s?.payment_notes||'')}</textarea></label>
      <label class="full">Note<textarea name="notes" rows="3">${esc(s?.notes||'')}</textarea></label>
    </div>
    <div class="form-actions"><button class="primary">Salva fornitore</button><button type="button" onclick="closeModal()">Annulla</button></div>
  </form>`);
  $('#supplierForm').onsubmit=async e=>{
    e.preventDefault();
    const submit=e.target.querySelector('button.primary');
    if(submit?.disabled) return;
    submit.disabled=true;
    try{
      const f=Object.fromEntries(new FormData(e.target));
      const clean=name=>String(f[name]||'').trim()||null;
      const v={
        name:String(f.name||'').trim(),contact_name:clean('contact_name'),phone:clean('phone'),whatsapp:clean('whatsapp'),
        email:clean('email'),website:clean('website'),address:clean('address'),city:clean('city'),postal_code:clean('postal_code'),
        province:clean('province')?.toUpperCase()||null,vat_number:clean('vat_number')?.replace(/\s+/g,'')||null,
        fiscal_code:clean('fiscal_code')?.replace(/\s+/g,'').toUpperCase()||null,sdi_code:clean('sdi_code')?.toUpperCase()||null,
        pec:clean('pec'),iban:clean('iban')?.replace(/\s+/g,'').toUpperCase()||null,payment_notes:clean('payment_notes'),
        delivery_times:clean('delivery_times'),minimum_order:f.minimum_order===''?null:Number(f.minimum_order),
        notes:clean('notes'),active:f.active!=='false'
      };
      if(!v.name) throw new Error('Inserisci il nome del fornitore.');
      if(v.email&&!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v.email)) throw new Error('Email fornitore non valida.');
      if(v.pec&&!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v.pec)) throw new Error('PEC fornitore non valida.');
      if(v.postal_code&&!/^\d{5}$/.test(v.postal_code)) throw new Error('Il CAP deve avere 5 cifre.');
      if(v.minimum_order!=null&&(!(v.minimum_order>=0))) throw new Error('Ordine minimo non valido.');
      const duplicate=sortedSuppliers().find(x=>x.id!==id&&normalizeSupplierName(x.name)===normalizeSupplierName(v.name));
      if(duplicate) throw new Error('Esiste già un fornitore con questo nome.');
      if(HAS_SUPABASE&&suppliersMigrationMissing) throw new Error('Esegui prima la migrazione Supabase 20261227_fornitori.sql.');
      if(id){
        await dbUpdate('suppliers',id,v);
        for(const ingredient of state.ingredients.filter(i=>i.supplier_id===id&&i.supplier!==v.name)){
          ingredient.supplier=v.name;
        }
        saveDemo();
      }else await dbInsert('suppliers',v);
      closeModal(); toast(id?'Fornitore aggiornato.':'Fornitore salvato.'); render();
    }catch(err){ toast(friendlyError(err)); submit.disabled=false; }
  };
}
async function deleteSupplier(id){
  if(!isAdmin()) return;
  const s=supplierById(id); if(!s) return;
  const linked=supplierIngredients(s);
  if(!confirm(`Eliminare definitivamente il fornitore “${s.name}”?\n\nIngredienti collegati: ${linked.length}. Gli ingredienti e i lotti non verranno eliminati: resterà il nome fornitore sullo storico, ma verrà tolto il collegamento.`)) return;
  if(prompt('Per confermare, scrivi ELIMINA.')!=='ELIMINA') return toast('Eliminazione annullata.');
  try{
    for(const ingredient of linked){
      if(ingredient.supplier_id===id){
        await dbUpdate('ingredients',ingredient.id,{supplier_id:null,supplier:ingredient.supplier||s.name});
      }
    }
    await dbDelete('suppliers',id);
    closeModal(); toast('Fornitore eliminato. Ingredienti e lotti conservati.'); render();
  }catch(e){ toast(friendlyError(e)); }
}
function toggleNewSupplierFields(select){
  const box=select.closest('form')?.querySelector('.new-supplier-fields');
  if(!box) return;
  const show=select.value==='__new__';
  box.hidden=!show;
  const name=box.querySelector('[name=supplier_new_name]');
  if(name) name.required=show;
  if(show) setTimeout(()=>name?.focus(),0);
}
function supplierFieldHtml(ingredient=null){
  const current=ingredientSupplier(ingredient);
  const legacyName=!current?String(ingredient?.supplier||'').trim():'';
  const selected=current?.id||(legacyName?'__legacy__':'');
  return `<div class="supplier-picker">
    <label>Fornitore<select name="supplier_id" class="supplier-select" onchange="toggleNewSupplierFields(this)">
      <option value="" ${selected===''?'selected':''}>Nessun fornitore</option>
      ${legacyName?`<option value="__legacy__" selected>${esc(legacyName)} (da collegare)</option>`:''}
      ${sortedSuppliers().map(s=>`<option value="${esc(s.id)}" ${selected===s.id?'selected':''}>${esc(s.name)}${s.active===false?' (non attivo)':''}</option>`).join('')}
      <option value="__new__">+ Nuovo fornitore…</option>
    </select><small class="field-hint">Scegli dall’area Fornitori oppure creane uno nuovo qui.</small></label>
    ${legacyName?`<input type="hidden" name="supplier_legacy_name" value="${esc(legacyName)}">`:''}
    <div class="new-supplier-fields" hidden>
      <label>Nome nuovo fornitore<input name="supplier_new_name" placeholder="Nome / ragione sociale" autocomplete="organization"></label>
      <div class="form-grid">
        <label>Telefono<input name="supplier_new_phone" type="tel" autocomplete="tel"></label>
        <label>Email<input name="supplier_new_email" type="email" autocomplete="email"></label>
      </div>
      <small class="field-hint">Gli altri dati potrai completarli in Altro → Fornitori.</small>
    </div>
  </div>`;
}
function setSupplierFieldValue(form,ingredient){
  const select=form?.querySelector('[name=supplier_id]');
  if(!select) return;
  const current=ingredientSupplier(ingredient);
  const legacyName=!current?String(ingredient?.supplier||'').trim():'';
  select.querySelector('option[value="__legacy__"]')?.remove();
  form.querySelector('[name=supplier_legacy_name]')?.remove();
  if(legacyName){
    const option=document.createElement('option');
    option.value='__legacy__'; option.textContent=legacyName+' (da collegare)';
    select.insertBefore(option,select.querySelector('option[value="__new__"]'));
    const hidden=document.createElement('input');
    hidden.type='hidden'; hidden.name='supplier_legacy_name'; hidden.value=legacyName;
    select.closest('.supplier-picker')?.appendChild(hidden);
  }
  select.value=current?.id||(legacyName?'__legacy__':'');
  toggleNewSupplierFields(select);
}
async function ensureSupplierSelection(f){
  const selected=String(f.supplier_id||'');
  if(!selected) return {supplier_id:null,supplier:null};
  if(selected!=='__new__'&&selected!=='__legacy__'){
    const supplier=supplierById(selected);
    if(!supplier) throw new Error('Fornitore selezionato non trovato: aggiorna la pagina.');
    return {supplier_id:supplier.id,supplier:supplier.name};
  }
  const name=String(selected==='__new__'?f.supplier_new_name:f.supplier_legacy_name||'').trim();
  if(!name) throw new Error('Inserisci il nome del nuovo fornitore.');
  const email=String(f.supplier_new_email||'').trim()||null;
  if(email&&!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) throw new Error('Email nuovo fornitore non valida.');
  const existing=supplierByName(name);
  if(existing){
    const patch={};
    if(!existing.phone&&f.supplier_new_phone) patch.phone=String(f.supplier_new_phone).trim();
    if(!existing.email&&email) patch.email=email;
    if(Object.keys(patch).length) await dbUpdate('suppliers',existing.id,patch);
    return {supplier_id:existing.id,supplier:existing.name};
  }
  if(HAS_SUPABASE&&suppliersMigrationMissing) throw new Error('Esegui prima la migrazione Supabase 20261227_fornitori.sql per creare il fornitore.');
  const supplier=await dbInsert('suppliers',{
    name,phone:String(f.supplier_new_phone||'').trim()||null,email,active:true
  });
  return {supplier_id:supplier.id,supplier:supplier.name};
}
function ingredientForm(id=null){
  if(!isAdmin()) return toast('Solo amministratore.');
  const i=id?state.ingredients.find(x=>x.id===id):null;
  openModal(i?'Modifica ingrediente':'Nuovo ingrediente',`<form id="ingredientSimpleForm" class="simple-form">
    <label>Nome ingrediente<input name="name" required value="${esc(i?.name||'')}" placeholder="Es. Farina Caputo Pizzeria" autocomplete="off"></label>
    ${supplierFieldHtml(i)}
    <label>Unità<select name="unit">${['kg','g','l','ml','pz'].map(x=>`<option value="${x}" ${i?.unit===x?'selected':''}>${x}</option>`).join('')}</select></label>
    <details class="advanced-fields"><summary>Altri dati (facoltativi)</summary><div class="form-grid advanced-grid">
      <label>Costo €/${esc(i?.unit||'unità')}<input name="unit_cost" type="number" step="0.0001" min="0" value="${esc(i?.unit_cost??'')}"></label>
      <label>Avvisami sotto<input name="min_stock" type="number" step="0.001" min="0" value="${esc(i?.min_stock??'')}" placeholder="Quantità minima"></label>
      <label class="full">Note<textarea name="notes" rows="2">${esc(i?.notes||'')}</textarea></label>
    </div></details>
    <div class="form-actions"><button class="primary">Salva</button><button type="button" onclick="closeModal()">Annulla</button></div>
  </form>`);
  $('#ingredientSimpleForm').onsubmit=async e=>{
    e.preventDefault(); const f=Object.fromEntries(new FormData(e.target));
    try{
      const supplierSelection=await ensureSupplierSelection(f);
      const v={name:f.name.trim(),...supplierSelection,unit:f.unit,unit_cost:f.unit_cost===''?0:Number(f.unit_cost),min_stock:f.min_stock===''?0:Number(f.min_stock),notes:f.notes.trim()||null};
      if(!v.name) throw new Error('Inserisci il nome ingrediente.');
      if(v.unit_cost<0||v.min_stock<0) throw new Error('Costo e soglia non possono essere negativi.');
      await saveIngredient(id,v); closeModal(); toast(i?'Ingrediente aggiornato.':'Ingrediente salvato.'); render();
    }catch(err){ toast(friendlyError(err)); }
  };
}

async function deleteIngredient(id){
  if(!isAdmin()) return;
  const i=state.ingredients.find(x=>x.id===id); if(!i) return;
  const lots=state.ingredient_lots.filter(l=>l.ingredient_id===id);
  const stats=ingredientUsageStats(id);
  const qty=lots.reduce((a,l)=>a+Number(l.quantity_available||0),0);
  const warning=stats.used>0?`

ATTENZIONE: già usato in produzione.
• Consumati: ${fmtQty(stats.used)} ${i.unit}
• Produzioni collegate: ${stats.productions}
• Consumi storici: ${stats.usages.length}
Lo storico delle produzioni resterà leggibile.`:'';
  if(!confirm(`Eliminare definitivamente “${i.name}” e i suoi ${lots.length} lotti fornitore?
Giacenza da azzerare: ${fmtQty(qty)} ${i.unit}.${warning}

Questa operazione non è annullabile.`)) return;
  if(prompt(`Per confermare, scrivi ELIMINA.`)!=='ELIMINA') return toast('Eliminazione annullata.');
  try{
    if(HAS_SUPABASE){ await rpcOrFallback('delete_ingredient_admin',{p_id:id},async()=>{
      // Fallback pre-migrazione: conserva snapshot/scollega se colonne disponibili, poi elimina.
      for(const l of lots){
        for(const u of state.production_ingredient_usages.filter(x=>x.ingredient_lot_id===l.id)){
          const snap=snapshotUsage(u,l.id); const {id:uid,...rest}=snap;
          try{ await dbUpdate('production_ingredient_usages',uid,rest); }catch(e){ if(/snapshot|column|not-null|violates/i.test(e.message||'')) throw new Error('Esegui la migrazione ingredienti libertà admin per eliminare elementi già usati conservando lo storico.'); throw e; }
        }
      }
      if(qty) await dbInsert('stock_movements',{item_type:'ingrediente',item_id:id,description:'Eliminazione ingrediente '+i.name,quantity:-qty,notes:`Eliminato dall’amministratore. Usato ${fmtQty(stats.used)} ${i.unit} in ${stats.productions} produzioni; snapshot storico conservato.`});
      for(const l of lots) await dbDelete('ingredient_lots',l.id);
      await dbDelete('ingredients',id);
    }); await loadData(); }
    else {
      if(qty) await dbInsert('stock_movements',{item_type:'ingrediente',item_id:id,description:'Eliminazione ingrediente '+i.name,quantity:-qty,notes:`Eliminato dall’amministratore. Usato ${fmtQty(stats.used)} ${i.unit} in ${stats.productions} produzioni; snapshot storico conservato.`});
      const lotIds=new Set(lots.map(l=>l.id));
      state.production_ingredient_usages=state.production_ingredient_usages.map(u=>lotIds.has(u.ingredient_lot_id)?snapshotUsage(u):u);
      state.ingredient_lots=state.ingredient_lots.filter(l=>l.ingredient_id!==id);
      await dbDelete('ingredients',id); saveDemo();
    }
    toast('Ingrediente eliminato.'); render();
  }catch(e){ toast(friendlyError(e)); }
}
function arrivedIngredientForm(presetIngredientId=null,purchaseContext=null){
  if(!isAdmin()) return toast('Solo amministratore.');
  const preset=presetIngredientId?state.ingredients.find(i=>i.id===presetIngredientId):null;
  openModal(purchaseContext?'Ingrediente arrivato · ordine fornitore':'Ingrediente arrivato',`<form id="arrivedIngredientForm" class="simple-form">
    <p class="simple-form-intro">${purchaseContext?`Arrivo collegato all’ordine <strong>${esc(purchaseContext.orderCode||'')}</strong> di ${esc(purchaseContext.supplierName||'fornitore')}: creo il lotto e aggiorno ordinato/arrivato/prezzo.`:'Scrivi l’ingrediente: se esiste già, lo riconosciamo noi.'}</p>
    <label>Ingrediente<input name="name" id="arrivalIngredientName" list="ingredientNames" required value="${esc(preset?.name||'')}" placeholder="Es. Farina Caputo Pizzeria" autocomplete="off">
      <datalist id="ingredientNames">${state.ingredients.map(i=>`<option value="${esc(i.name)}"></option>`).join('')}</datalist>
      <small id="arrivalIngredientHint" class="field-hint">${preset?'Ingrediente già presente: aggiungiamo solo il nuovo lotto.':'Nuovo o già presente, va bene lo stesso.'}</small>
    </label>
    ${supplierFieldHtml(preset)}
    <div class="arrival-quantity">
      <label>Quantità arrivata<input name="quantity" type="number" step="0.001" min="0.001" required inputmode="decimal" placeholder="Es. 25" value="${esc(purchaseContext?.quantity??'')}"></label>
      <label>Unità<select name="unit" id="arrivalUnit">${['kg','g','l','ml','pz'].map(x=>`<option value="${x}" ${preset?.unit===x?'selected':''}>${x}</option>`).join('')}</select></label>
    </div>
    <div class="form-grid arrival-essential">
      <label>Codice lotto<input name="supplier_lot_code" required placeholder="Quello sulla confezione" autocomplete="off"></label>
      <label>Scadenza<input name="expiry_date" type="date"></label>
    </div>
    <details class="advanced-fields"><summary>Altri dati (facoltativi)</summary><div class="form-grid advanced-grid">
      <label>Costo €/unità<input name="unit_cost" type="number" step="0.0001" min="0" value="${esc(purchaseContext?.unitPrice??preset?.unit_cost??'')}"></label>
      <label>Avvisami sotto<input name="min_stock" type="number" step="0.001" min="0" value="${esc(preset?.min_stock??'')}" placeholder="Quantità minima"></label>
      <label>Data arrivo<input name="received_date" type="date" value="${todayISO()}"></label>
      <label class="full">Note<input name="notes" placeholder="Facoltative"></label>
    </div></details>
    <div class="form-actions"><button class="primary">Salva arrivo</button><button type="button" onclick="closeModal()">Annulla</button></div>
  </form>`);
  const nameInput=$('#arrivalIngredientName'), unitInput=$('#arrivalUnit'), hint=$('#arrivalIngredientHint'), supplierInput=document.querySelector('#arrivedIngredientForm [name=supplier_id]'); supplierInput?.addEventListener('change',()=>supplierInput.dataset.touched='1'); if(purchaseContext?.supplierId&&supplierInput){ supplierInput.value=purchaseContext.supplierId; supplierInput.dataset.touched='1'; }
  const findExisting=()=>{
    const name=nameInput.value.trim().toLowerCase();
    if(preset&&name===preset.name.trim().toLowerCase()) return preset;
    return state.ingredients.find(i=>i.name.trim().toLowerCase()===name)||null;
  };
  const syncExisting=()=>{
    const existing=findExisting();
    if(existing){ unitInput.value=existing.unit; if(supplierInput&&!supplierInput.dataset.touched) setSupplierFieldValue($('#arrivedIngredientForm'),existing); hint.textContent='Ingrediente già presente: aggiungiamo solo il nuovo lotto.'; }
    else hint.textContent=nameInput.value.trim()?'Nuovo ingrediente: lo creiamo insieme al lotto.':'Nuovo o già presente, va bene lo stesso.';
  };
  nameInput.addEventListener('input',syncExisting); syncExisting(); setTimeout(()=>(preset?document.querySelector('[name=quantity]'):nameInput)?.focus(),0);
  $('#arrivedIngredientForm').onsubmit=async e=>{
    e.preventDefault(); const f=Object.fromEntries(new FormData(e.target));
    try{
      const name=f.name.trim(), quantity=Number(f.quantity);
      if(!name) throw new Error('Inserisci il nome ingrediente.');
      if(!f.supplier_lot_code.trim()) throw new Error('Inserisci il codice lotto.');
      if(!(quantity>0)) throw new Error('Inserisci la quantità arrivata.');
      const unitCost=f.unit_cost===''?null:Number(f.unit_cost);
      const minStock=f.min_stock===''?null:Number(f.min_stock);
      if(unitCost!=null&&unitCost<0) throw new Error('Il costo non può essere negativo.');
      if(minStock!=null&&minStock<0) throw new Error('La soglia non può essere negativa.');
      const existing=findExisting();
      const supplierSelection=await ensureSupplierSelection(f);
      const lot={supplier_lot_code:f.supplier_lot_code.trim(),quantity_initial:quantity,quantity_available:quantity,received_date:f.received_date||todayISO(),expiry_date:f.expiry_date||null,unit_cost:unitCost,notes:f.notes.trim()||null};
      if(purchaseContext){
        if(!existing||existing.id!==presetIngredientId) throw new Error('Per collegare l’arrivo all’ordine fornitore mantieni lo stesso ingrediente.');
        const item=(state.supplier_order_items||[]).find(i=>i.id===purchaseContext.purchaseOrderItemId);
        const order=purchaseOrders().find(o=>o.id===purchaseContext.purchaseOrderId);
        if(!item||!order) throw new Error('Ordine fornitore non trovato: aggiorna la pagina.');
        const remaining=purchaseRound(Math.max(0,Number(item.quantity_ordered||0)-Number(item.quantity_received||0)));
        if(quantity>remaining&&!confirm(`Stai registrando ${fmtQty(quantity)} ${existing.unit||''}, più dei ${fmtQty(remaining)} rimasti da ricevere. Confermi l’arrivo in eccesso?`)) return;
        if(item.unit_price_expected!=null&&unitCost!=null&&Math.abs(unitCost-Number(item.unit_price_expected))>0.00005&&!confirm(`Prezzo arrivato ${euro(unitCost)} diverso dal previsto ${euro(item.unit_price_expected)}. Registrare comunque il prezzo reale?`)) return;
        if(HAS_SUPABASE&&!purchaseMigrationMissing){
          await rpcOrFallback('receive_supplier_order_item_admin',{
            p_supplier_order_item_id:item.id,p_quantity:quantity,p_unit_price:unitCost,
            p_supplier_lot_code:lot.supplier_lot_code,p_received_date:lot.received_date,
            p_expiry_date:lot.expiry_date,p_notes:lot.notes
          },async()=>{throw new Error('__fallback_receive__');}).catch(err=>{
            if(err.message==='__fallback_receive__'||/function|schema cache|PGRST202/i.test(err.message||'')) throw new Error('Esegui prima la migrazione 20261231_mrp_ordini_fornitori.sql per collegare arrivo e ordine fornitore.');
            throw err;
          });
          await loadData();
        }else{
          if(HAS_SUPABASE&&purchaseMigrationMissing) throw new Error('Esegui prima la migrazione 20261231_mrp_ordini_fornitori.sql per collegare arrivo e ordine fornitore.');
          const createdLot=await saveIngredientLot(null,{ingredient_id:existing.id,...lot});
          await dbInsert('supplier_order_receipts',{supplier_order_id:order.id,supplier_order_item_id:item.id,ingredient_id:existing.id,ingredient_name_snapshot:existing.name,unit:existing.unit,ingredient_lot_id:createdLot?.id||null,quantity_received:quantity,unit_price:unitCost,supplier_lot_code:lot.supplier_lot_code,expiry_date:lot.expiry_date,received_date:lot.received_date,notes:lot.notes,created_by:profile.id});
          const newReceived=purchaseRound(Number(item.quantity_received||0)+quantity);
          await dbUpdate('supplier_order_items',item.id,{quantity_received:newReceived,unit_price_received:unitCost,updated_at:new Date().toISOString()});
          const allItems=purchaseOrderItems(order.id).map(i=>i.id===item.id?{...i,quantity_received:newReceived}:i);
          const complete=allItems.every(i=>Number(i.quantity_received||0)>=Number(i.quantity_ordered||0));
          await dbUpdate('supplier_orders',order.id,{status:complete?'arrivato':'parzialmente_arrivato',received_at:complete?new Date().toISOString():order.received_at||null,updated_at:new Date().toISOString()});
          saveDemo();
        }
        selectedPurchaseOrderId=order.id; section='purchase-orders';
        toast(`Arrivo registrato e lotto ${lot.supplier_lot_code} collegato all’ordine ${order.code}.`);
        closeModal(); render(); return;
      }
      if(existing){
        const patch={};
        if(f.unit!==existing.unit) patch.unit=f.unit;
        if(supplierSelection.supplier_id!==(existing.supplier_id||null)||supplierSelection.supplier!==String(existing.supplier||'')){ patch.supplier=supplierSelection.supplier; patch.supplier_id=supplierSelection.supplier_id; }
        if(unitCost!=null&&unitCost!==Number(existing.unit_cost||0)) patch.unit_cost=unitCost;
        if(minStock!=null&&minStock!==Number(existing.min_stock||0)) patch.min_stock=minStock;
        if(Object.keys(patch).length) await saveIngredient(existing.id,{name:existing.name,supplier:existing.supplier||null,supplier_id:existing.supplier_id||null,unit:existing.unit,unit_cost:Number(existing.unit_cost||0),min_stock:Number(existing.min_stock||0),notes:existing.notes||null,...patch});
        await saveIngredientLot(null,{ingredient_id:existing.id,...lot});
        toast(`Lotto ${lot.supplier_lot_code} aggiunto a ${existing.name}.`);
      }else{
        const ingredientData={name,...supplierSelection,unit:f.unit,unit_cost:unitCost??0,min_stock:minStock??0,notes:null};
        let done=false;
        if(HAS_SUPABASE){
          try{
            await rpcOrFallback('create_ingredient_arrival_admin',{
              p_name:name,p_supplier:ingredientData.supplier,p_unit:f.unit,p_unit_cost:ingredientData.unit_cost,p_min_stock:ingredientData.min_stock,p_notes:null,
              p_supplier_lot_code:lot.supplier_lot_code,p_quantity:quantity,p_received_date:lot.received_date,p_expiry_date:lot.expiry_date,p_lot_unit_cost:unitCost,p_lot_notes:lot.notes
            },async()=>{ throw new Error('__fallback_arrival__'); });
            done=true;
          }catch(err){ if(err.message!=='__fallback_arrival__'&&!/function|schema cache|PGRST202/i.test(err.message||'')) throw err; }
        }
        if(done){ await loadData(); const created=[...state.ingredients].reverse().find(i=>i.name.trim().toLowerCase()===name.toLowerCase()); if(created&&(created.supplier_id||null)!==supplierSelection.supplier_id) await saveIngredient(created.id,{name:created.name,...supplierSelection,unit:created.unit,unit_cost:Number(created.unit_cost||0),min_stock:Number(created.min_stock||0),notes:created.notes||null}); }
        else{
          const beforeIds=new Set(state.ingredients.map(i=>i.id));
          await saveIngredient(null,ingredientData);
          if(HAS_SUPABASE) await loadData();
          const ingredient=state.ingredients.find(i=>!beforeIds.has(i.id))||[...state.ingredients].reverse().find(i=>i.name.trim().toLowerCase()===name.toLowerCase());
          if(!ingredient) throw new Error('Ingrediente creato ma non ritrovato: aggiorna la pagina e riprova.');
          await saveIngredientLot(null,{ingredient_id:ingredient.id,...lot});
        }
        toast(`${name} e lotto ${lot.supplier_lot_code} salvati.`);
      }
      closeModal(); render();
    }catch(err){ toast(friendlyError(err)); }
  };
}

async function saveIngredientLot(id,v){
  const current=id?state.ingredient_lots.find(x=>x.id===id):null;
  const used=current?ingredientLotUsed(id):0;
  if(v.quantity_initial<0||v.quantity_available<0) throw new Error('Le quantità non possono essere negative.');
  const delta=current?Number(v.quantity_available)-Number(current.quantity_available):0;
  const row={ingredient_id:v.ingredient_id,supplier_lot_code:v.supplier_lot_code,quantity_initial:v.quantity_initial,quantity_available:v.quantity_available,received_date:v.received_date||todayISO(),expiry_date:v.expiry_date||null,unit_cost:v.unit_cost,notes:v.notes||null};
  if(id&&HAS_SUPABASE){
    try{ await rpcOrFallback('update_ingredient_lot_admin',{p_id:id,p_ingredient_id:row.ingredient_id,p_supplier_lot_code:row.supplier_lot_code,p_quantity_initial:row.quantity_initial,p_quantity_available:row.quantity_available,p_received_date:row.received_date,p_expiry_date:row.expiry_date,p_unit_cost:row.unit_cost,p_notes:row.notes,p_reason:v.correction_reason||null},async()=>{
      await dbUpdate('ingredient_lots',id,row);
      if(Math.abs(delta)>0.000001) await dbInsert('stock_movements',{item_type:'ingrediente',item_id:row.ingredient_id,description:'Rettifica lotto '+row.supplier_lot_code,quantity:delta,notes:v.correction_reason||'Modifica amministratore'});
    }); await loadData(); return state.ingredient_lots.find(x=>x.id===id)||{id,...row}; }
    catch(e){ if(!/unit_cost|column/i.test(e.message||'')) throw e; const {unit_cost,...rest}=row; const updated=await dbUpdate('ingredient_lots',id,rest); if(Math.abs(delta)>0.000001) await dbInsert('stock_movements',{item_type:'ingrediente',item_id:row.ingredient_id,description:'Rettifica lotto '+row.supplier_lot_code,quantity:delta,notes:v.correction_reason||'Modifica amministratore'}); toast('Lotto salvato. Esegui la migrazione ingredienti per salvare anche il costo del lotto.'); return updated||{id,...row}; }
  }
  if(id){
    await dbUpdate('ingredient_lots',id,row);
    if(Math.abs(delta)>0.000001) await dbInsert('stock_movements',{item_type:'ingrediente',item_id:row.ingredient_id,description:'Rettifica lotto '+row.supplier_lot_code,quantity:delta,notes:v.correction_reason||'Modifica amministratore'});
  } else {
    let insertedLot=null;
    try{ insertedLot=await dbInsert('ingredient_lots',row); }
    catch(e){ if(!/unit_cost|column/i.test(e.message||'')) throw e; const {unit_cost,...rest}=row; insertedLot=await dbInsert('ingredient_lots',rest); toast('Lotto salvato. Esegui la migrazione ingredienti per salvare anche il costo del lotto.'); }
    await dbInsert('stock_movements',{item_type:'ingrediente',item_id:row.ingredient_id,description:'Carico lotto '+row.supplier_lot_code,quantity:row.quantity_available,notes:row.notes});
    return insertedLot;
  }
  return state.ingredient_lots.find(x=>x.id===id)||{id,...row};
}
function ingredientLotForm(id=null,presetIngredientId=null){
  if(!isAdmin()) return toast('Solo amministratore.');
  if(!state.ingredients.length) return arrivedIngredientForm();
  const l=id?state.ingredient_lots.find(x=>x.id===id):null;
  const initial=l||{ingredient_id:presetIngredientId||state.ingredients[0].id,received_date:todayISO(),quantity_initial:'',quantity_available:'',unit_cost:'',supplier_lot_code:'',expiry_date:'',notes:''};
  const ing=state.ingredients.find(i=>i.id===initial.ingredient_id);
  openModal(l?'Modifica lotto':'Aggiungi lotto',`<form id="ingredientLotSimpleForm" class="simple-form">
    ${l?'':`<label>Ingrediente<select name="ingredient_id" id="lotIngredientSelect">${state.ingredients.map(i=>`<option value="${esc(i.id)}" ${i.id===initial.ingredient_id?'selected':''}>${esc(i.name)}</option>`).join('')}</select></label>`}
    ${supplierFieldHtml(ing)}
    <label>Codice lotto<input name="supplier_lot_code" required value="${esc(initial.supplier_lot_code||'')}" autocomplete="off"></label>
    <div class="form-grid arrival-essential">
      <label>Quantità disponibile${ing?` (${esc(ing.unit)})`:''}<input name="quantity_available" type="number" step="0.001" min="0" required value="${esc(initial.quantity_available)}"></label>
      <label>Scadenza<input name="expiry_date" type="date" value="${esc(initial.expiry_date||'')}"></label>
    </div>
    <details class="advanced-fields"><summary>Altri dati (facoltativi)</summary><div class="form-grid advanced-grid">
      ${l?`<label>Ingrediente<select name="ingredient_id" id="lotIngredientSelect">${state.ingredients.map(i=>`<option value="${esc(i.id)}" ${i.id===initial.ingredient_id?'selected':''}>${esc(i.name)}</option>`).join('')}</select></label>`:''}
      <label>Quantità arrivata<input name="quantity_initial" type="number" step="0.001" min="0" value="${esc(initial.quantity_initial)}"></label>
      <label>Data arrivo<input name="received_date" type="date" value="${esc(initial.received_date||todayISO())}"></label>
      <label>Costo €/unità<input name="unit_cost" type="number" step="0.0001" min="0" value="${esc(initial.unit_cost??'')}"></label>
      <label>Motivo correzione<input name="correction_reason" placeholder="Facoltativo"></label>
      <label class="full">Note<textarea name="notes" rows="2">${esc(initial.notes||'')}</textarea></label>
    </div></details>
    <div class="form-actions"><button class="primary">Salva lotto</button><button type="button" onclick="closeModal()">Annulla</button></div>
  </form>`);
  const lotSupplierInput=document.querySelector('#ingredientLotSimpleForm [name=supplier_id]');
  lotSupplierInput?.addEventListener('change',()=>lotSupplierInput.dataset.touched='1');
  document.querySelector('#lotIngredientSelect')?.addEventListener('change',e=>{ const sel=state.ingredients.find(i=>i.id===e.target.value); if(lotSupplierInput&&!lotSupplierInput.dataset.touched) setSupplierFieldValue($('#ingredientLotSimpleForm'),sel); });
  $('#ingredientLotSimpleForm').onsubmit=async e=>{
    e.preventDefault(); const f=Object.fromEntries(new FormData(e.target));
    try{
      const available=Number(f.quantity_available);
      const v={ingredient_id:f.ingredient_id,supplier_lot_code:f.supplier_lot_code.trim(),quantity_available:available,
        quantity_initial:f.quantity_initial===''?available:Number(f.quantity_initial),received_date:f.received_date||todayISO(),
        expiry_date:f.expiry_date||null,unit_cost:f.unit_cost===''?null:Number(f.unit_cost),correction_reason:f.correction_reason.trim()||null,notes:f.notes.trim()||null};
      if(!v.ingredient_id) throw new Error('Seleziona un ingrediente.');
      if(!v.supplier_lot_code) throw new Error('Inserisci il codice lotto.');
      const supplierSelection=await ensureSupplierSelection(f);
      const linkedIngredient=state.ingredients.find(i=>i.id===v.ingredient_id);
      if(linkedIngredient&&(supplierSelection.supplier_id!==(linkedIngredient.supplier_id||null)||supplierSelection.supplier!==String(linkedIngredient.supplier||''))){
        await saveIngredient(linkedIngredient.id,{name:linkedIngredient.name,...supplierSelection,unit:linkedIngredient.unit,unit_cost:Number(linkedIngredient.unit_cost||0),min_stock:Number(linkedIngredient.min_stock||0),notes:linkedIngredient.notes||null});
      }
      await saveIngredientLot(id,v); closeModal(); toast(l?'Lotto aggiornato.':'Lotto aggiunto.'); render();
    }catch(err){ toast(friendlyError(err)); }
  };
}

async function deleteIngredientLot(id){
  if(!isAdmin()) return;
  const l=state.ingredient_lots.find(x=>x.id===id); if(!l) return;
  const i=state.ingredients.find(x=>x.id===l.ingredient_id);
  const stats=ingredientLotUsageStats(id);
  const warning=stats.used>0?`

ATTENZIONE: già usato in produzione.
• Consumati: ${fmtQty(stats.used)} ${i?.unit||''}
• Produzioni collegate: ${stats.productions}
• Consumi storici: ${stats.usages.length}
Lo storico delle produzioni resterà leggibile.`:'';
  if(!confirm(`Eliminare definitivamente il lotto “${l.supplier_lot_code}” di ${i?.name||'ingrediente'}?
Giacenza da azzerare: ${fmtQty(l.quantity_available)} ${i?.unit||''}.${warning}

Questa operazione non è annullabile.`)) return;
  if(prompt(`Per confermare, scrivi ELIMINA.`)!=='ELIMINA') return toast('Eliminazione annullata.');
  try{
    if(HAS_SUPABASE){ await rpcOrFallback('delete_ingredient_lot_admin',{p_id:id},async()=>{
      for(const u of stats.usages){
        const snap=snapshotUsage(u,id); const {id:uid,...rest}=snap;
        try{ await dbUpdate('production_ingredient_usages',uid,rest); }catch(e){ if(/snapshot|column|not-null|violates/i.test(e.message||'')) throw new Error('Esegui la migrazione ingredienti libertà admin per eliminare elementi già usati conservando lo storico.'); throw e; }
      }
      if(Number(l.quantity_available)) await dbInsert('stock_movements',{item_type:'ingrediente',item_id:l.ingredient_id,description:'Eliminazione lotto '+l.supplier_lot_code,quantity:-Number(l.quantity_available),notes:`Eliminato dall’amministratore. Usato ${fmtQty(stats.used)} ${i?.unit||''} in ${stats.productions} produzioni; snapshot storico conservato.`});
      await dbDelete('ingredient_lots',id);
    }); await loadData(); }
    else {
      if(Number(l.quantity_available)) await dbInsert('stock_movements',{item_type:'ingrediente',item_id:l.ingredient_id,description:'Eliminazione lotto '+l.supplier_lot_code,quantity:-Number(l.quantity_available),notes:`Eliminato dall’amministratore. Usato ${fmtQty(stats.used)} ${i?.unit||''} in ${stats.productions} produzioni; snapshot storico conservato.`});
      state.production_ingredient_usages=state.production_ingredient_usages.map(u=>u.ingredient_lot_id===id?snapshotUsage(u):u);
      await dbDelete('ingredient_lots',id); saveDemo();
    }
    toast('Lotto eliminato.'); render();
  }catch(e){ toast(friendlyError(e)); }
}
function usageForm(productionId){
  genericForm('Materie prime usate / perse in produzione',[
    {name:'ingredient_lot_id',label:'Lotto ingrediente',type:'select',options:state.ingredient_lots.filter(l=>Number(l.quantity_available)>0).map(l=>{const i=state.ingredients.find(x=>x.id===l.ingredient_id);return{value:l.id,label:`${i?.name||'Ingrediente'} · ${l.supplier_lot_code} · disp. ${l.quantity_available} ${i?.unit||''}`};})},
    {name:'quantity_used',label:'Quantità usata in produzione',type:'number',step:'0.001',min:'0',value:0},
    {name:'quantity_lost',label:'Quantità persa / buttata',type:'number',step:'0.001',min:'0',value:0},
    {name:'loss_reason',label:'Motivo perdita (facoltativo, es. caduti a terra)',full:true}
  ],null,async v=>{
    const lot=state.ingredient_lots.find(l=>l.id===v.ingredient_lot_id);
    if(!lot) throw new Error('Nessun lotto ingrediente disponibile.');
    const ing=state.ingredients.find(i=>i.id===lot.ingredient_id)||{id:lot.ingredient_id,name:'Ingrediente',unit:''};
    const used=Math.max(0,Number(v.quantity_used)||0), lost=Math.max(0,Number(v.quantity_lost)||0), total=prodRound(used+lost);
    if(total<=0) throw new Error('Inserisci kg usati e/o kg persi maggiori di zero.');
    if(used>0&&lot.expiry_date&&lot.expiry_date<todayISO()&&!confirm('Questo lotto ingrediente risulta scaduto. Registrarne comunque l’uso in produzione?')) return;
    if(total>Number(lot.quantity_available)) throw new Error('Usati + persi superano la giacenza del lotto.');
    await prodConsumeOne(productionId,{ing},lot,used,lost,String(v.loss_reason||'').trim());
    if(HAS_SUPABASE) await loadData();
    toast(`Registrati usati ${fmtQty(used)} · persi ${fmtQty(lost)} ${ing.unit||''}; scarico magazzino ${fmtQty(total)}.`);
  });
}
function deliveryForm(id){
  const d=state.deliveries.find(x=>x.id===id);
  genericForm('Gestisci consegna / ritiro',[
    {name:'scheduled_date',label:'Data consegna / ritiro',type:'date',required:true,min:(d?.scheduled_date&&d.scheduled_date<todayISO()?d.scheduled_date:todayISO())},{name:'time_slot',label:'Fascia oraria'},
    {name:'address',label:'Indirizzo',full:true},{name:'driver',label:'Autista'},{name:'ddt_number',label:'Numero DDT'},
    {name:'status',label:'Stato',type:'select',options:['da_preparare','in_consegna','consegnata','ritirata','fallita'].map(x=>({value:x,label:x.replaceAll('_',' ')}))},
    {name:'notes',label:'Note',type:'textarea'}
  ],d,async v=>{
    await dbUpdate('deliveries',id,{...v,completed_at:['consegnata','ritirata'].includes(v.status)?new Date().toISOString():null});
    const order=state.orders.find(o=>o.id===d.order_id);
    if(order&&['consegnata','ritirata'].includes(v.status)){
      const updated=await dbUpdate('orders',order.id,{status:v.status==='consegnata'?'consegnato':'ritirato'});
      demoAwardFidelityForOrder(updated||state.orders.find(o=>o.id===order.id));
      if(HAS_SUPABASE) await loadData();
    }
    toast('Consegna aggiornata.');
  });
}
function invoiceForm(){
  genericForm('Nuova fattura',[
    {name:'customer_id',label:'Cliente',type:'select',options:state.customers.map(c=>({value:c.id,label:c.name}))},
    {name:'number',label:'Numero'},{name:'issue_date',label:'Emissione',type:'date',value:todayISO()},
    {name:'due_date',label:'Scadenza',type:'date'},{name:'amount',label:'Importo',type:'number',step:'0.01',required:true},
    {name:'notes',label:'Note',type:'textarea'}
  ],null,async v=>{if(!(v.amount>0))throw new Error('Inserisci un importo maggiore di zero.'); if(v.due_date&&v.issue_date&&v.due_date<v.issue_date)throw new Error('La scadenza non può precedere l’emissione.'); await dbInsert('invoices',{...v,paid_amount:0,status:'da_pagare'});toast('Fattura salvata.');});
}
function paymentForm(){
  genericForm('Registra pagamento',[
    {name:'invoice_id',label:'Fattura',type:'select',options:[{value:'',label:'Nessuna fattura collegata'},...state.invoices.map(i=>({value:i.id,label:`${i.number||'Fattura'} · ${customerName(i.customer_id)} · residuo ${euro(Number(i.amount)-Number(i.paid_amount||0))}`}))]},
    {name:'customer_id',label:'Cliente',type:'select',options:state.customers.map(c=>({value:c.id,label:c.name}))},
    {name:'amount',label:'Importo',type:'number',step:'0.01',required:true},{name:'method',label:'Metodo'},
    {name:'paid_at',label:'Data',type:'date',value:todayISO()},{name:'notes',label:'Note',type:'textarea'}
  ],null,async v=>{
    if(!(v.amount>0)) throw new Error('Inserisci un importo maggiore di zero.'); if(v.invoice_id){const inv=state.invoices.find(i=>i.id===v.invoice_id); if(!inv)throw new Error('Fattura non trovata.'); if(inv.customer_id!==v.customer_id)throw new Error('La fattura appartiene a un altro cliente.'); if(v.amount>Number(inv.amount)-Number(inv.paid_amount||0)) throw new Error('Pagamento superiore al residuo della fattura.');} if(!v.invoice_id) v.invoice_id=null;
    if(HAS_SUPABASE){ await rpcOrFallback('register_invoice_payment',{p_invoice_id:v.invoice_id,p_customer_id:v.customer_id,p_amount:v.amount,p_method:v.method||'',p_paid_at:v.paid_at,p_notes:v.notes||''},async()=>{await dbInsert('payments',v); if(v.invoice_id){const inv=state.invoices.find(i=>i.id===v.invoice_id);const paid=Number(inv.paid_amount||0)+Number(v.amount); await dbUpdate('invoices',inv.id,{paid_amount:paid,status:paid>=Number(inv.amount)?'pagata':'parzialmente_pagata'});}}); await loadData(); }
    else { await dbInsert('payments',v); if(v.invoice_id){ const inv=state.invoices.find(i=>i.id===v.invoice_id);const paid=Number(inv.paid_amount||0)+Number(v.amount); await dbUpdate('invoices',inv.id,{paid_amount:paid,status:paid>=Number(inv.amount)?'pagata':'parzialmente_pagata'}); } }
    toast('Pagamento registrato.');
  });
}
function haccpEquipmentForm(){
  genericForm('Nuova attrezzatura / controllo HACCP',[
    {name:'equipment',label:'Attrezzatura / area',required:true},{name:'check_type',label:'Tipo controllo'},
    {name:'frequency',label:'Frequenza',type:'select',options:[{value:'giornaliera',label:'Giornaliera'},{value:'settimanale',label:'Settimanale'}]},
    {name:'expected_value',label:'Valore atteso'},{name:'responsible',label:'Responsabile'}
  ],null,async v=>{await dbInsert('haccp_items',{...v,active:true,sort_order:state.haccp_items.length+1});toast('Attrezzatura aggiunta.');});
}

/* ---------- Migliorie operative ---------- */
function restoreFocus(el){ const pos=el.selectionStart; const n=document.querySelector(`[placeholder="${el.placeholder}"]`); if(n){n.focus(); try{n.setSelectionRange(pos,pos)}catch{}} }
async function rejectProfile(id){ if(!confirm('Rifiutare questa registrazione? L’account resterà non approvato.'))return; await dbUpdate('profiles',id,{approved:false,customer_id:null}); toast('Registrazione rifiutata / non approvata.'); render(); }
async function toggleCustomer(id){ const c=state.customers.find(x=>x.id===id); await dbUpdate('customers',id,{active:c.active===false}); toast(c.active===false?'Cliente riattivato.':'Cliente disattivato.'); render(); }
function dashboardAlerts(){
  const today=todayISO(), active=dashboardActiveAlerts(), unread=unreadNotifications();
  return `<section class="section dashboard-todo"><div class="section-head"><div><h2>Cose da fare</h2><p class="muted">${fmtDate(today)} · ${active.length?active.length+' avvisi attivi, ognuno con azione da fare':'nessuna azione urgente'}${unread?' · '+unread+' notifiche non lette':''}</p></div><button type="button" class="text-action" onclick="openDashboardAlerts()">Elenco completo <span aria-hidden="true">›</span></button></div>
  ${active.length?`<div class="grid">${active.map(item=>clickableCard({...item,cls:'alert-card',label:item.actionText||('Apri '+item.title)})).join('')}</div>`
    :`<div class="empty dashboard-all-ok"><strong>✓ Tutto sotto controllo</strong><span>Nessun ordine, messaggio, scorta o controllo richiede un’azione ora.${unread?' Hai però '+unread+' notifiche non lette da aprire.':''}</span>${unread?'<button class="primary" onclick="showNotifications()">Apri notifiche non lette</button>':''}</div>`}
  </section>`;
}
function customerAlerts(){
  const open=visibleOrders().filter(o=>o.customer_id===profile.customer_id&&['nuovo','confermato','in_produzione','pronto'].includes(o.status));
  const openCount=dashboardAggregates?Number(dashboardAggregates.orders_open||0):open.length;
  const unpaidSummary=dashboardAggregates?{residual:Number(dashboardAggregates.unpaid_residual||0),openCount:Number(dashboardAggregates.unpaid_open_count||0)}:paymentSummaryForOrders(visibleOrders().filter(o=>o.customer_id===profile.customer_id),profile.customer_id);
  const deliveries=state.deliveries.filter(d=>d.customer_id===profile.customer_id&&!d.hidden_at&&!['consegnata','ritirata','fallita'].includes(d.status));
  const nextDelivery=[...deliveries].sort((a,b)=>String(a.scheduled_date||'9999').localeCompare(String(b.scheduled_date||'9999')))[0];
  const cards=[
    clickableCard({icon:'orders',title:'Ordini in corso',value:openCount,sub:openCount?'ordini non ancora completati · tocca per stato e lotti':'nessun ordine in corso · tocca per storico',action:"goOrdersFiltered('aperti')",label:'Apri i tuoi ordini in corso',cls:'alert-card'}),
    clickableCard({icon:'deliveries',title:myCustomer()?.type==='azienda'?'Consegne':'Ritiri',value:deliveries.length,sub:nextDelivery?'prossimo appuntamento: '+fmtDate(nextDelivery.scheduled_date):'nessun appuntamento aperto · date e documenti',action:"go('deliveries')",label:'Apri consegne e ritiri',cls:'alert-card'}),
    clickableCard({icon:'invoices',title:'Da pagare',value:euro(unpaidSummary.residual),sub:unpaidSummary.openCount?unpaidSummary.openCount+' ordini da saldare · tocca per vederli':'nessun saldo aperto',action:"goOrdersPaymentFiltered('da_pagare')",label:'Apri ordini da pagare',cls:'alert-card'}),
    clickableCard({icon:'chat',title:'Messaggi non letti',value:unreadChat(),sub:unreadChat()?'nuove risposte da Menja i Mut · tocca per leggere':'nessun messaggio da leggere',action:"go('chat')",label:'Apri chat con Menja i Mut',cls:'alert-card'})
  ];
  if(isPrivateCustomer()){
    const fidelity=fidelityProgress(profile.customer_id);
    const club=menjaClubCurrent(profile.customer_id); const clubStatus=menjaClubEffectiveStatus(club); cards.push(clickableCard({icon:'fidelity',title:'Fidelity',value:fidelity.balance+' punti',sub:clubStatus==='active'?(menjaClubDoubleActive(club)?'Menja Club · punti doppi e menu ispirazione condimenti':'Menja Club attivo · menu ispirazione condimenti incluso'):clubStatus==='requested'?'Menja Club richiesto · menu ispirazione dopo attivazione':(fidelity.rewardAvailable?'premio disponibile · menu ispirazione con Club attivo':fidelity.missing+' punti al premio · menu ispirazione con Club attivo'),action:"go('fidelity')",label:'Apri la tua Fidelity e Menja Club',cls:'alert-card'}));
  }
  return `<section class="section customer-alerts"><div class="section-head"><h2>Da controllare</h2><button type="button" class="text-action" onclick="showNotifications()">Notifiche${unreadNotifications()?' ('+unreadNotifications()+')':''} <span aria-hidden="true">›</span></button></div><div class="grid">${cards.join('')}</div></section>`;
}
async function showNotifications(){
  stopAdminAlarm(true);
  const rows=visibleNotifications().filter(n=>isAdmin()?n.recipient_role==='admin':n.recipient_role==='cliente'&&n.recipient_customer_id===profile.customer_id).sort((a,b)=>new Date(b.created_at)-new Date(a.created_at));
  const isBirthday=n=>isAdmin()&&/compleanno/i.test(n.title||'')&&(n.birthday_customer_id||n.recipient_customer_id);
  openModal('Notifiche',rows.length?`<p class="muted modal-intro">Ogni notifica spiega cosa è successo. Toccala per aprire la sezione collegata; resta <strong>nuova</strong> finché non la apri. Mostro le più recenti, a pagine da ${NOTIFICATION_PAGE_SIZE}.</p>${rows.some(n=>!n.read_at)?'<div class="row" style="margin-bottom:12px"><button type="button" onclick="markAllNotificationsRead()">Segna tutte come lette</button></div>':''}<div class="alert-list">${rows.map(n=>{
    if(isBirthday(n)){
      const customerId=n.birthday_customer_id||n.recipient_customer_id;
      return `<article class="alert-row notification-row birthday-notification ${n.read_at?'':'unread'}"><span class="birthday-cake" aria-hidden="true">🎂</span><span class="alert-row-body"><strong>${esc(n.title)}</strong><small>${esc(notificationExplanation(n))}</small><small>${fmtDate(n.created_at)} ${fmtTime(n.created_at)} ${n.read_at?'· letta':'· nuova'}</small><span class="row birthday-actions"><button type="button" class="small primary" onclick="openBirthdayCustomer('${customerId}')">Apri cliente</button><button type="button" class="small" onclick="openBirthdayChat('${customerId}')">Chat</button><button type="button" class="small" onclick="sendBirthdayWishes('${customerId}')">Auguri</button></span></span></article>`;
    }
    return `<button type="button" class="alert-row notification-row ${n.read_at?'':'unread'}" onclick="openNotificationById('${n.id}','${/^[a-z-]+$/.test(n.link_section||'')?n.link_section:'dashboard'}')" aria-label="Apri notifica: ${esc(n.title)}">${isMenjaClubNotification(n)?menjaClubLogo('club-logo club-logo-notification',''):navIcon('notifications')}<span class="alert-row-body"><strong>${esc(n.title)}</strong><small>${esc(notificationExplanation(n))}</small><small>${fmtDate(n.created_at)} ${fmtTime(n.created_at)} ${n.read_at?'· letta':'· nuova'}</small></span><span class="card-chevron" aria-hidden="true">›</span></button>`;
  }).join('')}</div>${loadMoreButton('notifications','Carica notifiche precedenti')}`:'<div class="empty"><strong>Nessuna notifica.</strong><br>Quando arriveranno ordini, messaggi o avvisi li vedrai qui con la spiegazione e il pulsante per aprirli.</div>');
  updateBadges();
}
function repeatOrder(id){
  const order=state.orders.find(o=>o.id===id); if(!order||isCancelledOrder(order)){ removeCancelledOrderFromUi(id); return; }
  const items=orderItemsOf(id); const item=items[0];
  const customer=state.customers.find(c=>c.id===order.customer_id);
  if(order.status==='annullato'){ removeCancelledOrderFromUi(id); render(); return; }
  if(isAdmin()&&(!customer||customer.active===false)) return toast('Cliente non attivo: riattivalo prima di ripetere l’ordine.');
  if(items.length!==1||!item?.product_id||!state.products.some(p=>p.id===item.product_id&&p.active!==false))
    return toast('Questo ordine non può essere ripetuto automaticamente: crea un nuovo ordine controllando prodotti e quantità.');
  if(isAdmin()) pendingOrderCustomerId=order.customer_id;
  section='new-order'; render();
  setTimeout(()=>{
    const form=$('#orderForm'); if(!form) return;
    if(isAdmin()&&form.customer_id) form.customer_id.value=order.customer_id;
    if(form.product_id) form.product_id.value=item.product_id;
    const repeatedQty=Math.max(minimumOrderQuantity(customer),Number(item.quantity)||0);
    if(form.quantity) form.quantity.value=repeatedQty;
    if(form.notes) form.notes.value=order.notes||'';
    form.dispatchEvent(new Event('input',{bubbles:true}));
    toast(repeatedQty>Number(item.quantity)?`Ordine precedente copiato e portato al minimo di ${repeatedQty} basi: controlla data, poi invia.`:'Ordine precedente copiato: controlla data e quantità, poi invia.');
  },0);
}

let orderPaidBusyId=null;
function orderPaidToggleChanged(input,orderId,context='list'){
  const order=state.orders.find(o=>o.id===orderId);
  if(!order||!isAdmin()){ render(); return; }
  const info=orderPaymentInfo(order);
  // La spunta non cambia finché l'admin non conferma nel pannello rapido.
  input.checked=info.paid;
  openOrderPaidModal(order,context);
}
function openOrderPaidModal(order,context='list'){
  if(!isAdmin()) return;
  const info=orderPaymentInfo(order);
  const lastPayment=[...info.activePayments].sort((a,b)=>new Date(b.paid_at||b.created_at||0)-new Date(a.paid_at||a.created_at||0))[0];
  const methods=['Contanti','Carta / POS','Bonifico','Satispay','Altro'];
  const selectedMethod=methods.includes(lastPayment?.method)?lastPayment.method:'Contanti';
  openModal(info.paid?'Segnare ordine non pagato?':info.partial?'Pagamento parziale':'Segnare ordine pagato?',`
    <div class="order-paid-summary">
      <div><span>Cliente</span><strong>${esc(customerName(order.customer_id))}</strong></div>
      <div><span>Totale ordine</span><strong>${euro(info.total)}</strong></div>
      <div><span>Già pagato</span><strong>${euro(info.paidAmount)}</strong></div>
      <div><span>Residuo</span><strong>${euro(info.residual)}</strong></div>
    </div>
    ${info.paid?`<p class="notice">Togliendo la spunta, i pagamenti collegati verranno <strong>annullati ma conservati nello storico</strong>. ${info.invoices.some(i=>i.created_from_order_paid)?'La fattura creata dalla spunta verrà annullata.':'La fattura resterà aperta da pagare.'}</p>`:''}
    ${info.partial?`<p class="notice">Questo ordine è pagato in parte. Puoi <strong>completare il pagamento</strong> del residuo oppure annullare i pagamenti già registrati.</p>`:''}
    ${!info.paid?`<form id="orderPaidForm" class="form-grid">
      <label>Metodo pagamento <small>(facoltativo)</small><select name="method">${methods.map(m=>`<option ${m===selectedMethod?'selected':''}>${m}</option>`).join('')}</select></label>
      ${datePickerField({name:'paid_at',label:'Data pagamento',value:todayISO(),required:false,hint:'facoltativa, oggi se non la cambi'})}
      <label class="full">Nota <small>(facoltativa)</small><input name="note" maxlength="180" placeholder="Es. pagato al ritiro"></label>
      <div class="full row"><button class="primary big-btn" type="submit">✓ ${info.partial?'Completa pagamento':'Segna pagato'}</button>
      ${info.partial?'<button class="danger big-btn" type="button" id="voidPartialPayments">Annulla pagamenti registrati</button>':''}
      <button type="button" onclick="closeModal();render()">Annulla</button></div>
    </form>`:`
    <form id="orderUnpaidForm" class="form-grid">
      <label class="full">Motivo annullo <small>(facoltativo)</small><input name="note" maxlength="180" placeholder="Es. spunta inserita per errore"></label>
      <div class="full row"><button class="danger big-btn" type="submit">Togli spunta Pagato</button><button type="button" onclick="closeModal();render()">Mantieni pagato</button></div>
    </form>`}
    <section class="section"><h3>Storico pagamenti</h3><div class="payment-history">${paymentHistoryHtml(order)}</div></section>`);
  const paidForm=$('#orderPaidForm');
  if(paidForm){
    paidForm.onsubmit=async e=>{
      e.preventDefault();
      const f=new FormData(paidForm);
      await submitOrderPaid(order.id,true,{method:f.get('method')||'Contanti',paidAt:f.get('paid_at')||todayISO(),note:f.get('note')||'',context});
    };
    const voidBtn=$('#voidPartialPayments');
    if(voidBtn) voidBtn.onclick=async()=>{
      if(!confirm('Annullare tutti i pagamenti registrati per questo ordine? Resteranno visibili nello storico come annullati.')) return;
      await submitOrderPaid(order.id,false,{note:'Pagamenti parziali annullati dall’amministratore',forceVoidAll:true,context});
    };
  }
  const unpaidForm=$('#orderUnpaidForm');
  if(unpaidForm) unpaidForm.onsubmit=async e=>{
    e.preventDefault();
    const f=new FormData(unpaidForm);
    await submitOrderPaid(order.id,false,{note:f.get('note')||'',context});
  };
}
async function submitOrderPaid(orderId,paid,{method='Contanti',paidAt=todayISO(),note='',forceVoidAll=false,context='list'}={}){
  if(!isAdmin()||orderPaidBusyId) return;
  orderPaidBusyId=orderId;
  document.querySelectorAll(`[data-order-paid-toggle="${orderId}"]`).forEach(el=>{el.disabled=true;});
  try{
    if(HAS_SUPABASE){
      await rpcOrFallback('set_order_paid',{
        p_order_id:orderId,p_paid:paid,p_method:method||'Contanti',
        p_paid_at:paidAt||todayISO(),p_note:note||null,p_force_void_all:Boolean(forceVoidAll)
      },async()=>setOrderPaidFallback(orderId,paid,{method,paidAt,note,forceVoidAll}));
      await loadData();
    }else{
      await setOrderPaidFallback(orderId,paid,{method,paidAt,note,forceVoidAll});
    }
    closeModal();
    toast(paid?'Ordine segnato pagato.':'Spunta Pagato rimossa: pagamenti annullati nello storico.');
    render();
    if(context==='admin') orderAdmin(orderId);
    else if(context==='details') orderDetails(orderId);
  }catch(err){
    toast(friendlyError(err));
    render();
  }finally{
    orderPaidBusyId=null;
  }
}
async function setOrderPaidFallback(orderId,paid,{method='Contanti',paidAt=todayISO(),note='',forceVoidAll=false}={}){
  const order=state.orders.find(o=>o.id===orderId);
  if(!order) throw new Error('Ordine inesistente.');
  if(paid&&order.status==='annullato') throw new Error('Un ordine annullato non può essere segnato pagato.');
  let invoices=orderInvoices(orderId);
  let active=invoices.filter(i=>i.status!=='annullata');
  if(paid){
    if(!active.length){
      const cancelled=invoices[0];
      if(cancelled){
        await dbUpdate('invoices',cancelled.id,{customer_id:order.customer_id,amount:Math.max(Number(cancelled.amount||0),Number(order.total||0)),paid_amount:0,status:'da_pagare',issue_date:cancelled.issue_date||paidAt,due_date:cancelled.due_date||paidAt});
      }else{
        await dbInsert('invoices',{customer_id:order.customer_id,order_id:order.id,number:'',issue_date:paidAt,due_date:paidAt,amount:Number(order.total||0),paid_amount:0,status:'da_pagare',notes:'Creata automaticamente dalla spunta Pagato ordine',created_from_order_paid:true});
      }
      invoices=orderInvoices(orderId); active=invoices.filter(i=>i.status!=='annullata');
    }
    let totalDue=active.reduce((a,i)=>a+Number(i.amount||0),0);
    if(totalDue<Number(order.total||0)&&active[0]){
      await dbUpdate('invoices',active[0].id,{amount:Number(active[0].amount||0)+(Number(order.total||0)-totalDue)});
      active=orderInvoices(orderId).filter(i=>i.status!=='annullata');
    }
    for(const invoice of active){
      const residual=roundMoney(Math.max(0,Number(invoice.amount||0)-Number(invoice.paid_amount||0)));
      if(residual>0){
        await dbInsert('payments',{invoice_id:invoice.id,customer_id:order.customer_id,order_id:order.id,amount:residual,method:method||'Contanti',paid_at:paidAt||todayISO(),notes:note||'Saldo ordine · spunta Pagato',source:'order_paid_checkbox',created_by:profile?.id||null});
      }
      await dbUpdate('invoices',invoice.id,{paid_amount:Number(invoice.amount||0),status:'pagata'});
    }
    return;
  }
  const payments=orderPayments(order).filter(p=>!p.voided_at);
  const checkboxPayments=payments.filter(p=>p.source==='order_paid_checkbox');
  const toVoid=forceVoidAll||!checkboxPayments.length?payments:checkboxPayments;
  for(const payment of toVoid){
    await dbUpdate('payments',payment.id,{voided_at:new Date().toISOString(),void_reason:note||'Spunta Pagato rimossa'});
  }
  for(const invoice of active){
    const paidAmount=roundMoney(state.payments.filter(p=>p.invoice_id===invoice.id&&!p.voided_at).reduce((a,p)=>a+Number(p.amount||0),0));
    await dbUpdate('invoices',invoice.id,{
      paid_amount:paidAmount,
      status:invoice.created_from_order_paid&&paidAmount<=0?'annullata':paidAmount>=Number(invoice.amount||0)?'pagata':paidAmount>0?'parzialmente_pagata':'da_pagare'
    });
  }
}

async function createInvoiceFromOrder(id){
  if(!isAdmin()) return;
  const order=state.orders.find(o=>o.id===id); if(!order) return;
  if(state.invoices.some(i=>i.order_id===id&&i.status!=='annullata')) return toast('Esiste già una fattura collegata a questo ordine.');
  if(state.invoices.some(i=>i.order_id===id)) return toast('Esiste una fattura annullata collegata: usa la spunta Pagato per riattivarla e saldare l’ordine.');
  if(!confirm(`Creare una fattura da ${euro(order.total)} per ${customerName(order.customer_id)}?`)) return;
  try{
    await dbInsert('invoices',{customer_id:order.customer_id,order_id:order.id,number:'',issue_date:todayISO(),due_date:addDaysISO(todayISO(),30),amount:Number(order.total||0),paid_amount:0,status:'da_pagare',notes:'Generata da ordine del '+fmtDate(order.created_at)});
    if(HAS_SUPABASE) await loadData();
    toast('Fattura creata da completare con numero e scadenza.'); closeModal(); go('invoices');
  }catch(e){toast(friendlyError(e));}
}
async function cancelOwnOrder(id){ if(!confirm('Annullare questo ordine? Sparirà subito dalla tua area.'))return; try{await dbUpdate('orders',id,{status:'annullato'}); removeCancelledOrderFromUi(id); if(HAS_SUPABASE) await loadData(); removeCancelledOrderFromUi(id); toast('Ordine annullato e rimosso.'); render();}catch(e){toast(friendlyError(e));} }
function printDocument(title,body){
  const w=window.open('','_blank'); if(!w) return toast('Consenti le finestre pop-up per stampare.');
  w.document.write(`<!doctype html><html lang="it"><head><meta charset="utf-8"><title>${esc(title)}</title><style>body{font-family:Arial,sans-serif;color:#111;margin:32px}header{display:flex;gap:18px;align-items:center;border-bottom:3px solid #c9a24b;padding-bottom:14px}img{width:150px;height:90px;object-fit:contain;background:#000}table{width:100%;border-collapse:collapse;margin:18px 0}th,td{border:1px solid #bbb;padding:8px;text-align:left;overflow-wrap:normal;word-break:normal;hyphens:none}h1,h2,h3,p,strong,span{overflow-wrap:normal;word-break:normal;hyphens:none}.muted{color:#555}.big{font-size:22px;font-weight:800}@media print{button{display:none}}</style></head><body><header><img src="${location.origin}${location.pathname.replace(/[^/]*$/,'')}assets/logo-originale.jpg"><div><h1>Menja i Mut — Pizza Lab</h1><p>Base pizza precotta artigianale · Alghero</p></div></header>${body}<p class="muted">Documento generato dal Gestionale Menja i Mut il ${fmtDate(todayISO())}. Verificare dati fiscali/etichetta con consulente prima dell’uso ufficiale.</p><button onclick="print()">Stampa / salva PDF</button></body></html>`);
  w.document.close();
}
function printOrder(id){ const o=state.orders.find(x=>x.id===id); if(!o||isCancelledOrder(o)){ removeCancelledOrderFromUi(id); return; } const items=state.order_items.filter(i=>i.order_id===id); const lots=state.lot_allocations.filter(a=>a.order_id===id).map(a=>allocationLotCode(a)).join(', ');
 printDocument('Conferma ordine',`<h2>Conferma ordine</h2><p><strong>Cliente:</strong> ${esc(customerName(o.customer_id))}<br><strong>Data richiesta:</strong> ${fmtDate(o.requested_date)}${isAdmin()&&o.time_slot?' · '+esc(o.time_slot):''}<br><strong>Modalità:</strong> ${esc(o.fulfillment)}<br><strong>Stato:</strong> ${esc(o.status)}<br><strong>Lotti:</strong> ${esc(lots||'da assegnare')}</p><table><tr><th>Prodotto</th><th>Quantità</th><th>Prezzo</th><th>Totale</th></tr>${items.map(i=>`<tr><td>${esc(i.product_name)}${i.custom_price_applied?`<br><span class="muted">Prezzo personalizzato${i.discount_percent_snapshot?' · sconto '+String(i.discount_percent_snapshot).replace('.',',')+'%':''}${i.list_unit_price?' · listino '+euro(i.list_unit_price):''}${i.price_note_snapshot?' · '+esc(i.price_note_snapshot):''}</span>`:''}</td><td>${i.quantity}</td><td>${euro(i.unit_price)}</td><td>${euro(i.quantity*i.unit_price)}</td></tr>`).join('')}</table><p>Subtotale ${euro(o.subtotal)} · IVA ${euro(o.vat_total)} · <span class="big">Totale ${euro(o.total)}</span></p><p>${esc(o.notes||'')}</p>`); }
function printDelivery(id){ const d=state.deliveries.find(x=>x.id===id); if(!d||d.hidden_at)return; const o=state.orders.find(x=>x.id===d.order_id); if(o&&isCancelledOrder(o)){ removeCancelledOrderFromUi(o.id); return; } const items=o?state.order_items.filter(i=>i.order_id===o.id):[]; const lots=o?state.lot_allocations.filter(a=>a.order_id===o.id).map(a=>`${allocationLotCode(a)} ×${a.quantity}`).join(', '):'';
 printDocument('DDT Menja i Mut',`<h2>Documento di trasporto</h2><p><strong>DDT:</strong> ${esc(d.ddt_number||'da numerare')}<br><strong>Data:</strong> ${fmtDate(d.scheduled_date)} ${esc(d.time_slot||'')}<br><strong>Destinatario:</strong> ${esc(customerName(d.customer_id))}<br><strong>Indirizzo:</strong> ${esc(d.address||'ritiro in sede')}<br><strong>Lotti:</strong> ${esc(lots||'—')}</p><table><tr><th>Prodotto</th><th>Quantità</th></tr>${items.map(i=>`<tr><td>${esc(i.product_name)}</td><td>${i.quantity}</td></tr>`).join('')}</table><p>Firma mittente __________________ &nbsp;&nbsp; Firma destinatario __________________</p>`); }
function lotTrace(id){ void opsShowBaseQr(id,false); }
async function toggleHaccpClose(id){ const d=state.haccp_days.find(x=>x.id===id); await dbUpdate('haccp_days',id,{closed:!d.closed,closed_at:!d.closed?new Date().toISOString():null}); toast(!d.closed?'Giornata HACCP chiusa e salvata.':'Giornata HACCP riaperta.'); render(); }
function printHaccpDay(){ const day=state.haccp_days.find(d=>d.day===haccpDate); const checks=day?state.haccp_checks.filter(c=>c.day_id===day.id):[];
 printDocument('HACCP '+haccpDate,`<h2>Checklist HACCP ${fmtDate(haccpDate)}</h2><table><tr><th>Attrezzatura</th><th>Controllo</th><th>Esito</th><th>Valore</th><th>Note</th></tr>${checks.map(c=>{const i=state.haccp_items.find(x=>x.id===c.item_id);return `<tr><td>${esc(i?.equipment||'')}</td><td>${esc(i?.check_type||'')}</td><td>${c.done===true?'Fatto':c.done===false?'Non fatto':'—'}</td><td>${esc(c.value||'')}</td><td>${esc(c.notes||'')}</td></tr>`;}).join('')}</table>`); }
function costMarginCards(orders,basesSold){
  const product=mainProduct()||{}; const unitCost=Number(product.unit_cost||0)+Number(product.packaging_cost||0);
  const orderIds=new Set(orders.map(o=>o.id));
  const avgPriceForType=type=>{const rows=state.order_items.filter(i=>orderIds.has(i.order_id)&&state.customers.find(c=>c.id===state.orders.find(o=>o.id===i.order_id)?.customer_id)?.type===type);const qty=rows.reduce((a,i)=>a+Number(i.quantity||0),0);return qty?rows.reduce((a,i)=>a+Number(i.quantity||0)*Number(i.unit_price||0),0)/qty:standardUnitPrice(type,product);};
  const avgBusiness=dashboardAggregates?Number(dashboardAggregates.avg_price_business||3):avgPriceForType('azienda');
  const avgPrivate=dashboardAggregates?Number(dashboardAggregates.avg_price_private||3.5):avgPriceForType('privato');
  const revenueNet=dashboardAggregates?Number(dashboardAggregates.revenue_net_valid||0):orders.reduce((a,o)=>a+Number(o.subtotal||o.total||0),0); const estCost=basesSold*unitCost; const margin=revenueNet-estCost;
  return `<section class="section"><div class="section-head"><h2>Costi e margini stimati</h2><button onclick="go('products')">Imposta costo base</button></div><div class="grid">
  ${clickableCard({icon:'products',title:'Costo per base',value:euro(unitCost),sub:'produzione + packaging, da scheda prodotto',action:"go('products')",label:'Apri scheda prodotto e costo base'})}
  ${clickableCard({icon:'customers',title:'Margine aziende',value:euro(avgBusiness-unitCost),sub:'prezzo medio reale '+euro(avgBusiness)+' + IVA (listino 3,00 €)',action:"go('products')",label:'Apri prodotti e margine aziende'})}
  ${clickableCard({icon:'fidelity',title:'Margine privati',value:euro(avgPrivate-unitCost),sub:'prezzo medio reale '+euro(avgPrivate)+' (listino 3,50 €), prima di imposte/costi fissi',action:"go('products')",label:'Apri prodotti e margine privati'})}
  ${clickableCard({icon:'stats',title:'Margine ordini stimato',value:euro(margin),sub:'ricavi netti ordini − costo basi stimato',action:"go('invoices')",label:'Apri fatture e margine ordini'})}</div>
  ${unitCost?'' : '<div class="notice" style="margin-top:12px">Inserisci costo produzione e packaging nella scheda prodotto per margini reali.</div>'}</section>`;
}
async function exportCsv(kind){
  const previous={};
  try{
    if(HAS_SUPABASE){
      toast('Preparazione CSV completo a pagine…');
      const needed={ordini:['orders','order_items','lot_allocations','lots','customers','invoices','payments'],
        clienti:['customers','customer_product_prices','products'],lotti:['lots','products'],
        fidelity:['fidelity_transactions','customers','orders']}[kind]||[];
      for(const table of needed){ previous[table]=state[table]; state[table]=await fetchAllRowsPaginated(table,{order:null}); }
      state.products=sortedProducts();
    }
    let rows=[];
    if(kind==='ordini') rows=[['creato_il','data_richiesta','cliente','tipo','stato','modalita','basi','prezzo_unitario','listino','sconto_percentuale','subtotale','iva','totale','stato_pagamento','pagato','residuo','lotti','note'],...visibleOrders().map(o=>{const items=state.order_items.filter(i=>i.order_id===o.id);const first=items[0]||{};return [o.created_at,o.requested_date,customerName(o.customer_id),state.customers.find(c=>c.id===o.customer_id)?.type||'',o.status,o.fulfillment,items.reduce((a,i)=>a+Number(i.quantity||0),0),first.unit_price??'',first.list_unit_price??'',first.discount_percent_snapshot??'',o.subtotal,o.vat_total,o.total,orderPaymentInfo(o).status,orderPaymentInfo(o).paidAmount,orderPaymentInfo(o).residual,state.lot_allocations.filter(a=>a.order_id===o.id).map(a=>allocationLotCode(a)+' x'+a.quantity).join(' | '),o.notes||''];})];
    if(kind==='clienti') rows=[['nome','tipo','telefono','email','indirizzo','prezzo_base','listino_base','sconto_percentuale','nota_prezzo'],...state.customers.map(c=>{const e=effectivePrice(c,mainProduct());return [c.name,c.type,c.phone,c.email,c.delivery_address||c.address,e.unit,e.list,e.hasCustom?e.discountPercent:'',e.note];})];
    if(kind==='lotti') rows=[['codice','prodotto','produzione','scadenza','disponibili','stato'],...state.lots.map(l=>[l.code,productName(l.product_id),l.production_date,l.expiry_date,l.quantity_available,l.status])];
    if(kind==='fidelity') rows=[['data','cliente_privato','movimento','punti','saldo','ordine','motivo','premio'],...fidelityTransactions().filter(t=>state.customers.find(c=>c.id===t.customer_id)?.type==='privato').map(t=>[t.created_at,customerName(t.customer_id),fidelityTypeLabel(t.type),t.points,t.balance_after,t.order_id||'',t.reason||'',t.reward_description||''])];
    download(kind+'-menja-i-mut.csv',rows.map(r=>r.map(csvCell).join(';')).join('\n'),'text/csv');
  }catch(e){ toast('CSV non riuscito: '+friendlyError(e)); }
  finally{ for(const [table,rows] of Object.entries(previous)) state[table]=rows; state.products=sortedProducts(); }
}

/* ---------- Controlli e QR: migliorie operative ---------- */
let opsTab='qr';
let opsScanStream=null, opsScanTimer=null;
let opsInventorySessionId=null;
let opsBackupReport=null;
function opsMigrationNotice(){
  return operationsMigrationMissing?'<div class="notice error"><strong>Un passaggio manca:</strong> esegui una volta la migrazione Supabase <strong>20261231_migliorie_operative.sql</strong>. QR, etichette e calcoli restano visibili; salvataggi inventario/richiamo/ricorrenze/solleciti sono bloccati finché la migrazione non è attiva.</div>':'';
}
function opsRequireMigration(){
  if(HAS_SUPABASE&&operationsMigrationMissing) throw new Error('Esegui prima la migrazione 20261231_migliorie_operative.sql su Supabase.');
}
function opsIsBlocked(row){ return ['blocked','recall'].includes(row?.recall_status)||row?.status==='bloccato'; }
function opsRecallLabel(row){
  return {recall:'RICHIAMO',blocked:'Bloccato',closed:'Chiuso',none:'Libero'}[row?.recall_status||'none']||'Libero';
}
/* QR lotto: contiene SOLO un riferimento sicuro (indirizzo app + id lotto),
   mai dati impasto/ingredienti/clienti. Scansionandolo con la fotocamera si
   apre il gestionale: la scheda completa compare solo dopo login admin
   (dati letti da Supabase con RLS). Se l'indirizzo fosse troppo lungo per il
   QR locale (versioni 1-6) si usa il riferimento testuale MENJA1, letto
   dallo scanner interno. I vecchi QR MENJA1 restano validi. */
function opsQrPayload(kind,id,code){
  try{
    const url=location.origin+location.pathname+'?'+(kind==='base'?'l':'m')+'='+encodeURIComponent(id)+'#operations';
    if(url.length<=100) return url;
  }catch(_){}
  return 'MENJA1|'+(kind==='base'?'BASE':'ING')+'|'+id+'|'+String(code||'').replaceAll('|','/');
}
function opsBasePayload(lot){ return opsQrPayload('base',lot.id,lot.code); }
function opsIngredientPayload(lot){ return opsQrPayload('ingredient',lot.id,lot.supplier_lot_code); }
let pendingQrOpen=null;
function opsCapturePendingQr(){
  try{
    const q=new URLSearchParams(location.search);
    const base=q.get('l'), ing=q.get('m');
    if(base) pendingQrOpen={kind:'base',id:base};
    else if(ing) pendingQrOpen={kind:'ingredient',id:ing};
    if(pendingQrOpen) sessionStorage.setItem('menja-pending-qr',JSON.stringify(pendingQrOpen));
    else { const saved=JSON.parse(sessionStorage.getItem('menja-pending-qr')||'null'); if(saved?.id) pendingQrOpen=saved; }
  }catch(_){}
}
function opsClearPendingQr(){
  pendingQrOpen=null;
  try{ sessionStorage.removeItem('menja-pending-qr'); }catch(_){}
  try{ if(/[?&][lm]=/.test(location.search)) history.replaceState(null,'',location.pathname+'#operations'); }catch(_){}
}
function opsMaybeOpenPendingQr(){
  if(!pendingQrOpen||!profile?.approved) return;
  const pending=pendingQrOpen; opsClearPendingQr();
  if(!isAdmin()){ toast('Scheda lotto riservata all’amministratore: accedi con l’account admin per vedere impasto e lotti ingredienti.'); return; }
  const needRender=section!=='operations';
  section='operations'; opsTab='qr';
  if(needRender) render();
  if(pending.kind==='base') void opsShowBaseQr(pending.id,true);
  else void opsShowIngredientQr(pending.id,true);
}

/* QR locale (byte mode, ECC M, versioni 1-6): nessun servizio esterno,
   funziona anche offline e non invia codici lotto a terzi. */
const QR_M_TABLE=[
  null,
  {data:16,ec:10,blocks:1,align:[],remainder:0},
  {data:28,ec:16,blocks:1,align:[6,18],remainder:7},
  {data:44,ec:26,blocks:1,align:[6,22],remainder:7},
  {data:64,ec:18,blocks:2,align:[6,26],remainder:7},
  {data:86,ec:24,blocks:2,align:[6,30],remainder:7},
  {data:108,ec:16,blocks:4,align:[6,34],remainder:7}
];
const QR_EXP=new Array(512), QR_LOG=new Array(256);
(()=>{let x=1;for(let i=0;i<255;i++){QR_EXP[i]=x;QR_LOG[x]=i;x<<=1;if(x&0x100)x^=0x11d;}for(let i=255;i<512;i++)QR_EXP[i]=QR_EXP[i-255];})();
function qrGfMul(a,b){ return a&&b?QR_EXP[QR_LOG[a]+QR_LOG[b]]:0; }
function qrRsGenerator(degree){
  let poly=[1];
  for(let i=0;i<degree;i++){
    const next=new Array(poly.length+1).fill(0);
    for(let j=0;j<poly.length;j++){
      next[j]^=qrGfMul(poly[j],QR_EXP[i]);
      next[j+1]^=poly[j];
    }
    poly=next;
  }
  return poly;
}
function qrRsRemainder(data,degree){
  const gen=qrRsGenerator(degree), result=new Array(degree).fill(0);
  for(const byte of data){
    const factor=byte^result.shift(); result.push(0);
    for(let i=0;i<degree;i++) result[i]^=qrGfMul(gen[degree-1-i],factor);
  }
  return result;
}
function qrMatrix(text){
  const bytes=[...new TextEncoder().encode(String(text||''))];
  let version=0;
  for(let v=1;v<=6;v++){ if(4+8+bytes.length*8<=QR_M_TABLE[v].data*8){version=v;break;} }
  if(!version) throw new Error('Codice QR troppo lungo.');
  const spec=QR_M_TABLE[version], bits=[];
  const push=(value,length)=>{for(let i=length-1;i>=0;i--)bits.push((value>>>i)&1);};
  push(0b0100,4); push(bytes.length,8); bytes.forEach(b=>push(b,8));
  push(0,Math.min(4,spec.data*8-bits.length));
  while(bits.length%8)bits.push(0);
  const data=[]; for(let i=0;i<bits.length;i+=8)data.push(parseInt(bits.slice(i,i+8).join(''),2));
  for(let pad=0;data.length<spec.data;pad++)data.push(pad%2?0x11:0xec);
  const perBlock=spec.data/spec.blocks, blocks=[], ecs=[];
  for(let i=0;i<spec.blocks;i++){
    const block=data.slice(i*perBlock,(i+1)*perBlock);
    blocks.push(block); ecs.push(qrRsRemainder(block,spec.ec));
  }
  const codewords=[];
  for(let i=0;i<perBlock;i++)for(const b of blocks)codewords.push(b[i]);
  for(let i=0;i<spec.ec;i++)for(const e of ecs)codewords.push(e[i]);
  const finalBits=[];
  codewords.forEach(b=>{for(let i=7;i>=0;i--)finalBits.push((b>>>i)&1);});
  for(let i=0;i<spec.remainder;i++)finalBits.push(0);

  const size=17+version*4;
  const modules=Array.from({length:size},()=>new Array(size).fill(null));
  const reserved=Array.from({length:size},()=>new Array(size).fill(false));
  const set=(x,y,value,reserve=true)=>{ if(x>=0&&y>=0&&x<size&&y<size){modules[y][x]=value;if(reserve)reserved[y][x]=true;} };
  const finder=(x0,y0)=>{
    for(let y=-1;y<=7;y++)for(let x=-1;x<=7;x++){
      const xx=x0+x,yy=y0+y;
      if(xx<0||yy<0||xx>=size||yy>=size)continue;
      const dark=(x>=0&&x<=6&&(y===0||y===6))||(y>=0&&y<=6&&(x===0||x===6))||(x>=2&&x<=4&&y>=2&&y<=4);
      set(xx,yy,dark?1:0);
    }
  };
  finder(0,0); finder(size-7,0); finder(0,size-7);
  for(let i=8;i<size-8;i++){ set(i,6,i%2?0:1); set(6,i,i%2?0:1); }
  for(const cy of spec.align)for(const cx of spec.align){
    if((cx<9&&cy<9)||(cx>size-10&&cy<9)||(cx<9&&cy>size-10))continue;
    for(let y=-2;y<=2;y++)for(let x=-2;x<=2;x++)
      set(cx+x,cy+y,(Math.max(Math.abs(x),Math.abs(y))!==1)?1:0);
  }
  set(8,size-8,1);
  // Riserva aree formato.
  for(let i=0;i<9;i++){ if(i!==6){reserved[8][i]=true;reserved[i][8]=true;} }
  for(let i=0;i<8;i++){ reserved[8][size-1-i]=true; reserved[size-1-i][8]=true; }
  reserved[size-8][8]=true;

  let bitIndex=0, upward=true;
  for(let right=size-1;right>=1;right-=2){
    if(right===6)right=5;
    for(let vertical=0;vertical<size;vertical++){
      const y=upward?size-1-vertical:vertical;
      for(const x of [right,right-1]){
        if(reserved[y][x])continue;
        let bit=finalBits[bitIndex++]||0;
        if((x+y)%2===0)bit^=1; // maschera 0
        modules[y][x]=bit;
      }
    }
    upward=!upward;
  }
  // Formato ECC M (00) + maschera 0, BCH e XOR standard.
  let formatData=0;
  let rem=formatData;
  for(let i=0;i<10;i++)rem=(rem<<1)^(((rem>>>9)&1)?0x537:0);
  const format=((formatData<<10)|(rem&0x3ff))^0x5412;
  const fbit=i=>(format>>>i)&1;
  for(let i=0;i<=5;i++)set(8,i,fbit(i));
  set(8,7,fbit(6)); set(8,8,fbit(7)); set(7,8,fbit(8));
  for(let i=9;i<15;i++)set(14-i,8,fbit(i));
  for(let i=0;i<8;i++)set(size-1-i,8,fbit(i));
  for(let i=8;i<15;i++)set(8,size-15+i,fbit(i));
  set(8,size-8,1);
  return modules;
}
function qrSvg(text,size=180,label='Codice QR'){
  const m=qrMatrix(text), n=m.length, quiet=4, total=n+quiet*2;
  let path='';
  m.forEach((row,y)=>row.forEach((v,x)=>{if(v)path+=`M${x+quiet} ${y+quiet}h1v1h-1z`;}));
  return `<svg class="ops-qr" width="${size}" height="${size}" viewBox="0 0 ${total} ${total}" role="img" aria-label="${esc(label)}"><rect width="${total}" height="${total}" fill="#fff"/><path d="${path}" fill="#000"/></svg>`;
}

function opsTabs(){
  const tabs=[['qr','QR e scansione'],['recall','Blocco / richiamo'],['inventory','Inventario'],['collections','Incassi'],['recurring','Ricorrenti aziende'],['labels','Etichette']];
  return `<div class="ops-tabs" role="tablist" aria-label="Controlli operativi">${tabs.map(([id,label])=>`<button type="button" role="tab" aria-selected="${opsTab===id}" class="${opsTab===id?'primary':''}" onclick="opsTab='${id}';render()">${label}</button>`).join('')}</div>`;
}
function viewOperations(){
  if(!isAdmin()) return '<div class="card">Sezione riservata all’amministratore.</div>';
  const body={qr:opsQrView,recall:opsRecallView,inventory:opsInventoryView,collections:opsCollectionsView,recurring:opsRecurringView,labels:opsLabelsView}[opsTab]||opsQrView;
  return `<section class="ops-page"><div class="ingredients-hero"><div><h2>Controlli e QR</h2><p>Strumenti rapidi di laboratorio: scansione lotti, sicurezza, conteggi, incassi e ricorrenze.</p></div></div>${opsMigrationNotice()}${opsTabs()}${body()}</section>`;
}
function opsQrView(){
  const base=[...state.lots].sort((a,b)=>String(a.expiry_date).localeCompare(String(b.expiry_date))).slice(0,30);
  const ing=[...state.ingredient_lots].sort((a,b)=>String(a.expiry_date||'9999').localeCompare(String(b.expiry_date||'9999'))).slice(0,30);
  return `<div class="ops-grid">
    <section class="card ops-card"><h3>Scansiona un lotto</h3>
      <p class="muted">Usa la fotocamera se il browser la supporta, oppure scansiona il QR stampato con la fotocamera del telefono: si apre il gestionale e, dopo il login amministratore, la scheda completa con dati impasto e lotti ingredienti. In alternativa incolla il codice QR o scrivi il codice lotto.</p>
      <div class="ops-scan-box"><video id="opsScanVideo" playsinline muted hidden></video><div id="opsScanPlaceholder">Fotocamera non avviata</div></div>
      <div class="row"><button class="primary" onclick="opsStartScan()">Avvia fotocamera</button><button onclick="opsStopScan()">Ferma</button></div>
      <form class="form-grid" onsubmit="event.preventDefault();opsOpenScannedCode(this.code.value)">
        <label class="full">Codice QR o codice lotto<input name="code" autocomplete="off" placeholder="Es. L-20261231-001 oppure incolla il link QR"></label>
        <div class="full"><button class="primary">Apri lotto</button></div>
      </form>
    </section>
    <section class="card ops-card"><h3>Stampa QR lotti</h3>
      <p class="muted">Scegli un lotto: QR grande, scheda completa impasto/ingredienti, etichetta cliente e stampa copie. Il QR contiene solo il riferimento al lotto, nessun dato sensibile.</p>
      <label>Lotto basi<select id="opsBaseLotSelect">${base.map(l=>`<option value="${l.id}">${esc(l.code)} · ${esc(productName(l.product_id))} · scad. ${fmtDate(l.expiry_date)} · disp. ${l.quantity_available}</option>`).join('')}</select></label>
      <div class="row"><button class="primary" onclick="opsShowBaseQr(document.getElementById('opsBaseLotSelect').value)">Mostra QR basi</button><button onclick="opsPrintQrSheet('base',document.getElementById('opsBaseLotSelect').value)">Stampa copie</button></div>
      <label>Materia prima<select id="opsIngredientLotSelect">${ing.map(l=>{const i=state.ingredients.find(x=>x.id===l.ingredient_id);return `<option value="${l.id}">${esc(i?.name||'Ingrediente')} · ${esc(l.supplier_lot_code)} · scad. ${fmtDate(l.expiry_date)} · disp. ${fmtQty(l.quantity_available)} ${esc(i?.unit||'')}</option>`;}).join('')}</select></label>
      <div class="row"><button class="primary" onclick="opsShowIngredientQr(document.getElementById('opsIngredientLotSelect').value)">Mostra QR materia prima</button><button onclick="opsPrintQrSheet('ingredient',document.getElementById('opsIngredientLotSelect').value)">Stampa copie</button></div>
    </section>
  </div>`;
}
async function opsStartScan(){
  const video=document.getElementById('opsScanVideo'), ph=document.getElementById('opsScanPlaceholder');
  if(!('BarcodeDetector' in window)||!navigator.mediaDevices?.getUserMedia){
    toast('Scansione camera non supportata da questo browser: usa il codice manuale qui sotto.');
    if(ph)ph.textContent='Camera non supportata: inserisci il codice manualmente.';
    return;
  }
  try{
    opsStopScan();
    opsScanStream=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'}},audio:false});
    video.srcObject=opsScanStream; video.hidden=false; if(ph)ph.hidden=true;
    await video.play();
    const detector=new BarcodeDetector({formats:['qr_code']});
    const tick=async()=>{
      if(!opsScanStream)return;
      try{
        const codes=await detector.detect(video);
        if(codes?.[0]?.rawValue){ const value=codes[0].rawValue; opsStopScan(); opsOpenScannedCode(value); return; }
      }catch(_){}
      opsScanTimer=setTimeout(tick,350);
    };
    tick();
  }catch(e){ toast('Fotocamera non disponibile: '+friendlyError(e)); }
}
function opsStopScan(){
  if(opsScanTimer)clearTimeout(opsScanTimer); opsScanTimer=null;
  if(opsScanStream)opsScanStream.getTracks().forEach(t=>t.stop());
  opsScanStream=null;
  const video=document.getElementById('opsScanVideo'), ph=document.getElementById('opsScanPlaceholder');
  if(video){video.pause?.();video.srcObject=null;video.hidden=true;}
  if(ph){ph.hidden=false;ph.textContent='Fotocamera non avviata';}
}
function opsOpenScannedCode(raw){
  const value=String(raw||'').trim();
  if(!value)return toast('Inserisci o scansiona un codice.');
  if(!isAdmin())return toast('Scheda lotto riservata all’amministratore.');
  try{
    const url=new URL(value);
    const base=url.searchParams.get('l'), ing=url.searchParams.get('m');
    if(base) return opsShowBaseQr(base,true);
    if(ing) return opsShowIngredientQr(ing,true);
  }catch(_){}
  const parts=value.split('|');
  if(parts[0]==='MENJA1'&&parts[1]==='BASE') return opsShowBaseQr(parts[2],true);
  if(parts[0]==='MENJA1'&&parts[1]==='ING') return opsShowIngredientQr(parts[2],true);
  const base=state.lots.find(l=>String(l.code).toLowerCase()===value.toLowerCase());
  if(base)return opsShowBaseQr(base.id,true);
  const ing=state.ingredient_lots.find(l=>String(l.supplier_lot_code).toLowerCase()===value.toLowerCase());
  if(ing)return opsShowIngredientQr(ing.id,true);
  toast('Lotto non trovato: controlla codice o aggiorna i dati.');
}
function opsAffectedBaseCustomers(lotId){
  const map=new Map();
  for(const a of state.lot_allocations.filter(x=>x.lot_id===lotId)){
    const o=state.orders.find(x=>x.id===a.order_id);
    if(!o||isCancelledOrder(o))continue;
    const key=o.customer_id;
    const row=map.get(key)||{customer_id:key,customer_name:customerName(key),quantity:0,orders:[]};
    row.quantity+=Number(a.quantity||0);
    row.orders.push({id:o.id,date:o.requested_date,status:o.status,quantity:a.quantity,delivered:allocationIsDelivered(a)});
    map.set(key,row);
  }
  return [...map.values()];
}
function opsAffectedIngredientCustomers(lotId){
  const productionIds=new Set(state.production_ingredient_usages.filter(u=>u.ingredient_lot_id===lotId).map(u=>u.production_id));
  const baseLots=state.lots.filter(l=>productionIds.has(l.production_id));
  const map=new Map();
  for(const lot of baseLots)for(const row of opsAffectedBaseCustomers(lot.id)){
    const current=map.get(row.customer_id)||{...row,quantity:0,orders:[],base_lots:[]};
    current.quantity+=row.quantity; current.orders.push(...row.orders); current.base_lots.push(lot.code);
    map.set(row.customer_id,current);
  }
  return [...map.values()];
}
function opsAffectedHtml(rows){
  if(!rows.length)return '<div class="empty">Nessun cliente coinvolto nelle assegnazioni registrate.</div>';
  return table(['Cliente','Basi','Ordini','Stato'],rows.map(r=>`<tr><td><strong>${esc(r.customer_name)}</strong>${r.base_lots?'<br><span class="muted">Lotti basi: '+esc([...new Set(r.base_lots)].join(', '))+'</span>':''}</td><td>${r.quantity}</td><td>${r.orders.map(o=>fmtDate(o.date)+' · '+o.quantity).join('<br>')}</td><td>${r.orders.some(o=>o.delivered)?'<span class="pill red">già consegnato/ritirato</span>':'<span class="pill">non ancora consegnato</span>'}</td></tr>`));
}

/* ---------- Scheda completa lotto basi (apertura QR) ----------
   Mostra TUTTI i dati dell'impasto: calcolatore parametri/risultati, miscela
   farine %, ingredienti selezionati, quantità usate/perse e lotti materie
   prime con fornitore/scadenza, buste/assorbitori, fasi/timer, responsabile,
   note e tracciabilità clienti. Solo admin autenticato: il QR contiene solo
   il riferimento, i dati arrivano da Supabase sotto RLS. */
function opsSheetNum(v,unit=''){ return v===null||v===undefined||v===''?'—':fmtQty(v)+(unit?' '+esc(unit):''); }
function opsSheetGrams(g){
  if(g===null||g===undefined||g==='') return '—';
  const n=Number(g);
  return fmtQty(n)+' g'+(Math.abs(n)>=1000?' ('+fmtQty(Math.round(n)/1000)+' kg)':'');
}
function opsUsageInfo(u){
  const lot=state.ingredient_lots.find(x=>x.id===u.ingredient_lot_id);
  const ing=state.ingredients.find(x=>x.id===(lot?.ingredient_id||u.ingredient_id_snapshot));
  const name=ing?.name||u.ingredient_name_snapshot||'Ingrediente eliminato';
  return {u,lot,ing,name,unit:ing?.unit||u.unit_snapshot||'',
    supplier:(ing?ingredientSupplierName(ing):'')||u.supplier_snapshot||'—',
    lotCode:lot?.supplier_lot_code||u.supplier_lot_code_snapshot||'Lotto eliminato',
    expiry:lot?.expiry_date||u.lot_expiry_date_snapshot||null,
    received:lot?.received_date||u.lot_received_date_snapshot||null,
    packagingRole:prodPackagingRole(ing||{name})};
}
function opsSelectedInfo(sel,production,lot){
  const ing=state.ingredients.find(x=>x.id===(sel.ingredient_id||sel.id));
  const produced=Number(production?.produced_quantity||lot?.quantity_initial||0);
  const per=Number(sel.quantity_per_base||0);
  const total=sel.quantity_total!==null&&sel.quantity_total!==undefined?Number(sel.quantity_total):(per&&produced?prodRound(per*produced):null);
  return {sel,ing,name:sel.name||sel.ingredient_name||ing?.name||'Ingrediente',unit:sel.unit||ing?.unit||'',per,total,
    doughRole:sel.dough_role||null,blendPercent:sel.blend_percent??null,
    packagingRole:sel.packaging_role||prodPackagingRole(ing||{name:sel.name||''})};
}
function opsRoleLabel(info){
  if(info.packagingRole) return PACKAGING_ROLE_LABELS[info.packagingRole]+' · confezionamento';
  if(info.doughRole==='flour') return 'Farina · miscela '+(info.blendPercent!==null?fmtQty(info.blendPercent)+'%':'');
  if(info.doughRole&&DOUGH_ROLE_LABELS[info.doughRole]) return DOUGH_ROLE_LABELS[info.doughRole]+' · calcolatore impasto';
  return 'Ingrediente ricetta';
}
function opsBaseLotSheetHtml(lot,{print=false}={}){
  const production=state.productions.find(p=>p.id===lot.production_id)||null;
  const product=state.products.find(p=>p.id===lot.product_id);
  const usages=production?state.production_ingredient_usages.filter(u=>u.production_id===production.id).map(opsUsageInfo):[];
  const doughUsages=usages.filter(x=>!x.packagingRole);
  const packUsages=usages.filter(x=>x.packagingRole);
  const selected=(Array.isArray(production?.selected_ingredients)?production.selected_ingredients:[]).map(sel=>opsSelectedInfo(sel,production,lot));
  const dough=production?.dough_calculation||null;
  const params=dough?.params||{}, outputs=dough?.outputs||null;
  const blendEntries=Object.entries(dough?.blend||{}).filter(([,b])=>b?.selected);
  const affected=opsAffectedBaseCustomers(lot.id);
  const notesRaw=String(production?.notes||'');
  const phaseLine=notesRaw.split('\n').find(line=>line.startsWith('Fasi:'))||'';
  const notes=notesRaw.split('\n').filter(line=>line&&!line.startsWith('Fasi:')).join('\n');
  const kv=(label,value)=>`<div class="ops-sheet-kv"><span>${label}</span><strong>${value}</strong></div>`;
  const usageRows=rows=>rows.map(x=>`<tr><td><strong>${esc(x.name)}</strong>${x.u.source_deleted_at?'<br><span class="muted">snapshot storico</span>':''}</td><td>${esc(x.supplier)}</td><td><strong>${esc(x.lotCode)}</strong><br><span class="muted">arrivato ${x.received?fmtDate(x.received):'—'} · scad. ${x.expiry?fmtDate(x.expiry):'—'}</span></td><td>${opsSheetNum(x.u.quantity_used,x.unit)}</td><td>${Number(x.u.quantity_lost||0)?opsSheetNum(x.u.quantity_lost,x.unit)+(x.u.loss_reason?'<br><span class="muted">'+esc(x.u.loss_reason)+'</span>':''):'—'}</td><td>${opsSheetNum(Number(x.u.quantity_used||0)+Number(x.u.quantity_lost||0),x.unit)}</td></tr>`);
  const selectedWithoutUsage=selected.filter(info=>!usages.some(x=>(x.ing?.id||x.u.ingredient_id_snapshot)===(info.ing?.id||info.sel.ingredient_id)));
  let html=`<div class="ops-sheet">
  <section class="ops-sheet-section"><h3>Prodotto e lotto</h3><div class="ops-sheet-grid">
    ${kv('Prodotto',esc(product?.name||productName(lot.product_id)))}
    ${kv('Formato',esc(product?.format||'Ø 30 cm'))}
    ${kv('Lotto basi','<strong>'+esc(lot.code)+'</strong>')}
    ${kv('Produzione',fmtDate(lot.production_date))}
    ${kv('Scadenza','<strong>'+fmtDate(lot.expiry_date)+'</strong>')}
    ${kv('Basi prodotte / iniziali',opsSheetNum(production?.produced_quantity??lot.quantity_initial,'pz'))}
    ${kv('Basi pianificate',production?opsSheetNum(production.planned_quantity,'pz'):'—')}
    ${kv('Scarti',production?opsSheetNum(production.waste_quantity||0,'pz'):'—')}
    ${kv('Disponibili ora',opsSheetNum(lot.quantity_available,'pz'))}
    ${kv('Stato lotto',statusPill(lot.status)+' · '+esc(opsRecallLabel(lot)))}
    ${kv('Stato produzione',production?esc(String(production.status||'').replaceAll('_',' ')):'—')}
    ${kv('Responsabile',esc(production?.responsible||'—'))}
  </div>
  ${lot.block_reason?'<div class="notice error"><strong>Motivo blocco/richiamo:</strong> '+esc(lot.block_reason)+'</div>':''}
  ${production?'':'<div class="notice"><strong>Produzione non collegata o non più presente:</strong> per questo lotto non sono registrati dati impasto.</div>'}
  </section>`;
  if(production){
    html+=`<section class="ops-sheet-section"><h3>Calcolo impasto</h3>`;
    if(dough&&dough.enabled!==false){
      html+=`<div class="ops-sheet-grid">
        ${kv('Panielli / basi',opsSheetNum(params.panielli??production.planned_quantity,'pz'))}
        ${kv('Peso paniello',opsSheetNum(params.weight_g,'g'))}
        ${kv('Idratazione',opsSheetNum(params.hydration,'%'))}
        ${kv('Sale',opsSheetNum(params.salt_g_l,'g/L'))}
        ${kv('Olio',opsSheetNum(params.oil_g_l,'g/L'))}
        ${kv('Lievitazione totale',opsSheetNum(params.leavening_hours,'ore'))}
        ${kv('Ore in frigo',opsSheetNum(params.fridge_hours,'ore'))}
        ${kv('Temperatura ambiente',opsSheetNum(params.temperature,'°C'))}
      </div>`;
      if(outputs){
        html+=`<h4>Risultati calcolatore</h4><div class="ops-sheet-grid">
          ${kv('Forza farina consigliata','W '+opsSheetNum(outputs.forza))}
          ${kv('Farina totale',opsSheetGrams(outputs.flour_g))}
          ${kv('Acqua',opsSheetGrams(outputs.water_g))}
          ${kv('Sale',opsSheetGrams(outputs.salt_g))}
          ${kv('Olio',opsSheetGrams(outputs.oil_g))}
          ${kv('Lievito',opsSheetGrams(outputs.yeast_g))}
        </div>`;
      }else html+='<div class="notice">Parametri salvati, risultati calcolatore non registrati per questa produzione.</div>';
      if(blendEntries.length){
        html+=`<h4>Miscela farine</h4>${table(['Farina','Percentuale','Quantità calcolata'],blendEntries.map(([ingId,b])=>{
          const ing=state.ingredients.find(x=>x.id===ingId);
          const sel=selected.find(x=>(x.ing?.id||x.sel.ingredient_id)===ingId);
          const grams=outputs?.flour_g!==undefined?Number(outputs.flour_g)*Number(b.percent||0)/100:null;
          return `<tr><td><strong>${esc(ing?.name||sel?.name||'Farina')}</strong></td><td>${fmtQty(b.percent)}%</td><td>${grams===null?'—':opsSheetGrams(Math.round(grams*100)/100)}</td></tr>`;
        }))}`;
      }
      const roleRows=Object.keys(DOUGH_ROLE_LABELS).map(role=>{
        const ing=state.ingredients.find(x=>x.id===dough.roles?.[role]);
        const grams=outputs?outputs[role+'_g']:null;
        return `<tr><td>${DOUGH_ROLE_LABELS[role]}</td><td>${esc(ing?.name||'non collegato')}</td><td>${dough.roleSelected?.[role]===false?'Non usato':'Usa'}</td><td>${grams===null||grams===undefined?'—':opsSheetGrams(grams)}</td></tr>`;
      });
      html+=`<h4>Ingredienti collegati al calcolatore</h4>${table(['Ruolo','Ingrediente','Selezione','Quantità calcolata'],roleRows)}`;
    }else{
      html+='<div class="notice">Calcolatore impasto non registrato per questa produzione (produzione precedente o calcolo disattivato). Ingredienti e lotti qui sotto restano quelli effettivamente scaricati.</div>';
    }
    html+='</section>';
    html+=`<section class="ops-sheet-section"><h3>Ingredienti selezionati in produzione</h3>
      ${selected.length?table(['Ingrediente','Ruolo','Per base','Totale previsto'],selected.map(info=>`<tr><td><strong>${esc(info.name)}</strong></td><td>${esc(opsRoleLabel(info))}</td><td>${info.per?opsSheetNum(info.per,info.unit):'da calcolo'}</td><td>${info.total===null?'—':opsSheetNum(info.total,info.unit)}</td></tr>`)):'<div class="empty">Selezione ingredienti non registrata per questa produzione.</div>'}
    </section>`;
    html+=`<section class="ops-sheet-section"><h3>Materie prime effettivamente usate — lotti fornitore</h3>
      ${doughUsages.length?table(['Ingrediente','Fornitore','Lotto fornitore','Usati','Persi / buttati','Scarico magazzino'],usageRows(doughUsages)):'<div class="empty">Nessuno scarico materie prime registrato per questa produzione.</div>'}
    </section>`;
    const packSelected=selected.filter(info=>info.packagingRole);
    html+=`<section class="ops-sheet-section"><h3>Confezionamento — buste e assorbitori</h3>
      ${packUsages.length?table(['Materiale','Fornitore','Lotto fornitore','Usati','Persi / buttati','Scarico magazzino'],usageRows(packUsages))
        :packSelected.length?table(['Materiale','Ruolo','Per base buona','Totale previsto'],packSelected.map(info=>`<tr><td><strong>${esc(info.name)}</strong></td><td>${esc(PACKAGING_ROLE_LABELS[info.packagingRole])}</td><td>${opsSheetNum(info.per,info.unit)}</td><td>${info.total===null?'—':opsSheetNum(info.total,info.unit)}</td></tr>`))+'<p class="muted">Scarico lotti confezionamento non ancora registrato.</p>'
        :'<div class="empty">Buste/assorbitori non registrati per questa produzione.</div>'}
    </section>`;
    if(selectedWithoutUsage.length&&usages.length){
      html+=`<section class="ops-sheet-section"><h3>Selezionati senza scarico registrato</h3>${table(['Ingrediente','Ruolo','Totale previsto'],selectedWithoutUsage.map(info=>`<tr><td><strong>${esc(info.name)}</strong></td><td>${esc(opsRoleLabel(info))}</td><td>${info.total===null?'—':opsSheetNum(info.total,info.unit)}</td></tr>`))}</section>`;
    }
    html+=`<section class="ops-sheet-section"><h3>Fasi, timer e note</h3>
      <p><strong>Fasi registrate:</strong> ${phaseLine?esc(phaseLine.replace(/^Fasi:\s*/,'')):'nessun timer fase registrato'}</p>
      <p><strong>Responsabile:</strong> ${esc(production.responsible||'—')}</p>
      <p><strong>Note produzione:</strong> ${notes?esc(notes).replaceAll('\n','<br>'):'—'}</p>
    </section>`;
  }
  html+=`<section class="ops-sheet-section"><h3>Tracciabilità clienti</h3>${opsAffectedHtml(affected)}</section>`;
  if(!print) html+='<p class="muted">Il QR contiene solo il riferimento al lotto: questi dati si vedono solo con login amministratore.</p>';
  return html+'</div>';
}
async function opsEnsureBaseLotSheetData(lot){
  if(!HAS_SUPABASE||!isAdmin()) return;
  try{
    if(lot.production_id&&!state.productions.some(p=>p.id===lot.production_id))
      mergeRows('productions',await fetchInChunks('productions','id',[lot.production_id]));
    if(lot.production_id){
      const usages=await fetchInChunks('production_ingredient_usages','production_id',[lot.production_id]);
      if(usages.length) mergeRows('production_ingredient_usages',usages);
      const lotIds=usages.map(u=>u.ingredient_lot_id).filter(id=>id&&!state.ingredient_lots.some(l=>l.id===id));
      if(lotIds.length) mergeRows('ingredient_lots',await fetchInChunks('ingredient_lots','id',lotIds));
      const ingIds=[...new Set(state.ingredient_lots.filter(l=>usages.some(u=>u.ingredient_lot_id===l.id)).map(l=>l.ingredient_id))].filter(id=>id&&!state.ingredients.some(i=>i.id===id));
      if(ingIds.length) mergeRows('ingredients',await fetchInChunks('ingredients','id',ingIds));
    }
    const allocs=await fetchInChunks('lot_allocations','lot_id',[lot.id]);
    if(allocs.length){
      mergeRows('lot_allocations',allocs);
      const orderIds=allocs.map(a=>a.order_id).filter(id=>id&&!state.orders.some(o=>o.id===id));
      if(orderIds.length) mergeRows('orders',await fetchInChunks('orders','id',orderIds));
      const customerIds=[...new Set(state.orders.filter(o=>allocs.some(a=>a.order_id===o.id)).map(o=>o.customer_id))].filter(id=>id&&!state.customers.some(c=>c.id===id));
      if(customerIds.length) mergeRows('customers',await fetchInChunks('customers','id',customerIds));
    }
  }catch(e){ console.warn('Scheda lotto: caricamento mirato non riuscito',e.message); }
}
function opsPrintBaseLotSheet(id){
  if(!isAdmin()) return toast('Scheda lotto riservata all’amministratore.');
  const lot=state.lots.find(l=>l.id===id); if(!lot) return toast('Lotto basi non trovato.');
  printDocument('Scheda produzione lotto '+lot.code,`<h2>Scheda completa produzione — lotto ${esc(lot.code)}</h2>
    <p class="muted">Documento interno: dati impasto, lotti materie prime e tracciabilità. Non allegare all’etichetta cliente.</p>
    <div style="display:flex;gap:18px;align-items:flex-start"><div>${qrSvg(opsBasePayload(lot),150)}<div style="text-align:center"><strong>${esc(lot.code)}</strong></div></div>
    <p>Scansionando il QR e accedendo come amministratore si riapre questa scheda aggiornata.</p></div>
    ${opsBaseLotSheetHtml(lot,{print:true})}`);
}

async function opsShowBaseQr(id,scanned=false){
  if(!isAdmin()) return toast('Scheda lotto riservata all’amministratore: accedi con l’account admin.');
  let lot=state.lots.find(l=>l.id===id);
  if(!lot&&HAS_SUPABASE){
    try{ mergeRows('lots',await fetchInChunks('lots','id',[id])); lot=state.lots.find(l=>l.id===id); }catch(_){}
  }
  if(!lot)return toast('Lotto basi non trovato.');
  openModal((scanned?'Lotto scansionato · ':'QR lotto · ')+lot.code,'<p class="muted">Caricamento scheda completa produzione…</p>',{modalClass:'modal-wide'});
  await opsEnsureBaseLotSheetData(lot);
  lot=state.lots.find(l=>l.id===id)||lot;
  openModal((scanned?'Lotto scansionato · ':'QR lotto · ')+lot.code,`
    <div class="ops-qr-detail"><div>${qrSvg(opsBasePayload(lot),190)}<p class="muted ops-code">${esc(opsBasePayload(lot))}</p></div>
    <div><h3>${esc(productName(lot.product_id))}</h3>
      <p>Produzione ${fmtDate(lot.production_date)} · scadenza <strong>${fmtDate(lot.expiry_date)}</strong><br>Disponibili <strong>${lot.quantity_available}</strong> su ${lot.quantity_initial} · stato ${statusPill(lot.status)} · ${esc(opsRecallLabel(lot))}</p>
      <p class="muted">Scansionando questo QR si apre la scheda completa qui sotto, solo dopo login amministratore.</p>
      <div class="row"><button class="primary" onclick="opsPrintBaseLotSheet('${lot.id}')">Stampa scheda completa</button><button onclick="printLotLabel('${lot.id}')">Etichetta cliente</button><button onclick="opsPrintQrSheet('base','${lot.id}')">Stampa copie QR</button></div>
      <div class="row">${opsIsBlocked(lot)
        ?`<button onclick="opsSetLotBlock('base','${lot.id}','unblocked')">Sblocca lotto</button>`
        :`<button class="danger" onclick="opsSetLotBlock('base','${lot.id}','blocked')">Blocca lotto</button><button class="danger" onclick="opsSetLotBlock('base','${lot.id}','recall')">Avvia richiamo</button>`}
      </div>
    </div></div>
    ${opsBaseLotSheetHtml(lot)}`,{modalClass:'modal-wide'});
}
async function opsShowIngredientQr(id,scanned=false){
  if(!isAdmin()) return toast('Scheda materia prima riservata all’amministratore.');
  let lot=state.ingredient_lots.find(l=>l.id===id);
  if(!lot&&HAS_SUPABASE){
    try{ mergeRows('ingredient_lots',await fetchInChunks('ingredient_lots','id',[id])); lot=state.ingredient_lots.find(l=>l.id===id); }catch(_){}
  }
  if(!lot)return toast('Lotto materia prima non trovato.');
  const ing=state.ingredients.find(i=>i.id===lot.ingredient_id);
  const affected=opsAffectedIngredientCustomers(id);
  openModal((scanned?'Materia prima scansionata · ':'QR materia prima · ')+lot.supplier_lot_code,`
    <div class="ops-qr-detail"><div>${qrSvg(opsIngredientPayload(lot),190)}<p class="muted ops-code">${esc(opsIngredientPayload(lot))}</p></div>
    <div><h3>${esc(ing?.name||'Ingrediente')}</h3>
      <p>Fornitore ${esc(ingredientSupplierName?.(ing)||ing?.supplier||'—')} · arrivato ${fmtDate(lot.received_date)} · scadenza <strong>${fmtDate(lot.expiry_date)}</strong><br>Disponibili <strong>${fmtQty(lot.quantity_available)} ${esc(ing?.unit||'')}</strong> su ${fmtQty(lot.quantity_initial)} · ${esc(opsRecallLabel(lot))}</p>
      ${lot.block_reason?'<div class="notice error"><strong>Motivo blocco/richiamo:</strong> '+esc(lot.block_reason)+'</div>':''}
      <div class="row"><button class="primary" onclick="opsPrintQrSheet('ingredient','${lot.id}')">Stampa copie QR</button><button onclick="ingredientLotForm('${lot.id}')">Modifica lotto</button></div>
      <div class="row">${opsIsBlocked(lot)
        ?`<button onclick="opsSetLotBlock('ingredient','${lot.id}','unblocked')">Sblocca lotto</button>`
        :`<button class="danger" onclick="opsSetLotBlock('ingredient','${lot.id}','blocked')">Blocca lotto</button><button class="danger" onclick="opsSetLotBlock('ingredient','${lot.id}','recall')">Avvia richiamo</button>`}
      </div>
    </div></div>
    <h3>Produzioni che hanno usato questo lotto</h3>${(()=>{const rows=state.production_ingredient_usages.filter(u=>u.ingredient_lot_id===id);return rows.length?table(['Produzione','Prodotto','Lotto basi','Usati','Persi'],rows.map(u=>{const p=state.productions.find(x=>x.id===u.production_id);const bl=state.lots.find(x=>x.production_id===u.production_id);return `<tr><td>${p?fmtDate(p.production_date):'—'}</td><td>${esc(p?productName(p.product_id):'—')}</td><td>${bl?`<button class="small" onclick="opsShowBaseQr('${bl.id}')">${esc(bl.code)}</button>`:'—'}</td><td>${opsSheetNum(u.quantity_used,ing?.unit||'')}</td><td>${Number(u.quantity_lost||0)?opsSheetNum(u.quantity_lost,ing?.unit||''):'—'}</td></tr>`;})):'<div class="empty">Nessuna produzione registrata con questo lotto.</div>';})()}
    <h3>Clienti potenzialmente coinvolti</h3>${opsAffectedHtml(affected)}`,{modalClass:'modal-wide'});
}
function opsPrintQrSheet(type,id){
  const isBase=type==='base';
  const lot=isBase?state.lots.find(l=>l.id===id):state.ingredient_lots.find(l=>l.id===id);
  if(!lot)return toast('Lotto non trovato.');
  const ing=isBase?null:state.ingredients.find(i=>i.id===lot.ingredient_id);
  const title=isBase?productName(lot.product_id):(ing?.name||'Materia prima');
  const code=isBase?lot.code:lot.supplier_lot_code;
  const payload=isBase?opsBasePayload(lot):opsIngredientPayload(lot);
  const copies=12;
  printDocument('QR lotto '+code,`<h2>QR lotto ${esc(code)}</h2><p class="muted">${esc(title)} · scadenza ${fmtDate(lot.expiry_date)} · ${copies} copie. Ritaglia lungo i bordi.</p><div style="display:grid;grid-template-columns:repeat(3,1fr);gap:10px">${Array.from({length:copies},()=>`<div style="border:1px dashed #888;padding:10px;text-align:center">${qrSvg(payload,150)}<div><strong>${esc(code)}</strong><br>${esc(title)}<br>Scad. ${fmtDate(lot.expiry_date)}</div></div>`).join('')}</div>`);
}
async function opsSetLotBlock(type,id,action){
  const labels={blocked:'bloccare',recall:'avviare il richiamo per',unblocked:'sbloccare',closed:'chiudere'};
  const reason=action==='unblocked'?'':prompt('Motivo per '+labels[action]+' questo lotto (obbligatorio):','');
  if(action!=='unblocked'&&!String(reason||'').trim())return toast('Motivo obbligatorio: nessuna modifica.');
  if(!confirm('Confermi di '+labels[action]+' il lotto?'+(action!=='unblocked'?' Non potrà più essere assegnato o usato in produzione.':'')))return;
  try{
    opsRequireMigration();
    if(HAS_SUPABASE){
      const {data,error}=await sb.rpc('set_lot_block_admin',{p_lot_type:type,p_lot_id:id,p_action:action,p_reason:reason||null});
      if(error)throw error;
      await loadData();
      toast(action==='recall'?'Richiamo avviato e lotto bloccato.':action==='blocked'?'Lotto bloccato.':'Lotto sbloccato.');
      closeModal(); render();
      if(action==='recall') opsRecallCustomersModal(type,id,data?.affected_customers);
    }else{
      const tableName=type==='base'?'lots':'ingredient_lots';
      const lot=state[tableName].find(l=>l.id===id);
      const patch={recall_status:action==='unblocked'?'none':action,blocked_at:action==='unblocked'?null:new Date().toISOString(),block_reason:action==='unblocked'?null:reason,recalled_at:action==='recall'?new Date().toISOString():lot.recalled_at||null};
      if(type==='base')patch.status=action==='unblocked'?(Number(lot.quantity_available)>0?'in_magazzino':'esaurito'):'bloccato';
      await dbUpdate(tableName,id,patch);
      await dbInsert('lot_recall_events',{lot_type:type,lot_id:id,lot_code_snapshot:type==='base'?lot.code:lot.supplier_lot_code,action,reason:reason||null,affected_customers:type==='base'?opsAffectedBaseCustomers(id):opsAffectedIngredientCustomers(id),created_by:profile.id});
      toast('Lotto aggiornato.'); closeModal(); render();
    }
  }catch(e){toast(friendlyError(e));}
}
function opsRecallCustomersModal(type,id,affected){
  const rows=Array.isArray(affected)&&affected.length?affected:(type==='base'?opsAffectedBaseCustomers(id):opsAffectedIngredientCustomers(id));
  openModal('Richiamo: clienti da contattare',`<p>Il lotto è bloccato. Controlla i clienti coinvolti e invia un messaggio in chat solo dopo conferma.</p>${opsAffectedHtml(rows)}
    <div class="row"><button class="primary" onclick="opsNotifyRecallCustomers('${type}','${id}')">Invia avviso in chat ai clienti coinvolti</button><button onclick="closeModal()">Chiudi</button></div>`);
}
async function opsNotifyRecallCustomers(type,id){
  const rows=type==='base'?opsAffectedBaseCustomers(id):opsAffectedIngredientCustomers(id);
  if(!rows.length)return toast('Nessun cliente da avvisare.');
  const lot=type==='base'?state.lots.find(l=>l.id===id):state.ingredient_lots.find(l=>l.id===id);
  const code=type==='base'?lot?.code:lot?.supplier_lot_code;
  const message=prompt('Messaggio da inviare in chat ai clienti coinvolti:','Buongiorno, per sicurezza stiamo richiamando il lotto '+code+'. Non utilizzare le basi di questo lotto e contattaci per sostituzione o rimborso. Ci scusiamo per il disagio.');
  if(!String(message||'').trim())return;
  if(!confirm('Inviare questo avviso a '+rows.length+' clienti in chat?'))return;
  try{
    for(const row of rows)await dbInsert('chat_messages',{customer_id:row.customer_id,sender_profile_id:profile.id,sender_role:'admin',body:message.trim(),lot_id:type==='base'?id:null});
    toast('Avviso richiamo inviato in chat a '+rows.length+' clienti.');
    closeModal(); render();
  }catch(e){toast(friendlyError(e));}
}
function opsRecallView(){
  const base=state.lots.filter(l=>opsIsBlocked(l)||l.recall_status==='closed');
  const ing=state.ingredient_lots.filter(l=>opsIsBlocked(l)||l.recall_status==='closed');
  const events=[...(state.lot_recall_events||[])].sort((a,b)=>new Date(b.created_at)-new Date(a.created_at)).slice(0,30);
  return `<div class="ops-grid">
    <section class="card ops-card"><h3>Lotti basi bloccati / richiamo</h3>
      ${base.length?table(['Lotto','Prodotto','Scadenza','Disp.','Stato','Azioni'],base.map(l=>`<tr><td><strong>${esc(l.code)}</strong>${l.block_reason?'<br><span class="muted">'+esc(l.block_reason)+'</span>':''}</td><td>${esc(productName(l.product_id))}</td><td>${fmtDate(l.expiry_date)}</td><td>${l.quantity_available}</td><td><span class="pill red">${esc(opsRecallLabel(l))}</span></td><td><button class="small" onclick="opsShowBaseQr('${l.id}')">Apri</button> <button class="small" onclick="opsRecallCustomersModal('base','${l.id}')">Clienti</button></td></tr>`)):'<div class="empty">Nessun lotto basi bloccato.</div>'}
      <label>Blocca un altro lotto basi<select id="opsRecallBaseSelect">${state.lots.filter(l=>!opsIsBlocked(l)).map(l=>`<option value="${l.id}">${esc(l.code)} · ${esc(productName(l.product_id))} · scad. ${fmtDate(l.expiry_date)}</option>`).join('')}</select></label>
      <div class="row"><button class="danger" onclick="opsSetLotBlock('base',document.getElementById('opsRecallBaseSelect').value,'blocked')">Blocca</button><button class="danger" onclick="opsSetLotBlock('base',document.getElementById('opsRecallBaseSelect').value,'recall')">Richiamo</button></div>
    </section>
    <section class="card ops-card"><h3>Materie prime bloccate / richiamo</h3>
      ${ing.length?table(['Lotto','Ingrediente','Scadenza','Disp.','Stato','Azioni'],ing.map(l=>{const i=state.ingredients.find(x=>x.id===l.ingredient_id);return `<tr><td><strong>${esc(l.supplier_lot_code)}</strong>${l.block_reason?'<br><span class="muted">'+esc(l.block_reason)+'</span>':''}</td><td>${esc(i?.name||'')}</td><td>${fmtDate(l.expiry_date)}</td><td>${fmtQty(l.quantity_available)} ${esc(i?.unit||'')}</td><td><span class="pill red">${esc(opsRecallLabel(l))}</span></td><td><button class="small" onclick="opsShowIngredientQr('${l.id}')">Apri</button> <button class="small" onclick="opsRecallCustomersModal('ingredient','${l.id}')">Clienti</button></td></tr>`;})):'<div class="empty">Nessuna materia prima bloccata.</div>'}
      <label>Blocca un altro lotto materia prima<select id="opsRecallIngredientSelect">${state.ingredient_lots.filter(l=>!opsIsBlocked(l)).map(l=>{const i=state.ingredients.find(x=>x.id===l.ingredient_id);return `<option value="${l.id}">${esc(i?.name||'')} · ${esc(l.supplier_lot_code)} · scad. ${fmtDate(l.expiry_date)}</option>`;}).join('')}</select></label>
      <div class="row"><button class="danger" onclick="opsSetLotBlock('ingredient',document.getElementById('opsRecallIngredientSelect').value,'blocked')">Blocca</button><button class="danger" onclick="opsSetLotBlock('ingredient',document.getElementById('opsRecallIngredientSelect').value,'recall')">Richiamo</button></div>
    </section>
  </div>
  <section class="section card"><h3>Storico blocchi e richiami</h3>${events.length?table(['Data','Tipo','Lotto','Azione','Motivo'],events.map(e=>`<tr><td>${fmtDate(e.created_at)}</td><td>${e.lot_type==='base'?'Basi':'Materia prima'}</td><td>${esc(e.lot_code_snapshot||'')}</td><td>${esc(e.action)}</td><td>${esc(e.reason||'')}</td></tr>`)):'<div class="empty">Nessun evento registrato.</div>'}</section>`;
}

function opsInventoryView(){
  const sessions=[...(state.inventory_sessions||[])].sort((a,b)=>new Date(b.started_at||b.created_at)-new Date(a.started_at||a.created_at));
  const open=sessions.find(s=>s.status==='open');
  const selected=sessions.find(s=>s.id===opsInventorySessionId)||open||sessions[0]||null;
  if(selected)opsInventorySessionId=selected.id;
  const items=selected?(state.inventory_items||[]).filter(i=>i.session_id===selected.id):[];
  const counted=items.filter(i=>i.counted_quantity!==null&&i.counted_quantity!==undefined);
  const diffs=counted.filter(i=>Number(i.counted_quantity)!==Number(i.expected_quantity));
  return `<section class="card ops-card"><div class="section-head"><div><h3>Inventario guidato</h3><p class="muted">Conta basi e materie prime lotto per lotto. Le differenze richiedono un motivo e vengono applicate solo alla chiusura.</p></div>
    <button class="primary" onclick="opsStartInventory()" ${open?'disabled':''}>${open?'Inventario già aperto':'Avvia inventario'}</button></div>
    ${sessions.length?`<label>Sessione<select onchange="opsInventorySessionId=this.value;render()">${sessions.map(s=>`<option value="${s.id}" ${selected?.id===s.id?'selected':''}>${esc(s.title||'Inventario')} · ${fmtDate(s.started_at)} · ${esc(s.status)}</option>`).join('')}</select></label>`:''}
    ${selected?`<div class="ops-summary"><span><strong>${counted.length}/${items.length}</strong> conteggiati</span><span><strong>${diffs.length}</strong> differenze</span><span>Stato <strong>${esc(selected.status)}</strong></span></div>
    ${items.length?table(['Tipo','Lotto','Previsti','Contati','Differenza','Motivo rettifica',''],items.map(i=>{
      const diff=i.counted_quantity==null?null:Number(i.counted_quantity)-Number(i.expected_quantity);
      return `<tr><td>${i.item_type==='base_lot'?'Basi':'Materia prima'}<br><span class="muted">${esc(i.name_snapshot||'')}</span></td><td><strong>${esc(i.code_snapshot||'')}</strong></td><td>${fmtQty(i.expected_quantity)} ${esc(i.unit)}</td>
      <td><input class="ops-count" type="number" inputmode="decimal" min="0" step="${i.item_type==='base_lot'?'1':'0.001'}" value="${i.counted_quantity??''}" placeholder="Conta" ${selected.status!=='open'?'disabled':''} onchange="opsSaveInventoryCount('${i.id}',this.value)"></td>
      <td>${diff===null?'—':`<strong class="${diff?'text-danger':''}">${diff>0?'+':''}${fmtQty(diff)} ${esc(i.unit)}</strong>`}</td>
      <td><input value="${esc(i.reason||'')}" placeholder="Obbligatorio se differenza" ${selected.status!=='open'?'disabled':''} onchange="opsSaveInventoryReason('${i.id}',this.value)"></td>
      <td>${i.applied_at?'<span class="pill green">applicata</span>':''}</td></tr>`;
    })):'<div class="empty">Nessun lotto da contare.</div>'}
    ${selected.status==='open'?`<div class="row ops-sticky-actions"><button class="primary big-btn" onclick="opsApplyInventory('${selected.id}')">Chiudi e applica rettifiche</button><button class="danger-ghost" onclick="opsCancelInventory('${selected.id}')">Annulla inventario</button></div>`:''}
    `:'<div class="empty">Avvia il primo inventario per creare l’elenco dei lotti da contare.</div>'}
  </section>`;
}
async function opsStartInventory(){
  try{
    opsRequireMigration();
    if((state.inventory_sessions||[]).some(s=>s.status==='open'))return toast('C’è già un inventario aperto.');
    const session=await dbInsert('inventory_sessions',{title:'Inventario '+fmtDate(todayISO()),status:'open',started_by:profile.id});
    const rows=[
      ...state.lots.map(l=>({session_id:session.id,item_type:'base_lot',lot_id:l.id,code_snapshot:l.code,name_snapshot:productName(l.product_id),unit:'pz',expected_quantity:Number(l.quantity_available||0)})),
      ...state.ingredient_lots.map(l=>{const i=state.ingredients.find(x=>x.id===l.ingredient_id);return {session_id:session.id,item_type:'ingredient_lot',lot_id:l.id,code_snapshot:l.supplier_lot_code,name_snapshot:i?.name||'Ingrediente',unit:i?.unit||'kg',expected_quantity:Number(l.quantity_available||0)};})
    ];
    for(const row of rows)await dbInsert('inventory_items',row);
    opsInventorySessionId=session.id;
    if(HAS_SUPABASE)await loadData();
    toast('Inventario avviato: conta i lotti e inserisci le quantità reali.');
    render();
  }catch(e){toast(friendlyError(e));}
}
async function opsSaveInventoryCount(id,value){
  const item=(state.inventory_items||[]).find(i=>i.id===id); if(!item)return;
  const counted=value===''?null:Number(value);
  if(counted!==null&&(!Number.isFinite(counted)||counted<0))return toast('Conteggio non valido.');
  if(item.item_type==='base_lot'&&counted!==null&&!Number.isInteger(counted))return toast('Le basi si contano a pezzi interi.');
  try{await dbUpdate('inventory_items',id,{counted_quantity:counted,updated_at:new Date().toISOString()});render();}
  catch(e){toast(friendlyError(e));}
}
async function opsSaveInventoryReason(id,value){
  try{await dbUpdate('inventory_items',id,{reason:String(value||'').trim()||null,updated_at:new Date().toISOString()});}
  catch(e){toast(friendlyError(e));}
}
async function opsApplyInventory(sessionId){
  const items=(state.inventory_items||[]).filter(i=>i.session_id===sessionId);
  const counted=items.filter(i=>i.counted_quantity!==null&&i.counted_quantity!==undefined);
  if(!counted.length)return toast('Conta almeno un lotto prima di chiudere.');
  const missingReason=counted.filter(i=>Number(i.counted_quantity)!==Number(i.expected_quantity)&&!String(i.reason||'').trim());
  if(missingReason.length)return toast('Inserisci il motivo per '+missingReason.length+' differenze prima di applicare.');
  if(!confirm('Chiudere inventario e applicare '+counted.length+' conteggi? Le giacenze verranno rettificate e i movimenti registrati.'))return;
  try{
    opsRequireMigration();
    if(HAS_SUPABASE){
      const {error}=await sb.rpc('apply_inventory_session_admin',{p_session_id:sessionId});
      if(error)throw error;
      await loadData();
    }else{
      for(const item of counted){
        const tableName=item.item_type==='base_lot'?'lots':'ingredient_lots';
        const lot=state[tableName].find(l=>l.id===item.lot_id); if(!lot)continue;
        const diff=Number(item.counted_quantity)-Number(lot.quantity_available||0);
        const patch={quantity_available:Number(item.counted_quantity),quantity_initial:Math.max(Number(lot.quantity_initial||0),Number(item.counted_quantity))};
        if(item.item_type==='base_lot')patch.status=opsIsBlocked(lot)?'bloccato':Number(item.counted_quantity)>0?'in_magazzino':'esaurito';
        await dbUpdate(tableName,lot.id,patch);
        if(diff)await dbInsert('stock_movements',{item_type:item.item_type,item_id:lot.id,description:'Rettifica inventario lotto '+(item.code_snapshot||''),quantity:diff,notes:item.reason});
        await dbUpdate('inventory_items',item.id,{expected_quantity:Number(lot.quantity_available||0),applied_at:new Date().toISOString()});
      }
      await dbUpdate('inventory_sessions',sessionId,{status:'closed',closed_at:new Date().toISOString()});
    }
    toast('Inventario chiuso e rettifiche applicate.');
    render();
  }catch(e){toast(friendlyError(e));}
}
async function opsCancelInventory(sessionId){
  if(!confirm('Annullare inventario senza modificare le giacenze?'))return;
  try{await dbUpdate('inventory_sessions',sessionId,{status:'cancelled',closed_at:new Date().toISOString()});toast('Inventario annullato.');render();}
  catch(e){toast(friendlyError(e));}
}

function opsCollectionRows(){
  const rows=[];
  const invoicedOrderIds=new Set();
  for(const invoice of state.invoices||[]){
    if(invoice.status==='annullata')continue;
    if(invoice.order_id)invoicedOrderIds.add(invoice.order_id);
    const residual=Math.max(0,Number(invoice.amount||0)-Number(invoice.paid_amount||0));
    if(residual<=0.005)continue;
    rows.push({key:'inv-'+invoice.id,customer_id:invoice.customer_id,invoice_id:invoice.id,order_id:invoice.order_id||null,
      label:'Fattura '+(invoice.number||'da numerare'),due_date:invoice.due_date||invoice.issue_date,amount:residual,total:Number(invoice.amount||0)});
  }
  for(const order of visibleOrders()){
    if(invoicedOrderIds.has(order.id))continue;
    const info=orderPaymentInfo(order);
    if(info.residual<=0.005)continue;
    rows.push({key:'ord-'+order.id,customer_id:order.customer_id,invoice_id:null,order_id:order.id,
      label:'Ordine '+fmtDate(order.requested_date||order.created_at),due_date:order.requested_date||String(order.created_at||'').slice(0,10),amount:info.residual,total:Number(order.total||0)});
  }
  return rows.map(r=>{
    const due=r.due_date||todayISO();
    const days=Math.floor((new Date(todayISO()+'T12:00:00')-new Date(due+'T12:00:00'))/864e5);
    const reminders=(state.payment_reminders||[]).filter(x=>x.customer_id===r.customer_id&&((r.invoice_id&&x.invoice_id===r.invoice_id)||(r.order_id&&x.order_id===r.order_id)))
      .sort((a,b)=>new Date(b.sent_at)-new Date(a.sent_at));
    return {...r,days_overdue:days,last_reminder:reminders[0]||null,reminder_count:reminders.length};
  }).sort((a,b)=>b.days_overdue-a.days_overdue||b.amount-a.amount);
}
function opsCollectionsView(){
  const rows=opsCollectionRows();
  const total=rows.reduce((a,r)=>a+r.amount,0);
  const overdue=rows.filter(r=>r.days_overdue>0);
  const buckets=[
    ['Non ancora scaduti',rows.filter(r=>r.days_overdue<=0)],
    ['Scaduti 1–7 giorni',rows.filter(r=>r.days_overdue>=1&&r.days_overdue<=7)],
    ['Scaduti 8–30 giorni',rows.filter(r=>r.days_overdue>=8&&r.days_overdue<=30)],
    ['Scaduti oltre 30 giorni',rows.filter(r=>r.days_overdue>30)]
  ];
  return `<section class="card ops-card"><div class="section-head"><div><h3>Scadenzario incassi</h3><p class="muted">Fatture e ordini non saldati, dal più urgente. Il sollecito parte in chat solo dopo la tua conferma.</p></div>
    <div class="balance-card"><span>Da incassare</span><strong>${euro(total)}</strong><small>${overdue.length} scaduti</small></div></div>
    <div class="ops-summary">${buckets.map(([label,items])=>`<span>${esc(label)}: <strong>${items.length} · ${euro(items.reduce((a,r)=>a+r.amount,0))}</strong></span>`).join('')}</div>
    ${rows.length?table(['Cliente','Documento','Scadenza','Ritardo','Residuo','Ultimo sollecito','Azioni'],rows.map(r=>`<tr>
      <td><strong>${esc(customerName(r.customer_id))}</strong></td><td>${esc(r.label)}</td><td>${fmtDate(r.due_date)}</td>
      <td>${r.days_overdue>0?'<span class="pill red">'+r.days_overdue+' giorni</span>':r.days_overdue===0?'<span class="pill">oggi</span>':'<span class="pill green">tra '+Math.abs(r.days_overdue)+' giorni</span>'}</td>
      <td><strong>${euro(r.amount)}</strong></td>
      <td>${r.last_reminder?fmtDate(r.last_reminder.sent_at)+' · '+r.reminder_count+' invii':'Mai sollecitato'}</td>
      <td><button class="small primary" onclick="opsSendPaymentReminder('${r.key}')">Sollecita in chat</button> <button class="small" onclick="selectedCustomerChat='${r.customer_id}';go('chat')">Apri chat</button></td></tr>`))
      :'<div class="empty">Nessun incasso in sospeso: tutto saldato.</div>'}
  </section>`;
}
async function opsSendPaymentReminder(key){
  const row=opsCollectionRows().find(r=>r.key===key); if(!row)return;
  const customer=state.customers.find(c=>c.id===row.customer_id);
  const defaultMessage='Buongiorno '+(customer?.contact_name||customer?.name||'')+', le ricordiamo che risulta da saldare '+euro(row.amount)+' per '+row.label.toLowerCase()+' con scadenza '+fmtDate(row.due_date)+'. Può effettuare il pagamento secondo gli accordi o contattarci in questa chat. Grazie, Menja i Mut.';
  const message=prompt('Messaggio di sollecito da inviare in chat:',defaultMessage);
  if(!String(message||'').trim())return;
  if(!confirm('Inviare il sollecito a '+customerName(row.customer_id)+' in chat?'))return;
  try{
    opsRequireMigration();
    await dbInsert('chat_messages',{customer_id:row.customer_id,sender_profile_id:profile.id,sender_role:'admin',body:message.trim(),order_id:row.order_id});
    await dbInsert('payment_reminders',{customer_id:row.customer_id,invoice_id:row.invoice_id,order_id:row.order_id,amount_due:row.amount,due_date:row.due_date,channel:'chat',message:message.trim(),sent_by:profile.id});
    if(HAS_SUPABASE)await loadData();
    toast('Sollecito inviato in chat e registrato.');
    render();
  }catch(e){toast(friendlyError(e));}
}

function opsRecurringItems(id){ return (state.recurring_order_items||[]).filter(i=>i.recurring_order_id===id); }
function opsRecurringOccurrences(id=null){ return (state.recurring_order_occurrences||[]).filter(o=>!id||o.recurring_order_id===id).sort((a,b)=>String(a.scheduled_date).localeCompare(String(b.scheduled_date))); }
function opsNextRecurringDate(row,fromDate){
  const d=new Date((fromDate||row.next_date||todayISO())+'T12:00:00');
  if(row.frequency==='weekly')d.setDate(d.getDate()+7);
  else if(row.frequency==='biweekly')d.setDate(d.getDate()+14);
  else { d.setMonth(d.getMonth()+1); d.setDate(Math.min(Number(row.day_of_month||d.getDate()),28)); }
  return d.toISOString().slice(0,10);
}
function opsRecurringView(){
  const rows=[...(state.recurring_orders||[])].sort((a,b)=>String(a.next_date).localeCompare(String(b.next_date)));
  const pending=opsRecurringOccurrences().filter(o=>o.status==='pending');
  return `<section class="card ops-card"><div class="section-head"><div><h3>Ordini ricorrenti aziende</h3><p class="muted">Esempio: hotel ogni lunedì 100 basi. Nessun ordine nasce da solo: prima vedi la proposta e la confermi tu.</p></div>
    <div class="row"><button onclick="opsGenerateRecurringProposals()">Genera proposte prossime</button><button class="primary" onclick="opsRecurringForm()">+ Nuovo ricorrente</button></div></div>
    ${pending.length?`<h3>Proposte da confermare</h3>${table(['Data','Cliente','Prodotti','Azioni'],pending.map(o=>{
      const r=rows.find(x=>x.id===o.recurring_order_id); if(!r)return '';
      const items=opsRecurringItems(r.id);
      return `<tr><td><strong>${fmtDate(o.scheduled_date)}</strong></td><td>${esc(customerName(r.customer_id))}</td><td>${items.map(i=>esc(i.product_name_snapshot||productName(i.product_id))+' ×'+i.quantity).join('<br>')}</td>
      <td><button class="small primary" onclick="opsConfirmRecurring('${o.id}')">Conferma e crea ordine</button> <button class="small" onclick="opsSkipRecurring('${o.id}')">Salta</button></td></tr>`;
    }))}`:'<div class="empty">Nessuna proposta in attesa. Premi “Genera proposte prossime” quando vuoi controllare le prossime date.</div>'}
    <h3>Ricorrenze impostate</h3>
    ${rows.length?table(['Cliente','Frequenza','Prossima data','Prodotti','Stato','Azioni'],rows.map(r=>`<tr>
      <td><strong>${esc(customerName(r.customer_id))}</strong><br><span class="muted">${esc(r.title||'')}</span></td>
      <td>${{weekly:'Settimanale',biweekly:'Ogni 2 settimane',monthly:'Mensile'}[r.frequency]||esc(r.frequency)}${r.weekday?' · giorno '+r.weekday:''}${r.day_of_month?' · giorno '+r.day_of_month:''}</td>
      <td>${fmtDate(r.next_date)}</td>
      <td>${opsRecurringItems(r.id).map(i=>esc(i.product_name_snapshot||productName(i.product_id))+' ×'+i.quantity).join('<br>')}</td>
      <td>${r.active?'<span class="pill green">attiva</span>':'<span class="pill">sospesa</span>'}</td>
      <td><button class="small" onclick="opsRecurringForm('${r.id}')">Modifica</button> <button class="small" onclick="opsToggleRecurring('${r.id}')">${r.active?'Sospendi':'Riattiva'}</button></td></tr>`))
      :'<div class="empty">Nessuna ricorrenza impostata.</div>'}
  </section>`;
}
function opsRecurringForm(id=null){
  const row=(state.recurring_orders||[]).find(r=>r.id===id);
  const item=row?opsRecurringItems(row.id)[0]:null;
  const businesses=state.customers.filter(c=>c.type==='azienda'&&c.active!==false);
  if(!businesses.length)return toast('Serve almeno un cliente azienda attivo.');
  openModal(row?'Modifica ordine ricorrente':'Nuovo ordine ricorrente aziende',`
    <form id="opsRecurringForm" class="form-grid">
      <label>Cliente azienda<select name="customer_id" required>${businesses.map(c=>`<option value="${c.id}" ${row?.customer_id===c.id?'selected':''}>${esc(c.name)}</option>`).join('')}</select></label>
      <label>Titolo<input name="title" value="${esc(row?.title||'Ordine ricorrente')}" required></label>
      <label>Prodotto<select name="product_id" required>${sortedProducts(true).map(p=>`<option value="${p.id}" ${item?.product_id===p.id?'selected':''}>${esc(p.name)} ${esc(p.format||'')}</option>`).join('')}</select></label>
      <label>Quantità basi<input name="quantity" type="number" min="50" step="1" value="${item?.quantity||50}" required><small>Minimo aziende: 50 basi.</small></label>
      <label>Frequenza<select name="frequency">
        <option value="weekly" ${row?.frequency==='weekly'?'selected':''}>Ogni settimana</option>
        <option value="biweekly" ${row?.frequency==='biweekly'?'selected':''}>Ogni 2 settimane</option>
        <option value="monthly" ${row?.frequency==='monthly'?'selected':''}>Ogni mese</option></select></label>
      ${datePickerField({name:'next_date',label:'Prossima data',value:row?.next_date||todayISO(),min:todayISO(),required:true})}
      <label>Modalità<select name="fulfillment"><option value="consegna" ${row?.fulfillment!=='ritiro'?'selected':''}>Consegna</option><option value="ritiro" ${row?.fulfillment==='ritiro'?'selected':''}>Ritiro</option></select></label>
      <label class="full">Note<textarea name="notes" rows="2">${esc(row?.notes||'')}</textarea></label>
      <div class="full row"><button class="primary">Salva ricorrenza</button><button type="button" onclick="closeModal()">Annulla</button></div>
    </form>`);
  $('#opsRecurringForm').onsubmit=async e=>{
    e.preventDefault();
    const f=new FormData(e.target);
    try{
      opsRequireMigration();
      const customer=state.customers.find(c=>c.id===f.get('customer_id'));
      if(customer?.type!=='azienda')throw new Error('Gli ordini ricorrenti sono solo per aziende.');
      const qty=Number(f.get('quantity'));
      if(!Number.isInteger(qty)||qty<50)throw new Error('Quantità minima aziende: 50 basi.');
      const date=f.get('next_date');
      const weekday=((new Date(date+'T12:00:00').getDay()+6)%7)+1;
      const payload={customer_id:customer.id,title:String(f.get('title')||'Ordine ricorrente').trim(),frequency:f.get('frequency'),
        weekday:f.get('frequency')==='monthly'?null:weekday,day_of_month:f.get('frequency')==='monthly'?Number(date.slice(8,10)):null,
        next_date:date,fulfillment:f.get('fulfillment'),address:customer.delivery_address||customer.address||'',notes:String(f.get('notes')||'').trim()||null,
        active:true,updated_at:new Date().toISOString()};
      let saved;
      if(row)saved=await dbUpdate('recurring_orders',row.id,payload);
      else saved=await dbInsert('recurring_orders',{...payload,created_by:profile.id});
      const product=state.products.find(p=>p.id===f.get('product_id'));
      const existing=opsRecurringItems(saved.id);
      if(existing[0])await dbUpdate('recurring_order_items',existing[0].id,{product_id:product.id,product_name_snapshot:product.name,quantity:qty});
      else await dbInsert('recurring_order_items',{recurring_order_id:saved.id,product_id:product.id,product_name_snapshot:product.name,quantity:qty});
      for(const extra of existing.slice(1))await dbDelete('recurring_order_items',extra.id);
      if(HAS_SUPABASE)await loadData();
      toast('Ordine ricorrente salvato. Dovrai confermare ogni proposta.');
      closeModal(); render();
    }catch(err){toast(friendlyError(err));}
  };
}
async function opsToggleRecurring(id){
  const row=(state.recurring_orders||[]).find(r=>r.id===id); if(!row)return;
  try{opsRequireMigration();await dbUpdate('recurring_orders',id,{active:!row.active,updated_at:new Date().toISOString()});toast(row.active?'Ricorrenza sospesa.':'Ricorrenza riattivata.');render();}
  catch(e){toast(friendlyError(e));}
}
async function opsGenerateRecurringProposals(){
  try{
    opsRequireMigration();
    const horizon=addDaysISO(todayISO(),14);
    let created=0;
    for(const row of (state.recurring_orders||[]).filter(r=>r.active)){
      let date=row.next_date;
      let guard=0;
      while(date&&date<=horizon&&guard++<8){
        if(!opsRecurringOccurrences(row.id).some(o=>o.scheduled_date===date)){
          await dbInsert('recurring_order_occurrences',{recurring_order_id:row.id,scheduled_date:date,status:'pending'});
          created++;
        }
        date=opsNextRecurringDate(row,date);
      }
    }
    if(HAS_SUPABASE)await loadData();
    toast(created?created+' proposte ricorrenti generate da confermare.':'Nessuna nuova proposta nei prossimi 14 giorni.');
    render();
  }catch(e){toast(friendlyError(e));}
}
async function opsConfirmRecurring(occurrenceId){
  const occ=(state.recurring_order_occurrences||[]).find(o=>o.id===occurrenceId);
  const row=(state.recurring_orders||[]).find(r=>r.id===occ?.recurring_order_id);
  if(!occ||!row)return;
  const customer=state.customers.find(c=>c.id===row.customer_id);
  const items=opsRecurringItems(row.id);
  const totalQty=items.reduce((a,i)=>a+Number(i.quantity||0),0);
  if(customer?.type!=='azienda')return toast('Ricorrenza valida solo per aziende.');
  if(totalQty<50)return toast('Quantità totale sotto il minimo aziende di 50 basi.');
  if(!confirm('Creare ordine per '+customer.name+' del '+fmtDate(occ.scheduled_date)+' con '+totalQty+' basi?'))return;
  try{
    opsRequireMigration();
    let subtotal=0,vat=0; const lines=[];
    for(const item of items){
      const product=state.products.find(p=>p.id===item.product_id);
      if(!product)throw new Error('Prodotto ricorrente non trovato: '+(item.product_name_snapshot||''));
      const price=effectivePrice(customer,product);
      const lineSubtotal=roundMoney(Number(item.quantity)*price.unit);
      const lineVat=roundMoney(lineSubtotal*Number(product.vat_rate||0)/100);
      subtotal=roundMoney(subtotal+lineSubtotal); vat=roundMoney(vat+lineVat);
      lines.push({product,item,price});
    }
    let order=null;
    if(HAS_SUPABASE&&lines.length===1&&!auditMigrationMissing){
      const {product,item}=lines[0];
      const {data,error}=await sb.rpc('create_order_atomic',{
        p_customer_id:customer.id,p_product_id:product.id,p_quantity:Number(item.quantity),
        p_requested_date:occ.scheduled_date,p_time_slot:null,p_fulfillment:row.fulfillment,
        p_address:row.address||customer.delivery_address||customer.address||'',
        p_notes:(row.notes?row.notes+' · ':'')+'Ordine ricorrente confermato da Massimo'
      });
      if(error&&/function|schema cache|PGRST202/i.test(error.message||''))auditMigrationMissing=true;
      else if(error)throw error;
      else order=data;
    }
    if(!order){
      order=await dbInsert('orders',{customer_id:customer.id,status:'nuovo',fulfillment:row.fulfillment,requested_date:occ.scheduled_date,
        address:row.address||customer.delivery_address||customer.address||'',notes:(row.notes?row.notes+' · ':'')+'Ordine ricorrente confermato da Massimo',
        subtotal,vat_total:vat,total:roundMoney(subtotal+vat),created_by:profile.id});
      for(const {product,item,price} of lines){
        await dbInsert('order_items',{order_id:order.id,product_id:product.id,product_name:product.name,quantity:Number(item.quantity),
          unit_price:price.unit,vat_rate:product.vat_rate,list_unit_price:price.list,
          discount_percent_snapshot:price.hasCustom?price.discountPercent:null,custom_price_applied:price.hasCustom,price_note_snapshot:price.note||null});
      }
      if(!HAS_SUPABASE)await dbInsert('deliveries',{order_id:order.id,customer_id:customer.id,scheduled_date:occ.scheduled_date,
        address:row.address||customer.delivery_address||customer.address||'',status:'da_preparare'});
    }
    await dbUpdate('recurring_order_occurrences',occ.id,{status:'confirmed',order_id:order.id,decided_by:profile.id,decided_at:new Date().toISOString()});
    await dbUpdate('recurring_orders',row.id,{last_generated_date:occ.scheduled_date,next_date:opsNextRecurringDate(row,occ.scheduled_date),updated_at:new Date().toISOString()});
    if(HAS_SUPABASE)await loadData();
    toast('Ordine ricorrente confermato e creato.');
    render();
  }catch(e){toast(friendlyError(e));}
}
async function opsSkipRecurring(occurrenceId){
  const occ=(state.recurring_order_occurrences||[]).find(o=>o.id===occurrenceId);
  const row=(state.recurring_orders||[]).find(r=>r.id===occ?.recurring_order_id);
  if(!occ||!row||!confirm('Saltare la proposta del '+fmtDate(occ.scheduled_date)+'?'))return;
  try{
    opsRequireMigration();
    await dbUpdate('recurring_order_occurrences',occ.id,{status:'skipped',decided_by:profile.id,decided_at:new Date().toISOString()});
    if(row.next_date===occ.scheduled_date)await dbUpdate('recurring_orders',row.id,{next_date:opsNextRecurringDate(row,occ.scheduled_date),updated_at:new Date().toISOString()});
    toast('Proposta saltata.');
    render();
  }catch(e){toast(friendlyError(e));}
}

function opsLabelIngredients(product,lot=null){
  if(product?.ingredients_label)return product.ingredients_label;
  const production=lot?state.productions.find(p=>p.id===lot.production_id):null;
  const selected=Array.isArray(production?.selected_ingredients)?production.selected_ingredients:[];
  const names=selected.map(x=>x.name||x.ingredient_name||state.ingredients.find(i=>i.id===(x.ingredient_id||x.id))?.name).filter(Boolean);
  if(names.length)return names.join(', ');
  const recipe=(state.product_recipe_items||[]).filter(r=>r.product_id===product?.id)
    .map(r=>state.ingredients.find(i=>i.id===r.ingredient_id)?.name).filter(Boolean);
  return recipe.length?recipe.join(', '):'Farina di grano tenero, acqua, sale, lievito, olio — DA VALIDARE';
}
function opsLabelsView(){
  const products=sortedProducts(true);
  const lots=[...state.lots].sort((a,b)=>String(a.expiry_date).localeCompare(String(b.expiry_date))).slice(0,50);
  return `<div class="ops-grid">
    <section class="card ops-card"><h3>Etichetta completa lotto</h3>
      <p class="muted">Ingredienti, allergeni, peso netto, scadenza, conservazione, produttore e QR. Testo da validare con HACCP/consulente prima della vendita.</p>
      <label>Lotto<select id="opsLabelLotSelect">${lots.map(l=>`<option value="${l.id}">${esc(l.code)} · ${esc(productName(l.product_id))} · scad. ${fmtDate(l.expiry_date)}</option>`).join('')}</select></label>
      <div class="row"><button class="primary" onclick="printLotLabel(document.getElementById('opsLabelLotSelect').value)">Stampa etichetta completa</button>
      <button onclick="opsLabelSettingsForm()">Imposta testi etichetta</button></div>
    </section>
    <section class="card ops-card"><h3>Testi salvati per prodotto</h3>
      ${products.map(p=>`<div class="ops-label-row"><strong>${esc(p.name)}</strong><span>Peso netto ${esc(p.label_net_weight_g||p.weight_g||'da inserire')} g · Allergeni ${esc(p.allergens||'da inserire')}</span><small>${esc(opsLabelIngredients(p))}</small><button class="small" onclick="opsLabelSettingsForm('${p.id}')">Modifica testi</button></div>`).join('')}
    </section>
  </div>`;
}
function opsLabelSettingsForm(productId=null){
  const product=state.products.find(p=>p.id===productId)||mainProduct();
  if(!product)return toast('Nessun prodotto attivo.');
  genericForm('Testi etichetta · '+product.name,[
    {name:'ingredients_label',label:'Ingredienti in ordine decrescente',type:'textarea',value:product.ingredients_label||opsLabelIngredients(product)},
    {name:'allergens',label:'Allergeni',value:product.allergens||'Glutine',required:true},
    {name:'label_net_weight_g',label:'Peso netto reale (g)',type:'number',step:'1',min:'1',value:product.label_net_weight_g||product.weight_g||''},
    {name:'storage_label',label:'Conservazione e uso',type:'textarea',value:product.storage_label||'Conservare in luogo fresco e asciutto, lontano da calore e luce diretta. Condire e infornare a 220–250°C per 4–8 minuti. Assorbitore di ossigeno non commestibile: rimuovere prima dell’uso.'},
    {name:'producer_label',label:'Produttore / indirizzo',value:product.producer_label||'Menja i Mut — Pizza Lab, Alghero (SS) — indirizzo da completare'},
    {name:'nutrition_label',label:'Valori nutrizionali medi per 100 g',type:'textarea',value:product.nutrition_label||'Energia, grassi, carboidrati, zuccheri, proteine e sale: valori da inserire dopo analisi/validazione.'},
    {name:'label_notes',label:'Note interne validazione',type:'textarea',value:product.label_notes||''}
  ],product,async v=>{
    opsRequireMigration();
    await dbUpdate('products',product.id,v);
    toast('Testi etichetta salvati. Validali con HACCP/consulente prima dell’uso.');
  });
}

/* Etichetta completa: sostituisce la precedente etichetta lotto essenziale. */
function printLotLabel(id){
  const lot=state.lots.find(x=>x.id===id); if(!lot)return;
  const p=state.products.find(x=>x.id===lot.product_id);
  const net=p?.label_net_weight_g||p?.weight_g;
  printDocument('Etichetta lotto '+lot.code,`
    <div style="border:2px solid #111;padding:22px;max-width:640px">
      <div style="display:flex;gap:20px;align-items:flex-start">
        <div style="flex:1">
          <h2 style="margin-top:0">${esc(p?.name||'Base pizza precotta')}</h2>
          <p><strong>Formato:</strong> ${esc(p?.format||'Ø 30 cm')}<br>
          <strong>Peso netto:</strong> ${net?esc(net)+' g':'DA VERIFICARE'}<br>
          <strong>Lotto:</strong> ${esc(lot.code)}<br>
          <strong>Produzione:</strong> ${fmtDate(lot.production_date)}<br>
          <strong>Da consumarsi preferibilmente entro:</strong> ${fmtDate(lot.expiry_date)}</p>
        </div>
        <div style="text-align:center">${qrSvg(opsBasePayload(lot),170)}<div><strong>${esc(lot.code)}</strong></div></div>
      </div>
      <p><strong>Ingredienti:</strong> ${esc(opsLabelIngredients(p,lot))}</p>
      <p><strong>Allergeni:</strong> ${esc(p?.allergens||'Glutine — DA VALIDARE')}</p>
      <p><strong>Conservazione e uso:</strong> ${esc(p?.storage_label||'Conservare in luogo fresco e asciutto, lontano da calore e luce diretta. Condire e infornare a 220–250°C per 4–8 minuti. Assorbitore di ossigeno non commestibile: rimuovere prima dell’uso.')}</p>
      <p><strong>Valori nutrizionali medi per 100 g:</strong> ${esc(p?.nutrition_label||'Da inserire dopo analisi/validazione.')}</p>
      <p><strong>Produttore:</strong> ${esc(p?.producer_label||'Menja i Mut — Pizza Lab, Alghero (SS) — indirizzo da completare')}</p>
      <p style="border-top:1px solid #999;padding-top:10px"><strong>DA VALIDARE</strong> con HACCP/consulente alimentare prima della vendita: ingredienti, allergeni, peso netto reale, valori nutrizionali, diciture e indirizzo produttore.</p>
    </div>`);
}

function opsStableStringify(value){
  if(value===null||typeof value!=='object')return JSON.stringify(value);
  if(Array.isArray(value))return '['+value.map(opsStableStringify).join(',')+']';
  return '{'+Object.keys(value).sort().map(k=>JSON.stringify(k)+':'+opsStableStringify(value[k])).join(',')+'}';
}
async function opsBackupChecksum(stateData){ return sha256Hex(opsStableStringify(stateData)); }
async function opsRecordBackupRun(kind,fileName,sha256,counts,complete,omitted,notes){
  if(operationsMigrationMissing)return;
  try{
    await dbInsert('backup_runs',{kind,file_name:fileName||null,sha256:sha256||null,
      total_rows:Object.values(counts||{}).reduce((a,n)=>a+Number(n||0),0),
      table_counts:counts||{},complete:!!complete,omitted_tables:omitted||[],notes:notes||null,created_by:profile?.id||null});
  }catch(e){ console.warn('backup_runs',e.message); }
}
function opsBackupVerifyHtml(){
  const r=opsBackupReport;
  if(!r)return '<p class="muted">Scegli un file backup JSON: controllo checksum, tabelle, conteggi e collegamenti principali senza modificare dati.</p>';
  return `<div class="notice ${r.ok?'':'error'}"><strong>${r.ok?'Backup verificato':'Backup da controllare'}</strong><br>
    File ${esc(r.file_name)} · esportato ${esc(r.exported_at||'data non indicata')} · ${r.total_rows} righe · completezza dichiarata: ${r.complete?'completo':'incompleto'}<br>
    Checksum SHA-256: ${r.checksum_status==='ok'?'corretto':r.checksum_status==='missing'?'assente (backup vecchio)':'NON corrispondente'}<br>
    ${r.omitted.length?'Tabelle omesse: '+esc(r.omitted.join(', '))+'<br>':''}
    ${r.problems.length?'Problemi: '+esc(r.problems.join(' · ')):'Nessun problema strutturale rilevato.'}
    </div>
    <div class="row"><button class="primary" onclick="opsGuidedRestore()">Ripristino guidato sicuro</button></div>`;
}
async function opsVerifyBackupFile(event){
  const file=event.target.files?.[0]; if(!file)return;
  try{
    const data=JSON.parse(await file.text());
    const incoming=data.state||data;
    if(!incoming||typeof incoming!=='object'||Array.isArray(incoming))throw new Error('Struttura backup non valida.');
    const problems=[], counts={};
    for(const table of TABLES){
      if(!Array.isArray(incoming[table])){if(!OPTIONAL_TABLES.has(table))problems.push('tabella mancante '+table);counts[table]=0;}
      else counts[table]=incoming[table].length;
    }
    const ids=table=>new Set((incoming[table]||[]).map(r=>r.id).filter(Boolean));
    const customers=ids('customers'),orders=ids('orders'),products=ids('products'),lots=ids('lots');
    const broken=[
      ['ordini senza cliente',(incoming.orders||[]).filter(o=>o.customer_id&&!customers.has(o.customer_id)).length],
      ['righe ordine senza ordine',(incoming.order_items||[]).filter(i=>i.order_id&&!orders.has(i.order_id)).length],
      ['righe ordine senza prodotto',(incoming.order_items||[]).filter(i=>i.product_id&&!products.has(i.product_id)).length],
      ['allocazioni senza ordine/lotto',(incoming.lot_allocations||[]).filter(a=>(a.order_id&&!orders.has(a.order_id))||(a.lot_id&&!lots.has(a.lot_id))).length]
    ].filter(([,n])=>n>0);
    broken.forEach(([label,n])=>problems.push(label+': '+n));
    let checksumStatus='missing';
    if(data.sha256){
      const actual=await opsBackupChecksum(incoming);
      checksumStatus=actual===data.sha256?'ok':'mismatch';
      if(checksumStatus!=='ok')problems.push('checksum non corrispondente');
    }
    if(data.counts){
      for(const [table,count] of Object.entries(data.counts))
        if(Number(count)!==Number(counts[table]||0))problems.push('conteggio diverso '+table);
    }
    opsBackupReport={
      ok:!problems.length,file_name:file.name,exported_at:data.exported_at||'',
      complete:data.complete!==false&&!(data.omitted_tables||[]).length,
      omitted:data.omitted_tables||[],counts,total_rows:Object.values(counts).reduce((a,n)=>a+n,0),
      checksum_status:checksumStatus,sha256:data.sha256||null,problems,data,incoming
    };
    await opsRecordBackupRun('verify',file.name,data.sha256||null,counts,opsBackupReport.complete,opsBackupReport.omitted,problems.join(' · ')||'Verifica superata');
    toast(opsBackupReport.ok?'Backup verificato correttamente.':'Backup letto, ma ci sono problemi da controllare.');
    render();
  }catch(e){
    opsBackupReport=null;
    toast('Verifica backup non riuscita: '+friendlyError(e));
  }finally{event.target.value='';}
}
async function opsGuidedRestore(){
  const r=opsBackupReport;
  if(!r)return toast('Verifica prima un file backup.');
  if(!r.ok&&!confirm('Il backup ha problemi ('+r.problems.join(' · ')+'). Continuare comunque con il piano di ripristino?'))return;
  if(!HAS_SUPABASE){
    if(!confirm('Ripristinare questo backup nella demo locale? I dati demo attuali verranno sostituiti.'))return;
    const seed=demoSeed(); state={...seed};
    for(const t of TABLES)state[t]=Array.isArray(r.incoming[t])?r.incoming[t]:(seed[t]||[]);
    saveDemo();
    await opsRecordBackupRun('restore_plan',r.file_name,r.sha256,r.counts,r.complete,r.omitted,'Ripristino demo locale eseguito');
    toast('Backup ripristinato nella demo locale.');
    render();
    return;
  }
  const plan=[
    'PIANO DI RIPRISTINO SICURO — GESTIONALE MENJA I MUT',
    'File: '+r.file_name,
    'Esportato: '+(r.exported_at||'non indicato'),
    'Righe totali: '+r.total_rows,
    'Checksum: '+r.checksum_status,
    'Completo: '+(r.complete?'sì':'no'),
    'Tabelle omesse: '+(r.omitted.join(', ')||'nessuna'),
    '',
    '1. Non sovrascrivere mai il progetto Supabase attivo senza una copia verificata.',
    '2. Crea un nuovo progetto Supabase gratuito di prova.',
    '3. Esegui supabase/schema.sql nel SQL Editor del nuovo progetto.',
    '4. Importa le tabelle rispettando le chiavi esterne: customers/products/ingredients/suppliers, poi orders/productions/lots, poi relazioni, chat, fidelity e operative.',
    '5. Ricrea gli account Auth: il JSON non contiene password; ricollega profiles.customer_id.',
    '6. Verifica conteggi, login admin/cliente, ordini, lotti, chat e push prima di cambiare config.js.',
    '7. Solo dopo la prova, punta l’app al nuovo progetto e conserva il vecchio come fallback.',
    '',
    'Conteggi per tabella:',
    ...Object.entries(r.counts).map(([t,n])=>'- '+t+': '+n)
  ].join('\n');
  download('piano-ripristino-menja-i-mut-'+todayISO()+'.txt',plan,'text/plain');
  await opsRecordBackupRun('restore_plan',r.file_name,r.sha256,r.counts,r.complete,r.omitted,'Piano guidato scaricato; nessun dato sovrascritto');
  openModal('Ripristino guidato sicuro',`<p>Ho scaricato il piano di ripristino. <strong>Non ho sovrascritto nessun dato</strong>: il ripristino Supabase va provato prima su un progetto separato, perché account/password Auth non sono nel JSON.</p>
    <ol><li>Crea un progetto Supabase di prova.</li><li>Esegui <code>schema.sql</code>.</li><li>Importa le tabelle in ordine di dipendenza.</li><li>Ricrea account e collegamenti cliente.</li><li>Verifica tutto prima di cambiare configurazione.</li></ol>
    <p class="muted">Conteggi verificati: ${r.total_rows} righe · checksum ${esc(r.checksum_status)} · ${r.complete?'backup completo':'backup incompleto'}.</p>`);
}

init();
