import { Firestore } from './firestore.js';
import { GoogleAuth } from './google.js';
import {
  BRANCH_INFO, BRANCHES, COUNTRIES, QR_GRACE_SECONDS, QR_SECONDS, STARS_GOAL,
  cardId, decideScan, mergeSettings, normalizeName, normalizePhone, validateSettings,
} from './loyalty.js';
import {
  ApiError, isDeviceId, isToken, json, normalizeDigits, randomToken, sha256,
} from './util.js';
import { WalletApi, buildPass } from './wallet.js';

const COOKIE = 'carwash_vip';
const YEAR = 31_536_000;
const ISSUE_LEASE_MS = 60_000;
const after = (now, seconds) => new Date(now.getTime() + seconds * 1000);

/** كل منطق الولاء. `fetch` و `now` يُستبدلان في الاختبارات. */
export function createApp(env, { fetch = (...a) => globalThis.fetch(...a), now = () => new Date(), sleep = (ms) => new Promise((r) => setTimeout(r, ms)) } = {}) {
  const projectId = env.FIREBASE_PROJECT_ID;
  const auth = new GoogleAuth({ serviceAccount: env.FIREBASE_SERVICE_ACCOUNT, projectId, fetch });
  const db = new Firestore({ auth, projectId, fetch, host: env.FIRESTORE_HOST });

  // ---------------------------------------------------------------- مشترك

  async function loadSettings() {
    return mergeSettings((await db.get('loyalty_settings/main'))?.data);
  }

  async function walletContext() {
    const [settings, secret] = await db.getAll(['loyalty_settings/main', 'loyalty_private/main']);
    return {
      settings: mergeSettings(settings?.data),
      wallet: new WalletApi({ fetch, apiKey: secret?.data.wallet_api_key || env.WALLETWALLET_API_KEY }),
    };
  }

  /** يحجز محاولة قبل تنفيذها حتى لا تتجاوز الطلبات المتزامنة الحد. */
  async function consumeAttempt(key, limit, windowSeconds) {
    const path = `rate_limits/${await sha256(key)}`;
    await db.transaction(async (tx) => {
      const [doc] = await tx.getAll(path);
      const active = doc && doc.data.expires_at > now();
      const count = active ? doc.data.count : 0;
      if (count >= limit) {
        const minutes = Math.ceil((doc.data.expires_at - now()) / 60_000);
        throw new ApiError(429, 'too_many', `محاولات كثيرة. حاول بعد ${minutes} دقيقة.`);
      }
      tx.set(path, {
        count: count + 1,
        expires_at: active ? doc.data.expires_at : after(now(), windowSeconds),
      });
    });
    return () => db.commit([{ kind: 'delete', path }]);
  }

  /** يعيد محاولة واحدة ناجحة إلى الحد دون تصفير المحاولات الخاطئة. */
  async function refundAttempt(key) {
    const path = `rate_limits/${await sha256(key)}`;
    await db.transaction(async (tx) => {
      const [doc] = await tx.getAll(path);
      if (doc?.data.count > 0) tx.set(path, { ...doc.data, count: doc.data.count - 1 });
    });
  }

  // ---------------------------------------------------------------- العميل

  const deviceCookie = (secret) =>
    `${COOKIE}=${secret}; Path=/; Max-Age=${YEAR}; HttpOnly; Secure; SameSite=Lax`;

  /**
   * يتعرف على الهاتف من الكوكي، ثم من النسخة الاحتياطية التي ترسلها الصفحة من localStorage.
   * يعيد السر الصالح ورقم العميل المرتبط به، أو null.
   */
  async function findDevice(request, body) {
    const cookie = (request.headers.get('cookie') ?? '').match(
      new RegExp(`(?:^|;\\s*)${COOKIE}=([0-9a-f]{48})(?:;|$)`),
    )?.[1];
    for (const secret of new Set([cookie, body?.device])) {
      if (!isToken(secret)) continue;
      const doc = await db.get(`vip_devices/${await sha256(secret)}`);
      if (doc) return { secret, phone: doc.data.phone };
    }
    return null;
  }

  const cardPath = (phone, branch) => `vip_customers/${cardId(phone, branch)}`;
  const cardPaths = (phone) => BRANCHES.map((branch) => cardPath(phone, branch));

  /** بطاقات العميل في كل الفروع. */
  const loadCards = async (phone) => (await db.getAll(cardPaths(phone))).filter(Boolean).map((d) => d.data);

  const cardView = (customer) => ({
    branch: customer.branch_id,
    name: customer.name,
    phone: customer.phone,
    stars: customer.stars_count,
    goal: STARS_GOAL,
    has_free_wash: customer.has_free_wash,
    share_url: customer.share_url ?? null,
    wallet_added: customer.wallet_added === true,
  });

  /** يصدر البطاقة إن لم تصدر. الحجز المؤقت يمنع إصدار بطاقتين لنفس الرقم. */
  async function ensurePass(path, origin) {
    const customer = await db.transaction(async (tx) => {
      const [doc] = await tx.getAll(path);
      if (!doc) throw new ApiError(404, 'not_registered', 'لا توجد بطاقة لهذا الرقم.');
      if (doc.data.pass_serial) return doc.data;
      if (doc.data.pass_issuing_until > now()) return { ...doc.data, busy: true };
      tx.update(path, { pass_issuing_until: after(now(), ISSUE_LEASE_MS / 1000) });
      return doc.data;
    });
    if (customer.pass_serial || customer.busy) return customer;
    try {
      const { settings, wallet } = await walletContext();
      const pass = await wallet.create(buildPass(customer, settings, origin));
      const update = { pass_serial: pass.serialNumber, share_url: pass.shareUrl, pass_issuing_until: null };
      await db.update(path, update);
      return { ...customer, ...update };
    } catch (e) {
      console.error('pass issue failed', e.message);
      await db.update(path, { pass_issuing_until: null }).catch(() => {});
      return customer; // يبقى التسجيل محفوظاً ويُعاد الإصدار عند فتح الصفحة
    }
  }

  async function verifyTurnstile(token, ip) {
    const res = await fetch('https://challenges.cloudflare.com/turnstile/v0/siteverify', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ secret: env.TURNSTILE_SECRET, response: String(token ?? ''), remoteip: ip }),
    });
    if (!res.ok || (await res.json()).success !== true) {
      throw new ApiError(403, 'bot_check', 'تعذر التحقق. حدّث الصفحة وحاول مرة أخرى.');
    }
  }

  async function register({ request, body, ip, origin }) {
    if (!BRANCHES.includes(body.branch)) throw new ApiError(400, 'bad_branch', 'اختر الفرع.');
    const device = await findDevice(request, body);
    const owned = device ? await loadCards(device.phone) : [];
    // هاتف معروف: لا نعيد طلب الاسم والرقم، ونفتح له بطاقة الفرع إن لم تكن موجودة
    const known = owned.length ? device : null;
    const reply = async (secret, status, code) => {
      const cards = [];
      for (const c of await loadCards(phone)) cards.push(cardView(await ensurePass(cardPath(phone, c.branch_id), origin)));
      return json({ status, cards, device: secret }, code, { 'set-cookie': deviceCookie(secret) });
    };
    const name = known ? owned[0].name : normalizeName(body.name);
    const phone = known ? known.phone : normalizePhone(body.country, body.phone);
    if (owned.some((c) => c.branch_id === body.branch)) return reply(known.secret, 'already_bound', 200);
    if (!known) await verifyTurnstile(body.turnstile, ip);
    await consumeAttempt(`register:${ip}`, 20, 3600);

    // الصفحة تولّد السر وتحفظه قبل الإرسال: إذا انقطعت الشبكة تتعرف الإعادة على نفس الهاتف
    const secret = known ? known.secret : isToken(body.device) ? body.device : randomToken();
    const hash = await sha256(secret);
    const path = cardPath(phone, body.branch);
    const created = await db.transaction(async (tx) => {
      const docs = (await tx.getAll(...cardPaths(phone))).filter(Boolean);
      // الرقم مملوك لهاتف واحد في كل الفروع
      if (docs.some((d) => d.data.device_hash !== hash)) {
        throw new ApiError(409, 'phone_taken',
          'هذا الرقم لديه بطاقة مسجلة من هاتف آخر. اطلب من المغسلة إرسال رابط الاسترجاع على واتساب.');
      }
      if (docs.some((d) => d.data.branch_id === body.branch)) return false;
      tx.set(path, {
        name, phone, branch_id: body.branch, stars_count: 0, has_free_wash: false, last_scan_at: null,
        total_stars: 0, free_washes_used: 0, pass_serial: null, share_url: null, pass_issuing_until: null,
        pass_sync_pending: false, wallet_added: false, wallet_check_at: after(now(), 60),
        wallet_seen: 0, wallet_saves: 0, wallet_notices: 0,
        device_hash: hash, created_at: now(),
      });
      tx.set(`vip_devices/${hash}`, { phone, created_at: now() });
      return true;
    });
    return reply(secret, created ? 'registered' : 'already_bound', created ? 201 : 200);
  }

  async function me({ request, body, origin }) {
    const device = await findDevice(request, body);
    const owned = device ? await loadCards(device.phone) : [];
    if (!owned.length) throw new ApiError(404, 'not_registered', 'هذا الهاتف غير مرتبط ببطاقة.');
    const cards = [];
    for (const c of owned) cards.push(cardView(await ensurePass(cardPath(c.phone, c.branch_id), origin)));
    // تجديد الكوكي مع كل زيارة
    return json({ cards, device: device.secret }, 200, { 'set-cookie': deviceCookie(device.secret) });
  }

  /**
   * يسأل WalletWallet عن البطاقة ويحفظ النتيجة للأدمن. كل إضافة جديدة ترفع wallet_notices مرة
   * واحدة داخل معاملة، فيرسل syncPass إشعار التأكيد للعميل دون تكرار مهما تزامنت الفحوص.
   */
  async function checkWallet(path, customer, origin) {
    const { wallet } = await walletContext();
    const { added, seen, saves } = await wallet.presence(customer.pass_serial);
    const isNew = await db.transaction(async (tx) => {
      const [doc] = await tx.getAll(path);
      if (!doc) return false;
      const c = doc.data;
      const fresh = added && (seen > (c.wallet_seen ?? 0) || saves > (c.wallet_saves ?? 0));
      const idle = now().getTime() - Math.max(c.created_at?.getTime() ?? 0, c.last_scan_at?.getTime() ?? 0);
      // من لم يضفها: كل دقيقة في أول ربع ساعة، ثم كل نصف ساعة ليوم واحد بعد آخر نشاط
      const next = added || idle >= 86_400_000 ? null : after(now(), idle < 900_000 ? 60 : 1800);
      tx.update(path, {
        wallet_added: added, wallet_check_at: next,
        wallet_seen: Math.max(seen, c.wallet_seen ?? 0), wallet_saves: saves,
        ...(fresh && { wallet_notices: (c.wallet_notices ?? 0) + 1, pass_sync_pending: true }),
      });
      return fresh;
    });
    if (isNew) await syncPass(path, origin);
    return added;
  }

  async function ownCard({ request, body }) {
    const device = await findDevice(request, body);
    const path = device && BRANCHES.includes(body.branch) ? cardPath(device.phone, body.branch) : null;
    const doc = path && (await db.get(path));
    if (!doc?.data.pass_serial) throw new ApiError(404, 'not_registered', 'لا توجد بطاقة لهذا الفرع.');
    return { path, customer: doc.data };
  }

  async function walletStatus(ctx) {
    const { path, customer } = await ownCard(ctx);
    try {
      return json({ wallet_added: await checkWallet(path, customer, ctx.origin) });
    } catch (e) {
      console.error('wallet check failed', e.message);
      throw new ApiError(502, 'wallet_unavailable', 'تعذر التأكد من إضافة البطاقة الآن.');
    }
  }

  /** عند ضغط زر الإضافة: نراقب 25 ثانية ليصل الإشعار فوراً، ثم تكمل المهمة المجدولة. */
  async function walletWatch(ctx) {
    const { path, customer } = await ownCard(ctx);
    ctx.waitUntil((async () => {
      try {
        const { wallet } = await walletContext();
        for (let i = 0; i < 5; i++) {
          await sleep(5000);
          const { added, seen, saves } = await wallet.presence(customer.pass_serial);
          if (added && (seen > (customer.wallet_seen ?? 0) || saves > (customer.wallet_saves ?? 0))) {
            await checkWallet(path, customer, ctx.origin);
            return;
          }
        }
        await db.update(path, { wallet_check_at: now() });
      } catch (e) {
        console.error('wallet watch failed', e.message);
      }
    })());
    return json({ ok: true });
  }

  async function recover({ request, body }) {
    if (!isToken(body.token)) throw new ApiError(410, 'link_expired', 'رابط الاسترجاع غير صالح.');
    const linkPath = `recovery_links/${await sha256(body.token)}`;
    const current = (await findDevice(request, body))?.phone;
    const secret = randomToken();
    const hash = await sha256(secret);
    const cards = await db.transaction(async (tx) => {
      const [link] = await tx.getAll(linkPath);
      if (!link || link.data.expires_at <= now()) {
        throw new ApiError(410, 'link_expired', 'انتهت صلاحية رابط الاسترجاع. اطلب رابطاً جديداً من المغسلة.');
      }
      const { phone } = link.data;
      if (current && current !== phone) {
        throw new ApiError(409, 'device_taken', 'هذا الهاتف مرتبط ببطاقة عميل آخر.');
      }
      const docs = (await tx.getAll(...cardPaths(phone))).filter(Boolean);
      if (!docs.length) throw new ApiError(404, 'not_registered', 'لا توجد بطاقة لهذا الرقم.');
      for (const old of new Set(docs.map((d) => d.data.device_hash))) if (old) tx.delete(`vip_devices/${old}`);
      tx.set(`vip_devices/${hash}`, { phone, created_at: now() });
      for (const d of docs) tx.update(cardPath(phone, d.data.branch_id), { device_hash: hash });
      tx.delete(linkPath);
      return docs.map((d) => cardView(d.data));
    });
    return json({ status: 'recovered', cards, device: secret }, 200, {
      'set-cookie': deviceCookie(secret),
    });
  }

  // ---------------------------------------------------------------- المسح

  async function scan({ request, body, origin, waitUntil }) {
    const [qrDevice, qrToken] = String(body.token ?? '').split('.');
    const expired = new ApiError(410, 'qr_expired', 'انتهت صلاحية الباركود. امسح الباركود الجديد من شاشة الكاشير.');
    if (!isDeviceId(qrDevice) || !isToken(qrToken)) throw expired;
    const phone = (await findDevice(request, body))?.phone;
    const tokenHash = await sha256(qrToken);
    const qrPath = `dynamic_qr_tokens/${qrDevice}`;
    if (!phone) {
      throw new ApiError(404, 'not_registered',
        'هذا الهاتف غير مرتبط ببطاقة. سجّل أولاً أو اطلب رابط الاسترجاع.',
        { branch: (await db.get(qrPath))?.data.branch_id ?? null });
    }
    const eventId = randomToken(10);

    const result = await db.transaction(async (tx) => {
      const at = now();
      const [qr, settingsDoc] = await tx.getAll(qrPath, 'loyalty_settings/main');
      const slot = ['current', 'previous'].find((s) => qr?.data[s]?.hash === tokenHash);
      if (!slot) throw expired;
      const entry = qr.data[slot];
      if (entry.used_by) {
        // إعادة إرسال من نفس الهاتف بعد انقطاع الشبكة: نعيد النتيجة نفسها دون احتساب جديد
        if (entry.used_by === phone) return { ...entry.result, repeated: true };
        throw new ApiError(410, 'qr_used', 'تم استخدام هذا الباركود. امسح الباركود الجديد.');
      }
      if (after(entry.expires_at, QR_GRACE_SECONDS) <= at) throw expired;
      // النجمة لبطاقة الفرع الذي عرض الباركود فقط
      const branch = qr.data.branch_id;
      const path = cardPath(phone, branch);
      const [doc] = await tx.getAll(path);
      if (!doc) {
        throw new ApiError(404, 'no_branch_card', `ليست لديك بطاقة في ${BRANCH_INFO[branch].name} بعد.`, { branch });
      }
      const customer = doc.data;
      const decision = decideScan(customer, at, mergeSettings(settingsDoc?.data).cooldown_minutes);
      if (decision.type === 'cooldown') {
        const minutes = Math.ceil(decision.remainingMs / 60_000);
        throw new ApiError(429, 'cooldown', `يمكنك المسح مرة أخرى بعد ${minutes} دقيقة.`, {
          remaining_seconds: Math.ceil(decision.remainingMs / 1000),
        });
      }

      const { type, update } = decision;
      const outcome = { type, branch, stars: update.stars_count, has_free_wash: update.has_free_wash };
      tx.update(path, { ...update, pass_sync_pending: true, wallet_check_at: at });
      tx.update(qrPath, { [slot]: { ...entry, used_by: phone, result: outcome } });
      tx.set(`${path}/history/${eventId}`, {
        type, stars: update.stars_count, branch_id: branch,
        staff_id: qr.data.staff_id, staff_name: qr.data.staff_name, created_at: at,
      });
      // ما يراه الكاشير على شاشته فوراً
      tx.set(`qr_results/${qrDevice}`, {
        event_id: eventId, type, stars: outcome.stars, has_free_wash: outcome.has_free_wash,
        branch_id: branch, name: customer.name, phone, created_at: at,
      });
      if (type === 'completed') {
        tx.set(`staff_notifications/${eventId}`, {
          title: '🎉 عميل مميز أكمل 5 نجوم!',
          body: `العميل [${customer.name} - ${phone}] يستحق غسلة مجانية في ${BRANCH_INFO[branch].name}.`,
          phone, branch_id: branch, read_by: [], push_pending: true, created_at: at,
        });
      }
      return outcome;
    });

    if (!result.repeated) {
      waitUntil(syncPass(cardPath(phone, result.branch), origin));
      if (result.type === 'completed') waitUntil(pushNotification(eventId));
    }
    return json(result);
  }

  /** يرسل الرصيد الحالي للبطاقة. يبقى معلّقاً للإعادة إذا فشل أو تغير الرصيد أثناء الإرسال. */
  async function syncPass(path, origin) {
    try {
      const doc = await db.get(path);
      if (!doc?.data.pass_sync_pending) return;
      if (!doc.data.pass_serial) {
        if (!(await ensurePass(path, origin)).pass_serial) return;
        return await syncPass(path, origin);
      }
      const { settings, wallet } = await walletContext();
      await wallet.update(doc.data.pass_serial, buildPass(doc.data, settings, origin));
      await db.updateIfUnchanged(path, { pass_sync_pending: false }, doc.updateTime);
    } catch (e) {
      console.error('pass sync failed', e.message);
    }
  }

  async function pushNotification(id) {
    try {
      const path = `staff_notifications/${id}`;
      const notice = await db.get(path);
      if (!notice?.data.push_pending) return;
      const devices = await db.query('staff_devices', [['has_push', 'EQUAL', true]], 20);
      const bearer = await auth.accessToken();
      const results = await Promise.all(devices.map(async (device) => {
        const res = await fetch(`https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`, {
          method: 'POST',
          headers: { authorization: `Bearer ${bearer}`, 'content-type': 'application/json' },
          body: JSON.stringify({
            message: {
              token: device.data.fcm_token,
              notification: { title: notice.data.title, body: notice.data.body },
              data: { type: 'free_wash', notification_id: id, phone: notice.data.phone },
              android: { priority: 'HIGH', notification: { channel_id: 'loyalty' } },
            },
          }),
        });
        if (res.status === 404) {
          await db.update(`staff_devices/${device.id}`, { has_push: false, fcm_token: null });
          return true;
        }
        return res.ok;
      }));
      // نعيد المحاولة فقط إذا لم يصل لأي جهاز، حتى لا يتكرر الإشعار
      if (!results.length || results.some(Boolean)) await db.update(path, { push_pending: false });
    } catch (e) {
      console.error('push failed', e.message);
    }
  }

  // ---------------------------------------------------------------- الموظفون

  const blockedPhone = () =>
    new ApiError(403, 'device_blocked', 'هذا الجهاز محظور من الإدارة.');

  const cleanText = (value, max) =>
    String(value ?? '').replace(/[\u0000-\u001f\u007f<>]/g, ' ').trim().slice(0, max);

  /** هوية الهاتف كما يرسلها التطبيق. نحفظ بصمة المعرّف لا المعرّف نفسه. */
  async function phoneFrom(body) {
    const { hardware_id: id } = body;
    if (typeof id !== 'string' || !/^[0-9a-f]{8,32}$/.test(id)) return null;
    return {
      id: await sha256(`phone:${id}`),
      model: cleanText(body.device_model, 60) || 'Android',
      os: cleanText(body.device_os, 30),
    };
  }

  /** آخر 5 هواتف حاولت الدخول برمز مسجل لهاتف آخر، الأحدث أولاً. */
  function addDenied(list, phone) {
    const others = (list ?? []).filter((d) => d.phone_id !== phone.id);
    const before = (list ?? []).find((d) => d.phone_id === phone.id);
    return [
      { phone_id: phone.id, model: phone.model, os: phone.os, count: (before?.count ?? 0) + 1, at: now() },
      ...others,
    ].slice(0, 5);
  }

  /** حذف مستند الجلسة ينهيها فوراً في الخادم وقواعد Firestore والتطبيق. */
  async function endSessions(field, value, exceptId) {
    const sessions = await db.query('staff_devices', [[field, 'EQUAL', value]], 200);
    const old = sessions.filter((d) => d.id !== exceptId);
    if (old.length) await db.commit(old.map((d) => ({ kind: 'delete', path: `staff_devices/${d.id}` })));
  }

  async function staffLogin({ body, ip }) {
    const pin = normalizeDigits(body.pin);
    const wrong = new ApiError(401, 'invalid_pin', 'رمز الدخول غير صحيح.');
    if (!/^\d{4}$/.test(pin)) throw wrong;

    // جهاز معروف: محاولات محدودة لكل جهاز. جهاز جديد: حد لكل شبكة، وحد يومي مشترك يمنع تخمين الرمز.
    let deviceId = isDeviceId(body.device_id) ? body.device_id : null;
    const sent = await phoneFrom(body);
    const known = deviceId && (await db.get(`staff_devices/${deviceId}`));
    const trusted = Boolean(
      known && isToken(body.device_secret) && known.data.secret_hash === (await sha256(body.device_secret)),
    );
    // النسخ القديمة لا ترسل معرّف الهاتف، فنعرفه من آخر دخول على الجهاز نفسه إن وُجد
    const phoneId = sent?.id ?? (trusted ? known.data.phone_id ?? null : null);
    if (!sent && env.REQUIRE_PHONE_ID === 'true') {
      throw new ApiError(426, 'update_app', 'هذه النسخة قديمة. ثبّت آخر نسخة من التطبيق.');
    }
    if (phoneId && (await db.get(`staff_phones/${phoneId}`))?.data.blocked) throw blockedPhone();
    let reset;
    let newSecret = null;
    if (trusted) {
      reset = await consumeAttempt(`pin:${deviceId}`, 10, 900);
    } else {
      const resetIp = await consumeAttempt(`new-device:${ip}`, 5, 900);
      await consumeAttempt('new-device:all', 20, 86_400);
      reset = () => Promise.all([resetIp(), refundAttempt('new-device:all')]);
      deviceId = randomToken(16);
      newSecret = randomToken();
    }

    // الرمز قد يكون محفوظاً كرقم إذا أُضيف المستخدم يدوياً من لوحة Firebase
    const matches = [
      ...(await db.query('users', [['pin', 'EQUAL', pin]], 10)),
      ...(String(Number(pin)) === pin ? await db.query('users', [['pin', 'EQUAL', Number(pin)]], 10) : []),
    ];
    if (!matches.length) throw wrong;
    const user = matches.find((u) => u.data.is_active !== false);
    if (!user) throw new ApiError(403, 'inactive', 'هذا الحساب موقوف. راجع الإدارة.');
    await reset();

    const role = user.data.role === 'admin' ? 'admin' : 'employee';
    const devicePath = `staff_devices/${deviceId}`;
    const secretHash = newSecret && (await sha256(newSecret));
    const verdict = await db.transaction(async (tx) => {
      const [owner, phone] = await tx.getAll(`device_owners/${user.id}`, `staff_phones/${phoneId ?? 'none'}`);
      if (phone?.data.blocked) return 'blocked';
      if (role === 'employee') {
        if (owner && owner.data.phone_id !== phoneId) {
          if (sent) tx.update(`device_owners/${user.id}`, { denied: addDenied(owner.data.denied, sent) });
          return 'taken';
        }
        if (!owner && sent) {
          if (body.register_device !== true) return 'confirm';
          tx.set(`device_owners/${user.id}`, {
            phone_id: phoneId, user_name: user.data.name ?? '', registered_at: now(), denied: [],
          });
        }
      }
      if (sent) {
        tx.set(`staff_phones/${phoneId}`, {
          model: sent.model, os: sent.os, blocked: false, created_at: phone?.data.created_at ?? now(),
          last_login_at: now(), last_user_id: user.id, last_user_name: user.data.name ?? '', last_role: role,
        });
      }
      const session = { user_id: user.id, role, phone_id: phoneId, last_login_at: now() };
      if (newSecret) {
        tx.set(devicePath, { ...session, secret_hash: secretHash, fcm_token: null, has_push: false, created_at: now() });
      } else {
        tx.update(devicePath, session);
      }
      return 'ok';
    });
    if (verdict === 'blocked') throw blockedPhone();
    if (verdict === 'taken') {
      throw new ApiError(403, 'device_taken', 'يوجد جهاز آخر مسجل بهذا الرمز. راجع الإدارة.');
    }
    if (verdict === 'confirm') {
      throw new ApiError(409, 'register_device', 'سجّل هذا الجهاز لإكمال الدخول.', {
        user_name: user.data.name ?? '', user_name_en: user.data.name_en ?? '',
      });
    }
    // العامل له هاتف واحد: تُغلق أي جلسة سابقة له من نسخة قديمة أو تثبيت سابق
    if (role === 'employee' && sent) await endSessions('user_id', user.id, deviceId);

    const token = await auth.customToken(`staff_${user.id}`, { role, device_id: deviceId });
    return json({
      token, user_id: user.id, role, device_id: deviceId, ...(newSecret && { device_secret: newSecret }),
    });
  }

  /** يتحقق من الجلسة ومن أن الحساب والجهاز ما زالا فعالين. */
  async function requireStaff(request, { admin = false } = {}) {
    const bearer = (request.headers.get('authorization') ?? '').match(/^Bearer (.+)$/)?.[1];
    if (!bearer) throw new ApiError(401, 'unauthorized', 'سجّل الدخول أولاً.');
    const claims = await auth.verifyIdToken(bearer);
    const denied = new ApiError(401, 'unauthorized', 'انتهت الجلسة. سجّل الدخول مرة أخرى.');
    if (!claims.role) throw denied;
    const userId = claims.sub.replace(/^staff_/, '');
    if (userId === claims.sub || !isDeviceId(claims.device_id)) throw denied;
    const [user, device] = await db.getAll([`users/${userId}`, `staff_devices/${claims.device_id}`]);
    if (!user || user.data.is_active === false || !device || device.data.user_id !== userId) throw denied;
    const role = user.data.role === 'admin' ? 'admin' : 'employee';
    if (role !== claims.role) throw denied;
    if (admin && role !== 'admin') throw new ApiError(403, 'admin_only', 'هذه العملية للأدمن فقط.');
    return {
      id: userId, name: user.data.name ?? '', role, deviceId: claims.device_id, phoneId: device.data.phone_id ?? null,
    };
  }

  async function createQr({ request, body, origin }) {
    const staff = await requireStaff(request);
    if (!BRANCHES.includes(body.branch_id)) {
      throw new ApiError(400, 'bad_branch', 'حدد فرع الجهاز من الإعدادات.');
    }
    const token = randomToken();
    const hash = await sha256(token);
    const path = `dynamic_qr_tokens/${staff.deviceId}`;
    await db.transaction(async (tx) => {
      const [doc] = await tx.getAll(path);
      tx.set(path, {
        // نحتفظ بالرمز السابق لأجل مهلة الشبكة فقط
        previous: doc?.data.current ?? null,
        current: { hash, expires_at: after(now(), QR_SECONDS), used_by: null, result: null },
        staff_id: staff.id, staff_name: staff.name, branch_id: body.branch_id,
      });
    });
    return json({ url: `${origin}/s#${staff.deviceId}.${token}`, seconds: QR_SECONDS, device_id: staff.deviceId });
  }

  async function savePushToken({ request, body }) {
    const staff = await requireStaff(request);
    const token = body.fcm_token ? String(body.fcm_token).slice(0, 4096) : null;
    await db.update(`staff_devices/${staff.deviceId}`, { fcm_token: token, has_push: Boolean(token) });
    return json({ ok: true });
  }

  async function recoveryLink({ request, body, origin }) {
    await requireStaff(request, { admin: true });
    const phone = String(body.phone ?? '');
    if (!/^\d{10,15}$/.test(phone) || !(await loadCards(phone)).length) {
      throw new ApiError(404, 'not_registered', 'لا توجد بطاقة لهذا الرقم.');
    }
    const token = randomToken();
    await db.set(`recovery_links/${await sha256(token)}`, { phone, expires_at: after(now(), 86_400) });
    return json({ url: `${origin}/r#${token}` });
  }

  /** حذف نهائي لبطاقة فرع واحد. ترتيب الخطوات يجعل إعادة المحاولة آمنة إذا انقطعت. */
  async function deleteCard({ request, body }) {
    await requireStaff(request, { admin: true });
    const { phone, branch } = body;
    const missing = new ApiError(404, 'not_registered', 'هذه البطاقة غير موجودة أو حُذفت من قبل.');
    if (!/^\d{10,15}$/.test(phone) || !BRANCHES.includes(branch)) throw missing;
    const path = cardPath(phone, branch);
    const card = (await db.get(path))?.data;
    if (!card) throw missing;
    if (card.pass_serial) {
      const { wallet } = await walletContext();
      try {
        await wallet.revoke(card.pass_serial);
      } catch (e) {
        console.error('pass revoke failed', e.message);
        throw new ApiError(502, 'wallet_unavailable', 'تعذر إلغاء البطاقة من المحفظة الآن، ولم يُحذف شيء. حاول مرة أخرى.');
      }
    }
    for (let ids; (ids = await db.listIds(`${path}/history`)).length;) {
      await db.commit(ids.map((id) => ({ kind: 'delete', path: `${path}/history/${id}` })));
    }
    await db.transaction(async (tx) => {
      const docs = (await tx.getAll(...cardPaths(phone))).filter(Boolean);
      const last = docs.every((d) => d.data.branch_id === branch);
      // آخر بطاقة للعميل: نفك ارتباط هاتفه ليتمكن من التسجيل من جديد
      if (last && card.device_hash) tx.delete(`vip_devices/${card.device_hash}`);
      tx.delete(path);
    });
    return json({ ok: true });
  }

  // ---------------------------------------------------------------- إدارة الأجهزة

  async function devicesView(staff) {
    const [phones, owners] = await Promise.all([
      db.query('staff_phones', [['created_at', 'GREATER_THAN', new Date(0)]], 300),
      db.query('device_owners', [['registered_at', 'GREATER_THAN', new Date(0)]], 300),
    ]);
    const blocked = new Set(phones.filter((p) => p.data.blocked).map((p) => p.id));
    return json({
      phones: phones.map(({ id, data }) => ({
        id, model: data.model, os: data.os, blocked: data.blocked, current: id === staff.phoneId,
        last_login_at: data.last_login_at, last_user_name: data.last_user_name, last_role: data.last_role,
        owners: owners.filter((o) => o.data.phone_id === id).map((o) => ({
          user_id: o.id, user_name: o.data.user_name, registered_at: o.data.registered_at,
        })),
      })),
      denied: owners.flatMap((o) => (o.data.denied ?? []).map((d) => ({
        ...d, user_id: o.id, user_name: o.data.user_name, blocked: blocked.has(d.phone_id),
      }))),
    });
  }

  async function listDevices({ request }) {
    return devicesView(await requireStaff(request, { admin: true }));
  }

  /** إزالة تسجيل هاتف العامل: يخرج منه، ويُسجَّل أول هاتف يدخل برمزه بعدها. */
  async function releaseDevice({ request, body }) {
    const staff = await requireStaff(request, { admin: true });
    if (!/^[\w-]{1,128}$/.test(body.user_id)) throw new ApiError(400, 'bad_device', 'الجهاز غير موجود.');
    await db.commit([{ kind: 'delete', path: `device_owners/${body.user_id}` }]);
    await endSessions('user_id', body.user_id, staff.deviceId);
    return devicesView(staff);
  }

  async function blockDevice({ request, body }) {
    const staff = await requireStaff(request, { admin: true });
    const { phone_id: id, blocked } = body;
    const missing = new ApiError(404, 'bad_device', 'الجهاز غير موجود.');
    if (typeof id !== 'string' || !/^[0-9a-f]{64}$/.test(id) || typeof blocked !== 'boolean') throw missing;
    if (blocked && id === staff.phoneId) {
      throw new ApiError(400, 'own_device', 'لا يمكنك حظر الجهاز الذي تستخدمه الآن.');
    }
    // هاتف حاول ولم يدخل: بياناته في المحاولات المرفوضة فقط
    const owners = await db.query('device_owners', [['registered_at', 'GREATER_THAN', new Date(0)]], 300);
    const attempt = owners.flatMap((o) => o.data.denied ?? []).find((d) => d.phone_id === id);
    const found = await db.transaction(async (tx) => {
      const path = `staff_phones/${id}`;
      const [phone] = await tx.getAll(path);
      if (phone) tx.update(path, { blocked });
      else if (attempt) {
        tx.set(path, {
          model: attempt.model, os: attempt.os, blocked, created_at: now(),
          last_login_at: null, last_user_id: null, last_user_name: null, last_role: null,
        });
      } else return false;
      return true;
    });
    if (!found) throw missing;
    if (blocked) await endSessions('phone_id', id);
    return devicesView(staff);
  }

  async function settingsView() {
    const [settings, secret] = await db.getAll(['loyalty_settings/main', 'loyalty_private/main']);
    const key = secret?.data.wallet_api_key || env.WALLETWALLET_API_KEY || '';
    return json({ ...mergeSettings(settings?.data), api_key_last4: key.slice(-4) });
  }

  async function getSettings({ request }) {
    await requireStaff(request, { admin: true });
    return settingsView();
  }

  async function saveSettings({ request, body }) {
    await requireStaff(request, { admin: true });
    const settings = validateSettings(body);
    const apiKey = String(body.api_key ?? '').trim();
    if (apiKey && !/^ww_live_[0-9a-f]{32}$/.test(apiKey)) {
      throw new ApiError(400, 'bad_api_key', 'صيغة مفتاح WalletWallet غير صحيحة.');
    }
    const writes = [{ kind: 'set', path: 'loyalty_settings/main', data: settings }];
    if (apiKey) writes.push({ kind: 'set', path: 'loyalty_private/main', data: { wallet_api_key: apiKey } });
    await db.commit(writes);
    return settingsView();
  }

  // ---------------------------------------------------------------- التوجيه

  const config = async () => json({
    turnstile_site_key: env.TURNSTILE_SITE_KEY,
    countries: COUNTRIES.map(({ code, name }) => ({ code, name })),
  });

  const routes = {
    'GET /api/config': config,
    'POST /api/register': register,
    'POST /api/me': me,
    'POST /api/wallet-status': walletStatus,
    'POST /api/wallet-watch': walletWatch,
    'POST /api/recover': recover,
    'POST /api/scan': scan,
    'POST /api/staff/login': staffLogin,
    'POST /api/staff/qr': createQr,
    'POST /api/staff/push-token': savePushToken,
    'POST /api/staff/recovery-link': recoveryLink,
    'POST /api/staff/delete-card': deleteCard,
    'GET /api/staff/devices': listDevices,
    'POST /api/staff/device-release': releaseDevice,
    'POST /api/staff/device-block': blockDevice,
    'GET /api/staff/settings': getSettings,
    'POST /api/staff/settings': saveSettings,
  };

  return {
    async fetch(request, ctx) {
      const url = new URL(request.url);
      try {
        const handler = routes[`${request.method} ${url.pathname}`];
        if (!handler) throw new ApiError(404, 'not_found', 'الصفحة غير موجودة.');
        const from = request.headers.get('origin');
        if (from && from !== url.origin) throw new ApiError(403, 'bad_origin', 'طلب غير مسموح.');
        let body = {};
        if (request.method === 'POST') {
          const text = await request.text();
          if (text.length > 10_000) throw new ApiError(413, 'too_large', 'الطلب كبير جداً.');
          try {
            body = JSON.parse(text || '{}');
          } catch {
            body = null;
          }
          if (!body || typeof body !== 'object') throw new ApiError(400, 'bad_json', 'طلب غير صالح.');
        }
        return await handler({
          request, body, origin: url.origin,
          ip: request.headers.get('cf-connecting-ip') ?? 'unknown',
          waitUntil: (p) => ctx.waitUntil(p),
        });
      } catch (e) {
        if (e instanceof ApiError) {
          return json({ error: e.code, message: e.message, ...e.extra }, e.status);
        }
        console.error('unhandled', e.message);
        return json({ error: 'server', message: 'تعذر إتمام العملية. حاول مرة أخرى.' }, 500);
      }
    },

    /** كل دقيقة: فحص المحافظ. وكل 10 دقائق: إعادة المتعثر وحذف المنتهي.
     *  الأعداد ضمن حد 50 طلباً للباقة المجانية. */
    async scheduled() {
      const origin = env.PUBLIC_ORIGIN;
      const full = now().getUTCMinutes() % 10 === 0;
      const checks = await db.query('vip_customers', [['wallet_check_at', 'LESS_THAN_OR_EQUAL', now()]], full ? 1 : 3);
      for (const c of checks) {
        const path = `vip_customers/${c.id}`;
        if (!c.data.pass_serial) await db.update(path, { wallet_check_at: after(now(), 1800) });
        else await checkWallet(path, c.data, origin).catch((e) => console.error('wallet check failed', e.message));
      }
      if (!full) return;
      const notices = await db.query('staff_notifications', [['push_pending', 'EQUAL', true]], 1);
      const customers = await db.query('vip_customers', [['pass_sync_pending', 'EQUAL', true]], notices.length ? 1 : 4);
      for (const c of customers) await syncPass(`vip_customers/${c.id}`, origin);
      for (const n of notices) await pushNotification(n.id);
      for (const name of ['rate_limits', 'recovery_links']) {
        const old = await db.query(name, [['expires_at', 'LESS_THAN', now()]], 200);
        if (old.length) await db.commit(old.map((d) => ({ kind: 'delete', path: `${name}/${d.id}` })));
      }
    },
  };
}
