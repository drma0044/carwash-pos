// Copies business.json into the app, the loyalty server and the web pages.
// ينسخ بيانات business.json إلى التطبيق وخادم الولاء وصفحات الويب.
//
//   node tools/configure.mjs           write the files
//   node tools/configure.mjs --check   only report files that are out of date
import { readFile, writeFile } from 'node:fs/promises';
import { pathToFileURL } from 'node:url';

const ROOT = new URL('../', import.meta.url);
const BRANCHES = ['north', 'south'];
const NOTE = 'Generated from business.json by tools/configure.mjs. Do not edit.';

/** Returns a list of problems. An empty list means the settings are usable. */
export function problems(c) {
  const out = [];
  const text = (path, max = 60) => {
    const value = path.split('.').reduce((o, k) => o?.[k], c);
    if (typeof value !== 'string' || !value.trim() || value.length > max || /[\r\n]/.test(value)) {
      out.push(`${path}: enter one line of text, up to ${max} characters`);
    }
    return typeof value === 'string' ? value : '';
  };
  const match = (path, pattern, hint) => {
    const value = path.split('.').reduce((o, k) => o?.[k], c);
    if (typeof value !== 'string' || !pattern.test(value)) out.push(`${path}: ${hint}`);
  };
  for (const lang of ['ar', 'en']) {
    text(`name.${lang}`, 40);
    text(`activity.${lang}`);
  }
  match('countryCode', /^\d{1,4}$/, 'digits only, for example 968');
  match('phone', /^\d{5,14}$/, 'digits only, without the country code');
  text('registrationNumber', 30);
  if (Object.keys(c.branches ?? {}).sort().join() !== BRANCHES.join()) {
    out.push('branches: keep exactly the two IDs north and south, and change their names instead');
  }
  for (const id of BRANCHES) {
    const at = `branches.${id}`;
    for (const lang of ['ar', 'en']) {
      if (text(`${at}.name.${lang}`, 40).includes(' - ')) out.push(`${at}.name.${lang}: " - " is not allowed`);
      text(`${at}.shortName.${lang}`, 25);
      if (text(`${at}.activity.${lang}`).includes(' - ')) out.push(`${at}.activity.${lang}: " - " is not allowed`);
    }
    match(`${at}.invoicePrefix`, /^[A-Z]{2,5}$/, '2 to 5 capital English letters');
    const { latitude, longitude } = c.branches?.[id]?.location ?? {};
    if (!Number.isFinite(latitude) || Math.abs(latitude) > 90) out.push(`${at}.location.latitude: a number from -90 to 90`);
    if (!Number.isFinite(longitude) || Math.abs(longitude) > 180) out.push(`${at}.location.longitude: a number from -180 to 180`);
  }
  if (c.branches?.north?.invoicePrefix === c.branches?.south?.invoicePrefix) {
    out.push('branches: each branch needs a different invoicePrefix');
  }
  for (const key of ['loyaltyServer', 'ratingPage']) {
    match(`links.${key}`, /^https:\/\/[a-z0-9.-]+$/, 'an address such as https://example.com, with no slash at the end');
  }
  for (const key of ['apiKey', 'authDomain', 'projectId', 'storageBucket', 'messagingSenderId', 'appId']) {
    text(`firebaseWeb.${key}`, 200);
  }
  text('turnstileSiteKey', 100);
  return out;
}

const dart = (value) => `'${value.replace(/[\\'$]/g, '\\$&')}'`;

function dartFile(c) {
  const lines = [
    ['nameAr', c.name.ar], ['nameEn', c.name.en], ['activityAr', c.activity.ar], ['activityEn', c.activity.en],
    ['phone', c.phone], ['registrationNumber', c.registrationNumber],
    ...BRANCHES.flatMap((id) => {
      const b = c.branches[id];
      return [
        [`${id}NameAr`, b.name.ar], [`${id}NameEn`, b.name.en],
        [`${id}ShortAr`, b.shortName.ar], [`${id}ShortEn`, b.shortName.en],
        [`${id}ActivityAr`, b.activity.ar], [`${id}ActivityEn`, b.activity.en],
        [`${id}InvoicePrefix`, b.invoicePrefix],
      ];
    }),
    ['loyaltyServer', c.links.loyaltyServer], ['ratingPage', c.links.ratingPage],
  ];
  return `// ${NOTE}\n\nclass BusinessConfig {\n  BusinessConfig._();\n\n${
    lines.map(([k, v]) => `  static const String ${k} = ${dart(v)};`).join('\n')}\n}\n`;
}

const jsFile = (value) => `// ${NOTE}\nexport const BUSINESS = ${JSON.stringify(value, null, 2)};\n`;

/** Replaces one "KEY": "value" pair and keeps the comments around it. */
function setVar(source, key, value) {
  const pattern = new RegExp(`("${key}":\\s*)"[^"]*"`);
  if (!pattern.test(source)) throw new Error(`wrangler.jsonc: ${key} is missing`);
  return source.replace(pattern, (_, start) => start + JSON.stringify(value));
}

/** Returns { path: content } for every file that depends on business.json. */
export async function render(c, read = (path) => readFile(new URL(path, ROOT), 'utf8')) {
  const list = problems(c);
  if (list.length) throw new Error(`business.json needs changes:\n- ${list.join('\n- ')}`);

  const branches = Object.fromEntries(BRANCHES.map((id) => {
    const b = c.branches[id];
    return [id, { name: b.name.ar, activity: b.activity.ar }];
  }));
  const page = { name: c.name.ar, phone: c.phone, countryCode: c.countryCode, branches };

  const hosting = JSON.parse(await read('firebase.json'));
  const redirect = hosting.hosting.redirects.find((r) => r.source === '/vip');
  redirect.destination = `${c.links.loyaltyServer}/`;

  let worker = await read('loyalty_worker/wrangler.jsonc');
  worker = setVar(worker, 'FIREBASE_PROJECT_ID', c.firebaseWeb.projectId);
  worker = setVar(worker, 'PUBLIC_ORIGIN', c.links.loyaltyServer);
  worker = setVar(worker, 'TURNSTILE_SITE_KEY', c.turnstileSiteKey);

  return {
    'lib/core/business_config.dart': dartFile(c),
    'loyalty_worker/src/business.js': jsFile({
      name: c.name.ar,
      phone: c.phone,
      branches: Object.fromEntries(BRANCHES.map((id) => [id, { ...branches[id], ...c.branches[id].location }])),
    }),
    'loyalty_worker/public/business.js': jsFile(page),
    'rating_web/business.js': jsFile({ ...page, name: c.name.en, firebase: c.firebaseWeb }),
    'firebase.json': `${JSON.stringify(hosting, null, 2)}\n`,
    'loyalty_worker/wrangler.jsonc': worker,
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const files = await render(JSON.parse(await readFile(new URL('business.json', ROOT), 'utf8')));
    const stale = [];
    for (const [path, content] of Object.entries(files)) {
      const current = await readFile(new URL(path, ROOT), 'utf8').catch(() => null);
      if (current !== content) stale.push(path);
    }
    if (process.argv.includes('--check')) {
      if (stale.length) throw new Error(`Run "node tools/configure.mjs". Out of date:\n- ${stale.join('\n- ')}`);
      console.log('Everything matches business.json.');
    } else {
      for (const path of stale) await writeFile(new URL(path, ROOT), files[path]);
      console.log(stale.length ? `Updated:\n- ${stale.join('\n- ')}` : 'Nothing to update.');
    }
  } catch (e) {
    console.error(e.message);
    process.exitCode = 1;
  }
}
