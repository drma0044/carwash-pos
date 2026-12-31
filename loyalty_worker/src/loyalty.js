import { ApiError, normalizeDigits } from './util.js';

export const STARS_GOAL = 5;
export const QR_SECONDS = 30;
/** مهلة لبطء الشبكة لمن مسح الرمز في آخر لحظة. */
export const QR_GRACE_SECONDS = 10;

/** مفاتيح الخطوط المتاحة في صفحة التسجيل (أرقام الجوال فقط لأن البطاقة تُرسل بالواتساب). */
export const COUNTRIES = [
  { code: '968', name: 'عُمان', pattern: /^[79]\d{7}$/ },
  { code: '971', name: 'الإمارات', pattern: /^5\d{8}$/ },
  { code: '966', name: 'السعودية', pattern: /^5\d{8}$/ },
  { code: '974', name: 'قطر', pattern: /^\d{8}$/ },
  { code: '973', name: 'البحرين', pattern: /^\d{8}$/ },
  { code: '965', name: 'الكويت', pattern: /^\d{8}$/ },
];

export const DEFAULT_SETTINGS = {
  cooldown_minutes: 60,
  locations: {
    north: {
      latitude: 23.5880000,
      longitude: 58.3829000,
      text: 'مغسلة النموذج - فرع الشمال قريبة منك',
    },
    south: {
      latitude: 23.6100000,
      longitude: 58.5400000,
      text: 'مغسلة النموذج - فرع الجنوب قريبة منك',
    },
  },
};

/** أسماء الفروع ونشاطها — نفس قيم Branch في lib/core/app_constants.dart. عدّل المكانين معاً. */
export const BRANCH_INFO = {
  north: { name: 'فرع الشمال', activity: 'تنظيف و تلميع السيارات' },
  south: { name: 'فرع الجنوب', activity: 'تلميع و تغيير زيوت السيارات' },
};
export const BRANCHES = Object.keys(BRANCH_INFO);

/** بطاقة مستقلة لكل فرع: `vip_customers/{phone}_{branch}`. */
export const cardId = (phone, branch) => `${phone}_${branch}`;

/** مفتاح الخط + الرقم المحلي ← الرقم الدولي (أرقام فقط). */
export function normalizePhone(countryCode, input) {
  const country = COUNTRIES.find((c) => c.code === String(countryCode));
  if (!country) throw new ApiError(400, 'bad_country', 'اختر مفتاح الخط من القائمة.');
  let digits = normalizeDigits(input).replace(/\D/g, '').replace(/^00/, '');
  if (digits.startsWith(country.code) && country.pattern.test(digits.slice(3))) {
    digits = digits.slice(3);
  }
  digits = digits.replace(/^0/, '');
  if (!country.pattern.test(digits)) {
    throw new ApiError(400, 'bad_phone', `رقم الهاتف غير صحيح لـ${country.name}.`);
  }
  return country.code + digits;
}

export function normalizeName(input) {
  const name = String(input ?? '')
    .replace(/[\p{Cc}\p{Cf}<>]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  if (name.length < 2 || name.length > 40) {
    throw new ApiError(400, 'bad_name', 'اكتب الاسم من حرفين إلى 40 حرفاً.');
  }
  return name;
}

/**
 * القرار عند المسح — دالة خالصة بلا اتصال.
 * قيد المدة يسري على كل المسحات، ومنها الصرف بعد النجمة الخامسة.
 */
export function decideScan(customer, now, cooldownMinutes) {
  const last = customer.last_scan_at ? customer.last_scan_at.getTime() : 0;
  const remainingMs = last + cooldownMinutes * 60_000 - now.getTime();
  if (last && remainingMs > 0) return { type: 'cooldown', remainingMs };

  if (customer.has_free_wash) {
    return {
      type: 'redeemed',
      update: {
        stars_count: 0,
        has_free_wash: false,
        free_washes_used: (customer.free_washes_used ?? 0) + 1,
        last_scan_at: now,
      },
    };
  }
  const stars = Math.min((customer.stars_count ?? 0) + 1, STARS_GOAL);
  const completed = stars === STARS_GOAL;
  return {
    type: completed ? 'completed' : 'star',
    update: {
      stars_count: stars,
      has_free_wash: completed,
      total_stars: (customer.total_stars ?? 0) + 1,
      last_scan_at: now,
    },
  };
}

export const mergeSettings = (stored) => ({
  cooldown_minutes: stored?.cooldown_minutes ?? DEFAULT_SETTINGS.cooldown_minutes,
  locations: Object.fromEntries(
    BRANCHES.map((id) => [id, { ...DEFAULT_SETTINGS.locations[id], ...stored?.locations?.[id] }]),
  ),
});

export function validateSettings(input) {
  const cooldown = Number(input?.cooldown_minutes);
  if (!Number.isInteger(cooldown) || cooldown < 1 || cooldown > 10080) {
    throw new ApiError(400, 'bad_settings', 'المدة بين المسحات يجب أن تكون من 1 إلى 10080 دقيقة.');
  }
  const locations = {};
  for (const id of BRANCHES) {
    const { latitude, longitude, text } = input?.locations?.[id] ?? {};
    if (
      typeof latitude !== 'number' || typeof longitude !== 'number' ||
      !(Math.abs(latitude) <= 90) || !(Math.abs(longitude) <= 180)
    ) {
      throw new ApiError(400, 'bad_settings', 'إحداثيات الفرع غير صحيحة.');
    }
    const cleanText = String(text ?? '').trim();
    if (!cleanText || cleanText.length > 128) {
      throw new ApiError(400, 'bad_settings', 'نص إشعار القرب مطلوب وبحد أقصى 128 حرفاً.');
    }
    locations[id] = { latitude, longitude, text: cleanText };
  }
  return { cooldown_minutes: cooldown, locations };
}
