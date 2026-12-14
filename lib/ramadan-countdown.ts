import { boardDateKey } from './content-scheduling';

export function isValidRamadanDate(value: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const parsed = new Date(`${value}T00:00:00Z`);
  return Number.isFinite(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

export function daysUntilRamadan(value: string, now: Date, timeZone: string): number | null {
  if (!isValidRamadanDate(value)) return null;
  const today = boardDateKey(now, timeZone);
  const days = (Date.parse(`${value}T00:00:00Z`) - Date.parse(`${today}T00:00:00Z`)) / 86400000;
  return Number.isFinite(days) && days > 0 ? days : null;
}
