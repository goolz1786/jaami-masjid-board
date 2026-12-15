import { describe, expect, it } from 'vitest';
import {
  JAMIAT_REFRESH_MS,
  JAMIAT_RETRY_MS,
  parseJamiatIslamicDate,
  resolveIslamicDate,
  shouldRefreshJamiatDate,
  displayIslamicDate,
  fetchJusaIslamicDate,
  fetchIslamicDateWithBackup,
} from '../lib/jamiat-islamic-date';

const cached = {
  value: '30 Rabiʽ al-awwal 1448 AH',
  fetchedAt: '2026-09-12T06:00:00.000Z',
  lastAttemptAt: '2026-09-12T06:00:00.000Z',
  available: true,
};

describe('Jamiat Islamic date', () => {
  it('keeps Jamiat KZN as the primary source when it responds', async () => {
    let requests = 0;
    const fetcher = async () => {
      requests++;
      return new Response('<div class="value islamic hd-out">5 Rajab 1448</div>', { status: 200 });
    };
    await expect(fetchIslamicDateWithBackup(fetcher as typeof fetch))
      .resolves.toEqual({ value: '5 Rajab 1448 AH', provider: 'JAMIAT' });
    expect(requests).toBe(1);
  });
  it('falls back to JUSA when Jamiat KZN is unavailable', async () => {
    const fetcher = async (url: string | URL | Request) => {
      const address = typeof url === 'string' ? url : url instanceof URL ? url.href : url.url;
      if (address.includes('jamiat.org.za')) throw new Error('offline');
      return new Response(JSON.stringify({
        gregorian: '2026-12-15',
        hijri: { year: 1448, month: 7, day: 5 },
      }), { status: 200 });
    };
    await expect(fetchIslamicDateWithBackup(fetcher as typeof fetch, new Date('2026-12-15T08:00:00Z')))
      .resolves.toEqual({ value: '5 Rajab 1448 AH', provider: 'JUSA' });
  });
  it('uses a current and valid Jamiatul Ulama SA backup date', async () => {
    const fetcher = async () => new Response(JSON.stringify({
      gregorian: '2026-12-15',
      hijri: { year: 1448, month: 7, day: 5, monthName: 'Rajab', source: 'db' },
    }), { status: 200 });
    await expect(fetchJusaIslamicDate(fetcher as typeof fetch, new Date('2026-12-15T08:00:00Z'))).resolves.toBe('5 Rajab 1448 AH');
  });

  it('rejects stale or malformed backup dates', async () => {
    const stale = async () => new Response(JSON.stringify({
      gregorian: '2026-12-14',
      hijri: { year: 1448, month: 7, day: 4 },
    }), { status: 200 });
    await expect(fetchJusaIslamicDate(stale as typeof fetch, new Date('2026-12-15T08:00:00Z'))).rejects.toThrow();
    const invalid = async () => new Response(JSON.stringify({
      gregorian: '2026-12-15',
      hijri: { year: 1448, month: 13, day: 40 },
    }), { status: 200 });
    await expect(fetchJusaIslamicDate(invalid as typeof fetch, new Date('2026-12-15T08:00:00Z'))).rejects.toThrow();
  });

  it('identifies a cached backup source and retries the primary promptly', () => {
    const backup = { ...cached, provider: 'JUSA' as const };
    expect(resolveIslamicDate('JAMIAT', '', backup).source).toBe('JUSA');
    const last = new Date(Date.parse(cached.lastAttemptAt) + JAMIAT_RETRY_MS);
    expect(shouldRefreshJamiatDate(backup, last)).toBe(true);
  });
  it('does not present an old failed Jamiat cache as the current date', () => {
    const state = { ...cached, available: false, source: 'JAMIAT' as const };
    expect(displayIslamicDate(state, new Date('2026-09-15T06:00:00Z'))).toBe('Islamic date unavailable');
    expect(displayIslamicDate(state, new Date('2026-09-12T08:00:00Z'))).toBe(cached.value);
    expect(displayIslamicDate({ ...state, source: 'MANUAL' }, new Date('2026-09-15T06:00:00Z'))).toBe(cached.value);
    expect(displayIslamicDate({ ...state, source: 'JUSA' }, new Date('2026-09-12T08:00:00Z'))).toBe(`${cached.value} (estimated)`);
    expect(displayIslamicDate({ ...state, source: 'JUSA' }, new Date('2026-09-15T06:00:00Z'))).toBe('Islamic date unavailable');
  });
  it('extracts and normalizes the date from the Jamiat homepage markup', () => {
    const html = `
      <div class="value english gd-out">12 September 2026</div>
      <div class="hd-out value islamic">30 Rabi&#x2bd; al-awwal 1448</div>
    `;
    expect(parseJamiatIslamicDate(html)).toBe('30 Rabiʽ al-awwal 1448 AH');
  });

  it('rejects a missing or malformed Islamic date', () => {
    expect(() => parseJamiatIslamicDate('<div>12 September</div>')).toThrow(
      'not found',
    );
    expect(() =>
      parseJamiatIslamicDate('<div class="islamic hd-out">Tomorrow</div>'),
    ).toThrow('invalid');
  });

  it('uses manual text only while manual mode is selected', () => {
    expect(
      resolveIslamicDate('MANUAL', '  1 Shawwal 1448 AH  ', cached),
    ).toMatchObject({
      value: '1 Shawwal 1448 AH',
      source: 'MANUAL',
    });
    expect(
      resolveIslamicDate('JAMIAT', '1 Shawwal 1448 AH', cached),
    ).toMatchObject({
      value: cached.value,
      source: 'JAMIAT',
    });
  });

  it('refreshes successful data every four hours', () => {
    const last = Date.parse(cached.lastAttemptAt);
    expect(
      shouldRefreshJamiatDate(cached, new Date(last + JAMIAT_REFRESH_MS - 1)),
    ).toBe(false);
    expect(
      shouldRefreshJamiatDate(cached, new Date(last + JAMIAT_REFRESH_MS)),
    ).toBe(true);
  });

  it('retries unavailable data after fifteen minutes', () => {
    const failed = { ...cached, available: false };
    const last = Date.parse(failed.lastAttemptAt);
    expect(
      shouldRefreshJamiatDate(failed, new Date(last + JAMIAT_RETRY_MS - 1)),
    ).toBe(false);
    expect(
      shouldRefreshJamiatDate(failed, new Date(last + JAMIAT_RETRY_MS)),
    ).toBe(true);
  });
});
