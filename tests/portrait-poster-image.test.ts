import { describe, expect, it } from 'vitest';
import {
  getPortraitImageDimensions,
  portraitPosterRenderSize,
} from '../lib/portrait-poster-media';

describe('portrait image render budget', () => {
  it('reads PNG dimensions from the header before decoding', () => {
    const header = new Uint8Array(24);
    header.set([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82]);
    const view = new DataView(header.buffer);
    view.setUint32(16, 1080);
    view.setUint32(20, 1920);
    expect(getPortraitImageDimensions(header)).toEqual({
      width: 1080,
      height: 1920,
    });
    expect(getPortraitImageDimensions(header.slice(0, 20))).toBeNull();
  });

  it('reads JPEG frame dimensions after metadata', () => {
    const header = Uint8Array.of(
      255,
      216,
      255,
      225,
      0,
      4,
      10,
      11,
      255,
      192,
      0,
      11,
      8,
      16,
      64,
      11,
      125,
      1,
      1,
      17,
      0,
    );
    expect(getPortraitImageDimensions(header)).toEqual({
      width: 2941,
      height: 4160,
    });
  });

  it('swaps JPEG dimensions for EXIF rotation before resizing', () => {
    const header = Uint8Array.of(
      255,
      216,
      255,
      225,
      0,
      34,
      69,
      120,
      105,
      102,
      0,
      0,
      73,
      73,
      42,
      0,
      8,
      0,
      0,
      0,
      1,
      0,
      18,
      1,
      3,
      0,
      1,
      0,
      0,
      0,
      6,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      255,
      192,
      0,
      11,
      8,
      16,
      64,
      11,
      125,
      1,
      1,
      17,
      0,
    );
    expect(getPortraitImageDimensions(header)).toEqual({
      width: 4160,
      height: 2941,
    });
  });

  it('reads extended WebP dimensions', () => {
    const header = new Uint8Array(30);
    header.set(new TextEncoder().encode('RIFF'), 0);
    header.set(new TextEncoder().encode('WEBPVP8X'), 8);
    header.set([55, 4, 0, 127, 7, 0], 24);
    expect(getPortraitImageDimensions(header)).toEqual({
      width: 1080,
      height: 1920,
    });
  });

  it('sizes a print-quality poster down proportionally and leaves small images alone', () => {
    expect(portraitPosterRenderSize({ width: 2941, height: 4160 })).toEqual({
      width: 1357,
      height: 1920,
    });
    expect(portraitPosterRenderSize({ width: 640, height: 480 })).toEqual({
      width: 640,
      height: 480,
    });
  });

  it('rejects an oversized decode or invalid dimensions', () => {
    expect(
      portraitPosterRenderSize({ width: 12000, height: 12000 }),
    ).toBeNull();
    expect(portraitPosterRenderSize({ width: 50000, height: 2 })).toBeNull();
    expect(portraitPosterRenderSize({ width: 0, height: 700 })).toBeNull();
  });
});
