import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { problems, render } from '../../tools/configure.mjs';

const root = new URL('../../', import.meta.url);
const load = async () => JSON.parse(await readFile(new URL('business.json', root), 'utf8'));

test('generated files match business.json', async () => {
  for (const [path, content] of Object.entries(await render(await load()))) {
    assert.equal(await readFile(new URL(path, root), 'utf8'), content, path);
  }
});

test('new details reach the app, the server and the pages', async () => {
  const c = await load();
  c.name = { ar: 'مغسلة جديدة', en: "Ali's $5 Wash" };
  c.phone = '91234567';
  c.links.loyaltyServer = 'https://loyalty.example.com';
  c.firebaseWeb.projectId = 'new-project';
  const out = await render(c);
  assert.ok(out['lib/core/business_config.dart'].includes("nameEn = 'Ali\\'s \\$5 Wash'"));
  for (const path of ['loyalty_worker/src/business.js', 'loyalty_worker/public/business.js']) {
    assert.ok(out[path].includes('مغسلة جديدة') && out[path].includes('91234567'), path);
  }
  assert.ok(out['firebase.json'].includes('"https://loyalty.example.com/"'));
  assert.ok(out['loyalty_worker/wrangler.jsonc'].includes('"FIREBASE_PROJECT_ID": "new-project"'));
});

test('mistakes are explained', async () => {
  const c = await load();
  c.phone = '9000 0001';
  c.branches.south.invoicePrefix = c.branches.north.invoicePrefix;
  c.links.ratingPage = 'https://example.com/';
  c.branches.north.location.latitude = 230;
  const list = problems(c).join('\n');
  for (const field of ['phone', 'invoicePrefix', 'links.ratingPage', 'latitude']) assert.ok(list.includes(field), field);
  await assert.rejects(render(c), /needs changes/);
  assert.ok(problems({}).length > 5);
});
