import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createAdmin, weakPin } from '../scripts/create-admin.mjs';

const fakeDb = (admins = []) => ({ writes: [], query: async () => admins, async set(path, data) { this.writes.push([path, data]); } });

test('weak PINs are rejected', () => {
  for (const pin of ['1234', '4321', '0000', '123', '12345', 'abcd', '']) assert.ok(weakPin(pin), pin);
  assert.equal(weakPin('4827'), null);
});

test('the first admin is created with full access', async () => {
  const db = fakeDb();
  await createAdmin(db, { name: 'Admin', pin: '4827' });
  const [path, data] = db.writes[0];
  assert.equal(path, 'users/first_admin');
  assert.equal(data.role, 'admin');
  assert.equal(data.branch, 'all');
  assert.equal(data.is_active, true);
});

test('nothing is written when an admin exists or the PIN is weak', async () => {
  const busy = fakeDb([{ id: 'x' }]);
  await assert.rejects(createAdmin(busy, { name: 'A', pin: '4827' }), /already exists/);
  const db = fakeDb();
  await assert.rejects(createAdmin(db, { name: 'A', pin: '1234' }));
  assert.equal(busy.writes.length + db.writes.length, 0);
});
