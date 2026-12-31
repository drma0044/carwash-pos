import { ApiError } from './util.js';

const b64url = (data) => {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : new Uint8Array(data);
  let text = '';
  for (const b of bytes) text += String.fromCharCode(b);
  return btoa(text).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};
const unb64url = (text) =>
  Uint8Array.from(atob(text.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));

const RSA = { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' };
const SCOPES =
  'https://www.googleapis.com/auth/datastore https://www.googleapis.com/auth/firebase.messaging';
const JWKS_URL =
  'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';

/** مصادقة Google: رمز الوصول لحساب الخدمة، وجلسات Firebase للموظفين. */
export class GoogleAuth {
  constructor({ serviceAccount, projectId, fetch }) {
    this.account = JSON.parse(serviceAccount);
    this.projectId = projectId;
    this.fetch = fetch;
    this.access = null;
    this.jwks = null;
  }

  async #sign(payload) {
    this.key ??= await crypto.subtle.importKey(
      'pkcs8',
      unb64url(this.account.private_key.replace(/-----[^-]+-----|\s/g, '')),
      RSA, false, ['sign'],
    );
    const body = `${b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))}.${b64url(JSON.stringify(payload))}`;
    return `${body}.${b64url(await crypto.subtle.sign(RSA.name, this.key, new TextEncoder().encode(body)))}`;
  }

  async accessToken() {
    const now = Math.floor(Date.now() / 1000);
    if (this.access && this.access.expires > now + 60) return this.access.token;
    const aud = 'https://oauth2.googleapis.com/token';
    const assertion = await this.#sign({
      iss: this.account.client_email, scope: SCOPES, aud, iat: now, exp: now + 3600,
    });
    const res = await this.fetch(aud, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion,
      }).toString(),
    });
    if (!res.ok) throw new Error(`google token ${res.status}`);
    const data = await res.json();
    this.access = { token: data.access_token, expires: now + (data.expires_in ?? 3600) };
    return this.access.token;
  }

  /** رمز دخول Firebase يحمل دور الموظف (يُستبدل في التطبيق بجلسة). */
  async customToken(uid, claims) {
    const now = Math.floor(Date.now() / 1000);
    const email = this.account.client_email;
    return this.#sign({
      iss: email, sub: email, uid, claims, iat: now, exp: now + 3600,
      aud: 'https://identitytoolkit.googleapis.com/google.identity.identitytoolkit.v1.IdentityToolkit',
    });
  }

  async verifyIdToken(token) {
    const denied = new ApiError(401, 'unauthorized', 'انتهت الجلسة. سجّل الدخول مرة أخرى.');
    try {
      const [head, body, signature] = token.split('.');
      const header = JSON.parse(new TextDecoder().decode(unb64url(head)));
      const claims = JSON.parse(new TextDecoder().decode(unb64url(body)));
      if (header.alg !== 'RS256') throw denied;
      const jwk = (await this.#keys(header.kid)).find((k) => k.kid === header.kid);
      if (!jwk) throw denied;
      const key = await crypto.subtle.importKey('jwk', jwk, RSA, false, ['verify']);
      const valid = await crypto.subtle.verify(
        RSA.name, key, unb64url(signature), new TextEncoder().encode(`${head}.${body}`),
      );
      const now = Math.floor(Date.now() / 1000);
      if (
        !valid || claims.aud !== this.projectId || !claims.sub ||
        claims.iss !== `https://securetoken.google.com/${this.projectId}` ||
        claims.exp <= now || claims.iat > now + 60
      ) throw denied;
      return claims;
    } catch (e) {
      if (e instanceof ApiError || e instanceof SyntaxError || e instanceof TypeError ||
          e?.name === 'InvalidCharacterError') throw denied;
      throw e;
    }
  }

  async #keys(kid) {
    const now = Date.now();
    const fresh = this.jwks && this.jwks.expires > now;
    // مفتاح غير معروف: نحدّث القائمة مرة واحدة كل دقيقة كحد أقصى
    const missing = fresh && !this.jwks.keys.some((k) => k.kid === kid) && this.jwks.fetched < now - 60_000;
    if (!fresh || missing) {
      const res = await this.fetch(JWKS_URL);
      if (!res.ok) throw new Error(`jwks ${res.status}`);
      this.jwks = { keys: (await res.json()).keys, fetched: now, expires: now + 3600_000 };
    }
    return this.jwks.keys;
  }
}
