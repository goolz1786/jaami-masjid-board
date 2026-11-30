import { describe, expect, it } from 'vitest';
import {
  formatBoardDateTime,
  formatJanazahTimeInput,
  formatCurrentTime,
  formatIslamicDate,
} from '../lib/board-dates';
import { parseBoardDate } from '../lib/content-scheduling';

describe('Janazah time inputs', () => {
  it.each([
    ['2030-06-01T14:05:00+02:00', '2030-06-01T14:05:00'],
    ['2030-06-01T23:25:30.123456789Z', '2030-06-02T01:25:30.123'],
    ['2030-06-01T03:30:00+05:45', '2030-05-31T23:45:00'],
  ])('represents %s as a Johannesburg local input', (raw, local) => {
    expect(formatJanazahTimeInput(raw)).toBe(local);
    expect(parseBoardDate(local)?.getTime()).toBe(parseBoardDate(raw)?.getTime());
  });

  it.each(['2030-06-01T14:03', '2030-06-01T14:03:15', ''])(
    'keeps an existing or edited local value intact (%s)', (local) => {
      expect(formatJanazahTimeInput(local)).toBe(local);
    },
  );
});

describe('board date formatting', () => {
  it('keeps an existing board working when its saved timezone is invalid', () => {
    expect(formatCurrentTime(new Date('2026-09-12T18:23:00Z'), 'Africa/Johannesberg')).toBe('20:23');
  });
  it('uses the required Gregorian date and time format', () => {
    expect(formatBoardDateTime('2026-09-06T20:00')).toBe(
      '06 September 2026 8:00 pm',
    );
  });

  it('renders an Islamic Umm al-Qura date', () => {
    expect(formatIslamicDate(new Date('2026-09-06T12:00:00+02:00'))).toMatch(
      /^\d{1,2} [A-Za-z’ -]+ 14\d{2} AH$/,
    );
  });

  it('renders the board clock in 24-hour time without seconds', () => {
    expect(
      formatCurrentTime(
        new Date('2026-09-12T18:23:00Z'),
        'Africa/Johannesburg',
      ),
    ).toBe('20:23');
  });
});
