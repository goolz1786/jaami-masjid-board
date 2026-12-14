import { describe, expect, it } from 'vitest';
import { daysUntilRamadan } from '../lib/ramadan-countdown';
import { payloadShapeErrors } from '../lib/admin-validation';

describe('Ramadan countdown', () => {
  it('counts calendar days in the board timezone', () => {
    expect(daysUntilRamadan('2027-02-08', new Date('2027-02-06T23:00:00Z'), 'Africa/Johannesburg')).toBe(1);
  });
  it('returns to notices on and after the chosen date', () => {
    expect(daysUntilRamadan('2027-02-08', new Date('2027-02-08T10:00:00Z'), 'Africa/Johannesburg')).toBeNull();
    expect(daysUntilRamadan('', new Date(), 'Africa/Johannesburg')).toBeNull();
    expect(daysUntilRamadan('2027-02-30', new Date(), 'Africa/Johannesburg')).toBeNull();
  });
  it('accepts blank and real dates and rejects invalid dates', () => {
    expect(payloadShapeErrors('settings', { ramadanStartDate: '' })).toEqual([]);
    expect(payloadShapeErrors('settings', { ramadanStartDate: '2027-02-08' })).toEqual([]);
    expect(payloadShapeErrors('settings', { ramadanStartDate: '2027-02-30' })).not.toEqual([]);
  });
  it('requires a boolean for the countdown switch', () => {
    expect(payloadShapeErrors('settings', { ramadanCountdownEnabled: true })).toEqual([]);
    expect(payloadShapeErrors('settings', { ramadanCountdownEnabled: 'yes' })).not.toEqual([]);
  });
});
