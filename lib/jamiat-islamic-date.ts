import { boardDateKey } from './content-scheduling';

export const JAMIAT_ISLAMIC_DATE_URL = 'https://jamiat.org.za/';
export const JUSA_ISLAMIC_DATE_URL = 'https://jamiatsa.org/api/calendar/today';
export const JAMIAT_REFRESH_MS = 4 * 60 * 60 * 1000;
export const JAMIAT_RETRY_MS = 15 * 60 * 1000;

export type JamiatIslamicDateCache = {
  value: string;
  fetchedAt: string;
  lastAttemptAt: string;
  available: boolean;
  provider?: 'JAMIAT' | 'JUSA';
};

export type ResolvedIslamicDate = JamiatIslamicDateCache & {
  source: 'JAMIAT' | 'JUSA' | 'MANUAL' | 'FALLBACK';
};

export function displayIslamicDate(date: ResolvedIslamicDate, now = new Date()): string {
  if (!['JAMIAT', 'JUSA'].includes(date.source) || !date.value) return date.value;
  const fetchedAt = Date.parse(date.fetchedAt);
  if (!Number.isFinite(fetchedAt) || now.getTime() - fetchedAt >= 24 * 60 * 60 * 1000) {
    return 'Islamic date unavailable';
  }
  return date.source === 'JUSA' ? `${date.value} (estimated)` : date.value;
}

function decodeHtml(value: string) {
  const named: Record<string, string> = {
    amp: '&',
    apos: "'",
    gt: '>',
    lt: '<',
    nbsp: ' ',
    quot: '"',
  };
  return value.replace(
    /&(#x[0-9a-f]+|#\d+|[a-z]+);/gi,
    (entity, code: string) => {
      if (code.startsWith('#x'))
        return String.fromCodePoint(Number.parseInt(code.slice(2), 16));
      if (code.startsWith('#'))
        return String.fromCodePoint(Number.parseInt(code.slice(1), 10));
      return named[code.toLowerCase()] ?? entity;
    },
  );
}

export function parseJamiatIslamicDate(html: string) {
  const match = Array.from(
    html.matchAll(/<div\b([^>]*)>([\s\S]*?)<\/div>/gi),
  ).find((candidate) => {
    const className = candidate[1].match(/class=["']([^"']*)["']/i)?.[1] ?? '';
    const classes = className.toLowerCase().split(/\s+/);
    return classes.includes('islamic') && classes.includes('hd-out');
  });
  if (!match) throw new Error('Jamiat Islamic date was not found.');
  const value = decodeHtml(match[2].replace(/<[^>]*>/g, ' '))
    .replace(/\s+/g, ' ')
    .trim();
  if (!/^\d{1,2}\s+.+\s+14\d{2}(?:\s+AH)?$/u.test(value) || value.length > 80)
    throw new Error('Jamiat returned an invalid Islamic date.');
  return /\sAH$/i.test(value) ? value : `${value} AH`;
}

export function resolveIslamicDate(
  source: 'JAMIAT' | 'MANUAL',
  manualValue: string,
  cache: JamiatIslamicDateCache,
): ResolvedIslamicDate {
  const manual = manualValue.trim();
  if (source === 'MANUAL' && manual) {
    return {
      value: manual,
      source: 'MANUAL',
      fetchedAt: '',
      lastAttemptAt: cache.lastAttemptAt,
      available: true,
    };
  }
  return {
    ...cache,
    source: cache.value ? (cache.provider === 'JUSA' ? 'JUSA' : 'JAMIAT') : 'FALLBACK',
  };
}

export function shouldRefreshJamiatDate(
  cache: JamiatIslamicDateCache,
  now = new Date(),
) {
  const lastAttempt = Date.parse(cache.lastAttemptAt);
  if (!Number.isFinite(lastAttempt)) return true;
  const interval = cache.available && cache.provider !== 'JUSA' ? JAMIAT_REFRESH_MS : JAMIAT_RETRY_MS;
  return now.getTime() - lastAttempt >= interval;
}

export async function fetchJusaIslamicDate(fetcher: typeof fetch = fetch, now = new Date()) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 8000);
  try {
    const response = await fetcher(JUSA_ISLAMIC_DATE_URL, {
      cache: 'no-store',
      headers: { Accept: 'application/json' },
      signal: controller.signal,
    });
    if (!response.ok) throw new Error('JUSA calendar is unavailable.');
    const data = await response.json() as {
      gregorian?: unknown;
      hijri?: { day?: unknown; month?: unknown; year?: unknown };
    };
    const hijri = data?.hijri;
    const months = [
      'Muharram', 'Safar', 'Rabi al-Awwal', 'Rabi al-Thani',
      'Jumada al-Awwal', 'Jumada al-Thani', 'Rajab', 'Shaban',
      'Ramadan', 'Shawwal', 'Dhul Qadah', 'Dhul Hijjah',
    ];
    if (data?.gregorian !== boardDateKey(now, 'Africa/Johannesburg') ||
        !hijri || !Number.isInteger(hijri.day) || Number(hijri.day) < 1 || Number(hijri.day) > 30 ||
        !Number.isInteger(hijri.month) || Number(hijri.month) < 1 || Number(hijri.month) > 12 ||
        !Number.isInteger(hijri.year) || Number(hijri.year) < 1400 || Number(hijri.year) > 1599) {
      throw new Error('JUSA returned an invalid or stale calendar date.');
    }
    return `${Number(hijri.day)} ${months[Number(hijri.month) - 1]} ${Number(hijri.year)} AH`;
  } finally {
    clearTimeout(timeout);
  }
}

export async function fetchJamiatIslamicDate(fetcher: typeof fetch = fetch) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 8000);
  try {
    const response = await fetcher(JAMIAT_ISLAMIC_DATE_URL, {
      cache: 'no-store',
      headers: { Accept: 'text/html,application/xhtml+xml' },
      signal: controller.signal,
    });
    if (!response.ok)
      throw new Error(
        `Jamiat Islamic date request failed (${response.status}).`,
      );
    return parseJamiatIslamicDate(await response.text());
  } finally {
    clearTimeout(timeout);
  }
}

export async function fetchIslamicDateWithBackup(fetcher: typeof fetch = fetch, now = new Date()) {
  try {
    return { value: await fetchJamiatIslamicDate(fetcher), provider: 'JAMIAT' as const };
  } catch {
    return { value: await fetchJusaIslamicDate(fetcher, now), provider: 'JUSA' as const };
  }
}
