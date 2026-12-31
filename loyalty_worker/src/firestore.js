/** عميل Firestore مصغر عبر REST مع معاملات حقيقية. */
export function encode(value) {
  if (value === null || value === undefined) return { nullValue: null };
  if (typeof value === 'boolean') return { booleanValue: value };
  if (typeof value === 'number') {
    return Number.isInteger(value) ? { integerValue: String(value) } : { doubleValue: value };
  }
  if (typeof value === 'string') return { stringValue: value };
  if (value instanceof Date) return { timestampValue: value.toISOString() };
  if (Array.isArray(value)) return { arrayValue: { values: value.map(encode) } };
  return { mapValue: { fields: encodeFields(value) } };
}
const encodeFields = (data) =>
  Object.fromEntries(Object.entries(data).map(([k, v]) => [k, encode(v)]));

export function decode(value) {
  if ('integerValue' in value) return Number(value.integerValue);
  if ('doubleValue' in value) return Number(value.doubleValue);
  if ('timestampValue' in value) return new Date(value.timestampValue);
  if ('arrayValue' in value) return (value.arrayValue.values ?? []).map(decode);
  if ('mapValue' in value) return decodeFields(value.mapValue.fields);
  if ('nullValue' in value) return null;
  return Object.values(value)[0];
}
const decodeFields = (fields = {}) =>
  Object.fromEntries(Object.entries(fields).map(([k, v]) => [k, decode(v)]));

const toDoc = (doc) => ({
  id: decodeURIComponent(doc.name.split('/').pop()),
  updateTime: doc.updateTime,
  data: decodeFields(doc.fields),
});

class ConflictError extends Error {}

export class Firestore {
  constructor({ auth, projectId, fetch, host = 'https://firestore.googleapis.com' }) {
    this.auth = auth;
    this.fetch = fetch;
    this.root = `projects/${projectId}/databases/(default)/documents`;
    this.base = `${host}/v1/${this.root}`;
  }

  #name = (path) => `${this.root}/${path}`;

  async #call(method, body) {
    const res = await this.fetch(`${this.base}:${method}`, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${await this.auth.accessToken()}`,
        'content-type': 'application/json',
      },
      body: JSON.stringify(body),
    });
    if (res.ok) return res.json();
    const text = await res.text();
    if (res.status === 409 || /ABORTED|FAILED_PRECONDITION/.test(text)) {
      throw new ConflictError(`firestore ${method} ${res.status}`);
    }
    throw new Error(`firestore ${method} ${res.status}: ${text.slice(0, 200)}`);
  }

  /** يقرأ عدة مستندات بترتيبها؛ غير الموجود = null. */
  async getAll(paths, transaction) {
    const rows = await this.#call('batchGet', {
      documents: paths.map(this.#name),
      ...(transaction && { transaction }),
    });
    const found = new Map(rows.filter((r) => r.found).map((r) => [r.found.name, toDoc(r.found)]));
    return paths.map((p) => found.get(this.#name(p)) ?? null);
  }

  async get(path) {
    return (await this.getAll([path]))[0];
  }

  /** معرّفات مستندات مجموعة فرعية (حتى 300). */
  async listIds(collection) {
    const res = await this.fetch(`${this.base}/${collection}?pageSize=300&mask.fieldPaths=__name__`, {
      headers: { authorization: `Bearer ${await this.auth.accessToken()}` },
    });
    if (!res.ok) throw new Error(`firestore list ${res.status}`);
    return ((await res.json()).documents ?? []).map((d) => d.name.split('/').pop());
  }

  /** filters: [[field, op, value]] */
  async query(collection, filters, limit = 50) {
    const rows = await this.#call('runQuery', {
      structuredQuery: {
        from: [{ collectionId: collection }],
        limit,
        where: {
          compositeFilter: {
            op: 'AND',
            filters: filters.map(([fieldPath, op, value]) => ({
              fieldFilter: { field: { fieldPath }, op, value: encode(value) },
            })),
          },
        },
      },
    });
    return rows.filter((r) => r.document).map((r) => toDoc(r.document));
  }

  #write({ kind, path, data, updateTime }) {
    if (kind === 'delete') return { delete: this.#name(path) };
    const write = { update: { name: this.#name(path), fields: encodeFields(data) } };
    if (kind === 'update') {
      write.updateMask = { fieldPaths: Object.keys(data) };
      write.currentDocument = updateTime ? { updateTime } : { exists: true };
    }
    return write;
  }

  async commit(writes, transaction) {
    await this.#call('commit', {
      writes: writes.map((w) => this.#write(w)),
      ...(transaction && { transaction }),
    });
  }

  set = (path, data) => this.commit([{ kind: 'set', path, data }]);
  update = (path, data) => this.commit([{ kind: 'update', path, data }]);

  /** تحديث فقط إذا لم يتغير المستند منذ قراءته. يعيد false عند التعارض. */
  async updateIfUnchanged(path, data, updateTime) {
    try {
      await this.commit([{ kind: 'update', path, data, updateTime }]);
      return true;
    } catch (e) {
      if (e instanceof ConflictError) return false;
      throw e;
    }
  }

  /**
   * معاملة: fn تقرأ بـ tx.getAll ثم تسجل الكتابات. تُعاد عند التعارض،
   * لذلك يجب ألا تقوم fn بأي أثر خارجي.
   */
  async transaction(fn) {
    for (let attempt = 0; ; attempt++) {
      const { transaction } = await this.#call('beginTransaction', {
        options: { readWrite: {} },
      });
      const writes = [];
      const tx = {
        getAll: (...paths) => this.getAll(paths, transaction),
        set: (path, data) => writes.push({ kind: 'set', path, data }),
        update: (path, data) => writes.push({ kind: 'update', path, data }),
        delete: (path) => writes.push({ kind: 'delete', path }),
      };
      try {
        const result = await fn(tx);
        await this.commit(writes, transaction);
        return result;
      } catch (e) {
        if (!(e instanceof ConflictError)) {
          await this.#call('rollback', { transaction }).catch(() => {});
          throw e;
        }
        if (attempt >= 5) throw e;
        await new Promise((r) => setTimeout(r, 50 * 2 ** attempt + Math.random() * 50));
      }
    }
  }
}
