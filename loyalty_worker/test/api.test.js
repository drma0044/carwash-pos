import assert from 'node:assert/strict';
import { generateKeyPairSync, createSign } from 'node:crypto';
import { beforeEach, test } from 'node:test';
import { BUSINESS } from '../src/business.js';
import { createApp } from '../src/app.js';
import { DEFAULT_SETTINGS } from '../src/loyalty.js';

const HOST = `http://${process.env.FIRESTORE_EMULATOR_HOST}`;
const PROJECT = 'demo-carwash';
const ORIGIN = 'https://loyalty.test';
const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const pem = privateKey.export({ type: 'pkcs8', format: 'pem' });
const jwk = { ...publicKey.export({ format: 'jwk' }), kid: 'k1', alg: 'RS256' };

let inWallet, clock, calls, walletFails, freePlan, pending, app;

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
function signJwt(claims) {
  const body = `${b64({ alg: 'RS256', kid: 'k1' })}.${b64(claims)}`;
  return `${body}.${createSign('RSA-SHA256').update(body).sign(privateKey, 'base64url')}`;
}
/** ما يعيده Firebase بعد استبدال رمز الدخول بجلسة. */
function sessionFrom(customToken) {
  const { uid, claims } = JSON.parse(Buffer.from(customToken.split('.')[1], 'base64url'));
  const now = Math.floor(Date.now() / 1000);
  return signJwt({
    ...claims, sub: uid, user_id: uid, aud: PROJECT, iss: `https://securetoken.google.com/${PROJECT}`,
    iat: now, exp: now + 3600,
  });
}

async function stubFetch(url, init) {
  url = String(url);
  if (url.startsWith(HOST)) return fetch(url, init);
  const body = init?.body;
  if (url.includes('oauth2.googleapis.com')) return Response.json({ access_token: 'owner', expires_in: 3600 });
  if (url.includes('/jwk/securetoken')) return Response.json({ keys: [jwk] });
  if (url.includes('turnstile')) return Response.json({ success: JSON.parse(body).response === 'human' });
  if (url.includes('walletwallet') && !init.method) return Response.json({ devices: inWallet ? [{ registeredAt: new Date(inWallet).toISOString() }] : [], googleSaves: 0 });
  calls.push({ url, method: init.method, body: body ? JSON.parse(body) : null });
  if (url.includes('walletwallet')) {
    if (walletFails) return new Response('{}', { status: 429 });
    if (freePlan && 'color' in JSON.parse(body)) return new Response('{}', { status: 403 });
    const n = calls.filter((c) => c.method === 'POST' && c.url.includes('walletwallet')).length;
    return Response.json({ serialNumber: `serial-${n}`, shareUrl: `https://pass.test/serial-${n}` });
  }
  if (url.includes('fcm.googleapis.com')) return Response.json({});
  throw new Error(`unexpected ${url}`);
}

async function call(path, { body = {}, cookie, bearer, method = 'POST', ip = '1.1.1.1', origin } = {}) {
  const res = await app.fetch(new Request(ORIGIN + path, {
    method,
    headers: {
      'cf-connecting-ip': ip,
      ...(cookie && { cookie }), ...(origin && { origin }),
      ...(bearer && { authorization: `Bearer ${bearer}` }),
    },
    ...(method === 'POST' && { body: JSON.stringify(body) }),
  }), { waitUntil: (p) => pending.push(p) });
  const data = await res.json();
  return { status: res.status, data, cookie: res.headers.get('set-cookie')?.split(';')[0] };
}
const settle = async () => { while (pending.length) await pending.shift(); };
const minutes = (n) => { clock = new Date(clock.getTime() + n * 60_000); };
const walletCalls = (method) => calls.filter((c) => c.url.includes('walletwallet') && c.method === method);

async function seed(path, fields) {
  const { encode } = await import('../src/firestore.js');
  const res = await fetch(`${HOST}/v1/projects/${PROJECT}/databases/(default)/documents/${path}`, {
    method: 'PATCH', headers: { authorization: 'Bearer owner' },
    body: JSON.stringify({ fields: encode(fields).mapValue.fields }),
  });
  assert.equal(res.status, 200);
}
async function read(path) {
  const { decode } = await import('../src/firestore.js');
  const res = await fetch(`${HOST}/v1/projects/${PROJECT}/databases/(default)/documents/${path}`, {
    headers: { authorization: 'Bearer owner' },
  });
  return res.status === 404 ? null : decode({ mapValue: { fields: (await res.json()).fields ?? {} } });
}

async function history(path) {
  const res = await fetch(`${HOST}/v1/projects/${PROJECT}/databases/(default)/documents/${path}/history`, {
    headers: { authorization: 'Bearer owner' },
  });
  return ((await res.json()).documents ?? []).map((d) => d.name.split('/').pop());
}

const join = (phone, { body, ...opts } = {}) => call('/api/register', {
  body: { name: 'سعيد', country: '968', phone, branch: 'north', turnstile: 'human', ...body }, ...opts,
});
async function login(pin = '1111', extra = {}, ip = undefined) {
  const res = await call('/api/staff/login', { ip, body: { pin, ...extra } });
  return { ...res, bearer: res.data.token && sessionFrom(res.data.token) };
}
async function newQr(bearer, branch_id = 'north') {
  const { data } = await call('/api/staff/qr', { bearer, body: { branch_id } });
  return data.url.split('#')[1];
}
const scan = (cookie, token) => call('/api/scan', { cookie, body: { token } });

beforeEach(async () => {
  await fetch(`${HOST}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
  clock = new Date('2026-12-15T10:00:00Z');
  inWallet = 0; calls = []; pending = []; walletFails = false; freePlan = false;
  app = createApp({
    FIREBASE_PROJECT_ID: PROJECT, FIRESTORE_HOST: HOST, PUBLIC_ORIGIN: ORIGIN,
    FIREBASE_SERVICE_ACCOUNT: JSON.stringify({ client_email: 'sa@test', private_key: pem }),
    WALLETWALLET_API_KEY: 'ww_live_env', TURNSTILE_SECRET: 's',
  }, { fetch: stubFetch, now: () => clock, sleep: async () => {} });
  await seed('users/u1', { name: 'موظف', pin: '1111', role: 'employee', branch: 'north', is_active: true });
  await seed('users/a1', { name: 'المدير', pin: '2222', role: 'admin', branch: 'all', is_active: true });
  await seed('users/x1', { name: 'موقوف', pin: '3333', role: 'employee', is_active: false });
});

test('register issues one pass; same phone device cannot take a second card', async () => {
  const first = await join('90000001');
  assert.equal(first.status, 201);
  assert.equal(first.data.cards[0].share_url, 'https://pass.test/serial-1');
  const again = await join('99999999', { cookie: first.cookie });
  assert.equal(again.data.status, 'already_bound');
  assert.equal(again.data.cards[0].phone, '96890000001');
  const backup = await join('99999999', { body: { name: 'x1', device: first.data.device } });
  assert.equal(backup.data.status, 'already_bound');
  const stranger = await join('90000001');
  assert.equal(stranger.data.error, 'phone_taken');
  assert.equal(stranger.data.cards, undefined);
  assert.equal(walletCalls('POST').length, 1);
});

test('bots and foreign origins are rejected', async () => {
  assert.equal((await join('90000001', { body: { turnstile: 'no' } })).data.error, 'bot_check');
  assert.equal((await join('90000001', { origin: 'https://evil.test' })).data.error, 'bad_origin');
});

test('simultaneous registration of one number creates one customer and one pass', async () => {
  const all = await Promise.all([1, 2, 3].map(() => join('90000001')));
  assert.equal(all.filter((r) => r.status === 201).length, 1);
  assert.equal(walletCalls('POST').length, 1);
});

test('pass failure keeps the registration and is issued on the next visit', async () => {
  walletFails = true;
  const first = await join('90000001');
  assert.equal(first.status, 201);
  assert.equal(first.data.cards[0].share_url, null);
  walletFails = false;
  const visit = await call('/api/me', { cookie: first.cookie });
  assert.ok(visit.data.cards[0].share_url);
});

test('full cycle: 5 stars, notification, redeem, back to 0 on the same pass', async () => {
  const { cookie } = await join('90000001');
  const { bearer, data: dev } = await login();
  await call('/api/staff/push-token', { bearer, body: { fcm_token: 'fcm-1' } });
  const seen = [];
  for (let i = 0; i < 6; i++) {
    const res = await scan(cookie, await newQr(bearer));
    seen.push(`${res.data.type}:${res.data.stars}`);
    await settle();
    minutes(60);
  }
  assert.deepEqual(seen, ['star:1', 'star:2', 'star:3', 'star:4', 'completed:5', 'redeemed:0']);
  const puts = walletCalls('PUT');
  assert.equal(puts.length, 6);
  assert.ok(puts.every((p) => p.url.endsWith('/serial-1')));
  assert.equal(puts[4].body.secondaryFields[1].value, 'مبروك! لديك غسلة مجانية جاهزة');
  assert.equal(puts[5].body.headerFields[0].value, '0 / 5');
  const push = calls.filter((c) => c.url.includes('fcm'));
  assert.equal(push.length, 1);
  assert.match(push[0].body.message.notification.body, /سعيد - 96890000001/);
  const customer = await read('vip_customers/96890000001_north');
  assert.equal(customer.free_washes_used, 1);
  assert.equal(customer.pass_sync_pending, false);
  assert.equal((await read(`qr_results/${dev.device_id}`)).type, 'redeemed');
});

test('cooldown blocks a second scan and does not burn the QR', async () => {
  const a = await join('90000001');
  const b = await join('99999999');
  const { bearer } = await login();
  await scan(a.cookie, await newQr(bearer));
  minutes(59);
  const token = await newQr(bearer);
  const early = await scan(a.cookie, token);
  assert.equal(early.data.error, 'cooldown');
  assert.equal(early.data.remaining_seconds, 60);
  assert.equal((await scan(b.cookie, token)).data.type, 'star');
});

test('QR is single use, expires, and tolerates a slow network', async () => {
  const a = await join('90000001');
  const b = await join('99999999');
  const { bearer } = await login();
  const used = await newQr(bearer);
  assert.equal((await scan(a.cookie, used)).data.type, 'star');
  assert.equal((await scan(b.cookie, used)).data.error, 'qr_used');
  assert.equal((await scan(a.cookie, used)).data.repeated, true);
  assert.equal((await read('vip_customers/96890000001_north')).stars_count, 1);

  const late = await newQr(bearer);
  minutes(0.6); // 36 ثانية: ضمن المهلة حتى بعد ظهور رمز جديد
  await newQr(bearer);
  assert.equal((await scan(b.cookie, late)).data.type, 'star');
  const dead = await newQr(bearer);
  minutes(0.7);
  minutes(60);
  assert.equal((await scan(b.cookie, dead)).data.error, 'qr_expired');
});

test('simultaneous scans: one QR gives one star, one customer gets one star', async () => {
  const a = await join('90000001');
  const b = await join('99999999');
  const { bearer } = await login();
  const { bearer: bearer2 } = await login('2222');
  const token = await newQr(bearer);
  const race = await Promise.all([scan(a.cookie, token), scan(b.cookie, token)]);
  assert.equal(race.filter((r) => r.data.type === 'star').length, 1);
  minutes(61);
  const [t1, t2] = [await newQr(bearer), await newQr(bearer2)];
  const before = (await read('vip_customers/96890000001_north')).stars_count;
  const double = await Promise.all([scan(a.cookie, t1), scan(a.cookie, t2)]);
  assert.equal(double.filter((r) => r.data.type === 'star').length, 1);
  assert.equal((await read('vip_customers/96890000001_north')).stars_count, before + 1);
});

test('unregistered phone cannot scan', async () => {
  const { bearer } = await login();
  assert.equal((await scan(undefined, await newQr(bearer))).data.error, 'not_registered');
});

test('failed pass update keeps the star and the scheduled job retries it', async () => {
  const { cookie } = await join('90000001');
  const { bearer } = await login();
  walletFails = true;
  assert.equal((await scan(cookie, await newQr(bearer))).data.stars, 1);
  await settle();
  assert.equal((await read('vip_customers/96890000001_north')).pass_sync_pending, true);
  walletFails = false;
  await app.scheduled();
  assert.equal((await read('vip_customers/96890000001_north')).pass_sync_pending, false);
});

test('staff login: PIN only, inactive user, lockout', async () => {
  const ok = await login('2222');
  assert.equal(ok.data.role, 'admin');
  const device = { device_id: ok.data.device_id, device_secret: ok.data.device_secret };
  assert.equal((await login('1111', device)).data.role, 'employee');
  assert.equal((await login('3333', device)).data.error, 'inactive');
  let last;
  for (let i = 0; i < 12; i++) last = await login('9999', device);
  assert.equal(last.data.error, 'too_many');
  assert.equal((await login('1111', device)).data.error, 'too_many');
});

test('new devices: guessing is limited per network and per day, known devices keep working', async () => {
  const known = await login('1111', {}, '9.9.9.9');
  const device = { device_id: known.data.device_id, device_secret: known.data.device_secret };
  for (let i = 0; i < 5; i++) assert.equal((await login('9999', {}, '1.1.1.1')).data.error, 'invalid_pin');
  assert.equal((await login('1111', {}, '1.1.1.1')).data.error, 'too_many');
  // الدخول الصحيح من شبكة أخرى يعمل، ولا يصفّر المحاولات الخاطئة اليومية
  assert.equal((await login('1111', {}, '2.2.2.2')).status, 200);
  for (let i = 0; i < 15; i++) {
    assert.equal((await login('9999', {}, `3.3.3.${i}`)).data.error, 'invalid_pin');
  }
  assert.equal((await login('1111', {}, '4.4.4.4')).data.error, 'too_many');
  assert.equal((await login('1111', device, '1.1.1.1')).status, 200);
  clock = new Date(clock.getTime() + 86_401_000);
  assert.equal((await login('1111', {}, '4.4.4.4')).status, 200);
});

const phone = (n, extra = {}) => ({
  hardware_id: `abcdef012345678${n}`, device_model: `Samsung A${n}`, device_os: 'Android 14', ...extra,
});
const saved = (res) => ({ device_id: res.data.device_id, device_secret: res.data.device_secret });
const admin = async () => (await login('2222', phone(9))).bearer;
const devices = async (bearer) => (await call('/api/staff/devices', { method: 'GET', bearer })).data;
const makeQr = (bearer) => call('/api/staff/qr', { bearer, body: { branch_id: 'north' } });

test('devices: the first phone is registered after approval, any other is refused', async () => {
  const ask = await login('1111', phone(1));
  assert.deepEqual([ask.status, ask.data.error, ask.data.user_name], [409, 'register_device', 'موظف']);
  assert.equal(ask.data.token, undefined);
  assert.equal(await read('device_owners/u1'), null, 'الرفض أو الانتظار لا يسجل شيئاً');

  const first = await login('1111', phone(1, { register_device: true }));
  assert.equal(first.status, 200);
  assert.equal((await makeQr(first.bearer)).status, 200);
  // الهاتف نفسه: بالجلسة المحفوظة، أو بعد حذف التطبيق وتثبيته
  assert.equal((await login('1111', { ...phone(1), ...saved(first) })).status, 200);
  const reinstalled = await login('1111', phone(1));
  assert.equal(reinstalled.status, 200);
  assert.equal((await makeQr(first.bearer)).status, 401, 'جلسة واحدة للعامل');

  // هاتف آخر: لا يظهر له التسجيل، ولا ينفع طلبه مباشرة، ولا بنسخة قديمة بلا معرّف
  for (const body of [phone(2), phone(2, { register_device: true }), {}]) {
    const other = await login('1111', body);
    assert.deepEqual([other.status, other.data.error, other.data.token], [403, 'device_taken', undefined]);
  }
  assert.equal((await makeQr(reinstalled.bearer)).status, 200, 'المحاولة لا تؤثر على العامل');
  const view = await devices(await admin());
  assert.equal(view.denied.length, 1);
  assert.deepEqual([view.denied[0].model, view.denied[0].count, view.denied[0].user_name], ['Samsung A2', 2, 'موظف']);
  assert.equal(JSON.stringify(view).includes('abcdef0123'), false, 'المعرّف الأصلي لا يُحفظ');
});

test('devices: two phones registering together, only one wins', async () => {
  const all = await Promise.all([1, 2, 3].map((n) => login('1111', phone(n, { register_device: true }), `5.5.5.${n}`)));
  assert.deepEqual(all.map((r) => r.status).sort(), [200, 403, 403]);
});

test('devices: one shop phone can serve several workers, and admins use any phone', async () => {
  await seed('users/u2', { name: 'ثاني', pin: '4444', role: 'employee', branch: 'south', is_active: true });
  const first = await login('1111', phone(1, { register_device: true }));
  const second = await login('4444', { ...phone(1, { register_device: true }), ...saved(first) });
  assert.equal(second.status, 200);
  assert.equal((await login('2222', phone(1))).status, 200);
  assert.equal((await login('2222', phone(3))).status, 200);
  const { phones } = await devices(await admin());
  assert.deepEqual(phones.find((p) => p.model === 'Samsung A1').owners.map((o) => o.user_name).sort(), ['ثاني', 'موظف']);
});

test('devices: releasing ends the session and lets the next phone register', async () => {
  const old = await login('1111', phone(1, { register_device: true }));
  const bearer = await admin();
  assert.equal((await call('/api/staff/device-release', { bearer: old.bearer, body: { user_id: 'u1' } })).data.error, 'admin_only');
  const { data } = await call('/api/staff/device-release', { bearer, body: { user_id: 'u1' } });
  assert.deepEqual(data.phones.flatMap((p) => p.owners), []);
  assert.equal((await makeQr(old.bearer)).status, 401);
  assert.equal((await login('1111', phone(2))).data.error, 'register_device');
  assert.equal((await login('1111', phone(2, { register_device: true }))).status, 200);
  assert.equal((await login('1111', { ...phone(1), ...saved(old) })).data.error, 'device_taken');
});

test('devices: a blocked phone is out at once and refused with every PIN until unblocked', async () => {
  const worker = await login('1111', phone(1, { register_device: true }));
  await login('1111', phone(2)); // هاتف مشبوه حاول ولم يدخل
  const bearer = await admin();
  const block = (phone_id, blocked = true, b = bearer) => call('/api/staff/device-block', { bearer: b, body: { phone_id, blocked } });
  const view = await devices(bearer);
  const used = view.phones.find((p) => p.model === 'Samsung A1').id;
  const own = view.phones.find((p) => p.current).id;
  assert.equal((await block(used, true, worker.bearer)).data.error, 'admin_only');
  assert.equal((await block(own)).data.error, 'own_device');
  assert.equal((await block('f'.repeat(64))).status, 404);

  assert.equal((await block(used)).status, 200);
  assert.equal((await makeQr(worker.bearer)).status, 401);
  for (const pin of ['1111', '2222', '9999']) {
    assert.equal((await login(pin, { ...phone(1), ...saved(worker) })).data.error, 'device_blocked', pin);
  }
  const after = await block(view.denied[0].phone_id);
  assert.equal(after.data.denied[0].blocked, true);
  assert.equal((await login('2222', phone(2))).data.error, 'device_blocked');

  await block(used, false);
  assert.equal((await login('1111', phone(1))).status, 200);
});

test('devices: old versions work until the switch that requires the new app', async () => {
  assert.equal((await login('1111')).status, 200);
  app = createApp({
    FIREBASE_PROJECT_ID: PROJECT, FIRESTORE_HOST: HOST, REQUIRE_PHONE_ID: 'true',
    FIREBASE_SERVICE_ACCOUNT: JSON.stringify({ client_email: 'sa@test', private_key: pem }),
  }, { fetch: stubFetch, now: () => clock });
  assert.equal((await login('1111')).data.error, 'update_app');
  assert.equal((await login('1111', phone(1))).data.error, 'register_device');
});

test('staff session: forged, deactivated and non-admin are refused', async () => {
  const { bearer } = await login();
  const qr = (b) => call('/api/staff/qr', { bearer: b, body: { branch_id: 'north' } });
  assert.equal((await qr(undefined)).status, 401);
  assert.equal((await qr('a.b.c')).status, 401);
  const [h, , s] = bearer.split('.');
  assert.equal((await qr(`${h}.${b64({ sub: 'staff_a1', role: 'admin' })}.${s}`)).status, 401);
  assert.equal((await call('/api/staff/settings', { method: 'GET', bearer })).data.error, 'admin_only');
  await seed('users/u1', { name: 'موظف', pin: '1111', role: 'employee', is_active: false });
  assert.equal((await qr(bearer)).status, 401);
});

test('recovery link moves the same card to a new phone once', async () => {
  const old = await join('90000001');
  const { bearer } = await login('2222');
  const { data } = await call('/api/staff/recovery-link', { bearer, body: { phone: '96890000001' } });
  const token = data.url.split('#')[1];
  const fresh = await call('/api/recover', { body: { token } });
  assert.equal(fresh.data.cards[0].share_url, 'https://pass.test/serial-1');
  assert.equal((await call('/api/me', { cookie: fresh.cookie })).status, 200);
  assert.equal((await call('/api/me', { cookie: old.cookie })).status, 404);
  assert.equal((await call('/api/recover', { body: { token } })).data.error, 'link_expired');
});

test('settings: API key is write-only and cooldown takes effect', async () => {
  const { bearer } = await login('2222');
  const key = `ww_live_${'ab12'.repeat(8)}`;
  const saved = await call('/api/staff/settings', { bearer, body: { ...DEFAULT_SETTINGS, cooldown_minutes: 5, api_key: key } });
  assert.equal(saved.data.api_key_last4, 'ab12');
  assert.ok(!JSON.stringify(saved.data).includes(key));
  const { cookie } = await join('90000001');
  await scan(cookie, await newQr(bearer));
  minutes(5);
  assert.equal((await scan(cookie, await newQr(bearer))).data.stars, 2);
});

test('when the paid branding is refused, stars still reach the pass in the plain style', async () => {
  const { cookie } = await join('90000001');
  const { bearer } = await login();
  freePlan = true;
  await scan(cookie, await newQr(bearer));
  await settle();
  const last = walletCalls('PUT').at(-1).body;
  assert.equal(last.colorPreset, 'dark');
  assert.equal(last.logoURL, undefined);
  assert.equal((await read('vip_customers/96890000001_north')).pass_sync_pending, false);
});

test('each branch has its own card and stars on the same phone', async () => {
  const { cookie } = await join('90000001');
  const { bearer } = await login();
  assert.equal((await scan(cookie, await newQr(bearer))).data.stars, 1);
  const token = await newQr(bearer, 'south');
  const none = await scan(cookie, token);
  assert.deepEqual([none.data.error, none.data.branch], ['no_branch_card', 'south']);
  // البطاقة الثانية بضغطة واحدة دون اسم أو رقم، ثم تُحتسب المسحة نفسها
  const second = await call('/api/register', { cookie, body: { branch: 'south' } });
  assert.equal(second.status, 201);
  assert.deepEqual(second.data.cards.map((c) => [c.branch, c.stars, c.name]), [['north', 1, 'سعيد'], ['south', 0, 'سعيد']]);
  const star = await scan(cookie, token);
  assert.deepEqual([star.data.branch, star.data.stars], ['south', 1]);
  await settle();
  assert.equal(walletCalls('POST').length, 2);
  assert.equal(walletCalls('POST')[1].body.logoText, `${BUSINESS.name} - ${BUSINESS.branches.south.name}`);
  assert.ok(walletCalls('PUT').at(-1).url.endsWith('/serial-2'));
  assert.equal((await read('vip_customers/96890000001_north')).stars_count, 1);
  assert.equal((await call('/api/register', { cookie, body: { branch: 'south' } })).data.status, 'already_bound');
  assert.equal((await call('/api/register', { cookie, body: { branch: 'x' } })).data.error, 'bad_branch');
  // الرقم نفسه من هاتف آخر مرفوض حتى في فرع ليست له فيه بطاقة
  await join('99999999');
  assert.equal((await join('99999999', { body: { branch: 'south' } })).data.error, 'phone_taken');
  // رابط الاسترجاع ينقل البطاقتين معاً
  const admin = await login('2222');
  const link = await call('/api/staff/recovery-link', { bearer: admin.bearer, body: { phone: '96890000001' } });
  const moved = await call('/api/recover', { body: { token: link.data.url.split('#')[1] } });
  assert.equal(moved.data.cards.length, 2);
  assert.equal((await call('/api/me', { cookie })).status, 404);
  assert.equal((await call('/api/me', { cookie: moved.cookie })).data.cards.length, 2);
});

test('wallet status: confirmed on the page, and by the scheduled job for the admin', async () => {
  const { cookie } = await join('90000001');
  const path = 'vip_customers/96890000001_north';
  const status = () => call('/api/wallet-status', { cookie, body: { branch: 'north' } });
  assert.equal((await status()).data.wallet_added, false);
  inWallet = clock.getTime();
  assert.equal((await status()).data.wallet_added, true);
  assert.equal((await read(path)).wallet_check_at, null);
  assert.equal((await call('/api/wallet-status', { body: { branch: 'north' } })).status, 404);
  const other = await join('99999999');
  assert.equal(other.data.cards[0].wallet_added, false);
  minutes(11);
  await app.scheduled();
  assert.equal((await read('vip_customers/96899999999_north')).wallet_added, true);
  // أزال البطاقة: تظهر الحالة الصحيحة بعد مسحته التالية
  inWallet = 0;
  const { bearer } = await login();
  await scan(cookie, await newQr(bearer));
  await app.scheduled();
  assert.equal((await read(path)).wallet_added, false);
  // ويتوقف السؤال بعد يوم بلا نشاط
  minutes(1500);
  await app.scheduled();
  await app.scheduled();
  assert.equal((await read(path)).wallet_check_at, null);
});

test('admin deletes one branch card for good; the other stays, and the customer can start over', async () => {
  const { cookie } = await join('90000001');
  await call('/api/register', { cookie, body: { branch: 'south' } });
  const { bearer } = await login();
  const admin = (await login('2222')).bearer;
  await scan(cookie, await newQr(bearer, 'south'));
  await settle();
  const path = 'vip_customers/96890000001_south';
  const [entry] = await history(path);
  const remove = (branch, who = admin) => call('/api/staff/delete-card', { bearer: who, body: { phone: '96890000001', branch } });
  assert.equal((await remove('south', bearer)).data.error, 'admin_only');
  assert.equal((await remove('../x')).status, 404);
  walletFails = true;
  assert.equal((await remove('south')).status, 502);
  assert.equal((await read(path)).stars_count, 1);
  walletFails = false;
  assert.equal((await remove('south')).data.ok, true);
  assert.ok(walletCalls('DELETE').at(-1).url.endsWith('/serial-2'));
  assert.equal(await read(path), null);
  assert.equal(await read(`${path}/history/${entry}`), null);
  assert.equal((await remove('south')).status, 404);
  assert.deepEqual((await call('/api/me', { cookie })).data.cards.map((c) => c.branch), ['north']);
  assert.equal((await remove('north')).data.ok, true);
  assert.equal((await call('/api/me', { cookie })).status, 404);
  const fresh = await join('90000001', { cookie });
  assert.equal(fresh.status, 201);
  assert.equal(fresh.data.cards[0].stars, 0);
});

test('adding the card sends the customer exactly one confirmation, and again when re-added', async () => {
  const { cookie } = await join('90000001');
  const sent = () => walletCalls('PUT').map((c) => c.body.notification);
  const first = walletCalls('POST')[0].body.notification;
  assert.match(first, /جاهزة للإضافة/);
  const watch = () => call('/api/wallet-watch', { cookie, body: { branch: 'north' } });
  const status = () => call('/api/wallet-status', { cookie, body: { branch: 'north' } });
  await watch();
  await settle();
  await status();
  assert.equal(sent().length, 0); // لم يضفها: لا إشعار
  inWallet = clock.getTime();
  // الصفحة والمراقبة والمهمة المجدولة في اللحظة نفسها
  minutes(1);
  await Promise.all([status(), watch(), app.scheduled(), status()]);
  await settle();
  assert.equal(new Set(sent()).size, 1);
  assert.match(sent()[0], /^تمت إضافة بطاقتك بنجاح/);
  assert.equal((await read('vip_customers/96890000001_north')).wallet_notices, 1);
  // النجمة لا تكرر رسالة الإضافة
  const { bearer } = await login();
  await scan(cookie, await newQr(bearer));
  await settle();
  assert.equal(sent().at(-1), sent()[0]);
  // حذفها وأضافها من جديد قبل أن نلاحظ الحذف
  minutes(5);
  inWallet = clock.getTime();
  await watch();
  await settle();
  assert.equal((await read('vip_customers/96890000001_north')).wallet_notices, 2);
  assert.notEqual(sent().at(-1), sent()[0]);
  assert.equal(sent().at(-1).replace('\u200F', ''), sent()[0]);
});
