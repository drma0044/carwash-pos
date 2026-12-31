import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { before, beforeEach, describe, test } from 'node:test';
import { encode } from '../src/firestore.js';

const HOST = `http://${process.env.FIRESTORE_EMULATOR_HOST}`;
const PROJECT = 'demo-rules'; // مشروع منفصل لأن ملفات الاختبار تعمل بالتوازي
const DOCS = `${HOST}/v1/projects/${PROJECT}/databases/(default)/documents`;

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
const token = (sub, extra = {}) => `${b64({ alg: 'none' })}.${b64({
  sub, user_id: sub, aud: PROJECT, iss: `https://securetoken.google.com/${PROJECT}`,
  iat: 1, exp: 9999999999, firebase: { sign_in_provider: 'custom' }, ...extra,
})}.`;
const WHO = {
  stranger: null,
  anonymous: token('anon1'),
  employee: token('staff_u1', { role: 'employee', device_id: 'du' }),
  admin: token('staff_a1', { role: 'admin', device_id: 'da' }),
  revoked: token('staff_u1', { role: 'employee', device_id: 'gone' }),
  borrowed: token('staff_u1', { role: 'employee', device_id: 'da' }),
  server: 'owner',
};
async function can(who, method, path, data) {
  const res = await fetch(`${DOCS}/${path}`, {
    method, headers: WHO[who] ? { authorization: `Bearer ${WHO[who]}` } : {},
    ...(data && { body: JSON.stringify(encode(data).mapValue) }),
  });
  assert.ok([200, 403].includes(res.status), `${who} ${method} ${path}: ${res.status} ${await res.text()}`);
  return res.status === 200;
}
const allowed = async (method, path, data) => {
  const out = [];
  for (const who of ['stranger', 'anonymous', 'employee', 'admin']) {
    if (await can(who, method, path, data)) out.push(who);
    if (method === 'DELETE') await can('server', 'PATCH', path, SEED[path]);
  }
  return out.join(' ');
};
async function load(file) {
  const res = await fetch(`${HOST}/emulator/v1/projects/${PROJECT}:securityRules`, {
    method: 'PUT',
    body: JSON.stringify({ rules: { files: [{ name: file, content: await readFile(new URL(`../../${file}`, import.meta.url), 'utf8') }] } }),
  });
  assert.equal(res.status, 200, await res.text());
}
const user = { name: 'موظف', pin: '1111', role: 'employee', branch: 'north' };
const order = { branch_id: 'north', items: [1], status: 'pending' };
const SEED = {
  'users/u1': user,
  'users/a1': { ...user, name: 'المدير', pin: '2222', role: 'admin', branch: 'all' },
  'customers/96890000001': { phone: '96890000001', branch_id: 'north' },
  'services/s1': { name: 'غسيل', branch_id: 'north', price_saloon: 1 },
  'settings/app_config': { tax_rate: 0 },
  'branches/north': { invoice_counter: 1 },
  'branches/north/orders/o1': order,
  'branches/north/invoices/i1': { branch_id: 'north', total_amount: 1, services_list: [1], whatsapp_status: 'pending' },
  'trash/t1': { type: 'user', path: 'users/x', data: user },
  'ratings/r1': { stars: 5 },
  'vip_customers/96890000001': { name: 'سعيد', stars_count: 2 },
  'vip_customers/96890000001/history/h1': { type: 'star' },
  'qr_results/d1': { type: 'star' },
  'staff_notifications/n1': { title: 'x' },
  'dynamic_qr_tokens/d1': { x: 1 }, 'loyalty_private/main': { wallet_api_key: 'k' },
  'staff_devices/d1': { x: 1 }, 'staff_devices/du': { user_id: 'u1' }, 'staff_devices/da': { user_id: 'a1' },
  'staff_phones/p1': { x: 1 }, 'device_owners/u1': { x: 1 }, 'vip_devices/v1': { x: 1 }, 'recovery_links/l1': { x: 1 },
  'rate_limits/z': { x: 1 }, 'loyalty_settings/main': { cooldown_minutes: 60 },
};
const SECRET = ['dynamic_qr_tokens/d1', 'loyalty_private/main', 'staff_devices/d1', 'staff_phones/p1', 'device_owners/u1', 'vip_devices/v1', 'recovery_links/l1', 'rate_limits/z'];

beforeEach(async () => {
  for (const [path, data] of Object.entries(SEED)) assert.ok(await can('server', 'PATCH', path, data));
});

async function loyaltyChecks() {
  for (const path of SECRET) {
    assert.equal(await allowed('GET', path), '', path);
    assert.equal(await allowed('PATCH', path, { x: 2 }), '', path);
  }
  for (const path of ['vip_customers/96890000001', 'qr_results/d1', 'staff_notifications/n1']) {
    assert.equal(await allowed('GET', path), 'employee admin', path);
    assert.equal(await allowed('PATCH', path, { stars_count: 5 }), '', path);
  }
  assert.equal(await allowed('GET', 'vip_customers/96890000001/history/h1'), 'admin');
  // كل جهاز يقرأ جلسته فقط ولا يعدلها
  assert.equal(await allowed('GET', 'staff_devices/du'), 'employee');
  assert.equal(await allowed('PATCH', 'staff_devices/du', { user_id: 'u1' }), '');
}

describe('firestore rules', { concurrency: 1 }, () => {
  before(() => load('firestore.rules'));
  test('loyalty data is protected', loyaltyChecks);
  test('outsiders read nothing', async () => {
    for (const path of Object.keys(SEED)) {
      assert.equal(await can('stranger', 'GET', path), false, path);
      assert.equal(await can('anonymous', 'GET', path), false, path);
    }
    assert.equal(await allowed('GET', 'users'), 'admin');
  });
  test('an ended session, or one moved to another user, reads and writes nothing', async () => {
    for (const who of ['revoked', 'borrowed']) {
      for (const path of ['users/u1', 'services/s1', 'customers/96890000001', 'branches/north/orders/o1', 'vip_customers/96890000001']) {
        assert.equal(await can(who, 'GET', path), false, `${who} ${path}`);
      }
      assert.equal(await can(who, 'PATCH', 'branches/north/orders/o1', order), false);
    }
  });
  test('an employee sees only their own account', async () => {
    assert.equal(await can('employee', 'GET', 'users/u1'), true);
    assert.equal(await can('employee', 'GET', 'users/a1'), false);
    assert.equal(await can('employee', 'PATCH', 'users/u1', { ...user, role: 'admin' }), false);
  });
  test('the cashier can still do daily work', async () => {
    for (const path of ['services/s1', 'settings/app_config', 'branches/north/invoices/i1', 'customers/96890000001']) {
      assert.equal(await allowed('GET', path), 'employee admin', path);
    }
    assert.equal(await allowed('PATCH', 'branches/north/orders/o1', order), 'employee admin');
    assert.equal(await allowed('PATCH', 'branches/north', { invoice_counter: 2 }), 'employee admin');
    assert.equal(await allowed('PATCH', 'customers/96890000001', SEED['customers/96890000001']), 'employee admin');
    assert.equal(await can('employee', 'PATCH', 'branches/north/invoices/new1', SEED['branches/north/invoices/i1']), true);
    assert.equal(await can('employee', 'PATCH', 'trash/o9', { type: 'order', path: 'p', data: order }), true);
    assert.equal(await allowed('DELETE', 'branches/north/orders/o1'), 'employee admin');
  });
  test('management stays with the admin', async () => {
    assert.equal(await allowed('PATCH', 'services/s1', SEED['services/s1']), 'admin');
    assert.equal(await allowed('PATCH', 'settings/app_config', { tax_rate: 5 }), 'admin');
    assert.equal(await allowed('PATCH', 'users/u1', user), 'admin');
    assert.equal(await allowed('DELETE', 'branches/north/invoices/i1'), 'admin');
    assert.equal(await allowed('GET', 'trash/t1'), 'admin');
    assert.equal(await allowed('GET', 'ratings/r1'), 'admin');
    assert.equal(await can('employee', 'PATCH', 'trash/u9', { type: 'user', path: 'p', data: user }), false);
  });
});
