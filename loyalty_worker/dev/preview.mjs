// معاينة محلية كاملة: الصفحات + المنطق الحقيقي على محاكي Firestore، مع محاكاة الخدمات الخارجية.
// التشغيل: firebase emulators:exec --only firestore --project demo-carwash --config firebase.test.json "node dev/preview.mjs"
import { generateKeyPairSync } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { extname } from 'node:path';
import { createApp } from '../src/app.js';
import { Firestore } from '../src/firestore.js';
import { sha256, randomToken } from '../src/util.js';

const HOST = `http://${process.env.FIRESTORE_EMULATOR_HOST}`;
const PORT = Number(process.env.PORT ?? 8790);
const pem = generateKeyPairSync('rsa', { modulusLength: 2048 }).privateKey.export({ type: 'pkcs8', format: 'pem' });
const stub = async (url, init) => {
  if (String(url).startsWith(HOST)) return fetch(url, init);
  if (String(url).includes('oauth2')) return Response.json({ access_token: 'owner', expires_in: 3600 });
  if (String(url).includes('turnstile')) return Response.json({ success: true });
  if (!init?.method) return Response.json({ devices: added ? [{ registeredAt: '2026-12-15T00:00:00Z' }] : [], googleSaves: 0 });
  return Response.json({ serialNumber: 'demo', shareUrl: 'https://pass.walletwallet.dev/p/demo' });
};
let skew = 0, added = false;
const now = () => new Date(Date.now() + skew);
const env = {
  FIREBASE_PROJECT_ID: 'demo-carwash', FIRESTORE_HOST: HOST,
  FIREBASE_SERVICE_ACCOUNT: JSON.stringify({ client_email: 'sa@test', private_key: pem }),
  TURNSTILE_SITE_KEY: '1x00000000000000000000AA', // مفتاح تجريبي رسمي ينجح دائماً
};
const app = createApp(env, { fetch: stub, now });
const db = new Firestore({ auth: { accessToken: async () => 'owner' }, projectId: 'demo-carwash', fetch, host: HOST });
const TYPES = { '.css': 'text/css', '.js': 'text/javascript', '.png': 'image/png' };

createServer(async (req, res) => {
  const url = new URL(req.url, `http://localhost:${PORT}`);
  if (url.pathname.startsWith('/api/')) {
    const chunks = [];
    for await (const c of req) chunks.push(c);
    const out = await app.fetch(new Request(url, {
      method: req.method, headers: req.headers, ...(req.method === 'POST' && { body: Buffer.concat(chunks) }),
    }), { waitUntil() {} });
    res.writeHead(out.status, Object.fromEntries(out.headers));
    return res.end(await out.text());
  }
  if (url.pathname === '/demo/qr') { // باركود كاشير جديد، مع تقديم الساعة اختيارياً
    skew += Number(url.searchParams.get('skip') ?? 0) * 60_000;
    const device = randomToken(16), token = randomToken();
    await db.set(`dynamic_qr_tokens/${device}`, {
      previous: null, branch_id: url.searchParams.get('branch') ?? 'north', staff_id: 'u1', staff_name: 'موظف',
      current: { hash: await sha256(token), expires_at: new Date(now().getTime() + 30_000), used_by: null, result: null },
    });
    return res.end(`${device}.${token}`);
  }
  if (url.pathname === '/demo/wallet') { added = url.searchParams.get('added') === '1'; return res.end(String(added)); }
  const file = extname(url.pathname) ? url.pathname : '/index.html';
  try {
    const data = await readFile(new URL(`../public${file}`, import.meta.url));
    res.writeHead(200, { 'content-type': TYPES[extname(file)] ?? 'text/html; charset=utf-8' });
    res.end(data);
  } catch { res.writeHead(404).end(); }
}).listen(PORT, () => console.log(`http://localhost:${PORT}`));
