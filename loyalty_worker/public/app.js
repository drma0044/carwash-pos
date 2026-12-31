import { BUSINESS } from './business.js';

const $ = (id) => document.getElementById(id);
const GOAL = 5;
const KEY = 'carwash_vip';

// بيانات المغسلة من business.json
document.title = `بطاقة ${BUSINESS.name}`;
$('brandLine').textContent = BUSINESS.name;
for (const [id, { name, activity }] of Object.entries(BUSINESS.branches)) {
  $('branch').add(new Option(`${name} - ${activity}`, id));
}
const SINGLE = Object.keys(BUSINESS.branches).length === 1;
if (SINGLE) $('branch').selectedIndex = 1; // الخيار الأول «اختر الفرع»
$('footBranches').textContent = Object.values(BUSINESS.branches).map((b) => b.name).join(' و');
$('footPhone').textContent = BUSINESS.phone;
$('footPhone').href = `tel:+${BUSINESS.countryCode}${BUSINESS.phone}`;

/** اسم الفرع ونشاطه من القائمة المنسدلة نفسها. */
const branchLabel = (id) => [...$('branch').options].find((o) => o.value === id && id)?.text ?? '';
const branchName = (id) => branchLabel(id).split(' - ')[0];
/** أعلى البطاقة: اسم المغسلة مع الفرع، وتحته نشاطه. */
function drawBranch(id) {
  const [name, activity] = branchLabel(id).split(' - ');
  $('brandLine').textContent = name ? `${BUSINESS.name} - ${name}` : BUSINESS.name;
  $('branchLine').textContent = activity ?? 'بطاقة العميل المميز';
}

// ------------------------------------------------ ربط الهاتف (نسخة احتياطية عن الكوكي)
const store = {
  get() { try { return localStorage.getItem(KEY); } catch { return null; } },
  set(v) { try { localStorage.setItem(KEY, v); } catch { /* وضع التصفح الخاص */ } },
};
function newDevice() {
  const id = [...crypto.getRandomValues(new Uint8Array(24))].map((b) => b.toString(16).padStart(2, '0')).join('');
  store.set(id);
  return id;
}

class ApiError extends Error {}
async function api(path, body = {}) {
  let res, data;
  try {
    res = await fetch(`/api/${path}`, {
      method: 'POST', keepalive: true, headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ device: store.get(), ...body }),
    });
    data = await res.json();
  } catch {
    throw Object.assign(new ApiError('تحقق من اتصال الإنترنت ثم حاول مرة أخرى.'), { code: 'network' });
  }
  if (!res.ok) throw Object.assign(new ApiError(data.message), { code: data.error, branch: data.branch });
  if (data.device) store.set(data.device);
  return data;
}

// ------------------------------------------------ العرض
const STAR = '<svg viewBox="0 0 24 24" aria-hidden="true"><path stroke-linejoin="round" d="M12 1.8l3.1 6.5 7.1.9-5.2 4.9 1.3 7.1L12 17.8l-6.3 3.4L7 14.1 1.8 9.2l7.1-.9z"/></svg>';

function drawCard({ name, branch = $('branch').value, stars = 0, has_free_wash: free = false }, { fresh = false } = {}) {
  $('pass').classList.remove('wait');
  $('pass').classList.toggle('free', free);
  drawBranch(branch);
  $('cardName').textContent = name || 'اسمك هنا';
  $('count').textContent = `${stars} / ${GOAL}`;
  $('reward').textContent = free ? 'غسلة مجانية جاهزة' : `${GOAL} نجوم = غسلة مجانية`;
  $('stars').setAttribute('aria-label', `${stars} من ${GOAL} نجوم`);
  $('stars').innerHTML = Array.from({ length: GOAL }, (_, i) =>
    `<li class="${i < stars ? 'on' : ''}${fresh && i === stars - 1 ? ' new' : ''}">${STAR}</li>`).join('');
}

function say(title, text) {
  $('title').textContent = title;
  $('text').textContent = text;
}

function show({ form = false, pick = false, add = null, wallet = null, retry = null, note = '' } = {}) {
  walletCheck += 1; // يوقف أي متابعة سابقة لحالة المحفظة
  $('status').hidden = true;
  $('pick').hidden = !pick || SINGLE;
  $('form').hidden = !form;
  $('add').hidden = !add;
  $('add').onclick = add;
  $('wallet').hidden = !wallet;
  if (wallet) $('wallet').href = wallet;
  $('retry').hidden = !retry;
  $('retry').onclick = retry;
  $('note').hidden = !note;
  $('note').textContent = note;
}

// ------------------------------------------------ هل أُضيفت البطاقة إلى المحفظة؟
let walletCheck = 0;
let walletOpened = false;

function walletState(kind) {
  const [text, button] = {
    busy: ['نتأكد من إضافة البطاقة', 'أضف البطاقة إلى المحفظة'],
    added: ['تمت إضافة البطاقة إلى محفظتك', 'افتح رابط البطاقة'],
    missing: ['لم تُضف البطاقة إلى محفظتك بعد', 'أضف البطاقة إلى المحفظة'],
    unknown: ['تعذر التأكد من إضافة البطاقة الآن', 'أضف البطاقة إلى المحفظة'],
  }[kind];
  $('status').textContent = text;
  $('status').className = `status ${kind === 'added' ? 'ok' : kind === 'busy' ? 'busy' : ''}`;
  $('status').hidden = false;
  $('wallet').textContent = button;
  $('wallet').classList.toggle('plain', kind === 'added');
}

/** بعد فتح رابط المحفظة ننتظر التسجيل قليلاً، لأن الهاتف يبلّغ بالإضافة بعد لحظات. */
async function confirmWallet(card, tries = 1) {
  const run = ++walletCheck;
  walletState(card.wallet_added ? 'added' : 'busy');
  for (let i = 0; i < tries; i++) {
    if (i) await new Promise((done) => setTimeout(done, 3000));
    if (run !== walletCheck) return;
    try {
      card.wallet_added = (await api('wallet-status', { branch: card.branch })).wallet_added;
    } catch {
      if (run === walletCheck && i === tries - 1) walletState(card.wallet_added ? 'added' : 'unknown');
      continue;
    }
    if (run !== walletCheck) return;
    if (card.wallet_added) return walletState('added');
    if (i === tries - 1) walletState('missing');
  }
}

$('wallet').addEventListener('click', () => {
  walletOpened = true;
  // الخادم يراقب الإضافة ويرسل إشعار التأكيد حتى لو لم يرجع العميل إلى الصفحة
  api('wallet-watch', { branch: $('branch').value }).catch(() => {});
});
function returned() {
  const card = cardOf($('branch').value);
  if (document.visibilityState !== 'visible' || !walletOpened || $('wallet').hidden || !card) return;
  walletOpened = false;
  confirmWallet(card, 7);
}
document.addEventListener('visibilitychange', returned);
addEventListener('pageshow', returned);

const left = (stars) => {
  const n = GOAL - stars;
  return n === 1 ? 'بقيت نجمة واحدة على غسلتك المجانية.'
    : n === 2 ? 'بقيت نجمتان على غسلتك المجانية.'
      : `بقيت ${n} نجوم على غسلتك المجانية.`;
};

function showCard(card, title, text) {
  $('branch').value = card.branch;
  drawCard(card);
  say(title ?? `أهلاً ${card.name}`, text ?? (card.has_free_wash
    ? `لديك غسلة مجانية. امسح الباركود عند كاشير ${branchName(card.branch)} لاستخدامها.` : left(card.stars)));
  if (!card.share_url) return show({ pick: true, retry: home, note: 'تسجيلك محفوظ، وبطاقة المحفظة قيد التجهيز.' });
  show({ pick: true, wallet: card.share_url, note: SINGLE ? '' : 'لكل فرع بطاقة ونجوم منفصلة. اختر الفرع لعرض بطاقته.' });
  confirmWallet(card);
}

/** العميل مسجل في فرع، وهذا الفرع بلا بطاقة: ضغطة واحدة تكفي. */
function offerBranch(branch, after) {
  $('branch').value = branch;
  drawCard({ name: cards[0].name, branch });
  say(`بطاقة ${branchName(branch)}`, 'ليست لديك بطاقة في هذا الفرع بعد. نجومها منفصلة عن بطاقتك الأخرى.');
  $('add').textContent = `احصل على بطاقة ${branchName(branch)}`;
  show({
    pick: true,
    add: async () => {
      $('add').disabled = true;
      try {
        cards = (await api('register', { branch })).cards;
        if (after) await after();
        else showCard(cardOf(branch), 'بطاقتك جاهزة', 'أضفها إلى محفظة هاتفك لتتابع نجومك.');
      } catch (e) {
        fail(e, () => offerBranch(branch, after));
      } finally {
        $('add').disabled = false;
      }
    },
  });
}

$('branch').addEventListener('change', () => {
  const branch = $('branch').value;
  if (!cards.length) { drawBranch(branch); formError(); return; }
  const card = cardOf(branch);
  if (card) showCard(card); else offerBranch(branch);
});

function fail(e, retry) {
  drawCard(cardOf($('branch').value) ?? {});
  say(e.code === 'network' ? 'لا يوجد اتصال' : 'تعذر إتمام العملية', e.message);
  show({ retry });
}

// ------------------------------------------------ الصفحات
let cards = [];
const cardOf = (branch) => cards.find((c) => c.branch === branch);

async function home() {
  try {
    cards = (await api('me')).cards;
    const branch = $('branch').value;
    if (branch && !cardOf(branch)) offerBranch(branch);
    else showCard(cardOf(branch) ?? cards[0]);
  } catch (e) {
    if (e.code === 'not_registered') return joinForm();
    fail(e, home);
  }
}

async function scan(token) {
  say('نسجل نجمتك', 'لحظة من فضلك.');
  show();
  try {
    const result = await api('scan', { token });
    cards = (await api('me').catch(() => ({ cards }))).cards;
    const card = cardOf(result.branch) ?? { name: '', branch: result.branch };
    Object.assign(card, { stars: result.stars, has_free_wash: result.has_free_wash });
    if (result.type === 'redeemed') {
      showCard(card, 'بالعافية! استخدمت غسلتك المجانية', 'بدأت دورة جديدة، واجمع 5 نجوم للغسلة القادمة.');
    } else if (result.type === 'completed') {
      showCard(card, 'مبروك! لديك غسلة مجانية', `استخدمها في زيارتك القادمة إلى ${branchName(result.branch)} بمسح الباركود عند الكاشير.`);
    } else {
      showCard(card, 'وصلت نجمتك', left(result.stars));
    }
    drawCard(card, { fresh: result.type !== 'redeemed' });
  } catch (e) {
    if (e.code === 'network') return fail(e, () => scan(token));
    if (e.code === 'not_registered') {
      if (e.branch) $('branch').value = e.branch;
      await joinForm();
      say('سجّل أولاً لتجمع النجوم', 'بعد التسجيل امسح باركود الكاشير مرة أخرى. إذا كانت لديك بطاقة من هاتف سابق، اطلب من الكاشير رابط الاسترجاع.');
      return;
    }
    cards = (await api('me').catch(() => ({ cards }))).cards;
    // بعد إنشاء البطاقة نحتسب المسحة نفسها إن بقي الباركود صالحاً
    if (e.code === 'no_branch_card' && cards.length) return offerBranch(e.branch, () => scan(token));
    // رفض المسح: نعرض البطاقة كما هي مع السبب
    if (cards.length) drawCard(cards[0]);
    say(e.code === 'cooldown' ? 'نجمتك مسجلة لهذه الزيارة' : 'الباركود لم يعد صالحاً', e.message);
    show();
  }
}

async function recover(token) {
  say('نسترجع بطاقتك', 'لحظة من فضلك.');
  show();
  try {
    cards = (await api('recover', { token })).cards;
    showCard(cards[0], cards.length > 1 ? 'رجعت بطاقاتك' : 'رجعت بطاقتك', 'نجومك محفوظة كما كانت.');
  } catch (e) {
    fail(e, e.code === 'network' ? () => recover(token) : home);
  }
}

// ------------------------------------------------ التسجيل
let botToken = '';
let widget = null;
let ready = null;

function loadForm() {
  ready ??= (async () => {
    const config = await (await fetch('/api/config')).json();
    $('country').innerHTML = '';
    for (const c of config.countries) $('country').add(new Option(`${c.name} ${c.code}`, c.code));
    await new Promise((resolve, reject) => {
      const script = document.createElement('script');
      script.src = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
      script.onload = resolve;
      script.onerror = reject;
      document.head.append(script);
    });
    widget = turnstile.render('#bot', {
      sitekey: config.turnstile_site_key, language: 'ar', size: 'flexible', appearance: 'interaction-only',
      callback: (t) => { botToken = t; },
      'expired-callback': () => { botToken = ''; },
    });
  })();
  return ready;
}

async function joinForm() {
  drawCard({ name: $('name').value.trim() });
  say('اجمع 5 نجوم، والغسلة علينا', 'اختر الفرع واكتب اسمك ورقم هاتفك لتحصل على بطاقتك.');
  show({ form: true, pick: true });
  try { await loadForm(); } catch { ready = null; fail(new ApiError('تحقق من اتصال الإنترنت ثم حاول مرة أخرى.'), joinForm); }
}

function formError(message) {
  $('err').textContent = message ?? '';
  $('err').hidden = !message;
}

$('name').addEventListener('input', () => { $('cardName').textContent = $('name').value.trim() || 'اسمك هنا'; });

$('form').addEventListener('submit', async (event) => {
  event.preventDefault();
  formError();
  if (!$('branch').value) { formError('اختر الفرع.'); return $('branch').focus(); }
  if ($('name').value.trim().length < 2) { formError('اكتب اسمك.'); return $('name').focus(); }
  if (!$('phone').value.trim()) { formError('اكتب رقم هاتفك.'); return $('phone').focus(); }
  if (!botToken) return formError('لحظة، نتحقق من المتصفح. اضغط مرة أخرى بعد ثانيتين.');
  const button = $('join');
  button.disabled = true;
  button.textContent = 'نجهز بطاقتك';
  try {
    const result = await api('register', {
      branch: $('branch').value,
      name: $('name').value, country: $('country').value, phone: $('phone').value,
      turnstile: botToken, device: store.get() ?? newDevice(),
    });
    cards = result.cards;
    const card = cardOf($('branch').value);
    if (result.status === 'already_bound') showCard(card, 'هذا الهاتف لديه بطاقة', 'لكل هاتف بطاقة واحدة في كل فرع، وهذه بطاقتك.');
    else showCard(card, 'بطاقتك جاهزة', 'أضفها إلى محفظة هاتفك لتتابع نجومك.');
    scrollTo({ top: 0, behavior: 'smooth' });
  } catch (e) {
    formError(e.message);
    botToken = '';
    if (widget !== null) turnstile.reset(widget);
  } finally {
    button.disabled = false;
    button.textContent = 'احصل على بطاقتك';
  }
});

// ------------------------------------------------ البداية
$('tip').hidden = !/FBAN|FBAV|Instagram|Snapchat|musical_ly|TikTok|Twitter|Line\//i.test(navigator.userAgent);
const asked = new URLSearchParams(location.search).get('branch');
if (branchName(asked)) $('branch').value = asked;
drawCard({});
$('pass').classList.add('wait');
const token = location.hash.slice(1);
const page = location.pathname;
// الرمز لا يبقى في الرابط حتى لا يُعاد إرساله عند تحديث الصفحة
if (token) history.replaceState(null, '', '/card');
if (page === '/s' && token) scan(token);
else if (page === '/r' && token) recover(token);
else home();
