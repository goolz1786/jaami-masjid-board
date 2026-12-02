import { expect, it, vi } from 'vitest';
import { createSingleFlight } from '../lib/single-flight';

it('ignores a second deletion while the first is pending, then permits another confirmed action', async () => {
  const run = createSingleFlight();
  let release!: () => void;
  const first = vi.fn(() => new Promise<void>((resolve) => { release = resolve; }));
  const second = vi.fn(async () => {});
  const inFlight = run(first);
  expect(await run(second)).toBe(false);
  expect(second).not.toHaveBeenCalled();
  release();
  expect(await inFlight).toBe(true);
  expect(await run(second)).toBe(true);
  expect(second).toHaveBeenCalledOnce();
});

it('allows a retry when the first deletion fails', async () => {
  const run = createSingleFlight();
  await expect(run(async () => { throw new Error('failed'); })).rejects.toThrow('failed');
  expect(await run(async () => {})).toBe(true);
});
