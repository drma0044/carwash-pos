import assert from 'node:assert/strict';
import { test } from 'node:test';
import { BUSINESS } from '../src/business.js';
import {
  DEFAULT_SETTINGS, decideScan, mergeSettings, normalizeName, normalizePhone, validateSettings,
} from '../src/loyalty.js';
import { buildPass } from '../src/wallet.js';

const NOW = new Date('2026-12-15T10:00:00Z');
const ago = (min) => new Date(NOW.getTime() - min * 60_000);

test('phone: country code chosen by the customer', () => {
  assert.equal(normalizePhone('968', '9000 0001'), '96890000001');
  assert.equal(normalizePhone('968', '٩٠٠٠٠٠٠١'), '96890000001');
  assert.equal(normalizePhone('968', '+968 90000001'), '96890000001');
  assert.equal(normalizePhone('971', '0501234567'), '971501234567');
  assert.equal(normalizePhone('971', '00971501234567'), '971501234567');
  for (const [c, p] of [['968', '1234'], ['968', '501234567'], ['971', '90000001'], ['1', '5551234567']]) {
    assert.throws(() => normalizePhone(c, p));
  }
});

test('name is cleaned and bounded', () => {
  assert.equal(normalizeName('  سعيد   أحمد '), 'سعيد أحمد');
  assert.equal(normalizeName('<b>Ali</b>'), 'b Ali /b');
  assert.throws(() => normalizeName('a'));
  assert.throws(() => normalizeName('x'.repeat(41)));
});

test('cooldown boundary', () => {
  const at = (min) => decideScan({ stars_count: 1, last_scan_at: ago(min) }, NOW, 60);
  assert.equal(at(59).type, 'cooldown');
  assert.equal(at(59).remainingMs, 60_000);
  assert.equal(at(60).type, 'star');
});

test('five stars, then redeem resets to zero', () => {
  let c = { stars_count: 0, has_free_wash: false, last_scan_at: null };
  const types = [];
  for (let i = 0; i < 7; i++) {
    const d = decideScan(c, new Date(NOW.getTime() + i * 3600_000), 60);
    types.push(d.type);
    c = { ...c, ...d.update };
  }
  assert.deepEqual(types, ['star', 'star', 'star', 'star', 'completed', 'redeemed', 'star']);
  assert.equal(c.stars_count, 1);
  assert.equal(c.total_stars, 6);
  assert.equal(c.free_washes_used, 1);
});

test('pass content follows the balance', () => {
  const pass = (c) => buildPass({ name: 'سعيد', branch_id: 'south', ...c }, DEFAULT_SETTINGS, 'https://x');
  assert.equal(pass({ stars_count: 2 }).headerFields[0].value, '2 / 5');
  assert.equal(pass({ stars_count: 2 }).primaryFields[0].value, '★★☆☆☆');
  assert.equal(pass({ stars_count: 5, has_free_wash: true }).secondaryFields[1].value, 'مبروك! لديك غسلة مجانية جاهزة');
  assert.deepEqual(pass({ stars_count: 0 }).locations.map((l) => l.relevantText), [DEFAULT_SETTINGS.locations.south.text]);
  assert.equal(pass({ stars_count: 0 }).primaryFields[0].label, BUSINESS.branches.south.activity);
  assert.equal(pass({ stars_count: 0 }).logoText, `${BUSINESS.name} - ${BUSINESS.branches.south.name}`);
});

test('settings validation', () => {
  assert.deepEqual(validateSettings(DEFAULT_SETTINGS), DEFAULT_SETTINGS);
  assert.throws(() => validateSettings({ ...DEFAULT_SETTINGS, cooldown_minutes: 0 }));
  assert.throws(() => validateSettings({ cooldown_minutes: 60, locations: {} }));
  assert.equal(mergeSettings(null).cooldown_minutes, 60);
});
