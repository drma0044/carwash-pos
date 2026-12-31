// ينشئ أول حساب أدمن. لا يوجد رمز افتراضي في المشروع.
// Creates the first admin account. The project ships without a default PIN.
//
//   node scripts/create-admin.mjs /path/to/service-account.json
import { readFile } from 'node:fs/promises';
import { createInterface } from 'node:readline/promises';
import { pathToFileURL } from 'node:url';
import { Firestore } from '../src/firestore.js';
import { GoogleAuth } from '../src/google.js';

/** يعيد سبب الرفض، أو null إذا كان الرمز مقبولاً. */
export function weakPin(pin) {
  if (!/^\d{4}$/.test(pin)) return 'The PIN must be exactly 4 digits.';
  if (/^(\d)\1{3}$/.test(pin)) return 'Do not repeat the same digit.';
  if ('0123456789'.includes(pin) || '9876543210'.includes(pin)) return 'Do not use a sequence such as 1234.';
  return null;
}

export async function createAdmin(db, { name, pin }) {
  const reason = weakPin(pin);
  if (reason) throw new Error(reason);
  if ((await db.query('users', [['role', 'EQUAL', 'admin']], 1)).length) {
    throw new Error('An admin account already exists. Manage users from the app.');
  }
  await db.set('users/first_admin', {
    id: 'first_admin', name, name_en: name, pin, role: 'admin', branch: 'all', is_active: true, created_at: new Date(),
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const file = process.argv[2];
  if (!file) {
    console.error('Usage: node scripts/create-admin.mjs /path/to/service-account.json');
    process.exit(1);
  }
  const serviceAccount = await readFile(file, 'utf8');
  const projectId = JSON.parse(serviceAccount).project_id;
  const auth = new GoogleAuth({ serviceAccount, projectId, fetch });
  const rl = createInterface({ input: process.stdin, output: process.stdout });
  try {
    console.log(`Firebase project: ${projectId}`);
    const name = (await rl.question('Admin name: ')).trim() || 'Admin';
    const pin = (await rl.question('4-digit PIN: ')).trim();
    await createAdmin(new Firestore({ auth, projectId, fetch }), { name, pin });
    console.log('Admin created. Sign in to the app with this PIN.');
  } catch (e) {
    console.error(e.message);
    process.exitCode = 1;
  } finally {
    rl.close();
  }
}
