import { BUSINESS } from './business.js';
import { BRANCH_INFO, STARS_GOAL } from './loyalty.js';

const API = 'https://api.walletwallet.dev/api/passes';

/**
 * رسالة شاشة القفل. لا تظهر في المحفظة إلا إذا تغيّر نصها عن نص البطاقة المحمّلة، لذلك تبدأ
 * البطاقة بنص أول، ويتناوب رمز اتجاه غير مرئي ليصل الإشعار أيضاً عند إضافتها مرة أخرى.
 */
export function walletNotice(count = 0) {
  if (!count) return 'بطاقتك جاهزة للإضافة إلى المحفظة.';
  const mark = count % 2 ? '' : '\u200F';
  return `${mark}تمت إضافة بطاقتك بنجاح. امسح الباركود عند الكاشير مع كل زيارة لتجمع نجومك.`;
}

/** محتوى البطاقة كاملاً من بيانات العميل (التحديث يستبدل كل الحقول). */
export function buildPass(customer, settings, origin) {
  const branch = BRANCH_INFO[customer.branch_id];
  const location = settings.locations[customer.branch_id];
  const title = `${BUSINESS.name} - ${branch.name}`;
  const cardUrl = `${origin}/card?branch=${customer.branch_id}`;
  const stars = customer.stars_count ?? 0;
  const free = customer.has_free_wash === true;
  const changeMessage = free
    ? 'مبروك! لديك غسلة مجانية جاهزة (%@)'
    : stars === 0
      ? 'بدأت دورة جديدة، رصيد نجومك الآن %@'
      : 'رصيد نجومك الآن %@';
  return {
    organizationName: title,
    logoText: title,
    description: `بطاقة ولاء ${title}`,
    // هوية المغسلة: داكنة كالتطبيق والموقع، وذهبية عند اكتمال النجوم
    color: free ? '#F4C51F' : '#0E1116',
    logoURL: `${origin}/img/pass-logo${free ? '-dark' : ''}.png`,
    iconURL: `${origin}/img/icon.png`,
    barcodeValue: cardUrl,
    barcodeFormat: 'QR',
    barcodeAltText: `بطاقة العميل المميز - ${branch.name}`,
    notification: walletNotice(customer.wallet_notices),
    headerFields: [{ label: 'النجوم', value: `${stars} / ${STARS_GOAL}`, changeMessage }],
    primaryFields: [
      { label: branch.activity, value: '★'.repeat(stars) + '☆'.repeat(STARS_GOAL - stars) },
    ],
    secondaryFields: [
      { label: 'الاسم', value: customer.name },
      {
        label: 'المكافأة',
        value: free ? 'مبروك! لديك غسلة مجانية جاهزة' : `${STARS_GOAL} نجوم = غسلة مجانية`,
      },
    ],
    backFields: [
      { label: 'الفرع', value: `${branch.name} - ${branch.activity}` },
      { label: 'هاتف الفرعين', value: BUSINESS.phone },
      { label: 'رابط بطاقتك', value: cardUrl },
    ],
    locations: [{
      latitude: location.latitude, longitude: location.longitude, relevantText: location.text,
    }],
  };
}

/** نسخة الباقة المجانية: بلا لون أو صور مخصصة. */
export function plainPass({ color, logoURL, iconURL, ...pass }) {
  return { ...pass, colorPreset: 'dark' };
}

export class WalletApi {
  constructor({ fetch, apiKey }) {
    this.fetch = fetch;
    this.apiKey = apiKey;
  }

  /**
   * يرسل البطاقة بالهوية الكاملة، وإذا رفضتها الباقة (بعد انتهاء التجربة) يرسل النسخة
   * المجانية، حتى لا يتوقف تحديث النجوم بسبب اللون أو الشعار.
   */
  async #call(method, url, body) {
    const res = await this.#send(method, url, body);
    if (res.ok) return res.json();
    if ([400, 402, 403].includes(res.status)) {
      const plain = await this.#send(method, url, plainPass(body));
      if (plain.ok) return plain.json();
    }
    throw new Error(`walletwallet ${method} ${res.status}`);
  }

  #send(method, url, body) {
    return this.fetch(url, {
      method,
      headers: { authorization: `Bearer ${this.apiKey}`, 'content-type': 'application/json' },
      body: JSON.stringify(body),
    });
  }

  async create(body) {
    const { serialNumber, shareUrl } = await this.#call('POST', API, body);
    return { serialNumber, shareUrl };
  }

  /** إلغاء نهائي: تصبح البطاقة منتهية في محفظة العميل. تكراره آمن. */
  async revoke(serial) {
    const res = await this.fetch(`${API}/${encodeURIComponent(serial)}`, {
      method: 'DELETE', headers: { authorization: `Bearer ${this.apiKey}` },
    });
    if (!res.ok && res.status !== 404) throw new Error(`walletwallet DELETE ${res.status}`);
  }

  /** حالة البطاقة في المحافظ: آخر تسجيل في Apple وعدد مرات الحفظ في Google. */
  async presence(serial) {
    const res = await this.fetch(`${API}/${encodeURIComponent(serial)}`, {
      headers: { authorization: `Bearer ${this.apiKey}` },
    });
    if (!res.ok) throw new Error(`walletwallet GET ${res.status}`);
    const { devices, googleSaves } = await res.json();
    const saves = Number(googleSaves) || 0;
    const seen = Math.max(0, ...(devices ?? []).map((d) => Date.parse(d.registeredAt) || 0));
    return { added: (devices?.length ?? 0) > 0 || saves > 0, seen, saves };
  }

  update = (serial, body) => this.#call('PUT', `${API}/${encodeURIComponent(serial)}`, body);
}
